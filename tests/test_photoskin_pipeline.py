#!/usr/bin/env python3
"""Unit tests for `tools/photoskin_pipeline.py` (synthetic fixtures, zero GPU)."""

from __future__ import annotations

import json
import sys
from pathlib import Path
from typing import Tuple

import numpy as np
import pytest
from PIL import Image, ImageDraw

_REPO_ROOT = Path(__file__).resolve().parent.parent
_TOOLS_DIR = _REPO_ROOT / "tools"
if str(_TOOLS_DIR) not in sys.path:
    sys.path.insert(0, str(_TOOLS_DIR))

import photoskin_pipeline as pp  # noqa: E402
from photoskin_basis import BASIS_REGIONS  # noqa: E402
from photoskin_clay_fit import quantize_cage_lftd1, quantize_refined_heights  # noqa: E402
from photoskin_pack import (  # noqa: E402
    MAX_CONTAINER_BYTES,
    PhotoSkinContainer,
    decode_container,
    encode_container,
    pack_marks,
)


def _draw_head_silhouette(
    size: int = 256,
    *,
    bg_rgb: Tuple[int, int, int] = (112, 112, 112),
    fg_rgb: Tuple[int, int, int] = (195, 160, 140),
    shift_xy: Tuple[float, float] = (0.0, 0.0),
    scale: float = 1.0,
) -> np.ndarray:
    """Draw a deterministic asymmetric head+neck+shoulders silhouette for 4-DOF audit tests."""
    img = Image.new("RGB", (size, size), bg_rgb)
    draw = ImageDraw.Draw(img)
    cx = size * 0.5 + shift_xy[0]
    cy = size * 0.44 + shift_xy[1]
    rx = size * 0.21 * scale
    ry = size * 0.29 * scale
    # Cranium / face oval
    draw.ellipse((cx - rx, cy - ry, cx + rx, cy + ry), fill=fg_rgb)
    # Left ear (larger) and right ear (slightly higher) for non-degenerate chirality.
    draw.ellipse((cx + rx - 4 * scale, cy - 0.06 * size * scale, cx + rx + 10 * scale, cy + 0.10 * size * scale), fill=fg_rgb)
    draw.ellipse((cx - rx - 8 * scale, cy - 0.09 * size * scale, cx - rx + 4 * scale, cy + 0.06 * size * scale), fill=fg_rgb)
    # Neck
    nw = size * 0.10 * scale
    draw.rectangle((cx - nw, cy + ry * 0.78, cx + nw, size - 1), fill=fg_rgb)
    # Shoulders
    sw = size * 0.34 * scale
    draw.ellipse((cx - sw, size * 0.78 + shift_xy[1], cx + sw, size * 1.18 + shift_xy[1]), fill=fg_rgb)
    return np.asarray(img, dtype=np.uint8)


def _make_3x3_sheet(
    tile_size: int = 128,
    *,
    bg_rgb: Tuple[int, int, int] = (112, 112, 112),
    outer_border: Tuple[int, int, int, int] = (0, 0, 0, 0),  # top, bottom, left, right
    border_rgb: Tuple[int, int, int] = (255, 255, 255),
    gutter_px: int = 0,
    gutter_rgb: Tuple[int, int, int] = (15, 15, 15),
    unique_colors: bool = False,
) -> np.ndarray:
    """Assemble a synthetic 3x3 sheet with optional asymmetric outer borders and gutters."""
    top, bottom, left, right = outer_border
    inner_h = 3 * tile_size + 2 * gutter_px
    inner_w = 3 * tile_size + 2 * gutter_px
    canvas = np.broadcast_to(np.array(border_rgb, dtype=np.uint8)[None, None, :], (inner_h + top + bottom, inner_w + left + right, 3)).copy()
    if gutter_px > 0:
        canvas[top : top + inner_h, left : left + inner_w] = np.array(gutter_rgb, dtype=np.uint8)
    for idx in range(9):
        r, c = divmod(idx, 3)
        fg = (120 + idx * 12, 80 + ((idx * 37) % 150), 90 + ((idx * 53) % 140)) if unique_colors else (196, 162, 140)
        tile = _draw_head_silhouette(tile_size, bg_rgb=bg_rgb, fg_rgb=fg, scale=1.0 - 0.015 * (idx % 3))
        y0 = top + r * (tile_size + gutter_px)
        x0 = left + c * (tile_size + gutter_px)
        canvas[y0 : y0 + tile_size, x0 : x0 + tile_size] = tile
    return canvas


