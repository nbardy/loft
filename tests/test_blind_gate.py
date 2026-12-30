"""
Comprehensive unit tests for Loft's Blind Part-Swap Ablation & A/B Veto Gate:
  - tools/blind_part_swap.py
  - tools/blind_ab_judge.py

Uses ONLY synthetic images and deterministic mock callbacks (zero external API calls).
"""

from __future__ import annotations

import json
import math
import random
import re
import sys
from pathlib import Path

import numpy as np
import pytest
from PIL import Image, PngImagePlugin

ROOT = Path(__file__).resolve().parent.parent
if str(ROOT) not in sys.path:
    sys.path.insert(0, str(ROOT))

from tools import blind_ab_judge as judge
from tools import blind_part_swap as swap


# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

def _make_synthetic_pair(
    tmp_path: Path,
    hw: tuple[int, int] = (128, 128),
    *,
    with_metadata: bool = False,
) -> tuple[Path, Path]:
    """Create clearly distinguishable synthetic Loft & Target PNGs."""
    h, w = hw
    # Loft: dark cool slate base with subtle vertical gradient
    ys = np.linspace(0, 1, h)[:, None]
    xs = np.linspace(0, 1, w)[None, :]
    loft = np.zeros((h, w, 3), dtype=np.uint8)
    loft[..., 0] = np.clip(40 + 20 * ys, 0, 255).astype(np.uint8)
    loft[..., 1] = np.clip(55 + 25 * ys, 0, 255).astype(np.uint8)
    loft[..., 2] = np.clip(80 + 20 * xs, 0, 255).astype(np.uint8)

    # Target: bright warm peach base with distinct horizontal stripe cue
    target = np.zeros((h, w, 3), dtype=np.uint8)
    target[..., 0] = np.clip(215 + 20 * xs, 0, 255).astype(np.uint8)
    target[..., 1] = np.clip(155 + 30 * ys, 0, 255).astype(np.uint8)
    target[..., 2] = np.clip(110 + 15 * xs, 0, 255).astype(np.uint8)

    loft_path = tmp_path / "loft_hero_secret_v9.png"
    target_path = tmp_path / "gemini_target_gold_truth.png"

    if with_metadata:
        info_l = PngImagePlugin.PngInfo()
        info_l.add_text("Author", "loft_internal_pipeline")
        info_l.add_text("Comment", "UNTOUCHED_LOFT_SECRET_LABEL")
        info_l.add_itxt("Description", "head_hero_v2/fair58/loft_render")
        exif = Image.Exif()
        exif[0x010E] = "Loft secret EXIF"
        exif[0x0131] = "LoftRenderer 0.10"
        Image.fromarray(loft, "RGB").save(loft_path, format="PNG", pnginfo=info_l, exif=exif)

        info_t = PngImagePlugin.PngInfo()
        info_t.add_text("Comment", "GEMINI_TARGET_SECRET_LABEL")
        Image.fromarray(target, "RGB").save(target_path, format="PNG", pnginfo=info_t, exif=exif)
    else:
        Image.fromarray(loft, "RGB").save(loft_path, format="PNG")
        Image.fromarray(target, "RGB").save(target_path, format="PNG")

    return loft_path, target_path


def _write_png_color(path: Path, rgb: tuple[int, int, int], hw: tuple[int, int] = (32, 32)) -> Path:
    arr = np.full((hw[0], hw[1], 3), rgb, dtype=np.uint8)
    Image.fromarray(arr, "RGB").save(path, format="PNG")
    return path


# ---------------------------------------------------------------------------
# 1. Linear-light compositing, Gaussian feathering, controls & registration
# ---------------------------------------------------------------------------

def test_srgb_linear_round_trip_exact_for_all_uint8():
    vals = np.arange(256, dtype=np.uint8)
    srgb = vals.astype(np.float64) / 255.0
    lin = swap.srgb_to_linear(srgb)
    # 0.5 sRGB (~128) must be ~0.214 in linear light, NOT 0.5
    assert 0.21 < float(lin[128]) < 0.22
    recovered = np.clip(np.rint(swap.linear_to_srgb(lin) * 255.0), 0, 255).astype(np.uint8)
    assert np.array_equal(recovered, vals)


