"""Disagreement stress test on matched human comparisons using judge_panel manifests."""

import json
import sys
from pathlib import Path

import numpy as np

import judge_panel as jp


def robust(d, w, radius):
    """Signed distance from zero to achievable margins under KL(q || w) <= radius."""
    # In the direction of the observed winner, compute the minimum expectation
    # under an exponential tilt. If the sign can flip, abstain.
    # Zero-mass judges are outside KL support and must not set the tilt origin.
    d, w = d[..., w > 0], w[w > 0]
    sign = np.sign(d @ w)
    z = d * sign[..., None]
    span = np.ptp(z, axis=-1)
    x = (z - z.min(-1, keepdims=True)) / np.maximum(span[..., None], 1e-15)
    lo = np.zeros_like(span)
    hi = lo + 2048
    for _ in range(40):
        beta = (lo + hi) / 2
        q = w * np.exp(-x * beta[..., None])
        norm = q.sum(-1)
        q /= norm[..., None]
        kl = -beta * (q * x).sum(-1) - np.log(norm)
        lo = np.where(kl <= radius, beta, lo)
        hi = np.where(kl > radius, beta, hi)
    return sign * np.maximum(0, (q * z).sum(-1))


def transform(x, w):
    # Average antisymmetric pair gaps back to a centered per-render reward.
    # For the raw margin this is exactly score minus group mean.
    d = x[:, None, :] - x[None, :, :]
    m = d @ w
    sd = np.sqrt(((d - m[..., None]) ** 2) @ w)
    yield "Baseline", m
    yield "Shrink", m * m**2 / (m * m + 0.25 * sd**2 + 1e-18)
    yield "Half SD", np.sign(m) * np.maximum(abs(m) - 0.5 * sd, 0)
    yield "KL .02", robust(d, w, 0.02)
    yield "KL .10", robust(d, w, 0.1)


def summarize(groups, w, floor):
    scores = {}
    for g in groups:
        x = g["cube"].mean(2)
        for name, gaps in transform(x, w):
            adjusted = gaps.mean(1)
            scores.setdefault(name, []).append(
                dict(g, cube=adjusted[:, None, None], axes=["overall"])
            )
    print(
        "| Method | Vote | Prompt mean | Ties | Multi-way best | RL ratio | Mean SD |"
    )
    print("|---|---:|---:|---:|---:|---:|---:|")
    for name, rows in scores.items():
        m, h = jp.evaluate(rows, np.ones((len(rows), 1)), floor)
        ties = np.mean(np.concatenate(h) == 0.5)
        print(
            f"| {name} | {m['agreement']:.2%} | {m['macro']:.2%} | {ties:.1%} | {m['best']:.1%} | {m['rl_ratio']:.3f} | {m['group_sd']:.4f} |"
        )
    split = {True: [], False: []}
    for g in groups:
        x = g["cube"].mean(2)
        for i, k in g["pairs"]:
            d = (x[i] - x[k])[w > 0]
            split[d.min() < -1e-9 and d.max() > 1e-9].append(
                jp.credit((x[i] - x[k]) @ w)
            )
    for flag, hits in split.items():
        if hits:
            print(
                f"\n{'Split' if flag else 'No split'} votes, {len(hits)} comparisons with {np.mean(hits):.1%} agreement."
            )


def audit(groups, names):
    # Within-group percentile removes incompatible judge scales. Select with
    # one panel and assess the same winner using entirely different models.
    selection = np.array(
        [{"Small": 0.5, "Mini": 0.25, "Qwen4": 0.25}.get(k, 0.0) for k in names]
    )
    holdout = np.array([k in {"GLM", "DeepSeek", "Nemotron", "Qwen3.8"} for k in names])
    print(
        "\n## Winner selection audit\n\nSelect with the production teachers and check the selected candidate against each alternative using four excluded models and the human ranking. Ties split credit. A different judge panel is a sensitivity check, not a human substitute.\n"
    )
    print("| Selection | Other judges prefer pick | Human best | Human worst |")
    print("|---|---:|---:|---:|")
    totals = {}
    for g in groups:
        if len(g["cube"]) != 4:
            continue
        x = g["cube"].mean(2)
        (best,) = {*range(4)} - {k for _, k in g["pairs"]}
        (worst,) = {*range(4)} - {i for i, _ in g["pairs"]}
        for name, m in transform(x, selection):
            s = m.mean(1)
            picks = np.flatnonzero(np.abs(s - s.max()) < 1e-9)
            win = np.mean(
                [
                    jp.credit(x[i, j] - x[k, j])
                    for i in picks
                    for j in np.flatnonzero(holdout)
                    for k in range(4)
                    if i != k
                ]
            )
            totals.setdefault(name, []).append(
                [win, np.mean(picks == best), np.mean(picks == worst)]
            )
    for name, obs in totals.items():
        print(
            "| " + name + " | " + " | ".join(f"{v:.1%}" for v in np.mean(obs, 0)) + " |"
        )


