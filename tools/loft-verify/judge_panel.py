"""Offline visual judge comparison and regularized panel fitting. See judge_panel.md."""

import argparse
import collections
import json
import math
import subprocess
from html import escape
from pathlib import Path

import numpy as np


def historical():
    creative = Path.home() / "git/creative"
    ref = "320d6f1f94:agent_notes/2026-11-30-sol-judge-screen/panels.json"
    rows = json.loads(subprocess.check_output(["git", "-C", creative, "show", ref]))
    rows += json.loads(
        (
            creative.parent / "_artifacts/creative/sol-judge-topoff/panels.json"
        ).read_bytes()
    )
    return rows


def load_arm(paths, keys):
    scores, identities, costs, failures, repeats = {}, set(), [], 0, []
    for key in sorted(keys):
        values = []
        for folder in paths:
            file = Path(folder).expanduser() / (key + ".row")
            if not file.exists():
                continue
            row = json.loads(file.read_bytes())
            if row["key"] != key:
                raise ValueError(f"wrong image ID in {file}")
            identities.add((row["model"], row["renderer"], row.get("effort")))
            if "usd" in row:
                costs.append(row["usd"])
            if not row["parse_ok"]:
                failures += 1
                continue
            axes = row["axes"]
            if not axes or any(
                type(v) not in (int, float) or not 0 <= v <= 1 for v in axes.values()
            ):
                raise ValueError(f"invalid axes in {file}")
            if values and axes.keys() != values[0].keys():
                raise ValueError(f"repeat axis mismatch in {file}")
            values.append(axes)
        if values:
            scores[key] = {a: float(np.mean([v[a] for v in values])) for a in values[0]}
            if len(values) > 1:
                repeats.append(
                    np.var([np.mean(list(v.values())) for v in values], ddof=1)
                )
    if len(identities) != 1 or not scores:
        raise ValueError(
            f"expected one model/renderer/effort with usable scores in {paths}"
        )
    model, renderer, effort = identities.pop()
    return scores, {
        "model": model,
        "renderer": renderer,
        "effort": effort,
        "accepted": len(scores),
        "unavailable_keys": sorted(keys - scores.keys()),
        "failed_calls": failures,
        "cost_rows": len(costs),
        "cached_usd": sum(costs) if costs else None,
        "repeated": len(repeats),
        "repeat_sd": float(np.sqrt(np.mean(repeats))) if repeats else None,
    }


def prepare(rows, arms):
    common = set.intersection(*(set(a) for a in arms))
    groups = []
    for row in rows:
        sides = row["scores"]["low"]
        if not all(k in common for side in sides for k in side):
            continue
        ctx = row["context"]
        prompt = " ".join(ctx["prompt"].casefold().split())
        if not prompt or len(sides) < 2 or not all(sides):
            raise ValueError("expected a prompt and two or more nonempty candidates")
        pairs = row["preferred"]
        if not pairs or any(
            not (0 <= i < len(sides) and 0 <= k < len(sides) and i != k)
            for i, k in pairs
        ):
            raise ValueError("invalid preference indices")
        axes = sorted(arms[0][sides[0][0]])
        if any(sorted(arm[k]) != axes for arm in arms for side in sides for k in side):
            raise ValueError(f"axis mismatch for {prompt}")
        # Average frames within candidate, then retain every judge and axis.
        cube = np.array(
            [
                np.mean([[[arm[k][a] for a in axes] for arm in arms] for k in side], 0)
                for side in sides
            ]
        )
        tags = {"prompt:" + prompt} | {"key:" + k for side in sides for k in side}
        tags.update(
            "hash:" + r["file_sha256"] for c in row.get("candidates", []) for r in c
        )
        groups.append(
            {
                "prompt": prompt,
                "task": ctx["kind"],
                "taste": ctx.get("taste", "unlabeled"),
                "pairs": pairs,
                "axes": axes,
                "cube": cube,
                "tags": tags,
                "sides": sides,
            }
        )
    if not groups:
        raise ValueError(
            "no complete common groups, check coverage or select fewer judges"
        )
    return groups


def components(groups):
    # Shared file hashes can link otherwise separate prompts transitively.
    parent = list(range(len(groups)))

    def root(i):
        while parent[i] != i:
            parent[i] = parent[parent[i]]
            i = parent[i]
        return i

    seen = {}
    for i, g in enumerate(groups):
        for t in g["tags"]:
            parent[root(i)] = root(seen.setdefault(t, i))
    return np.array([root(i) for i in range(len(groups))])


