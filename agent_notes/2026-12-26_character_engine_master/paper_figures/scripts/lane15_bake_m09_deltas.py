"""Reconstruct the PCA identity, solve both tusk bases and bake the four studio frames."""
from hashlib import sha256
import json
import runpy

import numpy as np

from aged_sculpt import sculpt
from assemble_scenes import HERE, HEROES, M08, TABLES, assemble, pack_frame
from geometry_proof import prove, raster
from rig_replay import crossings, replay, smooth
from wrinkle_check import check as check_wrinkles


def continuous_clearance(state):
    """Certify entire triangles against both tapered swept spheres, independently of sampling."""
    skin = state["dm"][:, 1] > .5
    tri = state["faces"]
    tri = tri[skin[tri].all(1)]
    pts = state["final"][tri].astype(float)
    threshold = float(state["pose"][18, 1])
    sides = []
    for a, b, ra, rb in state["cones"]:
        a, b, ra, rb = a.astype(float), b.astype(float), float(ra), float(rb)
        length = np.linalg.norm(b - a)
        axis = (b - a) / length
        slope = (ra - rb) / np.sqrt(length**2 - (ra - rb)**2)
        batch = pts
        certified = np.inf
        for depth in range(9):
            center = batch.mean(axis=1)
            y = (center - a) @ axis
            radius = np.linalg.norm(center - a - y[:, None] * axis, axis=1)
            t = np.clip((y - slope * radius) / length, 0, 1)
            normal = center - (a + t[:, None] * (b-a))
            normal /= np.linalg.norm(normal, axis=1, keepdims=True)
            # Each plane bounds the complete convex hull of the two end balls.
            support = np.maximum(normal @ a + ra, normal @ b + rb)
            gap = np.einsum("ijk,ik->ij", batch, normal).min(axis=1) - support
            done = gap >= threshold
            if done.any():
                certified = min(certified, gap[done].min())
            if done.all():
                break
            rest = batch[~done]
            mid = .5 * (rest + np.roll(rest, -1, axis=1))
            batch = np.vstack([mid] + [np.stack((rest[:, i], mid[:, i], mid[:, i-1]), axis=1)
                                      for i in range(3)])
        else:
            raise ValueError("Uncertified tusk-to-skin clearance")
        sides.append(dict(subdivision_depth=depth, certified_lower_bound_mm=float(10 * certified)))
    return dict(skin_triangles=len(pts), required_mm=10 * threshold, sides=sides)


def dental_visibility(state, frame):
    """Replay M08 and M09 light multipliers on the same visible M09 crown samples."""
    rect = (312, 642, 565, 790) if frame[275, 3] > .5 else (436, 628, 712, 764)
    ids, weights, _ = raster(state, state["final"], rect, frame=frame)
    faces = state["faces"][ids]
    part = state["part"][faces[:, :, 0]]
    keep = (ids >= 0) & ((part == 1) | (part == 2))
    upper = part[keep] == 1
    tri, weights = faces[keep], weights[keep]
    def interp(array):
        return np.einsum("ij,ijk->ik", weights, array[tri])
    p = state["final"]
    x, y, z = interp(p).T
    rx, ry, rz = interp(state["rest"]).T
    enamel, tusk = interp(state["rest_table"][:, 1, 2:4]).T
    growth = interp(state["rest_table"][:, 2, 2:3])[:, 0]
    margins = []
    for column in (1, 2):
        points = p[frame[57:86, column].astype(int)]
        if np.any(np.diff(points[:, 0]) <= 0):
            raise ValueError("Non-monotone mouth margin in preset")
        margins.append([np.interp(x, points[:, 0], coord) for coord in points[:, 1:].T])
    (uy, uz), (ly, lz) = margins
    corner = np.abs(p[frame[np.where(x > 0, 85, 57), 1].astype(int), 0])
    flank = 1 - smooth(.39, 1.03, np.abs(x)/corner)
    du, dl = uy - y, y - ly
    su, sl = np.maximum(uz-z, .08), np.maximum(lz-z, .08)
    sky = np.clip(.5*(du/np.hypot(su, du) + dl/np.hypot(sl, dl)), 0, 1)
    reveal = smooth(-.05, .15 + .54*su, du) * smooth(-.05, .15 + .28*sl, dl)
    external = np.where(upper, 0, smooth(.2, .65, tusk))
    direct = (.14 + np.where(upper, .56, .34)*reveal*flank)*(1-external) + .94*external
    ambient = (.15 + .75*sky*flank)*(1-external) + .88*external
    old_upper = smooth(23.10, 23.30, ry)*(1-.85*tusk)
    old_shadow = old_upper*np.clip(.72*(1-smooth(.16, .68, growth))+.30*smooth(23.26, 23.84, ry), 0, 1)*smooth(8.8,12.,rz)
    old_flank = np.exp(-.10*rx*rx)*smooth(7.,11.4,rz)
    old = (.36+.64*(old_flank*(1-.72*tusk)+.72*tusk))*(1-.52*old_shadow)
    crown = (enamel > .8) & (tusk < .2)
    stats = {}
    for label, region in (("central_upper", upper & (abs(x) < 1.0)),
                          ("central_lower", ~upper & (abs(x) < 1.0)),
                          ("upper_margin", upper & (du < .18)),
                          ("buccal", (abs(x) > .66*corner))):
        take = crown & region
        if take.any():
            stats[label] = dict(pixels=int(take.sum()), m08_mean=float(old[take].mean()),
                                m09_direct_mean=float(direct[take].mean()), m09_ambient_mean=float(ambient[take].mean()))
    for key in ("central_upper", "central_lower"):
        m = stats[key]
        if not (0 < m["m09_direct_mean"] < m["m08_mean"]):
            raise ValueError(f"Unexpected crown illumination in {key}: {m}")
    return stats


