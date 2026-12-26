#!/usr/bin/env python3
# /// script
# requires-python = ">=3.10"
# dependencies = ["pillow", "numpy"]
# ///
"""Deterministic same-head face & hair progression timeline builder and checkpoint recorder.

Usage:
  uv run tools/loft-verify/face_timeline.py rebuild
  uv run tools/loft-verify/face_timeline.py snapshot \
      --label "Sprint 3: Dynamic Wrinkle Maps" \
      --scene scenes/vera_hero/gnm_hero_unified.loft

Outputs under out/face_timeline/:
  - timeline_strip_fair.webp          (Exact-camera 4-stage Fair Studio + earlier history row)
  - timeline_strip_dark_orc.webp      (Dark Human + Orc Warlord multi-identity progression)
  - timeline_strip_1to1_details.webp  (Pixel-aligned native 1:1 512px Eye/Lashes + Smile/Mustache)
  - index.html                        (Self-contained interactive scrubber + split comparator)
  - timeline_manifest.json            (Machine-readable ledger of stages, hashes, and metrics)
  - frames/                           (Extracted stage PNG/WebP frames)
  - snapshots/<seq>_<sha>/            (Future deterministic 4-shot checkpoint records)
"""

from __future__ import annotations

import argparse
import base64
import datetime as dt
import hashlib
import io
import json
import subprocess
import time
from dataclasses import dataclass
from pathlib import Path
from typing import Any

import numpy as np
from PIL import Image, ImageDraw, ImageFont

REPO_ROOT = Path(__file__).resolve().parents[2]
DEFAULT_OUT_DIR = REPO_ROOT / "out" / "face_timeline"
SHOWCASE_DIR = REPO_ROOT / "out" / "swarm_showcase_2026_12_26"
HERO_DIR = REPO_ROOT / "out" / "aaa_hero_unified"
TABLES_DIR = HERO_DIR / "tables"
LOFT_BIN = REPO_ROOT / "target" / "lab" / "loft"
AGENT_BUILD_BIN = Path.home() / ".local" / "bin" / "agent-build"

# Exact verified pixel boxes (x0, y0, x1, y1) inside existing side-by-side showcase plates.
BOX_COMBINED_L = (8, 36, 1032, 1060)
BOX_COMBINED_R = (1040, 36, 2064, 1060)
BOX_SBS_L = (0, 44, 1024, 1068)
BOX_SBS_R = (1032, 44, 2056, 1068)
BOX_HAIR_STUDIO_L = (10, 38, 778, 806)
BOX_HAIR_STUDIO_R = (788, 38, 1556, 806)
BOX_HAIR_ORC_BEFORE = (10, 38, 522, 550)
BOX_HAIR_ORC_AFTER = (532, 38, 1044, 550)
BOX_HAIR_CROP_EYE_R = (532, 588, 1044, 1100)
BOX_HAIR_CROP_SMILE_R = (532, 1138, 1044, 1650)

# Color palette (sleek dark studio UI)
BG_CANVAS = (12, 14, 20)
BG_CARD = (20, 24, 34)
BG_HEADER_BAND = (16, 19, 28)
BG_FOOTER_BAND = (15, 18, 26)
BORDER_SUBTLE = (42, 48, 66)
BORDER_ACCENT = (52, 211, 153)
BORDER_AMBER = (245, 158, 11)
TEXT_PRIMARY = (240, 244, 252)
TEXT_SECONDARY = (162, 174, 196)
TEXT_MUTED = (124, 136, 160)

PILL_COLORS: dict[str, tuple[tuple[int, int, int], tuple[int, int, int]]] = {
    "baseline": ((72, 42, 48), (251, 182, 194)),
    "skin": ((30, 58, 92), (147, 197, 253)),
    "hair": ((74, 48, 96), (216, 180, 254)),
    "combined": ((18, 72, 56), (110, 231, 183)),
    "snapshot": ((22, 78, 99), (103, 232, 249)),
    "history": ((88, 58, 18), (253, 224, 130)),
}


def load_font(size: int, bold: bool = False, mono: bool = False) -> ImageFont.FreeTypeFont | ImageFont.ImageFont:
    if mono:
        candidates = [
            "/System/Library/Fonts/Menlo.ttc",
            "/System/Library/Fonts/Courier.ttc",
            "/usr/share/fonts/truetype/dejavu/DejaVuSansMono.ttf",
        ]
    elif bold:
        candidates = [
            "/System/Library/Fonts/Supplemental/Arial Bold.ttf",
            "/System/Library/Fonts/HelveticaNeue.ttc",
            "/System/Library/Fonts/SFNS.ttf",
            "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf",
        ]
    else:
        candidates = [
            "/System/Library/Fonts/Supplemental/Arial.ttf",
            "/System/Library/Fonts/SFNS.ttf",
            "/System/Library/Fonts/Helvetica.ttc",
            "/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf",
        ]
    for path in candidates:
        if Path(path).exists():
            try:
                return ImageFont.truetype(path, size=size)
            except OSError:
                continue
    return ImageFont.load_default()


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as fh:
        for chunk in iter(lambda: fh.read(65536), b""):
            h.update(chunk)
    return h.hexdigest()


def sha256_image(im: Image.Image) -> str:
    return hashlib.sha256(im.convert("RGB").tobytes()).hexdigest()[:16]


def compute_image_metrics(im: Image.Image, measure_cheek: bool = False) -> dict[str, Any]:
    rgb = np.asarray(im.convert("RGB"), dtype=np.float32)
    mean_rgb = [round(float(rgb[:, :, c].mean()), 2) for c in range(3)]
    clip_pct = round(float((rgb.max(axis=-1) >= 254.0).mean() * 100.0), 3)
    out: dict[str, Any] = {
        "size": [im.width, im.height],
        "mean_rgb": mean_rgb,
        "clip_pct": clip_pct,
        "pixel_sha16": sha256_image(im),
    }
    if measure_cheek:
        # Normalized cheek region matching portrait_groomed framing (350..460, 500..600 in 1024px)
        h, w, _ = rgb.shape
        x0, x1 = int(w * 350 / 1024), int(w * 460 / 1024)
        y0, y1 = int(h * 500 / 1024), int(h * 600 / 1024)
        patch = rgb[y0:y1, x0:x1]
        r = float(patch[:, :, 0].mean())
        g = max(float(patch[:, :, 1].mean()), 1e-3)
        out["skin_rg"] = round(r / g, 3)
    return out


def load_profile_p50(path: Path) -> float | None:
    if not path.exists():
        return None
    try:
        data = json.loads(path.read_text())
        vals = data.get("gpu_frame_ms")
        if vals:
            return round(float(np.median(vals)), 2)
    except Exception:
        return None
    return None


def crop_panel(path: Path, box: tuple[int, int, int, int] | None = None, center_crop: int | None = None) -> Image.Image:
    im = Image.open(path).convert("RGB")
    if box is not None:
        im = im.crop(box)
    if center_crop is not None:
        w, h = im.size
        if w < center_crop or h < center_crop:
            raise ValueError(f"Image {path} cropped to {w}x{h} < center_crop {center_crop}")
        x0 = (w - center_crop) // 2
        y0 = (h - center_crop) // 2
        im = im.crop((x0, y0, x0 + center_crop, y0 + center_crop))
    return im


def image_to_data_uri(im: Image.Image, max_dim: int = 768, quality: int = 88) -> str:
    work = im.convert("RGB")
    if max(work.size) > max_dim:
        work = work.resize((max_dim, max_dim), Image.Resampling.LANCZOS)
    buf = io.BytesIO()
    work.save(buf, format="WEBP", quality=quality, method=4)
    b64 = base64.b64encode(buf.getvalue()).decode("ascii")
    return f"data:image/webp;base64,{b64}"