def test_linear_light_blend_differs_from_gamma_average():
    black = np.zeros((16, 16, 3), dtype=np.uint8)
    white = np.full((16, 16, 3), 255, dtype=np.uint8)
    half_mask = np.full((16, 16), 0.5, dtype=np.float64)
    blended_lin = swap.composite_linear_light(
        swap.uint8_rgb_to_linear(black),
        swap.uint8_rgb_to_linear(white),
        half_mask,
    )
    out = swap.linear_to_uint8_rgb(blended_lin)
    # linear_to_srgb(0.5) * 255 == 187.50 -> 188 (vs naive gamma blend 128!)
    assert int(out[0, 0, 0]) in (187, 188)
    assert abs(int(out[0, 0, 0]) - 128) >= 58


def test_gaussian_blur_preserves_constant_and_feathers_step():
    const = np.full((64, 64), 0.73, dtype=np.float64)
    blurred_const = swap.gaussian_blur_2d(const, sigma=4.0)
    assert np.allclose(blurred_const, 0.73, atol=1e-12)

    step = np.zeros((64, 64), dtype=np.float64)
    step[:, 32:] = 1.0
    feathered = swap.feather_mask(step, feather_px=3.0)
    # Strictly monotonic across edge & symmetric around 0.5
    row = feathered[32, :]
    assert np.all(np.diff(row) >= -1e-12)
    assert abs(row[31] + row[32] - 1.0) < 1e-10
    assert row[0] < 1e-6 and row[-1] > 1.0 - 1e-6


def test_equal_area_control_mask_matches_area_and_is_disjoint():
    masks = swap.default_portrait_masks((128, 128))
    midface = masks["midface"]
    ctrl = swap.build_equal_area_control_mask(midface, prefer_disjoint=True)
    assert int(np.sum(ctrl > 0.5)) == int(np.sum(midface > 0.5))
    # Disjoint from midface
    assert int(np.sum((ctrl > 0.5) & (midface > 0.5))) == 0


def test_similarity_registration_recovers_transform():
    rng = np.random.default_rng(7)
    src = rng.uniform(20.0, 100.0, size=(12, 2))
    theta = math.radians(7.5)
    scale = 1.08
    rot = np.array([[math.cos(theta), -math.sin(theta)], [math.sin(theta), math.cos(theta)]])
    t = np.array([4.25, -3.5])
    dst = (src @ (scale * rot).T) + t

    m, stats = swap.fit_similarity_2d(src, dst)
    assert stats["p95_residual_px"] < 1e-9
    assert abs(stats["scale"] - scale) < 1e-9
    assert abs(stats["roll_deg"] - 7.5) < 1e-9
    assert np.allclose(m[:2, 2], t, atol=1e-9)

    # Bilinear resample on a constant linear image is exact
    img = np.full((64, 64, 3), 0.37, dtype=np.float64)
    res = swap.resample_bilinear_linear(img, m)
    assert np.allclose(res, 0.37, atol=1e-12)


# ---------------------------------------------------------------------------
# 2. Sham-zero identity, swaps, metadata stripping & key escrow
# ---------------------------------------------------------------------------

