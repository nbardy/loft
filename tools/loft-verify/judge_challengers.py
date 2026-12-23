"""Compare candidate panels on identical accepted votes and equal reward scales."""

import json
import sys
from pathlib import Path

import numpy as np

import judge_panel as jp
from judge_kelly import crossfit


def gap_samples(groups, scores):
    rows = []
    for g, s in zip(groups, scores, strict=True):
        if len(s) == 4:
            rows.append(
                [(s[i] - s[j]) / np.hypot(s.std(ddof=1), 0.018) for i, j in g["pairs"]]
            )
    rows = np.array(rows)
    draws = np.random.default_rng(137).integers(len(rows), size=(5000, len(rows)))
    samples = rows[draws].reshape(len(draws), -1)
    return samples.mean(1) / np.maximum(samples.std(1, ddof=1), 1e-9)


def main(root):
    cfg = json.loads(Path(__file__).with_name("judge_panel.json").read_bytes())
    paths = cfg["paths"]
    for n, arm in [
        ("DeepSeek", "deepseek_v41_flash_nothink"),
        ("GLM", "glm53_flash_low"),
    ]:
        paths[n] = [str(root / "arms" / arm)]
    rows = jp.historical()
    keys = {k for r in rows for side in r["scores"]["low"] for k in side}
    arms, meta = zip(*(jp.load_arm(v, keys) for v in paths.values()))
    groups = jp.prepare(rows, arms)
    if any(a["accepted"] + a["failed_calls"] < len(keys) for a in meta):
        raise ValueError("incomplete collection; finish the matched backfill first")
    other = [
        i
        for i, g in enumerate(groups)
        if g["prompt"] != "a crab" and len(g["cube"]) == 2
    ]
    reference = [g["cube"][:, :3].mean(2) @ np.array([0.5, 0.25, 0.25]) for g in groups]
    variants = {
        "Live": [2, 1, 1, 0, 0],
        "DS for Small": [0, 1, 1, 2, 0],
        "GLM for Small": [0, 1, 1, 0, 2],
        "DS for Mini": [2, 0, 1, 1, 0],
        "GLM for Mini": [2, 0, 1, 0, 1],
        "Qwen4 DS": [0, 0, 1, 1, 0],
        "Qwen4 GLM": [0, 0, 1, 0, 1],
        "DS GLM": [0, 0, 0, 1, 1],
        "Qwen4 DS GLM": [0, 0, 1, 1, 1],
        "All five": [1, 1, 1, 1, 1],
    }
    print("# Matched teacher replacements\n")
    print(
        f"{sum(len(g['pairs']) for g in groups)} preferences across {len(set(jp.components(groups)))} independent components. All four-way signal estimates are from {sum(len(g['cube']) == 4 for g in groups)} crab sets. Other signal uses {len(other)} non-crab two-way sets separately. Each signal is the mean human-oriented score gap after within-group GDPO normalization divided by its sample SD. Intervals resample whole sets within this subject. DS means DeepSeek. All methods use the same training-fold RMS target before GDPO. Brier is lower for better probability estimates. This sweep is exploratory.\n"
    )
    print(
        "| Panel | Rule | Four-way | Δ vs live, 95% | Other signal | Agreement | Prompt mean | Best | Brier |"
    )
    print("|---|---|---:|---:|---:|---:|---:|---:|---:|")
    result = {}
    for label, v in variants.items():
        selected = np.flatnonzero(v)
        names = [list(paths)[i] for i in selected]
        data = [dict(g, cube=g["cube"][:, selected, :]) for g in groups]
        pred, brier, models, _, _ = crossfit(
            data, names, dict(zip(paths, v)), reference
        )
        result[label] = {"names": names, "refit": models, "held_out": {}}
        for name in ["Current", "Kelly", "Kelly + KL", "Kelly + winner penalty"]:
            scores = pred[name]
            merged = [
                dict(g, cube=x[:, None, None], axes=["overall"])
                for g, x in zip(groups, scores)
            ]
            m, _ = jp.evaluate(merged, np.ones((len(groups), 1)), 0.018)
            gaps = np.array(
                [
                    (scores[i][a] - scores[i][b])
                    / np.hypot(scores[i].std(ddof=1), 0.018)
                    for i in other
                    for a, b in groups[i]["pairs"]
                ]
            )
            m["other_signal"] = float(gaps.mean() / gaps.std(ddof=1))
            m["other_agreement"] = float(np.mean(list(map(jp.credit, gaps))))
            samples = gap_samples(groups, scores)
            if label == "Live" and name == "Current":
                baseline = samples
            lo, hi = np.quantile(samples - baseline, [0.025, 0.975])
            m.update(brier=float(np.mean(brier[name])), delta_signal95=[lo, hi])
            rule = "Fixed" if name == "Current" else name
            result[label]["held_out"][rule] = m
            print(
                f"| {label} | {rule} | {m['rl_ratio']:.3f} | {lo:+.3f} to {hi:+.3f} | {m['other_signal']:.3f} | {m['agreement']:.1%} | {m['macro']:.1%} | {m['best']:.1%} | {m['brier']:.4f} |",
                flush=True,
            )
    (root / "comparison.json").write_text(
        json.dumps(
            {"coverage": dict(zip(paths, meta)), "panels": result},
            indent=2,
            allow_nan=False,
        )
    )


if __name__ == "__main__":
    main(Path(sys.argv[1]))
