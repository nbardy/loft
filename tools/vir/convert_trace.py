#!/usr/bin/env python3
"""Convert `exact_car` simulation traces into `loft-vir --trace` JSONL telemetry.

Supports all `exact_car` trajectory outputs (pure Python 3 stdlib, zero external deps):
  1. `road_trace`   : 32-float/row binary from `exact_car` `examples/road_trace` (`<f8`)
                      or GPU `road_gap.py` (`<f4` via `--dtype f32`).
  2. `actor_replay` : JSON from `rl/actor_replay` (`trials[k].telemetry.samples`, 49-element
                      full `State` -> runs exact closed-form 3-sphere wishbone kinematics
                      from `exact_car/src/kinematics.rs` when `--case` is provided!).
  3. `zup_jsonl`    : Line-delimited JSON with Z-up `p`, `r`, `psi`, optional `th`/`phi`/`hubs`.

Coordinate transform (Z-up right-handed -> Loft Y-up right-handed, det(C) = +1):
  (X, Y, Z)_loft = (x - ox, z - oz, -(y - oy))
  R_loft         = C @ R_zup @ C^T   = R_y(yaw) @ R_z(pitch) @ R_x(roll)
"""

from __future__ import annotations

import argparse
import json
import math
import struct
import sys
from pathlib import Path
from typing import Any

WHEEL_NAMES = ("wheel_fl", "wheel_fr", "wheel_rl", "wheel_rr")
CORNER_SIDES = (1.0, -1.0, 1.0, -1.0)  # +1 left (FL, RL), -1 right (FR, RR)

# Default sedan dimensions (matches exact_car/fixtures/sedan_case.json) used only if --case is omitted.
DEFAULT_C0 = (0.0, 0.0, 0.55)
DEFAULT_DESIGN_HUBS = (
    (1.35, 0.78, 0.30),
    (1.35, -0.78, 0.30),
    (-1.35, 0.78, 0.30),
    (-1.35, -0.78, 0.30),
)
DEFAULT_TIRE_RADII = (0.31, 0.31, 0.31, 0.31)
DEFAULT_STEER_GAIN = 1.7455129777833072
DEFAULT_WHEELBASE = 2.70
DEFAULT_TRACK = 1.56


# ---------------------------------------------------------------------------
# Pure-Python 3D vector & 3x3 matrix math (exact match to exact_car/src/linalg.rs)
# ---------------------------------------------------------------------------

Vec3 = tuple[float, float, float]
Mat3 = tuple[Vec3, Vec3, Vec3]  # row-major 3x3


def v_add(a: Vec3, b: Vec3) -> Vec3:
    return (a[0] + b[0], a[1] + b[1], a[2] + b[2])


def v_sub(a: Vec3, b: Vec3) -> Vec3:
    return (a[0] - b[0], a[1] - b[1], a[2] - b[2])


def v_scale(a: Vec3, s: float) -> Vec3:
    return (a[0] * s, a[1] * s, a[2] * s)


def v_dot(a: Vec3, b: Vec3) -> float:
    return a[0] * b[0] + a[1] * b[1] + a[2] * b[2]


def v_cross(a: Vec3, b: Vec3) -> Vec3:
    return (
        a[1] * b[2] - a[2] * b[1],
        a[2] * b[0] - a[0] * b[2],
        a[0] * b[1] - a[1] * b[0],
    )


def v_norm(a: Vec3) -> float:
    return math.sqrt(v_dot(a, a))


def v_unit(a: Vec3) -> Vec3:
    n = v_norm(a)
    if n < 1e-15:
        return (1.0, 0.0, 0.0)
    return (a[0] / n, a[1] / n, a[2] / n)


def m_identity() -> Mat3:
    return ((1.0, 0.0, 0.0), (0.0, 1.0, 0.0), (0.0, 0.0, 1.0))


def m_transpose(m: Mat3) -> Mat3:
    return (
        (m[0][0], m[1][0], m[2][0]),
        (m[0][1], m[1][1], m[2][1]),
        (m[0][2], m[1][2], m[2][2]),
    )


def m_col(m: Mat3, j: int) -> Vec3:
    return (m[0][j], m[1][j], m[2][j])


def m_mv(m: Mat3, v: Vec3) -> Vec3:
    return (v_dot(m[0], v), v_dot(m[1], v), v_dot(m[2], v))


def m_mul(a: Mat3, b: Mat3) -> Mat3:
    bt = m_transpose(b)
    return (
        (v_dot(a[0], bt[0]), v_dot(a[0], bt[1]), v_dot(a[0], bt[2])),
        (v_dot(a[1], bt[0]), v_dot(a[1], bt[1]), v_dot(a[1], bt[2])),
        (v_dot(a[2], bt[0]), v_dot(a[2], bt[1]), v_dot(a[2], bt[2])),
    )


def m_rot_axis(axis: Vec3, angle: float) -> Mat3:
    u = v_unit(axis)
    c = math.cos(angle)
    s = math.sin(angle)
    t = 1.0 - c
    x, y, z = u
    return (
        (c + x * x * t, x * y * t - z * s, x * z * t + y * s),
        (y * x * t + z * s, c + y * y * t, y * z * t - x * s),
        (z * x * t - y * s, z * y * t + x * s, c + z * z * t),
    )


def m_rot_x(a: float) -> Mat3:
    c, s = math.cos(a), math.sin(a)
    return ((1.0, 0.0, 0.0), (0.0, c, -s), (0.0, s, c))


def m_rot_y(a: float) -> Mat3:
    c, s = math.cos(a), math.sin(a)
    return ((c, 0.0, s), (0.0, 1.0, 0.0), (-s, 0.0, c))


def m_rot_z(a: float) -> Mat3:
    c, s = math.cos(a), math.sin(a)
    return ((c, -s, 0.0), (s, c, 0.0), (0.0, 0.0, 1.0))


def mat3_from_flat_row_major(vals: list[float] | tuple[float, ...]) -> Mat3:
    return (
        (float(vals[0]), float(vals[1]), float(vals[2])),
        (float(vals[3]), float(vals[4]), float(vals[5])),
        (float(vals[6]), float(vals[7]), float(vals[8])),
    )


# ---------------------------------------------------------------------------
# Coordinate conversion: Z-up (exact_car / VIR) -> Y-up (loft-vir / glTF)
# ---------------------------------------------------------------------------

def zup_point_to_loft(p: Vec3, origin: Vec3) -> Vec3:
    """(X, Y, Z)_loft = (x - ox, z - oz, -(y - oy))."""
    return (p[0] - origin[0], p[2] - origin[2], -(p[1] - origin[1]))


