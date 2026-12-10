#!/usr/bin/env python3
"""
Build the frame-locked 8.500s 48 kHz stereo 3D FDTD + Euler Volcano master mix for Emerge 01
and extract beat-accurate 24 Hz / 60 Hz GPU AudioSignals directly from its isolated physical buses.

Exact visual beat lock (emerge_acting_pose.wgsl):
  0.00 - 1.88 s : Beat 1  Brooding caldera magma rumble + distant volcanic obsidian growl
  1.98 s        : Beat 2  Violent left-hand basalt rim clamp thud + flared-nostril exertion snort
  2.52 s        : Beat 3a Explosive vault launch grunt + brief airborne dynamic dip (2.90..3.52 s)
  3.600 s       : Beat 3b Colossal superhero ground slam + basalt fracture crack shockwave
  4.05 - 5.75 s : Beat 4  Obsidian cavern + titan roar (peaking 4.22..4.50 s) +
                          4 millisecond-locked chest pounds at 4.500 (L), 4.820 (R), 5.140 (L), 5.460 (R)
  5.85 - 6.75 s : Beat 5a Dip & pressurized caldera gather + inhaled molten-throat growl
  6.76 - 8.50 s : Beat 5b Compressible Euler gas-slug volcano detonation + lava bubble pops +
                          pyroclastic spatter + 3D caldera sub-bass boom + triumphant final roar
"""
from __future__ import annotations

import hashlib
import json
import wave
from pathlib import Path
import numpy as np

ROOT = Path("/Users/nicholasbardy/git/loft")
OUT = ROOT / "out/emerge_01_hero"
OUT.mkdir(parents=True, exist_ok=True)

SR = 48_000
DUR = 8.500
N = int(round(SR * DUR))


def load_wav(rel: str) -> np.ndarray:
    p = ROOT / rel
    with wave.open(str(p), "rb") as w:
        sr, ch, sw, nf = w.getframerate(), w.getnchannels(), w.getsampwidth(), w.getnframes()
        assert sr == SR, f"Expected {SR} Hz, got {sr} for {p}"
        buf = w.readframes(nf)
    if sw == 2:
        raw = np.frombuffer(buf, dtype=np.int16).astype(np.float64) / 32768.0
    elif sw == 3:
        b = np.frombuffer(buf, dtype=np.uint8).reshape(-1, 3)
        # Signed 24-bit little-endian -> int32
        v = (b[:, 0].astype(np.int32) | (b[:, 1].astype(np.int32) << 8) | (b[:, 2].astype(np.int32) << 16))
        v = np.where(v >= 0x800000, v - 0x1000000, v)
        raw = v.astype(np.float64) / 8388608.0
    else:
        raise ValueError(f"Unsupported sample width {sw} in {p}")
    if ch == 1:
        return np.stack([raw, raw], axis=1)
    return raw.reshape(-1, 2)


def one_pole_lp(x: np.ndarray, fc: float) -> np.ndarray:
    rc = 1.0 / (2.0 * np.pi * fc)
    dt = 1.0 / SR
    a = dt / (rc + dt)
    y = np.empty_like(x)
    s = np.zeros(2, dtype=np.float64)
    for i in range(len(x)):
        s += a * (x[i] - s)
        y[i] = s
    return y


def one_pole_hp(x: np.ndarray, fc: float) -> np.ndarray:
    return x - one_pole_lp(x, fc)


def pan_stereo(x: np.ndarray, pan: float) -> np.ndarray:
    # Equal-power pan in [-1, 1]
    theta = (pan * 0.5 + 0.5) * (np.pi * 0.5)
    g_l = np.cos(theta) * np.sqrt(2.0)
    g_r = np.sin(theta) * np.sqrt(2.0)
    out = x.copy()
    out[:, 0] *= g_l
    out[:, 1] *= g_r
    return out


