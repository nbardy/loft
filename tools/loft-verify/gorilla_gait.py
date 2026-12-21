# /// script
# requires-python = ">=3.11"
# dependencies = ["numpy", "scipy"]
# ///
"""Bound the floor clearance of the Monolith gait in world metres."""

import argparse
import json
import re
from pathlib import Path

import numpy as np
from scipy.optimize import linprog
from scipy.spatial.transform import Rotation

SCENE = Path(__file__).resolve().parents[2] / "scenes/monolith_golem"
UP = np.array([0., 1., 0.])
PARTS = [(17, 19, 21, 33), (42, 44, 46, 58), (33, 35, 36, 40), (58, 60, 61, 65)]
SITES = ["left_knuckle", "right_knuckle", "left_hind_foot", "right_hind_foot"]


def numbers(text):
    return [float(v) for v in re.findall(r"-?\d+(?:\.\d+)?", text)]


def unit(v):
    return v / np.linalg.norm(v, axis=-1, keepdims=True)


def axis_angle(axis, angles):
    return Rotation.from_rotvec(np.asarray(angles)[:, None] * axis)


def read_slabs(source):
    layout = source[source.index("fn slab_layout("):source.index("fn ray_eye(")]
    rows = re.findall(r"slab_row\(column,([^\n]+?)\)", layout)
    return np.asarray([numbers(row) for row in rows]).reshape(65, 3, 4)[:, :, :3]


# These coefficients mirror block_axis and block_limit, in their source order.
PLANES = np.array([[1, 0, 0], [0, 1, 0], [0, 0, 1], [1, .63, 0], [1, -.94, 0],
                   [0, 1, .78], [0, 1, -.88], [1, 0, .85], [1, 0, -.75],
                   [.86, 1, 1], [1, -.82, .89]])
LIMITS = np.array([.94, .92, .94, 1.15, 1.33, 1.18, 1.27, 1.25, 1.19, 1.55, 1.54])


def block_basis(row):
    y = unit(row[1])
    z = unit(np.cross([1, 0, 0], y))
    return np.column_stack((np.cross(y, z), y, z))


def support_bracket(row, direction=UP, tolerance=2e-6):
    """Bracket the minimum projection along a unit direction."""
    center, _, radii = row
    planes = PLANES @ (block_basis(row) / radii).T
    scale = np.linalg.norm(planes, axis=1)
    normals = planes / scale[:, None]
    heights = LIMITS / scale
    k = .13 * min(radii)
    radius = 1.20 * max(radii)

    def smooth_max(a, b):
        if a[0] < b[0]:
            a, b = b, a
        w = .5 * max(1.0 - (a[0] - b[0]) / k, 0.0)
        return a[0] + k * w * w, a[1] * (1 - w) + b[1] * w

    def field(p):
        projection = normals @ p
        value = abs(projection) - heights
        groups = [0, 3, 7, 9, 11]
        active = [i + np.argmax(value[i:j]) for i, j in zip(groups[:-1], groups[1:])]
        planes = [(value[i], np.sign(projection[i]) * normals[i]) for i in active]
        rounded = smooth_max(smooth_max(*planes[:2]), smooth_max(*planes[2:]))
        norm = np.linalg.norm(p)
        return (norm - radius, p / norm) if norm - radius > rounded[0] else rounded

    # The signed slabs enclose the rounded shape. Each generated cut is a
    # supporting half-space of a convex sublevel set, so the LP is a lower bound.
    cuts = list(normals) + list(-normals)
    bounds = list(heights) * 2
    for _ in range(90):
        lp = linprog(direction, A_ub=cuts, b_ub=bounds,
                     bounds=[(-radius, radius)] * 3, method="highs")
        if not lp.success:
            raise RuntimeError(lp.message)
        p = lp.x
        d, gradient = field(p)
        near, far = 0., 1.
        for _ in range(30):
            middle = (near + far) / 2
            if field(middle * p)[0] <= 0:
                near = middle
            else:
                far = middle
        witness = p * near + center
        lower = direction @ (p + center)
        if direction @ witness - lower <= tolerance:
            return lower, witness
        cuts.append(gradient)
        bounds.append(gradient @ p - d)
    raise RuntimeError("Support bracket failed to converge")


