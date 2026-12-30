# /// script
# requires-python = ">=3.11"
# dependencies = ["numpy"]
# ///
"""Check the working mesh before and after a change to the displaced contact surface."""
import argparse
import json
from pathlib import Path

import numpy as np

from crossing import SCENE, read, warm


def lining(port, live, time):
    def sample(name, width):
        return read(port, name, live=live, t=time).reshape(-1, width)

    xyz = sample("Shell", 8)[:577*241, :3].reshape(577, 241, 3)
    seam = np.linalg.norm(xyz[:, 0] - xyz[:, -1], axis=1)
    points = sample("SheetPoints", 8).astype(float)
    area, source = points[:, 3:4], points[:, 4:7]
    blurred = sample("SheetBlur", 4)[:, :3]
    energy = (area * source).sum(axis=0)
    drift = abs((area * blurred).sum(axis=0) / energy - 1)
    rows, cols = np.indices((144, 240)).reshape(2, -1)
    i = (rows+416)*241+cols
    light = sample("VertexLamps", 16)
    first = sample("MeshFirst", 12)[i].astype(float)
    second = sample("MeshSecond", 4)[i, :3]
    b = live.get("bounces", 2.)
    front = (first[:, 4:7] + .83*first[:, 8:11])*np.clip(b, 0, 1) + second*np.clip(b-1, 0, 1)

    def predict(pitch):
        # The two charts have different numbers of rows per metre.
        y = 400 - rows*(27/160)/pitch
        j = np.floor(y).astype(int)*241+cols
        frac = (y % 1)[:, None]
        outside = light[j]*(1-frac) + light[j+241]*frac
        path = np.linalg.norm(points[:, :3] - outside[:, :3], axis=1, keepdims=True)
        back = outside[:, 11:12]*[2.97, 2.23, 1.51]*np.exp(
            -live["absorption"]*path*[.845, 2.56, 4.72])
        return (.826*back + .61*front)*[1., .315, .166]*points[:, 7:8], path[:, 0]

    match, path = predict((192+9)/400)
    old, old_path = predict((55+9)/400)
    pad = points[:, 7] > .5
    report = dict(time=time, seam_m=float(seam.max()), relative_energy_error=drift.tolist(),
                  old_residual=float(abs(old-source).max()), residual=float(abs(match-source).max()),
                  median_pad_path_m=float(np.median(path[pad])),
                  old_median_pad_path_m=float(np.median(old_path[pad])))
    tests = {"seam": seam.max() < .0001, "backing": report["residual"] < 2.e-5,
             "control detectable": report["old_residual"] > .0001,
             "conservation": drift.max() < 2.e-5,
             "no overshoot": blurred.min() >= -1.e-6 and
             (blurred.max(axis=0) <= source.max(axis=0)+1.e-6).all()}
    return report, tests


def replay(port, live):
    t = 2.4375
    def stamp(p):
        return read(port, "FlightStamp", live=p, t=t).reshape(-1, 4)[9, 0]

    stamp(live)
    get = lambda p: read(port, "Roof", live=p, t=t)
    initial = get(live)
    optical = stamp(live | dict(relief_light=0, cuticle_detail=0))
    flat = live | dict(relief_m=0)
    dirty = stamp(flat)
    changed = np.count_nonzero(initial != get(flat))
    restored = stamp(live)
    delta = np.count_nonzero(initial != get(live))
    # Keep the smaller displacement enabled throughout this round trip.
    plain = live | dict(scutes=0)
    raised = live | dict(scutes=1)
    before = get(plain)
    up = stamp(raised)
    scute_delta = np.count_nonzero(before != get(raised))
    down = stamp(plain)
    reset = np.count_nonzero(before != get(plain))
    return dict(changed_roof_words=int(changed), replay_error_words=int(delta),
                scute_words=int(scute_delta), scute_reset_error=int(reset)), {
        "scutes invalidate in both directions": up == down == 1,
        "shields alter support": scute_delta > 0, "scutes reset exactly": reset == 0,
        "optics reuse contact": optical == 0, "topography invalidates contact": dirty == restored == 1,
        "relief reaches supported sand": changed > 0, "repeatable contact": delta == 0}


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("folder", type=Path)
    parser.add_argument("--plan", type=Path, default=Path("scenes/salt_maw/saltwind.json"))
    args = parser.parse_args()
    plan = json.loads(args.plan.read_text())
    live = plan["live"] | dict(samples=1, subframe=1, subpixel=0)
    args.folder.mkdir(exist_ok=True, parents=True)
    results, checks = {}, {}
    with warm(args.folder, SCENE, "256x128") as port:
        for frame in (28, 46):
            report, tests = lining(port, live, plan["shots"][0]["start"]+(frame+.5)/plan["fps"])
            results[frame] = report
            checks.update({f"F{frame} {k}": bool(v) for k, v in tests.items()})
        report, tests = replay(port, live)
        results["replay"] = report
        checks.update({k: bool(v) for k, v in tests.items()})
    results["checks"] = checks
    data = json.dumps(results, indent=2, allow_nan=False)
    print(data)
    (args.folder/"skin.json").write_text(data+"\n")
    if not all(checks.values()):
        raise SystemExit("Failed skin audit")