def _make_synthetic_hero_archive(
    path: Path,
    *,
    subject_id: int,
    seed: int,
    n_cage: int = 64,
    n_ref: int = 128,
    n_relief: int = 40,
    n_pigment: int = 35,
    mel_offset: float = 0.0,
) -> bytes:
    """Create a valid compact `LPSKPP01` archive matching `photoskin_basis` contracts."""
    rng = np.random.default_rng(seed)
    d_cage = rng.normal(0.0, 0.35 + 0.1 * subject_id, size=(n_cage, 3))
    h_ref = rng.normal(0.0, 0.08 + 0.02 * subject_id, size=n_ref)
    cage_bytes, _, _ = quantize_cage_lftd1(d_cage, subject_id=subject_id)
    h_bytes, _, eff_step = quantize_refined_heights(h_ref, step_mm=0.02, allow_adaptive_step=True)
    h_i8 = np.frombuffer(h_bytes, dtype=np.int8).copy()

    lo = (-0.55, -0.55, -0.18, -0.12, 0.12, 0.16)
    hi = (0.55, 0.55, 0.18, 0.20, 0.88, 0.72)
    field_f = np.zeros((104, 104, 6), dtype=np.float32)
    field_f[..., 0] = mel_offset
    field_f[..., 1] = 0.05 * (subject_id - 1)
    field_f[..., 4] = 0.45
    field_f[..., 5] = 0.40
    mat_q = PhotoSkinContainer.quantize_material_field(field_f, lo=lo, hi=hi)

    def _rand_marks(n: int) -> bytes:
        u12 = rng.integers(850, 3250, size=n, dtype=np.uint16)
        v12 = rng.integers(1150, 3550, size=n, dtype=np.uint16)
        return pack_marks({
            "u12": u12,
            "v12": v12,
            "theta6": rng.integers(0, 64, size=n, dtype=np.uint8),
            "size4": rng.integers(1, 15, size=n, dtype=np.uint8),
            "g0_6": rng.integers(8, 60, size=n, dtype=np.uint8),
            "g1_6": rng.integers(8, 60, size=n, dtype=np.uint8),
            "cls2": rng.integers(0, 4, size=n, dtype=np.uint8),
        })

    c = PhotoSkinContainer(
        cage_bytes=cage_bytes,
        refined_heights=h_i8,
        sparse_xyz=np.zeros((0,), dtype="<u8"),
        material_field=mat_q,
        relief_marks=_rand_marks(n_relief),
        relief_count=n_relief,
        pigment_marks=_rand_marks(n_pigment),
        pigment_count=n_pigment,
        height_step_mm=float(eff_step),
        local_step_mm=0.001,
        seed=seed,
        template_hash=b"\xAB" * 32,
        uv_hash=b"\xCD" * 32,
        field_lo=lo,
        field_hi=hi,
    )
    blob = encode_container(c, fixed_budget=True)
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(blob)
    return blob


def test_canonical_view_order_matches_anchor_renderer() -> None:
    from render_9view_anchor_grid import NINE_GRID_VIEWS
    assert pp.CANONICAL_NINE_VIEWS == NINE_GRID_VIEWS


def test_border_trim_preserves_borderless_studio_headroom() -> None:
    sheet = _make_3x3_sheet(tile_size=128, bg_rgb=(104, 104, 104), outer_border=(0, 0, 0, 0), gutter_px=0)
    t, b, l, r = pp.detect_outer_border(sheet)
    assert (t, b, l, r) == (0, sheet.shape[0], 0, sheet.shape[1])


def test_slice_trims_asymmetric_borders_and_gutters(tmp_path: Path) -> None:
    border = (18, 12, 24, 10)
    sheet = _make_3x3_sheet(
        tile_size=120,
        bg_rgb=(112, 112, 112),
        outer_border=border,
        border_rgb=(250, 250, 250),
        gutter_px=8,
        gutter_rgb=(15, 15, 15),
        unique_colors=True,
    )
    sheet_path = tmp_path / "sheet_bordered.png"
    Image.fromarray(sheet).save(sheet_path)
    out_dir = tmp_path / "tiles"

    report = pp.slice_turnaround_sheet(sheet_path, out_dir, tile_size=1024)
    assert report["trimmed_margins_px"] == {"top": 18, "bottom": 12, "left": 24, "right": 10}
    assert report["audit_summary"]["total_tiles"] == 9
    assert report["seams"]["rows"]["modes"] == ["gutter[120:128]", "gutter[248:256]"]
    assert report["seams"]["cols"]["modes"] == ["gutter[120:128]", "gutter[248:256]"]

    for name in pp.NINE_TILE_NAMES:
        tile_path = out_dir / f"{name}.png"
        assert tile_path.is_file()
        arr = np.asarray(Image.open(tile_path))
        assert arr.shape == (1024, 1024, 3)
        # Corners must be clean gray studio bg (112), NEVER white outer border (250) or dark gutter (15).
        corner = arr[:16, :16].mean(axis=(0, 1))
        assert np.allclose(corner, 112.0, atol=3.0)

    assert (out_dir / "slice_audit.json").is_file()


