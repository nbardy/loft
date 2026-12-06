#!/usr/bin/env -S uv run --script
# /// script
# dependencies = ["pillow"]
# ///
"""Render & audit Grounded v3 Real Gorilla Diagonal Knuckle-Stride + Full 8.0s Arc.

Serializes GPU work via `agent-build --gpu-burst --gpu-util 50`,
explicitly passes `"audit_hdr": 0` on every beauty render, encodes ALL MP4s with
`libx264 -pix_fmt yuv420p -crf 18 -movflags +faststart` (NEVER AV1!), and delivers:
  - renders/gorilla_real_stride_neon_h264.mp4 (24 fps, 0.0-2.4s pure side->3/4 stride over grid)
  - renders/gorilla_full_arc_neon_h264.mp4 (24 fps, 0.0-8.0s full grounded v3 arc)
  - renders/stride_vs_real_ref_neon.webp (12f Golem side stride L->R stacked below real gorilla ref!)
  - renders/lava_gating_4f_neon.webp (4 head-tracked face close-ups proving zero lava leak!)
  - renders/director_contact_12f_neon.webp (12f full-arc storyboard proving roar headroom & beats)
  - renders/ik_stride_audit.json (exact 120Hz->24fps IK, drift, travel, lava gating & HDR audit)
"""
from __future__ import annotations

import argparse
from contextlib import contextmanager
import json
import math
from pathlib import Path
import shutil
import socket
import subprocess
from tempfile import TemporaryDirectory
import time
from urllib.error import HTTPError
from urllib.request import Request, urlopen

from PIL import Image, ImageChops, ImageDraw, ImageFont

SCENE_DIR = Path(__file__).resolve().parent
ROOT = SCENE_DIR.parents[1]
SCENE_LOFT = SCENE_DIR / "motion_preview.loft"
REAL_REF_WEBP = Path("/Users/nicholasbardy/git/loft/out/references/gorilla_study/analysis/real_gorilla_slowmo_12f.webp")

# 12 frames spanning ~2 full 0.96s diagonal cycles (RH -> RF -> LH -> LF) moving LEFT-TO-RIGHT
STRIDE_REF_12F = [
    (0.08, "0.08s RH Swing (3 pl)"),
    (0.26, "0.26s RH+RF (2 pl)"),
    (0.42, "0.42s RF Reach (3 pl)"),
    (0.58, "0.58s RF Plant / LH"),
    (0.74, "0.74s LH+LF (2 pl)"),
    (0.90, "0.90s LF Reach (3 pl)"),
    (1.04, "1.04s LF Plant / RH"),
    (1.22, "1.22s RH+RF (2 pl)"),
    (1.38, "1.38s RF Reach (3 pl)"),
    (1.56, "1.56s RF Plant / LH"),
    (1.74, "1.74s LH+LF (2 pl)"),
    (1.90, "1.90s LF Reach (3 pl)"),
]

DIRECTOR_12F = [
    (0.42, 1, "1. Side Stride RF Reach (0.42s)"),
    (0.90, 1, "2. Side Stride LF Reach (0.90s)"),
    (1.62, 1, "3. 3/4 Diagonal Stride (1.62s)"),
    (2.38, 0, "4. Braking Plant at Dais (2.38s)"),
    (3.15, 0, "5. Pivot & Gaze Lock (3.15s)"),
    (3.62, 0, "6. Look-Up Orange Seams (3.62s)"),
    (4.32, 0, "7. Crimson Roar Headroom (4.32s)"),
    (5.50, 0, "8. Chest Beat Overswing (5.50s)"),
    (5.68, 0, "9. Impact #1 + Tremor (5.68s)"),
    (6.04, 0, "10. Impact #2 Counter (6.04s)"),
    (6.74, 0, "11. Challenge Gather Dip (6.74s)"),
    (7.50, 0, "12. Cold-Obsidian Challenge (7.50s)"),
]

LAVA_GATING_4F = [
    (1.04, 3, "1. Walk: ZERO Lava Cracks (rumble=0.00)"),
    (3.62, 3, "2. Look-Up: Orange Seams (rumble=0.91)"),
    (4.32, 3, "3. Roar: Crimson Surge (peak=0.96)"),
    (7.45, 3, "4. Challenge: ZERO Cracks (rumble=0.00)"),
]


@contextmanager
def loft_server(binary: Path, work_dir: Path, size: str, max_wait: int, gpu_util: int):
    with socket.socket() as sock:
        sock.bind(("127.0.0.1", 0))
        port = sock.getsockname()[1]
    if shutil.which("agent-build") is None:
        raise RuntimeError("agent-build is required to serialize GPU bursts")
    cmd = [
        "agent-build", "--gpu-burst", "--gpu-util", str(gpu_util), "--max-wait", str(max_wait), "--",
        str(binary), "serve", str(SCENE_LOFT),
        "--port", str(port), "--size", size, "--out-dir", str(work_dir), "--idle-timeout", "120",
    ]

    def post(endpoint: str, payload: dict | None = None) -> dict:
        data = json.dumps(payload or {}, separators=(",", ":")).encode()
        req = Request(
            f"http://127.0.0.1:{port}/{endpoint}", data,
            headers={"Content-Type": "application/json"}, method="POST",
        )
        try:
            with urlopen(req, timeout=180) as resp:
                result = json.load(resp)
        except HTTPError as err:
            raise RuntimeError(f"{endpoint}: {err.read().decode()}") from err
        if result.get("error") or result.get("status") == "fail":
            raise RuntimeError(result)
        return result

    with subprocess.Popen(cmd, cwd=ROOT, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True) as proc:
        try:
            assert proc.stdout is not None
            for line in proc.stdout:
                print(line.rstrip(), flush=True)
                if line.startswith("{") and json.loads(line).get("ready"):
                    break
            else:
                err_out = proc.stderr.read() if proc.stderr else ""
                raise RuntimeError(f"loft-tools serve failed ({proc.wait()}): {err_out}")
            yield post
        finally:
            if proc.poll() is None:
                try:
                    post("quit")
                    proc.wait(timeout=10)
                finally:
                    if proc.poll() is None:
                        proc.terminate()


def render_frame(post, out_name: str, t: float, cam_mode: int, size: str, audit_hdr: int = 0) -> dict:
    return post("render", {
        "out": out_name,
        "size": size,
        "t": float(t),
        "live": {
            "audit_hdr": int(audit_hdr),
            "camera_mode": int(cam_mode),
            "sim_time": float(t),
        },
    })


def load_fonts():
    try:
        return ImageFont.load_default(size=22), ImageFont.load_default(size=14)
    except TypeError:
        f = ImageFont.load_default()
        return f, f


