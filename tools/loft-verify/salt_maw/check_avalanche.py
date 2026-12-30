# /// script
# requires-python = ">=3.11"
# dependencies = ["numpy", "pillow"]
# ///
"""Compare the opening with and without surface tracers and redirected spray."""
import argparse
import json
from pathlib import Path

import numpy as np
from PIL import Image

from crossing import read
from sweep import SCENE, post, warm

SIZE = "256x128"


def placement(port, params, slots, points, cover, contact):
    # Check the actual diagonal on the deformed mesh. Bilinear height
    # would report buried grains on a steep or partially clipped face.
    mesh = read(port, "Shell", **params).reshape(-1, 8)[150721:200322].reshape(193, 257, 8)
    cut = read(port, "BedCut", **params).reshape(193, 257)
    floor = np.stack((mesh[..., 1], cut), axis=-1).astype(float)
    x, y, z = points[:, :3].astype(float).T
    xx, zz = mesh[0, :, 0], mesh[:, 0, 2]
    i, j = np.searchsorted(xx, x)-1, np.searchsorted(zz, z)-1
    if ((i < 0) | (i >= 256) | (j < 0) | (j >= 192)).any():
        raise ValueError("Tracer escaped terrain mesh")
    u = ((x-xx[i])/np.diff(xx)[i])[:, None]
    v = ((z-zz[j])/np.diff(zz)[j])[:, None]
    a, b, c, d = floor[j, i], floor[j, i+1], floor[j+1, i], floor[j+1, i+1]
    height, retained = np.where(u+v <= 1, a+(b-a)*u+(c-a)*v, d+(c-d)*(1-u)+(b-d)*(1-v)).T
    hop = y-height
    # Invert the six-tick slot rotation independently of grain position.
    # A still cell with only incoming flux cannot issue a new tracer.
    rank, cell = divmod(5651*slots % 73728, 3072)
    last = int(24*params["t"])
    k = last - (last-rank//4) % 6
    now, prior = cover[k, cell], cover[k-1, cell]
    west = np.where(cell % 64 > 0, cover[k, cell-1, 1], 0.)
    north = np.where(cell >= 64, cover[k, cell-64, 2], 0.)
    outward = (now[:, 1:3] > 0).any(axis=1) | (west < 0) | (north < 0)
    falling = contact[k-1, cell, 2]-contact[k, cell, 2] > now[:, 3]-prior[:, 3]
    return dict(min_hop_m=float(hop.min()), max_hop_m=float(hop.max())), {
        "over retained triangles": (retained >= -5e-5).all(),
        "ballistic clearance": hop.min() >= .009-5e-5 and hop.max() <= .009+4.905*(.205/2)**2+5e-5,
        "mobile donors": ((contact[k, cell, 3] > 0) & (falling | outward)).all()}


def capture(port, folder, frame, params):
    name = f"rim-{frame:04}-a{params['live']['avalanche']}.png"
    result = post(port, "/render", dict(size=SIZE, out=name, **params))
    if result["status"] != "ok" or result["metrics"]["warnings"]:
        raise RuntimeError((name, result))
    with Image.open(folder/name) as image:
        rgb = np.array(image.convert("RGB"), dtype=np.int16)
    grains = read(port, "AirGrains", **params).reshape(-1, 8)
    spray = read(port, "Spindrift", "<u4", **params)
    column = read(port, "ColumnArea", "<u4", **params)
    return rgb, grains, spray, column


def probe(port, folder, plan):
    shot = plan["shots"][0]
    dt = (shot["end"]-shot["start"])/shot["frames"]
    live = plan["live"] | shot["lens"] | dict(samples=1, subframe=1, subpixel=0,
                                              shutter=dt*shot["shutter_deg"]/360)
    off, on = (live | dict(avalanche=value) for value in (0, 1))
    checks, rows = {}, []
    # These histories span the whole shot. Compare once, then use the
    # same recorded transfers to audit the changing donor population.
    history = {}
    for key in ("Breach", "Compression", "Support", "AirIssue", "Flights", "Sling"):
        before = read(port, key, t=2.0, live=off)
        after = read(port, key, t=2.0, live=on)
        checks[f"{key} unchanged"] = np.array_equal(before, after)
        if key in ("Breach", "Compression", "Support"):
            history[key] = before.reshape(145, 3072, 4)
    cover, contact, support = history["Breach"], history["Compression"], history["Support"]
    residual = .72**2*(cover[..., 0].sum(axis=1, dtype=float)+cover[..., 3].sum(axis=1, dtype=float))
    checks["cover plus intake"] = np.max(abs(residual)) < .01
    peak = 0
    for frame in (8, 13, 16, 18, 22, 26):
        t = shot["start"]+(frame+.5)*dt
        params = dict(t=t, live=on)
        rgb0, air0, fog0, sun0 = capture(port, folder, frame, dict(t=t, live=off))
        rgb, air, fog, sun = capture(port, folder, frame, params)
        caps = read(port, "Caps", **params).reshape(-1, 4)
        count = int(read(port, "CapCells", "<u4", **params)[0])
        used = count*min(256, 73728//max(1, count))
        tail = air[147456:]
        slots = np.flatnonzero(tail[:, 7] > 0)
        points = tail[slots]
        expected = .72**2*caps[:, 0].sum(dtype=float)
        paid = -tail[:, 7].clip(max=0).sum(dtype=float)
        # Only odd strata may move. Each trilinear deposit rounds eight
        # weights by at most half a quantum in each of the two renders.
        end = int(np.ceil(t*24))
        ticks = slice(max(0, end-37), end)
        sites = (contact[ticks, :, 3] > 0) & (support[ticks, :, 2] > 0)
        bound = 8*8*int(sites.sum())
        totals = [int(x.sum(dtype=np.int64)) for x in (fog0, fog)]
        delta = abs(rgb-rgb0).max(axis=2)
        row = dict(frame=frame, t=t, tracers=len(points), tracer_area_m2=float(points[:, 3].sum(dtype=float)),
                   cap_m3=float(expected), cap_error_m3=float(abs(expected-paid)),
                   spray_area_m2=[q/1048576 for q in totals], rounding_bound_m2=bound/1048576,
                   changed_voxels=int(np.count_nonzero(fog != fog0)),
                   changed_pixels=int(np.count_nonzero(delta)), max_pixel_delta=int(delta.max()))
        tests = {
            "disabled lanes clear": not air0[147456+used:].any(),
            "coarse and cap unchanged": np.array_equal(air0[:147456+used], air[:147456+used]),
            "cap owns prefix": np.array_equal(np.flatnonzero(tail[:, 7] < 0), np.arange(used)),
            "cap charge": abs(expected-paid) < 1e-6*max(.001, expected),
            "tracer area": ((points[:, 3] >= 0) & (points[:, 3] <= .0001501)).all(),
            "no second shadow debit": np.array_equal(sun0, sun),
            "spray conserved": abs(totals[1]-totals[0]) <= bound}
        if len(points):
            metrics, extra = placement(port, params, slots, points, cover, contact)
            row.update(metrics)
            tests.update(extra)
        if row["tracer_area_m2"] > peak:
            peak = row["tracer_area_m2"]
            sample = t, air0, air, fog0, fog, slots
        rows.append(row)
        checks.update({f"F{frame} {k}": bool(v) for k, v in tests.items()})
    opening = [r for r in rows if r["frame"] < 19]
    checks["sampled falling mass"] = any(r["cap_m3"] > 0 for r in rows)
    checks["live opening tracers"] = any(r["tracer_area_m2"] > 0 for r in opening)
    checks["redirected spray"] = any(r["changed_voxels"] for r in opening)
    checks["visible change"] = any(r["changed_pixels"] for r in opening)
    if peak:
        t, air0, air, fog0, fog, slots = sample
        half = read(port, "AirGrains", t=t, live=on | dict(avalanche=.5)).reshape(-1, 8)
        want = air.copy()
        want[147456+slots, 3] *= .5
        checks["half area at fixed positions"] = np.array_equal(half, want)
        late = read(port, "AirGrains", t=6.25, live=on).reshape(-1, 8)
        checks["retired after launch"] = not (late[147456:, 7] > 0).any()
        for label, settings, grains, spray in (("off", off, air0, fog0), ("on", on, air, fog)):
            for key, expected in (("AirGrains", grains), ("Spindrift", spray)):
                replay = read(port, key, expected.dtype, t=t, live=settings)
                checks[f"seek {label} {key}"] = np.array_equal(replay, expected.ravel())
    return dict(max_cover_error_m3=float(np.max(abs(residual))), frames=rows,
                checks={k: bool(v) for k, v in checks.items()})


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("folder", type=Path)
    parser.add_argument("--plan", type=Path, default=Path("scenes/salt_maw/rift.json"))
    args = parser.parse_args()
    plan = json.loads(args.plan.read_text())
    args.folder.mkdir(exist_ok=True, parents=True)
    with warm(args.folder, SCENE, SIZE) as port:
        report = probe(port, args.folder, plan)
    data = json.dumps(report, indent=2, allow_nan=False)
    (args.folder/"avalanche.json").write_text(data+"\n")
    print(data)
    if not all(report["checks"].values()):
        raise SystemExit("Failed avalanche audit")