def fit(x, prior, mass, penalty):
    # Pairwise logistic loss on human winner-minus-loser margins. Project onto
    # the simplex so deployment remains a convex, axis-preserving weighted mean.
    mass = mass / mass.sum()
    z = x * 20
    step = 1 / (penalty + 0.25 * (mass @ (z * z).sum(1)))
    w = prior.copy()
    for _ in range(3000):
        v = w - step * (penalty * (w - prior) - z.T @ (mass / (1 + np.exp(z @ w))))
        s = np.sort(v)[::-1]
        threshold = np.max((np.cumsum(s) - 1) / np.arange(1, len(s) + 1))
        new = np.maximum(v - threshold, 0)
        if np.max(abs(new - w)) < 1e-9:
            return new
        w = new
    raise ValueError("weight fit did not converge")


def credit(x):
    return 1.0 if x > 1e-9 else 0.0 if x < -1e-9 else 0.5


def evaluate(groups, weights, floor):
    counts = collections.defaultdict(list)
    best, worst, spreads, gaps, raw, group_hits, split = [], [], [], [], [], [], []
    for g, w in zip(groups, weights, strict=True):
        axes = g["cube"]
        merged = np.einsum("cma,m->ca", axes, w)
        s = merged.mean(1).round(10)
        sd = s.std(ddof=1)
        # Only complete multi-way groups approximate all-valid GDPO. Its global
        # RMS factor and quality coefficient cancel in the mean/SD ratio.
        multi = len(s) > 2
        if multi:
            spreads.append(sd)
            for col, op, dest in [(1, max, best), (0, min, worst)]:
                candidates = set(range(len(s))) - {p[col] for p in g["pairs"]}
                if len(candidates) == 1:
                    dest.append(float(s[candidates.pop()] == op(s)) / sum(s == op(s)))
        hits = []
        for i, k in g["pairs"]:
            diff = s[i] - s[k]
            hit = credit(diff)
            hits.append(hit)
            raw.append(diff)
            if multi:
                gaps.append(diff / math.hypot(sd, floor))
            for name in ("task", "taste", "prompt"):
                counts[name, g[name]].append(hit)
            for axis, d in zip(g["axes"], merged[i] - merged[k]):
                counts["axis", axis].append(credit(d))
            votes = (axes[i] - axes[k]).mean(1)[w > 0]
            split.append(float(votes.min() < -1e-9 and votes.max() > 1e-9))
        group_hits.append(hits)
    avg = lambda x: float(np.mean(x)) if x else None
    result = {
        "agreement": avg([v for h in group_hits for v in h]),
        "macro": avg([avg(v) for (t, _), v in counts.items() if t == "prompt"]),
        "best": avg(best),
        "worst": avg(worst),
        "group_sd": avg(spreads),
        "split": avg(split),
        "below_floor": int(sum(x < floor for x in spreads)),
        "mean_gap": avg(raw),
        "gap_sd": float(np.std(raw, ddof=1)) if len(raw) > 1 else None,
        "rl_ratio": float(np.mean(gaps) / np.std(gaps, ddof=1))
        if len(gaps) > 1 and np.std(gaps) > 1e-12
        else None,
    }
    for (t, key), vals in counts.items():
        if t != "prompt":
            result.setdefault(t, {})[key] = {"n": len(vals), "agreement": avg(vals)}
    return result, group_hits