def test_slice_snaps_shifted_horizontal_seam_and_pads_square(tmp_path: Path) -> None:
    # Mimic ImageGen shifting the horizontal row seam upward by 6 px (no gutter bar).
    tile = 128
    base = _make_3x3_sheet(tile_size=tile, bg_rgb=(110, 110, 110), outer_border=(0, 0, 0, 0))
    shifted = base.copy()
    # Replace bottom 6 px of row 0 and row 1 with flat background so foreground stops 6 px early.
    shifted[tile - 6 : tile, :] = 110
    shifted[2 * tile - 6 : 2 * tile, :] = 110
    row_spans, col_spans, seam_info = pp.detect_grid_spans(shifted, n=3)
    assert row_spans[0][1] == tile - 6
    assert row_spans[1][1] == 2 * tile - 6
    assert all("snap@" in m for m in seam_info["rows"]["modes"])
    assert col_spans == [(0, 128), (128, 256), (256, 384)]

    # Verify slice pads rectangular row isotropically to square and resizes cleanly.
    p = tmp_path / "shifted.png"
    Image.fromarray(shifted).save(p)
    rep = pp.slice_turnaround_sheet(p, tmp_path / "out_shift", tile_size=256)
    assert rep["tiles"][0]["square_pad"]["pad_top"] == 3
    assert rep["tiles"][0]["square_pad"]["pad_bottom"] == 3


def test_alignment_audit_accepts_identical_and_small_shift_rejects_scale_drift() -> None:
    anchor = _draw_head_silhouette(256, bg_rgb=(177, 177, 177), fg_rgb=(120, 120, 120)) / 255.0
    ident = _draw_head_silhouette(256, bg_rgb=(100, 100, 100), fg_rgb=(188, 152, 130)) / 255.0
    rep_ok = pp.audit_tile_against_anchor(ident, anchor, "front")
    assert rep_ok["accepted_strict_2px"] is True
    assert rep_ok["median_anchor_px"] < 0.05
    assert rep_ok["iou_before"] > 0.99
    assert rep_ok["chirality_flip"] is False

    # Small pure translation (2.0, -1.5) px -> exact 4-DOF fit recovers translation with <1px residual.
    shifted = _draw_head_silhouette(256, bg_rgb=(100, 100, 100), fg_rgb=(188, 152, 130), shift_xy=(2.0, -1.5)) / 255.0
    rep_shift = pp.audit_tile_against_anchor(shifted, anchor, "front")
    assert rep_shift["accepted_strict_2px"] is True
    assert rep_shift["tx_px"] == pytest.approx(-2.0, abs=0.8)
    assert rep_shift["ty_px"] == pytest.approx(1.5, abs=0.8)
    assert rep_shift["iou_after"] >= rep_shift["iou_before"]

    # Large scale drift (1.18x) must be rejected.
    scaled = _draw_head_silhouette(256, bg_rgb=(100, 100, 100), fg_rgb=(188, 152, 130), scale=1.18) / 255.0
    rep_bad = pp.audit_tile_against_anchor(scaled, anchor, "front")
    assert rep_bad["accepted_strict_2px"] is False
    assert any("scale_drift" in r for r in rep_bad["rejection_reasons"])

    # Empty mask degrades gracefully without crashing.
    empty = np.full((256, 256, 3), 0.4, dtype=np.float64)
    rep_empty = pp.audit_tile_against_anchor(empty, anchor, "front")
    assert rep_empty["accepted_strict_2px"] is False
    assert rep_empty["rejection_reasons"]


