#!/usr/bin/env python3
"""
Render 6 AAA Multi-Bounce HDR Keyframe Stills (path_count=32, 4x SSAA) for
Emerge 01 + Locked Hewed Moai Obsidian Monolith + Pure Loft Satin Obsidian & Caldera,
driven live by our synced 8.5s 3D FDTD AudioSignals table!

Run under agent-build --gpu (never bypasses GPU lock).
"""
from __future__ import annotations

import json
import os
import shutil
import time
from pathlib import Path
from PIL import Image, ImageDraw

from capture_composite import HERE, server

ROOT = Path("/Users/nicholasbardy/git/loft")
OUT = ROOT / "out/emerge_01_hero"
OUT.mkdir(parents=True, exist_ok=True)
AUDIO_JSON = OUT / "audio_signals.json"

STILLS = [
    ("still_01_rest_lookdev", "1. Rest Look-Dev (v1.2 Tumbled/Fractured Volcanic Obsidian)", 0.00, 1.0, "1024x1024", 32, 0.0),
    ("still_02_beat2_rim_grab", "2. Beat 2 Rim Grab (2.05s - Rough Basalt Cliffs & Cracked Magma)", 2.05, 0.0, "1280x720", 32, 0.0),
    ("still_03_beat3a_vault_apex", "3. Beat 3a Vault Apex (3.00s - Airborne Over Cooling Lava Crust)", 3.00, 0.0, "1280x720", 32, 0.0),
    ("still_04_beat3b_ground_slam", "4. Beat 3b Ground Slam (3.66s - Carved Basalt Rifts & Magma Bounce)", 3.66, 0.0, "1280x720", 32, 0.0),
    ("still_05_beat4_moai_roar", "5. Beat 4 Obsidian Roar (4.28s - Blazing Eyes, Orbital Fissures & Furnace Jaw)", 4.28, 0.0, "1280x720", 32, 0.0),
    ("still_06_beat5_wizard_erupt", "6. Beat 5 Pyroclastic Eruption (7.05s - Open Amphitheater, Ash Plume & Bombs)", 7.05, 0.0, "1280x720", 32, 0.0),
]

VARIANT_COMPARE = [
    ("still_01_v12_fissures", "v1.2 Basalt-Obsidian Fissures (variant=2)", 2.0),
    ("still_01_v12_tumbled", "v1.2 Tumbled/Fractured (variant=0)", 0.0),
    ("still_01_v12_veil", "v1.2 Whisper Obsidian Veil (variant=1)", 1.0),
]


