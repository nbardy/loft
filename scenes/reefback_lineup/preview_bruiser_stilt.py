"""CPU preview of test_bruiser_stilt.loft: sphere-traces the NumPy mirrors of bruiser.loft (mirror_bruiser.py) and
stilt.loft (mirror_stilt.py) placed as the harness places them (Bruiser at z +13, Stilt at z -13, still water at y = 0)
and posed by the harness's dance clock, then shades their paint with a sun, a sunset sky, soft shadows and AO.

    uv run --with numpy --with pillow python scenes/reefback_lineup/preview_bruiser_stilt.py OUT_DIR [--scale 0.5] [--procs 4]

Writes OUT_DIR/bruiser_stilt_turnaround.webp (2 x 2 panels: front hero, 3/4 hero, back architecture, the Claw Crush
struck mid-dance) and close-ups (bruiser_face.webp, bruiser_island.webp, stilt_shrine.webp), all WebP q95.
The shading is a preview's (Lambert + one Blinn lobe + coat sheen, wrapped subsurface, emission), not the engine's
BSDF stack; the geometry and paint are the .loft's, transcribed."""
import math
import multiprocessing as mp
import pathlib
import sys
import time

import numpy as np

sys.path.insert(0, str(pathlib.Path(__file__).parent))
import loftnp as L  # noqa: E402
import mirror_bruiser as MB  # noqa: E402
import mirror_stilt as MS  # noqa: E402

F = np.float32

# ---- the harness's dance (test_bruiser_stilt.loft) ----
def heave(t, k): return 0.16 * math.sin(6.2831853 * t + k)
def sway(t, k): return 0.35 * math.sin(3.1415927 * t + k)
def swing_roll(t, k): return 0.05 * math.sin(3.1415927 * t + k)
def turn(t, k): return 0.06 * math.sin(1.5707963 * t + k)
def wave(t, k): return 0.5 + 0.5 * math.sin(3.1415927 * t + k)
def slam(t): return min(max(((t / 8.0 - math.floor(t / 8.0)) * 8.0 - 4.5) / 3.0, 0.0), 1.0)
def click(t): return (0.5 + 0.5 * math.sin(12.566371 * t + 1.6)) ** 8


def poses(t):
    bru = dict(pose_y=heave(t, 0.0), lean_z=sway(t, 0.0), roll=swing_roll(t, 0.0), yaw=turn(t, 0.0), claw_lift=wave(t, 0.0),
               claw_out=0.0, small_lift=wave(t, 3.1415927), slam_phase=slam(t), click_phase=click(t))
    sti = dict(pose_y=heave(t, 1.6), lean_z=sway(t, 1.6), roll=swing_roll(t, 1.6), yaw=turn(t, 1.6), claw_lift=wave(t, 1.6),
               claw_out=0.0, small_lift=wave(t, 4.7), slam_phase=slam(t - 0.5), click_phase=click(t - 0.25))
    return bru, sti


# The crabs as the harness places them: (mirror, z offset, AABB lo, AABB hi) — the kinds' bound(high) boxes.
CRABS = [(MB, 13.0, np.array([-12.0, -2.5, 13.0 - 11.5], F), np.array([16.5, 14.0, 13.0 + 14.5], F)),
         (MS, -13.0, np.array([-11.5, -1.5, -13.0 - 12.5], F), np.array([13.5, 16.5, -13.0 + 12.5], F))]
SUN = L.normalize(np.array([0.62, 0.45, 0.42], F))
SUN_RGB = np.array([1.0, 0.86, 0.68], F) * 2.4


def sunset(rd):
    up = np.clip(rd[:, 1], 0.0, 1.0)
    sky = L.mix(np.array([0.98, 0.66, 0.40], F), np.array([0.20, 0.27, 0.50], F), (up ** 0.6))
    glow = np.maximum(0.0, L.dot(rd, SUN)) ** 10.0 * 0.8
    return sky + np.array([1.0, 0.72, 0.42], F) * glow[:, None]


def box_dist(p, lo, hi):
    c, h = (lo + hi) * 0.5, (hi - lo) * 0.5
    return L.box_sdf(p - c, h)


