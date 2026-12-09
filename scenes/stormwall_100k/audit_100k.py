#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.10"
# dependencies = ["numpy>=1.26", "pillow>=10", "scipy>=1.11"]
# ///
# SPDX-License-Identifier: Apache-2.0
"""CPU audit of scenes/stormwall_100k: contract checks and predictions to score a GPU run.

    uv run scenes/stormwall_100k/audit_100k.py --out DIR

It imports M1's numpy twin (tools/loft-verify/stormwall_layout_audit.py,
read-only) for the muster, blast, terrain, camera and tiers, and adds what this
scene changes:

  * the melee's members, derived twice (clash_member's slot map and the
    muster's CROWD_STATEFUL rank rule, both read from battlefield.wgsl);
  * the pressure field, stepped frame by frame at the render's 30 fps exactly
    as crowd_pressure.wgsl and crowd_pressure_push do it: this is the only
    model of that field there is;
  * tier counts every frame of the shot, the caps they imply, and the
    per-frame vertex budget of the mesh passes.

It writes DIR/audit_100k.webp and DIR/audit_100k.json and prints ok, or the
checks that failed. Floats here are 64-bit and the shaders' 32-bit.
"""
from __future__ import annotations

import argparse
import json
import math
import re
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parents[2]
SCENE = Path(__file__).resolve().parent
sys.path.insert(0, str(ROOT / "tools/loft-verify"))
import stormwall_layout_audit as A  # noqa: E402

N = A.N
STATEFUL = 64
FPS = 30
SHOT = 12.0
GW, GH = A.FIELD["grid"]
ORIGIN, CELL = A.FIELD["origin"], A.FIELD["cell"]
NINE = (0.0, 2.0, 4.0, 6.2, 8.0, 9.0, 9.4, 10.5, 12.0)
BEATS = [("beat1_clash", 0.4), ("beat2_seam", 4.0), ("beat3_lightning", 6.2), ("beat5_breach", 9.4)]
VERTEX_LIMIT = 3_000_000


def frame_of(t: float) -> int:
    return int(round(t * FPS))


# ---- What the scene declares, read from its own files.
def scene_contract() -> dict:
    wgsl = (SCENE / "battlefield.wgsl").read_text()
    loft = (SCENE / "main.loft").read_text()
    const = lambda name: int(re.search(rf"const {name}: u32 = (\d+)u;", wgsl).group(1))
    caps = lambda call: tuple(int(v) for v in re.search(rf"{call}\(100000,[^)]*near_cap: (\d+), mid_cap: (\d+)", loft).groups())
    sim = re.search(r"crowd_sim\(100000, (\d+), (\d+),[^)]*\)", loft)
    clash = re.search(r"clash_physics\((\d+), (\d+), (\d+),", loft)
    # Schedule lines only: comments may name the passes this scene replaced.
    code = "\n".join(line.split("#")[0] for line in loft.splitlines())
    return dict(
        ranks=const("SW_MEMBER_RANKS"), citadel_slots=const("SW_MEMBERS_CITADEL"),
        sim_caps=caps("crowd_sim"), draw_caps=caps("mesh_crowd_near"),
        sim_grid=(int(sim.group(1)), int(sim.group(2))), members=int(clash.group(1)),
        clash_grid=(int(clash.group(2)), int(clash.group(3))),
        pressure_on="pressure: 1" in sim.group(0), pressure_pass="crowd_pressure(" in code,
        ray_traced_soldiers=bool(re.search(r"\bcrowd_draw\(", code)),
        debris="crowd_debris_draw(" in code, far="mesh_crowd_far(" in code)


# ---- The melee's members, two ways.
def members_by_slot(c: dict) -> np.ndarray:
    """clash_member(slot) for every slot clash_physics runs."""
    slot = np.arange(c["members"])
    return np.where(slot < c["citadel_slots"], 8 + slot, 16004 + slot - c["citadel_slots"])