def test_part_swap_sham_zero_swaps_metadata_and_escrow(tmp_path: Path):
    loft_path, target_path = _make_synthetic_pair(tmp_path, hw=(128, 128), with_metadata=True)
    out_dir = tmp_path / "pack"

    summary = swap.build_blind_part_swap_pack(
        loft_path,
        target_path,
        out_dir,
        seed=12345,
        feather_px=2.5,
        subject_id="fair58",
        view_id="front",
    )

    blind_dir = Path(summary["blind_dir"])
    key_path = Path(summary["key_path"])
    assert key_path.is_file()
    assert blind_dir not in key_path.parents

    # Public manifest must leak zero labels, filenames, regions, or project paths
    manifest_text = (blind_dir / "manifest.json").read_text(encoding="utf-8")
    for forbidden in (
        "loft",
        "target",
        "sham",
        "reverse",
        "ears",
        "hair",
        "eyes",
        "midface",
        "lower_face",
        "fair58",
        "gemini",
        "control",
    ):
        assert forbidden not in manifest_text.lower(), f"Leaked token {forbidden!r} in blind manifest"

    # Every file in blind_dir must be opaque item_NNN.png with zero metadata chunks
    pngs = sorted(blind_dir.glob("*.png"))
    assert len(pngs) == summary["item_count"]
    for p in pngs:
        assert re.fullmatch(r"item_\d{3,}\.png", p.name), f"Non-opaque filename: {p.name}"
        swap.verify_png_metadata_stripped(p)
        chunks = swap.inspect_png_chunks(p)
        assert not (set(chunks) & swap.FORBIDDEN_PNG_METADATA_CHUNKS)

    # Escrow key integrity & hash verification
    key = swap.load_and_verify_escrow_key(key_path, blind_dir=blind_dir)
    assert key["seed"] == 12345
    by_cond = {item["condition"]: item for item in key["items"]}

    for required_cond in (
        "untouched_loft",
        "untouched_target",
        "sham_loft",
        "swap_ears",
        "swap_hair",
        "swap_eyes",
        "swap_midface",
        "swap_lower_face",
        "reverse_ears",
        "reverse_hair",
        "reverse_eyes",
        "reverse_midface",
        "reverse_lower_face",
        "swap_control_midface",
        "reverse_control_midface",
    ):
        assert required_cond in by_cond, f"Missing condition {required_cond}"

    loft_orig = swap.load_rgb_u8(loft_path)
    target_orig = swap.load_rgb_u8(target_path)
    loft_blind = swap.load_rgb_u8(blind_dir / by_cond["untouched_loft"]["filename"])
    target_blind = swap.load_rgb_u8(blind_dir / by_cond["untouched_target"]["filename"])
    sham_blind = swap.load_rgb_u8(blind_dir / by_cond["sham_loft"]["filename"])
    mid_fwd = swap.load_rgb_u8(blind_dir / by_cond["swap_midface"]["filename"])
    mid_rev = swap.load_rgb_u8(blind_dir / by_cond["reverse_midface"]["filename"])

    # Exact pixel identity for untouched & sham-zero Loft->Loft
    assert np.array_equal(loft_blind, loft_orig)
    assert np.array_equal(target_blind, target_orig)
    assert int(np.max(np.abs(sham_blind.astype(int) - loft_orig.astype(int)))) == 0

    # Forward swap matches Target inside center midface and Loft at far corner
    assert np.array_equal(mid_fwd[70, 64], target_orig[70, 64])
    assert np.array_equal(mid_fwd[2, 2], loft_orig[2, 2])
    # Reverse swap matches Loft inside center midface and Target at far corner
    assert np.array_equal(mid_rev[70, 64], loft_orig[70, 64])
    assert np.array_equal(mid_rev[2, 2], target_orig[2, 2])

    # Different seed produces different opaque ID assignment
    summary2 = swap.build_blind_part_swap_pack(
        loft_path, target_path, tmp_path / "pack2", seed=99999, feather_px=2.5
    )
    key2 = swap.load_and_verify_escrow_key(Path(summary2["key_path"]))
    map1 = {e["condition"]: e["item_id"] for e in key["items"]}
    map2 = {e["condition"]: e["item_id"] for e in key2["items"]}
    assert map1 != map2


def test_escrow_key_tamper_detection(tmp_path: Path):
    loft_path, target_path = _make_synthetic_pair(tmp_path, hw=(64, 64))
    summary = swap.build_blind_part_swap_pack(loft_path, target_path, tmp_path / "pack", seed=1)
    key_path = Path(summary["key_path"])
    data = json.loads(key_path.read_text(encoding="utf-8"))
    data["items"][0]["condition"] = "tampered_condition"
    key_path.write_text(json.dumps(data), encoding="utf-8")
    with pytest.raises(ValueError, match="integrity check failed"):
        swap.load_and_verify_escrow_key(key_path)


def test_hair_matte_override_is_used(tmp_path: Path):
    loft_path, target_path = _make_synthetic_pair(tmp_path, hw=(64, 64))
    # Place hair matte strictly in the bottom-right quadrant (away from default hair)
    matte = np.zeros((64, 64), dtype=np.uint8)
    matte[48:, 48:] = 255
    matte_path = tmp_path / "hair_matte.png"
    Image.fromarray(matte, "L").save(matte_path)

    summary = swap.build_blind_part_swap_pack(
        loft_path,
        target_path,
        tmp_path / "pack_matte",
        hair_matte_path=matte_path,
        feather_px=0.0,
        seed=5,
        include_controls=False,
    )
    key = swap.load_and_verify_escrow_key(Path(summary["key_path"]))
    hair_item = next(i for i in key["items"] if i["condition"] == "swap_hair")
    hair_img = swap.load_rgb_u8(Path(summary["blind_dir"]) / hair_item["filename"])
    target_orig = swap.load_rgb_u8(target_path)
    loft_orig = swap.load_rgb_u8(loft_path)

    assert np.array_equal(hair_img[56, 56], target_orig[56, 56])
    assert np.array_equal(hair_img[10, 32], loft_orig[10, 32])