def zup_rot_to_loft(r: Mat3) -> Mat3:
    """Proper SO(3) conjugacy R_loft = C @ R_zup @ C^T."""
    return (
        (r[0][0], r[0][2], -r[0][1]),
        (r[2][0], r[2][2], -r[2][1]),
        (-r[1][0], -r[1][2], r[1][1]),
    )


def extract_loft_ypr(r_zup: Mat3) -> tuple[float, float, float]:
    """Extract (yaw, pitch, roll) such that R_loft == R_y(yaw) @ R_z(pitch) @ R_x(roll)."""
    yaw = math.atan2(r_zup[1][0], r_zup[0][0])
    s_pitch = max(-1.0, min(1.0, r_zup[2][0]))
    pitch = math.asin(s_pitch)
    roll = math.atan2(r_zup[2][1], r_zup[2][2])
    return (yaw, pitch, roll)


def mat4_col_major(r: Mat3, t: Vec3) -> list[float]:
    """Pack row-major 3x3 rotation + translation into WGSL/glTF column-major mat4x4<f32>."""
    return [
        r[0][0], r[1][0], r[2][0], 0.0,
        r[0][1], r[1][1], r[2][1], 0.0,
        r[0][2], r[1][2], r[2][2], 0.0,
        t[0], t[1], t[2], 1.0,
    ]


# ---------------------------------------------------------------------------
# Exact double-wishbone kinematics from exact_car/src/{model,kinematics}.rs
# ---------------------------------------------------------------------------

def _tri_frame(a: Vec3, b: Vec3, c: Vec3) -> Mat3:
    ex = v_unit(v_sub(b, a))
    ez = v_unit(v_cross(ex, v_sub(c, a)))
    ey = v_cross(ez, ex)
    return (ex, ey, ez)


def _sphere_intersect(
    a: Vec3, b: Vec3, c: Vec3, r: float, s: float, t: float, sign: float
) -> Vec3:
    ex, ey, ez = _tri_frame(a, b, c)
    d = v_dot(v_sub(b, a), ex)
    i = v_dot(v_sub(c, a), ex)
    j = v_dot(v_sub(c, a), ey)
    x = (r * r - s * s + d * d) / (2.0 * d)
    y = (r * r - t * t + i * i + j * j - 2.0 * i * x) / (2.0 * j)
    z2 = max(0.0, r * r - x * x - y * y)
    base = v_add(a, v_add(v_scale(ex, x), v_scale(ey, y)))
    return v_add(base, v_scale(ez, math.sqrt(z2) * sign))


