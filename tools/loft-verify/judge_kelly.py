"""Cross-fit joint judge/axis weights and stress selection against judge removal."""

import json
import sys
from pathlib import Path
from statistics import NormalDist

import numpy as np

import judge_panel as jp
from judge_risk import robust


def train(gaps, labels, prior):
    # Each prompt/image component gets equal mass. A large archive of one
    # subject must not determine the scale or the optimal bets.
    _, idx, counts = np.unique(labels, return_inverse=True, return_counts=True)
    mass = 1 / (len(counts) * counts[idx])
    var = np.einsum("i,ima->ma", mass, gaps**2)
    # Shrink noisy scale estimates to the typical spread on that axis.
    scale = np.sqrt(0.75 * var + 0.25 * var.mean(0) + 0.018**2)
    returns = 0.8 * np.tanh(gaps / scale)
    r = returns.reshape(len(mass), -1)
    anchor = np.repeat(prior / gaps.shape[2], gaps.shape[2])
    # Expected log wealth of a mixture of bounded bets. Its Hessian contains
    # cross-terms for every model and axis, including shared mistakes.
    # KL regularization toward the deployed panel prevents extreme allocations.
    strength = 0.15
    w = anchor.copy()
    for _ in range(500):
        gain = r.T @ (mass / (1 + r @ w))
        logits = 0.85 * np.log(w) + 0.15 * (gain / strength + np.log(anchor))
        v = np.exp(logits - logits.max())
        v /= v.sum()
        if np.max(abs(v - w)) < 1e-9:
            break
        w = v
    else:
        raise ValueError("Kelly fit did not converge")
    return scale, w.reshape(scale.shape)


def merge(x, scale, weights):
    d = x[:, None] - x[None, :]
    bets = 0.8 * np.tanh(d / scale)
    shares = weights.sum(1)
    # Tilt the entire judge together. Axes from the same model do not
    # constitute independent corroboration.
    by_judge = np.einsum("ijma,ma->ijm", bets, weights) / shares
    gaps = by_judge @ shares
    stressed = robust(by_judge, shares, 0.02)
    # Use a common centered reward unit. Each row is a candidate versus
    # the field, never a decision made using the human winner.
    center = gaps.mean(1)
    # Winner sensitivity to leaving out a whole judge. Blom's approximation
    # to the expected maximum of n standard normals grows with the search.
    # A sensitivity penalty, not a confidence interval for correlated judges.
    n = len(center)
    z = NormalDist().inv_cdf((n - 0.375) / (n + 0.25))
    per = by_judge.mean(1)
    deleted = (center[:, None] - shares * per) / (1 - shares)
    spread = deleted.std(1) * np.sqrt(len(shares) - 1)
    safe = center - z * spread
    return center, stressed.mean(1), safe - safe.mean()


def differences(scores, groups):
    return np.array(
        [s[i] - s[j] for s, g in zip(scores, groups) for i, j in g["pairs"]]
    )


def score_group(model, candidates):
    """Shared data layout: candidate -> model name -> axis name -> normalized score."""
    if len(candidates) < 2:
        raise ValueError("at least two candidates required")
    names = model["names"]
    axes = sorted(candidates[0][names[0]])
    fit = model["refit"][",".join(axes)]
    if any(
        set(row) != set(names) or any(sorted(a) != axes for a in row.values())
        for row in candidates
    ):
        raise ValueError("mixed axes or judges")
    x = np.array(
        [[[row[n][a] for a in axes] for n in names] for row in candidates], float
    )
    if not np.all((x >= 0) & (x <= 1)):
        raise ValueError("expected normalized scores")
    return {
        name: s.tolist()
        for name, s in zip(
            ["kelly", "kl", "winner_penalty"],
            merge(x, np.array(fit["scale"]), np.array(fit["weights"])),
        )
    }