# ---------------------------------------------------------------------------
# 3. 5-ballot majority rule, order-reversal checks & strict majority-loss veto
# ---------------------------------------------------------------------------

@pytest.mark.parametrize(
    "cand,base,tie,inv,expected",
    [
        (3, 2, 0, 0, "candidate_win"),
        (4, 0, 1, 0, "candidate_win"),
        (5, 0, 0, 0, "candidate_win"),
        (2, 3, 0, 0, "baseline_win"),
        (0, 4, 1, 0, "baseline_win"),
        (1, 1, 3, 0, "tie"),
        (0, 0, 3, 2, "tie"),
        (2, 2, 1, 0, "unresolved"),
        (2, 1, 2, 0, "unresolved"),
        (2, 0, 0, 3, "unresolved"),
    ],
)
def test_5_ballot_majority_decision_rule(cand, base, tie, inv, expected):
    assert (
        judge.decide_pair_outcome(cand, base, tie, inv, ballots_per_pair=5) == expected
    )


def _make_25_pairs(tmp_path: Path) -> list[dict[str, str]]:
    """Create 25 matched (candidate, baseline) pairs with unique pixel color tags."""
    pairs = []
    for idx in range(25):
        cand = _write_png_color(tmp_path / f"cand_{idx:02d}.png", (200, idx * 8, 50))
        base = _write_png_color(tmp_path / f"base_{idx:02d}.png", (40, idx * 8, 190))
        pairs.append(
            {
                "pair_id": f"p{idx:02d}",
                "subject_id": f"s{idx // 5}",
                "condition": f"c{idx % 5}",
                "candidate": str(cand),
                "baseline": str(base),
            }
        )
    return pairs


def _pixel_aware_pairwise_backend(pair_votes: dict[int, list[str]]) -> judge.MockJudgeBackend:
    """
    Mock backend that identifies candidate (red > 150) vs baseline (red < 100) from
    pixel content alone (completely blind to filenames/paths!) and plays back
    per-pair logical votes ('candidate', 'baseline', 'tie').
    """
    cursors: dict[int, int] = {}

    def _fn(img_a: Path, img_b: Path, ballot_tag: str) -> dict[str, object]:
        # Verify strict isolation: filenames are strictly opaque image_a.png / image_b.png
        assert img_a.name == "image_a.png"
        assert img_b.name == "image_b.png"
        a = np.asarray(Image.open(img_a))
        b = np.asarray(Image.open(img_b))
        pair_idx = int(a[0, 0, 1]) // 8
        assert int(b[0, 0, 1]) // 8 == pair_idx
        cand_is_a = int(a[0, 0, 0]) > int(b[0, 0, 0])

        cur = cursors.get(pair_idx, 0)
        cursors[pair_idx] = cur + 1
        logical = pair_votes[pair_idx][cur]
        if logical == "tie":
            return {"winner": "tie", "confidence": 60.0, "reason": "indistinguishable"}
        if logical == "candidate":
            side = "A" if cand_is_a else "B"
        else:
            side = "B" if cand_is_a else "A"
        return {"winner": side, "confidence": 85.0, "reason": f"picked {logical}"}

    return judge.MockJudgeBackend(pairwise_fn=_fn, model="mock-pixel-v1")


def test_25_pair_promote_20_wins_5_ties_0_losses(tmp_path: Path):
    pairs = _make_25_pairs(tmp_path)
    votes = {i: (["candidate"] * 5 if i < 20 else ["tie"] * 5) for i in range(25)}
    report = judge.run_pairwise_suite(
        pairs, _pixel_aware_pairwise_backend(votes), ballots_per_pair=5, seed=42
    )
    s = report["summary"]
    assert s["verdict"] == "PROMOTE"
    assert s["promote"] is True
    assert s["vetoed"] is False
    assert (s["wins"], s["ties"], s["losses"], s["unresolved"]) == (20, 5, 0, 0)
    assert report["bias_metrics"]["order_reversal_consistency_rate"] == 1.0

    out_json = tmp_path / "ab.json"
    out_md = tmp_path / "ab.md"
    judge.write_reports(report, out_json, out_md)
    assert "PROMOTE" in out_md.read_text(encoding="utf-8")
    assert json.loads(out_json.read_text(encoding="utf-8"))["summary"]["wins"] == 20


