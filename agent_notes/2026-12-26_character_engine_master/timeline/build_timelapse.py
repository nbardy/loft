#!/usr/bin/env python3
"""Build version-controlled Same-Head Milestone Evolution Strips & Animated WebP Timelapses.

Copies canonical milestone frames into timeline/frames/ (if not already present),
writes timeline/manifest.json, and generates:
  - timeline/evolution_human_strip.webp      (chronological Human head progression)
  - timeline/evolution_orc_strip.webp        (chronological Orc head progression)
  - timeline/evolution_master_sheet.webp     (2-row combined Human + Orc progression)
  - timeline/evolution_human_timelapse.webp  (animated WebP timelapse of the same Human head)
  - timeline/evolution_orc_timelapse.webp    (animated WebP timelapse of the same Orc head)
"""

from __future__ import annotations

import json
import shutil
import subprocess
from pathlib import Path
from PIL import Image, ImageDraw

ROOT = Path("/Users/nicholasbardy/git/loft")
TIMELINE_DIR = Path(__file__).resolve().parent
FRAMES_DIR = TIMELINE_DIR / "frames"
MANIFEST_PATH = TIMELINE_DIR / "manifest.json"

DEFAULT_MANIFEST = {
    "canonical_camera": {
        "human_portrait": {"yaw": -0.24, "pitch": 0.04, "aim_cm": [0.0, 28.5, 3.5], "half_h_cm": 16.8, "rig": "Rig 0 Studio Softbox"},
        "orc_portrait": {"yaw": 0.28, "pitch": 0.03, "aim_cm": [0.0, 28.6, 2.8], "half_h_cm": 17.8, "rig": "Rig 0 Studio Softbox"},
    },
    "human": [
        {
            "id": "m01",
            "date": "2026-12-25",
            "sprint": "S1 Wave 1 (exp06)",
            "title": "M01: WAVE 1 CLAY",
            "subtitle": "Raw 383-mode GNM geometry",
            "file": "frames/human_m01_wave1_clay.webp",
            "source": "out/gnm_frontier_12/exp06_loft_gpu/human_smile_clay.webp",
        },
        {
            "id": "m02",
            "date": "2026-12-25",
            "sprint": "S1 Wave 1 (exp06)",
            "title": "M02: WAVE 1 BEAUTY",
            "subtitle": "First live Metal GPU (249 FPS)",
            "file": "frames/human_m02_wave1_beauty.webp",
            "source": "out/gnm_frontier_12/exp06_loft_gpu/human_smile_beauty.webp",
        },
        {
            "id": "m03",
            "date": "2026-12-25",
            "sprint": "S2 Wave 2 (lane01)",
            "title": "M03: WAVE 2 SKIN",
            "subtitle": "7-UDIM zones + early pores",
            "file": "frames/human_m03_wave2_skin.webp",
            "source": "out/gnm_wave2/lane01_hero_gpu_skin/exp1c_human_smile.webp",
        },
        {
            "id": "m04",
            "date": "2026-12-25",
            "sprint": "S2 Wave 2 (lane03)",
            "title": "M04: WAVE 2 GROOM",
            "subtitle": "48k additive OIT (ghost skull)",
            "file": "frames/human_m04_wave2_groom.webp",
            "source": "out/gnm_wave2/lane03_gnm_groom/human_smile_groomed.webp",
        },
        {
            "id": "m05",
            "date": "2026-12-25",
            "sprint": "S3 AAA Face Sprint",
            "title": "M05: BIOSKIN ATLAS",
            "subtitle": "Flattened head atlas (5.16 ms)",
            "file": "frames/human_m05_aaa_face_bald.webp",
            "source": "out/aaa_face_sprint/renders/human_fair_studio.webp",
        },
        {
            "id": "m06",
            "date": "2026-12-26",
            "sprint": "S4 Unified Hero (Post-33 Opus Fixes)",
            "title": "M06: UNIFIED HERO",
            "subtitle": "Solid hair + softbox + 33 fixes",
            "file": "frames/human_m06_unified_post_opus.webp",
            "source": "out/aaa_hero_unified/renders/human_fair_groomed.webp",
        },
        {
            "id": "m07a",
            "date": "2026-12-26",
            "sprint": "S5 Astra xhigh (Lane A)",
            "title": "M07A: ASTRA H(u) HAIR",
            "subtitle": "Silky 0.07mm lashes/locks proto",
            "file": "frames/human_m07a_astra_hair_locks.webp",
            "source": "out/astra_frontier_sprint/lane_a_hair_locks/gpu_render_1024.webp",
        },
        {
            "id": "m07b",
            "date": "2026-12-26",
            "sprint": "S5 Astra xhigh (Lane C)",
            "title": "M07B: ASTRA WRINKLE+HEMO",
            "subtitle": "Exact arclength + blood (0.16ms)",
            "file": "frames/human_m07b_astra_wrinkles.webp",
            "source": "out/astra_frontier_sprint/lane_c_wrinkle_optics/gpu_render_1024.webp",
        },
    ],
    "orc": [
        {
            "id": "m01",
            "date": "2026-12-25",
            "sprint": "S1 Wave 1 (exp06)",
            "title": "M01: WAVE 1 CLAY",
            "subtitle": "Sculpted GNM Orc snarl",
            "file": "frames/orc_m01_wave1_clay.webp",
            "source": "out/gnm_frontier_12/exp06_loft_gpu/orc_snarl_clay.webp",
        },
        {
            "id": "m02",
            "date": "2026-12-25",
            "sprint": "S1 Wave 1 (exp06)",
            "title": "M02: WAVE 1 BEAUTY",
            "subtitle": "First Metal GPU Orc render",
            "file": "frames/orc_m02_wave1_beauty.webp",
            "source": "out/gnm_frontier_12/exp06_loft_gpu/orc_snarl_beauty.webp",
        },
        {
            "id": "m03",
            "date": "2026-12-25",
            "sprint": "S2 Wave 2 (lane01)",
            "title": "M03: WAVE 2 SKIN+SCAR",
            "subtitle": "Early hide + tusk stripes",
            "file": "frames/orc_m03_wave2_skin.webp",
            "source": "out/gnm_wave2/lane01_hero_gpu_skin/exp1c_orc_hero_portrait.webp",
        },
        {
            "id": "m04",
            "date": "2026-12-25",
            "sprint": "S2 Wave 2 (lane03)",
            "title": "M04: WAVE 2 GROOM",
            "subtitle": "48k strands (temple dot bug)",
            "file": "frames/orc_m04_wave2_groom.webp",
            "source": "out/gnm_wave2/lane03_gnm_groom/orc_snarl_groomed.webp",
        },
        {
            "id": "m05",
            "date": "2026-12-25",
            "sprint": "S3 AAA Face Sprint",
            "title": "M05: BIOSKIN ATLAS",
            "subtitle": "Flattened atlas + zero stripes",
            "file": "frames/orc_m05_aaa_face_bald.webp",
            "source": "out/aaa_face_sprint/renders/orc_hero_studio.webp",
        },
        {
            "id": "m06",
            "date": "2026-12-26",
            "sprint": "S4 Unified Hero (Post-33 Opus Fixes)",
            "title": "M06: UNIFIED HERO",
            "subtitle": "Pixel scar + braids + lane02",
            "file": "frames/orc_m06_unified_post_opus.webp",
            "source": "out/aaa_hero_unified/renders/orc_hero_groomed.webp",
        },
    ],
}