class CarKinematics:
    """Minimal vehicle geometry extracted from an `exact_car` CASE.json."""

    def __init__(
        self,
        c0: Vec3 = DEFAULT_C0,
        rb0_chassis: Mat3 | None = None,
        design_hubs: tuple[Vec3, Vec3, Vec3, Vec3] = DEFAULT_DESIGN_HUBS,
        tire_radii: tuple[float, float, float, float] = DEFAULT_TIRE_RADII,
        steer_gain: float = DEFAULT_STEER_GAIN,
        wheelbase: float = DEFAULT_WHEELBASE,
        track: float = DEFAULT_TRACK,
        pivot: Vec3 | None = None,
        yaxis: Vec3 | None = None,
        corners: list[dict[str, Any]] | None = None,
    ) -> None:
        self.c0 = c0
        self.rb0_chassis = rb0_chassis if rb0_chassis is not None else m_identity()
        self.design_hubs = design_hubs
        self.tire_radii = tire_radii
        self.steer_gain = steer_gain
        self.wheelbase = wheelbase
        self.track = track
        self.pivot = pivot
        self.yaxis = yaxis
        self.corners = corners  # None if --case omitted

    @classmethod
    def from_case_json(cls, case: dict[str, Any]) -> "CarKinematics":
        model = case["model"]
        comp = case["components"]
        bodies: dict[int, dict[str, Any]] = {int(b["id"]): b for b in model["bodies"]}
        joints: list[dict[str, Any]] = list(model["joints"])

        chassis_id = int(comp["chassis"])
        yoke_id = int(comp["yoke"])
        ch = bodies[chassis_id]
        c0: Vec3 = (float(ch["position"][0]), float(ch["position"][1]), float(ch["position"][2]))
        rb0_ch: Mat3 = tuple(tuple(float(v) for v in row) for row in ch["rotation"])  # type: ignore[assignment]
        chassis_y = m_col(rb0_ch, 1)

        # Apply optional components.payload COM shift matching model.rs Load::join.
        payload = comp.get("payload")
        if isinstance(payload, dict) and payload:
            m0 = float(ch["mass"])
            total_m = m0 + sum(float(item["mass"]) for item in payload.values())
            cx = m0 * c0[0] + sum(float(item["mass"]) * float(item["at"][0]) for item in payload.values())
            cy = m0 * c0[1] + sum(float(item["mass"]) * float(item["at"][1]) for item in payload.values())
            cz = m0 * c0[2] + sum(float(item["mass"]) * float(item["at"][2]) for item in payload.values())
            c0 = (cx / total_m, cy / total_m, cz / total_m)

        def b_pos(bid: int) -> Vec3:
            p = bodies[bid]["position"]
            return (float(p[0]), float(p[1]), float(p[2]))

        def b_rot(bid: int) -> Mat3:
            r = bodies[bid]["rotation"]
            return (
                (float(r[0][0]), float(r[0][1]), float(r[0][2])),
                (float(r[1][0]), float(r[1][1]), float(r[1][2])),
                (float(r[2][0]), float(r[2][1]), float(r[2][2])),
            )

        def find_joint(a: int, b: int, kind: str) -> dict[str, Any]:
            for j in joints:
                if j["type"] == kind and ((int(j["i"]) == a and int(j["j"]) == b) or (int(j["i"]) == b and int(j["j"]) == a)):
                    return j
            raise ValueError(f"missing {kind} joint between body {a} and body {b}")

        def joint_pt_axis(a: int, b: int, kind: str) -> tuple[Vec3, Vec3]:
            j = find_joint(a, b, kind)
            bi = int(j["i"])
            ri = (float(j["ri"][0]), float(j["ri"][1]), float(j["ri"][2]))
            ai = (float(j["axis_i"][0]), float(j["axis_i"][1]), float(j["axis_i"][2]))
            pt = v_add(b_pos(bi), m_mv(b_rot(bi), ri))
            ax = m_mv(b_rot(bi), ai)
            return pt, v_unit(ax)

        pivot, yaxis = joint_pt_axis(chassis_id, yoke_id, "revolute")

        corners_out: list[dict[str, Any]] = []
        design_hubs_list: list[Vec3] = []
        for c_rec in comp["corners"]:
            lower = int(c_rec["lower"])
            upper = int(c_rec["upper"])
            upright = int(c_rec["upright"])
            tie = int(c_rec["tie"])
            wheel = int(c_rec["wheel"])

            lp, la = joint_pt_axis(chassis_id, lower, "revolute")
            up, ua = joint_pt_axis(chassis_id, upper, "revolute")
            lo, _ = joint_pt_axis(lower, upright, "spherical")
            hi, _ = joint_pt_axis(upper, upright, "spherical")
            end, _ = joint_pt_axis(tie, upright, "spherical")
            steered = any(
                (int(j["i"]) == tie and int(j["j"]) == yoke_id)
                or (int(j["i"]) == yoke_id and int(j["j"]) == tie)
                for j in joints
            )
            anchor, _ = joint_pt_axis(yoke_id if steered else chassis_id, tie, "spherical")
            hub, axle = joint_pt_axis(upright, wheel, "revolute")
            if v_dot(axle, chassis_y) < 0.0:
                axle = v_scale(axle, -1.0)
            h1 = v_dot(v_sub(hi, up), v_cross(ua, v_sub(lo, up)))
            h2 = v_dot(v_sub(end, lo), v_cross(v_sub(hi, lo), v_sub(anchor, lo)))
            radii = (
                v_norm(v_sub(hi, up)),
                v_norm(v_sub(hi, v_add(up, ua))),
                v_norm(v_sub(hi, lo)),
                v_norm(v_sub(end, lo)),
                v_norm(v_sub(end, hi)),
                v_norm(v_sub(end, anchor)),
            )
            design_hubs_list.append(hub)
            corners_out.append({
                "lp": lp, "up": up, "lo": lo, "hi": hi, "end": end,
                "anchor": anchor, "hub": hub, "la": la, "ua": ua, "axle": axle,
                "signs": (1.0 if h1 >= 0.0 else -1.0, 1.0 if h2 >= 0.0 else -1.0),
                "r": radii,
                "frame0": _tri_frame(lo, hi, end),
                "steered": steered,
            })

        if "tires" in comp:
            rf = float(comp["tires"]["front"]["radius"])
            rr = float(comp["tires"]["rear"]["radius"])
            tire_radii = (rf, rf, rr, rr)
        else:
            r0 = float(comp["tire"]["radius"])
            tire_radii = (r0, r0, r0, r0)

        lap = case.get("lap", {})
        steer_gain = float(lap.get("gain", DEFAULT_STEER_GAIN))
        dh = tuple(design_hubs_list)
        wheelbase = abs(0.5 * (dh[0][0] + dh[1][0]) - 0.5 * (dh[2][0] + dh[3][0]))
        track = 0.5 * (abs(dh[0][1] - dh[1][1]) + abs(dh[2][1] - dh[3][1]))
        return cls(
            c0=c0,
            rb0_chassis=rb0_ch,
            design_hubs=(dh[0], dh[1], dh[2], dh[3]),
            tire_radii=tire_radii,
            steer_gain=steer_gain,
            wheelbase=wheelbase if wheelbase > 1e-3 else DEFAULT_WHEELBASE,
            track=track if track > 1e-3 else DEFAULT_TRACK,
            pivot=pivot,
            yaxis=yaxis,
            corners=corners_out,
        )

    def corner_pose(
        self, c: int, psi: float, theta: float, phi: float
    ) -> tuple[Vec3, Mat3, Mat3, Vec3]:
        """Exact `exact_car::kinematics::corner_pose` -> (hub, rot_upright, rot_wheel, axle)."""
        assert self.corners is not None and self.pivot is not None and self.yaxis is not None
        g = self.corners[c]
        lr = m_rot_axis(g["la"], theta)
        low = v_add(g["lp"], m_mv(lr, v_sub(g["lo"], g["lp"])))
        r0, r1, r2, r3, r4, r5 = g["r"]
        s0, s1 = g["signs"]
        high = _sphere_intersect(g["up"], v_add(g["up"], g["ua"]), low, r0, r1, r2, s0)
        if g["steered"]:
            rack = m_rot_axis(self.yaxis, psi)
            anchor = v_add(self.pivot, m_mv(rack, v_sub(g["anchor"], self.pivot)))
        else:
            anchor = g["anchor"]
        tie = _sphere_intersect(low, high, anchor, r3, r4, r5, s1)
        ur = m_mul(m_transpose(_tri_frame(low, high, tie)), g["frame0"])
        wr = m_mul(ur, m_rot_axis(g["axle"], phi))
        hub = v_add(low, m_mv(ur, v_sub(g["hub"], g["lo"])))
        axle = m_mv(ur, g["axle"])
        return hub, ur, wr, axle


# ---------------------------------------------------------------------------
# Sample assembly (Loft Y-up JSONL record)
# ---------------------------------------------------------------------------