def test_strict_majority_loss_veto_24_wins_1_loss(tmp_path: Path):
    """ANY single majority loss vetoes promotion — even 24-1!"""
    pairs = _make_25_pairs(tmp_path)
    votes = {
        i: (["baseline"] * 3 + ["candidate"] * 2 if i == 17 else ["candidate"] * 5)
        for i in range(25)
    }
    report = judge.run_pairwise_suite(
        pairs, _pixel_aware_pairwise_backend(votes), ballots_per_pair=5, seed=101
    )
    s = report["summary"]
    assert s["verdict"] == "VETO"
    assert s["promote"] is False
    assert s["vetoed"] is True
    assert s["wins"] == 24
    assert s["losses"] == 1
    assert "p17" in s["reason"]


def test_unresolved_pair_blocks_promotion(tmp_path: Path):
    pairs = _make_25_pairs(tmp_path)
    votes = {
        i: (["candidate", "candidate", "baseline", "baseline", "tie"] if i == 3 else ["candidate"] * 5)
        for i in range(25)
    }
    report = judge.run_pairwise_suite(
        pairs, _pixel_aware_pairwise_backend(votes), ballots_per_pair=5, seed=7
    )
    s = report["summary"]
    assert s["verdict"] == "BLOCKED_UNRESOLVED"
    assert s["promote"] is False
    assert s["vetoed"] is False
    assert s["unresolved"] == 1


def test_insufficient_wins_fails_without_veto(tmp_path: Path):
    pairs = _make_25_pairs(tmp_path)
    votes = {i: (["candidate"] * 5 if i < 19 else ["tie"] * 5) for i in range(25)}
    report = judge.run_pairwise_suite(
        pairs, _pixel_aware_pairwise_backend(votes), ballots_per_pair=5, seed=9
    )
    s = report["summary"]
    assert s["verdict"] == "FAIL_INSUFFICIENT_WINS"
    assert s["promote"] is False
    assert s["vetoed"] is False
    assert s["wins"] == 19 and s["ties"] == 6


def test_position_biased_judge_detected_by_reversal_check(tmp_path: Path):
    """A judge that always picks 'A' must show left_pick_rate=1.0 and 0.0 reversal consistency."""
    pairs = _make_25_pairs(tmp_path)[:5]
    always_a = judge.MockJudgeBackend(
        pairwise_fn=lambda a, b, tag: {"winner": "A", "confidence": 99.0, "reason": "always left"}
    )
    report = judge.run_pairwise_suite(pairs, always_a, ballots_per_pair=5, seed=13)
    bm = report["bias_metrics"]
    assert bm["left_pick_rate"] == 1.0
    assert bm["order_reversal_consistency_rate"] == 0.0
    assert bm["side_flip_inconsistencies"] == bm["paired_reversal_checks"]
    # Balanced 3/2 split yields majority wins/losses depending on coin flip, never clean consistency
    assert report["summary"]["promote"] is False


def test_failed_control_compromises_panel(tmp_path: Path):
    pairs = _make_25_pairs(tmp_path)[:5]
    ctrl_good = _write_png_color(tmp_path / "ctrl_good.png", (210, 20, 20))
    ctrl_bad = _write_png_color(tmp_path / "ctrl_bad.png", (20, 20, 210))
    controls = [
        {
            "pair_id": "ctrl_real_vs_degraded",
            "candidate": str(ctrl_good),
            "baseline": str(ctrl_bad),
            "expected_outcome": "candidate_win",
        }
    ]
    # Always pick tie -> control fails!
    tie_backend = judge.MockJudgeBackend()
    report = judge.run_pairwise_suite(
        pairs, tie_backend, ballots_per_pair=5, seed=1, controls=controls
    )
    assert report["summary"]["verdict"] == "PANEL_COMPROMISED"
    assert report["summary"]["control_failures"] == ["ctrl_real_vs_degraded"]
    assert report["summary"]["promote"] is False