def test_slice_with_anchor_audit_cli(tmp_path: Path) -> None:
    anchor = _make_3x3_sheet(tile_size=128, bg_rgb=(177, 177, 177))
    sheet = _make_3x3_sheet(tile_size=128, bg_rgb=(100, 100, 100), outer_border=(10, 10, 10, 10), border_rgb=(255, 255, 255), gutter_px=4)
    anc_p = tmp_path / "s0_anchor_3x3.png"
    sh_p = tmp_path / "s0_clay_3x3.png"
    Image.fromarray(anchor).save(anc_p)
    Image.fromarray(sheet).save(sh_p)
    out_dir = tmp_path / "sliced"
    rc = pp.main(["slice", "--sheet", str(sh_p), "--anchor", str(anc_p), "--out-dir", str(out_dir), "--tile-size", "256", "--prefix", "s0_"])
    assert rc == 0
    report = json.loads((out_dir / "slice_audit.json").read_text(encoding="utf-8"))
    assert report["audit_summary"]["audited"] is True
    assert report["audit_summary"]["strict_2px_accepted"] == 9
    assert report["audit_summary"]["mean_iou"] > 0.97
    assert (out_dir / "s0_front.png").is_file()


def test_anchor_and_distill_dispatch_commands(tmp_path: Path) -> None:
    cmd_anc, patch = pp.build_anchor_command("s2", tmp_path, tmp_path / "a.png", tile_size=512)
    assert "render_9view_anchor_grid.py" in cmd_anc[1]
    assert "--subject" in cmd_anc and "s2" in cmd_anc and patch is False

    cmd_custom, patch_c = pp.build_anchor_command("hero_alpha", tmp_path, tmp_path / "a.png", subject_index=1)
    assert "s1" in cmd_custom and patch_c is True

    cmd_h = pp.build_distill_command("s3", tmp_path)
    assert "run_photoskin_s0.py" in cmd_h[1]
    assert cmd_h[cmd_h.index("--subject-index") + 1] == "3"
    assert cmd_h[cmd_h.index("--hero-id") + 1] == "s3"

    cmd_l = pp.build_distill_command("lurtz", tmp_path)
    assert "run_photoskin_lurtz.py" in cmd_l[1]

    with pytest.raises(ValueError):
        pp.build_distill_command("unmapped_custom", tmp_path)


def test_validate_distill_outputs_human_and_lurtz(tmp_path: Path) -> None:
    ps_dir = tmp_path / "out" / "photoskin"
    real_blob = _make_synthetic_hero_archive(ps_dir / "s0_photoskin.bin", subject_id=0, seed=10)
    shuf_blob = _make_synthetic_hero_archive(ps_dir / "s0_photoskin_shuffled.bin", subject_id=0, seed=11)
    assert real_blob != shuf_blob

    stats = {
        "hero_id": "s0",
        "shape_from_clay": {"flipped_triangles": 0, "min_eye_clearance_mm": 0.24, "clay_rms_after": {"front": 0.15}},
        "marks": {"relief_count": 40, "pigment_count": 35},
    }
    (ps_dir / "s0_distill_stats.json").write_text(json.dumps(stats), encoding="utf-8")
    ok_res = pp.validate_distill_outputs("s0", tmp_path)
    assert ok_res["passed"] is True

    # Fail on eye clearance < 0.14 mm and flipped_triangles > 0.
    bad_stats = {
        "hero_id": "s0",
        "shape_from_clay": {"flipped_triangles": 2, "min_eye_clearance_mm": 0.08},
        "marks": {"relief_count": 40, "pigment_count": 35},
    }
    (ps_dir / "s0_distill_stats.json").write_text(json.dumps(bad_stats), encoding="utf-8")
    bad_res = pp.validate_distill_outputs("s0", tmp_path)
    assert bad_res["passed"] is False
    failed_checks = {c["check"] for c in bad_res["checks"] if not c["passed"]}
    assert "zero_flipped_triangles" in failed_checks
    assert "eye_clearance_mm" in failed_checks

    # Lurtz validation pass and flip-fail.
    lt_tbl = tmp_path / "out" / "lurtz_hero" / "tables"
    lt_tbl.mkdir(parents=True)
    (lt_tbl / "ExprDeltas.bin").write_bytes(b"E" * 200_000)
    (lt_tbl / "LurtzSkin104.bin").write_bytes(b"S" * 150_000)
    lt_dir = tmp_path / "out" / "photoskin_lurtz"
    (lt_dir / "targets").mkdir(parents=True)
    (lt_dir / "lurtz_distill_stats.json").write_text(json.dumps({
        "expressions": {"neutral": {"flipped_triangles": 0}, "snarl": {"flipped_triangles": 0}},
    }), encoding="utf-8")
    assert pp.validate_distill_outputs("lurtz", tmp_path)["passed"] is True
    (lt_dir / "lurtz_distill_stats.json").write_text(json.dumps({
        "expressions": {"neutral": {"flipped_triangles": 0}, "snarl": {"flipped_triangles": 3}},
    }), encoding="utf-8")
    assert pp.validate_distill_outputs("lurtz", tmp_path)["passed"] is False