def build_trace_record(
    t: float,
    p_zup: Vec3,
    r_state: Mat3,
    car: CarKinematics,
    origin: Vec3,
    psi: float,
    hubs_zup: tuple[Vec3, Vec3, Vec3, Vec3] | None,
    wheel_rots_zup: tuple[Mat3, Mat3, Mat3, Mat3] | None,
    wheel_steers: tuple[float, float, float, float],
    wheel_cambers: tuple[float, float, float, float],
    wheel_spins: tuple[float, float, float, float],
    wheel_heaves: tuple[float, float, float, float],
    wheel_loads: tuple[float, float, float, float] | None = None,
    station_m: float | None = None,
    speed_m_s: float | None = None,
    controls: tuple[float, float, float] | None = None,
    local_align: Mat3 | None = None,
) -> dict[str, Any]:
    r_ch_zup = m_mul(r_state, car.rb0_chassis)
    # Subtract chassis design COM offset so Y=0 aligns with gt_car.glb ground/tire plane.
    p_ref_zup = v_sub(p_zup, m_mv(r_ch_zup, car.c0))
    p_ref_loft = zup_point_to_loft(p_ref_zup, origin)
    r_ch_loft = zup_rot_to_loft(r_ch_zup)
    if local_align is not None:
        r_ch_loft = m_mul(r_ch_loft, local_align)
    yaw, pitch, roll = extract_loft_ypr(r_ch_zup)

    h_fl, h_fr, h_rl, h_rr = wheel_heaves
    susp_heave = 0.25 * (h_fl + h_fr + h_rl + h_rr)
    susp_roll = math.atan2(0.5 * ((h_fr - h_fl) + (h_rr - h_rl)), car.track)
    susp_pitch = math.atan2(0.5 * ((h_rl + h_rr) - (h_fl + h_fr)), car.wheelbase)

    wheels_obj: dict[str, Any] = {}
    for c, name in enumerate(WHEEL_NAMES):
        if hubs_zup is not None:
            hw_zup = hubs_zup[c]
        else:
            up_d = m_col(car.rb0_chassis, 2)
            hub_loc = v_add(car.design_hubs[c], v_scale(up_d, wheel_heaves[c]))
            hw_zup = v_add(p_zup, m_mv(r_state, v_sub(hub_loc, car.c0)))
        hw_loft = zup_point_to_loft(hw_zup, origin)

        if wheel_rots_zup is not None:
            rw_loft = zup_rot_to_loft(wheel_rots_zup[c])
        else:
            # Synthesize wheel rotation from chassis + scalar steer/camber/spin in Loft Y-up.
            # Spin about +y_left (Z-up) == -Z_right (Loft Y-up) -> R_z(-spin).
            r_local = m_mul(
                m_rot_y(wheel_steers[c]),
                m_mul(m_rot_x(-CORNER_SIDES[c] * wheel_cambers[c]), m_rot_z(-wheel_spins[c])),
            )
            rw_loft = m_mul(zup_rot_to_loft(r_ch_zup), r_local)
        if local_align is not None:
            rw_loft = m_mul(rw_loft, local_align)

        w_entry: dict[str, Any] = {
            "pos": [round(hw_loft[0], 6), round(hw_loft[1], 6), round(hw_loft[2], 6)],
            "matrix": [round(v, 7) for v in mat4_col_major(rw_loft, hw_loft)],
            "steer": round(wheel_steers[c], 6),
            "camber": round(wheel_cambers[c], 6),
            "spin": round(wheel_spins[c], 6),
            "heave": round(wheel_heaves[c], 6),
        }
        if wheel_loads is not None:
            w_entry["load_n"] = round(wheel_loads[c], 2)
        wheels_obj[name] = w_entry

    avg_front_steer = 0.5 * (wheel_steers[0] + wheel_steers[1])
    avg_spin = 0.25 * sum(wheel_spins)
    rec: dict[str, Any] = {
        "t": round(t, 6),
        "x": round(p_ref_loft[0], 6),
        "y": round(p_ref_loft[1], 6),
        "z": round(p_ref_loft[2], 6),
        "yaw": round(yaw, 6),
        "pitch": round(pitch, 6),
        "roll": round(roll, 6),
        "steer": round(avg_front_steer, 6),
        "wheel_spin": round(avg_spin, 6),
        "heave": round(susp_heave, 6),
        "susp_roll": round(susp_roll, 6),
        "susp_pitch": round(susp_pitch, 6),
        "chassis_matrix": [round(v, 7) for v in mat4_col_major(r_ch_loft, p_ref_loft)],
        "wheels": wheels_obj,
    }
    if station_m is not None:
        rec["station_m"] = round(station_m, 4)
    if speed_m_s is not None:
        rec["speed_m_s"] = round(speed_m_s, 4)
    if controls is not None:
        rec["controls"] = {
            "rack_rad": round(controls[0], 6),
            "throttle": round(controls[1], 6),
            "brake": round(controls[2], 6),
        }
    else:
        rec["controls"] = {"rack_rad": round(psi, 6)}
    return rec


# ---------------------------------------------------------------------------
# Input readers
# ---------------------------------------------------------------------------

def convert_road_trace(
    path: Path,
    car: CarKinematics,
    origin: Vec3,
    dtype: str,
    local_align: Mat3 | None,
) -> list[dict[str, Any]]:
    """Read 32-float/row binary produced by `exact_car` `examples/road_trace` or `road_gap.py`."""
    fmt = "<32d" if dtype == "f64" else "<32f"
    row_size = struct.calcsize(fmt)
    raw = path.read_bytes()
    if len(raw) % row_size != 0:
        raise ValueError(f"{path}: byte size {len(raw)} is not a multiple of {row_size} ({fmt})")
    n_rows = len(raw) // row_size
    up_d = m_col(car.rb0_chassis, 2)

    records: list[dict[str, Any]] = []
    spins = [0.0, 0.0, 0.0, 0.0]
    prev_t: float | None = None
    prev_hubs: tuple[Vec3, Vec3, Vec3, Vec3] | None = None

    for idx in range(n_rows):
        row = struct.unpack_from(fmt, raw, idx * row_size)
        t = float(row[0])
        p = (float(row[1]), float(row[2]), float(row[3]))
        r_st = mat3_from_flat_row_major(row[4:13])
        hubs = (
            (float(row[13]), float(row[14]), float(row[15])),
            (float(row[16]), float(row[17]), float(row[18])),
            (float(row[19]), float(row[20]), float(row[21])),
            (float(row[22]), float(row[23]), float(row[24])),
        )
        loads = (float(row[25]), float(row[26]), float(row[27]), float(row[28]))
        station = float(row[29])
        v_fwd = float(row[30])
        psi = float(row[31])

        # Exact chassis-relative suspension travel per corner from world hub positions.
        rt = m_transpose(r_st)
        heaves_list: list[float] = []
        for c in range(4):
            hub_loc = v_add(car.c0, m_mv(rt, v_sub(hubs[c], p)))
            heaves_list.append(v_dot(v_sub(hub_loc, car.design_hubs[c]), up_d))
        heaves = (heaves_list[0], heaves_list[1], heaves_list[2], heaves_list[3])

        # Integrate per-wheel spin from each hub's travel along chassis forward (captures cornering diff).
        if prev_t is not None and prev_hubs is not None and t > prev_t:
            dt = t - prev_t
            fwd_w = m_col(m_mul(r_st, car.rb0_chassis), 0)
            for c in range(4):
                ds_hub = v_dot(v_sub(hubs[c], prev_hubs[c]), fwd_w)
                spins[c] += ds_hub / car.tire_radii[c]
        prev_t = t
        prev_hubs = hubs

        # Front wheel road steer from yoke angle psi and steering ratio `lap.gain`.
        delta_front = psi * car.steer_gain
        steers = (delta_front, delta_front, 0.0, 0.0)
        cambers = (0.0, 0.0, 0.0, 0.0)

        records.append(
            build_trace_record(
                t=t,
                p_zup=p,
                r_state=r_st,
                car=car,
                origin=origin,
                psi=psi,
                hubs_zup=hubs,
                wheel_rots_zup=None,
                wheel_steers=steers,
                wheel_cambers=cambers,
                wheel_spins=(spins[0], spins[1], spins[2], spins[3]),
                wheel_heaves=heaves,
                wheel_loads=loads,
                station_m=station,
                speed_m_s=v_fwd,
                local_align=local_align,
            )
        )
    return records