# ---------------------------------------------------------------------------
# 4. Blind 0-100 part-swap photo scoring & sham-relative delta report
# ---------------------------------------------------------------------------

def test_part_swap_blind_scoring_and_sham_deltas(tmp_path: Path):
    loft_path, target_path = _make_synthetic_pair(tmp_path, hw=(96, 96))
    out_dir = tmp_path / "ps_pack"
    summary = swap.build_blind_part_swap_pack(
        loft_path, target_path, out_dir, seed=2026, feather_px=2.0
    )
    blind_dir = Path(summary["blind_dir"])
    key_path = Path(summary["key_path"])

    # Build a blind pixel-lookup oracle mimicking Nobody's exact progression:
    # loft=10, sham=12, ears=22, hair=36, eyes=36, midface=63, target=91
    # NOTE: oracle inspects ONLY image pixels in staging dir; zero key access!
    key = swap.load_and_verify_escrow_key(key_path)
    expected_scores = {
        "untouched_loft": 10.0,
        "sham_loft": 12.0,
        "swap_ears": 22.0,
        "swap_hair": 36.0,
        "swap_eyes": 36.0,
        "swap_midface": 63.0,
        "swap_lower_face": 41.0,
        "untouched_target": 91.0,
    }
    # Note: sham_loft and untouched_loft are pixel-identical (same SHA-256),
    # so key the oracle on opaque item_id (from ballot_tag) to simulate +2 judge drift on sham.
    id_to_score: dict[str, float] = {}
    for item in key["items"]:
        cond = item["condition"]
        sc = expected_scores.get(cond, 18.0 if item["role"] == "control_swap" else 75.0)
        id_to_score[item["item_id"]] = sc

    def _photo_oracle(staged_img: Path, ballot_tag: str) -> dict[str, object]:
        # Strictly opaque staged filename inside isolated temp dir
        assert staged_img.name == "portrait.png"
        assert "key" not in str(staged_img.parent).lower()
        opaque_id = ballot_tag.split("#", 1)[0]
        return {
            "photo_score": id_to_score[opaque_id],
            "reason": "ears look waxy near the edge",
            "mentioned_parts": ["ears"],
        }

    backend = judge.MockJudgeBackend(photo_fn=_photo_oracle, model="mock-nobody-v1")
    report = judge.run_part_swap_judging(
        blind_dir, backend, key_path=key_path, ballots_per_item=3, seed=55
    )

    assert report["unblinded"] is True
    assert report["key_sha256"] == summary["key_sha256"]
    assert report["baselines"]["untouched_loft"] == 10.0
    assert report["baselines"]["sham_loft"] == 12.0
    assert report["baselines"]["sham_drift"] == 2.0
    assert report["baselines"]["untouched_target"] == 91.0

    by_reg = {r["region"]: r for r in report["per_region"]}
    assert by_reg["midface"]["delta_vs_loft"] == 53.0
    assert by_reg["midface"]["delta_vs_sham"] == 51.0
    assert by_reg["midface"]["control_delta_vs_sham"] == 6.0
    assert by_reg["midface"]["net_over_control"] == 45.0
    assert by_reg["ears"]["delta_vs_loft"] == 12.0
    assert by_reg["ears"]["delta_vs_sham"] == 10.0
    assert report["reason_mentions"]["counts"]["ear"] > 0

    out_json = tmp_path / "ps_report.json"
    out_md = tmp_path / "ps_report.md"
    judge.write_reports(report, out_json, out_md)
    md = out_md.read_text(encoding="utf-8")
    assert "Δ vs Sham" in md
    assert "midface" in md
    assert "+51.00" in md


def test_part_swap_refuses_leaked_key_in_blind_dir(tmp_path: Path):
    loft_path, target_path = _make_synthetic_pair(tmp_path, hw=(32, 32))
    summary = swap.build_blind_part_swap_pack(loft_path, target_path, tmp_path / "pack", seed=3)
    blind_dir = Path(summary["blind_dir"])
    (blind_dir / "escrow_key.json").write_text("{}", encoding="utf-8")
    with pytest.raises(ValueError, match="leaked inside blind_dir"):
        judge.run_part_swap_judging(blind_dir, judge.MockJudgeBackend())


# ---------------------------------------------------------------------------
# 5. CLI command builders & strict JSON extraction (no subprocesses!)
# ---------------------------------------------------------------------------