def scene(p, t, ps, want=False):
    """min over the crabs, each evaluated only within 0.5 of its bound box; farther out the box's own distance (a
    lower bound) stands in, and `who` = -1 marks it so that a ray can never hit, or be shadowed by, a bound box."""
    d = np.full(len(p), 1e5, F)
    who = np.full(len(p), -1, np.int8)
    for k, (M, z0, lo, hi) in enumerate(CRABS):
        bd = box_dist(p, lo, hi)
        inside = bd < 0.5
        dk = bd.astype(F)
        if inside.any():
            q = p[inside] - np.array([0.0, 0.0, z0], F)
            dk[inside] = M.sdf(q, t, ps[k])
        better = dk < d
        d = np.where(better, dk, d)
        who = np.where(better, np.where(inside, k, -1), who)
    return (d, who) if want else d


def normal(p, t, ps, who):
    out = np.zeros_like(p)
    h = 0.006
    for k, (M, z0, _, _) in enumerate(CRABS):
        m = who == k
        if not m.any():
            continue
        q = p[m] - np.array([0.0, 0.0, z0], F)
        n = np.zeros_like(q)
        for e in (np.array([1, -1, -1], F), np.array([-1, -1, 1], F), np.array([-1, 1, -1], F), np.array([1, 1, 1], F)):
            n += e * M.sdf(q + e * h, t, ps[k])[:, None]
        out[m] = L.normalize(n)
    return out


def trace(ro, rd, t, ps, tmax, steps=220):
    """Sphere trace from ro along rd (N rays) up to tmax each; returns hit distance (inf on a miss) and which crab."""
    n = len(ro)
    s = np.zeros(n, F)
    hit = np.full(n, np.inf, F)
    who = np.full(n, -1, np.int8)
    # Start each ray at the nearest of the crabs' boxes it enters.
    start = np.full(n, np.inf, F)
    for _, _, lo, hi in CRABS:
        inv = 1.0 / np.where(np.abs(rd) < 1e-8, 1e-8, rd)
        t0, t1 = (lo - ro) * inv, (hi - ro) * inv
        tn = np.max(np.minimum(t0, t1), axis=1)
        tf = np.min(np.maximum(t0, t1), axis=1)
        ok = (tf > np.maximum(tn, 0.0))
        start = np.where(ok, np.minimum(start, np.maximum(tn, 0.0)), start)
    s = np.where(np.isfinite(start), start, 0.0).astype(F)
    act = np.nonzero(np.isfinite(start) & (start < tmax))[0]
    for _ in range(steps):
        if len(act) == 0:
            break
        p = ro[act] + rd[act] * s[act, None]
        d, w = scene(p, t, ps, want=True)
        eps = 0.0008 * s[act] + 0.002
        got = (d < eps) & (w >= 0)
        hit[act[got]] = s[act[got]]
        who[act[got]] = w[got]
        s[act] += np.maximum(d, eps * 0.5) * 0.92
        keep = (~got) & (s[act] < tmax[act]) & (d < 60.0)
        act = act[keep]
    return hit, who


def soft_shadow(p, t, ps, k=10.0, steps=56):
    n = len(p)
    res = np.ones(n, F)
    s = np.full(n, 0.06, F)
    act = np.arange(n)
    for _ in range(steps):
        if len(act) == 0:
            break
        q = p[act] + SUN * s[act, None]
        d, w = scene(q, t, ps, want=True)
        res[act] = np.minimum(res[act], np.where(w >= 0, np.clip(k * d / s[act], 0.0, 1.0), 1.0))
        s[act] += np.clip(d, 0.04, 1.2)
        keep = (res[act] > 0.02) & (s[act] < 40.0) & (q[:, 1] < 17.0)
        act = act[keep]
    return res * res * (3.0 - 2.0 * res)


def ambient_occlusion(p, n, t, ps):
    occ = np.zeros(len(p), F)
    for i, h in enumerate((0.08, 0.2, 0.4, 0.75, 1.2)):
        d = scene(p + n * h, t, ps)
        occ += (h - np.minimum(d, h)) * (0.75 ** i)
    return np.clip(1.0 - 1.1 * occ, 0.0, 1.0)


def paint(p, n, t, ps, who):
    keys = {"alb": 3, "rough": 0, "chit": 0, "coatw": 0, "em": 3, "ssc": 3}
    out = {k: np.zeros((len(p), c) if c else len(p), F) for k, c in keys.items()}
    for k, (M, z0, _, _) in enumerate(CRABS):
        m = who == k
        if not m.any():
            continue
        r = M.mat(p[m] - np.array([0.0, 0.0, z0], F), n[m], t, ps[k])
        for key in keys:
            out[key][m] = r[key]
    return out