def style_control():
    """Test for visual shortcuts using only cached brightness and color statistics."""
    style = json.loads(
        Path("out/judge_bakeoff_356/image_style_features.json").read_bytes()
    )
    keys = sorted(next(iter(style.values())))
    edges = []
    for g in jp.historical():
        if g["context"]["kind"] != "Improve":
            continue
        for i, k in g["preferred"]:
            (a,), (b,) = [g["scores"]["low"][idx] for idx in [i, k]]
            tags = {
                g["reference"]["file_sha256"],
                g["candidates"][i][0]["file_sha256"],
                g["candidates"][k][0]["file_sha256"],
            }
            edges.append(
                {"tags": tags, "diff": [style[a][j] - style[b][j] for j in keys]}
            )
    folds = jp.components(edges)
    X = np.array([r["diff"] for r in edges])
    pred = np.zeros(len(edges))
    for f in set(folds):
        train = X[folds != f]
        scale = np.maximum(np.sqrt(np.mean(train**2, axis=0)), 1e-6)
        z = train / scale
        w = np.linalg.solve(z.T @ z + len(z) * np.eye(z.shape[1]), z.sum(0))
        pred[folds == f] = (X[folds == f] / scale) @ w
    hits = np.array(list(map(jp.credit, pred)))
    print(
        f"\n## Visual shortcut control\n\nSeven brightness and color features alone, held out by {len(set(folds))} reference families on {len(hits)} Improve comparisons. Ridge preference accuracy {hits.mean():.1%}. Equal weight per family {np.mean([hits[folds == f].mean() for f in set(folds)]):.1%}.\n"
    )
    for name, col in zip(keys, X.T):
        print(f"- Higher {name} wins {np.mean(list(map(jp.credit, col))):.1%}")


def main():
    print(
        "# Disagreement replay\n\nHalf credit for ties. RL ratio and best selection only use the 22 crab groups. KL radii stress the judge mixture, with no independence assumption or estimated probability of correctness. Shrink uses squared margin divided by squared margin plus a quarter of weighted judge variance. All arms reuse the same votes.\n"
    )
    style_control()
    for file, panel in [
        ("judge_panel.json", "current"),
        ("judge_panel_seven.json", "swapMini"),
    ]:
        cfg = json.loads(Path(__file__).with_name(file).read_text())
        cfg.pop("panels_file")
        report, groups = jp.run(jp.historical(), **cfg)
        w = np.array([report["weights"][panel].get(n, 0.0) for n in cfg["paths"]])
        print(f"\n## {panel} on {len(groups)} groups\n")
        summarize(groups, w, report["floor"])
        if panel == "swapMini":
            audit(groups, list(cfg["paths"]))
        if panel == "current":
            print("\n## Strict Improve\n")
            summarize([g for g in groups if g["task"] == "Improve"], w, report["floor"])
            f = Path(sys.argv[1]) / "vit.json"
            if f.exists():
                predictions = json.loads(f.read_text())["predictions"]
                by_key = {(r["winner"], r["loser"]): r for r in predictions}
                rows = []
                for g in groups:
                    if g["task"] != "Improve":
                        continue
                    for i, j in g["pairs"]:
                        r = by_key[g["sides"][i][0], g["sides"][j][0]]
                        margin = (g["cube"][i] - g["cube"][j]).mean(1) @ w
                        rows.append(
                            (r["fold"], jp.credit(r["margin"]), jp.credit(margin))
                        )
                a = np.array(rows)
                means = np.mean([a[a[:, 0] == k, 1:].mean(0) for k in set(a[:, 0])], 0)
                print(
                    f"\nMatched {len(rows)} votes. ViT {a[:, 1].mean():.1%}, panel {a[:, 2].mean():.1%}. Equal weight per reference family gives ViT {means[0]:.1%}, panel {means[1]:.1%}."
                )


if __name__ == "__main__":
    main()