def sensitivity(groups, predictions):
    # Delete one four-way set at a time, keeping the held-out fits fixed.
    idx = [i for i, g in enumerate(groups) if len(g["sides"]) == 4]

    def gaps(k, i):
        s = predictions[k][i]
        return [
            (s[a] - s[b]) / np.hypot(s.std(ddof=1), 0.018)
            for a, b in groups[i]["pairs"]
        ]

    def ratio(x):
        return x.mean() / x.std(ddof=1)

    x, y = [np.array([gaps(k, i) for i in idx]) for k in ["Current", "Kelly"]]
    delta = [
        ratio(np.delete(y, t, 0)) - ratio(np.delete(x, t, 0)) for t in range(len(x))
    ]
    print(
        f"\nDropping one four-way set at a time gives a Kelly minus current ratio change of {min(delta):+.3f} to {max(delta):+.3f}."
    )
    draws = np.random.default_rng(18).integers(len(x), size=(3000, len(x)))

    def boot(z):
        m = z[draws].reshape(len(draws), -1)
        return m.mean(1) / np.maximum(m.std(axis=1, ddof=1), 1e-12)

    lo, hi = np.quantile(boot(y) - boot(x), [0.025, 0.975])
    print(
        f"\nResampling whole sets within the subject gives {lo:+.3f} to {hi:+.3f} (95% exploratory interval)."
    )


def crossfit(groups, names, baseline, reference=None):
    ids = jp.components(groups)
    base = np.array([baseline.get(n, 0.0) for n in names])
    base = base / base.sum()
    # Give new entrants positive starting mass while keeping the baseline exact.
    prior = 0.8 * base + 0.2 / len(names)
    raw = [g["cube"].mean(2) @ base for g in groups]
    reference = raw if reference is None else reference
    labels = np.repeat(ids, [len(g["pairs"]) for g in groups])
    folds = np.unique(ids)
    if len(folds) < 5:
        raise ValueError("Need at least five independent prompt families")
    arms = ["Current", "Scale only", "Kelly", "Kelly + KL", "Kelly + winner penalty"]
    predictions = {k: [None] * len(groups) for k in arms}
    brier = {k: [] for k in arms}
    models = {}
    for fold in [
        *np.array_split(np.random.default_rng(42).permutation(folds), 5),
        None,
    ]:
        test = np.isin(ids, fold) if fold is not None else np.zeros(len(groups), bool)
        fitted = {k: list(raw) for k in arms}
        for axes in sorted({tuple(g["axes"]) for g in groups}):
            selection = np.array([tuple(g["axes"]) == axes for g in groups])
            fit = np.flatnonzero(selection & ~test)
            train_labels = np.array([ids[t] for t in fit for _ in groups[t]["pairs"]])
            if len(set(train_labels)) < 3:
                raise ValueError(
                    f"insufficient independent training prompts for {axes}"
                )
            X = np.array(
                [
                    groups[t]["cube"][i] - groups[t]["cube"][j]
                    for t in fit
                    for i, j in groups[t]["pairs"]
                ]
            )
            scale, w = train(X, train_labels, prior)
            if fold is None:
                models[",".join(axes)] = {
                    "axes": axes,
                    "scale": scale.tolist(),
                    "weights": w.tolist(),
                    "judge_mass": dict(zip(names, w.sum(1))),
                }
                continue
            for t in np.flatnonzero(selection):
                x = groups[t]["cube"]
                fitted["Scale only"][t] = (x / scale).mean(2) @ base
                (
                    fitted["Kelly"][t],
                    fitted["Kelly + KL"][t],
                    fitted["Kelly + winner penalty"][t],
                ) = merge(x, scale, w)
        if fold is None:
            break
        train_edges = ~np.isin(labels, fold)
        ref = differences(reference, groups)[train_edges]
        for name, values in fitted.items():
            d = differences(values, groups)
            # Restore training-only margin RMS before comparing a fixed RL floor.
            ratio = np.linalg.norm(ref) / max(np.linalg.norm(d[train_edges]), 1e-10)
            for t in np.flatnonzero(test):
                predictions[name][t] = ratio * values[t]
            slopes = np.arange(0, 61)
            errors = (
                1 / (1 + np.exp(np.clip(slopes[:, None] * d[None, :] * ratio, -60, 60)))
            ) ** 2
            slope = errors[:, train_edges].mean(1).argmin()
            brier[name].extend(errors[slope, ~train_edges])
    return predictions, brier, models, labels, folds