def test_backend_command_builders_and_json_parser(tmp_path: Path):
    g_cmd = judge.build_gemini_command(
        model="gemini-4-neon",
        prompt="hello",
        staging_dir=tmp_path,
        json_schema=judge.PAIRWISE_JSON_SCHEMA,
    )
    assert g_cmd[0] == "agy"
    assert "--model" in g_cmd and "gemini-4-neon" in g_cmd
    assert "--no-server" in g_cmd
    assert "--sandbox" in g_cmd

    a_cmd = judge.build_astra_command(
        model="gpt-6.3-astra",
        effort="high",
        staging_dir=tmp_path,
        images=[tmp_path / "image_a.png", tmp_path / "image_b.png"],
        output_message_path=tmp_path / "_msg.txt",
    )
    assert a_cmd[:3] == ["codex", "exec", "-m"]
    assert "gpt-6.3-astra" in a_cmd
    assert "--effort" in a_cmd and "high" in a_cmd
    assert "--sandbox" in a_cmd and "read-only" in a_cmd
    assert a_cmd[-1] == "-"  # stdin prompt cannot be swallowed by variadic -i

    fenced = '```json\n{"winner": "B", "confidence": 82, "reason": "better eye catchlight"}\n```'
    parsed = judge.validate_pairwise_response(judge.extract_json_object(fenced))
    assert parsed == {"winner": "B", "confidence": 82.0, "reason": "better eye catchlight"}

    with pytest.raises(ValueError, match="Invalid pairwise winner"):
        judge.validate_pairwise_response({"winner": "candidate", "reason": "bad label"})

    with pytest.raises(ValueError, match="out of"):
        judge.validate_photo_score_response({"photo_score": 150, "reason": "overflow"})


# ---------------------------------------------------------------------------
# 6. Regression tests for Astra 6.3 Ultra audit fixes
# ---------------------------------------------------------------------------

def test_empty_pair_list_and_invalid_ballots_rejected(tmp_path: Path):
    pairs = _make_25_pairs(tmp_path)
    backend = judge.MockJudgeBackend()

    # Empty pair list must NEVER fail open to PROMOTE 0/0
    with pytest.raises(ValueError, match="non-empty"):
        judge.evaluate_suite_verdict([])
    with pytest.raises(ValueError, match="non-empty"):
        judge.run_pairwise_suite([], backend, ballots_per_pair=5)

    # Non-positive and even ballots_per_pair must be rejected
    for bad_n in (-1, 0, 2, 4):
        with pytest.raises(ValueError, match="odd integer >= 1"):
            judge.run_pairwise_suite(pairs, backend, ballots_per_pair=bad_n)
        with pytest.raises(ValueError, match="odd integer >= 1"):
            judge.decide_pair_outcome(0, 0, 0, 0, ballots_per_pair=bad_n)
        with pytest.raises(ValueError, match="odd integer >= 1"):
            judge.build_side_schedule(bad_n, random.Random(0))

    # Mismatched total vote count rejected
    with pytest.raises(ValueError, match="must equal ballots_per_pair"):
        judge.decide_pair_outcome(1, 0, 0, 0, ballots_per_pair=5)

    # Unknown outcome rejected
    with pytest.raises(ValueError, match="Invalid pair outcome"):
        judge.evaluate_suite_verdict([{"pair_id": "p0", "outcome": "mystery"}])


def test_part_swap_rejects_nonpositive_ballots_and_empty_manifest(tmp_path: Path):
    loft_path, target_path = _make_synthetic_pair(tmp_path, hw=(32, 32))
    summary = swap.build_blind_part_swap_pack(loft_path, target_path, tmp_path / "pack", seed=4)
    blind_dir = Path(summary["blind_dir"])
    with pytest.raises(ValueError, match=">= 1"):
        judge.run_part_swap_judging(blind_dir, judge.MockJudgeBackend(), ballots_per_item=0)
    with pytest.raises(ValueError, match=">= 1"):
        judge.run_part_swap_judging(blind_dir, judge.MockJudgeBackend(), ballots_per_item=-2)

    empty_dir = tmp_path / "empty_blind"
    empty_dir.mkdir()
    (empty_dir / "manifest.json").write_text(
        json.dumps({"schema_version": "blind_pack.v1", "item_count": 0, "items": []}),
        encoding="utf-8",
    )
    with pytest.raises(ValueError, match="no items"):
        judge.run_part_swap_judging(empty_dir, judge.MockJudgeBackend())


