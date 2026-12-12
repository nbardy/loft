#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.10"
# dependencies = ["numpy", "pillow", "scipy"]
# ///
# SPDX-License-Identifier: Apache-2.0
"""Fit bounded geometry parameters to registered ink-on-paper silhouettes with loft-tools."""
import argparse
import json
import math
import subprocess
import tempfile
import urllib.error
import urllib.request
from contextlib import contextmanager
from pathlib import Path

import numpy as np
from PIL import Image
from scipy.ndimage import binary_erosion
from scipy.spatial import cKDTree

ROOT = Path(__file__).resolve().parents[2]


def ink(path, size):
    with Image.open(path) as image:
        if image.size != size:
            raise ValueError(f"{path}: expected {size}, got {image.size}")
        mask = np.asarray(image.convert("L")) < 128
    if not mask.any() or mask.all():
        raise ValueError(f"{path}: empty or solid silhouette, check framing and Normal AOV")
    return mask


def contour(mask):
    return cKDTree(np.argwhere(mask & ~binary_erosion(mask))[:, ::-1])


def error(reference, candidate, view):
    """Equal weight to each contour direction. Scale by the reference's longest side."""
    if any(not candidate[y, x] for x, y in view.get("inside", ())):
        return math.inf
    if any(candidate[y, x] for x, y in view.get("outside", ())):
        return math.inf
    edge = contour(candidate)
    distance = (reference.query(edge.data)[0].mean() + edge.query(reference.data)[0].mean()) / 2
    if view.get("landmarks"):
        distance += edge.query(view["landmarks"])[0].mean()
    return float(distance / (1 + np.ptp(reference.data, axis=0).max()))


def climb(start, bounds, levels, score):
    current = start.copy()
    best = score(current)
    if not math.isfinite(best):
        raise ValueError("initial parameters violate a fit-view constraint")
    for level in range(levels):
        for name, (lo, _, hi) in bounds.items():
            step = (hi - lo) / (4 * 2**level)
            # At the coarsest scale a start on one bound may need four steps to reach the other.
            for _ in range(4 if level == 0 else 1):
                center = current[name]
                for value in (max(lo, center - step), min(hi, center + step)):
                    trial = current | {name: value}
                    loss = score(trial)
                    if loss < best:
                        current, best = trial, loss
                if current[name] == center:
                    break
    return current


def validate(spec):
    params, sculpt = spec["params"], spec.get("sculpt", {})
    if not params or params.keys() & sculpt.keys():
        raise ValueError("provide nonempty params and disjoint optional sculpt controls")
    bounds = params | sculpt
    for name, (lo, start, hi) in bounds.items():
        if not (math.isfinite(lo) and math.isfinite(hi) and lo < hi and lo <= start <= hi):
            raise ValueError(f"invalid [low, start, high] for {name}")
    w, h = spec["size"]
    if any(type(n) is not int or n < 64 for n in (w, h)):
        raise ValueError("size must be two integer dimensions of at least 64 pixels")
    views = spec["views"]
    if any(type(v.get("holdout", False)) is not bool for v in views):
        raise ValueError("holdout must be boolean")
    if not 0 < sum(v.get("holdout", False) for v in views) < len(views):
        raise ValueError("need both fit and held-out views")
    poses = set()
    for v in views:
        if not math.isfinite(v["t"]) or v["t"] in poses:
            raise ValueError("use distinct finite view times")
        poses.add(v["t"])
        for key in ("inside", "outside", "landmarks"):
            for x, y in v.get(key, ()):
                if type(x) is not int or type(y) is not int or not (0 <= x < w and 0 <= y < h):
                    raise ValueError(f"{key} must be in-frame pixel coordinates")
    if "target" in spec:
        target = spec["target"]
        if target.keys() != bounds.keys() or any("mask" in v for v in views):
            raise ValueError("synthetic target needs every control and no external masks")
        for name, (lo, _, hi) in bounds.items():
            if not lo <= target[name] <= hi:
                raise ValueError(f"target {name} outside bounds")
    elif any(not v.get("mask") for v in views):
        raise ValueError("provide a mask per view or a synthetic target")
    return {k: triple[1] for k, triple in bounds.items()}