def shade(ro, rd, t, ps):
    n_rays = len(ro)
    col = np.zeros((n_rays, 3), F)
    # Still water at y = 0 (the harness's Ocean), indigo with a sky reflection by Fresnel.
    t_water = np.where(rd[:, 1] < -1e-4, -ro[:, 1] / np.minimum(rd[:, 1], -1e-4), np.inf).astype(F)
    hit, who = trace(ro, rd, t, ps, np.minimum(t_water, 400.0).astype(F))
    obj = np.isfinite(hit)
    water = (~obj) & np.isfinite(t_water)
    sky = (~obj) & (~water)
    col[sky] = sunset(rd[sky])
    if water.any():
        wp = ro[water] + rd[water] * t_water[water, None]
        refl = rd[water] * np.array([1, -1, 1], F)
        fres = 0.04 + 0.96 * (1.0 - np.clip(-rd[water, 1], 0, 1)) ** 5
        ripple = 0.5 + 0.5 * np.sin(wp[:, 0] * 1.3 + np.sin(wp[:, 2] * 0.7) * 2.0) * np.sin(wp[:, 2] * 1.1 + t)
        base = L.mix(np.array([0.05, 0.08, 0.18], F), np.array([0.13, 0.20, 0.37], F), ripple * 0.5)
        shadow = soft_shadow(wp + np.array([0, 0.02, 0], F), t, ps, k=6.0, steps=40)
        lit = base * (0.35 + 0.65 * shadow[:, None] * SUN[1])
        col[water] = L.mix(lit, sunset(refl), fres * (0.4 + 0.6 * shadow))
    if obj.any():
        idx = np.nonzero(obj)[0]
        p = ro[idx] + rd[idx] * hit[idx, None]
        w = who[idx]
        n = normal(p, t, ps, w)
        pr = paint(p, n, t, ps, w)
        po = p + n * 0.02
        sh = soft_shadow(po, t, ps)
        ao = ambient_occlusion(p, n, t, ps)
        ndl = np.clip(L.dot(n, SUN), 0.0, 1.0)
        wrap = np.clip((L.dot(n, SUN) + 0.5) / 1.5, 0.0, 1.0)
        v = -rd[idx]
        hv = L.normalize(v + SUN)
        rough = np.clip(pr["rough"], 0.05, 1.0)
        spec_pow = 2.0 / (rough ** 4 + 1e-3) - 2.0
        spec = (np.clip(L.dot(n, hv), 0, 1) ** np.minimum(spec_pow, 4000.0)) * (spec_pow + 8.0) / 25.0 * 0.04
        coat = (np.clip(L.dot(n, hv), 0, 1) ** 600.0) * 2.0 * np.clip(pr["coatw"] + 0.6 * pr["chit"], 0, 1)
        fres = 0.04 + 0.96 * (1.0 - np.clip(L.dot(n, v), 0, 1)) ** 5
        sky_n = sunset(np.where(n[:, 1:2] < 0, n * np.array([1, 0.2, 1], F), n))
        sky_r = sunset(L.normalize(rd[idx] - 2.0 * n * L.dot(rd[idx], n)[:, None]))
        alb = pr["alb"]
        direct = alb * (ndl * sh)[:, None] * SUN_RGB + pr["ssc"] * (wrap * (0.5 + 0.5 * sh))[:, None] * SUN_RGB * 0.6
        amb = alb * sky_n * (0.55 * ao)[:, None] + alb * np.array([0.10, 0.07, 0.05], F) * ao[:, None]
        gloss = (spec + coat)[:, None] * sh[:, None] * SUN_RGB + sky_r * (fres * ao * np.clip(pr["coatw"] + 0.5 * pr["chit"], 0.1, 1.0))[:, None] * 0.6
        col[idx] = direct + amb + gloss + pr["em"]
    return col


def aces(x):
    x = x * 0.85
    return np.clip((x * (2.51 * x + 0.03)) / (x * (2.43 * x + 0.59) + 0.14), 0.0, 1.0)