def test_basis_discovery_and_deterministic_batch_synthesis(tmp_path: Path) -> None:
    ps_dir = tmp_path / "out" / "photoskin"
    _make_synthetic_hero_archive(ps_dir / "s0_photoskin.bin", subject_id=0, seed=100, mel_offset=-0.2)
    _make_synthetic_hero_archive(ps_dir / "s0_photoskin_shuffled.bin", subject_id=0, seed=101, mel_offset=-0.2)
    _make_synthetic_hero_archive(ps_dir / "s1_photoskin.bin", subject_id=1, seed=200, mel_offset=0.0)
    _make_synthetic_hero_archive(ps_dir / "s2_photoskin.bin", subject_id=2, seed=300, mel_offset=0.25)

    discovered = pp.discover_basis_heroes(ps_dir)
    assert [hid for hid, _ in discovered] == ["s0", "s1", "s2"]

    out_a = tmp_path / "batch_a"
    out_b = tmp_path / "batch_b"
    out_c = tmp_path / "batch_c"
    res_a = pp.run_basis_batch(discovered, out_a, count=4, base_seed=4242, prefix="char")
    res_b = pp.run_basis_batch(discovered, out_b, count=4, base_seed=4242, prefix="char")
    res_c = pp.run_basis_batch(discovered, out_c, count=4, base_seed=9999, prefix="char")

    assert res_a["count"] == 4
    manifest = json.loads((out_a / "basis_manifest.json").read_text(encoding="utf-8"))
    assert len(manifest["characters"]) == 4

    for i in range(4):
        pa = out_a / f"char_{i:02d}.bin"
        pb = out_b / f"char_{i:02d}.bin"
        pc = out_c / f"char_{i:02d}.bin"
        ba, bb, bc = pa.read_bytes(), pb.read_bytes(), pc.read_bytes()
        assert len(ba) <= MAX_CONTAINER_BYTES
        assert ba == bb  # strictly deterministic
        assert ba != bc  # seed-dependent diversity
        dec = decode_container(ba)
        assert dec.relief_count > 0 and dec.pigment_count > 0
        r_weights = manifest["characters"][i]["region_weights"]
        assert set(r_weights.keys()) == set(BASIS_REGIONS)
        for rw in r_weights.values():
            assert sum(rw.values()) == pytest.approx(1.0, abs=1e-4)

    # Verify CLI invocation with auto-discovery and single-hero fallback.
    out_cli = tmp_path / "batch_cli"
    rc = pp.main(["basis", "--asset-root", str(tmp_path), "--out-dir", str(out_cli), "--count", "2", "--seed", "77"])
    assert rc == 0
    assert (out_cli / "basis_manifest.json").is_file()

    res_single = pp.run_basis_batch(discovered[:1], tmp_path / "batch_single", count=2, base_seed=55)
    assert res_single["count"] == 2