def convert_actor_replay(
    path: Path,
    car: CarKinematics,
    origin: Vec3,
    dt: float,
    trial_index: int,
    local_align: Mat3 | None,
) -> list[dict[str, Any]]:
    """Read `rl/actor_replay` JSON (`trials[trial_index].telemetry.samples`, 49-float State)."""
    data = json.loads(path.read_text(encoding="utf-8"))
    trials = data.get("trials")
    if not isinstance(trials, list) or trial_index >= len(trials):
        raise ValueError(f"{path}: trial {trial_index} not found in trials")
    telemetry = trials[trial_index].get("telemetry")
    if not isinstance(telemetry, dict) or "samples" not in telemetry:
        raise ValueError(f"{path}: trial {trial_index} has no telemetry.samples")

    up_d = m_col(car.rb0_chassis, 2)
    rb0_t = m_transpose(car.rb0_chassis)
    records: list[dict[str, Any]] = []

    for row in telemetry["samples"]:
        step_idx = int(row[0])
        st = [float(v) for v in row[1]]
        if len(st) < 44:
            raise ValueError(f"expected >=44 state values in actor_replay sample, got {len(st)}")
        station = float(row[2])
        t = step_idx * dt
        p = (st[0], st[1], st[2])
        r_st = mat3_from_flat_row_major(st[3:12])
        psi = st[12]
        th = (st[13], st[14], st[15], st[16])
        phi = (st[21], st[22], st[23], st[24])
        v_world = (st[25], st[26], st[27])
        fwd_w = m_col(m_mul(r_st, car.rb0_chassis), 0)
        v_fwd = v_dot(v_world, fwd_w)

        if car.corners is not None:
            hubs_w: list[Vec3] = []
            wrots_w: list[Mat3] = []
            steers_l: list[float] = []
            cambers_l: list[float] = []
            heaves_l: list[float] = []
            for c in range(4):
                hub_loc, _ur, wr, axle_loc = car.corner_pose(c, psi, th[c], phi[c])
                hubs_w.append(v_add(p, m_mv(r_st, v_sub(hub_loc, car.c0))))
                wrots_w.append(m_mul(r_st, wr))
                axle_b = m_mv(rb0_t, axle_loc)
                steers_l.append(math.atan2(-axle_b[0], axle_b[1]))
                cambers_l.append(-CORNER_SIDES[c] * math.asin(max(-1.0, min(1.0, axle_b[2]))))
                heaves_l.append(v_dot(v_sub(hub_loc, car.design_hubs[c]), up_d))
            hubs_arg: tuple[Vec3, Vec3, Vec3, Vec3] | None = (hubs_w[0], hubs_w[1], hubs_w[2], hubs_w[3])
            wrots_arg: tuple[Mat3, Mat3, Mat3, Mat3] | None = (wrots_w[0], wrots_w[1], wrots_w[2], wrots_w[3])
            steers = (steers_l[0], steers_l[1], steers_l[2], steers_l[3])
            cambers = (cambers_l[0], cambers_l[1], cambers_l[2], cambers_l[3])
            heaves = (heaves_l[0], heaves_l[1], heaves_l[2], heaves_l[3])
        else:
            delta_f = psi * car.steer_gain
            hubs_arg = None
            wrots_arg = None
            steers = (delta_f, delta_f, 0.0, 0.0)
            cambers = (0.0, 0.0, 0.0, 0.0)
            heaves = (0.0, 0.0, 0.0, 0.0)

        records.append(
            build_trace_record(
                t=t,
                p_zup=p,
                r_state=r_st,
                car=car,
                origin=origin,
                psi=psi,
                hubs_zup=hubs_arg,
                wheel_rots_zup=wrots_arg,
                wheel_steers=steers,
                wheel_cambers=cambers,
                wheel_spins=phi,
                wheel_heaves=heaves,
                station_m=station,
                speed_m_s=v_fwd,
                local_align=local_align,
            )
        )
    return records