def get_git_head() -> str:
    try:
        return subprocess.check_output(["git", "rev-parse", "--short", "HEAD"], cwd=ROOT, text=True).strip()
    except Exception:
        return "unknown"


def sync_frames(manifest: dict) -> None:
    FRAMES_DIR.mkdir(parents=True, exist_ok=True)
    for key in ("human", "orc"):
        for item in manifest[key]:
            dst = TIMELINE_DIR / item["file"]
            if not dst.exists() and "source" in item:
                src = ROOT / item["source"]
                if not src.exists():
                    raise FileNotFoundError(f"Missing milestone source render: {src}")
                shutil.copy2(src, dst)


def make_labeled_tile(entry: dict, size: int) -> Image.Image:
    hdr = 42
    canvas = Image.new("RGB", (size, size + hdr), (16, 19, 26))
    im = Image.open(TIMELINE_DIR / entry["file"]).convert("RGB").resize((size, size), Image.Resampling.LANCZOS)
    canvas.paste(im, (0, hdr))
    draw = ImageDraw.Draw(canvas)
    draw.text((8, 6), entry["title"], fill=(238, 243, 252))
    draw.text((8, 22), entry["subtitle"], fill=(154, 170, 196))
    return canvas


def build_strip(entries: list[dict], out_path: Path, cols: int, tile: int = 384) -> None:
    rows = (len(entries) + cols - 1) // cols
    pad = 10
    hdr = 42
    W = cols * tile + (cols + 1) * pad
    H = rows * (tile + hdr) + (rows + 1) * pad
    sheet = Image.new("RGB", (W, H), (11, 13, 18))
    for idx, entry in enumerate(entries):
        r, c = divmod(idx, cols)
        x = pad + c * (tile + pad)
        y = pad + r * (tile + hdr + pad)
        sheet.paste(make_labeled_tile(entry, tile), (x, y))
    sheet.save(out_path, quality=92)