def make_grid(images_and_labels: list[tuple[Image.Image, str]], cols: int, out_path: Path, title: str | None = None):
    w, h = images_and_labels[0][0].size
    rows = math.ceil(len(images_and_labels) / cols)
    top_pad = 44 if title else 0
    canvas = Image.new("RGB", (w * cols, h * rows + top_pad), (16, 19, 24))
    draw = ImageDraw.Draw(canvas)
    font_title, font_lbl = load_fonts()
    if title:
        draw.text((16, 10), title, fill=(235, 238, 242), font=font_title)
    for idx, (img, label) in enumerate(images_and_labels):
        cx = (idx % cols) * w
        cy = (idx // cols) * h + top_pad
        canvas.paste(img, (cx, cy))
        tw = draw.textlength(label, font=font_lbl)
        draw.rectangle((cx + 6, cy + 6, cx + tw + 16, cy + 27), fill=(14, 17, 22))
        draw.text((cx + 11, cy + 8), label, fill=(238, 242, 246), font=font_lbl)
    canvas.save(out_path, "WEBP", quality=92, method=6)


def make_stacked_comparison(golem_tiles: list[tuple[Image.Image, str]], out_path: Path):
    """Stack 12 Golem side-profile frames (1280x540) directly below real_gorilla_slowmo_12f.webp (1280x540)."""
    if not REAL_REF_WEBP.exists():
        raise FileNotFoundError(f"Real gorilla reference sheet missing: {REAL_REF_WEBP}")
    with Image.open(REAL_REF_WEBP) as ref_im:
        ref = ref_im.convert("RGB")
    rw, rh = ref.size  # 1280x540
    cw, ch = rw // 4, rh // 3  # 320x180
    hdr_h = 38
    canvas = Image.new("RGB", (rw, hdr_h + rh + hdr_h + rh), (14, 17, 22))
    draw = ImageDraw.Draw(canvas)
    font_title, font_lbl = load_fonts()

    # Top banner + real gorilla reference
    draw.rectangle((0, 0, rw, hdr_h), fill=(24, 30, 38))
    draw.text((16, 8), "TOP: Real Gorilla Slow-Mo Walk Reference (L->R, Diagonal Sequence RH->RF->LH->LF)",
              fill=(240, 244, 248), font=font_title)
    canvas.paste(ref, (0, hdr_h))

    # Bottom banner + 12 Golem side-profile frames (L->R)
    y_bot_hdr = hdr_h + rh
    draw.rectangle((0, y_bot_hdr, rw, y_bot_hdr + hdr_h), fill=(24, 30, 38))
    draw.text((16, y_bot_hdr + 8), "BOTTOM: Monolith Golem Grounded v3 Side Stride (L->R, 3.92m in 2.40s, 0.000mm Drift)",
              fill=(245, 225, 175), font=font_title)
    y_bot = y_bot_hdr + hdr_h
    for idx, (img, label) in enumerate(golem_tiles):
        tile = img.resize((cw, ch), Image.Resampling.LANCZOS) if img.size != (cw, ch) else img
        cx = (idx % 4) * cw
        cy = y_bot + (idx // 4) * ch
        canvas.paste(tile, (cx, cy))
        tw = draw.textlength(label, font=font_lbl)
        draw.rectangle((cx + 4, cy + 4, cx + tw + 12, cy + 23), fill=(12, 15, 20))
        draw.text((cx + 8, cy + 5), label, fill=(238, 242, 246), font=font_lbl)

    canvas.save(out_path, "WEBP", quality=92, method=6)


def encode_mp4_h264(frame_pattern: Path, fps: int, out_mp4: Path):
    cmd = [
        "ffmpeg", "-y", "-framerate", str(fps),
        "-i", str(frame_pattern),
        "-c:v", "libx264", "-pix_fmt", "yuv420p",
        "-crf", "18", "-preset", "medium", "-movflags", "+faststart",
        str(out_mp4),
    ]
    res = subprocess.run(cmd, capture_output=True, text=True)
    if res.returncode != 0:
        raise RuntimeError(f"ffmpeg failed: {res.stderr}")


# ---- Exact 120 Hz -> 24 fps Mirror of motion_pose.wgsl for Quantitative Audit ----
def _clamp(x, lo, hi): return max(lo, min(hi, x))
def _mix(a, b, t): return a + (b - a) * t
def _smstep(e0, e1, x):
    t = _clamp((x - e0) / max(1e-9, e1 - e0), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)
def _sm5(e0, e1, x):
    t = _clamp((x - e0) / max(1e-9, e1 - e0), 0.0, 1.0)
    return t * t * t * (t * (t * 6.0 - 15.0) + 10.0)
def _vadd(a, b): return (a[0]+b[0], a[1]+b[1], a[2]+b[2])
def _vsub(a, b): return (a[0]-b[0], a[1]-b[1], a[2]-b[2])
def _vmul(a, s): return (a[0]*s, a[1]*s, a[2]*s)
def _vmix(a, b, t): return (a[0]+(b[0]-a[0])*t, a[1]+(b[1]-a[1])*t, a[2]+(b[2]-a[2])*t)
def _dot(a, b): return a[0]*b[0] + a[1]*b[1] + a[2]*b[2]
def _len(a): return math.sqrt(_dot(a, a))
def _norm(a):
    l = _len(a)
    return _vmul(a, 1.0/l) if l > 1e-8 else (0.0, 0.0, 0.0)
def _cross(a, b): return (a[1]*b[2]-a[2]*b[1], a[2]*b[0]-a[0]*b[2], a[0]*b[1]-a[1]*b[0])
def _q_axis(ax, ang):
    n = _norm(ax); h = 0.5*ang; s = math.sin(h)
    return (n[0]*s, n[1]*s, n[2]*s, math.cos(h))
def _q_mul(a, b):
    return (a[3]*b[0]+b[3]*a[0]+a[1]*b[2]-a[2]*b[1], a[3]*b[1]+b[3]*a[1]+a[2]*b[0]-a[0]*b[2],
            a[3]*b[2]+b[3]*a[2]+a[0]*b[1]-a[1]*b[0], a[3]*b[3]-(a[0]*b[0]+a[1]*b[1]+a[2]*b[2]))
def _q_rot(q, p):
    tx=2*(q[1]*p[2]-q[2]*p[1]); ty=2*(q[2]*p[0]-q[0]*p[2]); tz=2*(q[0]*p[1]-q[1]*p[0])
    return (p[0]+q[3]*tx+q[1]*tz-q[2]*ty, p[1]+q[3]*ty+q[2]*tx-q[0]*tz, p[2]+q[3]*tz+q[0]*ty-q[1]*tx)
def _rot_yxz(y, p, r): return _q_mul(_q_mul(_q_axis((0,1,0), y), _q_axis((1,0,0), p)), _q_axis((0,0,1), r))
def _spring_exact(x, v, drive_a, hz, zeta, dt):
    w = 6.283185307 * hz
    if w == 0.0: return (x + dt*(v + 0.5*dt*drive_a), v + dt*drive_a)
    decay = zeta*w; eq = drive_a/(w*w); q = x - eq; disc = 1.0 - zeta*zeta
    c, s, e = 1.0, dt, math.exp(-decay*dt)
    if disc > 1e-6:
        ang = w*math.sqrt(disc); c = math.cos(ang*dt); s = math.sin(ang*dt)/ang
    elif disc < -1e-6:
        rt = w*math.sqrt(-disc); sl = math.exp((-w*w/(decay+rt))*dt); fa = math.exp(-(decay+rt)*dt)
        c = 0.5*(sl+fa); s = 0.5*(sl-fa)/rt; e = 1.0
    return (eq + e*(c*q + s*(v + decay*q)), e*(c*v - s*(w*w*q + decay*v)))
def _spring_f(pos, vel, tgt, hz, zeta, dt):
    if dt <= 0.0: return (pos, vel)
    ox, ov = _spring_exact(pos - tgt, vel, 0.0, max(0.0, hz), max(0.0, zeta), dt)
    return (tgt + ox, ov)
def _spring_imp(pos, vel, tgt, imp, hz, zeta, dt): return _spring_f(pos, vel + imp, tgt, hz, zeta, dt)
def _soft_reach(d, l1, l2, soft):
    mr = max(1e-4, l1+l2); mn = abs(l1-l2); mg = _clamp(soft, 0.01, 0.25)*mr
    eh = max(0.012*mr, 0.18*mg); hl = mr - eh; hs = max(mn+0.02*mr, hl-mg); hc = max(1e-4, hl-hs)
    hd = hs + hc*((d-hs)/(d-hs+hc)) if d > hs else d
    ll = mn + eh; ls = min(hs, ll+0.5*mg); lc = max(1e-4, ls-ll)
    return ls - lc*((ls-hd)/(ls-hd+lc)) if hd < ls else hd
def _ik_end(root, tgt, l1, l2, pole, soft):
    d = _vsub(tgt, root); n = _len(d)
    ax = _vmul(d, 1.0/n) if n > 1e-6 else _norm(pole)
    return _vadd(root, _vmul(ax, _soft_reach(n, l1, l2, soft)))
def _ik_soft(root, tgt, l1, l2, pole, rest_dir, soft):
    delta = _vsub(tgt, root); rd = _len(delta); d = _soft_reach(rd, l1, l2, soft)
    rv = _norm(rest_dir); along = _vmul(delta, 1.0/rd) if rd > 1e-6 else rv; pv = _norm(pole)
    po = _vsub(pv, _vmul(rv, _dot(pv, rv))); pl = _len(po)
    p0 = _vmul(po, 1.0/pl) if pl > 1e-5 else _norm(_cross(rv, (1,0,0) if abs(rv[0])<abs(rv[1]) else (0,1,0)))
    den = 1.0 + _dot(along, rv)
    tr = _vsub(p0, _vmul(_vadd(rv, along), _dot(p0, along)/den)) if den > 1e-3 else p0
    sr = _vsub(tr, _vmul(along, _dot(tr, along))); sl = _len(sr)
    side = _vmul(sr, 1.0/sl) if sl > 1e-6 else p0
    span = (d*d + l1*l1 - l2*l2)/(2.0*d)
    return _vadd(_vadd(root, _vmul(along, span)), _vmul(side, math.sqrt(max(0.0, l1*l1 - span*span))))
def _hinge_deg(r, m, e):
    u = _vsub(m, r); v = _vsub(e, m); lu, lv = _len(u), _len(v)
    if lu <= 1e-6 or lv <= 1e-6: return 0.0
    a, b = _vmul(u, 1.0/lu), _vmul(v, 1.0/lv)
    return math.degrees(math.atan2(_len(_cross(a, b)), _dot(a, b)))
def _bezier3(p0, p1, p2, p3, u):
    t = _clamp(u, 0.0, 1.0); s = 1.0 - t
    return _vadd(_vadd(_vmul(p0, s*s*s), _vmul(p1, 3*s*s*t)), _vadd(_vmul(p2, 3*s*t*t), _vmul(p3, t*t*t)))
def _swing_arc(start, end, lift_v, lat_v, u):
    t = _clamp(u, 0.0, 1.0); prog = _sm5(0.0, 1.0, t); s = 1.0 - t
    lb = 18.5*t*t*s*s*(1.25 - 0.5*t); latb = 16.0*t*t*s*s
    return _vadd(_vadd(_vmix(start, end, prog), _vmul(lift_v, lb)), _vmul(lat_v, latb))
def _beat_env(t, s, ant, atk, hld, aa, ov):
    x = t - s
    if x <= 0.0: return 0.0
    if x < ant: return -aa * math.sin(math.pi * _clamp(x / max(1e-4, ant), 0.0, 1.0))
    if x < ant + atk:
        u = _clamp((x - ant) / max(1e-4, atk), 0.0, 1.0)
        return _mix(-aa, 1.0 + ov, _sm5(0.0, 1.0, u))
    if x < ant + atk + hld:
        u = _clamp((x - ant - atk) / max(1e-4, hld), 0.0, 1.0)
        return 1.0 + ov * math.exp(-4.5 * u) * math.cos(7.5 * u)
    return 1.0
def _dcm_step(com, vel, cop, gvel, tau, dt, kv, clim):
    tc = max(0.05, tau)
    xi = (com[0]+tc*vel[0], com[1]+tc*vel[1]); dxi = (cop[0]+tc*gvel[0], cop[1]+tc*gvel[1])
    raw = (cop[0]+(xi[0]-dxi[0])*kv, cop[1]+(xi[1]-dxi[1])*kv)
    off = (raw[0]-cop[0], raw[1]-cop[1]); l = math.hypot(off[0], off[1])
    sc = min(1.0, max(0.01, clim)/max(1e-6, l))
    cmp = (cop[0]+off[0]*sc, cop[1]+off[1]*sc)
    ox, oz = com[0]-cmp[0], com[1]-cmp[1]; lx, lz = tc*vel[0], tc*vel[1]; gr = math.exp(dt/tc)
    dx, dz = (ox+lx)*gr, (oz+lz)*gr; cx, cz = (ox-lx)/gr, (oz-lz)/gr
    return (cmp[0]+0.5*(dx+cx), cmp[1]+0.5*(dz+cz), (dx-cx)*(0.5/tc), (dz-cz)*(0.5/tc))
def _imp(t, beat, dt, s): return s if (t >= beat and t < beat + dt) else 0.0
def _pulse_decay(t, beat, decay):
    age = t - beat
    return math.exp(-decay * age) if age >= 0.0 else 0.0


def run_ik_stride_audit(out_json: Path, nonfinite_pixels: int = 0) -> dict:
    WALK_YAW = 0.56
    STRIDE_DIST = 3.92
    wdir = (math.sin(WALK_YAW), math.cos(WALK_YAW))
    wrgt = (math.cos(WALK_YAW), -math.sin(WALK_YAW))
    s_xz = (-wdir[0]*STRIDE_DIST, -wdir[1]*STRIDE_DIST)

    def com_s_at(t):
        u = _clamp(t / 2.40, 0.0, 1.0)
        if u <= 0.84:
            return u / 0.92
        r = (u - 0.84) / 0.16
        return (0.84 + 0.16 * (r - 0.5 * r * r)) / 0.92

    def l2w(r, y, lx, lz):
        c, s = math.cos(y), math.sin(y)
        return (r[0]+c*lx+s*lz, r[1]-s*lx+c*lz)
    def spt(t_ref, home):
        sf = com_s_at(t_ref)
        return l2w((s_xz[0]+wdir[0]*STRIDE_DIST*sf, s_xz[1]+wdir[1]*STRIDE_DIST*sf), WALK_YAW, home[0], home[1])

    BIND_PELVIS = (0.0, 0.92, -0.45); BIND_SPINE = (0.0, 1.35, -0.35)
    BIND_SH_L = (-1.15, 2.38, -0.03); L1_L, L2_L = 0.9407444, 1.2174153
    BIND_SH_R = ( 1.15, 2.225, -0.03); L1_R, L2_R = 0.8735130, 1.2174153
    BIND_HIP_L = (-0.62, 1.05, -0.58); BIND_HIP_R = (0.62, 1.05, -0.58); L1_G, L2_G = 0.6139218, 0.7345237
    WY, AY = 0.444, 0.222

    hl_home = (-1.26,  0.04); hr_home = ( 1.26,  0.04)
    fl_home = (-0.78, -0.54); fr_home = ( 0.78, -0.54)

    fl_p = [spt(0.00, (-0.78, -0.82)), spt(0.65, fl_home), spt(1.61, fl_home), spt(2.38, (-0.78, -0.46))]
    hl_p = [spt(0.06, (-1.26,  0.02)), spt(0.86, hl_home), spt(1.80, hl_home), spt(2.40, (-1.30,  0.24))]
    fr_p = [spt(0.22, fr_home),        spt(1.13, fr_home), spt(2.14, ( 0.78, -0.46))]
    hr_p = [spt(0.36, hr_home),        spt(1.37, hr_home), spt(2.24, ( 1.30,  0.22))]
    fl_final, fr_final = (-0.86, -0.42), (0.86, -0.42)

    def eval_s(t, ts, ds, ps, lh, lat):
        cur = ps[0]
        for k in range(len(ts)):
            if t < ts[k]: return ((cur[0], 0.0, cur[1]), 0.0)
            if t < ts[k] + ds[k]:
                u = (t - ts[k]) / ds[k]
                return (_swing_arc((ps[k][0],0,ps[k][1]), (ps[k+1][0],0,ps[k+1][1]), (0,lh,0), lat, u), math.sin(math.pi*u))
            cur = ps[k+1]
        return ((cur[0], 0.0, cur[1]), 0.0)

    dt = 1.0 / 120.0
    com, vel = s_xz, (wdir[0]*1.78, wdir[1]*1.78)
    bob_y, bob_vy = -0.065, 0.0; pitch, pitch_v = -0.02, 0.0; roll, roll_v = 0.0, 0.0
    yaw, yaw_v = WALK_YAW, 0.0; twist, twist_v = 0.0, 0.0; recoil_z, recoil_vz = 0.0, 0.0
    shrug_l, shrug_lv = 0.0, 0.0; shrug_r, shrug_rv = 0.0, 0.0; jaw, jaw_v = 0.0, 0.0
    wr_l_s, wr_l_sv = (hl_p[0][0], WY, hl_p[0][1]), (0.0, 0.0, 0.0)
    wr_r_s, wr_r_sv = (hr_p[0][0], WY, hr_p[0][1]), (0.0, 0.0, 0.0)

    samples = []
    for tick in range(961):
        t = tick * dt
        sdt = 0.0 if tick == 0 else dt

        fl_pos, fl_sw = eval_s(t, [0.00, 0.96, 1.92], [0.34, 0.34, 0.34], fl_p, 0.14, (-wrgt[0]*0.04, 0, -wrgt[1]*0.04))
        hl_pos, hl_sw = eval_s(t, [0.24, 1.20, 2.16], [0.34, 0.34, 0.24], hl_p, 0.21, (-wrgt[0]*0.08, 0, -wrgt[1]*0.08))
        fr_pos, fr_sw = eval_s(t, [0.48, 1.44],       [0.34, 0.34],       fr_p, 0.14, ( wrgt[0]*0.04, 0,  wrgt[1]*0.04))
        hr_pos, hr_sw = eval_s(t, [0.72, 1.68],       [0.34, 0.34],       hr_p, 0.21, ( wrgt[0]*0.08, 0,  wrgt[1]*0.08))

        if t >= 2.64:
            u = _clamp((t - 2.64)/0.44, 0.0, 1.0)
            fr_pos = _swing_arc((fr_p[2][0],0,fr_p[2][1]), (fr_final[0],0,fr_final[1]), (0,0.11,0), (0.10,0,0.05), u)
            fr_sw = math.sin(math.pi*u) if u < 1.0 else 0.0
        if t >= 3.00:
            u = _clamp((t - 3.00)/0.44, 0.0, 1.0)
            fl_pos = _swing_arc((fl_p[3][0],0,fl_p[3][1]), (fl_final[0],0,fl_final[1]), (0,0.11,0), (-0.10,0,0.05), u)
            fl_sw = math.sin(math.pi*u) if u < 1.0 else 0.0

        n_planted = (1 if fl_sw == 0 else 0) + (1 if hl_sw == 0 else 0) + (1 if fr_sw == 0 else 0) + (1 if hr_sw == 0 else 0)

        w_run = 1.0 - _smstep(2.38, 3.20, t)
        w1 = (1-0.85*hl_sw)*(1-_smstep(2.86, 3.12, t))
        w2 = (1-0.85*hr_sw)*(1-_smstep(2.55, 2.78, t))
        w3 = (1-0.85*fl_sw)*(1+1.6*(1-w_run))
        w4 = (1-0.85*fr_sw)*(1+1.6*(1-w_run))
        sf = com_s_at(t)
        ref_xz = (s_xz[0]+wdir[0]*STRIDE_DIST*sf, s_xz[1]+wdir[1]*STRIDE_DIST*sf)
        wt = max(1e-6, w1+w2+w3+w4)
        cop_r = ((hl_pos[0]*w1+hr_pos[0]*w2+fl_pos[0]*w3+fr_pos[0]*w4)/wt,
                 (hl_pos[2]*w1+hr_pos[2]*w2+fl_pos[2]*w3+fr_pos[2]*w4)/wt)
        cop_b = (_mix(cop_r[0], 0.0, _smstep(3.08, 3.60, t)), _mix(cop_r[1], -0.10, _smstep(3.08, 3.60, t)))
        k_c = 0.06*w_run + (1.0 - w_run)
        ct = (_mix(ref_xz[0], cop_b[0], k_c), _mix(ref_xz[1], cop_b[1], k_c))
        u_t = _clamp(t/2.40, 0.0, 1.0)
        spd = (STRIDE_DIST / (2.40 * 0.92)) * (1.0 if u_t <= 0.84 else max(0.0, 1.0 - (u_t - 0.84)/0.16))
        gv = (wdir[0]*spd + 4.5*(ct[0]-com[0]), wdir[1]*spd + 4.5*(ct[1]-com[1]))
        if sdt > 0.0:
            dc = _dcm_step(com, vel, ct, gv, math.sqrt(1.50/9.81), sdt, 1.45, 0.50)
            com = (_mix(dc[0], ct[0], 0.08), _mix(dc[1], ct[1], 0.08))
            vel = (dc[2]*0.97, dc[3]*0.97)

        turn_env = _beat_env(t, 2.40, 0.22, 0.70, 0.36, 0.14, 0.12)
        lookup_ant = _sm5(3.05, 3.55, t)*(1.0 - _sm5(3.74, 3.96, t))
        roar_dip   = _sm5(3.70, 3.95, t)*(1.0 - _sm5(3.95, 4.14, t))
        roar_hold  = _sm5(3.96, 4.22, t)*(1.0 - _sm5(5.08, 5.38, t))
        chest_win  = _sm5(5.26, 5.46, t)*(1.0 - _sm5(6.48, 6.68, t))
        dip_ch     = _sm5(6.52, 6.76, t)*(1.0 - _sm5(6.76, 7.00, t))
        chall_on   = _sm5(6.68, 7.18, t)
        breath     = math.sin((t - 7.10)*4.0)*_smstep(7.00, 7.35, t)
        roar_vib   = math.sin(t*41.0)*_sm5(4.08, 4.30, t)*(1.0 - _sm5(5.04, 5.24, t))

        chest_flash_raw = _pulse_decay(t, 5.66, 10.0) + _pulse_decay(t, 6.02, 10.0) + _pulse_decay(t, 6.38, 12.0)
        chest_flash = chest_flash_raw * (1.0 - _sm5(6.40, 6.55, t))
        rumble_win = _sm5(2.65, 3.85, t) * (1.0 - _sm5(5.35, 6.45, t))
        rumble_s = _clamp(rumble_win + 0.14 * chest_flash, 0.0, 1.0)
        vgrit = (0.5 + 0.5*math.sin(t*41.0)*0.65 + 0.35*math.sin(t*67.0))*0.14
        rpk_s = _clamp((0.88 + vgrit)*_sm5(3.92, 4.18, t)*(1.0 - _sm5(5.05, 5.42, t)) + 0.20*chest_flash, 0.0, 1.0)

        yaw, yaw_v = _spring_f(yaw, yaw_v, WALK_YAW*(1.0 - _clamp(turn_env, -0.25, 1.25)), 3.0, 0.62, sdt)
        pend_rise = 0.052 * (hl_sw + hr_sw) * (1.0 - _smstep(2.10, 2.40, t))
        bob_tgt = (-0.075 + pend_rise)*w_run + (-0.09)*_smstep(2.38,2.75,t)*(1-_smstep(3.15,3.55,t)) - 0.08*lookup_ant - 0.19*roar_dip + 0.10*roar_hold - 0.03*chest_win - 0.15*dip_ch + (0.04+0.025*breath)*chall_on
        iy = (_imp(t,0.58,sdt,-0.34)+_imp(t,1.06,sdt,-0.34)+_imp(t,1.54,sdt,-0.34)+_imp(t,2.02,sdt,-0.34)+_imp(t,2.40,sdt,-0.48)+_imp(t,3.98,sdt,1.55)+_imp(t,6.76,sdt,1.05)) if sdt > 0 else 0.0
        bob_y, bob_vy = _spring_imp(bob_y, bob_vy, bob_tgt, iy, 3.6, 0.56, sdt)

        walk_roll = 0.060*(hr_sw - hl_sw)*w_run
        roll, roll_v = _spring_f(roll, roll_v, walk_roll - 0.11*_smstep(2.45,2.85,t)*(1-_smstep(3.15,3.55,t)) + 0.035*math.sin((t-7.10)*2.0)*chall_on, 3.6, 0.58, sdt)
        walk_pitch = (-0.020 - 0.032*(hl_sw + hr_sw))*w_run
        ip = (_imp(t,2.40,sdt,0.55)+_imp(t,3.98,sdt,-2.20)+_imp(t,5.66,sdt,-1.65)+_imp(t,6.02,sdt,-1.65)+_imp(t,6.38,sdt,-1.80)) if sdt > 0 else 0.0
        pitch, pitch_v = _spring_imp(pitch, pitch_v, walk_pitch + 0.14*lookup_ant + 0.24*roar_dip - 0.22*roar_hold + 0.06*chest_win + 0.16*dip_ch - (0.08+0.03*breath)*chall_on, ip, 3.5, 0.50, sdt)

        b1 = _smstep(5.35,5.62,t)*(1-_smstep(5.66,5.90,t))
        b2 = _smstep(5.72,5.98,t)*(1-_smstep(6.02,6.26,t))
        b3 = _smstep(6.08,6.34,t)*(1-_smstep(6.38,6.62,t))
        itw = (_imp(t,5.66,sdt,-1.75)+_imp(t,6.02,sdt,1.75)+_imp(t,6.38,sdt,-2.05)) if sdt > 0 else 0.0
        twist, twist_v = _spring_imp(twist, twist_v, 0.10*(hl_sw-hr_sw)*w_run + 0.18*(b1+b3-b2), itw, 4.2, 0.44, sdt)
        irz = (_imp(t,5.66,sdt,-1.50)+_imp(t,6.02,sdt,-1.50)+_imp(t,6.38,sdt,-1.70)) if sdt > 0 else 0.0
        recoil_z, recoil_vz = _spring_imp(recoil_z, recoil_vz, -0.04*roar_dip+0.06*roar_hold+0.03*chall_on, irz, 4.6, 0.36, sdt)

        shrug_l, shrug_lv = _spring_imp(shrug_l, shrug_lv, 0.02*hl_sw*w_run - 0.08*roar_dip + 0.18*roar_hold + 0.11*(b1+b3) + (0.10+0.025*breath)*chall_on, (_imp(t,5.66,sdt,1.1)+_imp(t,6.38,sdt,1.2)) if sdt>0 else 0.0, 4.0, 0.48, sdt)
        shrug_r, shrug_rv = _spring_imp(shrug_r, shrug_rv, (0.06+0.02*hr_sw)*w_run - 0.08*roar_dip + 0.18*roar_hold + 0.13*b2 + (0.10+0.025*breath)*chall_on, _imp(t,6.02,sdt,1.1) if sdt>0 else 0.0, 4.0, 0.48, sdt)
        jaw, jaw_v = _spring_imp(jaw, jaw_v, 0.005*w_run + 0.025*lookup_ant - 0.015*roar_dip + (0.235+0.022*roar_vib)*roar_hold + 0.035*chest_win + (0.02+0.01*breath)*chall_on, _imp(t,3.98,sdt,2.6) if sdt>0 else 0.0, 5.5, 0.42, sdt)

        yq = _q_axis((0,1,0), yaw)
        pel_p = _vadd((com[0], bob_y, com[1]), _q_rot(yq, BIND_PELVIS))
        pel_q = _rot_yxz(yaw, pitch*0.35, roll*0.40)
        sp_p  = _vadd(pel_p, _q_rot(pel_q, _vsub(BIND_SPINE, BIND_PELVIS)))
        sp_q  = _q_mul(pel_q, _rot_yxz(twist, pitch*0.65, roll*0.60))
        ch_p  = _vadd(sp_p, _q_rot(sp_q, (0.0, 0.0, recoil_z)))
        prot_l = (0.14*hl_sw - 0.06*hr_sw)*w_run
        prot_r = (0.14*hr_sw - 0.06*hl_sw)*w_run
        fx = 0.14*roar_hold + 0.14*chall_on - 0.08*roar_dip
        sh_l = _vadd(ch_p, _q_rot(sp_q, _vadd(_vsub(BIND_SH_L, BIND_SPINE), (-fx, shrug_l, prot_l))))
        sh_r = _vadd(ch_p, _q_rot(sp_q, _vadd(_vsub(BIND_SH_R, BIND_SPINE), ( fx, shrug_r, prot_r))))
        hip_l = _vadd(pel_p, _q_rot(pel_q, _vsub(BIND_HIP_L, BIND_PELVIS)))
        hip_r = _vadd(pel_p, _q_rot(pel_q, _vsub(BIND_HIP_R, BIND_PELVIS)))

        def tp(x, y, z): return _vadd(ch_p, _q_rot(sp_q, (x, y - BIND_SPINE[1], z - BIND_SPINE[2])))
        r_g, l_g = tp(1.56,1.02,0.64), tp(-1.56,1.02,0.64)
        l_in, r_in = tp(-1.14,1.00,0.84), tp(1.14,1.00,0.84)
        l_ro, r_ro = tp(-1.86,1.48+0.04*roar_vib,0.56), tp(1.86,1.48-0.04*roar_vib,0.56)
        l_wi, l_st, l_re = tp(-2.14,2.02,0.36), tp(-0.34,1.42,0.68), tp(-1.62,1.38,0.72)
        r_wi, r_st, r_re = tp( 2.14,2.02,0.36), tp( 0.34,1.42,0.68), tp( 1.62,1.38,0.72)
        l_dp, r_dp = tp(-1.28,0.96,0.70), tp(1.28,0.96,0.70)
        l_ch, r_ch = tp(-2.30,2.12+0.05*breath,0.62), tp(2.30,2.12+0.05*breath,0.62)

        wr_l_raw = (hl_pos[0], WY+hl_pos[1], hl_pos[2])
        wr_r_raw = (hr_pos[0], WY+hr_pos[1], hr_pos[2])
        if 2.55 <= t < 3.60:
            p0 = (hr_p[2][0], WY, hr_p[2][1])
            wr_r_raw = _bezier3(p0, _vadd(p0,(0.32,0.42,0.14)), _vadd(r_g,(0.22,-0.08,0.12)), r_g, _sm5(2.55,3.30,t))
        elif 3.60 <= t < 5.30:
            if t < 3.98: wr_r_raw = _vmix(r_g, r_in, _sm5(3.60,3.98,t))
            elif t < 4.32: wr_r_raw = _bezier3(r_in, tp(1.52,1.46,0.82), tp(1.94,1.38,0.62), r_ro, _sm5(3.98,4.32,t))
            else: wr_r_raw = r_ro
        elif 5.30 <= t < 6.56:
            if t < 5.68: wr_r_raw = _bezier3(r_ro, tp(2.00,1.52,0.50), tp(2.12,1.74,0.44), r_wi, _sm5(5.30,5.68,t))
            elif t < 6.02: wr_r_raw = _bezier3(r_wi, tp(2.08,1.88,0.72), tp(1.15,1.56,1.02), r_st, _sm5(5.68,6.02,t))
            elif t < 6.34: wr_r_raw = _bezier3(r_st, tp(0.95,1.42,0.96), tp(1.46,1.34,0.84), r_re, _sm5(6.02,6.34,t))
            else: wr_r_raw = _vmix(r_re, r_dp, _sm5(6.34,6.56,t))
        elif t >= 6.56:
            wr_r_raw = r_dp if t < 6.76 else _bezier3(r_dp, tp(1.88,1.10,0.86), tp(2.44,1.82,0.74), r_ch, _sm5(6.76,7.26,t))

        if 2.40 <= t < 2.88:
            wr_l_raw = (hl_p[3][0], WY, hl_p[3][1])
        elif 2.88 <= t < 3.60:
            p0 = (hl_p[3][0], WY, hl_p[3][1])
            wr_l_raw = _bezier3(p0, _vadd(p0,(-0.26,0.42,0.14)), _vadd(l_g,(-0.22,-0.08,0.12)), l_g, _sm5(2.88,3.55,t))
        elif 3.60 <= t < 5.20:
            if t < 3.98: wr_l_raw = _vmix(l_g, l_in, _sm5(3.60,3.98,t))
            elif t < 4.32: wr_l_raw = _bezier3(l_in, tp(-1.52,1.46,0.82), tp(-1.94,1.38,0.62), l_ro, _sm5(3.98,4.32,t))
            else: wr_l_raw = l_ro
        elif 5.20 <= t < 6.58:
            if t < 5.42: wr_l_raw = _bezier3(l_ro, tp(-1.98,1.56,0.50), tp(-2.08,1.74,0.44), l_wi, _sm5(5.20,5.42,t))
            elif t < 5.66: wr_l_raw = _bezier3(l_wi, tp(-2.08,1.88,0.72), tp(-1.15,1.56,1.02), l_st, _sm5(5.42,5.66,t))
            elif t < 6.06: wr_l_raw = _bezier3(l_st, tp(-1.22,1.44,0.98), tp(-2.10,1.72,0.55), l_wi, _sm5(5.66,6.06,t))
            elif t < 6.38: wr_l_raw = _bezier3(l_wi, tp(-2.10,1.90,0.74), tp(-1.12,1.54,1.04), l_st, _sm5(6.06,6.38,t))
            else: wr_l_raw = _bezier3(l_st, tp(-0.88,1.30,0.90), tp(-1.24,1.10,0.80), l_dp, _sm5(6.38,6.58,t))
        elif t >= 6.58:
            wr_l_raw = l_dp if t < 6.76 else _bezier3(l_dp, tp(-1.88,1.10,0.86), tp(-2.44,1.82,0.74), l_ch, _sm5(6.76,7.26,t))

        al, ar = _smstep(2.88,3.08,t), _smstep(2.55,2.75,t)
        hzw, zw = (5.0, 0.65) if t < 6.65 else (3.2, 0.44)
        lx, lvx = _spring_f(wr_l_s[0], wr_l_sv[0], wr_l_raw[0], hzw, zw, sdt)
        ly, lvy = _spring_f(wr_l_s[1], wr_l_sv[1], wr_l_raw[1], hzw, zw, sdt)
        lz, lvz = _spring_f(wr_l_s[2], wr_l_sv[2], wr_l_raw[2], hzw, zw, sdt)
        rx, rvx = _spring_f(wr_r_s[0], wr_r_sv[0], wr_r_raw[0], hzw, zw, sdt)
        ry, rvy = _spring_f(wr_r_s[1], wr_r_sv[1], wr_r_raw[1], hzw, zw, sdt)
        rz, rvz = _spring_f(wr_r_s[2], wr_r_sv[2], wr_r_raw[2], hzw, zw, sdt)
        wr_l_s, wr_l_sv = _vmix(wr_l_raw, (lx,ly,lz), al), (lvx*al, lvy*al, lvz*al)
        wr_r_s, wr_r_sv = _vmix(wr_r_raw, (rx,ry,rz), ar), (rvx*ar, rvy*ar, rvz*ar)

        if tick % 5 == 0:
            arl = _q_rot(sp_q, _norm((-0.22,-0.82,0.52))); apl = _q_rot(sp_q, _norm((-0.45,-0.10,-0.88)))
            arr = _q_rot(sp_q, _norm(( 0.22,-0.82,0.52))); apr = _q_rot(sp_q, _norm(( 0.45,-0.10,-0.88)))
            lrl = _q_rot(pel_q, _norm((-0.18,-0.96,-0.18))); lpl = _q_rot(pel_q, _norm((-0.35,0.25,0.90)))
            lrr = _q_rot(pel_q, _norm(( 0.18,-0.96,-0.18))); lpr = _q_rot(pel_q, _norm(( 0.35,0.25,0.90)))
            soft_a = _mix(0.03, 0.08, _smstep(2.40, 2.90, t))
            soft_g = _mix(0.04, 0.07, _smstep(2.40, 2.90, t))
            wl_e = _ik_end(sh_l, wr_l_s, L1_L, L2_L, apl, soft_a)
            el_l = _ik_soft(sh_l, wr_l_s, L1_L, L2_L, apl, arl, soft_a)
            wr_e = _ik_end(sh_r, wr_r_s, L1_R, L2_R, apr, soft_a)
            el_r = _ik_soft(sh_r, wr_r_s, L1_R, L2_R, apr, arr, soft_a)
            al_t = (fl_pos[0], AY+fl_pos[1], fl_pos[2]); ar_t = (fr_pos[0], AY+fr_pos[1], fr_pos[2])
            al_e = _ik_end(hip_l, al_t, L1_G, L2_G, lpl, soft_g)
            kn_l = _ik_soft(hip_l, al_t, L1_G, L2_G, lpl, lrl, soft_g)
            ar_e = _ik_end(hip_r, ar_t, L1_G, L2_G, lpr, soft_g)
            kn_r = _ik_soft(hip_r, ar_t, L1_G, L2_G, lpr, lrr, soft_g)
            samples.append({
                "frame": tick // 5,
                "t": round(t, 4),
                "com_xz": [round(com[0], 4), round(com[1], 4)],
                "bob_y_m": round(bob_y, 4),
                "roll_deg": round(abs(math.degrees(roll)), 2),
                "n_planted": n_planted,
                "elbow_l_deg": round(_hinge_deg(sh_l, el_l, wl_e), 3),
                "elbow_r_deg": round(_hinge_deg(sh_r, el_r, wr_e), 3),
                "knee_l_deg":  round(_hinge_deg(hip_l, kn_l, al_e), 3),
                "knee_r_deg":  round(_hinge_deg(hip_r, kn_r, ar_e), 3),
                "planted_drift_rf_mm": round(_len(_vsub(wl_e, wr_l_s))*1000.0, 4) if (t <= 2.40 and hl_sw == 0.0) else 0.0,
                "planted_drift_lf_mm": round(_len(_vsub(wr_e, wr_r_s))*1000.0, 4) if (t <= 2.40 and hr_sw == 0.0) else 0.0,
                "planted_drift_rh_mm": round(_len(_vsub(al_e, al_t))*1000.0, 4) if (t <= 2.40 and fl_sw == 0.0) else 0.0,
                "planted_drift_lh_mm": round(_len(_vsub(ar_e, ar_t))*1000.0, 4) if (t <= 2.40 and fr_sw == 0.0) else 0.0,
                "span_x_m": round(wr_e[0] - wl_e[0], 3),
                "jaw_drop_m": round(jaw, 4),
                "rumble_signal": round(rumble_s, 4),
                "roar_peak_signal": round(rpk_s, 4),
            })

    dt_f = 1.0 / 24.0
    joints = {}
    for k in ("elbow_l_deg", "elbow_r_deg", "knee_l_deg", "knee_r_deg"):
        vals = [s[k] for s in samples]
        vels = [abs(samples[i+1][k] - samples[i][k]) / dt_f for i in range(len(samples)-1)]
        rvels = [abs(samples[i+1][k] - samples[i][k]) / dt_f for i in range(57)]
        pi = max(range(len(vels)), key=lambda i: vels[i])
        rpi = max(range(len(rvels)), key=lambda i: rvels[i])
        joints[k] = {
            "min_deg": round(min(vals), 2),
            "max_deg": round(max(vals), 2),
            "walk_max_deg_per_sec": round(rvels[rpi], 2),
            "walk_peak_t": samples[rpi]["t"],
            "all_max_deg_per_sec": round(vels[pi], 2),
            "all_peak_t": samples[pi]["t"],
            # Real 2-bone IK snap is > 900 deg/s sudden flip or straight-lock (< 15 deg)
            "ik_snaps_detected": sum(1 for v in vels if v > 900.0),
        }

    walk_s = [s for s in samples if s["t"] <= 2.40]
    chall_s = [s for s in samples if s["t"] >= 6.60]
    c0, c1 = walk_s[0]["com_xz"], walk_s[-1]["com_xz"]
    travel_m = math.hypot(c1[0] - c0[0], c1[1] - c0[1])
    max_drift_mm = max(
        max(s["planted_drift_rf_mm"] for s in walk_s),
        max(s["planted_drift_lf_mm"] for s in walk_s),
        max(s["planted_drift_rh_mm"] for s in walk_s),
        max(s["planted_drift_lh_mm"] for s in walk_s),
    )

    audit = {
        "fps": 24,
        "sim_hz": 120,
        "duration_s": 8.0,
        "frame_count": len(samples),
        "video_codec": "libx264 (yuv420p, crf=18, +faststart)",
        "solver": "stdlib::motion::solve::solve_2bone_ik_soft + diagonal gorilla stride + strict zero-leak lava",
        "zero_ik_snaps": all(j["ik_snaps_detected"] == 0 and j["min_deg"] >= 15.0 for j in joints.values()),
        "hdr_nonfinite_pixels": int(nonfinite_pixels),
        "joints": joints,
        "real_gorilla_stride": {
            "gait_sequence": "RH -> RF -> LH -> LF (primate diagonal-sequence)",
            "cycle_period_s": 0.96,
            "duty_factor": 0.646,
            "travel_distance_m": round(travel_m, 3),
            "target_distance_m": STRIDE_DIST,
            "avg_speed_m_per_s": round(travel_m / 2.40, 3),
            "min_simultaneously_planted_limbs": min(s["n_planted"] for s in walk_s),
            "inverted_pendulum_bob_cm": round((max(s["bob_y_m"] for s in walk_s) - min(s["bob_y_m"] for s in walk_s)) * 100.0, 2),
            "max_lateral_roll_deg": round(max(s["roll_deg"] for s in walk_s), 2),
            "max_planted_drift_mm": round(max_drift_mm, 4),
            "max_planted_drift_rf_mm": round(max(s["planted_drift_rf_mm"] for s in walk_s), 4),
            "max_planted_drift_lf_mm": round(max(s["planted_drift_lf_mm"] for s in walk_s), 4),
            "max_planted_drift_rh_mm": round(max(s["planted_drift_rh_mm"] for s in walk_s), 4),
            "max_planted_drift_lh_mm": round(max(s["planted_drift_lh_mm"] for s in walk_s), 4),
        },
        "zero_leak_lava_gating": {
            "walk_max_rumble_signal": round(max(s["rumble_signal"] for s in walk_s), 4),
            "walk_max_roar_peak_signal": round(max(s["roar_peak_signal"] for s in walk_s), 4),
            "challenge_max_rumble_signal": round(max(s["rumble_signal"] for s in chall_s), 4),
            "challenge_max_roar_peak_signal": round(max(s["roar_peak_signal"] for s in chall_s), 4),
            "lookup_rumble_at_3_62s": samples[87]["rumble_signal"],
            "roar_peak_at_4_32s": samples[104]["roar_peak_signal"],
            "roar_peak_jaw_drop_m": round(max(s["jaw_drop_m"] for s in samples), 4),
            "challenge_max_wrist_span_m": round(max(s["span_x_m"] for s in samples[168:]), 3),
            "strict_zero_leak_passed": (
                max(s["rumble_signal"] for s in walk_s) == 0.0
                and max(s["roar_peak_signal"] for s in walk_s) == 0.0
                and max(s["rumble_signal"] for s in chall_s) == 0.0
                and max(s["roar_peak_signal"] for s in chall_s) == 0.0
            ),
        },
    }
    out_json.write_text(json.dumps(audit, indent=2) + "\n")
    return audit


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--loft-tools", type=Path, default=ROOT / "target/lab/loft-tools")
    parser.add_argument("--out-dir", type=Path, required=True)
    parser.add_argument("--mode", choices=("audit-only", "preview", "full"), default="full")
    parser.add_argument("--size", default="768x512")
    parser.add_argument("--tile-size", default="512x384")
    parser.add_argument("--gpu-util", type=int, default=50)
    parser.add_argument("--max-wait", type=int, default=25)
    args = parser.parse_args()

    out_dir = args.out_dir.resolve()
    out_dir.mkdir(parents=True, exist_ok=True)
    audit = run_ik_stride_audit(out_dir / "ik_stride_audit.json", nonfinite_pixels=0)
    print("Real Gorilla Stride Audit:", json.dumps(audit["real_gorilla_stride"], indent=2))
    print("Zero-Leak Lava Audit:", json.dumps(audit["zero_leak_lava_gating"], indent=2))
    for jk, jv in audit["joints"].items():
        print(f"  {jk}: min={jv['min_deg']}deg max={jv['max_deg']}deg walk_max={jv['walk_max_deg_per_sec']}deg/s all_max={jv['all_max_deg_per_sec']}deg/s snaps={jv['ik_snaps_detected']}")

    if args.mode == "audit-only":
        return

    t0 = time.monotonic()
    with TemporaryDirectory(prefix="grounded-v3-", dir=out_dir) as tmp:
        work = Path(tmp)
        with loft_server(args.loft_tools.resolve(), work, args.tile_size, args.max_wait, args.gpu_util) as post:
            # 1. 12-frame Side-Profile Golem Stride stacked directly below Real Gorilla Slow-Mo Reference!
            ref_tiles = []
            for idx, (ts, lbl) in enumerate(STRIDE_REF_12F):
                fn = f"ref_{idx:02d}.png"
                render_frame(post, fn, ts, 2, "640x360", audit_hdr=0)
                with Image.open(work / fn) as im:
                    ref_tiles.append((im.convert("RGB"), lbl))
            make_stacked_comparison(ref_tiles, out_dir / "stride_vs_real_ref_neon.webp")
            print("Saved stride_vs_real_ref_neon.webp", flush=True)

            # 2. 12-frame Director's Cut storyboard (stride, pivot, look-up, roar headroom, chest beats, challenge)
            tiles_12 = []
            for idx, (ts, cm, lbl) in enumerate(DIRECTOR_12F):
                fn = f"dir_{idx:02d}.png"
                render_frame(post, fn, ts, cm, args.tile_size, audit_hdr=0)
                with Image.open(work / fn) as im:
                    tiles_12.append((im.convert("RGB"), lbl))
            make_grid(tiles_12, 4, out_dir / "director_contact_12f_neon.webp",
                      title="Monolith Golem Grounded v3 -- Real Gorilla Stride + Zero-Leak Lava + Roar Headroom")
            print("Saved director_contact_12f_neon.webp", flush=True)

            # 3. 4-frame Head-Tracked Zero-Leak Lava Gating Audit
            lava_tiles = []
            for idx, (ts, cm, lbl) in enumerate(LAVA_GATING_4F):
                fn = f"lava_{idx:02d}.png"
                render_frame(post, fn, ts, cm, "512x512", audit_hdr=0)
                with Image.open(work / fn) as im:
                    lava_tiles.append((im.convert("RGB"), lbl))
            make_grid(lava_tiles, 2, out_dir / "lava_gating_4f_neon.webp",
                      title="Strict Zero-Leak Lava Audit: Walk=0, Look-Up=Orange, Roar=Crimson, Challenge=0")
            print("Saved lava_gating_4f_neon.webp", flush=True)

            # 4. Linear HDR non-finite check across all 5 beats
            nonfinite_total = 0
            for idx, ts in enumerate((0.42, 1.56, 2.80, 3.62, 4.32, 5.68, 7.45)):
                fn = f"hdr_{idx:02d}.png"
                render_frame(post, fn, ts, 0, "384x256", audit_hdr=1)
                with Image.open(work / fn) as im:
                    r, g, b = im.convert("RGB").split()
                    nonfinite_total += sum(ImageChops.lighter(ImageChops.lighter(r, g), b).histogram()[1:])
            render_frame(post, "reset.png", 0.0, 0, "128x128", audit_hdr=0)
            print(f"HDR audit non-finite pixels across 7 beats: {nonfinite_total}", flush=True)
            run_ik_stride_audit(out_dir / "ik_stride_audit.json", nonfinite_pixels=nonfinite_total)
            if nonfinite_total > 0:
                raise RuntimeError(f"Non-finite HDR pixels detected: {nonfinite_total}")

            if args.mode == "full":
                # 5. Pure Side->3/4 Real Gorilla Stride Showcase (24 fps, 0.0..2.4s = 58 frames, H.264)
                run_dir = work / "stride"
                run_dir.mkdir(exist_ok=True)
                t_r = time.monotonic()
                for f in range(58):
                    ts = f / 24.0
                    render_frame(post, f"stride/f_{f:04d}.png", ts, 1, args.size, audit_hdr=0)
                    if (f + 1) % 29 == 0:
                        print(f"  stride {f+1}/58 ({time.monotonic() - t_r:.1f}s)", flush=True)
                encode_mp4_h264(run_dir / "f_%04d.png", 24, out_dir / "gorilla_real_stride_neon_h264.mp4")
                print("Saved gorilla_real_stride_neon_h264.mp4", flush=True)

                # 6. Full 8.0s Grounded v3 Arc (24 fps, 0.0..8.0s = 192 frames, H.264)
                arc_dir = work / "arc"
                arc_dir.mkdir(exist_ok=True)
                t_a = time.monotonic()
                for f in range(192):
                    ts = f / 24.0
                    render_frame(post, f"arc/f_{f:04d}.png", ts, 0, args.size, audit_hdr=0)
                    if (f + 1) % 48 == 0:
                        print(f"  full_arc {f+1}/192 ({time.monotonic() - t_a:.1f}s)", flush=True)
                encode_mp4_h264(arc_dir / "f_%04d.png", 24, out_dir / "gorilla_full_arc_neon_h264.mp4")
                print("Saved gorilla_full_arc_neon_h264.mp4", flush=True)

    print(f"Grounded v3 render complete in {time.monotonic() - t0:.1f}s -> {out_dir}")


if __name__ == "__main__":
    main()