@contextmanager
def server(executable, scene, size, port):
    # Give the fit a private server so cache resets never affect an interactive session.
    with tempfile.TemporaryDirectory(prefix="loft-fit-") as temp:
        cmd = [str(executable), "serve", str(scene), "--out-dir", temp,
               "--size", size, "--port", str(port)]
        process = subprocess.Popen(cmd, stdout=subprocess.PIPE, text=True)
        try:
            if not any(line.startswith("{") and json.loads(line).get("ready")
                       for line in process.stdout):
                raise RuntimeError("loft-tools exited before readiness")

            def post(route, body):
                req = urllib.request.Request(f"http://127.0.0.1:{port}/{route}",
                                             json.dumps(body, allow_nan=False).encode(),
                                             {"Content-Type": "application/json"})
                try:
                    with urllib.request.urlopen(req, timeout=90) as reply:
                        return json.load(reply)
                except urllib.error.HTTPError as exc:
                    raise RuntimeError(exc.read().decode()) from exc

            cached = set()

            def render(t, values, channel, path):
                # Stage 0 bounds depend on geometry. Recompile with set, then reuse across
                # views. The server retains every override until reload, including GPU tables.
                key = tuple(values.items())
                if key not in cached and len(cached) >= 4:
                    if not post("reload", {}).get("reloaded"):
                        raise RuntimeError("scene reload failed")
                    cached.clear()
                cached.add(key)
                body = dict(t=t, set=values, size=size, aov=[channel], audit_hdr=0, out=str(path.resolve()))
                result = post("render", body)
                if result["status"] != "ok" or result["metrics"]["warnings"]:
                    raise RuntimeError(f"unreliable render: {result}")

            yield render, Path(temp) / "candidate.png"
        finally:
            if process.poll() is None:
                process.terminate()
            process.wait()


def fit(spec, base, out, levels, render, scratch):
    start = validate(spec)
    size = tuple(spec["size"])
    views = spec["views"]
    refs = []
    for i, view in enumerate(views):
        if "target" in spec:
            path = out / f"target_{i}.png"
            render(view["t"], spec["target"], "silhouette", path)
        else:
            path = base / view["mask"]
        refs.append(contour(ink(path, size)))

    cache = {}

    def evaluate(i, values):
        key = i, tuple(values.items())
        if key not in cache:
            render(views[i]["t"], values, "silhouette", scratch)
            cache[key] = error(refs[i], ink(scratch, size), views[i])
        return cache[key]

    train = [i for i, v in enumerate(views) if not v.get("holdout")]
    test = [i for i in range(len(views)) if i not in train]

    def score(values):
        return sum(evaluate(i, values) for i in train) / len(train)

    stages = {"initial": start}
    stages["fit"] = climb(start, spec["params"], levels, score)
    if spec.get("sculpt"):
        stages["sculpt"] = climb(stages["fit"], spec["sculpt"], levels, score)

    # Freeze every stage before looking at any held-out score. Never select on test data.
    report = {}
    for stage, values in stages.items():
        scores = [evaluate(i, values) for i in range(len(views))]
        for i, view in enumerate(views):
            render(view["t"], values, "clay", out / f"{stage}_{i}.webp")
        report[stage] = dict(set=values, train=score(values),
                             per_view=[s if math.isfinite(s) else None for s in scores],
                             holdout_constraints_ok=all(math.isfinite(scores[i]) for i in test))
    return dict(source="synthetic" if "target" in spec else "masks", levels=levels,
                silhouette_evaluations=len(cache), holdout_indices=test, stages=report)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("spec", type=Path)
    parser.add_argument("--out", type=Path, required=True)
    parser.add_argument("--tools", type=Path, default=ROOT / "target/lab/loft-tools")
    parser.add_argument("--port", type=int, default=7796)
    parser.add_argument("--levels", type=int, default=3)
    args = parser.parse_args()
    if not 1 <= args.levels <= 12:
        parser.error("--levels must be 1..12")
    spec = json.loads(args.spec.read_text())
    validate(spec)
    args.out.mkdir(parents=True, exist_ok=True)
    scene = (args.spec.parent / spec["scene"]).resolve(strict=True)
    with server(args.tools, scene, "%dx%d" % tuple(spec["size"]), args.port) as (render, scratch):
        report = fit(spec, args.spec.parent, args.out, args.levels, render, scratch)
    text = json.dumps(report, indent=2, allow_nan=False)
    (args.out / "fit.json").write_text(text + "\n")
    print(text)


if __name__ == "__main__":
    main()