def build_master_sheet(human: list[dict], orc: list[dict], out_path: Path, tile: int = 300) -> None:
    # Show all primary full-head matched progression stages side-by-side in 2 clean rows (Human top, Orc bottom)
    h_row = [e for e in human if e["id"] not in ("m07a", "m07b")]
    o_row = list(orc)
    cols = max(len(h_row), len(o_row))
    pad = 10
    hdr = 42
    row_hdr = 26
    W = cols * tile + (cols + 1) * pad
    H = 2 * (row_hdr + tile + hdr) + 3 * pad
    sheet = Image.new("RGB", (W, H), (11, 13, 18))
    draw = ImageDraw.Draw(sheet)

    for row_idx, (row_title, entries) in enumerate([
        ("HUMAN HEAD EVOLUTION (SAME GNM IDENTITY: WAVE 1 CLAY -> M08 CONTINUUM + H(u) v2)", h_row),
        ("ORC HEAD EVOLUTION (SAME GNM IDENTITY: WAVE 1 CLAY -> M07 WETA CONTINUUM ORC)", o_row),
    ]):
        y0 = pad + row_idx * (row_hdr + tile + hdr + pad)
        draw.text((pad, y0 + 4), row_title, fill=(215, 226, 245))
        for c, entry in enumerate(entries):
            x = pad + c * (tile + pad)
            sheet.paste(make_labeled_tile(entry, tile), (x, y0 + row_hdr))

    sheet.save(out_path, quality=92)


def build_animated_webp(entries: list[dict], out_path: Path, size: int = 512) -> None:
    frames = [make_labeled_tile(e, size) for e in entries]
    durations = [1300] * (len(frames) - 1) + [2600]
    frames[0].save(
        out_path,
        save_all=True,
        append_images=frames[1:],
        duration=durations,
        loop=0,
        quality=90,
        method=4,
    )


def main() -> None:
    if MANIFEST_PATH.exists():
        manifest = json.loads(MANIFEST_PATH.read_text())
    else:
        manifest = DEFAULT_MANIFEST
        manifest["recorded_at_git_head"] = get_git_head()
        MANIFEST_PATH.write_text(json.dumps(manifest, indent=2) + "\n")

    sync_frames(manifest)
    build_strip(manifest["human"], TIMELINE_DIR / "evolution_human_strip.webp", cols=4, tile=384)
    build_strip(manifest["orc"], TIMELINE_DIR / "evolution_orc_strip.webp", cols=3, tile=384)
    build_master_sheet(manifest["human"], manifest["orc"], TIMELINE_DIR / "evolution_master_sheet.webp", tile=320)
    build_animated_webp(manifest["human"], TIMELINE_DIR / "evolution_human_timelapse.webp", size=512)
    build_animated_webp(manifest["orc"], TIMELINE_DIR / "evolution_orc_timelapse.webp", size=512)
    print(f"Built strips + animated WebP timelapses in {TIMELINE_DIR}")


if __name__ == "__main__":
    main()