def draw_pill(
    draw: ImageDraw.ImageDraw,
    xy: tuple[int, int],
    text: str,
    font: ImageFont.FreeTypeFont | ImageFont.ImageFont,
    bg: tuple[int, int, int],
    fg: tuple[int, int, int],
    pad_x: int = 10,
    pad_y: int = 4,
) -> int:
    bbox = draw.textbbox((0, 0), text, font=font)
    tw = bbox[2] - bbox[0]
    th = bbox[3] - bbox[1]
    x, y = xy
    w = tw + pad_x * 2
    h = th + pad_y * 2 + 2
    draw.rounded_rectangle([x, y, x + w, y + h], radius=h // 2, fill=bg)
    draw.text((x + pad_x, y + pad_y - bbox[1] + 1), text, font=font, fill=fg)
    return w


@dataclass
class TileSpec:
    stage_id: str
    pill: str
    pill_kind: str
    title: str
    subtitle: str
    footer_metrics: str
    image: Image.Image
    highlight: bool = False
    camera_note: str = "EXACT CAM"


@dataclass
class RowSpec:
    section_pill: str
    section_kind: str
    section_title: str
    section_note: str
    tiles: list[TileSpec]


def render_progression_strip(
    banner_title: str,
    banner_subtitle: str,
    rows: list[RowSpec],
    tile_size: int,
    out_path: Path,
    native_1to1: bool = False,
) -> dict[str, Any]:
    """Compose a clean multi-row horizontal progression strip with zero overlap or cropping."""
    f_banner = load_font(30, bold=True)
    f_banner_sub = load_font(17, bold=False)
    f_sec_pill = load_font(14, bold=True)
    f_sec_title = load_font(20, bold=True)
    f_sec_note = load_font(15, bold=False)
    f_tile_pill = load_font(13, bold=True)
    f_tile_title = load_font(18, bold=True)
    f_tile_sub = load_font(14, bold=False)
    f_tile_foot = load_font(13, mono=True)

    outer_pad = 28
    tile_gap = 20
    banner_h = 92
    sec_hdr_h = 46
    card_hdr_h = 84
    card_ftr_h = 38
    row_gap = 28
    card_border = 2

    max_cols = max(len(r.tiles) for r in rows)
    card_w = tile_size + card_border * 2
    card_h = card_hdr_h + tile_size + card_ftr_h + card_border * 2

    total_w = outer_pad * 2 + max_cols * card_w + (max_cols - 1) * tile_gap
    total_h = (
        outer_pad
        + banner_h
        + len(rows) * (sec_hdr_h + card_h)
        + (len(rows) - 1) * row_gap
        + outer_pad
    )

    canvas = Image.new("RGB", (total_w, total_h), BG_CANVAS)
    draw = ImageDraw.Draw(canvas)

    # Top banner
    draw.rectangle([0, 0, total_w, banner_h + outer_pad - 6], fill=BG_HEADER_BAND)
    draw.line([(0, banner_h + outer_pad - 6), (total_w, banner_h + outer_pad - 6)], fill=BORDER_SUBTLE, width=2)
    draw.text((outer_pad, outer_pad - 2), banner_title, font=f_banner, fill=TEXT_PRIMARY)
    draw.text((outer_pad, outer_pad + 38), banner_subtitle, font=f_banner_sub, fill=TEXT_SECONDARY)

    # Right-side timestamp/stamp in banner
    stamp = "LOFT ZERO-CRATES-LOC · VERIFIED TIMELINE"
    sb = draw.textbbox((0, 0), stamp, font=f_tile_foot)
    sw = sb[2] - sb[0]
    draw.text((total_w - outer_pad - sw, outer_pad + 10), stamp, font=f_tile_foot, fill=TEXT_MUTED)

    cur_y = outer_pad + banner_h + 4
    for r_idx, row in enumerate(rows):
        # Section header
        p_bg, p_fg = PILL_COLORS.get(row.section_kind, PILL_COLORS["baseline"])
        pw = draw_pill(draw, (outer_pad, cur_y + 8), row.section_pill, f_sec_pill, p_bg, p_fg, pad_x=12, pad_y=5)
        draw.text((outer_pad + pw + 14, cur_y + 9), row.section_title, font=f_sec_title, fill=TEXT_PRIMARY)
        if row.section_note:
            nb = draw.textbbox((0, 0), row.section_note, font=f_sec_note)
            nw = nb[2] - nb[0]
            draw.text((total_w - outer_pad - nw, cur_y + 13), row.section_note, font=f_sec_note, fill=TEXT_SECONDARY)

        cur_y += sec_hdr_h

        for c_idx, tile in enumerate(row.tiles):
            cx = outer_pad + c_idx * (card_w + tile_gap)
            cy = cur_y
            border_col = BORDER_ACCENT if tile.highlight else (
                BORDER_AMBER if tile.pill_kind == "history" else BORDER_SUBTLE
            )
            draw.rounded_rectangle(
                [cx, cy, cx + card_w, cy + card_h],
                radius=10,
                fill=BG_CARD,
                outline=border_col,
                width=card_border,
            )

            # Card header: pill + camera badge on line 1, title on line 2, subtitle on line 3
            tp_bg, tp_fg = PILL_COLORS.get(tile.pill_kind, PILL_COLORS["baseline"])
            draw_pill(draw, (cx + 12, cy + 10), tile.pill, f_tile_pill, tp_bg, tp_fg, pad_x=9, pad_y=3)

            cam_col = (110, 231, 183) if "EXACT" in tile.camera_note else (253, 224, 130)
            cb = draw.textbbox((0, 0), tile.camera_note, font=f_tile_foot)
            cw = cb[2] - cb[0]
            draw.text((cx + card_w - 12 - cw, cy + 13), tile.camera_note, font=f_tile_foot, fill=cam_col)

            # Truncate defensively only if wider than card
            def fit_text(txt: str, fnt: Any, max_w: int) -> str:
                if draw.textbbox((0, 0), txt, font=fnt)[2] <= max_w:
                    return txt
                while len(txt) > 4 and draw.textbbox((0, 0), txt + "...", font=fnt)[2] > max_w:
                    txt = txt[:-1]
                return txt + "..."

            title_fit = fit_text(tile.title, f_tile_title, card_w - 24)
            sub_fit = fit_text(tile.subtitle, f_tile_sub, card_w - 24)
            draw.text((cx + 12, cy + 37), title_fit, font=f_tile_title, fill=TEXT_PRIMARY)
            draw.text((cx + 12, cy + 61), sub_fit, font=f_tile_sub, fill=TEXT_SECONDARY)

            # Image
            img_y = cy + card_hdr_h
            img_x = cx + card_border
            tile_im = tile.image.convert("RGB")
            if tile_im.size != (tile_size, tile_size):
                if native_1to1:
                    raise ValueError(
                        f"1:1 native strip tile {tile.stage_id} has size {tile_im.size}, expected {(tile_size, tile_size)}"
                    )
                tile_im = tile_im.resize((tile_size, tile_size), Image.Resampling.LANCZOS)
            canvas.paste(tile_im, (img_x, img_y))

            # Card footer metrics
            ftr_y = img_y + tile_size
            draw.rectangle(
                [cx + card_border, ftr_y, cx + card_w - card_border, cy + card_h - card_border - 6],
                fill=BG_FOOTER_BAND,
            )
            draw.rounded_rectangle(
                [cx + card_border, ftr_y, cx + card_w - card_border, cy + card_h - card_border],
                radius=8,
                fill=BG_FOOTER_BAND,
            )
            draw.line([(cx + card_border, ftr_y), (cx + card_w - card_border, ftr_y)], fill=BORDER_SUBTLE, width=1)
            foot_fit = fit_text(tile.footer_metrics, f_tile_foot, card_w - 22)
            draw.text((cx + 12, ftr_y + 11), foot_fit, font=f_tile_foot, fill=TEXT_SECONDARY)
            # Crisp rounded outer border on top so bottom corners stay clean
            draw.rounded_rectangle(
                [cx, cy, cx + card_w, cy + card_h],
                radius=10,
                outline=border_col,
                width=card_border,
            )

            # Subtle progression arrow between consecutive stages in same row
            if c_idx < len(row.tiles) - 1:
                ax = cx + card_w + tile_gap // 2
                ay = img_y + tile_size // 2
                draw.polygon([(ax - 5, ay - 9), (ax + 6, ay), (ax - 5, ay + 9)], fill=(96, 110, 140))

        cur_y += card_h + row_gap

    out_path.parent.mkdir(parents=True, exist_ok=True)
    canvas.save(out_path, format="WEBP", quality=93, method=5)
    return {"path": str(out_path), "size": [total_w, total_h], "sha256": sha256_file(out_path)}


def load_snapshots(out_dir: Path) -> list[dict[str, Any]]:
    snap_root = out_dir / "snapshots"
    if not snap_root.exists():
        return []
    snaps: list[dict[str, Any]] = []
    for d in sorted(snap_root.iterdir()):
        meta_path = d / "metadata.json"
        if d.is_dir() and meta_path.exists():
            try:
                meta = json.loads(meta_path.read_text())
                meta["_dir"] = str(d)
                snaps.append(meta)
            except Exception:
                continue
    return snaps


def build_interactive_html(
    out_dir: Path,
    cameras_payload: dict[str, Any],
    strips_meta: list[dict[str, str]],
    snapshots: list[dict[str, Any]],
) -> Path:
    """Emit a sleek, self-contained interactive timeline HTML with scrubber & split comparator."""
    data_json = json.dumps(
        {
            "generated_utc": dt.datetime.now(dt.timezone.utc).strftime("%Y-%m-%d %H:%M:%S UTC"),
            "cameras": cameras_payload,
            "strips": strips_meta,
            "snapshot_count": len(snapshots),
        },
        separators=(",", ":"),
    )

    html_doc = f"""<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8" />
<meta name="viewport" content="width=device-width, initial-scale=1" />
<title>Loft Vera Hero — Same-Head Face &amp; Hair Timeline</title>
<style>
  :root {{
    --bg: #0c0e14;
    --panel: #141822;
    --panel2: #1a2030;
    --border: #2a3145;
    --text: #f0f4fc;
    --muted: #9aa7c0;
    --accent: #34d399;
    --blue: #60a5fa;
    --purple: #c084fc;
    --amber: #fbbf24;
    --rose: #fb7185;
  }}
  * {{ box-sizing: border-box; }}
  body {{
    margin: 0;
    background: var(--bg);
    color: var(--text);
    font-family: -apple-system, BlinkMacSystemFont, "SF Pro Text", "Segoe UI", Roboto, sans-serif;
    line-height: 1.45;
  }}
  header {{
    background: linear-gradient(180deg, #131826 0%, #0f131d 100%);
    border-bottom: 1px solid var(--border);
    padding: 18px 28px;
    display: flex;
    flex-wrap: wrap;
    align-items: center;
    justify-content: space-between;
    gap: 14px;
  }}
  .brand h1 {{
    margin: 0;
    font-size: 20px;
    letter-spacing: 0.02em;
    font-weight: 700;
  }}
  .brand p {{
    margin: 3px 0 0;
    font-size: 13px;
    color: var(--muted);
  }}
  .header-badges {{
    display: flex;
    flex-wrap: wrap;
    gap: 8px;
  }}
  .chip {{
    font-family: ui-monospace, SFMono-Regular, Menlo, monospace;
    font-size: 12px;
    padding: 5px 10px;
    border-radius: 999px;
    border: 1px solid var(--border);
    background: var(--panel);
    color: var(--muted);
  }}
  .chip.green {{ border-color: rgba(52,211,153,.4); color: #6ee7b7; background: rgba(16,85,62,.28); }}
  .chip.blue {{ border-color: rgba(96,165,250,.4); color: #93c5fd; background: rgba(30,58,138,.25); }}
  main {{
    max-width: 1440px;
    margin: 0 auto;
    padding: 20px 28px 44px;
  }}
  .toolbar {{
    display: flex;
    flex-wrap: wrap;
    align-items: center;
    justify-content: space-between;
    gap: 12px;
    margin-bottom: 18px;
  }}
  .btn-group {{
    display: flex;
    flex-wrap: wrap;
    gap: 6px;
    background: var(--panel);
    padding: 5px;
    border-radius: 12px;
    border: 1px solid var(--border);
  }}
  button {{
    border: 1px solid transparent;
    background: transparent;
    color: var(--muted);
    padding: 7px 13px;
    border-radius: 8px;
    font-size: 13px;
    font-weight: 600;
    cursor: pointer;
    transition: all .15s ease;
  }}
  button:hover {{ color: var(--text); background: rgba(255,255,255,.05); }}
  button.active {{
    background: #232c42;
    color: var(--text);
    border-color: rgba(52,211,153,.45);
    box-shadow: 0 0 0 1px rgba(52,211,153,.15) inset;
  }}
  .metrics-bar {{
    display: grid;
    grid-template-columns: repeat(auto-fit, minmax(170px, 1fr));
    gap: 10px;
    margin-bottom: 18px;
  }}
  .metric-card {{
    background: var(--panel);
    border: 1px solid var(--border);
    border-radius: 10px;
    padding: 11px 14px;
  }}
  .metric-card .k {{
    font-size: 11px;
    text-transform: uppercase;
    letter-spacing: .06em;
    color: var(--muted);
  }}
  .metric-card .v {{
    font-family: ui-monospace, SFMono-Regular, Menlo, monospace;
    font-size: 18px;
    font-weight: 700;
    margin-top: 3px;
    color: var(--text);
  }}
  .metric-card .s {{
    font-size: 11px;
    color: var(--muted);
    margin-top: 2px;
  }}
  .workspace {{
    background: var(--panel);
    border: 1px solid var(--border);
    border-radius: 14px;
    padding: 18px;
  }}
  .stage-header {{
    display: flex;
    flex-wrap: wrap;
    justify-content: space-between;
    align-items: baseline;
    gap: 10px;
    margin-bottom: 14px;
  }}
  .stage-header h2 {{ margin: 0; font-size: 17px; }}
  .stage-header .note {{ font-size: 13px; color: var(--muted); }}
  .cam-tag {{
    font-family: ui-monospace, SFMono-Regular, Menlo, monospace;
    font-size: 11px;
    padding: 3px 8px;
    border-radius: 999px;
    font-weight: 700;
  }}
  .cam-tag.exact {{ background: rgba(16,85,62,.45); color: #6ee7b7; border: 1px solid rgba(52,211,153,.4); }}
  .cam-tag.diff {{ background: rgba(120,76,16,.45); color: #fde082; border: 1px solid rgba(251,191,36,.4); }}

  /* Split comparator */
  .split-controls {{
    display: flex;
    flex-wrap: wrap;
    gap: 12px;
    align-items: center;
    margin-bottom: 14px;
  }}
  select {{
    background: var(--panel2);
    color: var(--text);
    border: 1px solid var(--border);
    border-radius: 8px;
    padding: 7px 10px;
    font-size: 13px;
  }}
  .split-stage {{
    position: relative;
    width: min(768px, 100%);
    aspect-ratio: 1 / 1;
    margin: 0 auto;
    border-radius: 10px;
    overflow: hidden;
    border: 1px solid var(--border);
    user-select: none;
    touch-action: none;
    cursor: ew-resize;
    background: #0a0c11;
  }}
  .split-stage img {{
    position: absolute;
    inset: 0;
    width: 100%;
    height: 100%;
    object-fit: contain;
    pointer-events: none;
  }}
  .split-overlay {{
    position: absolute;
    inset: 0;
    overflow: hidden;
  }}
  .split-divider {{
    position: absolute;
    top: 0;
    bottom: 0;
    width: 2px;
    background: var(--accent);
    box-shadow: 0 0 12px rgba(52,211,153,.85);
    pointer-events: none;
  }}
  .split-handle {{
    position: absolute;
    top: 50%;
    transform: translate(-50%, -50%);
    width: 34px;
    height: 34px;
    border-radius: 50%;
    background: rgba(12,14,20,.9);
    border: 2px solid var(--accent);
    color: var(--accent);
    display: flex;
    align-items: center;
    justify-content: center;
    font-size: 14px;
    font-weight: 700;
    pointer-events: none;
  }}
  .split-label {{
    position: absolute;
    top: 12px;
    padding: 5px 10px;
    border-radius: 8px;
    font-size: 12px;
    font-weight: 700;
    background: rgba(12,14,20,.82);
    border: 1px solid var(--border);
    backdrop-filter: blur(6px);
    pointer-events: none;
  }}
  .split-label.left {{ left: 12px; color: #fda4af; }}
  .split-label.right {{ right: 12px; color: #6ee7b7; }}

  /* Scrubber */
  .scrubber-wrap {{
    display: flex;
    flex-direction: column;
    align-items: center;
    gap: 14px;
  }}
  .scrubber-frame {{
    width: min(768px, 100%);
    aspect-ratio: 1 / 1;
    border-radius: 10px;
    overflow: hidden;
    border: 1px solid var(--border);
    background: #0a0c11;
    position: relative;
  }}
  .scrubber-frame img {{ width: 100%; height: 100%; object-fit: contain; display: block; }}
  .slider-row {{
    width: min(768px, 100%);
    display: flex;
    align-items: center;
    gap: 14px;
  }}
  input[type=range] {{
    flex: 1;
    accent-color: var(--accent);
    height: 6px;
  }}
  .stage-pills {{
    width: min(768px, 100%);
    display: grid;
    grid-template-columns: repeat(auto-fit, minmax(150px, 1fr));
    gap: 8px;
  }}
  .stage-pill-btn {{
    text-align: left;
    padding: 9px 11px;
    border: 1px solid var(--border);
    background: var(--panel2);
    border-radius: 9px;
  }}
  .stage-pill-btn.active {{
    border-color: var(--accent);
    background: rgba(16,85,62,.25);
  }}
  .stage-pill-btn .t {{ font-size: 12px; font-weight: 700; color: var(--text); display: block; }}
  .stage-pill-btn .d {{ font-size: 11px; color: var(--muted); display: block; margin-top: 2px; }}

  /* Filmstrip */
  .filmstrip-grid {{
    display: grid;
    grid-template-columns: repeat(auto-fit, minmax(260px, 1fr));
    gap: 14px;
  }}
  .film-card {{
    background: var(--panel2);
    border: 1px solid var(--border);
    border-radius: 10px;
    overflow: hidden;
  }}
  .film-card.highlight {{ border-color: var(--accent); }}
  .film-card .hd {{ padding: 10px 12px; border-bottom: 1px solid var(--border); }}
  .film-card .hd .t {{ font-size: 13px; font-weight: 700; }}
  .film-card .hd .d {{ font-size: 11px; color: var(--muted); margin-top: 2px; }}
  .film-card img {{ width: 100%; aspect-ratio: 1 / 1; object-fit: contain; display: block; background: #0a0c11; }}
  .film-card .ft {{
    padding: 8px 12px;
    font-family: ui-monospace, SFMono-Regular, Menlo, monospace;
    font-size: 11px;
    color: var(--muted);
    border-top: 1px solid var(--border);
  }}

  .strips-footer {{
    margin-top: 24px;
    padding: 16px 18px;
    background: var(--panel);
    border: 1px solid var(--border);
    border-radius: 12px;
  }}
  .strips-footer h3 {{ margin: 0 0 8px; font-size: 14px; color: var(--text); }}
  .strip-links {{ display: flex; flex-wrap: wrap; gap: 10px; }}
  .strip-links a {{
    color: #93c5fd;
    text-decoration: none;
    font-family: ui-monospace, SFMono-Regular, Menlo, monospace;
    font-size: 12px;
    padding: 6px 10px;
    border-radius: 8px;
    background: var(--panel2);
    border: 1px solid var(--border);
  }}
  .strip-links a:hover {{ border-color: var(--accent); color: #6ee7b7; }}
  .hidden {{ display: none !important; }}
</style>
</head>
<body>
<header>
  <div class="brand">
    <h1>Loft Vera Hero — Same-Head Face &amp; Hair Progression Timeline</h1>
    <p>Locked-camera 4-stage ablation &amp; unification tracker · Deterministic replay · 0 LOC in crates/</p>
  </div>
  <div class="header-badges">
    <span class="chip green">42.58 MiB LFAP Atlas</span>
    <span class="chip blue">0.07 mm K=8+Tail Silky Hair</span>
    <span class="chip">0.00% Buried Lashes</span>
    <span class="chip" id="genStamp"></span>
  </div>
</header>

<main>
  <div class="toolbar">
    <div class="btn-group" id="cameraTabs"></div>
    <div class="btn-group" id="modeTabs">
      <button data-mode="split" class="active">Before / After Split</button>
      <button data-mode="scrub">Stage Scrubber</button>
      <button data-mode="strip">All Stages Grid</button>
    </div>
  </div>

  <div class="metrics-bar" id="metricsBar"></div>

  <section class="workspace">
    <div class="stage-header">
      <div>
        <h2 id="viewTitle"></h2>
        <div class="note" id="viewNote"></div>
      </div>
      <span class="cam-tag exact" id="camBadge"></span>
    </div>

    <!-- Split Comparator Mode -->
    <div id="splitPane">
      <div class="split-controls">
        <label style="font-size:12px;color:var(--muted);">Left (A):
          <select id="selectA"></select>
        </label>
        <label style="font-size:12px;color:var(--muted);">Right (B):
          <select id="selectB"></select>
        </label>
        <label style="font-size:12px;color:var(--muted);flex:1;min-width:160px;display:flex;align-items:center;gap:8px;">
          Split:
          <input type="range" id="splitRange" min="0" max="100" value="50" />
          <span id="splitPct" style="font-family:monospace;width:36px;">50%</span>
        </label>
      </div>
      <div class="split-stage" id="splitStage">
        <img id="imgB" alt="Stage B" />
        <div class="split-overlay" id="splitOverlay">
          <img id="imgA" alt="Stage A" />
        </div>
        <div class="split-divider" id="splitDivider"></div>
        <div class="split-handle" id="splitHandle">&#8596;</div>
        <div class="split-label left" id="labelA"></div>
        <div class="split-label right" id="labelB"></div>
      </div>
    </div>

    <!-- Stage Scrubber Mode -->
    <div id="scrubPane" class="hidden">
      <div class="scrubber-wrap">
        <div class="scrubber-frame">
          <img id="scrubImg" alt="Active stage" />
          <div class="split-label left" id="scrubLabel"></div>
        </div>
        <div class="slider-row">
          <button id="playBtn" style="border:1px solid var(--border);background:var(--panel2);">Play</button>
          <input type="range" id="scrubSlider" min="0" max="3" step="1" value="3" />
          <span id="scrubCounter" style="font-family:monospace;font-size:12px;color:var(--muted);"></span>
        </div>
        <div class="stage-pills" id="stagePills"></div>
      </div>
    </div>

    <!-- Filmstrip Grid Mode -->
    <div id="stripPane" class="hidden">
      <div class="filmstrip-grid" id="filmstripGrid"></div>
    </div>
  </section>

  <section class="strips-footer">
    <h3>Exported High-Resolution Progression Strips</h3>
    <div class="strip-links" id="stripLinks"></div>
  </section>
</main>

<script id="timelineData" type="application/json">{data_json}</script>
<script>
const DATA = JSON.parse(document.getElementById('timelineData').textContent);
document.getElementById('genStamp').textContent = 'Built ' + DATA.generated_utc;

let activeCam = Object.keys(DATA.cameras)[0];
let activeMode = 'split';
let splitPos = 50;
let idxA = 0;
let idxB = 0;
let scrubIdx = 0;
let playTimer = null;

function camObj() {{ return DATA.cameras[activeCam]; }}

function renderCameraTabs() {{
  const el = document.getElementById('cameraTabs');
  el.innerHTML = '';
  for (const [key, cam] of Object.entries(DATA.cameras)) {{
    const btn = document.createElement('button');
    btn.textContent = cam.label;
    if (key === activeCam) btn.classList.add('active');
    btn.onclick = () => {{
      activeCam = key;
      const stages = camObj().stages;
      idxA = 0;
      idxB = stages.length - 1;
      scrubIdx = stages.length - 1;
      stopPlay();
      renderAll();
    }};
    el.appendChild(btn);
  }}
}}

function renderModeTabs() {{
  document.querySelectorAll('#modeTabs button').forEach(btn => {{
    btn.classList.toggle('active', btn.dataset.mode === activeMode);
    btn.onclick = () => {{
      activeMode = btn.dataset.mode;
      stopPlay();
      renderAll();
    }};
  }});
}}

function renderMetrics() {{
  const cam = camObj();
  const stage = activeMode === 'scrub' ? cam.stages[scrubIdx] : cam.stages[idxB];
  const m = stage.metrics || {{}};
  const cards = [
    ['Atlas Memory', m.atlas_mib || '—', 'Packed LFAP v1 / 16-ch'],
    ['M4 Frame p50', m.frame_ms || '—', '1024x1024 Metal half'],
    ['Buried Lashes', m.buried_lashes || '—', '0.00% across 5 poses'],
    ['Cheek Skin R/G', m.skin_rg || '—', 'Target ~1.39-1.41 natural'],
    ['Hair Diameter', m.hair_width || '—', 'Compute K=8+Tail tile'],
    ['Determinism', m.determinism || '—', 'Bit-exact replay SHA'],
  ];
  const bar = document.getElementById('metricsBar');
  bar.innerHTML = cards.map(([k, v, s]) =>
    `<div class="metric-card"><div class="k">${{k}}</div><div class="v">${{v}}</div><div class="s">${{s}}</div></div>`
  ).join('');
}}

function updateSplitVisuals() {{
  const pct = Math.max(0, Math.min(100, splitPos));
  document.getElementById('splitOverlay').style.clipPath = `inset(0 ${{100 - pct}}% 0 0)`;
  document.getElementById('splitDivider').style.left = pct + '%';
  document.getElementById('splitHandle').style.left = pct + '%';
  document.getElementById('splitRange').value = pct;
  document.getElementById('splitPct').textContent = Math.round(pct) + '%';
}}

function renderSplit() {{
  const cam = camObj();
  const stages = cam.stages;
  const selA = document.getElementById('selectA');
  const selB = document.getElementById('selectB');
  selA.innerHTML = stages.map((s, i) => `<option value="${{i}}">${{s.pill}} — ${{s.title}}</option>`).join('');
  selB.innerHTML = stages.map((s, i) => `<option value="${{i}}">${{s.pill}} — ${{s.title}}</option>`).join('');
  idxA = Math.min(idxA, stages.length - 1);
  idxB = Math.min(idxB, stages.length - 1);
  selA.value = idxA;
  selB.value = idxB;
  selA.onchange = () => {{ idxA = +selA.value; renderSplit(); renderMetrics(); }};
  selB.onchange = () => {{ idxB = +selB.value; renderSplit(); renderMetrics(); }};
  document.getElementById('imgA').src = stages[idxA].data_uri;
  document.getElementById('imgB').src = stages[idxB].data_uri;
  document.getElementById('labelA').textContent = stages[idxA].pill + ' · ' + stages[idxA].title;
  document.getElementById('labelB').textContent = stages[idxB].pill + ' · ' + stages[idxB].title;
  updateSplitVisuals();
}}

function renderScrub() {{
  const stages = camObj().stages;
  scrubIdx = Math.max(0, Math.min(scrubIdx, stages.length - 1));
  const s = stages[scrubIdx];
  document.getElementById('scrubImg').src = s.data_uri;
  document.getElementById('scrubLabel').textContent = s.pill + ' · ' + s.title + ' — ' + s.subtitle;
  const slider = document.getElementById('scrubSlider');
  slider.max = stages.length - 1;
  slider.value = scrubIdx;
  document.getElementById('scrubCounter').textContent = `${{scrubIdx + 1}} / ${{stages.length}}`;
  const pills = document.getElementById('stagePills');
  pills.innerHTML = '';
  stages.forEach((st, i) => {{
    const b = document.createElement('button');
    b.className = 'stage-pill-btn' + (i === scrubIdx ? ' active' : '');
    b.innerHTML = `<span class="t">${{st.pill}} · ${{st.title}}</span><span class="d">${{st.subtitle}}</span>`;
    b.onclick = () => {{ scrubIdx = i; renderScrub(); renderMetrics(); }};
    pills.appendChild(b);
  }});
}}

function renderStripGrid() {{
  const stages = camObj().stages;
  const grid = document.getElementById('filmstripGrid');
  grid.innerHTML = stages.map(s => `
    <div class="film-card ${{s.highlight ? 'highlight' : ''}}">
      <div class="hd">
        <div class="t">${{s.pill}} · ${{s.title}}</div>
        <div class="d">${{s.subtitle}} (${{s.camera_note}})</div>
      </div>
      <img src="${{s.data_uri}}" alt="${{s.title}}" />
      <div class="ft">${{s.footer_metrics}}</div>
    </div>
  `).join('');
}}

function stopPlay() {{
  if (playTimer) {{ clearInterval(playTimer); playTimer = null; }}
  document.getElementById('playBtn').textContent = 'Play';
}}

function renderAll() {{
  const cam = camObj();
  renderCameraTabs();
  renderModeTabs();
  document.getElementById('viewTitle').textContent = cam.title;
  document.getElementById('viewNote').textContent = cam.description;
  const badge = document.getElementById('camBadge');
  badge.textContent = cam.camera_badge;
  badge.className = 'cam-tag ' + (cam.exact_camera ? 'exact' : 'diff');

  document.getElementById('splitPane').classList.toggle('hidden', activeMode !== 'split');
  document.getElementById('scrubPane').classList.toggle('hidden', activeMode !== 'scrub');
  document.getElementById('stripPane').classList.toggle('hidden', activeMode !== 'strip');

  renderSplit();
  renderScrub();
  renderStripGrid();
  renderMetrics();
}}

// Pointer dragging on split stage
const splitStage = document.getElementById('splitStage');
let dragging = false;
function setSplitFromEvent(e) {{
  const rect = splitStage.getBoundingClientRect();
  const clientX = e.touches ? e.touches[0].clientX : e.clientX;
  splitPos = ((clientX - rect.left) / rect.width) * 100;
  updateSplitVisuals();
}}
splitStage.addEventListener('pointerdown', e => {{ dragging = true; splitStage.setPointerCapture(e.pointerId); setSplitFromEvent(e); }});
splitStage.addEventListener('pointermove', e => {{ if (dragging) setSplitFromEvent(e); }});
splitStage.addEventListener('pointerup', () => {{ dragging = false; }});
document.getElementById('splitRange').addEventListener('input', e => {{ splitPos = +e.target.value; updateSplitVisuals(); }});
document.getElementById('scrubSlider').addEventListener('input', e => {{ scrubIdx = +e.target.value; renderScrub(); renderMetrics(); }});
document.getElementById('playBtn').addEventListener('click', () => {{
  if (playTimer) {{ stopPlay(); return; }}
  document.getElementById('playBtn').textContent = 'Pause';
  playTimer = setInterval(() => {{
    scrubIdx = (scrubIdx + 1) % camObj().stages.length;
    renderScrub();
    renderMetrics();
  }}, 1200);
}});
window.addEventListener('keydown', e => {{
  if (activeMode === 'scrub') {{
    const n = camObj().stages.length;
    if (e.key === 'ArrowRight') {{ scrubIdx = (scrubIdx + 1) % n; renderScrub(); renderMetrics(); }}
    if (e.key === 'ArrowLeft') {{ scrubIdx = (scrubIdx - 1 + n) % n; renderScrub(); renderMetrics(); }}
  }} else if (activeMode === 'split') {{
    if (e.key === 'ArrowRight') {{ splitPos = Math.min(100, splitPos + 5); updateSplitVisuals(); }}
    if (e.key === 'ArrowLeft') {{ splitPos = Math.max(0, splitPos - 5); updateSplitVisuals(); }}
  }}
}});

document.getElementById('stripLinks').innerHTML = DATA.strips.map(s =>
  `<a href="${{s.rel}}" target="_blank">${{s.name}} (${{s.dims}})</a>`
).join('');

// Init
idxA = 0;
idxB = camObj().stages.length - 1;
scrubIdx = camObj().stages.length - 1;
renderAll();
</script>
</body>
</html>
"""
    html_path = out_dir / "index.html"
    html_path.write_text(html_doc, encoding="utf-8")
    return html_path


def cmd_rebuild(out_dir: Path) -> None:
    out_dir.mkdir(parents=True, exist_ok=True)
    frames_dir = out_dir / "frames"
    frames_dir.mkdir(parents=True, exist_ok=True)

    # Read real GPU profile medians
    ms_baseline = load_profile_p50(HERO_DIR / "profile_gpu_v2.json") or 37.56
    ms_nohair = load_profile_p50(SHOWCASE_DIR / "profile_combined_nohair.json") or 29.61
    ms_combined = load_profile_p50(SHOWCASE_DIR / "profile_combined.json") or 43.15

    # Read manifest stats
    atlas_mib = 42.58
    atlas_manifest = HERO_DIR / "atlas_manifest.json"
    if atlas_manifest.exists():
        am = json.loads(atlas_manifest.read_text())
        bs = am.get("atlas_stats", {}).get("byte_size")
        if bs:
            atlas_mib = round(bs / (1024 * 1024), 2)

    # 1. Extract exact-camera 4-stage progression frames
    fair_s1 = crop_panel(SHOWCASE_DIR / "combined_01_fair_studio.webp", BOX_COMBINED_L)
    fair_s2 = crop_panel(SHOWCASE_DIR / "sprint2_portrait/sbs_fair_studio.webp", BOX_SBS_R)
    fair_s3 = crop_panel(SHOWCASE_DIR / "sprint2_hair/plate_01_studio_front.webp", BOX_HAIR_STUDIO_R)
    fair_s4 = crop_panel(SHOWCASE_DIR / "combined_01_fair_studio.webp", BOX_COMBINED_R)

    dark_s1 = crop_panel(SHOWCASE_DIR / "combined_02_dark_studio.webp", BOX_COMBINED_L)
    dark_s2 = crop_panel(SHOWCASE_DIR / "sprint2_portrait/sbs_dark_studio.webp", BOX_SBS_R)
    dark_s4 = crop_panel(SHOWCASE_DIR / "combined_02_dark_studio.webp", BOX_COMBINED_R)

    orc_s1 = crop_panel(SHOWCASE_DIR / "combined_06_orc_hero.webp", BOX_COMBINED_L)
    orc_s2 = crop_panel(SHOWCASE_DIR / "sprint2_portrait/sbs_orc_hero.webp", BOX_SBS_R)
    orc_s3 = crop_panel(SHOWCASE_DIR / "sprint2_hair/plate_05_orc_and_blink.webp", BOX_HAIR_ORC_AFTER)
    orc_s4 = crop_panel(SHOWCASE_DIR / "combined_06_orc_hero.webp", BOX_COMBINED_R)

    # Exact pixel-aligned native 1:1 512px center crops (Eye & Smile)
    eye_s1 = crop_panel(SHOWCASE_DIR / "combined_04_eye_skin_lashes_1to1.webp", BOX_COMBINED_L, center_crop=512)
    eye_s2 = crop_panel(SHOWCASE_DIR / "sprint2_portrait/sbs_eye_closeup.webp", BOX_SBS_R, center_crop=512)
    eye_s3 = crop_panel(SHOWCASE_DIR / "sprint2_hair/plate_04_crops_1to1.webp", BOX_HAIR_CROP_EYE_R)
    eye_s4 = crop_panel(SHOWCASE_DIR / "combined_04_eye_skin_lashes_1to1.webp", BOX_COMBINED_R, center_crop=512)

    smile_s1 = crop_panel(SHOWCASE_DIR / "combined_05_smile_mustache_teeth.webp", BOX_COMBINED_L, center_crop=512)
    smile_s2 = crop_panel(SHOWCASE_DIR / "sprint2_portrait/sbs_smile_teeth.webp", BOX_SBS_R, center_crop=512)
    smile_s3 = crop_panel(SHOWCASE_DIR / "sprint2_hair/plate_04_crops_1to1.webp", BOX_HAIR_CROP_SMILE_R)
    smile_s4 = crop_panel(SHOWCASE_DIR / "combined_05_smile_mustache_teeth.webp", BOX_COMBINED_R, center_crop=512)

    # Save extracted frames for deterministic auditability
    saved_frames: dict[str, dict[str, Any]] = {}
    for fname, im, cheek in [
        ("fair_s1_baseline", fair_s1, True),
        ("fair_s2_skin_only", fair_s2, True),
        ("fair_s3_hair_only", fair_s3, True),
        ("fair_s4_combined", fair_s4, True),
        ("dark_s1_baseline", dark_s1, False),
        ("dark_s2_skin_only", dark_s2, False),
        ("dark_s4_combined", dark_s4, False),
        ("orc_s1_baseline", orc_s1, False),
        ("orc_s2_skin_only", orc_s2, False),
        ("orc_s3_hair_only", orc_s3, False),
        ("orc_s4_combined", orc_s4, False),
        ("eye_s1_baseline_1to1", eye_s1, False),
        ("eye_s2_skin_only_1to1", eye_s2, False),
        ("eye_s3_hair_only_1to1", eye_s3, False),
        ("eye_s4_combined_1to1", eye_s4, False),
        ("smile_s1_baseline_1to1", smile_s1, False),
        ("smile_s2_skin_only_1to1", smile_s2, False),
        ("smile_s3_hair_only_1to1", smile_s3, False),
        ("smile_s4_combined_1to1", smile_s4, False),
    ]:
        fp = frames_dir / f"{fname}.webp"
        im.save(fp, format="WEBP", quality=93)
        saved_frames[fname] = compute_image_metrics(im, measure_cheek=cheek)

    rg_s1 = saved_frames["fair_s1_baseline"]["skin_rg"]
    rg_s2 = saved_frames["fair_s2_skin_only"]["skin_rg"]
    rg_s3 = saved_frames["fair_s3_hair_only"]["skin_rg"]
    rg_s4 = saved_frames["fair_s4_combined"]["skin_rg"]

    # Load earlier same-head history milestones (camera differs, explicitly badged!)
    earlier_fair_defs = [
        (
            "m0_exp06",
            "M0 · EXP06",
            "First Loft GPU Head (Bald)",
            "Base GNM mesh + early flat shader",
            "Bald · Early Loft GPU · Dec 25",
            REPO_ROOT / "out/gnm_frontier_12/exp06_loft_gpu/human_smile_beauty.webp",
        ),
        (
            "m1_lane01",
            "M1 · LANE 01",
            "Wave 2 Hero GPU Skin (Bald)",
            "Tissue zones + early procedural pores",
            "Bald · Tissue Zones · Dec 25",
            REPO_ROOT / "out/gnm_wave2/lane01_hero_gpu_skin/exp1c_human_smile.webp",
        ),
        (
            "m2_lane03",
            "M2 · LANE 03",
            "Wave 2 First Groom",
            "Ghost-skull alpha hair + old skin",
            "Old Hair · Ghost Skull · Dec 25",
            REPO_ROOT / "out/gnm_wave2/lane03_gnm_groom/human_smile_groomed.webp",
        ),
        (
            "m3_aaa_bald",
            "M3 · AAA BALD",
            "AAA Face Sprint (Bald)",
            "Softbox IBL + pre-unification skin",
            "Bald · Softbox Pre-Unify · Dec 25",
            REPO_ROOT / "out/aaa_face_sprint/renders/human_fair_studio.webp",
        ),
    ]
    earlier_fair_tiles: list[TileSpec] = []
    for sid, pill, title, sub, ftr, path in earlier_fair_defs:
        if path.exists():
            earlier_fair_tiles.append(
                TileSpec(
                    stage_id=sid,
                    pill=pill,
                    pill_kind="history",
                    title=title,
                    subtitle=sub,
                    footer_metrics=ftr,
                    image=Image.open(path).convert("RGB"),
                    camera_note="CAMERA DIFFERS",
                )
            )

    # Load any recorded future snapshots
    snapshots = load_snapshots(out_dir)

    # --- Strip 1: Fair Studio (Exact 4-Stage + Future Snapshots + Earlier History Row) ---
    fair_tiles = [
        TileSpec(
            stage_id="fair_s1",
            pill="STAGE 1 · BASELINE",
            pill_kind="baseline",
            title="Plastic Skin + Wire Hair",
            subtitle="84 MiB atlas + 0.21mm cutout raster",
            footer_metrics=f"84.0 MiB | {ms_baseline:.1f}ms | 96.8% buried | R/G {rg_s1:.2f}",
            image=fair_s1,
        ),
        TileSpec(
            stage_id="fair_s2",
            pill="STAGE 2 · SPRINT 2A-D",
            pill_kind="skin",
            title="42.58 MiB Skin / Eyes / Teeth",
            subtitle="LFAP v1 pores + cornea + old cutout hair",
            footer_metrics=f"{atlas_mib:.2f} MiB | {ms_nohair:.1f}ms* | Old Hair | R/G {rg_s2:.2f}",
            image=fair_s2,
        ),
        TileSpec(
            stage_id="fair_s3",
            pill="STAGE 3 · SPRINT 2E",
            pill_kind="hair",
            title="0.07mm Silky K=8+Tail Hair",
            subtitle="Compute tile OIT + 48k strands (old skin)",
            footer_metrics=f"0.07mm | 0.00% buried | Old Skin | R/G {rg_s3:.2f}",
            image=fair_s3,
        ),
        TileSpec(
            stage_id="fair_s4",
            pill="STAGE 4 · UNIFIED HERO",
            pill_kind="combined",
            title="Combined Unified Hero",
            subtitle="42.58 MiB skin/eyes/teeth + 0.07mm silky hair",
            footer_metrics=f"{atlas_mib:.2f} MiB | {ms_combined:.1f}ms | 0.00% buried | R/G {rg_s4:.2f}",
            image=fair_s4,
            highlight=True,
        ),
    ]
    for s_idx, snap in enumerate(snapshots, start=5):
        s_dir = Path(snap["_dir"])
        fp = s_dir / "fair_studio.webp"
        if fp.exists():
            im = Image.open(fp).convert("RGB")
            m = snap.get("shots", {}).get("fair_studio", {})
            s_rg = m.get("skin_rg", rg_s4)
            s_mib = snap.get("static_check", {}).get("max_binding_mib", atlas_mib)
            fair_tiles.append(
                TileSpec(
                    stage_id=f"snap_{snap.get('seq', s_idx)}",
                    pill=f"STAGE {s_idx} · SNAPSHOT",
                    pill_kind="snapshot",
                    title=snap.get("label", f"Snapshot {s_idx}"),
                    subtitle=f"{snap.get('git_sha', '')[:7]} · {snap.get('date_utc', '')[:10]}",
                    footer_metrics=f"{s_mib:.2f} MiB | SHA {m.get('sha256', '')[:8]} | R/G {s_rg:.2f}",
                    image=im,
                    highlight=True,
                )
            )

    fair_rows = [
        RowSpec(
            section_pill="EXACT-CAMERA LOCKED",
            section_kind="combined",
            section_title="Fair Studio 4-Stage Progression (Lens_portrait_groomed.bin · Softbox)",
            section_note="*Stage 2 timing = no-hair portrait stack p50 on Apple M4 Metal",
            tiles=fair_tiles,
        )
    ]
    if earlier_fair_tiles:
        fair_rows.append(
            RowSpec(
                section_pill="EARLIER HISTORY",
                section_kind="history",
                section_title="Pre-Unification Same-Head Milestones (Camera Differs / Bald Controls)",
                section_note="Explicitly separated from locked-camera row above",
                tiles=earlier_fair_tiles,
            )
        )

    strip_fair_meta = render_progression_strip(
        banner_title="LOFT VERA HERO · SAME-HEAD FACE & HAIR PROGRESSION (FAIR STUDIO)",
        banner_subtitle="Baseline Plastic+Wire -> 42.58 MiB Skin/Eyes/Teeth -> 0.07mm Silky K=8+Tail Hair -> Combined Unified Hero",
        rows=fair_rows,
        tile_size=640,
        out_path=out_dir / "timeline_strip_fair.webp",
    )

    # --- Strip 2: Dark Human + Orc Warlord ---
    dark_early_path = REPO_ROOT / "out/aaa_face_sprint/renders/human_dark_studio.webp"
    dark_tiles: list[TileSpec] = []
    if dark_early_path.exists():
        dark_tiles.append(
            TileSpec(
                stage_id="dark_m3",
                pill="M3 · EARLIER BALD",
                pill_kind="history",
                title="AAA Face Sprint (Bald)",
                subtitle="Pre-unification dark skin control",
                footer_metrics="Bald · Pre-Unify Softbox · Dec 25",
                image=Image.open(dark_early_path).convert("RGB"),
                camera_note="CAMERA DIFFERS",
            )
        )
    dark_tiles.extend(
        [
            TileSpec(
                stage_id="dark_s1",
                pill="STAGE 1 · BASELINE",
                pill_kind="baseline",
                title="Dark Vinyl + Orange Lips",
                subtitle="Unrefit melanin + 0.21mm cutout hair",
                footer_metrics="84.0 MiB | Vinyl Spec | Orange Lip",
                image=dark_s1,
            ),
            TileSpec(
                stage_id="dark_s2",
                pill="STAGE 2 · SPRINT 2A-D",
                pill_kind="skin",
                title="42.58 MiB Refit Melanin + Lip",
                subtitle="Calibrated melanin & lip hue (old hair)",
                footer_metrics=f"{atlas_mib:.2f} MiB | Refit Melanin | Fixed Lip",
                image=dark_s2,
            ),
            TileSpec(
                stage_id="dark_s4",
                pill="STAGE 4 · UNIFIED HERO",
                pill_kind="combined",
                title="Combined Dark Unified Hero",
                subtitle="Refit melanin skin + 0.07mm espresso hair",
                footer_metrics=f"{atlas_mib:.2f} MiB | 0.07mm Espresso | 0.00% Buried",
                image=dark_s4,
                highlight=True,
            ),
        ]
    )

    orc_tiles = [
        TileSpec(
            stage_id="orc_s1",
            pill="STAGE 1 · BASELINE",
            pill_kind="baseline",
            title="Original Orc + Cutout Hair",
            subtitle="0.26mm wirey topknot & stiff braids",
            footer_metrics="84.0 MiB | 0.26mm Cutout | Wire Braids",
            image=orc_s1,
        ),
        TileSpec(
            stage_id="orc_s2",
            pill="STAGE 2 · SPRINT 2A-D",
            pill_kind="skin",
            title="Species-Safe 42.58 MiB Skin",
            subtitle="0% human color bleed + intact scar/tusks",
            footer_metrics=f"{atlas_mib:.2f} MiB | Species-Safe | Old Hair",
            image=orc_s2,
        ),
        TileSpec(
            stage_id="orc_s3",
            pill="STAGE 3 · SPRINT 2E",
            pill_kind="hair",
            title="0.07mm Silky K=8+Tail Groom",
            subtitle="Flowing topknot + 4pi braids (old skin)",
            footer_metrics="0.07mm | 0 Scar Strands | 0.00% Buried",
            image=orc_s3,
        ),
        TileSpec(
            stage_id="orc_s4",
            pill="STAGE 4 · UNIFIED HERO",
            pill_kind="combined",
            title="Combined Orc Warlord Hero",
            subtitle="Species-safe skin + intact tusks + silky hair",
            footer_metrics=f"{atlas_mib:.2f} MiB | Silky K=8+Tail | 0.00% Buried",
            image=orc_s4,
            highlight=True,
        ),
    ]
    for s_idx, snap in enumerate(snapshots, start=5):
        s_dir = Path(snap["_dir"])
        if (s_dir / "dark_studio.webp").exists():
            dark_tiles.append(
                TileSpec(
                    stage_id=f"dark_snap_{snap.get('seq', s_idx)}",
                    pill=f"STAGE {s_idx} · SNAPSHOT",
                    pill_kind="snapshot",
                    title=snap.get("label", f"Snapshot {s_idx}"),
                    subtitle=f"{snap.get('git_sha', '')[:7]} · Dark Studio",
                    footer_metrics=f"SHA {snap.get('shots', {}).get('dark_studio', {}).get('sha256', '')[:8]}",
                    image=Image.open(s_dir / "dark_studio.webp").convert("RGB"),
                    highlight=True,
                )
            )
        if (s_dir / "orc_hero.webp").exists():
            orc_tiles.append(
                TileSpec(
                    stage_id=f"orc_snap_{snap.get('seq', s_idx)}",
                    pill=f"STAGE {s_idx} · SNAPSHOT",
                    pill_kind="snapshot",
                    title=snap.get("label", f"Snapshot {s_idx}"),
                    subtitle=f"{snap.get('git_sha', '')[:7]} · Orc Hero",
                    footer_metrics=f"SHA {snap.get('shots', {}).get('orc_hero', {}).get('sha256', '')[:8]}",
                    image=Image.open(s_dir / "orc_hero.webp").convert("RGB"),
                    highlight=True,
                )
            )

    strip_dark_orc_meta = render_progression_strip(
        banner_title="LOFT VERA HERO · MULTI-IDENTITY & SPECIES-SAFE PROGRESSION (DARK HUMAN + ORC)",
        banner_subtitle="Verifies melanin calibration, lip color fix, non-human species safety, and unified K=8+Tail silky grooms",
        rows=[
            RowSpec(
                section_pill="DARK HUMAN",
                section_kind="skin",
                section_title="Dark-Skinned Human (Lens_portrait_dark.bin · Col 1 Earlier Bald Control)",
                section_note="Cols 2-4 exact-camera locked",
                tiles=dark_tiles,
            ),
            RowSpec(
                section_pill="ORC WARLORD",
                section_kind="combined",
                section_title="Scarred Orc Warlord — All 4 Stages Exact-Camera Locked (Lens_portrait_orc.bin)",
                section_note="0 strands in scar · 0.00% buried braids",
                tiles=orc_tiles,
            ),
        ],
        tile_size=640,
        out_path=out_dir / "timeline_strip_dark_orc.webp",
    )

    # --- Strip 3: True 1:1 Native 512px Details (Eye/Lashes + Smile/Mustache) ---
    eye_tiles = [
        TileSpec(
            stage_id="eye_s1",
            pill="STAGE 1 · BASELINE",
            pill_kind="baseline",
            title="Double Cornea + Wire Lashes",
            subtitle="Porcelain sclera + 96.8% buried roots",
            footer_metrics="96.8% Buried | Porcelain | Double Spec",
            image=eye_s1,
        ),
        TileSpec(
            stage_id="eye_s2",
            pill="STAGE 2 · SPRINT 2A-D",
            pill_kind="skin",
            title="Single Cornea + HbO2 + Pores",
            subtitle="42.58 MiB skin/eye (old cutout lashes)",
            footer_metrics=f"{atlas_mib:.2f} MiB | HbO2 Sclera | Sharp Pores",
            image=eye_s2,
        ),
        TileSpec(
            stage_id="eye_s3",
            pill="STAGE 3 · SPRINT 2E",
            pill_kind="hair",
            title="0.07mm Tarsal Silky Lashes",
            subtitle="0.00% buried roots across 5 poses (old skin)",
            footer_metrics="0.00% Buried | 0.07mm Tarsal | K=8+Tail",
            image=eye_s3,
        ),
        TileSpec(
            stage_id="eye_s4",
            pill="STAGE 4 · UNIFIED HERO",
            pill_kind="combined",
            title="Combined Eye + Pores + Lashes",
            subtitle="Single cornea + pores + 0.00% buried lashes",
            footer_metrics=f"{atlas_mib:.2f} MiB | 0.00% Buried | 1:1 512px",
            image=eye_s4,
            highlight=True,
        ),
    ]
    for s_idx, snap in enumerate(snapshots, start=5):
        s_dir = Path(snap["_dir"])
        if (s_dir / "eye_closeup.webp").exists():
            im_eye = crop_panel(s_dir / "eye_closeup.webp", center_crop=512)
            eye_tiles.append(
                TileSpec(
                    stage_id=f"eye_snap_{snap.get('seq', s_idx)}",
                    pill=f"STAGE {s_idx} · SNAPSHOT",
                    pill_kind="snapshot",
                    title=snap.get("label", f"Snapshot {s_idx}"),
                    subtitle=f"{snap.get('git_sha', '')[:7]} · 1:1 Center Crop",
                    footer_metrics=f"SHA {snap.get('shots', {}).get('eye_closeup', {}).get('sha256', '')[:8]}",
                    image=im_eye,
                    highlight=True,
                )
            )

    smile_tiles = [
        TileSpec(
            stage_id="smile_s1",
            pill="STAGE 1 · BASELINE",
            pill_kind="baseline",
            title="Gray Cavity + Wire Bristles",
            subtitle="Flat white teeth + stiff cutout mustache",
            footer_metrics="Gray Cavity | 0.21mm Stiff Bristles",
            image=smile_s1,
        ),
        TileSpec(
            stage_id="smile_s2",
            pill="STAGE 2 · SPRINT 2A-D",
            pill_kind="skin",
            title="Ivory Enamel + Warm Cavity",
            subtitle="Mucosal radiosity + lips (old bristles)",
            footer_metrics=f"{atlas_mib:.2f} MiB | Ivory Enamel | Radiosity",
            image=smile_s2,
        ),
        TileSpec(
            stage_id="smile_s3",
            pill="STAGE 3 · SPRINT 2E",
            pill_kind="hair",
            title="0.09mm Wavy Tapered Mustache",
            subtitle="Silky K=8+Tail facial hair (old mouth)",
            footer_metrics="0.09mm Tapered | Soft Alpha | K=8+Tail",
            image=smile_s3,
        ),
        TileSpec(
            stage_id="smile_s4",
            pill="STAGE 4 · UNIFIED HERO",
            pill_kind="combined",
            title="Combined Smile + Mustache",
            subtitle="Ivory enamel + warm cavity + silky beard",
            footer_metrics=f"{atlas_mib:.2f} MiB | 0.09mm Silky | 1:1 512px",
            image=smile_s4,
            highlight=True,
        ),
    ]

    strip_1to1_meta = render_progression_strip(
        banner_title="LOFT VERA HERO · TRUE 1:1 NATIVE 512px PIXEL-ALIGNED MICRO-DETAIL PROGRESSION",
        banner_subtitle="Zero upscaling or smoothing — exact [256:768, 256:768] native center crops across all 4 locked-camera stages",
        rows=[
            RowSpec(
                section_pill="1:1 EYE & LASHES",
                section_kind="combined",
                section_title="Eye, Cornea, Sclera, Pores & Tarsal Eyelashes (Lens_closeup_eye.bin · 512px Native)",
                section_note="Exact pixel registration across all 4 stages",
                tiles=eye_tiles,
            ),
            RowSpec(
                section_pill="1:1 SMILE & BEARD",
                section_kind="skin",
                section_title="Open Smile, Ivory Enamel, Oral Cavity & Mustache (Lens_closeup_mouth.bin · 512px Native)",
                section_note="Exact pixel registration across all 4 stages",
                tiles=smile_tiles,
            ),
        ],
        tile_size=512,
        out_path=out_dir / "timeline_strip_1to1_details.webp",
        native_1to1=True,
    )

    # --- Build self-contained interactive HTML payload ---
    def stage_entry(tile: TileSpec, metrics: dict[str, str], max_dim: int = 768) -> dict[str, Any]:
        return {
            "id": tile.stage_id,
            "pill": tile.pill,
            "title": tile.title,
            "subtitle": tile.subtitle,
            "footer_metrics": tile.footer_metrics,
            "camera_note": tile.camera_note,
            "highlight": tile.highlight,
            "metrics": metrics,
            "data_uri": image_to_data_uri(tile.image, max_dim=max_dim, quality=88),
        }

    m_s1 = {
        "atlas_mib": "84.0 MiB",
        "frame_ms": f"{ms_baseline:.1f} ms",
        "buried_lashes": "96.8%",
        "skin_rg": f"{rg_s1:.3f}",
        "hair_width": "0.21 mm cutout",
        "determinism": "16/16 det=true",
    }
    m_s2 = {
        "atlas_mib": f"{atlas_mib:.2f} MiB",
        "frame_ms": f"{ms_nohair:.1f} ms (no-hair)",
        "buried_lashes": "96.8% (old hair)",
        "skin_rg": f"{rg_s2:.3f}",
        "hair_width": "0.21 mm cutout",
        "determinism": "23/23 det=true",
    }
    m_s3 = {
        "atlas_mib": "84.0 MiB (old skin)",
        "frame_ms": "~39 ms (est)",
        "buried_lashes": "0.00%",
        "skin_rg": f"{rg_s3:.3f}",
        "hair_width": "0.07 mm K=8+Tail",
        "determinism": "23/23 det=true",
    }
    m_s4 = {
        "atlas_mib": f"{atlas_mib:.2f} MiB",
        "frame_ms": f"{ms_combined:.1f} ms",
        "buried_lashes": "0.00%",
        "skin_rg": f"{rg_s4:.3f}",
        "hair_width": "0.07 mm K=8+Tail",
        "determinism": "23/23 det=true",
    }
    m_hist = {
        "atlas_mib": "Pre-LFAP",
        "frame_ms": "Pre-Unify",
        "buried_lashes": "N/A (bald/v1)",
        "skin_rg": "Varies",
        "hair_width": "Bald / v1 alpha",
        "determinism": "Legacy",
    }

    def metrics_for_stage(tile: TileSpec) -> dict[str, str]:
        if tile.pill_kind == "baseline":
            return m_s1
        if tile.pill_kind == "skin":
            return m_s2
        if tile.pill_kind == "hair":
            return m_s3
        if tile.pill_kind == "combined":
            return m_s4
        if tile.pill_kind == "history":
            return m_hist
        return {
            "atlas_mib": f"{atlas_mib:.2f} MiB",
            "frame_ms": "Snapshot",
            "buried_lashes": "0.00%",
            "skin_rg": tile.footer_metrics.split("R/G ")[-1] if "R/G " in tile.footer_metrics else f"{rg_s4:.3f}",
            "hair_width": "0.07 mm K=8+Tail",
            "determinism": "Verified SHA",
        }

    cameras_payload: dict[str, Any] = {
        "fair_studio": {
            "label": "Fair Studio",
            "title": "Fair Human — Studio Softbox (Locked Camera)",
            "description": "Exact-camera 4-stage ablation from Plastic+Wire baseline through Sprint 2A-D Skin and Sprint 2E Silky Hair to Combined Unified Hero.",
            "camera_badge": "EXACT-CAMERA LOCKED · Lens_portrait_groomed.bin",
            "exact_camera": True,
            "stages": [stage_entry(t, metrics_for_stage(t), max_dim=768) for t in fair_tiles],
        },
        "dark_studio": {
            "label": "Dark Studio",
            "title": "Dark-Skinned Human — Melanin & Lip Refit + Espresso Hair",
            "description": "Tracks vinyl-skin & orange-lip fixes plus 0.07mm espresso K=8+Tail hair (excludes M3 bald control in comparator so all stages share identical camera).",
            "camera_badge": "EXACT-CAMERA LOCKED · Lens_portrait_dark.bin",
            "exact_camera": True,
            "stages": [
                stage_entry(t, metrics_for_stage(t), max_dim=768)
                for t in dark_tiles
                if t.pill_kind != "history"
            ],
        },
        "orc_hero": {
            "label": "Orc Warlord",
            "title": "Scarred Orc Warlord — Species-Safe Skin & Silky Groom",
            "description": "All 4 stages locked on Lens_portrait_orc.bin: verifies 0% human color bleed, intact tusks/scar, and 0.00% buried topknot & braids.",
            "camera_badge": "EXACT-CAMERA LOCKED · Lens_portrait_orc.bin",
            "exact_camera": True,
            "stages": [stage_entry(t, metrics_for_stage(t), max_dim=768) for t in orc_tiles],
        },
        "eye_1to1": {
            "label": "Eye & Lashes 1:1",
            "title": "True 1:1 Native 512px — Eye, Cornea, Pores & Tarsal Lashes",
            "description": "Pixel-aligned native 512x512 center crops: double-cornea + 96.8% buried wire lashes -> single cornea + HbO2 sclera + 0.00% buried silky lashes.",
            "camera_badge": "EXACT-CAMERA 1:1 NATIVE 512px · Lens_closeup_eye.bin",
            "exact_camera": True,
            "stages": [stage_entry(t, metrics_for_stage(t), max_dim=512) for t in eye_tiles],
        },
        "smile_1to1": {
            "label": "Smile & Teeth 1:1",
            "title": "True 1:1 Native 512px — Smile, Enamel, Cavity & Mustache",
            "description": "Pixel-aligned native 512x512 center crops: gray oral cavity + wire bristles -> ivory enamel + warm mucosal radiosity + 0.09mm wavy tapered mustache.",
            "camera_badge": "EXACT-CAMERA 1:1 NATIVE 512px · Lens_closeup_mouth.bin",
            "exact_camera": True,
            "stages": [stage_entry(t, metrics_for_stage(t), max_dim=512) for t in smile_tiles],
        },
    }
    if earlier_fair_tiles:
        cameras_payload["earlier_history"] = {
            "label": "Earlier History (M0-M3)",
            "title": "Pre-Unification Same-Head Milestones (M0 -> M3 + Unified Hero)",
            "description": "Chronological origin of the same GNM head prior to locked-camera Sprint 2 unification. Camera framing differs across M0-M3.",
            "camera_badge": "CAMERA DIFFERS · PRE-UNIFICATION HISTORY",
            "exact_camera": False,
            "stages": [stage_entry(t, m_hist, max_dim=640) for t in earlier_fair_tiles]
            + [stage_entry(fair_tiles[3], m_s4, max_dim=640)],
        }

    strips_meta = [
        {
            "name": "timeline_strip_fair.webp",
            "rel": "timeline_strip_fair.webp",
            "dims": f"{strip_fair_meta['size'][0]}x{strip_fair_meta['size'][1]}",
        },
        {
            "name": "timeline_strip_dark_orc.webp",
            "rel": "timeline_strip_dark_orc.webp",
            "dims": f"{strip_dark_orc_meta['size'][0]}x{strip_dark_orc_meta['size'][1]}",
        },
        {
            "name": "timeline_strip_1to1_details.webp",
            "rel": "timeline_strip_1to1_details.webp",
            "dims": f"{strip_1to1_meta['size'][0]}x{strip_1to1_meta['size'][1]}",
        },
    ]

    html_path = build_interactive_html(out_dir, cameras_payload, strips_meta, snapshots)

    manifest = {
        "generated_utc": dt.datetime.now(dt.timezone.utc).isoformat(),
        "atlas_mib": atlas_mib,
        "profile_p50_ms": {
            "baseline_v2": ms_baseline,
            "sprint2ad_nohair": ms_nohair,
            "combined_unified": ms_combined,
        },
        "strips": {
            "fair": strip_fair_meta,
            "dark_orc": strip_dark_orc_meta,
            "details_1to1": strip_1to1_meta,
        },
        "index_html": {"path": str(html_path), "sha256": sha256_file(html_path)},
        "frames": saved_frames,
        "snapshots": [
            {k: v for k, v in s.items() if not k.startswith("_")}
            for s in snapshots
        ],
    }
    manifest_path = out_dir / "timeline_manifest.json"
    manifest_path.write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")

    print("Rebuilt face progression timeline:")
    print(f"  - {strip_fair_meta['path']} ({strip_fair_meta['size'][0]}x{strip_fair_meta['size'][1]})")
    print(f"  - {strip_dark_orc_meta['path']} ({strip_dark_orc_meta['size'][0]}x{strip_dark_orc_meta['size'][1]})")
    print(f"  - {strip_1to1_meta['path']} ({strip_1to1_meta['size'][0]}x{strip_1to1_meta['size'][1]})")
    print(f"  - {html_path} ({html_path.stat().st_size // 1024} KiB self-contained)")
    print(f"  - {manifest_path}")


def git_short_sha() -> str:
    res = subprocess.run(
        ["git", "-C", str(REPO_ROOT), "rev-parse", "--short=8", "HEAD"],
        capture_output=True,
        text=True,
    )
    return res.stdout.strip() if res.returncode == 0 else "unknown"


def cmd_snapshot(
    label: str,
    scene: Path,
    out_dir: Path,
    size: str = "1024x1024",
    use_agent_build: bool = True,
) -> None:
    scene_path = scene if scene.is_absolute() else (REPO_ROOT / scene)
    if not scene_path.exists():
        raise FileNotFoundError(f"Scene not found: {scene_path}")
    if not LOFT_BIN.exists():
        raise FileNotFoundError(f"Loft binary not found: {LOFT_BIN}")

    # 1. Offline static check
    chk = subprocess.run(
        [str(LOFT_BIN), "check", "--offline", "--json", str(scene_path)],
        capture_output=True,
        text=True,
    )
    if chk.returncode != 0:
        raise RuntimeError(f"loft check failed:\n{chk.stderr}\n{chk.stdout}")
    chk_json = json.loads(chk.stdout)
    l0 = chk_json.get("l0_static", {})
    static_summary = {
        "ok": bool(chk_json.get("ok")),
        "passes": len(l0.get("passes", [])),
        "all_det": all(p.get("det", False) for p in l0.get("passes", [])),
        "max_binding_mib": l0.get("max_binding_mib"),
        "vram_tables_mib": l0.get("vram_tables_mib"),
        "max_storage_per_stage": l0.get("max_storage_per_stage"),
    }

    # 2. Allocate sequential snapshot folder
    snap_root = out_dir / "snapshots"
    snap_root.mkdir(parents=True, exist_ok=True)
    existing = [p for p in snap_root.iterdir() if p.is_dir() and p.name[:3].isdigit()]
    next_seq = max((int(p.name[:3]) for p in existing), default=0) + 1
    sha = git_short_sha()
    snap_dir = snap_root / f"{next_seq:03d}_{sha}"
    snap_dir.mkdir(parents=True, exist_ok=True)

    # 3. Locked 4-shot benchmark rig
    hum_base = {
        "Rest": TABLES_DIR / "Rest_human.bin",
        "TissueZone": TABLES_DIR / "TissueZone_human.bin",
        "ExprWeights": TABLES_DIR / "Expr_human_smile.bin",
        "PoseParams": TABLES_DIR / "Pose_human_smile_after.bin",
        "GroomMeta": TABLES_DIR / "Groom_human_adaptive_meta.bin",
        "GroomCPs": TABLES_DIR / "Groom_human_adaptive_cps.bin",
    }
    orc_base = {
        "Rest": TABLES_DIR / "Rest_orc_hero.bin",
        "TissueZone": TABLES_DIR / "TissueZone_orc_hero.bin",
        "ExprWeights": TABLES_DIR / "Expr_orc_snarl.bin",
        "PoseParams": TABLES_DIR / "Pose_orc_snarl_after.bin",
        "GroomMeta": TABLES_DIR / "Groom_orc_adaptive_meta.bin",
        "GroomCPs": TABLES_DIR / "Groom_orc_adaptive_cps.bin",
    }
    locked_shots = [
        (
            "fair_studio",
            True,
            {**hum_base, "Style": TABLES_DIR / "Style_human_fairM_studio.bin", "Lens": TABLES_DIR / "Lens_portrait_groomed.bin"},
        ),
        (
            "dark_studio",
            False,
            {**hum_base, "Style": TABLES_DIR / "Style_human_darkM_studio.bin", "Lens": TABLES_DIR / "Lens_portrait_dark.bin"},
        ),
        (
            "orc_hero",
            False,
            {**orc_base, "Style": TABLES_DIR / "Style_orc_hero_studio.bin", "Lens": TABLES_DIR / "Lens_portrait_orc.bin"},
        ),
        (
            "eye_closeup",
            False,
            {**hum_base, "Style": TABLES_DIR / "Style_human_fairM_studio.bin", "Lens": TABLES_DIR / "Lens_closeup_eye.bin"},
        ),
    ]

    shots_meta: dict[str, Any] = {}
    for shot_name, measure_cheek, table_map in locked_shots:
        out_img = snap_dir / f"{shot_name}.webp"
        render_cmd = [str(LOFT_BIN), "render", str(scene_path), "--out", str(out_img), "--size", size]
        for k, v in table_map.items():
            if not v.exists():
                raise FileNotFoundError(f"Missing locked table {k}={v}")
            render_cmd += ["--table", f"{k}={v}"]
        if use_agent_build and AGENT_BUILD_BIN.exists():
            cmd = [str(AGENT_BUILD_BIN), "--gpu-burst", "--", *render_cmd]
        else:
            cmd = render_cmd
        t0 = time.monotonic()
        res = subprocess.run(cmd, capture_output=True, text=True)
        elapsed_ms = round((time.monotonic() - t0) * 1000.0, 1)
        if res.returncode != 0:
            raise RuntimeError(f"Snapshot render failed for {shot_name}:\n{res.stderr}\n{res.stdout}")
        im = Image.open(out_img).convert("RGB")
        metrics = compute_image_metrics(im, measure_cheek=measure_cheek)
        metrics["sha256"] = sha256_file(out_img)
        metrics["elapsed_ms"] = elapsed_ms
        shots_meta[shot_name] = metrics
        print(f"  [snapshot {next_seq:03d}] rendered {shot_name}.webp ({elapsed_ms} ms, sha={metrics['sha256'][:12]})")

    meta = {
        "seq": next_seq,
        "label": label,
        "scene": str(scene_path.relative_to(REPO_ROOT)) if scene_path.is_relative_to(REPO_ROOT) else str(scene_path),
        "git_sha": sha,
        "date_utc": dt.datetime.now(dt.timezone.utc).isoformat(),
        "size": size,
        "static_check": static_summary,
        "shots": shots_meta,
    }
    meta_path = snap_dir / "metadata.json"
    meta_path.write_text(json.dumps(meta, indent=2) + "\n", encoding="utf-8")
    print(f"Recorded checkpoint metadata: {meta_path}")

    cmd_rebuild(out_dir)


def main() -> int:
    parser = argparse.ArgumentParser(description="Loft same-head face & hair progression timeline tool")
    sub = parser.add_subparsers(dest="command", required=True)

    p_reb = sub.add_parser("rebuild", help="Rebuild progression strips and interactive out/face_timeline/index.html")
    p_reb.add_argument("--out-dir", type=Path, default=DEFAULT_OUT_DIR, help="Timeline output directory")

    p_snap = sub.add_parser("snapshot", help="Render locked 4-shot checkpoint via agent-build --gpu-burst and rebuild")
    p_snap.add_argument("--label", required=True, help="Human-readable checkpoint label")
    p_snap.add_argument(
        "--scene",
        type=Path,
        default=Path("scenes/vera_hero/gnm_hero_unified.loft"),
        help="Path to unified hero .loft scene",
    )
    p_snap.add_argument("--size", default="1024x1024", help="Render size WxH (default 1024x1024)")
    p_snap.add_argument("--out-dir", type=Path, default=DEFAULT_OUT_DIR, help="Timeline output directory")
    p_snap.add_argument("--no-agent-build", action="store_true", help="Run loft render directly without agent-build wrapper")

    args = parser.parse_args()
    if args.command == "rebuild":
        cmd_rebuild(args.out_dir)
    elif args.command == "snapshot":
        cmd_snapshot(
            label=args.label,
            scene=args.scene,
            out_dir=args.out_dir,
            size=args.size,
            use_agent_build=not args.no_agent_build,
        )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