def run(rows, paths, panels, floor=0.018, penalty=0.25):
    names = list(paths)
    keys = {k for r in rows for side in r["scores"]["low"] for k in side}
    if any(not isinstance(k, str) or Path(k).name != k for k in keys):
        raise ValueError("expected flat image keys")
    arms, meta = zip(*(load_arm(paths[n], keys) for n in names))
    groups = prepare(rows, arms)
    ids = components(groups)
    unique = np.unique(ids)
    group_count = len(groups)
    pairs = sum(len(g["pairs"]) for g in groups)
    result = {
        "coverage": {
            "keys": len(keys),
            "groups": group_count,
            "total_groups": len(rows),
            "multi": sum(len(g["sides"]) > 2 for g in groups),
            "pairs": pairs,
            "total_pairs": sum(len(g["preferred"]) for g in rows),
            "prompts": len({g["prompt"] for g in groups}),
            "components": len(unique),
        },
        "arms": dict(zip(names, meta)),
        "floor": floor,
        "penalty": penalty,
        "metrics": {},
        "weights": {},
    }

    def vector(spec):
        if (
            not spec
            or not spec.keys() <= paths.keys()
            or any(
                type(x) not in (float, int) or not math.isfinite(x) or x <= 0
                for x in spec.values()
            )
        ):
            raise ValueError(f"invalid panel {spec}")
        w = np.array([spec.get(k, 0.0) for k in names], float)
        return w / w.sum()

    if (
        not panels
        or {"equal", "fitted"} & panels.keys()
        or (set(panels) | {"equal", "fitted"}) & paths.keys()
    ):
        raise ValueError(
            "provide a baseline and use distinct names, reserving equal and fitted"
        )
    fixed = {k: vector(v) for k, v in panels.items()}
    prior = next(iter(fixed.values()))
    fixed["equal"] = np.ones(len(names)) / len(names)
    fixed.update(zip(names, np.eye(len(names))))
    weights = {k: np.broadcast_to(w, (group_count, len(w))) for k, w in fixed.items()}
    X = np.array(
        [
            g["cube"].mean(2)[i] - g["cube"].mean(2)[k]
            for g in groups
            for i, k in g["pairs"]
        ]
    )
    labels = np.repeat(ids, [len(g["pairs"]) for g in groups])
    if len(unique) >= 3:
        folds = np.array_split(
            np.random.default_rng(42).permutation(unique), min(5, len(unique))
        )
        mass = (
            1
            / np.unique(labels, return_counts=True)[1][np.searchsorted(unique, labels)]
        )
        weights["fitted"] = np.empty_like(weights["equal"])
        result["folds"] = []
        for fold in folds:
            train = ~np.isin(labels, fold)
            w = fit(X[train], prior, mass[train], penalty)
            weights["fitted"][np.isin(ids, fold)] = w
            result["folds"].append(
                {
                    "train_pairs": int(train.sum()),
                    "test_pairs": int((~train).sum()),
                    "weights": dict(zip(names, w)),
                }
            )
        fixed["fitted"] = fit(X, prior, mass, penalty)
    else:
        result["fit_skipped"] = "Fewer than three independent prompt/image components"
    result["weights"] = {
        k: {n: v for n, v in zip(names, w) if v > 0} for k, w in fixed.items()
    }
    result["baseline"] = next(iter(panels))
    if len(unique) >= 3:
        # Resample independent prompt components, never individual edges.
        rng = np.random.default_rng(123)
        draws = rng.multinomial(
            len(unique), np.full(len(unique), 1 / len(unique)), 2000
        )
        label_idx = np.searchsorted(unique, labels)
        denom = draws @ np.bincount(label_idx)
    for name, W in weights.items():
        metrics, hits = evaluate(groups, W, floor)
        h = np.concatenate(hits)
        if name == result["baseline"]:
            baseline = h
        if len(unique) >= 3:
            change = draws @ np.bincount(label_idx, weights=h - baseline) / denom
            metrics["delta95"] = np.quantile(change, [0.025, 0.975]).tolist()
        result["metrics"][name] = metrics
    return result, groups


def export(out, report, groups, name):
    weights = report["weights"][name]
    members = [
        {
            "model": report["arms"][n]["model"],
            "renderer": report["arms"][n]["renderer"],
            "effort": report["arms"][n]["effort"] or 0.0,
            "weight": w,
        }
        for n, w in weights.items()
    ]
    (out / "candidate.json").write_text(
        json.dumps({"judge_ensemble": members}, indent=2) + "\n"
    )
    w = np.array([weights.get(n, 0) for n in report["arms"]])
    with (out / "merged.jsonl").open("w") as file:
        for g in groups:
            for keys, axes in zip(g["sides"], np.einsum("cma,m->ca", g["cube"], w)):
                print(
                    json.dumps(
                        {
                            "keys": keys,
                            "axes": dict(zip(g["axes"], axes)),
                            "score": float(axes.mean()),
                        }
                    ),
                    file=file,
                )