def convert_zup_jsonl(
    path: Path,
    car: CarKinematics,
    origin: Vec3,
    local_align: Mat3 | None,
) -> list[dict[str, Any]]:
    """Read raw Z-up JSONL rows containing `t`, `p`, `r` (3x3 or 9 floats), `psi`, optional `th`/`phi`/`hubs`."""
    up_d = m_col(car.rb0_chassis, 2)
    rb0_t = m_transpose(car.rb0_chassis)
    records: list[dict[str, Any]] = []

    for line_no, raw_line in enumerate(path.read_text(encoding="utf-8").splitlines(), start=1):
        line = raw_line.strip()
        if not line:
            continue
        obj = json.loads(line)
        t = float(obj.get("t", 0.0))
        pv = obj["p"]
        p = (float(pv[0]), float(pv[1]), float(pv[2]))
        rv = obj["r"]
        if len(rv) == 3 and isinstance(rv[0], list):
            r_st = mat3_from_flat_row_major([x for row in rv for x in row])
        elif len(rv) == 9:
            r_st = mat3_from_flat_row_major(rv)
        else:
            raise ValueError(f"{path}:{line_no}: expected 3x3 or 9-element rotation `r`")
        psi = float(obj.get("psi", 0.0))
        phi_raw = obj.get("phi", [0.0, 0.0, 0.0, 0.0])
        phi = (float(phi_raw[0]), float(phi_raw[1]), float(phi_raw[2]), float(phi_raw[3]))
        th_raw = obj.get("th")

        hubs_arg: tuple[Vec3, Vec3, Vec3, Vec3] | None = None
        wrots_arg: tuple[Mat3, Mat3, Mat3, Mat3] | None = None
        if th_raw is not None and car.corners is not None:
            th = (float(th_raw[0]), float(th_raw[1]), float(th_raw[2]), float(th_raw[3]))
            hubs_w, wrots_w, steers_l, cambers_l, heaves_l = [], [], [], [], []
            for c in range(4):
                hub_loc, _ur, wr, axle_loc = car.corner_pose(c, psi, th[c], phi[c])
                hubs_w.append(v_add(p, m_mv(r_st, v_sub(hub_loc, car.c0))))
                wrots_w.append(m_mul(r_st, wr))
                axle_b = m_mv(rb0_t, axle_loc)
                steers_l.append(math.atan2(-axle_b[0], axle_b[1]))
                cambers_l.append(-CORNER_SIDES[c] * math.asin(max(-1.0, min(1.0, axle_b[2]))))
                heaves_l.append(v_dot(v_sub(hub_loc, car.design_hubs[c]), up_d))
            hubs_arg = (hubs_w[0], hubs_w[1], hubs_w[2], hubs_w[3])
            wrots_arg = (wrots_w[0], wrots_w[1], wrots_w[2], wrots_w[3])
            steers = (steers_l[0], steers_l[1], steers_l[2], steers_l[3])
            cambers = (cambers_l[0], cambers_l[1], cambers_l[2], cambers_l[3])
            heaves = (heaves_l[0], heaves_l[1], heaves_l[2], heaves_l[3])
        else:
            delta_f = psi * car.steer_gain
            steers = (delta_f, delta_f, 0.0, 0.0)
            cambers = (0.0, 0.0, 0.0, 0.0)
            if "hubs" in obj:
                hb = obj["hubs"]
                hubs_arg = tuple((float(h[0]), float(h[1]), float(h[2])) for h in hb)  # type: ignore[assignment]
                rt = m_transpose(r_st)
                heaves = tuple(
                    v_dot(v_sub(v_add(car.c0, m_mv(rt, v_sub(hubs_arg[c], p))), car.design_hubs[c]), up_d)
                    for c in range(4)
                )  # type: ignore[assignment]
            else:
                heaves = (0.0, 0.0, 0.0, 0.0)

        loads_raw = obj.get("load")
        loads = (
            (float(loads_raw[0]), float(loads_raw[1]), float(loads_raw[2]), float(loads_raw[3]))
            if loads_raw is not None
            else None
        )
        cmd_raw = obj.get("cmd")
        controls = (
            (float(cmd_raw[0]), float(cmd_raw[1]), float(cmd_raw[2]))
            if cmd_raw is not None
            else None
        )
        records.append(
            build_trace_record(
                t=t,
                p_zup=p,
                r_state=r_st,
                car=car,
                origin=origin,
                psi=psi,
                hubs_zup=hubs_arg,
                wheel_rots_zup=wrots_arg,
                wheel_steers=steers,
                wheel_cambers=cambers,
                wheel_spins=phi,
                wheel_heaves=heaves,
                wheel_loads=loads,
                station_m=float(obj["station_m"]) if "station_m" in obj else None,
                speed_m_s=float(obj["speed_m_s"]) if "speed_m_s" in obj else None,
                controls=controls,
                local_align=local_align,
            )
        )
    return records


def mat3_log(r: Mat3) -> Vec3:
    """SO(3) logarithm -> rotation vector (axis * angle)."""
    tr = max(-1.0, min(1.0, (r[0][0] + r[1][1] + r[2][2] - 1.0) * 0.5))
    theta = math.acos(tr)
    w = (r[2][1] - r[1][2], r[0][2] - r[2][0], r[1][0] - r[0][1])
    if theta < 1e-8:
        return v_scale(w, 0.5)
    s = math.sin(theta)
    if abs(s) < 1e-8:
        diag = (r[0][0], r[1][1], r[2][2])
        k = max(range(3), key=lambda idx: diag[idx])
        axis_raw = (
            r[0][k] + (1.0 if k == 0 else 0.0),
            r[1][k] + (1.0 if k == 1 else 0.0),
            r[2][k] + (1.0 if k == 2 else 0.0),
        )
        return v_scale(v_unit(axis_raw), theta)
    return v_scale(w, 0.5 * theta / s)


def mat3_exp(w: Vec3) -> Mat3:
    """SO(3) exponential (Rodrigues) from rotation vector -> 3x3 rotation."""
    theta = v_norm(w)
    if theta < 1e-12:
        return m_identity()
    return m_rot_axis(w, theta)


def m_slerp(r0: Mat3, r1: Mat3, alpha: float) -> Mat3:
    """Geodesic SO(3) spherical linear interpolation between rotation matrices."""
    if alpha <= 0.0:
        return r0
    if alpha >= 1.0:
        return r1
    return m_mul(r0, mat3_exp(v_scale(mat3_log(m_mul(m_transpose(r0), r1)), alpha)))


def mat3_from_col_major_mat4(m: list[float]) -> Mat3:
    return (
        (float(m[0]), float(m[4]), float(m[8])),
        (float(m[1]), float(m[5]), float(m[9])),
        (float(m[2]), float(m[6]), float(m[10])),
    )


def extract_ypr_from_loft(r_loft: Mat3) -> tuple[float, float, float]:
    """Invert R_loft == R_y(yaw) @ R_z(pitch) @ R_x(roll)."""
    yaw = math.atan2(-r_loft[2][0], r_loft[0][0])
    s_pitch = max(-1.0, min(1.0, r_loft[1][0]))
    pitch = math.asin(s_pitch)
    roll = math.atan2(-r_loft[1][2], r_loft[1][1])
    return (yaw, pitch, roll)


def _lerp_float(a: float, b: float, alpha: float) -> float:
    return (1.0 - alpha) * a + alpha * b


def _lerp_scalar_or_list(a: Any, b: Any, alpha: float, digits: int) -> Any:
    if isinstance(a, list) and isinstance(b, list):
        return [round(_lerp_float(float(x), float(y), alpha), digits) for x, y in zip(a, b)]
    return round(_lerp_float(float(a), float(b), alpha), digits)