def test_status_scans_heroes_and_formats_table_and_json(tmp_path: Path, capsys: pytest.CaptureFixture[str]) -> None:
    ps_dir = tmp_path / "out" / "photoskin"
    # s0: READY with explicit held_out_rms
    _make_synthetic_hero_archive(ps_dir / "s0_photoskin.bin", subject_id=0, seed=1)
    _make_synthetic_hero_archive(ps_dir / "s0_photoskin_shuffled.bin", subject_id=0, seed=2)
    (ps_dir / "s0_distill_stats.json").write_text(json.dumps({
        "shape_from_clay": {"flipped_triangles": 0, "min_eye_clearance_mm": 0.244, "clay_rms_after": {"front": 0.16, "34": 0.14}},
        "marks": {"relief_count": 12000, "pigment_count": 4575},
        "held_out_rms": 0.0825,
    }), encoding="utf-8")
    t0 = tmp_path / "out" / "photoskin_s0" / "targets"
    t0.mkdir(parents=True)
    for fn in ("s0_anchor_3x3.png", "s0_clay_3x3.png", "s0_photo_3x3.png"):
        (t0 / fn).write_bytes(b"png")
    (t0 / "s0_anchor_3x3.json").write_text(json.dumps({"views": []}), encoding="utf-8")

    # s1: INVALID (flipped triangle)
    _make_synthetic_hero_archive(ps_dir / "s1_photoskin.bin", subject_id=1, seed=3)
    _make_synthetic_hero_archive(ps_dir / "s1_photoskin_shuffled.bin", subject_id=1, seed=4)
    (ps_dir / "s1_distill_stats.json").write_text(json.dumps({
        "shape_from_clay": {"flipped_triangles": 1, "min_eye_clearance_mm": 0.20, "clay_rms_after": {"front": 0.19}},
        "marks": {"relief_count": 1000, "pigment_count": 500},
    }), encoding="utf-8")

    # s2: SHEETS_READY
    t2 = tmp_path / "out" / "photoskin_s2" / "targets"
    t2.mkdir(parents=True)
    for fn in ("s2_anchor_3x3.png", "s2_clay_3x3.png", "s2_photo_3x3.png"):
        (t2 / fn).write_bytes(b"png")
    (t2 / "s2_anchor_3x3.json").write_text("{}", encoding="utf-8")

    # s3: PARTIAL
    t3 = tmp_path / "out" / "photoskin_s3" / "targets"
    t3.mkdir(parents=True)
    (t3 / "s3_anchor_3x3.png").write_bytes(b"png")
    (t3 / "s3_photo_3x3.png").write_bytes(b"png")

    # s4: ANCHOR_ONLY
    t4 = tmp_path / "out" / "photoskin_s4" / "targets"
    t4.mkdir(parents=True)
    (t4 / "s4_anchor_3x3.png").write_bytes(b"png")

    # lurtz: READY
    lt_tbl = tmp_path / "out" / "lurtz_hero" / "tables"
    lt_tbl.mkdir(parents=True)
    (lt_tbl / "ExprDeltas.bin").write_bytes(b"E" * 291312)
    (lt_tbl / "LurtzSkin104.bin").write_bytes(b"S" * 173056)
    lt_t = tmp_path / "out" / "photoskin_lurtz" / "targets"
    lt_t.mkdir(parents=True)
    (lt_t / "lurtz_anchor_3x3.png").write_bytes(b"png")
    (lt_t / "lurtz_anchor_3x3.json").write_text("{}", encoding="utf-8")
    (lt_t / "lurtz_clay_3x3.png").write_bytes(b"png")
    (lt_t.parent / "lurtz_distill_stats.json").write_text(json.dumps({
        "expressions": {"neutral": {"flipped_triangles": 0}, "snarl": {"flipped_triangles": 0}, "howl": {"flipped_triangles": 0}, "yell": {"flipped_triangles": 0}},
    }), encoding="utf-8")

    rc_json = pp.main(["status", "--asset-root", str(tmp_path), "--json"])
    assert rc_json == 0
    data = json.loads(capsys.readouterr().out)
    by_hero = {h["hero"]: h for h in data["heroes"]}
    assert by_hero["s0"]["readiness"] == "READY"
    assert by_hero["s0"]["held_out_rms"] == pytest.approx(0.0825)
    assert by_hero["s0"]["clay_rms"] == pytest.approx(0.15)
    assert by_hero["s0"]["marks"] == "12000/4575"
    assert by_hero["s1"]["readiness"] == "INVALID"
    assert by_hero["s2"]["readiness"] == "SHEETS_READY"
    assert by_hero["s3"]["readiness"] == "PARTIAL"
    assert by_hero["s4"]["readiness"] == "ANCHOR_ONLY"
    assert by_hero["lurtz"]["readiness"] == "READY"
    assert by_hero["lurtz"]["bin_bytes"] == 464368
    assert by_hero["lurtz"]["marks"] == "4expr"
    assert data["basis_pool"] == ["s0", "s1"]

    rc_tbl = pp.main(["status", "--asset-root", str(tmp_path)])
    assert rc_tbl == 0
    out_txt = capsys.readouterr().out
    assert "PhotoSkin++ Status" in out_txt
    assert "SHEETS_READY" in out_txt
    assert "0.0825" in out_txt
    assert "12000/4575" in out_txt
    assert "464,368" in out_txt