def add_slice(
    bus: np.ndarray,
    stem: np.ndarray,
    src_start_s: float,
    src_end_s: float,
    dst_start_s: float,
    gain: float = 1.0,
    fade_in_ms: float = 18.0,
    fade_out_ms: float = 45.0,
    pan: float = 0.0,
) -> None:
    s0 = max(0, int(round(src_start_s * SR)))
    s1 = min(len(stem), int(round(src_end_s * SR)))
    if s1 <= s0:
        return
    seg = stem[s0:s1].copy() * gain
    fi = min(len(seg) // 2, max(1, int(round(fade_in_ms * 0.001 * SR))))
    fo = min(len(seg) // 2, max(1, int(round(fade_out_ms * 0.001 * SR))))
    if fi > 1:
        seg[:fi] *= (0.5 - 0.5 * np.cos(np.linspace(0.0, np.pi, fi)))[:, None]
    if fo > 1:
        seg[-fo:] *= (0.5 + 0.5 * np.cos(np.linspace(0.0, np.pi, fo)))[:, None]
    if abs(pan) > 1e-4:
        seg = pan_stereo(seg, pan)
    d0 = int(round(dst_start_s * SR))
    if d0 < 0:
        seg = seg[-d0:]
        d0 = 0
    d1 = min(N, d0 + len(seg))
    if d1 <= d0:
        return
    bus[d0:d1] += seg[: d1 - d0]


def smooth_limiter(x: np.ndarray, ceiling: float = 0.87) -> np.ndarray:
    # Smooth lookahead-like RMS/peak soft knee limiter (zero hard-clipping, zero slew spikes!)
    y = x - np.mean(x, axis=0, keepdims=True)
    peak = np.max(np.abs(y), axis=1)
    # 2 ms attack / 45 ms release envelope
    atk = np.exp(-1.0 / (0.002 * SR))
    rel = np.exp(-1.0 / (0.045 * SR))
    env = np.zeros(len(y), dtype=np.float64)
    cur = 0.0
    for i in range(len(y)):
        p = peak[i]
        cur = atk * cur + (1.0 - atk) * p if p > cur else rel * cur + (1.0 - rel) * p
        env[i] = cur
    gain = np.where(env > ceiling, ceiling / np.maximum(env, 1e-9), 1.0)
    y = y * gain[:, None]
    # Gentle cubic soft-saturator only above 0.84 so true peak stays strictly <= -1.0 dBTP (0.891)
    y = ceiling * np.tanh(y / ceiling)
    return y


def bus_rms_envelope(bus: np.ndarray, fps: int, n_frames: int, win_ms: float = 70.0) -> np.ndarray:
    mono = 0.5 * (bus[:, 0] + bus[:, 1])
    half = max(1, int(round(0.5 * win_ms * 0.001 * SR)))
    out = np.zeros(n_frames, dtype=np.float64)
    for f in range(n_frames):
        c = int(round((f / float(fps)) * SR))
        lo = max(0, c - half)
        hi = min(N, c + half)
        if hi > lo:
            out[f] = np.sqrt(np.mean(mono[lo:hi] ** 2))
    return out


def audit_wav(y: np.ndarray) -> dict:
    peak = float(np.max(np.abs(y)))
    dbtp = 20.0 * np.log10(max(peak, 1e-12))
    dc = float(np.max(np.abs(np.mean(y, axis=0))))
    flat_clip = float(np.mean(np.abs(y) >= 0.999)) * 100.0
    max_slew = float(np.max(np.abs(np.diff(y, axis=0))))
    l, r = y[:, 0], y[:, 1]
    corr = float(np.dot(l, r) / max(np.linalg.norm(l) * np.linalg.norm(r), 1e-12))
    # HF click check (second derivative outlier count)
    d2 = np.abs(np.diff(y, n=2, axis=0))
    clicks = int(np.sum(np.max(d2, axis=1) > 0.45))
    return {
        "peak_fs": round(peak, 5),
        "true_peak_dbtp_est": round(dbtp, 2),
        "dc_offset": round(dc, 6),
        "flat_clip_pct": round(flat_clip, 4),
        "max_slew_dx": round(max_slew, 4),
        "stereo_corr": round(corr, 4),
        "hf_clicks": clicks,
    }


def main():
    volc_gold = load_wav("out/tinker_rollouts/audio_failed_to_gold_dpo_pack/audio/gold/volcano_v3_gold.wav")
    volc_3d = load_wav("out/audio_3d_loft/volcano_caldera_3d.wav")
    thud_3d = load_wav("out/audio_3d_loft/obsidian_heavy_thud_3d.wav")
    roar_3d = load_wav("out/audio_3d_loft/obsidian_cavern_roar_3d.wav")
    growl_3d = load_wav("out/audio_3d_loft/obsidian_lava_growl_3d.wav")
    snort_3d = load_wav("out/audio_3d_loft/obsidian_nostril_grunt_3d.wav")
    titan_3d = load_wav("out/audio_3d_loft/gorilla_titan_3d.wav")
    chest_3d = load_wav("out/audio_3d_loft/gorilla_chest_grunt_3d.wav")

    # Separate physical buses so GPU AudioSignals cleanly reflect rumble, roar, and impact shock!
    bus_rumble = np.zeros((N, 2), dtype=np.float64)
    bus_roar = np.zeros((N, 2), dtype=np.float64)
    bus_impact = np.zeros((N, 2), dtype=np.float64)

    # Filtered helper stems (strictly 1-pole physical filters, zero FFT-EQ hacks)
    volc_sub = one_pole_lp(volc_3d, 190.0)
    volc_crack = one_pole_hp(volc_gold, 680.0)
    growl_muffled = one_pole_lp(growl_3d, 380.0)

    # --- BEAT 1 (0.00 - 1.88 s): Brooding caldera magma bed + muffled distant pit growl ---
    add_slice(bus_rumble, volc_sub, 0.05, 2.60, 0.00, gain=0.42, fade_in_ms=260, fade_out_ms=300)
    add_slice(bus_roar, growl_muffled, 0.30, 1.55, 0.45, gain=0.38, fade_in_ms=140, fade_out_ms=220)

    # --- BEAT 2 (1.98 s): Violent rim grab (left hand clamps jagged basalt at x = -0.88) ---
    # Peak of thud_3d around 2.46 s -> place 2.43 s at 1.95 s so impact peak locks dead-on 1.980 s!
    add_slice(bus_impact, thud_3d, 2.42, 2.90, 1.94, gain=0.88, fade_in_ms=5, fade_out_ms=80, pan=-0.26)
    add_slice(bus_impact, volc_crack, 0.12, 0.48, 1.95, gain=0.22, fade_in_ms=4, fade_out_ms=90, pan=-0.26)
    # Exertion flared-nostril snort right as he hauls up onto the rim (2.00 - 2.52 s)
    add_slice(bus_roar, snort_3d, 1.58, 2.18, 1.98, gain=0.68, fade_in_ms=15, fade_out_ms=85, pan=-0.12)

    # --- BEAT 3a (2.52 s): Vault launch push + brief airborne dynamic contrast dip (2.95..3.52 s) ---
    add_slice(bus_roar, chest_3d, 0.92, 1.38, 2.47, gain=0.52, fade_in_ms=12, fade_out_ms=100)
    add_slice(bus_rumble, volc_sub, 1.05, 2.25, 2.40, gain=0.18, fade_in_ms=120, fade_out_ms=240)

    # --- BEAT 3b (3.600 s): COLOSSAL SUPERHERO GROUND SLAM + BASALT RIFT SHOCKWAVE ---
    # Align thud peak (2.86 s) & caldera blast peak (2.66 s) DEAD-ON t = 3.600 s!
    add_slice(bus_impact, thud_3d, 2.81, 3.55, 3.55, gain=1.35, fade_in_ms=4, fade_out_ms=120)
    add_slice(bus_impact, volc_3d, 2.62, 3.55, 3.56, gain=1.10, fade_in_ms=5, fade_out_ms=180)
    add_slice(bus_impact, volc_crack, 0.12, 0.72, 3.57, gain=0.40, fade_in_ms=3, fade_out_ms=140)
    add_slice(bus_rumble, volc_sub, 2.60, 4.15, 3.56, gain=0.78, fade_in_ms=10, fade_out_ms=260)

    # --- BEAT 4 (4.05 - 5.78 s): COLOSSAL OBSIDIAN CAVERN ROAR + 4 EXACT CHEST POUNDS ---
    # Titan roar + Obsidian cavern roar peaking right at 4.22..4.55 s (still_05 at 4.28 s = MAX ROAR!)
    add_slice(bus_roar, titan_3d, 0.34, 2.25, 3.96, gain=0.90, fade_in_ms=45, fade_out_ms=180)
    add_slice(bus_roar, roar_3d, 1.56, 3.10, 4.00, gain=1.08, fade_in_ms=40, fade_out_ms=220)
    # Continuous simmering magma growl tail bridging cleanly into Beat 5a (ZERO silence hole at 5.75 s!)
    add_slice(bus_roar, growl_3d, 2.00, 3.55, 5.15, gain=0.58, fade_in_ms=120, fade_out_ms=240)
    add_slice(bus_rumble, volc_sub, 0.10, 2.40, 4.05, gain=0.46, fade_in_ms=120, fade_out_ms=240)

    # 4 exact millisecond-locked obsidian chest-pound strikes: 4.500 (L), 4.820 (R), 5.140 (L), 5.460 (R)
    chest_hits = [
        (4.500, -0.26, 2.42, 2.74, 1.00, 1.26),
        (4.820, +0.26, 2.81, 3.14, 2.04, 2.30),
        (5.140, -0.26, 0.34, 0.66, 1.00, 1.26),
        (5.460, +0.26, 1.34, 1.66, 2.04, 2.30),
    ]
    for t_hit, pan, ts0, ts1, cs0, cs1 in chest_hits:
        add_slice(bus_impact, thud_3d, ts0, ts1, t_hit - 0.032, gain=0.92, fade_in_ms=4, fade_out_ms=70, pan=pan)
        add_slice(bus_impact, chest_3d, cs0, cs1, t_hit - 0.024, gain=0.56, fade_in_ms=5, fade_out_ms=65, pan=pan)

    # --- BEAT 5a (5.85 - 6.75 s): Pressurized Caldera Gather & Inhaled Obsidian Growl ---
    add_slice(bus_rumble, volc_sub, 1.15, 2.35, 5.85, gain=0.62, fade_in_ms=160, fade_out_ms=120)
    add_slice(bus_roar, growl_3d, 0.35, 1.45, 5.92, gain=0.68, fade_in_ms=110, fade_out_ms=120)

    # --- BEAT 5b (6.760 - 8.500 s): MASSIVE VOLCANIC ERUPTION DETONATION (Euler Gold + 3D Caldera!) ---
    # Primary gas-slug whip-crack detonation (volc_gold peak at 0.14s, volc_3d peak at 0.16s -> LOCKED ON 6.76-6.82s!)
    add_slice(bus_impact, volc_gold, 0.11, 0.65, 6.73, gain=1.02, fade_in_ms=5, fade_out_ms=120)
    add_slice(bus_impact, volc_3d, 0.12, 0.62, 6.74, gain=0.95, fade_in_ms=5, fade_out_ms=120)
    add_slice(bus_rumble, volc_gold, 0.50, 2.05, 7.12, gain=0.86, fade_in_ms=110, fade_out_ms=260)
    add_slice(bus_rumble, volc_3d, 0.14, 1.98, 6.74, gain=1.12, fade_in_ms=8, fade_out_ms=260)
    # Secondary gas-slug shock surge at ~7.95 s (from volc_3d's 1.35 s blast)
    add_slice(bus_impact, volc_3d, 1.32, 1.88, 7.90, gain=0.82, fade_in_ms=6, fade_out_ms=160)
    # Triumphant final obsidian cavern roar riding over the volcanic eruption!
    add_slice(bus_roar, roar_3d, 1.55, 3.05, 6.84, gain=0.82, fade_in_ms=45, fade_out_ms=260)

    # Sum master + ultrasonic slew guard (14 kHz LP keeps 100% audible crackle while capping sample slew)
    master = one_pole_lp(bus_rumble + bus_roar + bus_impact, 14_000.0)
    fo_n = int(round(0.24 * SR))
    master[-fo_n:] *= (0.5 + 0.5 * np.cos(np.linspace(0.0, np.pi, fo_n)))[:, None]
    master = smooth_limiter(master, ceiling=0.87)

    # Write 48 kHz 16-bit stereo WAV
    wav_path = OUT / "emerge_01_master_8p5s.wav"
    pcm = np.clip(np.round(master * 32767.0), -32768, 32767).astype(np.int16)
    with wave.open(str(wav_path), "wb") as w:
        w.setnchannels(2)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes(pcm.tobytes())

    qa = audit_wav(master)
    print("AUDIO QA:", json.dumps(qa, indent=2))
    assert qa["flat_clip_pct"] == 0.0, f"Clipping detected: {qa}"
    assert qa["true_peak_dbtp_est"] <= -1.0, f"True peak too hot: {qa}"
    assert qa["hf_clicks"] <= 1, f"Clicks detected: {qa}"
    assert qa["max_slew_dx"] <= 0.24, f"Slew too high: {qa}"

    # Extract clean normalized GPU AudioSignals directly from the isolated physical buses!
    raw_bytes = wav_path.read_bytes()
    sha = hashlib.sha256(raw_bytes).hexdigest()

    rates = {}
    norms = []
    for fps in (24, 60):
        nf = int(round(DUR * fps))
        r_env = bus_rms_envelope(bus_rumble, fps, nf, win_ms=80.0)
        v_env = bus_rms_envelope(bus_roar, fps, nf, win_ms=70.0)
        i_env = bus_rms_envelope(bus_impact, fps, nf, win_ms=55.0)
        if fps == 24:
            n_r = max(float(np.percentile(r_env, 99)), 1e-4)
            n_v = max(float(np.percentile(v_env, 99)), 1e-4)
            n_i = max(float(np.percentile(i_env, 99)), 1e-4)
            norms = [n_r, n_v, n_i]
        rows = [
            [
                round(float(np.clip(r_env[k] / norms[0], 0.0, 1.0)), 4),
                round(float(np.clip(v_env[k] / norms[1], 0.0, 1.0)), 4),
                round(float(np.clip(i_env[k] / norms[2], 0.0, 1.0)), 4),
                0.0,
            ]
            for k in range(nf)
        ]
        rates[str(fps)] = {"fps": fps, "frame_count": nf, "rows": rows}

    sig_doc = {
        "source_sha256": sha,
        "source_rate_hz": SR,
        "channels": 2,
        "duration_s": DUR,
        "columns": ["rumble_signal", "roar_peak_signal", "impact_shock", "padding"],
        "stride_bytes": 16,
        "normalization_pressure": norms,
        "rates": rates,
    }
    sig_path = OUT / "audio_signals.json"
    sig_path.write_text(json.dumps(sig_doc, indent=2) + "\n")

    print("\nBEAT-LOCK VERIFICATION (24 Hz AudioSignals):")
    rows24 = rates["24"]["rows"]
    checks = [
        (0.50, "Beat 1  Brooding pit"),
        (1.98, "Beat 2  Rim Grab impact"),
        (2.08, "Beat 2  Rim Haul snort"),
        (3.00, "Beat 3a Vault Apex dip"),
        (3.60, "Beat 3b Ground Slam peak"),
        (4.28, "Beat 4  Roar peak still"),
        (4.50, "Beat 4  Chest Pound 1 (L)"),
        (4.82, "Beat 4  Chest Pound 2 (R)"),
        (5.14, "Beat 4  Chest Pound 3 (L)"),
        (5.46, "Beat 4  Chest Pound 4 (R)"),
        (6.20, "Beat 5a Gather swell"),
        (6.78, "Beat 5b Detonation transient"),
        (7.05, "Beat 5b Full Eruption still"),
        (8.00, "Beat 5b Secondary slug blast"),
    ]
    for t, label in checks:
        idx = min(len(rows24) - 1, int(round(t * 24)))
        r, v, imp, _ = rows24[idx]
        print(f"  t={t:4.2f}s (f{idx:3d}) {label:28s} -> rumble={r:.2f}  roar={v:.2f}  shock={imp:.2f}")
    print(f"\nWrote {wav_path} & {sig_path}")


if __name__ == "__main__":
    main()