def test_staged_ab_and_part_swap_images_strip_all_metadata(tmp_path: Path):
    loft_path, target_path = _make_synthetic_pair(tmp_path, hw=(48, 48), with_metadata=True)
    # Confirm source images actually carry metadata chunks before staging
    assert set(swap.inspect_png_chunks(loft_path)) & swap.FORBIDDEN_PNG_METADATA_CHUNKS
    assert set(swap.inspect_png_chunks(target_path)) & swap.FORBIDDEN_PNG_METADATA_CHUNKS

    seen_chunks: list[list[str]] = []

    def _check_pairwise(img_a: Path, img_b: Path, tag: str) -> dict[str, object]:
        swap.verify_png_metadata_stripped(img_a)
        swap.verify_png_metadata_stripped(img_b)
        seen_chunks.append(swap.inspect_png_chunks(img_a))
        seen_chunks.append(swap.inspect_png_chunks(img_b))
        return {"winner": "A", "confidence": 80.0, "reason": "clean"}

    pairs = [{"pair_id": "meta_0", "candidate": str(loft_path), "baseline": str(target_path)}]
    judge.run_pairwise_suite(
        pairs, judge.MockJudgeBackend(pairwise_fn=_check_pairwise), ballots_per_pair=3, seed=1
    )
    assert len(seen_chunks) == 6
    for chunks in seen_chunks:
        assert not (set(chunks) & swap.FORBIDDEN_PNG_METADATA_CHUNKS)

    # Also verify direct stage_isolated_images strips metadata
    staging = tmp_path / "stage"
    staging.mkdir()
    [staged_one] = judge.stage_isolated_images([loft_path], ["portrait.png"], staging)
    swap.verify_png_metadata_stripped(staged_one)


def test_manifest_filename_swap_detected_and_rejected(tmp_path: Path):
    loft_path, target_path = _make_synthetic_pair(tmp_path, hw=(48, 48))
    summary = swap.build_blind_part_swap_pack(loft_path, target_path, tmp_path / "pack", seed=11)
    blind_dir = Path(summary["blind_dir"])
    key_path = Path(summary["key_path"])

    manifest_path = blind_dir / "manifest.json"
    manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
    # Swap filename+sha256 of item_001 and item_002 inside manifest so files still exist & hash individually!
    i0, i1 = manifest["items"][0], manifest["items"][1]
    i0["filename"], i1["filename"] = i1["filename"], i0["filename"]
    i0["sha256"], i1["sha256"] = i1["sha256"], i0["sha256"]
    manifest_path.write_text(json.dumps(manifest, indent=2), encoding="utf-8")

    # Both load_and_verify_escrow_key and run_part_swap_judging must reject the swap!
    with pytest.raises(ValueError, match="binding mismatch"):
        swap.load_and_verify_escrow_key(key_path, blind_dir=blind_dir)
    with pytest.raises(ValueError, match="binding mismatch"):
        judge.run_part_swap_judging(
            blind_dir, judge.MockJudgeBackend(), key_path=key_path, ballots_per_item=1, seed=1
        )


def test_hair_matte_equal_area_control_matches_matte_area(tmp_path: Path):
    loft_path, target_path = _make_synthetic_pair(tmp_path, hw=(96, 96))
    # Create a custom hair matte with an area clearly different from default hair ROI
    matte = np.zeros((96, 96), dtype=np.uint8)
    matte[10:30, 10:35] = 255  # 20 * 25 = 500 px
    matte_path = tmp_path / "custom_hair_matte.png"
    Image.fromarray(matte, "L").save(matte_path)

    summary = swap.build_blind_part_swap_pack(
        loft_path,
        target_path,
        tmp_path / "pack_hair_ctrl",
        hair_matte_path=matte_path,
        feather_px=0.0,
        seed=17,
        include_controls=True,
    )
    key = swap.load_and_verify_escrow_key(Path(summary["key_path"]))
    by_cond = {item["condition"]: item for item in key["items"]}
    assert by_cond["swap_hair"]["mask_area_px"] == 500
    assert by_cond["swap_control_hair"]["mask_area_px"] == 500
    assert by_cond["reverse_control_hair"]["mask_area_px"] == 500