def main():
    t0 = time.time()
    sig = json.loads(AUDIO_JSON.read_text())
    rows120 = sig["rates"]["120"]["rows"] if "120" in sig.get("rates", {}) else sig["rates"]["24"]["rows"]
    # Pad/trim to exact 1024 capacity declared in epic_movie.loft (120 Hz AudioSignals)
    if len(rows120) < 1024:
        rows120 = rows120 + [[0.0, 0.0, 0.0, 0.0]] * (1024 - len(rows120))
    else:
        rows120 = rows120[:1024]

    records = []
    with server(HERE / "epic_movie.loft", OUT) as post:
        post("table", {"table": "AudioSignals", "replace": True, "rows": rows120})
        for sid, title, sim_t, shot_mode, dims, spp, obs_fin in STILLS:
            st0 = time.time()
            png_name = f"{sid}.png"
            reply = post(
                "render",
                {
                    "t": sim_t,
                    "size": dims,
                    "out": png_name,
                    "live": {
                        "audit_hdr": 0.0,
                        "path_count": float(spp),
                        "hero_readback": 0.0,
                        "sim_time": float(sim_t),
                        "shot_mode": float(shot_mode),
                        "obsidian_finish": float(obs_fin),
                    },
                },
            )
            im = Image.open(OUT / png_name).convert("RGB")
            webp_name = f"{sid}.webp"
            im.save(OUT / webp_name, quality=94)
            gpu_ms = reply.get("metrics", {}).get("gpu_ms")
            print(f"OK {sid} ({dims}, {spp} spp, fin={obs_fin}) gpu_ms={gpu_ms} wall={time.time() - st0:.1f}s", flush=True)
            records.append({
                "id": sid,
                "title": title,
                "sim_time": sim_t,
                "shot_mode": shot_mode,
                "size": dims,
                "spp": spp,
                "obsidian_finish": obs_fin,
                "gpu_ms": gpu_ms,
                "png": png_name,
                "webp": webp_name,
            })
        # Also render a 3-way Continuum v1.2 rest look-dev plate (Fissures vs Tumbled vs Veil)
        cmp_imgs = []
        for cid, clabel, cfin in VARIANT_COMPARE:
            png_name = f"{cid}.png"
            post(
                "render",
                {
                    "t": 0.0,
                    "size": "768x768",
                    "out": png_name,
                    "live": {
                        "audit_hdr": 0.0,
                        "path_count": 32.0,
                        "hero_readback": 0.0,
                        "sim_time": 0.0,
                        "shot_mode": 1.0,
                        "obsidian_finish": float(cfin),
                    },
                },
            )
            cmp_imgs.append((clabel, Image.open(OUT / png_name).convert("RGB")))
        cw, ch, cpad, chdr, ccap = 768, 768, 12, 42, 28
        csheet = Image.new("RGB", (cpad * 4 + cw * 3, chdr + cpad * 2 + ch + ccap), (9, 11, 15))
        cd = ImageDraw.Draw(csheet)
        cd.text((cpad, 12), "CONTINUUM OBSIDIAN v1.2 3-WAY LOOK-DEV (32 spp, 4-Softbox Studio, 66 Per-Rock Seeds)", fill=(252, 214, 152))
        for idx, (clabel, cim) in enumerate(cmp_imgs):
            cx = cpad + idx * (cw + cpad)
            cy = chdr + cpad
            csheet.paste(cim, (cx, cy))
            cd.rectangle([(cx, cy + ch), (cx + cw, cy + ch + ccap)], fill=(18, 22, 30))
            cd.text((cx + 8, cy + ch + 7), clabel, fill=(240, 244, 250))
        csheet.save(OUT / "emerge_01_v12_obsidian_3way.webp", quality=94)
        print("OK emerge_01_v12_obsidian_3way.webp", flush=True)

    # Assemble 2x3 AAA HDR Proof Contact Sheet
    tw, th = 640, 360
    pad = 12
    hdr = 48
    cap = 28
    sw = pad * 3 + tw * 2
    sh = hdr + pad * 4 + (th + cap) * 3
    sheet = Image.new("RGB", (sw, sh), (9, 11, 15))
    draw = ImageDraw.Draw(sheet)
    draw.text((pad, 10), "AAA MULTI-BOUNCE HDR KEYFRAME PROOF SHEET (32 spp, 4x SSAA) - Emerge 01 Obsidian Monolith", fill=(252, 214, 152))
    draw.text((pad, 28), "Genuine Continuum Obsidian v1.2 + OpenPBR VNDF + 3D Fractured Caldera & 40-Step Pyroclastic Plume + Locked 3D FDTD Audio", fill=(156, 170, 192))

    for idx, rec in enumerate(records):
        im = Image.open(OUT / rec["webp"]).convert("RGB")
        # Fit into 640x360 cleanly (letterbox square rest still smoothly on charcoal)
        tile = Image.new("RGB", (tw, th), (14, 16, 22))
        im_fit = im.copy()
        im_fit.thumbnail((tw, th), Image.Resampling.LANCZOS)
        ox = (tw - im_fit.width) // 2
        oy = (th - im_fit.height) // 2
        tile.paste(im_fit, (ox, oy))
        col = idx % 2
        row = idx // 2
        x = pad + col * (tw + pad)
        y = hdr + pad + row * (th + cap + pad)
        sheet.paste(tile, (x, y))
        draw.rectangle([(x, y + th), (x + tw, y + th + cap)], fill=(18, 22, 30))
        draw.text((x + 8, y + th + 7), rec["title"], fill=(240, 244, 250))

    sheet_path = OUT / "emerge_01_aaa_stills_6way.webp"
    sheet.save(sheet_path, quality=94)
    (OUT / "aaa_stills_manifest.json").write_text(
        json.dumps({"allocation": os.environ.get("LOFT_GPU_HOLDER", "agent-build"), "stills": records}, indent=2) + "\n"
    )
    print(f"ALL 6 AAA HDR STILLS DONE in {time.time() - t0:.1f}s -> {sheet_path}", flush=True)


if __name__ == "__main__":
    main()