def benchmark(cfg, out, within_improve=False):
    rows = (
        jp.historical()
        if cfg["panels_file"] == "historical"
        else json.loads(Path(cfg["panels_file"]).read_bytes())
    )
    if within_improve:
        # This trial explicitly measures same-subject transfer to other references.
        rows = [r for r in rows if r["context"]["kind"] == "Improve"]
        for r in rows:
            r["context"]["prompt"] = r["reference"]["file_sha256"]
    names = list(cfg["paths"])
    keys = {k for row in rows for side in row["scores"]["low"] for k in side}
    groups = jp.prepare(rows, [jp.load_arm(v, keys)[0] for v in cfg["paths"].values()])
    predictions, brier, models, labels, folds = crossfit(
        groups, names, next(iter(cfg["panels"].values()))
    )
    print(
        f"\n{len(names)} judges, {len(labels)} votes, {len(folds)} independent prompt/image families\n"
    )
    print(
        "| Rule | Agreement | Prompt mean | Best | RL ratio | Brier | Paired change, 95% pp |"
    )
    print("|---|---:|---:|---:|---:|---:|---:|")
    _, idx, count = np.unique(labels, return_inverse=True, return_counts=True)
    draws = np.random.default_rng(42).multinomial(
        len(folds), np.ones(len(folds)) / len(folds), 3000
    )
    results = {}
    for name, s in predictions.items():
        merged = [
            dict(g, cube=x[:, None, None], axes=["overall"]) for g, x in zip(groups, s)
        ]
        m, h = jp.evaluate(merged, np.ones((len(groups), 1)), 0.018)
        hits = np.concatenate(h)
        if name == "Current":
            basehits = hits
        delta = draws @ np.bincount(idx, weights=hits - basehits) / (draws @ count)
        lo, hi = np.quantile(delta, [0.025, 0.975]) * 100
        m.update(brier=float(np.mean(brier[name])), delta95_pp=[lo, hi])
        results[name] = m
        print(
            f"| {name} | {m['agreement']:.2%} | {m['macro']:.2%} | {m['best']:.1%} | {m['rl_ratio']:.3f} | {m['brier']:.4f} | {lo:+.1f} to {hi:+.1f} |"
        )
    sensitivity(groups, predictions)
    out.write_text(
        json.dumps(
            {"names": names, "refit": models, "held_out": results},
            indent=2,
            allow_nan=False,
        )
    )
    for r in models.values():
        print(
            "\n"
            + str(len(r["axes"]))
            + " axes, full refit • "
            + " · ".join(f"{n} {v:.1%}" for n, v in r["judge_mass"].items())
        )


if __name__ == "__main__":
    root = Path(sys.argv[1])
    cfg = json.loads(Path(__file__).with_name("judge_panel.json").read_bytes())
    print(
        "# Judge portfolios\n\nHeld-out components, with no shared prompts or candidate hashes. Best and RL ratio use only four-way crab comparisons. Lower Brier is better. Confidence intervals condition on predictions. Each model setting is an arm. Settings from the same model can share errors."
    )
    benchmark(cfg, root / "kelly3.json")
    for name, arm in [
        ("Small e0", "inkling2_small_e0"),
        ("Mini e.2", "inkling2_mini_e02"),
        ("Qwen4 low", "qwen4_35b_low"),
    ]:
        cfg["paths"][name] = ["out/judge_bakeoff_356/arms/" + arm]
    benchmark(cfg, root / "kelly6.json")

    print(
        "\n## Within-crab Improve only, grouped by original reference instead of prompt. Prompt mean here means reference mean. Exploratory only."
    )
    cfg = json.loads(Path(__file__).with_name("judge_panel_seven.json").read_bytes())
    benchmark(cfg, root / "kelly7_improve.json", True)