def box_clearance(rows, indices, rotation, bind, origin):
    """Lower bound from the first three pairs of support planes."""
    lowest = np.full(origin.shape[0], np.inf)
    low_id = None
    down = rotation.inv().apply(UP)
    for part in indices:
        row = rows[part]
        center = rotation.apply(row[0] - bind) + origin
        clearance = center[:, 1] - abs(down @ block_basis(row)) @ (row[2] * LIMITS[:3])
        if clearance.min() < lowest.min():
            low_id = part
        lowest = np.minimum(lowest, clearance)
    return float(lowest.min()), low_id


def audit(times):
    rows = read_slabs((SCENE / "main.loft").read_text())
    rig = (SCENE / "gorilla_rig.loft").read_text()

    def constant(name):
        return numbers(re.search(rf"const {name} = ([^\n]+)", rig)[1])

    stride_time, = constant("stride_time")
    distance, = constant("stride_length")
    swing, = constant("swing_fraction")
    pelvis = np.array(constant("pelvis_bind"))
    bind = np.array([numbers(row.replace("@World", "")) for row in
                     re.findall(r"bind_chain\((\[.*)\)", rig)]).reshape(4, 3, 3)
    phases = numbers(re.search(r"let lift_phase = (\[.+?\])", rig)[1])
    soles = numbers(re.search(r"let sole_y = (\[.+?\])", rig)[1])
    sites = {}
    profile_times = np.arange(8) * (8 / 24)
    profile_indices = [int(np.argmin(abs(times - t))) for t in profile_times]
    profile = [{"time_s": float(times[i]), "soles": {}} for i in profile_indices]
    support_count = np.zeros(times.shape, dtype=int)

    # Independent double-precision reference for the authored pelvis and ribcage.
    a = 2 * np.pi * times / stride_time
    root = axis_angle([0, 1, 0], .065 * np.sin(a + .22)) * axis_angle([0, 0, 1], -.042 * np.sin(a))
    chest = (root * axis_angle([0, 1, 0], -.17 * np.sin(a + .22))
             * axis_angle([0, 0, 1], .108 * np.sin(a))
             * axis_angle([1, 0, 0], .095 + .045 * np.cos(2 * a - .62)))
    path = pelvis + np.stack([.105 * np.sin(a), .025 + .027 * np.cos(2 * a - .40),
                              distance * times / stride_time], axis=-1)
    low_boxes = [box_clearance(rows, [0], root, pelvis, path),
                 box_clearance(rows, [*range(1, 17), 40, 41], chest, pelvis, path - [0, .20, 0])]

    for limb, ((socket, hinge, end), phase, sole, parts) in enumerate(zip(bind, phases, soles, PARTS)):
        front = limb < 2
        clock = times / stride_time - phase
        cycle = np.floor(clock)
        u = np.clip((clock - cycle) / swing, 0, 1)
        arch = (4 * u * (1 - u)) ** 2
        lift = .20 if front else .16
        pin = (.85 if front else -.30) + distance * (cycle + phase + .5 * (1 - swing))
        advance = distance * u**3 * (10 + u * (-15 + 6 * u))
        target = np.stack([np.full_like(times, end[0]), end[1] - sole + lift * arch,
                           pin - distance + advance], axis=-1)
        parent = chest if front else root
        start = path + parent.apply(socket - pelvis) - [0, .20 if front else 0, 0]
        upper, lower = hinge - socket, end - hinge
        l1, l2 = np.linalg.norm(upper), np.linalg.norm(lower)
        span = np.linalg.norm(target - start, axis=1)
        direction = unit(target - start)
        pole = parent.apply(upper)
        bend = unit(pole - (pole * direction).sum(axis=1)[:, None] * direction)
        mid = (span**2 + l1**2 - l2**2) / (2 * span)
        joint = start + mid[:, None] * direction + np.sqrt(np.maximum(0, l1**2 - mid**2))[:, None] * bend

        first, second, last, stop = parts
        pose_rows = [(upper, joint - start, socket, start, range(first, second)),
                     (lower, target - joint, hinge + (0 if front else .15) * unit(lower),
                      joint, range(second, last))]
        for before, after, pivot, origin, indices in pose_rows:
            b, c = unit(before), unit(after)
            rotation = Rotation.from_quat(np.column_stack((np.cross(b, c), 1 + c @ b)))
            low_boxes.append(box_clearance(rows, indices, rotation, pivot, origin))

        end_rows = rows[last:stop]
        brackets = [support_bracket(row) for row in end_rows]
        lower_bound = min(pair[0] for pair in brackets) - sole
        upper_bound = min(pair[1][1] for pair in brackets) - sole
        # A rigid swing through angle theta moves every point by <= R*abs(theta).
        swing_radius = max(np.linalg.norm(row[0] - end) + 1.20 * max(row[2]) for row in end_rows)
        swing_clearance = lift - .16 * swing_radius
        stance = (u == 1.0) | (u == 0.0)
        support_count += stance
        drift = float(np.max(np.abs(np.diff(target[:, 2]))[stance[:-1] & stance[1:]]))
        reach = float(np.min(np.minimum(l1 + l2 - span, span - abs(l1 - l2))))

        if not (0 <= lower_bound <= upper_bound < .0002 and swing_clearance > 0
                and drift < 1e-10 and reach > .02):
            raise RuntimeError(f"Failed clearance, drift or reach for {SITES[limb]}")
        # Project the actual lowest witness of each posed end group along
        # world X. This is independent of the long-lens profile camera.
        for tile, i in zip(profile, profile_indices):
            pitch = .16 * arch[i] * np.sin(2 * np.pi * u[i])
            roll = Rotation.from_rotvec([pitch, 0., 0.])
            up = roll.inv().apply(UP)
            if stance[i]:
                contact = [pair[1] for pair in brackets]
            else:
                contact = [support_bracket(row, up)[1] for row in end_rows]
            nearest = min(contact, key=lambda point: point @ up)
            point = roll.apply(nearest - end) + target[i]
            tile["soles"][SITES[limb]] = {
                "forward_m": float(point[2]), "height_m": float(point[1]),
                "planted": bool(stance[i]),
            }

        sites[SITES[limb]] = {
            "stance_gap_bound_mm": [1000 * float(lower_bound), 1000 * float(upper_bound)],
            "stance_drift_mm": 1000 * drift,
            "minimum_reach_reserve_mm": 1000 * reach,
            "nominal_peak_lift_mm": 1000 * lift,
            "swing_clearance_m_per_arch": float(swing_clearance),
        }

    minimum_box, block_id = min(low_boxes)
    if minimum_box <= 0 or support_count.min() < 2:
        raise RuntimeError("A body block reaches the floor or fewer than two sites support the pose")
    return {
        "model": "independent double-precision reference of the authored gait and slab SDF",
        "samples": len(times),
        "sample_rate_hz": round(1 / (times[1] - times[0])),
        "range_s": [float(times[0]), float(times[-1])],
        "distance_m": distance * float(times[-1] - times[0]) / stride_time,
        "minimum_supports": int(support_count.min()),
        "minimum_non_contact_box_clearance_mm": 1000 * minimum_box,
        "lowest_non_contact_box_id": block_id,
        "sites": sites,
        "orthographic_sole_samples": profile,
    }


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("out", type=Path)
    args = parser.parse_args()
    args.out.write_text(json.dumps(audit(np.linspace(0, 2.4, 577)), indent=2) + "\n")
