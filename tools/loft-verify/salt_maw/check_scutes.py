# /// script
# requires-python = ">=3.11"
# dependencies = ["numpy"]
# ///
"""Compare two Salt Maw directories exported with negative.py --pose 28 46 110."""
import argparse
import json
from pathlib import Path

import numpy as np


def pose(folder, frame):
    def read(name, shape):
        path = folder / f"{name}-{frame}.bin"
        if path.stat().st_size != 4 * np.prod(shape):
            raise ValueError(f"Wrong size for {path}, expected {shape} float32 values")
        data = np.fromfile(path, dtype="<f4").reshape(shape)
        if not np.isfinite(data).all():
            raise ValueError(f"Nonfinite values in {path}")
        return data

    shell = read("Shell", (220826, 8))[:577*241].reshape(577, 241, 8)
    # The first outer row converges at the tail. Omit that strip before
    # comparing neighbouring faces so the pole cannot cast a spurious vote.
    return shell[1:, :, :3].astype(float), read("ViewFrame", (6, 4)), read("BedCut", (193, 257))


def faces(p):
    # Use the two triangles actually submitted in draw.wgsl, split on BC.
    a, b, c, d = p[:-1, :-1], p[:-1, 1:], p[1:, :-1], p[1:, 1:]
    cross = np.stack((np.cross(b-a, c-a), np.cross(c-d, b-d)), axis=2)
    area2 = np.linalg.norm(cross, axis=-1)
    n = cross / np.maximum(area2[..., None], 1e-12)
    first, second = n[:, :, 0], n[:, :, 1]
    # Each triangle has a diagonal, meridional and transverse neighbour.
    # Wrap columns only. The end rows have no neighbour beyond the chart.
    cosines = np.ones_like(n)
    cosines[..., 0] = (first * second).sum(axis=-1, keepdims=True)
    across = (first * np.roll(second, 1, axis=1)).sum(axis=-1)
    cosines[:, :, 0, 1] = across
    cosines[:, :, 1, 1] = np.roll(across, -1, axis=1)
    along = (first[1:] * second[:-1]).sum(axis=-1)
    cosines[1:, :, 0, 2] = along
    cosines[:-1, :, 1, 2] = along
    return area2, n, cosines


def compare(control, candidate, frame):
    p, view, bed = pose(control, frame)
    q, new_view, new_bed = pose(candidate, frame)
    a, n, old = faces(p)
    b, m, new = faces(q)
    turn = (n*m).sum(axis=-1)
    ratio = b / np.maximum(a, 1e-12)
    # Large rotations relative to the old normal are possible on an
    # intact crest. Flag a reversal only when the triangle also starts
    # opposing most neighbours, or folds back across a previously acute
    # join by more than 150 degrees. These are local tests, not a global
    # self-intersection proof.
    majority = ((new < 0).sum(axis=-1) >= 2) & ((old < 0).sum(axis=-1) < 2)
    folded = ((new < -np.sqrt(.75)) & (old >= 0)).any(axis=-1)
    reversed_face = (turn < 0) & (majority | folded)
    collapsed = (b <= 1e-10) | (ratio < .02)
    suspect = reversed_face | collapsed
    seam_mm = 1000 * np.linalg.norm(q[:, 0]-q[:, -1], axis=-1).max()
    displacement = np.linalg.norm(q[:, :-1]-p[:, :-1], axis=-1)
    zones = {}
    for name, start, stop in (("shaft", 1, 365), ("collar", 365, 400),
                              ("roll", 400, 416), ("lining", 416, 576)):
        rows = slice(start-1, stop-1)
        # Counting only the first half of each quad visits every edge once.
        bends = [int((x[rows, :, 0] < -.5).sum()) for x in (old, new)]
        zones[name] = dict(p95_shift_cm=round(100*float(np.percentile(displacement[rows], 95)), 2),
                           turns_over_90=int((turn[rows] < 0).sum()),
                           bends_over_120_before_after=bends,
                           min_area_ratio=round(float(ratio[rows].min()), 5))

    examples = []
    for r, col, half in np.argwhere(suspect)[:6].tolist():
        k = (r, col, half)
        examples.append(dict(row=r+1, column=col, half=half,
                             turn_deg=round(float(np.degrees(np.arccos(np.clip(turn[k], -1, 1)))), 1),
                             area_ratio=round(float(ratio[k]), 5),
                             neighbour_cosines=np.round(new[k], 3).tolist()))
    checks = dict(same_camera=bool(np.array_equal(view, new_view)), seam_closed=bool(seam_mm < .1),
                  control_has_area=bool((a > 1e-10).all()), no_collapse=not collapsed.any(),
                  no_new_local_reversal=not reversed_face.any())
    return dict(checks=checks, seam_mm=round(float(seam_mm), 5),
                bed_clearance_sign_changes=int(((bed < 0) != (new_bed < 0)).sum()),
                collapsed=int(collapsed.sum()), new_local_reversals=int(reversed_face.sum()),
                examples=examples, zones=zones)


if __name__ == "__main__":
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("control", type=Path)
    cli.add_argument("candidate", type=Path)
    args = cli.parse_args()
    frames = {i: compare(args.control, args.candidate, i) for i in (28, 46, 110)}
    passed = all(all(result["checks"].values()) for result in frames.values())
    print(json.dumps(dict(passed=passed, frames=frames), allow_nan=False, indent=2))
    raise SystemExit(0 if passed else 1)