def stateful_by_rank(c: dict) -> np.ndarray:
    """The ids crowd_muster flags CROWD_STATEFUL."""
    ids = np.arange(N)
    citadel = (ids >= 8) & (ids < 14504) & ((ids - 8) // 500 < c["ranks"])
    vanguard = (ids >= 16004) & ((ids - 16004) // 560 < c["ranks"])
    return citadel | vanguard


# ---- This scene's ground: sw_ford on the slot, and a crowd_terrain that keeps only the wall and the cliffs.
M1_TERRAIN = A.terrain


def ford(p: np.ndarray) -> np.ndarray:
    q = p.copy()
    lateral, s = A.stream(q)
    wet = (s > 2.0) & (np.abs(lateral) < 20.0)
    bank = np.where(lateral >= 0.0, 1.0, -1.0) * (3.4 + 0.83 * np.abs(lateral))
    q[wet] += A.STREAM_N * (bank - lateral)[wet, None]
    away = q - A.DUEL
    r = np.linalg.norm(away, axis=1)
    ring = r < 16.0
    q[ring] = A.DUEL + away[ring] / np.maximum(r[ring], 0.01)[:, None] * (5.5 + 0.65625 * r[ring])[:, None]
    return q


def terrain_100k(p: np.ndarray, t: float):
    q = p.copy()
    opened = (t > A.BLAST_T) & (np.abs(q[:, 0] - A.BREACH[0]) < 10.5)
    q[:, 1] = np.where(opened, q[:, 1], np.minimum(q[:, 1], -2.5))
    q[:, 0] = np.clip(q[:, 0], -312.0, 312.0)
    return q, np.zeros(len(q))


def patch_muster(flagged: np.ndarray, m1_terrain: bool) -> None:
    """Members escape the closed-form front-rank deaths (combat_sim skips CROWD_STATEFUL rows),
    and, unless m1_terrain, the field soldiers' slots take the ford."""
    plain = A.muster
    field = np.zeros(N, bool)
    field[8:14504] = True
    field[16004:] = True

    def muster(t):
        m = plain(t)
        m["flags"] = m["flags"] | np.where(flagged, STATEFUL, 0)
        m["depth"] = np.where(flagged, 99.0, m["depth"])
        if not m1_terrain:
            xz = ford(m["pos"][field][:, [0, 2]])
            m["pos"][field, 0], m["pos"][field, 2] = xz[:, 0], xz[:, 1]
        return m
    A.muster = muster
    A.terrain = M1_TERRAIN if m1_terrain else terrain_100k
    _blocked.clear()


# ---- The pressure field: crowd_pressure.wgsl and crowd_pressure_push, frame by frame.
CENTRES = ORIGIN + (np.stack(np.meshgrid(np.arange(GW), np.arange(GH)), axis=-1).reshape(-1, 2) + 0.5) * CELL
_blocked: dict[bool, np.ndarray] = {}


PRESSURE_WALL = 3.0
PRESSURE_EASE = 0.25


def blocked(t: float) -> np.ndarray:
    """pressure_blocked: cells no soldier can stand on. Solve q + push(q) = centre by fixed
    point; the cell is blocked when no q lands within half a cell of its centre."""
    key = t > A.BLAST_T
    if key not in _blocked:
        push = lambda q: A.terrain(q, t)[0] - q
        q = CENTRES.copy()
        for _ in range(4):
            q = CENTRES - push(q)
        _blocked[key] = (np.linalg.norm(q + push(q) - CENTRES, axis=1) > 0.5 * CELL).reshape(GH, GW)
    return _blocked[key]


def sweep(p: np.ndarray, counts: np.ndarray, block: np.ndarray) -> np.ndarray:
    pad = np.pad(p, 1, mode="edge")
    around = pad[1:-1, 2:] + pad[1:-1, :-2] + pad[2:, 1:-1] + pad[:-2, 1:-1]
    relaxed = 0.92 * 0.2 * (p + around) + 0.25 * np.maximum(counts - 5.0, 0.0)
    return np.where(block, PRESSURE_WALL, p + PRESSURE_EASE * (relaxed - p))


def near(p: np.ndarray, xz: np.ndarray) -> np.ndarray:
    """crowd_pressure_near: the field between cell centres, bilinear."""
    g = (xz - ORIGIN) / CELL - 0.5
    c = np.floor(g).astype(np.int64)
    f = g - c
    at = lambda dx, dy: p[np.clip(c[:, 1] + dy, 0, GH - 1), np.clip(c[:, 0] + dx, 0, GW - 1)]
    return (at(0, 0) * (1 - f[:, 0]) + at(1, 0) * f[:, 0]) * (1 - f[:, 1]) + (at(0, 1) * (1 - f[:, 0]) + at(1, 1) * f[:, 0]) * f[:, 1]


def spill(p: np.ndarray, xz: np.ndarray) -> np.ndarray:
    """crowd_pressure_push: a central difference of the bilinear field one cell either side."""
    slope = np.stack([near(p, xz + [CELL, 0.0]) - near(p, xz - [CELL, 0.0]),
                      near(p, xz + [0.0, CELL]) - near(p, xz - [0.0, CELL])], axis=1) / (2.0 * CELL)
    push = -0.9 * slope
    length = np.linalg.norm(push, axis=1)
    return push * np.minimum(1.0, 1.2 / np.maximum(length, 1e-4))[:, None]


def cell_counts(xz: np.ndarray, mask: np.ndarray, cell: float, w: int, h: int, clamp: bool) -> np.ndarray:
    c = np.floor((xz[mask] - ORIGIN) / cell).astype(np.int64)
    if clamp:
        c = np.clip(c, 0, [w - 1, h - 1])
    else:
        c = c[(c[:, 0] >= 0) & (c[:, 1] >= 0) & (c[:, 0] < w) & (c[:, 1] < h)]
    return np.bincount(c[:, 1] * w + c[:, 0], minlength=w * h).reshape(h, w)


def run_shot(members: np.ndarray, flagged: np.ndarray) -> dict:
    """Step 0 .. 12 s at 30 fps from a fresh instance (pressure zero), as the render does to 9.4 s."""
    p = np.zeros((GH, GW))
    s_prev = np.zeros((N, 2))
    s_prev2 = np.zeros((N, 2))
    free_prev = np.zeros(N, bool)
    free_prev2 = np.zeros(N, bool)
    frames, snaps = [], {}
    cw, ch = (GW + 1) // 2, (GH + 1) // 2
    for n in range(frame_of(SHOT) + 1):
        t = n / FPS
        a = A.intent(t)
        on_wall = (a["flags"] & A.ON_WALL) != 0
        hero = (a["flags"] & A.HERO) != 0
        # The fallen keep their push (stdlib crowd_intent_at); they are still left out of the grid.
        free = ~on_wall & ~hero & ~a["scripted"]
        s = np.zeros((N, 2))
        s[free] = spill(p, a["pos"][free][:, [0, 2]])
        a["pos"][:, 0] += s[:, 0]
        a["pos"][:, 2] += s[:, 1]
        xz = a["pos"][:, [0, 2]]
        cam = A.camera(t)
        tier, px = A.tiers(cam, a)
        gridded = (a["state"] != A.FALLEN) & (a["state"] != A.SURGE) & ~on_wall
        counts = cell_counts(xz, gridded, CELL, GW, GH, clamp=False)
        # Field motion seen on screen: the change of each soldier's push, in pixels of a 1080-line frame.
        both = free & free_prev & (tier >= 0)
        step_m = np.linalg.norm(s - s_prev, axis=1)
        # px is the soldier's 1.9 m height in pixels, so px / 1.9 is pixels per metre at his depth.
        step_px = step_m * px / 1.9
        wobble_px = np.linalg.norm(s - 2.0 * s_prev + s_prev2, axis=1) * px / 1.9
        three = both & free_prev2
        big = both & (tier <= 2) & (tier >= 0)
        mag = np.linalg.norm(s[free], axis=1)
        frames.append(dict(
            t=round(t, 4), T=[int((tier == k).sum()) for k in range(5)], culled=int((tier < 0).sum()),
            spill_mean_m=float(mag.mean()), spill_p99_m=float(np.percentile(mag, 99)), spill_max_m=float(mag.max()),
            at_cap=int((mag > 1.19).sum()), pressure_max=float(p.max()),
            step_max_m=float(step_m[both].max()) if both.any() else 0.0,
            step_p99_px=float(np.percentile(step_px[both], 99)) if n > 0 and both.any() else 0.0,
            step_max_px=float(step_px[both].max()) if n > 0 and both.any() else 0.0,
            step_max_px_near_mid=float(step_px[big].max()) if n > 0 and big.any() else 0.0,
            wobble_p99_px=float(np.percentile(wobble_px[three], 99)) if n > 1 and three.any() else 0.0,
            wobble_max_px=float(wobble_px[three].max()) if n > 1 and three.any() else 0.0,
            # A soldier who falls loses his push at once: a jump back by its length.
            fall_pops=int((free_prev & ~free & ~on_wall & ~hero).sum()),
            fall_pop_max_m=float(np.linalg.norm(s_prev[free_prev & ~free & ~on_wall & ~hero], axis=1).max())
            if (free_prev & ~free & ~on_wall & ~hero).any() else 0.0))
        if any(abs(t - x) < 1e-6 for x in NINE):
            occupancy = counts
            members_up = np.zeros(N, bool)
            members_up[members] = True
            clash = cell_counts(xz, members_up, 2.0 * CELL, cw, ch, clamp=True)
            full = int(occupancy.argmax())
            snaps[round(t, 4)] = dict(
                max_cell=int(occupancy.max()), cells_over_16=int((occupancy > 16).sum()),
                fullest_cell_xz=[float(ORIGIN[0] + CELL * (full % GW) + 1.0), float(ORIGIN[1] + CELL * (full // GW) + 1.0)],
                max_clash_cell=int(clash.max()), clash_cells_over_32=int((clash > 32).sum()),
                members_fallen_by_blast=int((a["state"][members] == A.FALLEN).sum()),
                past_wall=int(((a["pos"][:, 2] > -1.0) & ~on_wall & (a["faction"] == A.VANGUARD)).sum()),
                surging=int((a["state"] == A.SURGE).sum()),
                surge_nearest_gate_m=round(float(np.linalg.norm(xz[a["state"] == A.SURGE] - A.FIELD["gate"], axis=1).min()), 1)
                if (a["state"] == A.SURGE).any() else None,
                pressure=p.copy() if abs(t - 9.4) < 1e-6 else None)
        for name, bt in BEATS:
            if abs(t - bt) < 1e-6:
                snaps[name] = dict(agents={k: (v.copy() if isinstance(v, np.ndarray) else v) for k, v in a.items()},
                                   cam=cam, tier=tier, px=px)
        p = sweep(sweep(p, counts, blocked(t)), counts, blocked(t))
        s_prev2, s_prev, free_prev2, free_prev = s_prev, s, free_prev, free
    return dict(frames=frames, snaps=snaps)


def pressure_summary(frames: list[dict]) -> dict:
    upto = frames[: frame_of(9.4) + 1]
    return dict(
        model="crowd_pressure.wgsl two sweeps a frame, crowd_pressure_push before the grid, stepped at 30 fps from a zero field",
        spill_mean_m_max=round(max(f["spill_mean_m"] for f in frames), 3),
        spill_p99_m_max=round(max(f["spill_p99_m"] for f in frames), 3),
        at_cap_max=max(f["at_cap"] for f in frames),
        at_cap_max_before_blast=max(f["at_cap"] for f in frames if f["t"] < A.BLAST_T),
        pressure_max=round(max(f["pressure_max"] for f in frames), 2),
        step_max_m_to_9_4=round(max(f["step_max_m"] for f in upto[1:]), 3),
        step_p99_px_max_to_9_4=round(max(f["step_p99_px"] for f in upto[1:]), 2),
        step_max_px_to_9_4=round(max(f["step_max_px"] for f in upto[1:]), 2),
        step_max_px_near_mid_to_9_4=round(max(f["step_max_px_near_mid"] for f in upto[1:]), 2),
        step_max_px_near_mid_after_settle=round(max(f["step_max_px_near_mid"] for f in upto[6:]), 2),
        wobble_p99_px_max_to_9_4=round(max(f["wobble_p99_px"] for f in upto[2:]), 2),
        wobble_max_px_to_9_4=round(max(f["wobble_max_px"] for f in upto[2:]), 2),
        fall_pops_to_9_4=sum(f["fall_pops"] for f in upto), fall_pop_max_m=round(max(f["fall_pop_max_m"] for f in upto), 3))


# ---- The sheet.
def heat(value: float) -> tuple[int, int, int]:
    v = min(max(value / 8.0, 0.0), 1.0) ** 0.5
    return int(20 + 235 * v), int(20 + 120 * v * v), int(40 + 30 * (1 - v))


def draw_sheet(path: Path, shot: dict, report: dict, members: np.ndarray, caps: tuple[int, int]) -> None:
    canvas = np.zeros((1560, 2560, 3), np.uint8)
    canvas[:] = (30, 33, 40)
    member = np.zeros(N, bool)
    member[members] = True
    tier_colors = np.array([(255, 255, 255), (255, 230, 70), (90, 230, 110), (0, 0, 0), (0, 0, 0)], np.uint8)
    labels = []
    # Row 1: what each beat's camera sees, by tier; members in cyan where they are far.
    for k, (name, t) in enumerate(BEATS):
        snap = shot["snaps"][name]
        agents, cam, tier = snap["agents"], snap["cam"], snap["tier"]
        x0 = 20 + k * 635
        view = A.Panel(canvas, (x0, 90, x0 + 615, 436), (-1.0, -1.0), (1.0, 1.0))
        ndc, z = A.project(cam, agents["pos"] + [0.0, 1.0, 0.0])
        order = np.argsort(-z)
        seen = order[(tier[order] >= 0) & (z[order] > 0.3)]
        colors = tier_colors[tier[seen]].copy()
        far = tier[seen] >= 3
        colors[far] = np.where((agents["faction"][seen][far] == A.CITADEL)[:, None], (190, 200, 220), (130, 46, 36))
        colors[far & member[seen]] = (60, 235, 235)
        view.dots(ndc[seen], colors)
        big = seen[tier[seen] <= 2]
        view.dots(ndc[big], tier_colors[tier[big]], size=3)
        b = report["beats"][name]
        labels.append(((x0, 70), f"{name} t={t}s  T0 {b['T0']} T1 {b['T1']} T2 {b['T2']} T3 {b['T3']:,} T4 {b['T4']:,}", (240, 240, 200)))

    # Row 2 left: the pressure field at 9.4 s with every soldier.
    lo, hi = np.array([-330.0, -600.0]), np.array([330.0, 50.0])
    box = (20, 480, 1000, 1445)
    w, h = box[2] - box[0], box[3] - box[1]
    pressure = shot["snaps"][9.4]["pressure"]
    xs = lo[0] + (np.arange(w) + 0.5) / w * (hi[0] - lo[0])
    zs = hi[1] - (np.arange(h) + 0.5) / h * (hi[1] - lo[1])
    cx = np.clip(np.floor((xs - ORIGIN[0]) / CELL).astype(int), 0, GW - 1)
    cz = np.clip(np.floor((zs - ORIGIN[1]) / CELL).astype(int), 0, GH - 1)
    field = pressure[cz[:, None], cx[None, :]]
    v = np.clip(field / PRESSURE_WALL, 0.0, 1.0) ** 0.5
    canvas[box[1]:box[3], box[0]:box[2]] = np.stack([20 + 235 * v, 20 + 120 * v * v, 40 + 30 * (1 - v)], -1).astype(np.uint8)
    top = A.Panel.__new__(A.Panel)
    top.canvas, top.box, top.lo, top.hi = canvas, box, lo, hi
    agents = shot["snaps"]["beat5_breach"]["agents"]
    colors = A.agent_colors(agents)
    colors[member] = (60, 235, 235)
    top.dots(agents["pos"][:, [0, 2]], colors)
    labels.append(((20, 460), "t = 9.4 s, north up, x -330..330 m, z -600..50 m: pressure field (black 0, orange 3 = blocked) and soldiers; cyan: melee members, magenta: STAGGER, green: SURGE", (240, 240, 240)))

    # Row 2 right: tier counts, the push and its frame-to-frame step over the shot.
    frames = shot["frames"]
    ts = np.array([f["t"] for f in frames])

    def chart(box, series, ymax, title, hlines=()):
        panel = A.Panel(canvas, box, (0.0, 0.0), (SHOT, ymax))
        for x in (0.4, 4.0, 6.2, 9.0, 9.4):
            panel.line([[x, 0.0], [x, ymax]], (60, 64, 74), steps=50)
        for y, color in hlines:
            panel.line([[0.0, y], [SHOT, y]], color, steps=300)
        for values, color in series:
            panel.line(np.stack([ts, np.minimum(values, ymax)], 1), color, steps=4, size=2)
        labels.append(((box[0], box[1] - 20), title, (240, 240, 240)))

    chart((1040, 500, 2540, 760), [(np.array([f["T"][1] for f in frames]), (255, 230, 70))], max(caps[0] * 1.15, 10),
          f"near tier (T1) per frame, 0..12 s; line: near_cap {caps[0]}. Grey: 0.4, 4.0, 6.2, 9.0, 9.4 s",
          hlines=((caps[0], (255, 230, 70)),))
    chart((1040, 800, 2540, 1060), [(np.array([f["T"][2] for f in frames]), (90, 230, 110))], max(caps[1] * 1.15, 10),
          f"mid tier (T2) per frame; line: mid_cap {caps[1]}", hlines=((caps[1], (90, 230, 110)),))
    chart((1040, 1100, 2540, 1300),
          [(np.array([f["spill_p99_m"] for f in frames]), (255, 160, 60)), (np.array([f["spill_mean_m"] for f in frames]), (160, 160, 255)),
           (np.array([f["step_max_m"] for f in frames]), (255, 80, 80))], 1.3,
          "pressure push per soldier (m): orange p99, blue mean, red largest change in one frame; cap 1.2 m")
    image = Image.fromarray(canvas)
    draw = ImageDraw.Draw(image)
    draw.text((20, 14), "STORMWALL 100k audit: numpy twin of the muster, the members, the pressure field (stepped at 30 fps) and the tiers. Predictions, not a GPU render.", fill=(240, 240, 240))
    c = report["contract"]
    draw.text((20, 34), f"{report['factions']['citadel']:,} citadel + {report['factions']['vanguard']:,} vanguard. {c['members']:,} melee members (ids 8..2007, 16004..18243). "
              f"Caps near {caps[0]}, mid {caps[1]}; vertex budget {report['vertex_budget']['per_frame']:,} of {VERTEX_LIMIT:,}.", fill=(200, 200, 200))
    for (x, y), text, color in labels:
        draw.text((x, y), text, fill=color)
    y = 1330
    draw.text((1040, y), "time    max/2 m cell (cap 16)   max members/4 m cell (cap 32)   vanguard past z=-1", fill=(240, 240, 240))
    for key, g in report["grid"].items():
        y += 16
        draw.text((1040, y), f"{key:<8}{g['max_cell']:>6}{g['max_clash_cell']:>26}{g['past_wall']:>28}", fill=(200, 200, 200))
    image.save(path, "WEBP", quality=95, method=6)


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--out", type=Path, required=True)
    ap.add_argument("--compare-m1-terrain", action="store_true",
                    help="also step the pressure field over M1's ground (the ford in crowd_terrain) and record both")
    args = ap.parse_args()
    args.out.mkdir(parents=True, exist_ok=True)
    failures: list[str] = []

    def check(ok: bool, what: str) -> None:
        if not ok:
            failures.append(what)

    c = scene_contract()
    members = members_by_slot(c)
    flagged = stateful_by_rank(c)
    m0 = A.muster(0.0)
    citadel, vanguard = int((m0["faction"] == A.CITADEL).sum()), int((m0["faction"] == A.VANGUARD).sum())
    check(citadel == 16_000 and vanguard == 84_000, f"armies are {citadel} citadel and {vanguard} vanguard")
    check(len(members) == 4240 and len(np.unique(members)) == 4240, f"{len(members)} member slots, {len(np.unique(members))} unique")
    check(set(members.tolist()) == set(np.flatnonzero(flagged).tolist()), "clash_member's ids differ from the CROWD_STATEFUL ids")
    expect = set(range(8, 2008)) | set(range(16004, 18244))
    check(set(members.tolist()) == expect, "members are not exactly ids 8..2007 and 16004..18243")
    check(not flagged[:8].any() and members.min() >= 8, "a hero (id 0..7) is a member")
    check(members.max() < N, "a member id is past the last agent")
    check(c["clash_grid"] == c["sim_grid"] == (GW, GH), f"grids differ: crowd_sim {c['sim_grid']}, clash_physics {c['clash_grid']}")
    check(c["sim_caps"] == c["draw_caps"], f"crowd_sim caps {c['sim_caps']} but mesh_crowd_near caps {c['draw_caps']}")
    check(c["pressure_on"] and c["pressure_pass"], "the pressure field is not on (pressure: 1 and crowd_pressure)")
    check(not c["ray_traced_soldiers"] and c["debris"] and c["far"], "a crowd_draw soldier pass remains, or debris or far draw is missing")

    plain_muster = A.muster
    m1 = None
    if args.compare_m1_terrain:
        patch_muster(flagged, m1_terrain=True)
        m1 = pressure_summary(run_shot(members, flagged)["frames"])
        m1["blocked_cells_before_blast"] = int(blocked(0.0).sum())
        A.muster = plain_muster
    patch_muster(flagged, m1_terrain=False)
    shot = run_shot(members, flagged)
    frames = shot["frames"]

    # Caps: the largest tier counts over the whole shot plus 25 %.
    t1 = np.array([f["T"][1] for f in frames])
    t2 = np.array([f["T"][2] for f in frames])
    near_cap, mid_cap = math.ceil(1.25 * t1.max()), math.ceil(1.25 * t2.max())
    # The caps must cover the predicted peaks with 25 % to spare. A soldier or two of drift in
    # the peaks must not fail the audit, so main.loft may sit up to 2 % above what is asked.
    check(near_cap <= c["sim_caps"][0] <= math.ceil(1.02 * near_cap) + 2 and mid_cap <= c["sim_caps"][1] <= math.ceil(1.02 * mid_cap),
          f"main.loft caps {c['sim_caps']}; the audit asks at least near_cap {near_cap}, mid_cap {mid_cap}")
    check(near_cap <= 512 and mid_cap <= 8192, "a cap is over the stdlib bucket")
    used_near, used_mid = c["sim_caps"]
    budget = (8 + used_near) * 1728 + used_mid * 672 + 6 * N
    check(budget < VERTEX_LIMIT, f"vertex budget {budget:,} is over {VERTEX_LIMIT:,}")

    grid = {}
    for t in NINE:
        g = dict(shot["snaps"][round(t, 4)])
        g.pop("pressure")
        grid[f"t={t}"] = g
        check(g["max_cell"] <= 16, f"a 2 m cell holds {g['max_cell']} at {t} s")
        check(g["max_clash_cell"] <= 32, f"a 4 m melee cell holds {g['max_clash_cell']} members at {t} s")

    beats = {}
    for name, t in BEATS:
        f = frames[frame_of(t)]
        beats[name] = dict(t=t, **{f"T{k}": f["T"][k] for k in range(5)}, culled=f["culled"],
                           spill_mean_m=round(f["spill_mean_m"], 3), spill_p99_m=round(f["spill_p99_m"], 3),
                           step_max_px_near_mid=round(f["step_max_px_near_mid"], 2))
    report = dict(
        contract=dict(c, members_by_slot=[int(members.min()), int(members.max())], heroes_flagged=int(flagged[:8].sum())),
        factions=dict(citadel=citadel, vanguard=vanguard),
        caps=dict(near_max=int(t1.max()), near_max_at_s=float(frames[int(t1.argmax())]["t"]),
                  mid_max=int(t2.max()), mid_max_at_s=float(frames[int(t2.argmax())]["t"]),
                  near_cap=near_cap, mid_cap=mid_cap, headroom=0.25, sampled="every frame 0..12 s at 30 fps"),
        vertex_budget=dict(formula="(8 + near_cap) * 1728 + mid_cap * 672 + 6 * agents",
                           hero_near=(8 + used_near) * 1728, mid=used_mid * 672, far=6 * N, per_frame=budget, limit=VERTEX_LIMIT),
        beats=beats, grid=grid,
        pressure=dict(pressure_summary(frames), blocked_cells_before_blast=int(blocked(0.0).sum())),
        pressure_with_m1_terrain=m1,
        frames=[{k: (round(v, 4) if isinstance(v, float) else v) for k, v in f.items()} for f in frames])
    draw_sheet(args.out / "audit_100k.webp", shot, report, members, (used_near, used_mid))
    report["failures"] = failures
    (args.out / "audit_100k.json").write_text(json.dumps(report, indent=1) + "\n")
    summary = {k: report[k] for k in ("caps", "vertex_budget", "beats", "grid", "pressure")}
    print(json.dumps(summary, indent=1))
    if failures:
        print("FAILED:\n  " + "\n  ".join(failures))
        return 1
    print("ok")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