def dark_highlight(frame):
    """Analytic on-axis GGX peak for the studio emitter at a 40% oil control patch."""
    age = float(frame[275, 0])
    oil = .40 * (1 - .22*age)
    variance = (.18**2 + .23**2)/12
    f0 = (.44/2.44)**2
    def response(change):
        rough = .487 - .115*oil + .05*age - .074 + .060*change
        coat = .43 - .145*oil - .045 + .060*change
        w = .032 + .130*oil + .105 - .082*change
        peak = .25*f0*((1-w*f0)/(rough**4+variance)+w/(coat**4+variance))
        return dict(rough=rough, coat_rough=coat, coat_weight=w, peak=peak)
    old, new = response(0), response(1)
    return dict(before=old, after=new, peak_ratio=new["peak"]/old["peak"],
                fixture="Unit irradiance, V=N=L, full velvet, oil prior .4, zero unresolved variance and local dirt")


def bake():
    assemble()
    aging = sculpt(TABLES)
    frames = {}
    for hero, (rest, pose, _) in HEROES.items():
        state = replay(tables=TABLES, rest_name=rest, pose_name=pose, surgery=True)
        fd = pack_frame(hero, state)
        path = TABLES / f"FrameData_m09_{hero}_studio.bin"
        frames[hero] = dict(rows=len(fd), bytes=path.stat().st_size, sha256=sha256(path.read_bytes()).hexdigest(),
                            relief_scale=round(float(fd[276, 3]), 4), dental_visibility=dental_visibility(state, fd))
        if hero == "orc_weta":
            clearance = continuous_clearance(state)
        else:
            geo = crossings(state["final"], state)
            if any(geo[k] for k in geo if k.endswith("_crossings")):
                raise ValueError(f"{hero}: dental intersection")
            frames[hero]["crossings"] = geo
        if hero == "human_dark":
            highlight = dark_highlight(fd)
        print(hero, frames[hero]["dental_visibility"], flush=True)
    proof = prove()
    proof["continuous_clearance"] = clearance
    lips = runpy.run_path(str(M08/"assemble_m08_tables.py"))["verify_lip_ratio_calibration"]()
    wr = check_wrinkles()
    if not wr["ok"] or highlight["peak_ratio"] >= 1:
        raise ValueError("Optical control failed")
    metrics = dict(orc=proof, aged=aging, frames=frames, dark_specular=highlight,
                   wrinkle_quadrature=wr, inherited_lip_pigment_control=lips)
    (HERE/"cpu.json").write_text(json.dumps(metrics, indent=2, allow_nan=False)+"\n")
    print("Geometry and optical controls passed", flush=True)


if __name__ == "__main__":
    bake()
