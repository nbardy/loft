#!/usr/bin/env -S uv run --script
# /// script
# dependencies = ["pillow"]
# ///
"""Render & audit the Wave 1.6 Director's Cut for the 66-rock Obsidian Monolith Golem.

Serializes GPU work via `agent-build --gpu-burst --gpu-util 50 --max-wait 10`,
explicitly passes `"audit_hdr": 0` on every beauty render, encodes all MP4s with
`libx264 -pix_fmt yuv420p -crf 18 -movflags +faststart` (NEVER AV1!), and delivers:
  - renders/gorilla_arm_vault_run_neon_h264.mp4 (24 fps, 0.0-2.4 s close side/3-4 arm-vault run)
  - renders/cinematic_director_cut_neon_h264.mp4 (24 fps, 0.0-8.0 s full cinematic director's cut)
  - renders/director_contact_12f_neon.webp (12-frame labeled director's cut storyboard)
  - renders/lava_dual_signal_4f_neon.webp (4 head-tracked face close-ups showing calm orange ->
    look-up widened seams -> blazing crimson-red roar peak -> cocked-brow ember settle)
  - renders/ik_camera_audit.json (exact 24 fps & 120 Hz IK, arm-vault hoist, anti-waddle, & camera audit)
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

DIRECTOR_12F = [
    (0.22, 1, "1. Arm-Vault #1 Trunk Hoist (0.22s)"),
    (0.62, 1, "2. Long-Arm Reach Bound (0.62s)"),
    (1.04, 1, "3. Arm-Vault #2 Rear Tuck (1.04s)"),
    (2.34, 0, "4. Braking Plant & Pivot (2.34s)"),
    (3.15, 0, "5. Gaze Lock & Crane Push (3.15s)"),
    (3.62, 0, "6. Look-Up Rumble Seams (3.62s)"),
    (4.32, 0, "7. Crimson-Red Roar Peak (4.32s)"),
    (5.50, 0, "8. Chest Beat L-Overswing (5.50s)"),
    (5.68, 0, "9. Impact #1 + Cam Tremor (5.68s)"),
    (6.04, 0, "10. Impact #2 Counter-Slam (6.04s)"),
    (6.74, 0, "11. Challenge Gather Dip (6.74s)"),
    (7.50, 0, "12. 'What - Fight Me!' Stance (7.50s)"),
]

LAVA_DUAL_4F = [
    (1.04, 3, "1. Calm Amber Run (rumble=0.06, peak=0.00)"),
    (3.62, 3, "2. Look-Up Widened Seams (rumble=0.80, peak=0.00)"),
    (4.32, 3, "3. Crimson-Red Roar Surge (rumble=1.00, peak=0.96)"),
    (7.45, 3, "4. Cocked-Brow Ember Settle (rumble=0.68, peak=0.00)"),
]

VAULT_AUDIT_4F = [
    (0.04, 2, "Vault Start Crouch (0.04s)"),
    (0.22, 2, "Vault #1 Trunk Hoist Peak (0.22s)"),
    (0.62, 2, "Arm Reach Forward (0.62s)"),
    (1.04, 2, "Vault #2 Hoist + Rear Tuck (1.04s)"),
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
        "--port", str(port), "--size", size, "--out-dir", str(work_dir), "--idle-timeout", "90",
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


def make_grid(images_and_labels: list[tuple[Image.Image, str]], cols: int, out_path: Path, title: str | None = None):
    w, h = images_and_labels[0][0].size
    rows = math.ceil(len(images_and_labels) / cols)
    top_pad = 44 if title else 0
    canvas = Image.new("RGB", (w * cols, h * rows + top_pad), (16, 19, 24))
    draw = ImageDraw.Draw(canvas)
    try:
        font_title = ImageFont.load_default(size=22)
        font_lbl = ImageFont.load_default(size=15)
    except TypeError:
        font_title = ImageFont.load_default()
        font_lbl = ImageFont.load_default()
    if title:
        draw.text((16, 10), title, fill=(235, 238, 242), font=font_title)
    for idx, (img, label) in enumerate(images_and_labels):
        cx = (idx % cols) * w
        cy = (idx // cols) * h + top_pad
        canvas.paste(img, (cx, cy))
        tw = draw.textlength(label, font=font_lbl)
        draw.rectangle((cx + 6, cy + 6, cx + tw + 18, cy + 29), fill=(14, 17, 22))
        draw.text((cx + 12, cy + 8), label, fill=(238, 242, 246), font=font_lbl)
    canvas.save(out_path, "WEBP", quality=92, method=6)


def encode_mp4_h264(frame_pattern: Path, fps: int, out_mp4: Path):
    cmd = [
        "ffmpeg", "-y", "-framerate", str(fps),
        "-i", str(frame_pattern),
        "-c:v", "libx264", "-pix_fmt", "yuv420p",
        "-crf", "18", "-preset", "medium", "-movflags", "+faststart",
        str(out_mp4),
    ]
    subprocess.run(cmd, check=True, stdout=subprocess.PIPE, stderr=subprocess.PIPE)


# ---------------------------------------------------------------------------
# Exact 120 Hz IK, Arm-Vault Hoist, Dual-Signal Lava & Camera Audit
# Mirrors motion_pose.wgsl + motion_clay.wgsl line-for-line
# ---------------------------------------------------------------------------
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
def _q_axis(axis, ang):
    n = _norm(axis); h = 0.5*ang; s = math.sin(h)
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
    t = _clamp(u, 0.0, 1.0); s = 1.0-t; s2, t2 = s*s, t*t
    return _vadd(_vadd(_vmul(p0, s2*s), _vmul(p1, 3*s2*t)), _vadd(_vmul(p2, 3*s*t2), _vmul(p3, t2*t)))
def _swing_arc(start, end, lift_v, lat_v, u):
    t = _clamp(u, 0.0, 1.0); prog = _sm5(0.0, 1.0, t); s = 1.0-t
    lb = 18.5*t*t*s*s*(1.25 - 0.5*t); latb = 16.0*t*t*s*s
    return _vadd(_vadd(_vmix(start, end, prog), _vmul(lift_v, lb)), _vmul(lat_v, latb))
def _vault_hoist(u, h, sz):
    t = _clamp(u, 0.0, 1.0); s = math.sin(math.pi * t)
    return (h * s * s * (1.12 - 0.24 * t), sz * (_sm5(0.0, 1.0, t) - t))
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
def _beat_env(t, start, wind, strike, settle, w_amp, ov):
    age = t - start
    if age <= 0.0: return 0.0
    if age < wind: return -w_amp * _sm5(0.0, 1.0, age/wind)
    aw = age - wind
    if aw < strike: return _mix(-w_amp, 1.0+ov, _sm5(0.0, 1.0, aw/strike))
    return _mix(1.0+ov, 1.0, _sm5(0.0, 1.0, (aw-strike)/settle))
def _imp(t, beat, dt, s): return s if (t >= beat and t < beat + dt) else 0.0
def _pdec(t, beat, dec): return math.exp(-dec*(t-beat)) if t >= beat else 0.0


def run_ik_camera_audit(out_json: Path) -> dict:
    WALK_YAW, RUN_DIST = 0.56, 3.15
    wdir = (math.sin(WALK_YAW), math.cos(WALK_YAW))
    wrgt = (math.cos(WALK_YAW), -math.sin(WALK_YAW))
    s_xz = (-wdir[0]*RUN_DIST, -wdir[1]*RUN_DIST)
    def l2w(r, y, lx, lz):
        c, s = math.cos(y), math.sin(y)
        return (r[0]+c*lx+s*lz, r[1]-s*lx+c*lz)
    def rpt(sf, home):
        return l2w((s_xz[0]+wdir[0]*RUN_DIST*sf, s_xz[1]+wdir[1]*RUN_DIST*sf), WALK_YAW, home[0], home[1])

    BIND_PELVIS = (0.0, 0.92, -0.45); BIND_SPINE = (0.0, 1.35, -0.35)
    BIND_SH_L = (-1.15, 2.38, -0.03); L1_L, L2_L = 0.9407444, 1.2174153
    BIND_SH_R = ( 1.15, 2.225, -0.03); L1_R, L2_R = 0.8735130, 1.2174153
    BIND_HIP_L = (-0.62, 1.05, -0.58); BIND_HIP_R = (0.62, 1.05, -0.58); L1_G, L2_G = 0.6139218, 0.7345237
    WY, AY = 0.444, 0.222

    hl_h, hr_h = (-1.34, 0.46), (1.34, 0.46)
    fl_h, fr_h = (-0.78, -0.44), (0.78, -0.44)
    hl_p = [rpt(0.08, hl_h), rpt(0.41, hl_h), rpt(0.74, hl_h), rpt(1.00, hl_h)]
    hr_p = [rpt(0.11, hr_h), rpt(0.44, hr_h), rpt(0.77, hr_h), rpt(1.00, hr_h)]
    fr_p = [rpt(0.00, fr_h), rpt(0.34, fr_h), rpt(0.68, fr_h), rpt(0.96, fr_h)]
    fl_p = [rpt(0.00, fl_h), rpt(0.34, fl_h), rpt(0.68, fl_h), rpt(0.96, fl_h)]
    fl_fin, fr_fin = (-0.86, -0.42), (0.86, -0.42)

    def eval_s(t, ts, ds, ps, lh, lat):
        cur = ps[0]
        for k in range(len(ts)):
            if t < ts[k]: return ((cur[0], 0.0, cur[1]), 0.0)
            if t < ts[k]+ds[k]:
                u = (t - ts[k])/ds[k]
                return (_swing_arc((ps[k][0],0,ps[k][1]), (ps[k+1][0],0,ps[k+1][1]), (0,lh,0), lat, u), math.sin(math.pi*u))
            cur = ps[k+1]
        return ((cur[0], 0.0, cur[1]), 0.0)

    dt = 1.0/120.0
    com, vel = s_xz, (wdir[0]*1.25, wdir[1]*1.25)
    bob_y, bob_vy = -0.22, 0.0; pitch, pitch_v = 0.14, 0.0; roll, roll_v = 0.0, 0.0
    yaw, yaw_v = WALK_YAW, 0.0; twist, twist_v = 0.0, 0.0; recoil_z, recoil_vz = 0.0, 0.0
    shrug_l, shrug_lv = 0.0, 0.0; shrug_r, shrug_rv = 0.0, 0.0; jaw, jaw_v = 0.0, 0.0
    wr_l_s, wr_l_sv = (hl_p[0][0], WY, hl_p[0][1]), (0.0, 0.0, 0.0)
    wr_r_s, wr_r_sv = (hr_p[0][0], WY, hr_p[0][1]), (0.0, 0.0, 0.0)

    samples = []
    for tick in range(961):
        t = tick * dt
        sdt = 0.0 if tick == 0 else dt
        hl_pos, hl_sw = eval_s(t, [0.42,1.22,1.98], [0.36,0.36,0.34], hl_p, 0.25, (-wrgt[0]*0.09, 0, -wrgt[1]*0.09))
        hr_pos, hr_sw = eval_s(t, [0.48,1.28,2.04], [0.36,0.36,0.32], hr_p, 0.25, ( wrgt[0]*0.09, 0,  wrgt[1]*0.09))
        fr_pos, fr_sw = eval_s(t, [0.06,0.86,1.66], [0.36,0.36,0.36], fr_p, 0.16, ( wrgt[0]*0.05, 0,  wrgt[1]*0.05))
        fl_pos, fl_sw = eval_s(t, [0.11,0.91,1.71], [0.36,0.36,0.36], fl_p, 0.16, (-wrgt[0]*0.05, 0, -wrgt[1]*0.05))
        if t >= 2.64:
            u = _clamp((t-2.64)/0.44, 0.0, 1.0)
            fr_pos = _swing_arc((fr_p[3][0],0,fr_p[3][1]), (fr_fin[0],0,fr_fin[1]), (0,0.11,0), (0.10,0,0.05), u)
            fr_sw = math.sin(math.pi*u) if u < 1.0 else 0.0
        if t >= 3.00:
            u = _clamp((t-3.00)/0.44, 0.0, 1.0)
            fl_pos = _swing_arc((fl_p[3][0],0,fl_p[3][1]), (fl_fin[0],0,fl_fin[1]), (0,0.11,0), (-0.10,0,0.05), u)
            fl_sw = math.sin(math.pi*u) if u < 1.0 else 0.0

        v1 = _vault_hoist((t-0.02)/0.44, 0.24, 0.16) if 0.02<=t<=0.46 else (0.0, 0.0)
        v2 = _vault_hoist((t-0.82)/0.44, 0.26, 0.18) if 0.82<=t<=1.26 else (0.0, 0.0)
        v3 = _vault_hoist((t-1.62)/0.42, 0.23, 0.14) if 1.62<=t<=2.04 else (0.0, 0.0)
        vh = v1[0]+v2[0]+v3[0]; vs = v1[1]+v2[1]+v3[1]

        w_run = 1.0 - _smstep(2.38, 3.20, t)
        w1 = (1-0.85*hl_sw)*(1-_smstep(2.86,3.12,t)); w2 = (1-0.85*hr_sw)*(1-_smstep(2.55,2.78,t))
        w3 = (1-0.85*fl_sw)*(1+1.6*(1-w_run));        w4 = (1-0.85*fr_sw)*(1+1.6*(1-w_run))
        wt = max(1e-6, w1+w2+w3+w4)
        cop_r = ((hl_pos[0]*w1+hr_pos[0]*w2+fl_pos[0]*w3+fr_pos[0]*w4)/wt,
                 (hl_pos[2]*w1+hr_pos[2]*w2+fl_pos[2]*w3+fr_pos[2]*w4)/wt)
        ru = _clamp(t/2.38, 0, 1); rp = _mix(ru, _sm5(0,1,ru), 0.22)
        ref = (s_xz[0]+wdir[0]*(RUN_DIST*rp+vs), s_xz[1]+wdir[1]*(RUN_DIST*rp+vs))
        cb = (_mix(cop_r[0], 0.0, _smstep(3.08,3.60,t)), _mix(cop_r[1], -0.10, _smstep(3.08,3.60,t)))
        ct = (_mix(ref[0], cb[0], 0.16*w_run+(1-w_run)), _mix(ref[1], cb[1], 0.16*w_run+(1-w_run)))
        spd = (RUN_DIST/2.38)*(1-_smstep(2.05,2.40,t))
        gv = (wdir[0]*spd + 3.6*(ct[0]-com[0]), wdir[1]*spd + 3.6*(ct[1]-com[1]))
        if sdt > 0.0:
            dc = _dcm_step(com, vel, ct, gv, math.sqrt(1.45/9.81), sdt, 1.45, 0.55)
            com = (_mix(dc[0], ct[0], 0.06), _mix(dc[1], ct[1], 0.06))
            vel = (dc[2]*0.96, dc[3]*0.96)

        turn_env   = _beat_env(t, 2.40, 0.22, 0.70, 0.36, 0.14, 0.12)
        lookup_ant = _sm5(3.05,3.55,t)*(1-_sm5(3.74,3.96,t))
        roar_dip   = _sm5(3.70,3.95,t)*(1-_sm5(3.95,4.14,t))
        roar_hold  = _sm5(3.96,4.22,t)*(1-_sm5(5.08,5.38,t))
        chest_win  = _sm5(5.26,5.46,t)*(1-_sm5(6.48,6.68,t))
        dip_ch     = _sm5(6.52,6.76,t)*(1-_sm5(6.76,7.00,t))
        chall_on   = _sm5(6.68,7.18,t)
        breath     = math.sin((t-7.10)*4.0)*_smstep(7.00,7.35,t)
        roar_vib   = math.sin(t*41.0)*_sm5(4.08,4.30,t)*(1-_sm5(5.04,5.24,t))

        ft = (_pdec(t,0.42,8)+_pdec(t,1.22,8)+_pdec(t,2.02,8)+_pdec(t,2.34,6))*0.14
        cf = _pdec(t,5.66,9)+_pdec(t,6.02,9)+_pdec(t,6.38,8.5)
        rumble_s = _clamp(0.05+ft*w_run+0.85*_sm5(2.55,3.85,t)+0.12*roar_hold-0.24*_sm5(5.35,7.20,t)+0.10*cf+0.06*breath*chall_on, 0.0, 1.0)
        vg = (0.5+0.5*math.sin(t*41)*0.65+0.35*math.sin(t*67))*0.14
        rpk_s = _clamp((0.88+vg)*_sm5(3.92,4.18,t)*(1-_sm5(5.05,5.45,t))+0.28*cf, 0.0, 1.0)

        yaw, yaw_v = _spring_f(yaw, yaw_v, WALK_YAW*(1-_clamp(turn_env,-0.25,1.25)), 3.0, 0.62, sdt)
        btgt = (-0.23+vh)*w_run - 0.11*_smstep(2.38,2.75,t)*(1-_smstep(3.15,3.55,t)) - 0.08*lookup_ant - 0.19*roar_dip + 0.10*roar_hold - 0.03*chest_win - 0.15*dip_ch + (0.04+0.025*breath)*chall_on
        iy = (_imp(t,0.42,sdt,-0.75)+_imp(t,1.22,sdt,-0.75)+_imp(t,2.02,sdt,-0.75)+_imp(t,0.78,sdt,-0.45)+_imp(t,1.58,sdt,-0.45)+_imp(t,2.34,sdt,-0.88)+_imp(t,3.98,sdt,1.55)+_imp(t,6.76,sdt,1.05)) if sdt>0 else 0.0
        bob_y, bob_vy = _spring_imp(bob_y, bob_vy, btgt, iy, 3.6, 0.47, sdt)
        rtgt = 0.065*(hr_sw-hl_sw)*w_run - 0.12*_smstep(2.45,2.85,t)*(1-_smstep(3.15,3.55,t)) + 0.035*math.sin((t-7.10)*2.0)*chall_on
        roll, roll_v = _spring_f(roll, roll_v, rtgt, 3.4, 0.52, sdt)
        ptgt = (0.20-0.55*vh+0.05*(hl_sw+hr_sw))*w_run + 0.14*lookup_ant + 0.24*roar_dip - 0.22*roar_hold + 0.06*chest_win + 0.16*dip_ch - (0.08+0.03*breath)*chall_on
        ip = (_imp(t,2.34,sdt,0.90)+_imp(t,3.98,sdt,-2.20)+_imp(t,5.66,sdt,-1.65)+_imp(t,6.02,sdt,-1.65)+_imp(t,6.38,sdt,-1.80)) if sdt>0 else 0.0
        pitch, pitch_v = _spring_imp(pitch, pitch_v, ptgt, ip, 3.5, 0.44, sdt)
        bl1 = _smstep(5.35,5.62,t)*(1-_smstep(5.66,5.90,t)); br = _smstep(5.72,5.98,t)*(1-_smstep(6.02,6.26,t)); bl2 = _smstep(6.08,6.34,t)*(1-_smstep(6.38,6.62,t))
        itw = (_imp(t,5.66,sdt,-1.75)+_imp(t,6.02,sdt,1.75)+_imp(t,6.38,sdt,-2.05)) if sdt>0 else 0.0
        twist, twist_v = _spring_imp(twist, twist_v, 0.06*(hl_sw-hr_sw)*w_run+0.18*(bl1+bl2-br), itw, 4.2, 0.40, sdt)
        irz = (_imp(t,5.66,sdt,-1.50)+_imp(t,6.02,sdt,-1.50)+_imp(t,6.38,sdt,-1.70)) if sdt>0 else 0.0
        recoil_z, recoil_vz = _spring_imp(recoil_z, recoil_vz, -0.04*roar_dip+0.06*roar_hold+0.03*chall_on, irz, 4.6, 0.36, sdt)
        vd = -0.10*(vh/0.26)*w_run
        shrug_l, shrug_lv = _spring_imp(shrug_l, shrug_lv, (vd+0.08*hl_sw*w_run)-0.08*roar_dip+0.18*roar_hold+0.11*(bl1+bl2)+(0.10+0.025*breath)*chall_on, (_imp(t,5.66,sdt,1.1)+_imp(t,6.38,sdt,1.2)) if sdt>0 else 0.0, 4.0, 0.44, sdt)
        shrug_r, shrug_rv = _spring_imp(shrug_r, shrug_rv, (vd+0.08*hr_sw*w_run)-0.08*roar_dip+0.18*roar_hold+0.13*br+(0.10+0.025*breath)*chall_on, _imp(t,6.02,sdt,1.1) if sdt>0 else 0.0, 4.0, 0.44, sdt)
        jaw, jaw_v = _spring_imp(jaw, jaw_v, 0.005*w_run+0.025*lookup_ant-0.015*roar_dip+(0.235+0.022*roar_vib)*roar_hold+0.035*chest_win+(0.02+0.01*breath)*chall_on, _imp(t,3.98,sdt,2.6) if sdt>0 else 0.0, 5.5, 0.42, sdt)

        yq = _q_axis((0,1,0), yaw)
        pel_p = _vadd((com[0], bob_y, com[1]), _q_rot(yq, BIND_PELVIS))
        pel_q = _rot_yxz(yaw, pitch*0.35, roll*0.45)
        sp_p  = _vadd(pel_p, _q_rot(pel_q, _vsub(BIND_SPINE, BIND_PELVIS)))
        sp_q  = _q_mul(pel_q, _rot_yxz(twist, pitch*0.65, roll*0.55))
        ch_p  = _vadd(sp_p, _q_rot(sp_q, (0, 0, recoil_z)))
        pl = (0.22*hl_sw - 0.10*(vh/0.26))*w_run; pr = (0.22*hr_sw - 0.10*(vh/0.26))*w_run
        fx = 0.14*roar_hold + 0.14*chall_on - 0.08*roar_dip
        sh_l = _vadd(ch_p, _q_rot(sp_q, _vadd(_vsub(BIND_SH_L, BIND_SPINE), (-fx, shrug_l, pl))))
        sh_r = _vadd(ch_p, _q_rot(sp_q, _vadd(_vsub(BIND_SH_R, BIND_SPINE), ( fx, shrug_r, pr))))
        hip_l = _vadd(pel_p, _q_rot(pel_q, _vsub(BIND_HIP_L, BIND_PELVIS)))
        hip_r = _vadd(pel_p, _q_rot(pel_q, _vsub(BIND_HIP_R, BIND_PELVIS)))

        def tp(lx, ly, lz): return _vadd(ch_p, _q_rot(sp_q, (lx, ly-BIND_SPINE[1], lz-BIND_SPINE[2])))
        wr_l_raw = (hl_pos[0], WY+hl_pos[1], hl_pos[2])
        wr_r_raw = (hr_pos[0], WY+hr_pos[1], hr_pos[2])
        r_g, l_g = tp(1.56,1.02,0.64), tp(-1.56,1.02,0.64)
        l_in, r_in = tp(-1.14,1.00,0.84), tp(1.14,1.00,0.84)
        l_ro, r_ro = tp(-1.86,1.48+0.04*roar_vib,0.56), tp(1.86,1.48-0.04*roar_vib,0.56)
        l_wi, l_st, l_re = tp(-2.14,2.02,0.36), tp(-0.34,1.42,0.68), tp(-1.62,1.38,0.72)
        r_wi, r_st, r_re = tp( 2.14,2.02,0.36), tp( 0.34,1.42,0.68), tp( 1.62,1.38,0.72)
        l_dp, r_dp = tp(-1.28,0.96,0.70), tp(1.28,0.96,0.70)
        l_ch, r_ch = tp(-2.30,2.12+0.05*breath,0.62), tp(2.30,2.12+0.05*breath,0.62)

        if 2.55 <= t < 3.60:
            p0 = (hr_p[3][0], WY, hr_p[3][1])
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
            wl_e = _ik_end(sh_l, wr_l_s, L1_L, L2_L, apl, 0.08)
            el_l = _ik_soft(sh_l, wr_l_s, L1_L, L2_L, apl, arl, 0.08)
            wr_e = _ik_end(sh_r, wr_r_s, L1_R, L2_R, apr, 0.08)
            el_r = _ik_soft(sh_r, wr_r_s, L1_R, L2_R, apr, arr, 0.08)
            al_t = (fl_pos[0], AY+fl_pos[1], fl_pos[2]); ar_t = (fr_pos[0], AY+fr_pos[1], fr_pos[2])
            al_e = _ik_end(hip_l, al_t, L1_G, L2_G, lpl, 0.07)
            kn_l = _ik_soft(hip_l, al_t, L1_G, L2_G, lpl, lrl, 0.07)
            ar_e = _ik_end(hip_r, ar_t, L1_G, L2_G, lpr, 0.07)
            kn_r = _ik_soft(hip_r, ar_t, L1_G, L2_G, lpr, lrr, 0.07)
            samples.append({
                "frame": tick // 5,
                "t": round(t, 4),
                "bob_y_m": round(bob_y, 4),
                "roll_deg": round(abs(math.degrees(roll)), 2),
                "elbow_l_deg": round(_hinge_deg(sh_l, el_l, wl_e), 3),
                "elbow_r_deg": round(_hinge_deg(sh_r, el_r, wr_e), 3),
                "knee_l_deg":  round(_hinge_deg(hip_l, kn_l, al_e), 3),
                "knee_r_deg":  round(_hinge_deg(hip_r, kn_r, ar_e), 3),
                "reach_l": round(_len(_vsub(wr_l_s, sh_l)) / (L1_L + L2_L), 4),
                "reach_r": round(_len(_vsub(wr_r_s, sh_r)) / (L1_R + L2_R), 4),
                "planted_drift_l_mm": round(_len(_vsub(wl_e, wr_l_s))*1000.0, 4) if (t <= 2.88 and hl_sw == 0.0) else 0.0,
                "planted_drift_r_mm": round(_len(_vsub(wr_e, wr_r_s))*1000.0, 4) if (t <= 2.55 and hr_sw == 0.0) else 0.0,
                "span_x_m": round(wr_e[0] - wl_e[0], 3),
                "jaw_drop_m": round(jaw, 4),
                "rumble_signal": round(rumble_s, 3),
                "roar_peak_signal": round(rpk_s, 3),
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
            "run_max_deg_per_sec": round(rvels[rpi], 2),
            "run_peak_t": samples[rpi]["t"],
            "all_max_deg_per_sec": round(vels[pi], 2),
            "all_peak_t": samples[pi]["t"],
            "ik_snaps_detected": sum(1 for v in vels if v > 500.0),
        }

    run_s = samples[:58]
    audit = {
        "fps": 24,
        "sim_hz": 120,
        "duration_s": 8.0,
        "frame_count": len(samples),
        "video_codec": "libx264 (yuv420p, crf=18, +faststart)",
        "solver": "stdlib::motion::solve::solve_2bone_ik_soft + arm_vault_hoist + act_camera_tremor",
        "zero_ik_snaps": all(j["ik_snaps_detected"] == 0 and j["min_deg"] >= 15.0 for j in joints.values()),
        "joints": joints,
        "gorilla_arm_vault_run": {
            "run_distance_m": RUN_DIST,
            "vault_cycles": 3,
            "trunk_vertical_hoist_cm": round((max(s["bob_y_m"] for s in run_s) - min(s["bob_y_m"] for s in run_s)) * 100.0, 2),
            "max_lateral_roll_deg": round(max(s["roll_deg"] for s in run_s), 2),
            "max_planted_knuckle_drift_l_mm": round(max(s["planted_drift_l_mm"] for s in samples[:70]), 4),
            "max_planted_knuckle_drift_r_mm": round(max(s["planted_drift_r_mm"] for s in samples[:62]), 4),
            "max_run_reach_l": round(max(s["reach_l"] for s in run_s), 4),
            "max_run_reach_r": round(max(s["reach_r"] for s in run_s), 4),
        },
        "dual_signal_lava_and_acting": {
            "lookup_rumble_at_3_62s": samples[87]["rumble_signal"],
            "roar_peak_at_4_32s": samples[104]["roar_peak_signal"],
            "roar_peak_jaw_drop_m": round(max(s["jaw_drop_m"] for s in samples), 4),
            "challenge_max_wrist_span_m": round(max(s["span_x_m"] for s in samples[168:]), 3),
        },
        "cinematic_camera": {
            "beats": [
                "0.0-2.4s: Low-angle 3/4 tracking dolly alongside arm-vault knuckle-run",
                "2.4-3.9s: Crane-down & slow push-in on pivot + look-up lava seam widening",
                "3.9-5.3s: Tight visceral low-hero push-in on orange->crimson-red jaw-drop roar",
                "5.3-6.6s: Dynamic 3/4 chest-beat framing + act_camera_tremor shockwaves (5.66, 6.02, 6.38s)",
                "6.6-8.0s: Heroic low-angle pull-back & slow lateral drift on challenge stance",
            ]
        },
    }
    out_json.write_text(json.dumps(audit, indent=2) + "\n")
    return audit


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--loft-tools", type=Path, default=ROOT / "target/lab/loft-tools")
    parser.add_argument("--out-dir", type=Path, required=True)
    parser.add_argument("--mode", choices=("preview", "full"), default="preview")
    parser.add_argument("--size", default="768x512")
    parser.add_argument("--tile-size", default="512x384")
    parser.add_argument("--gpu-util", type=int, default=50)
    parser.add_argument("--max-wait", type=int, default=10)
    args = parser.parse_args()

    out_dir = args.out_dir.resolve()
    out_dir.mkdir(parents=True, exist_ok=True)
    audit = run_ik_camera_audit(out_dir / "ik_camera_audit.json")
    print("Wave 1.6 Audit:", json.dumps(audit["gorilla_arm_vault_run"], indent=2))
    print("Dual-Signal Lava:", json.dumps(audit["dual_signal_lava_and_acting"], indent=2))
    for jk, jv in audit["joints"].items():
        print(f"  {jk}: min={jv['min_deg']}deg max={jv['max_deg']}deg run_max={jv['run_max_deg_per_sec']}deg/s all_max={jv['all_max_deg_per_sec']}deg/s snaps={jv['ik_snaps_detected']}")

    t0 = time.monotonic()
    with TemporaryDirectory(prefix="neon-director-", dir=out_dir) as tmp:
        work = Path(tmp)
        with loft_server(args.loft_tools.resolve(), work, args.tile_size, args.max_wait, args.gpu_util) as post:
            # 1. 12-frame Director's Cut storyboard
            tiles_12 = []
            for idx, (ts, cm, lbl) in enumerate(DIRECTOR_12F):
                fn = f"dir_{idx:02d}.png"
                render_frame(post, fn, ts, cm, args.tile_size, audit_hdr=0)
                with Image.open(work / fn) as im:
                    tiles_12.append((im.convert("RGB"), lbl))
            make_grid(tiles_12, 4, out_dir / "director_contact_12f_neon.webp",
                      title="Monolith Golem Wave 1.6 Director's Cut -- Arm-Vault Run + Dual-Signal Lava + Cinema Cam")

            # 2. 4-frame Head-Tracked Dual-Signal Lava Close-Up Audit
            lava_tiles = []
            for idx, (ts, cm, lbl) in enumerate(LAVA_DUAL_4F):
                fn = f"lava_{idx:02d}.png"
                render_frame(post, fn, ts, cm, "512x512", audit_hdr=0)
                with Image.open(work / fn) as im:
                    lava_tiles.append((im.convert("RGB"), lbl))
            make_grid(lava_tiles, 2, out_dir / "lava_dual_signal_4f_neon.webp",
                      title="Dual-Signal Lava Eyes & Orbital Fractures (rumble_signal Scope + roar_peak Orange->Crimson)")

            # 3. 4-frame Side-Profile Arm-Vault Trunk Hoist Audit
            vault_tiles = []
            for idx, (ts, cm, lbl) in enumerate(VAULT_AUDIT_4F):
                fn = f"vault_{idx:02d}.png"
                render_frame(post, fn, ts, cm, args.tile_size, audit_hdr=0)
                with Image.open(work / fn) as im:
                    vault_tiles.append((im.convert("RGB"), lbl))
            make_grid(vault_tiles, 2, out_dir / "audit_arm_vault_side_4f_neon.webp",
                      title="Side-Profile Gorilla Knuckle-Vault Arm-Hoist Verification (0.0-2.4s)")

            # 4. Linear HDR non-finite check across all 5 beats including crimson-red roar peak
            nonfinite_total = 0
            for idx, ts in enumerate((0.22, 2.80, 3.62, 4.32, 5.68, 7.45)):
                fn = f"hdr_{idx:02d}.png"
                render_frame(post, fn, ts, 0, "384x256", audit_hdr=1)
                with Image.open(work / fn) as im:
                    r, g, b = im.convert("RGB").split()
                    nonfinite_total += sum(ImageChops.lighter(ImageChops.lighter(r, g), b).histogram()[1:])
            render_frame(post, "reset.png", 0.0, 0, "128x128", audit_hdr=0)
            print(f"HDR audit non-finite pixels across 6 beats: {nonfinite_total}")
            if nonfinite_total > 0:
                raise RuntimeError(f"Non-finite HDR pixels detected: {nonfinite_total}")

            if args.mode == "full":
                # 5. Gorilla Arm-Vault Knuckle-Run (24 fps, 0.0..2.4 s = 58 frames, H.264)
                run_dir = work / "run"
                run_dir.mkdir(exist_ok=True)
                t_r = time.monotonic()
                for f in range(58):
                    ts = f / 24.0
                    render_frame(post, f"run/f_{f:04d}.png", ts, 1, args.size, audit_hdr=0)
                    if (f + 1) % 29 == 0:
                        print(f"arm-vault run {f+1}/58 ({time.monotonic() - t_r:.1f}s)", flush=True)
                encode_mp4_h264(run_dir / "f_%04d.png", 24, out_dir / "gorilla_arm_vault_run_neon_h264.mp4")

                # 6. Full 8.0s Cinematic Director's Cut (24 fps, 0.0..8.0 s = 192 frames, H.264)
                act_dir = work / "act"
                act_dir.mkdir(exist_ok=True)
                t_a = time.monotonic()
                for f in range(192):
                    ts = f / 24.0
                    render_frame(post, f"act/f_{f:04d}.png", ts, 0, args.size, audit_hdr=0)
                    if (f + 1) % 32 == 0:
                        print(f"director cut {f+1}/192 ({time.monotonic() - t_a:.1f}s)", flush=True)
                encode_mp4_h264(act_dir / "f_%04d.png", 24, out_dir / "cinematic_director_cut_neon_h264.mp4")

        audit["hdr_nonfinite_pixels"] = nonfinite_total
        audit["render_wall_s"] = round(time.monotonic() - t0, 2)
        (out_dir / "ik_camera_audit.json").write_text(json.dumps(audit, indent=2) + "\n")
    print(f"Done in {time.monotonic() - t0:.1f}s -> {out_dir}")


if __name__ == "__main__":
    main()
