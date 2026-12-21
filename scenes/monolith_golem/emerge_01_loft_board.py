#!/usr/bin/env -S uv run --script
# /// script
# dependencies = ["numpy", "pillow"]
# ///
"""Turn 2 Loft-WirePrim rewrite of emerge_01_violent_lunge_slam storyboard.

Replaces 400+ lines of bespoke 3D Projector / PIL drawing / sky / crater /
plume / inset / tile-compositing boilerplate with Loft's shared WirePrim schema
(`stdlib/debug/wireframe.{loft,wgsl}` + `tools/wireframe_board.py`).
"""
from __future__ import annotations

import importlib.util
import json
import math
from pathlib import Path
import sys

ROOT = Path(__file__).resolve().parents[2]
EMERGE1_AUDIT = Path(
    "/Users/nicholasbardy/.gemini/antigravity-cli/worktrees/64a56354-581d-4618-8b99-bf515f6b920d/"
    "swarm-neon-emerge-1-292aabd2/scenes/monolith_golem/audit_emerge_cpu.py"
)
sys.path.insert(0, str(ROOT / "tools"))
import wireframe_board  # noqa: E402


def _load_pose_source():
    spec = importlib.util.spec_from_file_location("emerge1_pose", EMERGE1_AUDIT)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


def build_wireprim_board(mod) -> dict:
    slabs = mod.load_slab_layout()
    ticks = mod.simulate_120hz(slabs)
    audit = mod.build_motion_audit(ticks, Path("/tmp/emerge_01_loft_audit.json"))
    total_snaps = sum(j["ik_snaps_detected"] for j in audit["joints"].values())
    header = (
        f"Obsidian Gorilla v4 (emerge_01 — Loft stdlib/debug WirePrim Rewrite) | "
        f"Rim:{audit['rim_grab']['rim_grab_contact_error_mm']:.2f}mm  "
        f"Apex:+{audit['vault_launch']['lowest_foot_above_rim_m']:.2f}m(ft)/+{audit['vault_launch']['pelvis_above_rim_m']:.2f}m(pel)  "
        f"Slam:{audit['ground_slam']['ground_slam_contact_error_mm']:.2f}mm  "
        f"Sync:{audit['wizard_eruption_sync']['sync_delta_s']:.2f}s  "
        f"IKSnaps:{total_snaps}  Gates:{'PASS' if audit['all_gates_passed'] else 'FAIL'}"
    )
    panels = []
    for ts, label, show_inset in mod.STORYBOARD_12F:
        st = ticks[int(mod.clamp(round(ts * 120.0), 0, len(ticks) - 1))]
        t, erup = st["t"], st["erup_int"]
        eye, at, fov = mod.camera_at(t)
        cz, r_in, rim_y, lava_y = mod.CRATER_Z, mod.CRATER_R_INNER, mod.CRATER_RIM_Y, mod.LAVA_POOL_Y

        disks = [
            {"center": [0, 0, cz], "radius": r_in + 1.45, "fill": [20, 21, 26, 230], "outline": [58, 52, 56, 200]},
            {"center": [0, lava_y, cz], "radius": r_in - 0.18, "fill": [235, 86, 18, 245], "outline": [255, 180, 55, 255]},
            {"center": [0, rim_y, cz], "radius": r_in, "outline": [88, 72, 68, 255], "width": 3, "crag": 1.0, "back_lift": 0.38},
        ]
        orbs = []
        for bx, bz, ph in ((-0.9, -0.4, 0.0), (0.8, -0.7, 1.7), (-0.2, 0.7, 3.1), (1.1, 0.4, 4.4), (-1.2, 0.5, 2.2)):
            sw = (0.5 + 0.5 * math.sin(t * 3.8 + ph)) ** 2
            orbs.append({"layer": "bg", "center": [bx, lava_y + 0.08 + 0.24 * sw, cz + bz],
                         "radius": 0.24 + 0.28 * sw, "color": [255, int(165 + 75 * sw), int(35 + 80 * sw), 220]})
        plumes = [{"base": [0, lava_y, cz], "height": st["plume_h"], "intensity": erup}] if erup > 0.01 else []
        rings = []
        if erup > 0.01:
            sr = st["shock_r"]
            al = int(mod.clamp(235 * erup * math.exp(-max(0.0, sr - 2.6) * 0.18), 35, 235))
            rings.append({"center": [0, 1.45, cz], "radius": sr, "color": [255, 200, 105, al], "width": 3, "segs": 48})
        if st["slam_flash"] > 0.02:
            sf = st["slam_flash"]
            rings.append({"center": [0, 0.02, 0.55], "radius": 0.65 + 2.8 * (1.0 - sf), "color": [255, 145, 48, int(230 * sf)], "width": 3})

        rim_c = [int(mod.clamp(75 + 150 * erup + 45 * st["roar_pk"], 0, 255)),
                 int(mod.clamp(48 + 75 * erup + 18 * st["roar_pk"], 0, 255)),
                 int(mod.clamp(55 + 18 * erup, 0, 255)), 235]
        spheres = []
        for cw, rad, tone, _ in mod.pose_65_slabs(st, slabs):
            if math.hypot(cw[0], cw[2] - cz) < r_in - 0.05 and cw[1] + rad * 0.45 < lava_y:
                continue
            vb = int(8 + 14 * tone)
            spheres.append({"center": list(cw), "radius": rad, "fill": [vb, vb + 1, vb + 4, 248], "color": rim_c, "glint": True})
        hw = st["head"]
        if not (math.hypot(hw[0], hw[2] - cz) < r_in - 0.05 and hw[1] + 0.45 < lava_y):
            mouth = None
            if st["jaw"] > 0.04:
                mc = [240, 48, 12, 230] if st["roar_pk"] > 0.1 else [12, 8, 10, 235]
                mouth = {"w_frac": 0.48, "h_frac": 0.28 + 1.4 * st["jaw"], "color": mc}
            spheres.append({"center": list(hw), "radius": 0.48, "z_bias": -0.08, "fill": [20, 21, 24, 248], "color": rim_c, "glint": True, "mouth": mouth})
            for ec in (st["eye_l"], st["eye_r"]):
                if st["eye_glow"] <= 0.001:
                    orbs.append({"layer": "fg", "center": list(ec), "radius": 0.075, "aspect": 0.7, "color": [6, 7, 10, 255], "outline": [45, 52, 62, 200]})
                else:
                    pk = st["roar_pk"]
                    orbs.append({"layer": "fg", "center": list(ec), "radius": 0.082, "aspect": 0.78,
                                 "color": [255, int(mod.mix(145, 42, pk)), int(mod.mix(22, 10, pk)), 255],
                                 "outline": [255, 225, 130, 255], "spikes": 1.65 + 1.15 * pk, "spike_color": [255, int(mod.mix(120, 32, pk)), 12, 235]})

        vis = lambda pt: not (math.hypot(pt[0], pt[2] - cz) < r_in - 0.05 and pt[1] < lava_y - 0.05)
        segs = []
        if 2.35 <= t <= 3.72:
            pts_a = [mod.com_plan_at(2.48 + 1.12 * (k / 31.0)) for k in range(32)]
            for k in range(0, 31, 2):
                a, b = pts_a[k], pts_a[k + 1]
                segs.append({"layer": "bg", "a": [a[0], a[1] + mod.BIND_PELVIS[1], a[2]], "b": [b[0], b[1] + mod.BIND_PELVIS[1], b[2]], "color": [90, 225, 255, 210], "width": 2})
        bone_defs = [
            (st["pelvis"], st["chest"], [95, 210, 255, 230], 2), (st["chest"], st["head"], [95, 210, 255, 230], 2),
            (st["chest"], st["sh_l"], [95, 210, 255, 210], 2), (st["sh_l"], st["el_l"], [255, 195, 70, 235], 3), (st["el_l"], st["wr_l"], [255, 195, 70, 235], 3),
            (st["chest"], st["sh_r"], [95, 210, 255, 210], 2), (st["sh_r"], st["el_r"], [90, 240, 175, 235], 3), (st["el_r"], st["wr_r"], [90, 240, 175, 235], 3),
            (st["pelvis"], st["hip_l"], [140, 185, 255, 190], 2), (st["hip_l"], st["kn_l"], [155, 195, 255, 215], 2), (st["kn_l"], st["ank_l"], [155, 195, 255, 215], 2),
            (st["pelvis"], st["hip_r"], [140, 185, 255, 190], 2), (st["hip_r"], st["kn_r"], [155, 195, 255, 215], 2), (st["kn_r"], st["ank_r"], [155, 195, 255, 215], 2),
        ]
        for a, b, col, lw in bone_defs:
            if vis(a) or vis(b):
                segs.append({"layer": "fg", "a": list(a), "b": list(b), "color": col, "width": lw})

        callouts = []
        if 1.96 <= t <= 2.48:
            callouts.append({"center": list(mod.RIM_GRAB_WRIST), "radius_px": 11, "color": [80, 255, 120, 255], "dot": True})
        if 3.59 <= t <= 3.96:
            for cp in (st["wr_l"], st["wr_r"], st["ank_l"], st["ank_r"]):
                callouts.append({"center": list(cp), "radius_px": 9, "color": [80, 255, 120, 255]})
        if st["chest_flash"] > 0.15:
            callouts.append({"center": list(st["chest"]), "radius_px": 12 + 28 * (1.0 - st["chest_flash"]), "color": [255, 120, 40, int(230 * st["chest_flash"])]})

        inset = None
        if show_inset:
            inset = {
                "title": "Z-Y Elevation", "z_range": [-6.2, 2.0], "y_range": [-0.8, 4.6],
                "polylines": [
                    {"pts": [[-6.2, 0.0], [-5.6, 1.15], [-4.6, 0.28], [-2.5, 0.28], [-2.0, rim_y], [-1.1, 0.0], [2.0, 0.0]], "color": [135, 122, 118, 255], "width": 2},
                    {"pts": [[-5.2, lava_y], [-2.1, lava_y]], "color": [255, 105, 25, 255], "width": 3},
                    {"pts": [[-2.5, rim_y], [1.5, rim_y]], "color": [255, 195, 80, 110], "width": 1},
                    {"pts": [[st["pelvis"][2], st["pelvis"][1]], [st["chest"][2], st["chest"][1]], [st["head"][2], st["head"][1]]], "color": [110, 225, 255, 255], "width": 2},
                    {"pts": [[st["sh_l"][2], st["sh_l"][1]], [st["el_l"][2], st["el_l"][1]], [st["wr_l"][2], st["wr_l"][1]]], "color": [255, 200, 70, 255], "width": 2},
                    {"pts": [[st["hip_l"][2], st["hip_l"][1]], [st["kn_l"][2], st["kn_l"][1]], [st["ank_l"][2], st["ank_l"][1]]], "color": [170, 200, 255, 255], "width": 2},
                ],
            }

        pel_rel = st["pelvis"][1] - rim_y
        telem = f"Eye:{st['eye_glow']:.1f}  Erup:{erup:.2f}  Pelvis:{st['pelvis'][1]:+.2f}m"
        if 2.48 <= t <= 3.58:
            telem = f"Apex +{pel_rel:.2f}m rim | Foot +{min(st['ank_l'][1], st['ank_r'][1]) - mod.ANKLE_Y_PLANT - rim_y:.2f}m"
        elif 1.96 <= t <= 2.47:
            telem = f"Rim-Grab Pin Err: {mod.vlen(mod.vsub(st['wr_l'], mod.RIM_GRAB_WRIST))*1000:.2f} mm | Eye: 0.0"
        elif 3.60 <= t <= 3.96:
            err = max(mod.vlen(mod.vsub(st["wr_l"], mod.SLAM_WR_L)), mod.vlen(mod.vsub(st["ank_l"], mod.SLAM_ANK_L))) * 1000.0
            telem = f"Slam Contact Err: {err:.2f} mm | Eye: 0.0"
        elif t >= 6.70:
            telem = f"WrY:{0.5*(st['wr_l'][1]+st['wr_r'][1]):.2f}m | Plume:{st['plume_h']:.1f}m | ShockR:{st['shock_r']:.1f}m"

        panels.append({
            "title": label, "hud": telem, "sky_warmth": erup, "eye": list(eye), "target": list(at), "fov": math.radians(fov),
            "grid_y": 0.0, "disks": disks, "plumes": plumes, "orbs": orbs, "rings": rings,
            "spheres": spheres, "segments": segs, "callouts": callouts, "inset": inset,
        })
    return {"title": header, "cols": 4, "rows": 3, "panel_w": 512, "panel_h": 340, "header_h": 54, "panels": panels}


def main() -> int:
    mod = _load_pose_source()
    board = build_wireprim_board(mod)
    dest = Path("/Users/nicholasbardy/git/loft/out/tinker_rollouts/bespoke_to_loft_wireframe_rewrite/renders/turn2_loft_rewrite_12f.webp")
    wireframe_board.render_board(board, dest)
    print(f"Rendered Loft WirePrim 12f board: {dest}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
