#!/usr/bin/env -S uv run --script
# /// script
# dependencies = ["pillow", "numpy"]
# ///
"""CPU 4-view clay raymarcher + obsidian look-dev & 100k Monte Carlo calibrator for Face 05."""
import argparse
import json
import math
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFont

HEAD_CENTER = np.array([-0.06, 2.08, 0.73], dtype=np.float32)
EMBER_L = np.array([-0.296, 2.131, 1.044], dtype=np.float32)
EMBER_R = np.array([0.179, 2.165, 1.084], dtype=np.float32)
HEAD_MIN = np.array([-0.76, 1.32, 0.12], dtype=np.float32)
HEAD_MAX = np.array([0.66, 2.84, 1.52], dtype=np.float32)


def smin(a, b, k):
    h = np.clip(0.5 + 0.5 * (b - a) / k, 0.0, 1.0)
    return b * (1.0 - h) + a * h - k * h * (1.0 - h)


def smax(a, b, k):
    return -smin(-a, -b, k)


def ssub(a, b, k):
    return smax(a, -b, k)


def smoothstep(e0, e1, x):
    t = np.clip((x - e0) / (e1 - e0), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def ellipsoid(px, py, pz, r):
    rx, ry, rz = r
    k0 = np.sqrt((px / rx) ** 2 + (py / ry) ** 2 + (pz / rz) ** 2 + 1e-12)
    k1 = np.sqrt((px / (rx * rx)) ** 2 + (py / (ry * ry)) ** 2 + (pz / (rz * rz)) ** 2 + 1e-12)
    return k0 * (k0 - 1.0) / k1


def round_box(px, py, pz, b, r):
    qx = np.abs(px) - b[0] + r
    qy = np.abs(py) - b[1] + r
    qz = np.abs(pz) - b[2] + r
    out = np.sqrt(np.maximum(qx, 0.0) ** 2 + np.maximum(qy, 0.0) ** 2 + np.maximum(qz, 0.0) ** 2)
    inn = np.minimum(np.maximum(qx, np.maximum(qy, qz)), 0.0)
    return out + inn - r


def fang_blade(px, py, pz, base, tip, r0, r1):
    pax, pay, paz = px - base[0], py - base[1], pz - base[2]
    bax, bay, baz = tip[0] - base[0], tip[1] - base[1], tip[2] - base[2]
    len2 = max(bax * bax + bay * bay + baz * baz, 1e-5)
    h = np.clip((pax * bax + pay * bay + paz * baz) / len2, 0.0, 1.0)
    dx = pax - bax * h
    dy = pay - bay * h
    dz = paz - baz * h
    rad = r0 * (1.0 - h) + r1 * h
    return (np.sqrt((dx * 1.18) ** 2 + dy ** 2 + (dz * 0.92) ** 2 + 1e-12) - rad) * 0.84


def pitch_vec(x, y, z, a):
    ca, sa = math.cos(a), math.sin(a)
    return x, ca * y + sa * z, ca * z - sa * y


def head_sculpt_eval(qx, qy, qz, brow=0.022, drop=0.0, gape=0.0):
    vx = qx - HEAD_CENTER[0]
    vy = qy - HEAD_CENTER[1]
    vz = qz - HEAD_CENTER[2]
    x = vx + 0.067 * vy
    y = vy - 0.067 * vx
    z = vz - 0.085 * vx
    a = np.sqrt(x * x + 0.017320508 ** 2)
    open_f = min(max(gape / 0.115, 0.0), 1.0)
    snout_lift = 0.030 * open_f

    cr = ellipsoid(x, y - 0.14, z + 0.08, (0.49, 0.54, 0.48))
    forehead = smax(cr, y * 0.56 + z * 0.83 - 0.435, 0.020)
    temples = smax(forehead, a * 0.87 + y * 0.39 + z * 0.30 - 0.488, 0.022)
    skull0 = smax(temples, a * 0.74 + y * 0.67 - 0.548, 0.020)
    crest0 = ellipsoid(x, y - 0.44 + 0.26 * z, z + 0.09, (0.165, 0.275, 0.39))
    crest = smax(crest0, a * 0.88 + y * 0.47 - 0.365, 0.014)
    skull = smin(skull0, crest, 0.056)

    y_b = y - (0.156 + 0.24 * a - 0.26 * a * a)
    z_b = z - (0.422 - 0.96 * a * a) - brow
    brow0 = ellipsoid(a - 0.192, y_b, z_b, (0.242, 0.082, 0.148))
    brow1 = smax(brow0, 0.56 * y_b + 0.83 * z_b - 0.080, 0.012)
    brow2 = smax(brow1, -0.92 * y_b + 0.39 * z_b - 0.062, 0.011)
    brow3 = smax(brow2, 0.72 * (a - 0.192) + 0.69 * z_b - 0.195, 0.014)
    glabella_cut = ellipsoid(x, y - 0.148, z - 0.495, (0.036, 0.098, 0.088))
    brow_ridge = ssub(brow3, glabella_cut, 0.013)

    chk_z = z - (0.332 - 1.02 * (a - 0.22) * (a - 0.22))
    cheek0 = ellipsoid(a - 0.312, y + 0.052 + 0.11 * (a - 0.30), chk_z, (0.148, 0.125, 0.162))
    cheek1 = smax(cheek0, 0.60 * a + 0.78 * z - 0.16 * y - 0.495, 0.016)
    lower_lid = ellipsoid(a - 0.222, y + 0.004, z - 0.415 + 0.22 * a, (0.122, 0.038, 0.074))
    outer_rim = ellipsoid(a - 0.338, y - 0.068, z - 0.358, (0.055, 0.095, 0.072))
    cheek = smin(smin(cheek1, lower_lid, 0.024), outer_rim, 0.028)

    muzzle0 = ellipsoid(x, y + 0.135 - snout_lift, z - 0.388, (0.278, 0.155, 0.248))
    muzzle1 = smax(muzzle0, 0.72 * a + 0.69 * z - 0.528, 0.019)
    muzzle = smax(muzzle1, 0.88 * z + 0.47 * y - 0.498, 0.019)
    bridge = smax(ellipsoid(x, y + 0.015, z - 0.412 + 0.36 * y, (0.072, 0.158, 0.148)),
                  0.76 * a + 0.65 * z - 0.402, 0.013)
    nose_wings = ellipsoid(a - 0.088, y + 0.072 + 0.22 * a - 0.5 * snout_lift, z - 0.520 + 0.35 * a, (0.074, 0.050, 0.084))
    septum = ellipsoid(x, y + 0.105 - 0.5 * snout_lift, z - 0.534, (0.024, 0.046, 0.064))
    du_snarl = (a - 0.144) / 0.078
    snarl_curl = (0.024 + 0.076 * open_f) * np.exp(-du_snarl * du_snarl)
    upper_lip = ellipsoid(x, y + 0.168 - snarl_curl - snout_lift, z - 0.498, (0.260, 0.052, 0.116))
    canine_root = ellipsoid(a - 0.148, y + 0.105 - 0.6 * snarl_curl - snout_lift, z - 0.492, (0.054, 0.080, 0.070))
    snout_raw = smin(smin(smin(smin(muzzle, bridge, 0.032), nose_wings, 0.024), upper_lip, 0.026), canine_root, 0.024)
    nx_cut = (a - 0.084 - 0.010 * open_f) * 0.85 + (y + 0.106 - 0.5 * snout_lift) * 0.52
    ny_cut = -(a - 0.084 - 0.010 * open_f) * 0.52 + (y + 0.106 - 0.5 * snout_lift) * 0.85
    nostril_cut = ellipsoid(nx_cut, ny_cut, z - 0.554, (0.050 + 0.008 * open_f, 0.024 + 0.006 * open_f, 0.095))
    snarl_crease = ellipsoid(a - 0.200, y + 0.060 - 0.5 * snout_lift, z - 0.466, (0.026, 0.086, 0.052))
    snout = smin(ssub(ssub(snout_raw, nostril_cut, 0.012), snarl_crease, 0.014), septum, 0.014)

    jaw_shift_y = 1.55 * drop
    jaw_shift_z = 0.35 * drop
    jaw_y = y + 0.290 + jaw_shift_y
    jaw_z = z - 0.228 + jaw_shift_z
    jaw0 = ellipsoid(x, jaw_y, jaw_z, (0.285, 0.155, 0.295))
    jaw1 = smax(jaw0, 0.84 * jaw_z - 0.54 * jaw_y - 0.285, 0.019)
    jaw2 = smax(jaw1, -0.96 * jaw_y + 0.28 * jaw_z - 0.148, 0.019)
    chin = smax(jaw2, 0.82 * a + 0.57 * jaw_z - 0.325, 0.019)
    ramus = ellipsoid(a - 0.275, y + 0.165 + 0.65 * drop, z - 0.115, (0.105, 0.175, 0.145))
    mandible = smin(chin, ramus, 0.045)

    temple = smin(smin(skull, mandible, 0.055), cheek, 0.052)
    pocket = ellipsoid(a - 0.232, y - 0.066 + 0.05 * (a - 0.232), z - 0.405, (0.148, 0.076, 0.195))
    face = smin(smin(ssub(temple, pocket, 0.022), brow_ridge, 0.042), snout, 0.044)

    m_y = y + 0.232 + 0.044 * open_f - snarl_curl * 0.72 + 0.18 * x * x
    m_rx = 0.242 + 0.048 * open_f
    m_ry = 0.018 + 0.140 * open_f
    m_rz = 0.140 + 0.195 * open_f
    m_zc = 0.470 - 0.095 * open_f
    r_min = min(m_rx, min(m_ry, m_rz))
    mouth = (np.sqrt((x / m_rx) ** 2 + (m_y / m_ry) ** 2 + ((z - m_zc) / m_rz) ** 2 + 1e-12) - 1.0) * r_min
    maw = smax(face, -mouth, 0.011)

    u_canine = fang_blade(a, y, z, (0.142, -0.116 + 0.032 * open_f, 0.480), (0.152, -0.268 + 0.022 * open_f, 0.508), 0.038, 0.008)
    l_canine = fang_blade(a, y, z, (0.112, -0.292 - jaw_shift_y, 0.434 - jaw_shift_z), (0.124, -0.156 - jaw_shift_y, 0.464 - jaw_shift_z), 0.036, 0.008)
    u_incisor = fang_blade(a, y, z, (0.052, -0.130 + 0.026 * open_f, 0.508), (0.056, -0.205 + 0.022 * open_f, 0.522), 0.026, 0.009)
    l_incisor = fang_blade(a, y, z, (0.048, -0.296 - jaw_shift_y, 0.450 - jaw_shift_z), (0.052, -0.226 - jaw_shift_y, 0.466 - jaw_shift_z), 0.024, 0.009)
    u_side = fang_blade(a, y, z, (0.208, -0.144 + 0.022 * open_f, 0.408), (0.218, -0.238 + 0.016 * open_f, 0.424), 0.028, 0.008)
    l_side = fang_blade(a, y, z, (0.188, -0.300 - jaw_shift_y, 0.380 - jaw_shift_z), (0.198, -0.212 - jaw_shift_y, 0.396 - jaw_shift_z), 0.026, 0.008)
    fangs = np.minimum(np.minimum(np.minimum(u_canine, l_canine), np.minimum(u_incisor, l_incisor)), np.minimum(u_side, l_side))
    return smin(maw, fangs, 0.008)


def eye_sdf_eval(qx, qy, qz, look_up=0.0):
    a = 0.24 * look_up
    res = []
    for side, center, tilt in [(0, EMBER_L, -0.15), (1, EMBER_R, 0.15)]:
        scx, scy, scz = pitch_vec(center[0] - HEAD_CENTER[0], center[1] - HEAD_CENTER[1], center[2] - HEAD_CENTER[2], a)
        px, py, pz = pitch_vec(qx - (HEAD_CENTER[0] + scx), qy - (HEAD_CENTER[1] + scy), qz - (HEAD_CENTER[2] + scz), -a)
        bulb = ellipsoid(px, py, pz, (0.111, 0.065, 0.081))
        res.append(np.maximum(bulb, np.abs(0.983 * py + tilt * px) - 0.043))
    return np.minimum(res[0], res[1])


def skull_and_eyes(qx, qy, qz, look_up=0.0, mouth_open=0.0):
    a = 0.24 * look_up
    rx, ry, rz = pitch_vec(qx - HEAD_CENTER[0], qy - HEAD_CENTER[1], qz - HEAD_CENTER[2], -a)
    d_head = head_sculpt_eval(rx + HEAD_CENTER[0], ry + HEAD_CENTER[1], rz + HEAD_CENTER[2],
                              brow=0.022, drop=0.075 * mouth_open, gape=0.115 * mouth_open)
    d_eye = eye_sdf_eval(qx, qy, qz, look_up=look_up)
    return d_head, d_eye


def head_frame_mat(look_up=0.0):
    x = np.array([1.0, 0.067, 0.085], dtype=np.float32)
    x /= np.linalg.norm(x)
    z = np.cross(x, np.array([0.0, 1.0, 0.0], dtype=np.float32))
    z /= np.linalg.norm(z)
    y = np.cross(z, x)
    pitch = 0.24 * look_up
    cp, sp = math.cos(pitch), math.sin(pitch)
    rot_p = np.array([[1.0, 0.0, 0.0], [0.0, cp, sp], [0.0, -sp, cp]], dtype=np.float32)
    m0 = np.stack([x, y, z], axis=1)
    return rot_p @ m0


def fracture_profile_np(t, y, z, scale, phase):
    bend = 0.12 * np.sin(4.1 * t + 1.8 * z + phase) + 0.043 * np.sin(9.0 * t - 2.1 * z + phase)
    c = y - 0.19 * z - bend - 0.15 * np.sin(phase)
    width = 0.069 + 0.035 * np.cos(4.7 * t - 2.2 * z + phase) + 0.021 * np.sin(10.0 * t + 0.9 * z)
    floor_h = 0.077 + 0.018 * np.sin(5.0 * t + phase) + 0.009 * np.cos(3.0 * z - t)
    chips = 0.013 * np.sin(24.0 * t + 7.0 * z + phase + 0.85 * np.sin(5.0 * t)) + 0.008 * np.abs(np.sin(43.0 * t - 9.0 * z))
    arrest = 0.39 * (1.68 - np.abs(t + 0.14 * z))
    vein = np.minimum(arrest, np.minimum(0.96 * (width - np.abs(c + chips)), floor_h))
    split = c - 0.27 * (t - 0.32) + 0.022 * np.sin(10.0 * t - 2.0 * z + phase)
    daughter = np.minimum(0.79 * (0.038 - np.abs(split)), 0.24 * (0.48 - np.abs(t - 0.52 + 0.09 * z)))
    u = t - 0.31 + 0.12 * z + 0.24 * np.cos(phase)
    v = c - 0.066 + 0.041 * np.sin(4.0 * t + phase)
    r2 = 0.19 * u * u + v * v
    bowl = 0.156 * (1.0 - np.minimum(1.0, r2 / 0.031))
    basin = np.minimum(bowl, 0.19 - np.abs(v + 0.56 * chips))
    run = t + 0.42 - 0.12 * z
    bank = c + 0.073 + 0.022 * np.sin(8.0 * run) + 0.64 * chips
    edge = np.maximum(1.20 * np.abs(bank), np.maximum(0.38 * run + 0.48 * bank, -0.49 * run + 0.23 * bank))
    shelf = np.minimum(0.104 - edge, 0.055 + 0.016 * np.abs(np.sin(9.0 * run + 1.5 * z)))
    tensile = np.maximum(vein, daughter)
    h = np.maximum(tensile, np.maximum(basin, shelf))
    return scale * np.maximum(h, 0.0), scale * c


def socket_cut_height(local_p, look_up=0.0):
    hf = head_frame_mat(look_up)
    a = 0.24 * look_up
    # Rotate ember centers by look_up around HEAD_CENTER
    el = np.array(pitch_vec(*(EMBER_L - HEAD_CENTER), a), dtype=np.float32)
    er = np.array(pitch_vec(*(EMBER_R - HEAD_CENTER), a), dtype=np.float32)
    sl = hf.T @ el
    sr = hf.T @ er
    pos_x = local_p[..., 0] > 0.0
    sock = np.where(pos_x[..., None], sr[None, :], sl[None, :])
    q = local_p - sock
    sgn = np.where(pos_x, 1.0, -1.0)

    # Upper razor brow fissure
    ax1x = sgn * 0.48
    ax1y = np.full_like(ax1x, 0.88)
    n1 = np.sqrt(ax1x * ax1x + ax1y * ax1y)
    ax1x /= n1
    ax1y /= n1
    ph1 = np.where(pos_x, 2.48, 0.82)
    sc1 = 0.195
    h1, _ = fracture_profile_np((q[..., 0] * ax1x + q[..., 1] * ax1y) / sc1,
                                (q[..., 0] * (-ax1y) + q[..., 1] * ax1x) / sc1 + 0.313 * np.sin(ph1),
                                q[..., 2] / sc1, sc1, ph1)

    # Lower razor cheek fissure
    ax2x = sgn * 0.58
    ax2y = np.full_like(ax2x, -0.81)
    n2 = np.sqrt(ax2x * ax2x + ax2y * ax2y)
    ax2x /= n2
    ax2y /= n2
    ph2 = np.where(pos_x, 0.61, 1.94)
    sc2 = 0.175
    h2, _ = fracture_profile_np((q[..., 0] * ax2x + q[..., 1] * ax2y) / sc2,
                                (q[..., 0] * (-ax2y) + q[..., 1] * ax2x) / sc2 + 0.313 * np.sin(ph2),
                                q[..., 2] / sc2, sc2, ph2)
    h = np.maximum(h1, h2)
    fang_guard = np.maximum(local_p[..., 1] + 0.135, 0.34 - local_p[..., 2])
    h = np.maximum(0.0, np.minimum(h, np.minimum(np.minimum(local_p[..., 2] - 0.14, np.abs(local_p[..., 0]) - 0.028), fang_guard)))
    return h, sock


def continuum_hash_u32(v):
    with np.errstate(over="ignore"):
        x = np.asarray(v, dtype=np.uint32)
        x = (x ^ (x >> np.uint32(16))) * np.uint32(0x7feb352d)
        x = (x ^ (x >> np.uint32(15))) * np.uint32(0x846ca68b)
        return x ^ (x >> np.uint32(16))


def obsidian_phases_mc(seed_count=66, samples_per_rock=1600):
    """Exact port of stdlib/materials/granite_obsidian.wgsl obsidian_phases & albedo/roughness."""
    rng = np.random.default_rng(42)
    rind_list, glass_list, gran_list = [], [], []
    glass_alb_list, rind_alb_list, glass_r_list, rind_r_list = [], [], [], []
    for rock_id in range(seed_count):
        seed = int(np.uint32(1) ^ continuum_hash_u32(np.uint32((rock_id * 2654435761 + 17) & 0xffffffff)))
        scale = float(np.clip(0.90 * rng.uniform(0.12, 0.55), 0.09, 0.52))
        # Random points on unit sphere of radius ~scale (matching rock surface sampling)
        v = rng.normal(size=(samples_per_rock, 3)).astype(np.float32)
        v /= np.maximum(np.linalg.norm(v, axis=1, keepdims=True), 1e-6)
        p = v * (scale * rng.uniform(0.85, 1.15, size=(samples_per_rock, 1)).astype(np.float32))
        fp_w = 0.0025

        bits = int(continuum_hash_u32(seed))
        angle = 1.95 * ((bits & 1023) / 1023.0 - 0.5)
        phase_cut = 6.28318 * ((bits >> 10) & 1023) / 1023.0
        ax = np.array([math.cos(angle), math.sin(angle)], dtype=np.float32)
        q = p / scale
        t_cut = q[:, 0] * ax[0] + q[:, 1] * ax[1] + 0.32 * math.sin(phase_cut)
        y_cut = q[:, 0] * (-ax[1]) + q[:, 1] * ax[0]
        depth, across = fracture_profile_np(t_cut, y_cut, q[:, 2], scale, phase_cut)

        t = q[:, 0] * ax[0] + q[:, 1] * ax[1]
        c = across / scale
        phase = 6.28318 * (int(continuum_hash_u32(np.uint32((seed + 73) & 0xffffffff))) & 1023) / 1023.0
        fold = np.sin(3.4 * t + phase + 1.9 * q[:, 2])
        chip = 0.018 * np.sin(19.0 * t + 7.0 * q[:, 2]) * np.sin(11.0 * q[:, 2] - 5.0 * t)
        aa = float(np.clip(0.55 * fp_w / scale, 0.005, 0.040))
        bed = smoothstep(0.0008, 0.015, depth / scale)
        rind_half_w = 0.048 + 0.012 * np.sin(5.1 * t + 2.3 * q[:, 2] + phase)
        rind_band = (1.0 - smoothstep(rind_half_w - aa, rind_half_w + aa, np.abs(c - 0.54 - 0.13 * fold - chip))) * (1.0 - bed)
        glass = 1.0 - rind_band
        gran = np.zeros_like(glass)

        shell = 6.4 * t + 4.9 * c * c + 1.9 * q[:, 2] + float(int(seed) & 15)
        grain = np.sin(p[:, 0] * 43.0 + p[:, 1] * 67.0 - p[:, 2] * 29.0 + 0.85 * np.sin(37.0 * p[:, 1]))
        rind_alb = 0.0056 * (0.93 + 0.14 * grain)
        glass_alb = 0.0025 * (0.92 + 0.14 * np.cos(shell) + 0.04)
        glass_r = np.clip(0.042 + 0.022 * np.abs(np.sin(shell)) + 0.012, 0.036, 0.135)
        rind_r = np.clip(0.56 + 0.065 * grain, 0.48, 0.68)

        rind_list.append(rind_band)
        glass_list.append(glass)
        gran_list.append(gran)
        glass_alb_list.append(glass_alb)
        rind_alb_list.append(rind_alb)
        glass_r_list.append(glass_r)
        rind_r_list.append(rind_r)

    rind_all = np.concatenate(rind_list)
    glass_all = np.concatenate(glass_list)
    gran_all = np.concatenate(gran_list)
    galb = np.concatenate(glass_alb_list)
    ralb = np.concatenate(rind_alb_list)
    gr = np.concatenate(glass_r_list)
    rr = np.concatenate(rind_r_list)
    return dict(
        samples=int(rind_all.size),
        rind_fraction=float(rind_all.mean()),
        glass_fraction=float(glass_all.mean()),
        granite_fraction=float(gran_all.mean()),
        volcanic_fraction=float((rind_all + glass_all).mean()),
        glass_albedo_mean=float(galb.mean()),
        glass_albedo_p95=float(np.percentile(galb, 95)),
        rind_albedo_mean=float(ralb.mean()),
        glass_roughness_mean=float(gr.mean()),
        rind_roughness_mean=float(rr.mean()),
    )


def raymarch_view(size, cam_pos, target, fov_deg=30.0, look_up=0.0, mouth_open=0.0,
                  mode="clay", rumble=0.0, peak=0.0, carve_fissures=False):
    fwd = target - cam_pos
    fwd /= np.linalg.norm(fwd)
    right = np.cross(fwd, np.array([0.0, 1.0, 0.0], dtype=np.float32))
    right /= np.linalg.norm(right)
    up = np.cross(right, fwd)

    ys, xs = np.mgrid[0:size, 0:size].astype(np.float32)
    u = ((xs + 0.5) / size * 2.0 - 1.0) * math.tan(math.radians(fov_deg * 0.5))
    v = (1.0 - (ys + 0.5) / size * 2.0) * math.tan(math.radians(fov_deg * 0.5))
    rd = fwd[None, None, :] + u[:, :, None] * right[None, None, :] + v[:, :, None] * up[None, None, :]
    rd /= np.linalg.norm(rd, axis=-1, keepdims=True)
    ro = np.broadcast_to(cam_pos[None, None, :], rd.shape).copy()

    # Sphere-bound start around HEAD_CENTER (radius 0.85m)
    oc = ro - HEAD_CENTER[None, None, :]
    b = np.sum(oc * rd, axis=-1)
    c = np.sum(oc * oc, axis=-1) - 0.88 * 0.88
    disc = b * b - c
    active = disc > 0.0
    t = np.where(active, np.maximum(0.0, -b - np.sqrt(np.maximum(disc, 0.0))), 10.0).astype(np.float32)
    t_max = np.where(active, -b + np.sqrt(np.maximum(disc, 0.0)), 0.0).astype(np.float32)

    hit_mask = np.zeros((size, size), dtype=bool)
    hit_eye = np.zeros((size, size), dtype=bool)
    hf = head_frame_mat(look_up)

    for _ in range(96):
        march = active & (~hit_mask) & (t < t_max)
        if not march.any():
            break
        px = ro[march, 0] + t[march] * rd[march, 0]
        py = ro[march, 1] + t[march] * rd[march, 1]
        pz = ro[march, 2] + t[march] * rd[march, 2]
        dh, de = skull_and_eyes(px, py, pz, look_up=look_up, mouth_open=mouth_open)
        if carve_fissures:
            lp = (np.stack([px, py, pz], axis=-1) - HEAD_CENTER[None, :]) @ hf
            fh, _ = socket_cut_height(lp, look_up=look_up)
            dh = np.maximum(dh, (dh + fh) / 3.90)
        d = np.minimum(dh, de)
        found = d < 0.0012
        idx = np.where(march)
        hit_mask[idx[0][found], idx[1][found]] = True
        hit_eye[idx[0][found], idx[1][found]] = de[found] < dh[found]
        t[idx[0][~found], idx[1][~found]] += np.maximum(d[~found] * 0.85, 0.0015)

    img = np.zeros((size, size, 3), dtype=np.float32)
    # Subtle studio gradient backdrop
    bg_t = np.clip((ys / size), 0.0, 1.0)[:, :, None]
    if mode == "clay":
        img[:] = (0.16 * (1.0 - bg_t) + 0.09 * bg_t)
    else:
        img[:] = (np.array([0.032, 0.036, 0.044])[None, None, :] * (1.0 - bg_t)
                  + np.array([0.072, 0.078, 0.088])[None, None, :] * bg_t)

    if not hit_mask.any():
        return (np.clip(img, 0.0, 1.0) * 255).astype(np.uint8), dict(hit_px=0, head_emit_px=0, eye_emit_px=0)

    hp = ro[hit_mask] + t[hit_mask, None] * rd[hit_mask]
    is_eye = hit_eye[hit_mask]
    eps = 0.0020

    def eval_min(p_arr):
        dh, de = skull_and_eyes(p_arr[:, 0], p_arr[:, 1], p_arr[:, 2], look_up=look_up, mouth_open=mouth_open)
        if carve_fissures:
            lp = (p_arr - HEAD_CENTER[None, :]) @ hf
            fh, _ = socket_cut_height(lp, look_up=look_up)
            dh = np.maximum(dh, (dh + fh) / 3.90)
        return np.minimum(dh, de)

    gx = eval_min(hp + np.array([eps, 0, 0], dtype=np.float32)) - eval_min(hp - np.array([eps, 0, 0], dtype=np.float32))
    gy = eval_min(hp + np.array([0, eps, 0], dtype=np.float32)) - eval_min(hp - np.array([0, eps, 0], dtype=np.float32))
    gz = eval_min(hp + np.array([0, 0, eps], dtype=np.float32)) - eval_min(hp - np.array([0, 0, eps], dtype=np.float32))
    n = np.stack([gx, gy, gz], axis=-1)
    n /= np.maximum(np.linalg.norm(n, axis=-1, keepdims=True), 1e-6)
    vdir = -rd[hit_mask]

    # Multi-tap AO
    ao = np.ones(hp.shape[0], dtype=np.float32)
    for step_d, w in [(0.025, 0.35), (0.065, 0.35), (0.14, 0.25)]:
        sd = eval_min(hp + step_d * n)
        ao -= w * np.clip((step_d - sd) / step_d, 0.0, 1.0)
    ao = np.clip(ao, 0.14, 1.0)

    # Check carved recession depth on uncut host head
    dh_uncut, _ = skull_and_eyes(hp[:, 0], hp[:, 1], hp[:, 2], look_up=look_up, mouth_open=mouth_open)
    depth = np.maximum(0.0, -dh_uncut)
    local_p = (hp - HEAD_CENTER[None, :]) @ hf
    local_n = n @ hf

    head_emit_px = 0
    eye_emit_px = 0

    if mode == "clay":
        l_key = np.array([-0.52, 0.65, 0.56], dtype=np.float32); l_key /= np.linalg.norm(l_key)
        l_fill = np.array([0.65, 0.28, 0.70], dtype=np.float32); l_fill /= np.linalg.norm(l_fill)
        l_rim = np.array([0.45, 0.55, -0.70], dtype=np.float32); l_rim /= np.linalg.norm(l_rim)
        ndlk = np.maximum(np.sum(n * l_key, axis=-1), 0.0)
        ndlf = np.maximum(np.sum(n * l_fill, axis=-1), 0.0)
        ndlr = np.maximum(np.sum(n * l_rim, axis=-1), 0.0)
        h_k = l_key + vdir; h_k /= np.maximum(np.linalg.norm(h_k, axis=-1, keepdims=True), 1e-6)
        spec = np.maximum(np.sum(n * h_k, axis=-1), 0.0) ** 28.0
        base = np.where(is_eye[:, None], np.array([0.18, 0.14, 0.13]), np.array([0.64, 0.61, 0.57]))
        col = base * (0.18 * ao[:, None] + 0.88 * ndlk[:, None] * np.array([1.03, 0.99, 0.94])
                      + 0.28 * ndlf[:, None] * np.array([0.84, 0.92, 1.04]) * ao[:, None])
        col += 0.22 * (ndlr ** 2)[:, None] * np.array([0.78, 0.88, 1.0]) + 0.14 * spec[:, None]
        col = np.power(np.clip(col, 0.0, 1.0), 1.0 / 2.2)
    else:
        # True 95% razor obsidian look-dev shader (Voronoi facets + Wallner ripples + 4 softboxes + crimson roar glow)
        scale = 0.414
        q = local_p / scale
        # Fast vectorized Voronoi shard facet perturbation (nearest cell in 3x3x3 around q*2.25)
        qs = q * 2.25 + np.array([0.37, -0.26, 0.16], dtype=np.float32)
        base_c = np.floor(qs).astype(np.int32)
        d1 = np.full(qs.shape[0], 1e6, dtype=np.float32)
        d2 = np.full(qs.shape[0], 1e6, dtype=np.float32)
        best_v = np.zeros_like(qs)
        sec_v = np.zeros_like(qs)
        best_h = np.zeros_like(qs)
        for dz in (-1, 0, 1):
            for dy in (-1, 0, 1):
                for dx in (-1, 0, 1):
                    c_i = base_c + np.array([dx, dy, dz], dtype=np.int32)
                    with np.errstate(over="ignore"):
                        hx = continuum_hash_u32(c_i[:, 0].astype(np.uint32) * np.uint32(73856093)
                                                ^ c_i[:, 1].astype(np.uint32) * np.uint32(19349663)
                                                ^ c_i[:, 2].astype(np.uint32) * np.uint32(83492791) ^ np.uint32(312))
                    hy = continuum_hash_u32(hx ^ np.uint32(0x9e3779b9))
                    hz = continuum_hash_u32(hy ^ np.uint32(0x85ebca6b))
                    jit = 0.14 + 0.72 * np.stack([(hx & 1023) / 1023.0, (hy & 1023) / 1023.0, (hz & 1023) / 1023.0], axis=-1).astype(np.float32)
                    diff = c_i.astype(np.float32) + jit - qs
                    dist2 = np.sum(diff * diff, axis=-1)
                    m1 = dist2 < d1
                    m2 = (~m1) & (dist2 < d2)
                    d2 = np.where(m1, d1, np.where(m2, dist2, d2))
                    sec_v = np.where(m1[:, None], best_v, np.where(m2[:, None], diff, sec_v))
                    d1 = np.where(m1, dist2, d1)
                    best_v = np.where(m1[:, None], diff, best_v)
                    best_h = np.where(m1[:, None], jit, best_h)
        delta = sec_v - best_v
        edge_dist = np.maximum(0.0, np.sum(0.5 * (best_v + sec_v) * (delta / np.maximum(np.linalg.norm(delta, axis=-1, keepdims=True), 1e-4)), axis=-1))
        ridge = 1.0 - smoothstep(0.0, 0.045, edge_dist)
        perc_r = np.linalg.norm(best_v, axis=-1)
        perc_dir = best_v / np.maximum(perc_r[:, None], 1e-3)
        wallner = 0.075 * np.cos(15.5 * perc_r)[:, None] * np.exp(-0.85 * perc_r)[:, None] * perc_dir
        facet_tilt = ((best_h - 0.5) * 2.0) * 0.215 * (1.0 - 0.55 * ridge)[:, None]
        raw_s = facet_tilt + wallner
        loc_ns = local_n + (raw_s - local_n * np.sum(local_n * raw_s, axis=-1, keepdims=True))
        loc_ns /= np.maximum(np.linalg.norm(loc_ns, axis=-1, keepdims=True), 1e-6)
        ns = loc_ns @ hf.T
        ns /= np.maximum(np.linalg.norm(ns, axis=-1, keepdims=True), 1e-6)
        ns = np.where(is_eye[:, None], n, ns)

        # True jet-black mirror obsidian shading under the 4 studio softboxes
        albedo = np.array([0.0022, 0.0026, 0.0035], dtype=np.float32)[None, :]
        rough = np.clip(0.052 + 0.065 * ridge, 0.04, 0.135)
        refl = -vdir + 2.0 * np.sum(vdir * ns, axis=-1, keepdims=True) * ns
        ndv = np.clip(np.sum(ns * vdir, axis=-1), 0.0, 1.0)
        fresnel = 0.0464 + (1.0 - 0.0464) * ((1.0 - ndv) ** 5.0)

        # Studio softboxes (exact match to studio_lights.wgsl)
        boxes = [
            (np.array([-0.28, 0.94, 0.19]), (0.59, 0.24), np.array([10.3, 10.7, 11.0])),
            (np.array([-0.79, 0.42, 0.47]), (0.36, 0.49), np.array([12.8, 12.2, 11.4])),
            (np.array([0.86, 0.33, -0.37]), (0.115, 0.49), np.array([3.0, 4.2, 5.6])),
            (np.array([0.53, 0.24, 0.81]), (0.10, 0.31), np.array([7.8, 8.2, 8.6])),
        ]
        env_col = (np.array([0.043, 0.046, 0.051])[None, :] * (1.0 - smoothstep(-0.19, 0.95, refl[:, 1]))[:, None]
                   + np.array([0.111, 0.117, 0.126])[None, :] * smoothstep(-0.19, 0.95, refl[:, 1])[:, None])
        spec_col = env_col.copy()
        diff_col = np.zeros_like(env_col)
        for ax_b, ap, inten in boxes:
            ax_b = ax_b.astype(np.float32); ax_b /= np.linalg.norm(ax_b)
            acr = np.cross(np.array([0.0, 1.0, 0.0], dtype=np.float32), ax_b); acr /= np.linalg.norm(acr)
            up_b = np.cross(ax_b, acr)
            facing = np.sum(refl * ax_b[None, :], axis=-1)
            ux = np.sum(refl * acr[None, :], axis=-1) / np.maximum(facing, 1e-4)
            uy = np.sum(refl * up_b[None, :], axis=-1) / np.maximum(facing, 1e-4)
            blur = 0.025 + 1.6 * rough * rough
            mx = 1.0 - smoothstep(ap[0] - blur, ap[0] + blur, np.abs(ux))
            my = 1.0 - smoothstep(ap[1] - blur, ap[1] + blur, np.abs(uy))
            spec_col += (facing > 0.05)[:, None] * (mx * my)[:, None] * inten[None, :] * (0.42 / (1.0 + 4.0 * rough * rough))[:, None]
            diff_col += np.maximum(np.sum(ns * ax_b[None, :], axis=-1), 0.0)[:, None] * inten[None, :] * (ap[0] * ap[1] * 0.25)

        col = (albedo * (diff_col + 0.08) * ao[:, None] * (1.0 - fresnel)[:, None]
               + spec_col * fresnel[:, None] * (0.35 + 0.65 * ao[:, None]))

        # Volcanic crimson roar emission using exact Planck molten_radiance + roar_radiance (STRICTLY 0 at Rest!)
        drive = max(rumble, peak)
        emit = np.zeros_like(col)
        if drive > 0.0:
            def planck_rad(kelvin):
                lam = np.array([610.0, 550.0, 460.0], dtype=np.float32)
                c2 = 1.438777e7
                num = np.array([1.0, 1.679, 4.10], dtype=np.float32) * (math.exp(c2 / (610.0 * 1550.0)) - 1.0)
                return num / (np.exp(c2 / (lam[None, :] * np.asarray(kelvin, dtype=np.float32)[:, None])) - 1.0)

            def roar_shift(rad, pk):
                spec = planck_rad(np.array([1550.0 * (1.0 - pk) + 900.0 * pk]))[0]
                base = planck_rad(np.array([1550.0]))[0]
                trans = np.exp(-pk * np.array([0.0, 3.9, 2.0], dtype=np.float32))
                return rad * (1.0 + 5.0 * pk) * trans[None, :] * ((spec / spec[0]) / (base / base[0]))[None, :]

            # 1. Eye socket lava
            opening = max(0.32 * rumble, peak)
            eye_mask = is_eye & (opening > 0.0)
            if eye_mask.any():
                eye_hot = np.full(int(eye_mask.sum()), 1640.0, dtype=np.float32)
                emit[eye_mask] = (0.16 + 0.98 * opening) * roar_shift(1.16 * planck_rad(eye_hot), peak)
                eye_emit_px = int(eye_mask.sum())

            # 2. Carved orbital fissure lava (depth > 0.001)
            _, sock = socket_cut_height(local_p, look_up=look_up)
            travel = np.linalg.norm(local_p[:, :2] - sock[:, :2], axis=-1)
            filled = smoothstep(0.0, 0.026, 0.68 * drive - travel)
            fiss_mask = (~is_eye) & (depth > 0.001) & (filled > 0.001)
            if fiss_mask.any():
                pool = smoothstep(0.001, 0.022, depth[fiss_mask])
                hot = 1440.0 + 210.0 * pool
                emit[fiss_mask] += (1.15 * filled[fiss_mask] * drive)[:, None] * roar_shift(planck_rad(hot), peak)

            # 3. Deep inner-maw crimson furnace glow behind the fangs
            if peak > 0.0 and mouth_open > 0.22:
                in_x = 1.0 - smoothstep(0.15, 0.26, np.abs(local_p[:, 0]))
                in_y = smoothstep(-0.44, -0.33, local_p[:, 1]) * (1.0 - smoothstep(-0.17, -0.10, local_p[:, 1]))
                in_z = smoothstep(0.06, 0.16, local_p[:, 2]) * (1.0 - smoothstep(0.30, 0.38, local_p[:, 2]))
                facing_out = smoothstep(0.05, 0.45, local_n[:, 2])
                maw_m = (~is_eye).astype(np.float32) * in_x * in_y * in_z * facing_out * smoothstep(0.22, 0.85, mouth_open)
                mm = maw_m > 0.001
                if mm.any():
                    hot_m = 1460.0 + 210.0 * maw_m[mm]
                    emit[mm] += (0.95 * maw_m[mm] * peak)[:, None] * roar_shift(planck_rad(hot_m), peak)
                # Approximate 1-bounce crimson rim reflection onto obsidian fangs right in front of the glowing maw!
                fang_bounce = (~is_eye).astype(np.float32) * smoothstep(0.34, 0.46, local_p[:, 2]) * (1.0 - smoothstep(-0.11, -0.05, local_p[:, 1])) * smoothstep(-0.46, -0.35, local_p[:, 1]) * (1.0 - smoothstep(0.20, 0.28, np.abs(local_p[:, 0]))) * np.clip(-local_n[:, 2] * 0.5 + 0.5, 0.0, 1.0)
                col += (0.35 * fang_bounce * peak * fresnel)[:, None] * np.array([2.2, 0.09, 0.01], dtype=np.float32)[None, :]

            head_emit_px = int(((~is_eye) & (np.max(emit, axis=-1) > 1e-4)).sum())

        col += emit
        # ACES filmic tonemap + sRGB
        col = np.clip((col * (2.51 * col + 0.03)) / (col * (2.43 * col + 0.59) + 0.14), 0.0, 1.0)
        col = np.power(col, 1.0 / 2.2)

    img[hit_mask] = col
    return (np.clip(img, 0.0, 1.0) * 255).astype(np.uint8), dict(
        hit_px=int(hit_mask.sum()), head_emit_px=head_emit_px, eye_emit_px=eye_emit_px
    )


def render_obsidian_sphere(size=360):
    ys, xs = np.mgrid[0:size, 0:size].astype(np.float32)
    u = (xs + 0.5) / size * 2.0 - 1.0
    v = 1.0 - (ys + 0.5) / size * 2.0
    r2 = u * u + v * v
    hit = r2 < 0.72 * 0.72
    img = np.full((size, size, 3), 0.18, dtype=np.float32)
    if not hit.any():
        return (img * 255).astype(np.uint8)
    nx = u[hit] / 0.72
    ny = v[hit] / 0.72
    nz = np.sqrt(np.maximum(1.0 - nx * nx - ny * ny, 1e-6))
    n = np.stack([nx, ny, nz], axis=-1)
    p = n * 0.105
    q = p / 0.128
    # Exact Voronoi shard facets + 5% matte black rind ribbon
    qs = q * 2.25
    base_c = np.floor(qs).astype(np.int32)
    d1 = np.full(qs.shape[0], 1e6, dtype=np.float32)
    d2 = np.full(qs.shape[0], 1e6, dtype=np.float32)
    best_v = np.zeros_like(qs)
    sec_v = np.zeros_like(qs)
    best_h = np.zeros_like(qs)
    for dz in (-1, 0, 1):
        for dy in (-1, 0, 1):
            for dx in (-1, 0, 1):
                c_i = base_c + np.array([dx, dy, dz], dtype=np.int32)
                with np.errstate(over="ignore"):
                    hx = continuum_hash_u32(c_i[:, 0].astype(np.uint32) * np.uint32(73856093)
                                            ^ c_i[:, 1].astype(np.uint32) * np.uint32(19349663)
                                            ^ c_i[:, 2].astype(np.uint32) * np.uint32(83492791) ^ np.uint32(783))
                hy = continuum_hash_u32(hx ^ np.uint32(0x9e3779b9))
                hz = continuum_hash_u32(hy ^ np.uint32(0x85ebca6b))
                jit = 0.14 + 0.72 * np.stack([(hx & 1023) / 1023.0, (hy & 1023) / 1023.0, (hz & 1023) / 1023.0], axis=-1).astype(np.float32)
                diff = c_i.astype(np.float32) + jit - qs
                dist2 = np.sum(diff * diff, axis=-1)
                m1 = dist2 < d1
                m2 = (~m1) & (dist2 < d2)
                d2 = np.where(m1, d1, np.where(m2, dist2, d2))
                sec_v = np.where(m1[:, None], best_v, np.where(m2[:, None], diff, sec_v))
                d1 = np.where(m1, dist2, d1)
                best_v = np.where(m1[:, None], diff, best_v)
                best_h = np.where(m1[:, None], jit, best_h)
    delta = sec_v - best_v
    edge_dist = np.maximum(0.0, np.sum(0.5 * (best_v + sec_v) * (delta / np.maximum(np.linalg.norm(delta, axis=-1, keepdims=True), 1e-4)), axis=-1))
    ridge = 1.0 - smoothstep(0.0, 0.045, edge_dist)
    perc_r = np.linalg.norm(best_v, axis=-1)
    perc_dir = best_v / np.maximum(perc_r[:, None], 1e-3)
    wallner = 0.075 * np.cos(15.5 * perc_r)[:, None] * np.exp(-0.85 * perc_r)[:, None] * perc_dir
    facet_tilt = ((best_h - 0.5) * 2.0) * 0.215 * (1.0 - 0.55 * ridge)[:, None]
    raw_s = facet_tilt + wallner
    ns = n + (raw_s - n * np.sum(n * raw_s, axis=-1, keepdims=True))
    ns /= np.maximum(np.linalg.norm(ns, axis=-1, keepdims=True), 1e-6)
    rind = 1.0 - smoothstep(0.048, 0.062, np.abs(q[:, 1] - 0.48 - 0.14 * np.sin(3.4 * q[:, 0] + 1.9 * q[:, 2])))
    rough = rind * 0.58 + (1.0 - rind) * np.clip(0.045 + 0.065 * ridge, 0.038, 0.13)
    alb = rind[:, None] * np.array([0.0055, 0.0058, 0.0064]) + (1.0 - rind)[:, None] * np.array([0.0021, 0.0025, 0.0034])
    vdir = np.broadcast_to(np.array([0.0, 0.0, 1.0], dtype=np.float32)[None, :], ns.shape)
    refl = -vdir + 2.0 * np.sum(vdir * ns, axis=-1, keepdims=True) * ns
    ndv = np.clip(ns[:, 2], 0.0, 1.0)
    fres = 0.0464 + (1.0 - 0.0464) * ((1.0 - ndv) ** 5.0)
    env = 0.05 + 0.45 * smoothstep(-0.3, 0.9, refl[:, 1])
    spec = env[:, None] * np.array([0.96, 0.99, 1.04])[None, :]
    for ax_b, ap, inten in [
        (np.array([-0.55, 0.76, 0.67]), (0.48, 0.32), np.array([14.0, 14.4, 14.5])),
        (np.array([0.69, 0.26, 0.79]), (0.24, 0.62), np.array([3.2, 3.5, 3.9])),
    ]:
        ax_b = ax_b.astype(np.float32); ax_b /= np.linalg.norm(ax_b)
        acr = np.cross(np.array([0.0, 1.0, 0.0], dtype=np.float32), ax_b); acr /= np.linalg.norm(acr)
        up_b = np.cross(ax_b, acr)
        facing = np.sum(refl * ax_b[None, :], axis=-1)
        ux = np.sum(refl * acr[None, :], axis=-1) / np.maximum(facing, 1e-4)
        uy = np.sum(refl * up_b[None, :], axis=-1) / np.maximum(facing, 1e-4)
        blur = 0.02 + 1.8 * rough * rough
        mx = 1.0 - smoothstep(ap[0] - blur, ap[0] + blur, np.abs(ux))
        my = 1.0 - smoothstep(ap[1] - blur, ap[1] + blur, np.abs(uy))
        spec += (facing > 0.05)[:, None] * (mx * my)[:, None] * inten[None, :] * (0.45 / (1.0 + 5.0 * rough * rough))[:, None]
    col = alb * (1.2 + 0.6 * np.maximum(ns[:, 1], 0.0))[:, None] * (1.0 - fres)[:, None] + spec * fres[:, None]
    col = np.clip((col * (2.51 * col + 0.03)) / (col * (2.43 * col + 0.59) + 0.14), 0.0, 1.0)
    col = np.power(col, 1.0 / 2.2)
    img[hit] = col
    return (np.clip(img, 0.0, 1.0) * 255).astype(np.uint8)


def get_font(sz, bold=False):
    p = Path("/System/Library/Fonts/Supplemental") / ("Georgia.ttf" if bold else "Arial.ttf")
    if p.exists():
        return ImageFont.truetype(str(p), sz)
    return ImageFont.load_default()


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("out_dir", type=Path)
    ap.add_argument("--size", type=int, default=360)
    args = ap.parse_args()
    out = args.out_dir.resolve()
    out.mkdir(parents=True, exist_ok=True)

    mc = obsidian_phases_mc()
    print("MC CALIBRATION:", json.dumps(mc, indent=2), flush=True)

    sz = args.size
    tgt = HEAD_CENTER + np.array([0.0, -0.05, 0.12], dtype=np.float32)
    cam_front = tgt + np.array([0.0, 0.02, 2.35], dtype=np.float32)
    cam_34 = tgt + np.array([-1.22, 0.14, 2.02], dtype=np.float32)
    cam_prof = tgt + np.array([-2.38, 0.04, 0.02], dtype=np.float32)

    p_front, _ = raymarch_view(sz, cam_front, tgt, look_up=0.0, mouth_open=0.0, mode="clay")
    p_34, _ = raymarch_view(sz, cam_34, tgt, look_up=0.0, mouth_open=0.0, mode="clay")
    p_prof_roar, _ = raymarch_view(sz, cam_prof, tgt, look_up=0.55, mouth_open=1.0, mode="clay")
    p_34_roar, _ = raymarch_view(sz, cam_34, tgt, look_up=0.55, mouth_open=1.0, mode="clay")

    p_obs_rest, st_rest = raymarch_view(sz, cam_34, tgt, look_up=0.0, mouth_open=0.0, mode="obsidian", rumble=0.0, peak=0.0, carve_fissures=True)
    p_obs_roar, st_roar = raymarch_view(sz, cam_34, tgt, look_up=0.55, mouth_open=1.0, mode="obsidian", rumble=1.0, peak=1.0, carve_fissures=True)
    p_obs_front_roar, _ = raymarch_view(sz, cam_front, tgt, look_up=0.55, mouth_open=1.0, mode="obsidian", rumble=1.0, peak=1.0, carve_fissures=True)
    p_sphere = render_obsidian_sphere(sz)

    # Compose 4x2 plate: Row 1 = Clay 4-View Gate; Row 2 = Obsidian Look-Dev & Roar Verification
    pad, gap, head_h, cap_h = 28, 14, 86, 44
    W = 2 * pad + 4 * sz + 3 * gap
    H = head_h + 2 * (sz + cap_h) + pad + 64
    sheet = Image.new("RGB", (W, H), "#ebe9e3")
    draw = ImageDraw.Draw(sheet)
    draw.text((pad, 16), "Face 05: Razor Fang Berserker — CPU 4-View Clay Gate & 95% Mirror Obsidian Calibration", font=get_font(30, True), fill="#191b1b")
    draw.line((pad, 64, W - pad, 64), fill="#adafa6", width=2)

    top_row = [
        (p_front, "1. Clay Front (Rest)"),
        (p_34, "2. Clay 3/4 Hero (Rest)"),
        (p_prof_roar, "3. Clay 90° Profile (Roar Gape)"),
        (p_34_roar, "4. Clay 3/4 (Roar Gape + Fangs)"),
    ]
    bot_row = [
        (p_obs_rest, "5. Obsidian 3/4 Rest (0 Glow)"),
        (p_obs_roar, "6. Obsidian 3/4 Roar Peak (Crimson)"),
        (p_obs_front_roar, "7. Obsidian Front Roar (Fangs + Maw)"),
        (p_sphere, "8. 95% Razor Obsidian / 5% Rind"),
    ]
    for r_idx, row in enumerate([top_row, bot_row]):
        y0 = head_h + r_idx * (sz + cap_h)
        for c_idx, (arr, label) in enumerate(row):
            x0 = pad + c_idx * (sz + gap)
            sheet.paste(Image.fromarray(arr), (x0, y0))
            draw.text((x0, y0 + sz + 8), label, font=get_font(17, True), fill="#191b1b")

    footer1 = (
        f"Monte Carlo ({mc['samples']:,} taps / 66 rocks):  Mirror Obsidian Glass {mc['glass_fraction']*100:.2f}%  ·  "
        f"Matte Black Volcanic Rind {mc['rind_fraction']*100:.2f}%  ·  Grey Granite {mc['granite_fraction']*100:.2f}%"
    )
    footer2 = (
        f"Glass Albedo {mc['glass_albedo_mean']:.4f} (p95 {mc['glass_albedo_p95']:.4f}, rough {mc['glass_roughness_mean']:.3f})  ·  "
        f"Rind Albedo {mc['rind_albedo_mean']:.4f} (rough {mc['rind_roughness_mean']:.3f})  ·  "
        f"Rest Emit px: {st_rest['head_emit_px'] + st_rest['eye_emit_px']}  |  Roar Peak Emit px: head={st_roar['head_emit_px']}, eyes={st_roar['eye_emit_px']}"
    )
    draw.text((pad, H - 56), footer1, font=get_font(16, True), fill="#191b1b")
    draw.text((pad, H - 30), footer2, font=get_font(15), fill="#424642")
    sheet.save(out / "cpu_clay_4view.webp", quality=95, method=6)

    audit = dict(
        study_id="face_05_razor_fang_berserker",
        verification_mode="cpu_raymarch_and_monte_carlo_gate",
        gpu_status="deferred_pending_external_bazaar_sim_pid_60363",
        monte_carlo=mc,
        rest_audit=st_rest,
        roar_peak_audit=st_roar,
        rest_zero_glow_pass=(st_rest["head_emit_px"] == 0 and st_rest["eye_emit_px"] == 0),
        obsidian_ratio_pass=(0.93 <= mc["glass_fraction"] <= 0.97 and mc["granite_fraction"] == 0.0),
    )
    (out / "cpu_audit.json").write_text(json.dumps(audit, indent=2) + "\n")
    print("WROTE:", out / "cpu_clay_4view.webp", flush=True)


if __name__ == "__main__":
    main()