def _interp_record(r0: dict[str, Any], r1: dict[str, Any], tk: float, alpha: float) -> dict[str, Any]:
    if alpha <= 0.0:
        out = dict(r0)
        out["t"] = round(tk, 6)
        return out
    if alpha >= 1.0:
        out = dict(r1)
        out["t"] = round(tk, 6)
        return out

    x = _lerp_float(float(r0["x"]), float(r1["x"]), alpha)
    y = _lerp_float(float(r0["y"]), float(r1["y"]), alpha)
    z = _lerp_float(float(r0["z"]), float(r1["z"]), alpha)

    rot0 = m_mul(m_rot_y(float(r0["yaw"])), m_mul(m_rot_z(float(r0["pitch"])), m_rot_x(float(r0["roll"]))))
    rot1 = m_mul(m_rot_y(float(r1["yaw"])), m_mul(m_rot_z(float(r1["pitch"])), m_rot_x(float(r1["roll"]))))
    rot_i = m_slerp(rot0, rot1, alpha)
    yaw, pitch, roll = extract_ypr_from_loft(rot_i)

    rec: dict[str, Any] = {
        "t": round(tk, 6),
        "x": round(x, 6),
        "y": round(y, 6),
        "z": round(z, 6),
        "yaw": round(yaw, 6),
        "pitch": round(pitch, 6),
        "roll": round(roll, 6),
        "steer": _lerp_scalar_or_list(r0["steer"], r1["steer"], alpha, 6),
        "wheel_spin": _lerp_scalar_or_list(r0["wheel_spin"], r1["wheel_spin"], alpha, 6),
    }

    for key in ("heave", "susp_roll", "susp_pitch"):
        if key in r0 and key in r1:
            rec[key] = round(_lerp_float(float(r0[key]), float(r1[key]), alpha), 6)

    if "chassis_matrix" in r0 and "chassis_matrix" in r1:
        rc0 = mat3_from_col_major_mat4(r0["chassis_matrix"])
        rc1 = mat3_from_col_major_mat4(r1["chassis_matrix"])
        rc = m_slerp(rc0, rc1, alpha)
        rec["chassis_matrix"] = [round(v, 7) for v in mat4_col_major(rc, (x, y, z))]

    if "wheels" in r0 and "wheels" in r1:
        wheels_out: dict[str, Any] = {}
        for name, w0 in r0["wheels"].items():
            w1 = r1["wheels"][name]
            pos = (
                _lerp_float(float(w0["pos"][0]), float(w1["pos"][0]), alpha),
                _lerp_float(float(w0["pos"][1]), float(w1["pos"][1]), alpha),
                _lerp_float(float(w0["pos"][2]), float(w1["pos"][2]), alpha),
            )
            rw = m_slerp(
                mat3_from_col_major_mat4(w0["matrix"]),
                mat3_from_col_major_mat4(w1["matrix"]),
                alpha,
            )
            w_entry: dict[str, Any] = {
                "pos": [round(pos[0], 6), round(pos[1], 6), round(pos[2], 6)],
                "matrix": [round(v, 7) for v in mat4_col_major(rw, pos)],
                "steer": round(_lerp_float(float(w0["steer"]), float(w1["steer"]), alpha), 6),
                "camber": round(_lerp_float(float(w0["camber"]), float(w1["camber"]), alpha), 6),
                "spin": round(_lerp_float(float(w0["spin"]), float(w1["spin"]), alpha), 6),
                "heave": round(_lerp_float(float(w0["heave"]), float(w1["heave"]), alpha), 6),
            }
            if "load_n" in w0 and "load_n" in w1:
                w_entry["load_n"] = round(_lerp_float(float(w0["load_n"]), float(w1["load_n"]), alpha), 2)
            wheels_out[name] = w_entry
        rec["wheels"] = wheels_out

    for key in ("station_m", "speed_m_s"):
        if key in r0 and key in r1:
            rec[key] = round(_lerp_float(float(r0[key]), float(r1[key]), alpha), 4)

    if "controls" in r0 and "controls" in r1:
        c0, c1 = r0["controls"], r1["controls"]
        rec["controls"] = {
            k: round(_lerp_float(float(c0[k]), float(c1[k]), alpha), 6)
            for k in c0
            if k in c1
        }

    return rec


def downsample(records: list[dict[str, Any]], stride: int, fps: float | None) -> list[dict[str, Any]]:
    if stride > 1:
        records = records[::stride]
    if fps is not None and fps > 0.0 and len(records) >= 2:
        t0 = float(records[0]["t"])
        t_end = float(records[-1]["t"])
        span = t_end - t0
        if span > 0.0:
            n_frames = int(math.floor(span * fps + 1e-9)) + 1
            resampled: list[dict[str, Any]] = []
            idx = 0
            last_idx = len(records) - 2
            for k in range(n_frames):
                tk = t0 + k / fps
                while idx < last_idx and float(records[idx + 1]["t"]) < tk:
                    idx += 1
                r0 = records[idx]
                r1 = records[idx + 1]
                ta = float(r0["t"])
                tb = float(r1["t"])
                dt = tb - ta
                alpha = 0.0 if dt <= 1e-12 else max(0.0, min(1.0, (tk - ta) / dt))
                resampled.append(_interp_record(r0, r1, tk, alpha))
            records = resampled
    return records


# ---------------------------------------------------------------------------
# Built-in mathematical & schema self-test
# ---------------------------------------------------------------------------