def html_report(report):
    c = report["coverage"]
    text = [
        """<!doctype html><meta charset=utf-8><title>Visual judge benchmark</title>
    <style>body{margin:4vw auto;padding:0 3vw;max-width:1220px;background:#faf9f5;color:#192c38;font:16px/1.5 system-ui}
    h1{font-size:2.4rem}h2{margin-top:2em}div{overflow:auto}table{border-collapse:collapse;width:100%;white-space:nowrap;font-variant-numeric:tabular-nums}
    td,th{padding:8px 12px;text-align:right;border-bottom:1px solid #d6dadb}
    th:first-child,td:first-child{text-align:left}th{background:#163d43;color:white}tr:first-child td{background:#dcf1ed}b{color:#99451b}</style>
    <h1>Visual judge benchmark</h1>""",
        f"<p>{c['pairs']} of {c['total_pairs']} preferences · {c['prompts']} prompts · {c['components']} independent components · {c['multi']} multi-way groups</p>",
        "<b>"
        + escape(
            report.get(
                "fit_skipped",
                "Fitted scores use held-out folds. Weights below use the full refit.",
            )
        )
        + "</b>",
    ]

    def table(title, columns, rows):
        text.append(
            "<h2>"
            + title
            + "</h2><div><table><thead><tr>"
            + "".join("<th>" + escape(x) + "</th>" for x in columns)
            + "</tr></thead><tbody>"
        )
        for row in rows:
            text.append(
                "<tr>"
                + "".join("<td>" + escape(str(x)) + "</td>" for x in row)
                + "</tr>"
            )
        text.append("</tbody></table></div>")

    metrics = report["metrics"]

    def fmt(x, unit=".1%"):
        return "—" if x is None else format(x, unit)

    table(
        "Matched comparisons",
        [
            "Judge",
            "Pair",
            "Prompt mean",
            "Best",
            "Worst",
            "Group SD",
            "RL ratio",
            "Split votes",
            "95% change (pp)",
        ],
        (
            [
                n,
                *[fmt(r[k]) for k in ("agreement", "macro", "best", "worst")],
                fmt(r["group_sd"], ".3f"),
                fmt(r["rl_ratio"], ".3f"),
                fmt(r["split"]),
                " to ".join(f"{v * 100:+.1f}" for v in r.get("delta95", [])) or "—",
            ]
            for n, r in metrics.items()
        ),
    )
    text.append(
        "<p>First row is the baseline. Best, worst, score spread and the RL ratio use multi-way groups only. The ratio estimates advantage separation under all-valid GDPO. Intervals resample prompt and image components.</p>"
    )
    for k, title in [
        ("task", "Task"),
        ("taste", "Taste"),
        ("axis", "Axis vs overall preference"),
    ]:
        cols = metrics[report["baseline"]][k]
        table(
            title,
            ["Judge", *[f"{a} ({r['n']})" for a, r in cols.items()]],
            (
                [n, *[fmt(m[k][a]["agreement"]) for a in cols]]
                for n, m in metrics.items()
            ),
        )
    arms = report["arms"]
    table(
        "Weights",
        ["Panel", *arms],
        (
            [n, *[fmt(w.get(a, 0)) for a in arms]]
            for n, w in report["weights"].items()
            if n not in arms
        ),
    )
    table(
        "Cache coverage",
        [
            "Judge",
            "Accepted",
            "Failed calls",
            "Repeated",
            "Repeat SD",
            "Logged USD",
            "Model",
        ],
        (
            [
                n,
                r["accepted"],
                r["failed_calls"],
                r["repeated"],
                fmt(r["repeat_sd"], ".4f"),
                fmt(r["cached_usd"], ".4f"),
                r["model"],
            ]
            for n, r in arms.items()
        ),
    )
    return "".join(text)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("manifest", type=Path)
    parser.add_argument("out", type=Path)
    parser.add_argument(
        "--export", help="panel name, uses full-data weights for fitted"
    )
    args = parser.parse_args()
    cfg = json.loads(args.manifest.read_bytes())
    source = cfg.pop("panels_file")
    rows = (
        historical()
        if source == "historical"
        else json.loads(Path(source).expanduser().read_bytes())
    )
    for folders in cfg["paths"].values():
        if (
            not isinstance(folders, list)
            or not folders
            or len({Path(p).expanduser().resolve() for p in folders}) != len(folders)
        ):
            parser.error("each judge needs a list of distinct cache directories")
    if any(
        not math.isfinite(cfg.get(k, 1)) or cfg.get(k, 1) <= 0
        for k in ["floor", "penalty"]
    ):
        parser.error("floor and penalty must be positive")
    report, groups = run(rows, **cfg)
    if args.export and args.export not in report["weights"]:
        parser.error(
            report.get("fit_skipped", "unknown panel")
            + " (cannot export "
            + args.export
            + ")"
        )
    args.out.mkdir(parents=True, exist_ok=False)
    (args.out / "report.json").write_text(
        json.dumps(report, indent=2, allow_nan=False) + "\n"
    )
    (args.out / "index.html").write_text(html_report(report))
    (args.out / "manifest.json").write_bytes(args.manifest.read_bytes())
    if args.export:
        export(args.out, report, groups, args.export)
    print(report["coverage"])
    print(
        report.get(
            "fit_skipped", "Fitted metrics are held out. Export uses the full refit."
        )
    )
    print("Judge                 Pair   Macro    Best   Worst      SD   RL ratio")
    for name, r in report["metrics"].items():
        print(
            f"{name:20}",
            *(
                f"{r[k]:7.3f}" if r[k] is not None else "      -"
                for k in ("agreement", "macro", "best", "worst", "group_sd", "rl_ratio")
            ),
        )


if __name__ == "__main__":
    main()
