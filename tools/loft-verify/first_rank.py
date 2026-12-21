#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.10"
# dependencies = []
# ///
"""Regression for a moving collider passing through a posed body without waking it.

Run with tools/gpu_lock.sh uv run --script tools/loft-verify/first_rank.py.
Dump actual GPU tables. Repeating at three cadences catches a projection made
against the last pose of a frame instead of the current substep.
"""
import argparse
import json
import math
import struct
import subprocess
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SCENE = "scenes/fired_hearth/first_rank.loft"
BONES = [(0, 1), (1, 2), (1, 3), (3, 4), (1, 5), (5, 6), (0, 7), (7, 8), (0, 9), (9, 10), (6, 11)]


def take(tools, fps, offset):
    count = 3 * fps + 1
    with tempfile.TemporaryDirectory(prefix="loft-rank-") as tmp:
        state, nodes = (Path(tmp) / f"{key}.f32" for key in ("state", "nodes"))
        subprocess.run([tools, "dump", SCENE, "--stream", "--skip-render", "--size", "96x54",
                        "--frames", str(count), "--fps", str(fps), "--live", f"lateral={offset}",
                        "--table", f"RagdollState={state}", "--table", f"RagdollNodes={nodes}"],
                       check=True, cwd=ROOT, stdout=subprocess.DEVNULL)
        stamps = list(struct.iter_unpack("<4f", state.read_bytes()))
        points = list(struct.iter_unpack("<8f", nodes.read_bytes()))
    assert len(stamps) == 3 * count and len(points) == 36 * count
    assert all(math.isfinite(v) for row in stamps + points for v in row)
    rows = []
    for body in range(3):
        live = [s[1] > 0.5 for s in stamps[body::3]]
        assert live == sorted(live), "active body reverted to animation"
        start = live.index(True) if any(live) else None
        poses = [points[i:i + 12] for i in range(body * 12, len(points), 36)]
        lengths = [math.dist(poses[0][i][:3], poses[0][j][:3]) for i, j in BONES]
        errors = [abs(math.dist(p[i][:3], p[j][:3]) - d) for p in poses for (i, j), d in zip(BONES, lengths)]
        speeds = [math.hypot(*v[4:7]) for p in poses for v in p]
        assert all(p == poses[0] for p in poses[:start]), "unstruck pose drifted"
        rows.append(dict(wake_s=round(start / fps, 5) if start is not None else None,
                         max_bone_error_m=round(max(errors), 5), max_speed_m_s=round(max(speeds), 3),
                         chest_y_m=round(poses[-1][1][1], 3),
                         final_speed_m_s=round(max(speeds[-12:]), 3)))
    return rows


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--tools", type=Path, default=ROOT / "target/lab/loft-tools")
    ap.add_argument("--json", type=Path)
    args = ap.parse_args()
    runs = {str(hz): take(args.tools.resolve(), hz, 0.0) for hz in (24, 30, 60)}
    clear = take(args.tools.resolve(), 30, -3.0)
    report = json.dumps(dict(rates=runs, shifted=clear), indent=2) + "\n"
    print(report, end="")
    if args.json:
        args.json.write_text(report)
    assert all(b["wake_s"] is None for b in clear), "moving the leg clear still caused a fall"
    for i in (0, 1):
        hits = [rows[i]["wake_s"] for rows in runs.values()]
        assert None not in hits and max(hits) - min(hits) <= 1 / 24, "first contact varies by over a frame"
    for rows in runs.values():
        assert rows[0]["wake_s"] < rows[1]["wake_s"] and rows[2]["wake_s"] is None
        assert rows[0]["chest_y_m"] < 0.5, "the direct hit did not knock the body down"
        assert all(row["max_bone_error_m"] < 0.04 and row["max_speed_m_s"] < 20 for row in rows)
    print("first rank passed")


if __name__ == "__main__":
    main()