def camera_rays(eye, at, fov_deg, w, h):
    eye = np.array(eye, F)
    fwd = L.normalize(np.array(at, F) - eye)
    right = L.normalize(np.cross(fwd, np.array([0, 1, 0], F)))
    up = np.cross(right, fwd)
    th = math.tan(math.radians(fov_deg) * 0.5)
    ys, xs = np.mgrid[0:h, 0:w].astype(F)
    u = ((xs + 0.5) / w * 2.0 - 1.0) * th * (w / h)
    vv = (1.0 - (ys + 0.5) / h * 2.0) * th
    rd = fwd + right * u.reshape(-1, 1) + up * vv.reshape(-1, 1)
    return np.repeat(eye[None], w * h, 0), L.normalize(rd).astype(F)


def _render_chunk(args):
    ro, rd, t = args
    return shade(ro, rd, t, poses(t))


def render(eye, at, fov, w, h, t, procs):
    ro, rd = camera_rays(eye, at, fov, w, h)
    n = len(ro)
    step = 4096
    jobs = [(ro[i:i + step], rd[i:i + step], t) for i in range(0, n, step)]
    if procs > 1:
        with mp.get_context("fork").Pool(procs) as pool:
            parts = pool.map(_render_chunk, jobs, chunksize=1)
    else:
        parts = [_render_chunk(j) for j in jobs]
    img = np.concatenate(parts, 0).reshape(h, w, 3)
    return (aces(img) ** (1.0 / 2.2) * 255.0 + 0.5).astype(np.uint8)


# (name, eye, at, fov, t): the turnaround's four panels and the close-ups. t 1.0 is a rest-ish beat (no crush);
# t 6.9 has the Claw Crush landed (slam(t) = 0.8 for the Bruiser; the Stilt, half a second behind, at 0.63).
PANELS = [
    ("front hero", (50.0, 9.0, 0.0), (0.0, 5.0, 0.0), 34.0, 1.0),
    ("3/4 hero", (36.0, 14.0, 38.0), (1.0, 4.5, 0.0), 36.0, 1.5),
    ("back architecture", (-38.0, 22.0, 26.0), (-1.0, 4.0, 0.0), 36.0, 2.0),
    ("dance: claw crush", (40.0, 7.0, 30.0), (3.0, 3.5, 4.0), 36.0, 6.9),
]
CLOSEUPS = [
    ("bruiser_face", (22.0, 6.5, 16.0), (4.0, 2.6, 13.5), 32.0, 1.0),
    ("bruiser_island", (-14.0, 15.0, 30.0), (-3.0, 3.5, 13.0), 40.0, 1.0),
    ("stilt_shrine", (16.0, 14.0, -4.0), (0.0, 9.0, -13.0), 40.0, 1.0),
]


def save_webp(img, path):
    from PIL import Image
    Image.fromarray(img).save(path, "WEBP", quality=95)


def main():
    out = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 and not sys.argv[1].startswith("--") else "out/bruiser_stilt")
    out.mkdir(parents=True, exist_ok=True)
    scale = float(sys.argv[sys.argv.index("--scale") + 1]) if "--scale" in sys.argv else 1.0
    procs = int(sys.argv[sys.argv.index("--procs") + 1]) if "--procs" in sys.argv else 4
    only = sys.argv[sys.argv.index("--only") + 1] if "--only" in sys.argv else ""
    w, h = int(800 * scale), int(450 * scale)
    timings = {}
    if only in ("", "turnaround"):
        tiles = []
        for name, eye, at, fov, t in PANELS:
            t0 = time.time()
            tiles.append(render(eye, at, fov, w, h, t, procs))
            timings[name] = round(time.time() - t0, 1)
            print(f"{name}: {timings[name]} s", flush=True)
        sheet = np.concatenate([np.concatenate(tiles[:2], 1), np.concatenate(tiles[2:], 1)], 0)
        save_webp(sheet, out / "bruiser_stilt_turnaround.webp")
    if only in ("", "closeups"):
        for name, eye, at, fov, t in CLOSEUPS:
            t0 = time.time()
            save_webp(render(eye, at, fov, w, h, t, procs), out / f"{name}.webp")
            timings[name] = round(time.time() - t0, 1)
            print(f"{name}: {timings[name]} s", flush=True)
    (out / "preview_timings.json").write_text(__import__("json").dumps({"size": [w, h], "procs": procs, "seconds": timings}, indent=1))


if __name__ == "__main__":
    main()