def run_self_test() -> None:
    # 1. Verify Z-up -> Y-up conjugacy matches R_y(yaw) @ R_z(pitch) @ R_x(roll) exactly.
    for yaw, pitch, roll in [(0.0, 0.0, 0.0), (0.73, 0.12, -0.09), (-2.41, -0.18, 0.14)]:
        # In Z-up: yaw about +z, nose-up pitch is -pitch about +y_left, roll is +roll about +x_fwd.
        r_zup = m_mul(m_rot_z(yaw), m_mul(m_rot_y(-pitch), m_rot_x(roll)))
        r_loft = zup_rot_to_loft(r_zup)
        y2, p2, r2 = extract_loft_ypr(r_zup)
        r_recon = m_mul(m_rot_y(y2), m_mul(m_rot_z(p2), m_rot_x(r2)))
        assert abs(y2 - yaw) < 1e-12, (y2, yaw)
        assert abs(p2 - pitch) < 1e-12, (p2, pitch)
        assert abs(r2 - roll) < 1e-12, (r2, roll)
        for i in range(3):
            for j in range(3):
                assert abs(r_loft[i][j] - r_recon[i][j]) < 1e-12, (r_loft, r_recon)

    # 2. Verify wheel spin sign: positive phi around +y_left moves wheel top (+Y) toward +X (forward).
    r_spin_zup = m_rot_axis((0.0, 1.0, 0.0), 0.35)
    r_spin_loft = zup_rot_to_loft(r_spin_zup)
    top_after = m_mv(r_spin_loft, (0.0, 1.0, 0.0))
    assert top_after[0] > 0.3 and abs(top_after[0] - math.sin(0.35)) < 1e-12, top_after

    # 3. Verify ground reference subtraction prevents floating by c0.z.
    car = CarKinematics()
    origin = (68.501, 936.9669, 0.0)
    p_com = (68.501, 936.9669, 0.55)
    rec = build_trace_record(
        t=0.0,
        p_zup=p_com,
        r_state=m_identity(),
        car=car,
        origin=origin,
        psi=0.1,
        hubs_zup=None,
        wheel_rots_zup=None,
        wheel_steers=(0.17, 0.17, 0.0, 0.0),
        wheel_cambers=(-0.02, -0.02, -0.01, -0.01),
        wheel_spins=(1.0, 1.0, 1.0, 1.0),
        wheel_heaves=(0.03, 0.01, -0.01, -0.03),
    )
    assert abs(rec["x"]) < 1e-6 and abs(rec["y"]) < 1e-6 and abs(rec["z"]) < 1e-6, rec
    assert rec["susp_roll"] < 0.0, rec["susp_roll"]  # left compressed more than right -> leaning left (< 0)
    assert rec["susp_pitch"] < 0.0, rec["susp_pitch"]  # front compressed more than rear -> brake dive (< 0)
    assert len(rec["chassis_matrix"]) == 16
    assert set(rec["wheels"].keys()) == set(WHEEL_NAMES)

    # 4. Verify road_trace 32-f64 binary round-trip in memory via tempfile.
    import tempfile
    with tempfile.NamedTemporaryFile(suffix=".bin", delete=True) as tmp:
        r0 = m_rot_z(0.25)
        r_flat = [x for row in r0 for x in row]
        hubs_flat = [
            x
            for h in car.design_hubs
            for x in v_add(p_com, m_mv(r0, v_sub(h, car.c0)))
        ]
        row_a = [0.0, *p_com, *r_flat, *hubs_flat, 3000.0, 3000.0, 3000.0, 3000.0, 0.0, 20.0, 0.05]
        p_next = v_add(p_com, v_scale(m_col(r0, 0), 0.5))
        hubs_next = [
            x
            for h in car.design_hubs
            for x in v_add(p_next, m_mv(r0, v_sub(h, car.c0)))
        ]
        row_b = [0.025, *p_next, *r_flat, *hubs_next, 3100.0, 2900.0, 3100.0, 2900.0, 0.5, 20.0, 0.05]
        tmp.write(struct.pack("<32d", *row_a) + struct.pack("<32d", *row_b))
        tmp.flush()
        recs = convert_road_trace(Path(tmp.name), car, origin, "f64", None)
        assert len(recs) == 2
        assert abs(recs[0]["yaw"] - 0.25) < 1e-5
        assert abs(recs[1]["wheel_spin"] - (0.5 / 0.31)) < 1e-4, recs[1]["wheel_spin"]
        assert abs(recs[1]["steer"] - (0.05 * car.steer_gain)) < 1e-5
    print("convert_trace.py self-test OK")


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--input", type=Path, help="Input exact_car trace file (.bin, .json, or .jsonl)")
    ap.add_argument("--out", type=Path, help="Output loft-vir JSONL path")
    ap.add_argument(
        "--format",
        choices=("auto", "road_trace", "actor_replay", "zup_jsonl"),
        default="auto",
        help="Input trace format (default: auto-detect by extension)",
    )
    ap.add_argument("--dtype", choices=("f64", "f32"), default="f64", help="Binary float width for road_trace")
    ap.add_argument("--case", type=Path, help="Optional exact_car CASE.json (provides c0, hardpoints, tire radius, gain)")
    ap.add_argument("--vir-meta", type=Path, help="Optional vir_meta.json (provides Z-up origin [ox, oy, oz])")
    ap.add_argument("--origin", type=str, help="Explicit Z-up origin 'ox,oy,oz' (overrides --vir-meta)")
    ap.add_argument("--dt", type=float, default=0.025, help="Physics step dt in seconds for actor_replay (default: 0.025)")
    ap.add_argument("--trial", type=int, default=0, help="Trial index for actor_replay JSON (default: 0)")
    ap.add_argument(
        "--car-forward",
        choices=("+x", "+z", "-z"),
        default="+x",
        help="Local forward axis of gt_car.glb in Y-up space (default: +x)",
    )
    ap.add_argument("--stride", type=int, default=1, help="Keep every N-th sample (default: 1)")
    ap.add_argument("--fps", type=float, default=None, help="Optional target output rate in Hz")
    ap.add_argument("--self-test", action="store_true", help="Run built-in math & schema self-test and exit")
    args = ap.parse_args()

    if args.self_test:
        run_self_test()
        return 0
    if args.input is None or args.out is None:
        ap.error("--input and --out are required (or pass --self-test)")

    origin: Vec3 = (0.0, 0.0, 0.0)
    if args.vir_meta is not None:
        meta = json.loads(args.vir_meta.read_text(encoding="utf-8"))
        o = meta.get("origin") or meta.get("origin_source_xyz_m") or [0.0, 0.0, 0.0]
        origin = (float(o[0]), float(o[1]), float(o[2]))
    if args.origin is not None:
        parts = [float(x.strip()) for x in args.origin.split(",")]
        if len(parts) != 3:
            ap.error("--origin must be 'ox,oy,oz'")
        origin = (parts[0], parts[1], parts[2])

    car = (
        CarKinematics.from_case_json(json.loads(args.case.read_text(encoding="utf-8")))
        if args.case is not None
        else CarKinematics()
    )

    local_align: Mat3 | None = None
    if args.car_forward == "+z":
        local_align = m_rot_y(math.pi * 0.5)
    elif args.car_forward == "-z":
        local_align = m_rot_y(-math.pi * 0.5)

    fmt = args.format
    if fmt == "auto":
        suf = args.input.suffix.lower()
        if suf == ".bin":
            fmt = "road_trace"
        elif suf == ".json":
            fmt = "actor_replay"
        else:
            fmt = "zup_jsonl"

    if fmt == "road_trace":
        records = convert_road_trace(args.input, car, origin, args.dtype, local_align)
    elif fmt == "actor_replay":
        records = convert_actor_replay(args.input, car, origin, args.dt, args.trial, local_align)
    else:
        records = convert_zup_jsonl(args.input, car, origin, local_align)

    records = downsample(records, args.stride, args.fps)
    args.out.parent.mkdir(parents=True, exist_ok=True)
    with args.out.open("w", encoding="utf-8") as fh:
        for rec in records:
            fh.write(json.dumps(rec, separators=(",", ":")) + "\n")

    print(f"wrote {len(records)} frames to {args.out} (format={fmt}, origin={origin})")
    return 0


if __name__ == "__main__":
    sys.exit(main())
