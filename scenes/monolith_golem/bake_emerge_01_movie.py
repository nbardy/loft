#!/usr/bin/env python3
"""
Full 205-frame (8.5s @ 24 fps) AAA Multi-Bounce HDR Movie Baker for Emerge 01 +
Locked Hewed Moai Obsidian Monolith + Pure Loft Satin Obsidian & Caldera + Live 3D FDTD AudioSignals,
muxed with emerge_01_master_8p5s.wav into H.264/AAC MP4.

Run under agent-build --gpu (resumes existing frames cleanly).
"""
from __future__ import annotations

import argparse
import json
import os
import subprocess
import time
from pathlib import Path
from PIL import Image, ImageDraw

from capture_composite import HERE, server

ROOT = Path("/Users/nicholasbardy/git/loft")
OUT = ROOT / "out/emerge_01_hero"
FRAMES_DIR = OUT / "movie_frames"
AUDIO_WAV = OUT / "emerge_01_master_8p5s.wav"
AUDIO_JSON = OUT / "audio_signals.json"


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--size", default="1280x720")
    ap.add_argument("--spp", type=int, default=16)
    ap.add_argument("--frames", type=int, default=205)
    ap.add_argument("--fps", type=int, default=24)
    ap.add_argument("--obsidian-finish", type=float, default=2.0)
    ap.add_argument("--clean", action="store_true", help="Remove existing cached movie_frames before baking")
    ap.add_argument("--out-mp4", default=str(OUT / "emerge_01_obsidian_moai_final.mp4"))
    args = ap.parse_args()

    FRAMES_DIR.mkdir(parents=True, exist_ok=True)
    if args.clean:
        for old in FRAMES_DIR.glob("frame_*.png"):
            old.unlink()
    sig = json.loads(AUDIO_JSON.read_text())
    rows24 = sig["rates"]["24"]["rows"]
    if len(rows24) < 205:
        rows24 = rows24 + [[0.0, 0.0, 0.0, 0.0]] * (205 - len(rows24))
    else:
        rows24 = rows24[:205]

    t0 = time.time()
    rendered = 0
    with server(HERE / "epic_movie.loft", FRAMES_DIR) as post:
        post("table", {"table": "AudioSignals", "replace": True, "rows": rows24})
        for idx in range(args.frames):
            fname = f"frame_{idx:04d}.png"
            fpath = FRAMES_DIR / fname
            if fpath.exists() and fpath.stat().st_size > 10_000:
                continue
            sim_t = idx / float(args.fps)
            reply = post(
                "render",
                {
                    "t": sim_t,
                    "size": args.size,
                    "out": fname,
                    "live": {
                        "audit_hdr": 0.0,
                        "path_count": float(args.spp),
                        "hero_readback": 0.0,
                        "sim_time": float(sim_t),
                        "shot_mode": 0.0,
                        "obsidian_finish": float(args.obsidian_finish),
                    },
                },
            )
            rendered += 1
            if idx % 10 == 0 or idx == args.frames - 1:
                gpu_ms = reply.get("metrics", {}).get("gpu_ms")
                print(f"[{idx+1:3d}/{args.frames}] t={sim_t:5.2f}s gpu_ms={gpu_ms} elapsed={time.time()-t0:.1f}s", flush=True)

    # Mux 24 fps H.264 MP4 with synced 48 kHz 3D FDTD stereo master
    mp4_path = Path(args.out_mp4)
    cmd = [
        "ffmpeg", "-y",
        "-framerate", str(args.fps),
        "-i", str(FRAMES_DIR / "frame_%04d.png"),
        "-i", str(AUDIO_WAV),
        "-c:v", "libx264", "-preset", "slow", "-crf", "16", "-pix_fmt", "yuv420p",
        "-c:a", "aac", "-b:a", "256k", "-ar", "48000",
        "-shortest", "-movflags", "+faststart",
        str(mp4_path),
    ]
    subprocess.run(cmd, check=True)

    # Build 12-frame final HDR filmstrip contact sheet
    picks = [14, 40, 49, 58, 72, 88, 103, 110, 125, 148, 167, 180]
    tw, th = 426, 240
    pad = 8
    sheet = Image.new("RGB", (pad * 5 + tw * 4, 44 + pad * 4 + th * 3), (9, 11, 15))
    d = ImageDraw.Draw(sheet)
    d.text((pad, 10), f"FINAL AAA HDR MOVIE FILMSTRIP ({args.size}, {args.spp} spp, {args.frames}f @ {args.fps}fps) - Emerge 01 + Locked Moai", fill=(252, 214, 152))
    for k, fi in enumerate(picks):
        fi = min(args.frames - 1, fi)
        im = Image.open(FRAMES_DIR / f"frame_{fi:04d}.png").convert("RGB").resize((tw, th), Image.Resampling.LANCZOS)
        c, r = k % 4, k // 4
        sheet.paste(im, (pad + c * (tw + pad), 44 + pad + r * (th + pad)))
    strip_path = OUT / "emerge_01_final_movie_12f.webp"
    sheet.save(strip_path, quality=92)
    print(f"FINAL MOVIE BAKED ({rendered} new frames) in {time.time()-t0:.1f}s -> {mp4_path} & {strip_path}", flush=True)


if __name__ == "__main__":
    main()
