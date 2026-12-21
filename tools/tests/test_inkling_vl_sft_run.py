#!/usr/bin/env python3
"""Unit tests for tools/inkling_vl_sft_run.py and multimodal LoftRLEnv observations."""
from __future__ import annotations

import contextlib
import io
import json
import shutil
import struct
import subprocess
import sys
import tempfile
import types
import unittest
from pathlib import Path
from unittest import mock

TOOLS_DIR = Path(__file__).resolve().parents[1]
REPO_ROOT = TOOLS_DIR.parent
sys.path.insert(0, str(TOOLS_DIR))

import inkling_vl_sft_run as vl_sft
import loft_rl_env as rl_env


# ---------------------------------------------------------------------------
# Helpers for synthetic images (works with Pillow OR stdlib + cwebp/ffmpeg)
# ---------------------------------------------------------------------------

def _write_synthetic_webp(out_path: Path, width: int = 640, height: int = 360) -> None:
    """Create a real non-trivial WebP image without requiring Pillow in plain python3."""
    out_path.parent.mkdir(parents=True, exist_ok=True)
    try:
        from PIL import Image  # type: ignore

        im = Image.new("RGB", (width, height))
        px = im.load()
        for y in range(height):
            for x in range(width):
                px[x, y] = ((x * 255) // max(1, width - 1), (y * 255) // max(1, height - 1), 96)
        im.save(out_path, format="WEBP", quality=90)
        return
    except ImportError:
        pass

    # Write a binary PPM and convert with cwebp or ffmpeg.
    ppm_path = out_path.with_suffix(".ppm")
    header = f"P6\n{width} {height}\n255\n".encode("ascii")
    row_bytes = bytearray()
    for x in range(width):
        row_bytes.extend(((x * 255) // max(1, width - 1), 120, 80))
    body = bytes(row_bytes) * height
    ppm_path.write_bytes(header + body)
    try:
        cwebp = shutil.which("cwebp")
        if cwebp:
            subprocess.run(
                [cwebp, "-quiet", "-q", "85", str(ppm_path), "-o", str(out_path)],
                check=True,
                capture_output=True,
            )
            return
        ffmpeg = shutil.which("ffmpeg")
        if ffmpeg:
            subprocess.run(
                [ffmpeg, "-y", "-v", "error", "-i", str(ppm_path), str(out_path)],
                check=True,
                capture_output=True,
            )
            return
        raise RuntimeError("Need Pillow, cwebp, or ffmpeg to synthesize test WebP")
    finally:
        if ppm_path.exists():
            ppm_path.unlink()


def _read_jpeg_dimensions(jpeg_path: Path) -> tuple[int, int]:
    """Parse (width, height) from a JPEG file's SOF marker using pure stdlib."""
    data = jpeg_path.read_bytes()
    if len(data) < 4 or data[:2] != b"\xff\xd8":
        raise ValueError("Not a JPEG file")
    i = 2
    while i + 4 < len(data):
        if data[i] != 0xFF:
            i += 1
            continue
        while i < len(data) and data[i] == 0xFF:
            i += 1
        if i >= len(data):
            break
        marker = data[i]
        i += 1
        if marker in (0xD8, 0xD9, 0x01) or (0xD0 <= marker <= 0xD7):
            continue
        if i + 2 > len(data):
            break
        seg_len = struct.unpack(">H", data[i : i + 2])[0]
        if marker in (0xC0, 0xC1, 0xC2, 0xC3, 0xC5, 0xC6, 0xC7, 0xC9, 0xCA, 0xCB, 0xCD, 0xCE, 0xCF):
            height, width = struct.unpack(">HH", data[i + 3 : i + 7])
            return width, height
        i += seg_len
    raise ValueError("SOF marker not found in JPEG")


# ---------------------------------------------------------------------------
# Synthetic multimodal dataset & fake Tinker / Renderer helpers
# ---------------------------------------------------------------------------

def _make_row_meta(
    idx: int,
    *,
    bucket: str = "1b_loft_multimodal_visual",
    group_id: str | None = None,
    est_tokens: int = 8_000,
    image_count: int = 2,
    masked_prefix_msg_count: int = 0,
    source_model: str = "gemini-4-neon",
) -> vl_sft.MultimodalRowMeta:
    gid = group_id or f"study_{idx:04d}"
    return vl_sft.MultimodalRowMeta(
        row_index=idx,
        byte_offset=idx * 512,
        key=f"vl_key_{idx:05d}",
        source_file=f"/tmp/loft/{gid}.jsonl",
        source_model=source_model,
        source_study_id=gid,
        quality_label="gold",
        est_tokens=est_tokens,
        image_count=image_count,
        masked_prefix_msg_count=masked_prefix_msg_count,
        bucket=bucket,
        group_id=gid,
    )


class _FakeModelInput:
    def __init__(self, chunks: list[dict[str, object]]):
        self.chunks = chunks
        self.length = sum(int(c["length"]) for c in chunks)


class _FakeTensorData:
    def __init__(self, *, data, dtype: str, shape: list[int]):
        self.data = list(data)
        self.dtype = dtype
        self.shape = list(shape)


class _FakeDatum:
    def __init__(self, *, model_input, loss_fn_inputs):
        self.model_input = model_input
        self.loss_fn_inputs = loss_fn_inputs


class _FakeVLRenderer:
    """Deterministic fake TmlV0Renderer with exact extension property for unit tests."""

    def __init__(self) -> None:
        self.calls: list[tuple[list[dict[str, object]], object]] = []

    def build_supervised_example(self, messages, train_on_what="ALL_ASSISTANT_MESSAGES", effort=None):
        self.calls.append((messages, train_on_what))
        chunks: list[dict[str, object]] = []
        weights: list[float] = []
        for msg_idx, msg in enumerate(messages):
            role = msg["role"]
            is_asst = role == "assistant"
            w_val = 1.0 if is_asst else 0.0
            content = msg["content"]
            if isinstance(content, str):
                n_tok = max(2, len(content.split()))
                toks = [1000 + msg_idx * 100 + t for t in range(n_tok)]
                chunks.append({"kind": "text", "tokens": toks, "length": n_tok})
                weights.extend([w_val] * n_tok)
            elif isinstance(content, list):
                for p_idx, part in enumerate(content):
                    if part["type"] == "text":
                        n_tok = max(2, len(str(part["text"]).split()))
                        toks = [2000 + msg_idx * 100 + p_idx * 10 + t for t in range(n_tok)]
                        chunks.append({"kind": "text", "tokens": toks, "length": n_tok})
                        weights.extend([w_val] * n_tok)
                    elif part["type"] == "image":
                        # 4 image tokens, always 0 loss weight.
                        chunks.append({"kind": "image", "image": part["image"], "length": 4})
                        weights.extend([0.0] * 4)
        # Ensure at least one assistant token exists when called.
        if not any(w > 0 for w in weights):
            raise ValueError("FakeVLRenderer found no assistant turn to train")
        return _FakeModelInput(chunks), weights


def _fake_datum_from_model_input_weights(model_input: _FakeModelInput, weights, max_length: int | None = None):
    flat_tokens: list[int] = []
    for c in model_input.chunks:
        if c["kind"] == "text":
            flat_tokens.extend(c["tokens"])  # type: ignore[arg-type]
        else:
            flat_tokens.extend([0] * int(c["length"]))
    w_list = [float(w) for w in weights]
    if max_length is not None and len(flat_tokens) > max_length:
        flat_tokens = flat_tokens[:max_length]
        w_list = w_list[:max_length]
    target_tokens = flat_tokens[1:]
    shifted_weights = w_list[1 : len(target_tokens) + 1]
    shifted_mi = _FakeModelInput([{"kind": "text", "tokens": flat_tokens[:-1], "length": len(target_tokens)}])
    return _FakeDatum(
        model_input=shifted_mi,
        loss_fn_inputs={
            "target_tokens": _FakeTensorData(data=target_tokens, dtype="int64", shape=[len(target_tokens)]),
            "weights": _FakeTensorData(data=shifted_weights, dtype="float32", shape=[len(shifted_weights)]),
        },
    )


# ---------------------------------------------------------------------------
# 1. Multipart image_path resolution & masked_prefix_msg_count zero-masking
# ---------------------------------------------------------------------------

class TestMultimodalResolutionAndPrefixMasking(unittest.TestCase):
    def test_image_path_resolution_and_validation(self):
        with tempfile.TemporaryDirectory() as td:
            ds_dir = Path(td)
            img_rel = Path("images") / "abc123.jpg"
            img_abs = ds_dir / img_rel
            img_abs.parent.mkdir(parents=True, exist_ok=True)
            img_abs.write_bytes(b"\xff\xd8\xff\xd9")

            msgs = [
                {"role": "system", "content": "Loft visual specialist."},
                {
                    "role": "user",
                    "content": [
                        {"type": "text", "text": "Inspect this Loft render:"},
                        {"type": "image_path", "path": str(img_rel)},
                    ],
                },
                {
                    "role": "assistant",
                    "content": "The silhouette reads cleanly; I will deepen roughness contrast.",
                    "train_loss_mask": False,
                },
            ]
            resolved = vl_sft.resolve_multimodal_messages(msgs, dataset_dir=ds_dir)
            self.assertEqual(len(resolved), 3)
            self.assertEqual(resolved[0], {"role": "system", "content": "Loft visual specialist."})
            self.assertEqual(
                resolved[1]["content"],
                [
                    {"type": "text", "text": "Inspect this Loft render:"},
                    {"type": "image", "image": str(img_abs.resolve())},
                ],
            )
            # Non-schema metadata keys like train_loss_mask must be stripped.
            self.assertNotIn("train_loss_mask", resolved[2])

            # Missing image raises FileNotFoundError.
            bad_missing = [
                {"role": "user", "content": [{"type": "image_path", "path": "images/nope.jpg"}]},
            ]
            with self.assertRaises(FileNotFoundError):
                vl_sft.resolve_multimodal_messages(bad_missing, dataset_dir=ds_dir)

            # Unsupported content part type raises ValueError.
            bad_part = [
                {"role": "user", "content": [{"type": "audio_blob", "data": "xyz"}]},
            ]
            with self.assertRaises(ValueError):
                vl_sft.resolve_multimodal_messages(bad_part, dataset_dir=ds_dir)

    def test_masked_prefix_zeroes_turn1_assistant_and_batch_normalizes(self):
        with tempfile.TemporaryDirectory() as td:
            ds_dir = Path(td)
            img1 = ds_dir / "images" / "frame1.jpg"
            img2 = ds_dir / "images" / "frame2.jpg"
            img1.parent.mkdir(parents=True, exist_ok=True)
            img1.write_bytes(b"\xff\xd8\xff\xd9")
            img2.write_bytes(b"\xff\xd8\xff\xd9")

            messages = [
                {"role": "system", "content": "System prompt words"},
                {
                    "role": "user",
                    "content": [
                        {"type": "text", "text": "Turn one user prompt"},
                        {"type": "image_path", "path": "images/frame1.jpg"},
                    ],
                },
                {
                    "role": "assistant",
                    "content": "Turn one masked assistant reply words",
                    "train_loss_mask": False,
                },
                {
                    "role": "user",
                    "content": [
                        {"type": "text", "text": "Turn two critique"},
                        {"type": "image_path", "path": "images/frame2.jpg"},
                    ],
                },
                {
                    "role": "assistant",
                    "content": "Turn two trained assistant fix",
                },
            ]
            renderer = _FakeVLRenderer()

            # Unmasked baseline (masked_prefix_msg_count = 0): both assistant turns supervised.
            meta_unmasked = _make_row_meta(0, masked_prefix_msg_count=0, image_count=2)
            ex_unmasked = vl_sft.render_multimodal_example(
                vl_sft.MultimodalRowPayload(meta=meta_unmasked, messages=messages),
                dataset_dir=ds_dir,
                renderer=renderer,
                max_length=vl_sft.CTX_64K,
                train_on_what="ALL_ASSISTANT_MESSAGES",
                datum_fn=_fake_datum_from_model_input_weights,
            )
            # Turn 1 assistant has 6 words, Turn 2 assistant has 5 words -> 11 supervised tokens.
            self.assertEqual(ex_unmasked.trained_tokens, 11)
            self.assertEqual(ex_unmasked.prefix_masked_tokens, 0)

            # Masked prefix (masked_prefix_msg_count = 3 -> masks system + user1 + assistant1!).
            meta_masked = _make_row_meta(1, masked_prefix_msg_count=3, image_count=2)
            ex_masked = vl_sft.render_multimodal_example(
                vl_sft.MultimodalRowPayload(meta=meta_masked, messages=messages),
                dataset_dir=ds_dir,
                renderer=renderer,
                max_length=vl_sft.CTX_64K,
                train_on_what="ALL_ASSISTANT_MESSAGES",
                datum_fn=_fake_datum_from_model_input_weights,
            )
            # Only Turn 2 assistant (5 tokens) remains supervised!
            self.assertEqual(ex_masked.trained_tokens, 5)
            # Prefix length = 3 (sys) + 4 (u1 text) + 4 (u1 img) + 6 (a1 text) = 17.
            self.assertEqual(ex_masked.prefix_masked_tokens, 17)
            # Shifted weights before index 16 (original index 17) must all be 0.0.
            self.assertTrue(all(w == 0.0 for w in ex_masked.raw_weights[:16]))
            self.assertEqual(sum(1 for w in ex_masked.raw_weights if w > 0.0), 5)

            # Batch weight normalization across [ex_unmasked (11), ex_masked (5)] -> divisor = 16.
            fake_tinker = types.SimpleNamespace(Datum=_FakeDatum, TensorData=_FakeTensorData)
            datums = vl_sft.normalize_batch_datums(
                [ex_unmasked, ex_masked],
                normalize_by_batch=True,
                tinker_mod=fake_tinker,
            )
            total_w = sum(sum(d.loss_fn_inputs["weights"].data) for d in datums)
            self.assertAlmostEqual(total_w, 1.0, places=12)
            self.assertAlmostEqual(sum(datums[0].loss_fn_inputs["weights"].data), 11.0 / 16.0, places=12)
            self.assertAlmostEqual(sum(datums[1].loss_fn_inputs["weights"].data), 5.0 / 16.0, places=12)

            # Exact local NLL ignores masked (0-weight) tokens even if huge logprobs appear there.
            lp_unmasked = [-1.0 if w > 0 else -999.0 for w in ex_unmasked.raw_weights]
            lp_masked = [-2.0 if w > 0 else -888.0 for w in ex_masked.raw_weights]
            nll, toks = vl_sft.compute_multimodal_assistant_nll(
                [ex_unmasked, ex_masked], [lp_unmasked, lp_masked]
            )
            self.assertEqual(toks, 16)
            self.assertAlmostEqual(nll, (11 * 1.0 + 5 * 2.0) / 16.0, places=12)

            # Non-finite logprob raises ValueError.
            bad_lp = list(lp_masked)
            bad_lp[0] = float("nan")
            with self.assertRaises(ValueError):
                vl_sft.compute_multimodal_assistant_nll([ex_masked], [bad_lp])

    def test_real_tml_v0_renderer_when_installed(self):
        """Runs live local TmlV0Renderer + datum_from_model_input_weights when available."""
        try:
            import tinker_cookbook  # noqa: F401
            from PIL import Image  # type: ignore
        except ImportError:
            self.skipTest("tinker_cookbook/PIL not installed in this interpreter")

        renderer, train_on_what, datum_fn = vl_sft.build_tinker_vl_renderer(
            "thinkingmachines/Inkling-2-Small"
        )
        with tempfile.TemporaryDirectory() as td:
            ds_dir = Path(td)
            img = ds_dir / "images" / "sample.jpg"
            img.parent.mkdir(parents=True, exist_ok=True)
            Image.new("RGB", (64, 64), (100, 140, 200)).save(img, format="JPEG")

            messages = [
                {"role": "system", "content": "You are a Loft 3D expert."},
                {
                    "role": "user",
                    "content": [
                        {"type": "text", "text": "Critique this render."},
                        {"type": "image_path", "path": "images/sample.jpg"},
                    ],
                },
                {"role": "assistant", "content": "Turn one rough draft."},
                {"role": "user", "content": "Now polish lighting."},
                {"role": "assistant", "content": "Refined key light and rim bounce."},
            ]
            ex0 = vl_sft.render_multimodal_example(
                vl_sft.MultimodalRowPayload(meta=_make_row_meta(0, masked_prefix_msg_count=0), messages=messages),
                dataset_dir=ds_dir,
                renderer=renderer,
                max_length=vl_sft.CTX_64K,
                train_on_what=train_on_what,
                datum_fn=datum_fn,
            )
            ex_m = vl_sft.render_multimodal_example(
                vl_sft.MultimodalRowPayload(meta=_make_row_meta(1, masked_prefix_msg_count=3), messages=messages),
                dataset_dir=ds_dir,
                renderer=renderer,
                max_length=vl_sft.CTX_64K,
                train_on_what=train_on_what,
                datum_fn=datum_fn,
            )
            self.assertGreater(ex_m.prefix_masked_tokens, 0)
            self.assertGreater(ex_m.trained_tokens, 0)
            self.assertLess(ex_m.trained_tokens, ex0.trained_tokens)


# ---------------------------------------------------------------------------
# 2. Grouped zero-leakage split & 2-stage <=64K / >64K cost/savings math
# ---------------------------------------------------------------------------

class TestSplitAndTwoStageCostMath(unittest.TestCase):
    def test_grouped_split_zero_leakage_and_two_stage_savings(self):
        rows: list[vl_sft.MultimodalRowMeta] = []
        idx = 0
        for bucket in ("1_gold_tinker_rollouts_loft", "1b_loft_multimodal_visual"):
            for g in range(8):
                gid = f"{bucket}_g{g}"
                # 2 segments per group: one <=64K, one >64K (verifies group atomicity across tiers).
                rows.append(_make_row_meta(idx, bucket=bucket, group_id=gid, est_tokens=40_000, image_count=3))
                idx += 1
                rows.append(_make_row_meta(idx, bucket=bucket, group_id=gid, est_tokens=110_000, image_count=6))
                idx += 1

        plan = vl_sft.build_plan(
            rows,
            dataset_path=Path("fake_multimodal.jsonl"),
            preset_name="multimodal-polish",
            val_frac=0.15,
            max_val_rows=8,
            eval_every=10,
            save_every=10,
            seed=42,
        )
        sched_a = plan["schedule"]["stage_a"]
        sched_b = plan["schedule"]["stage_b"]
        a_rows = [r for b in sched_a["batches"] for r in b]
        b_rows = [r for b in sched_b["batches"] for r in b]
        val_rows = plan["schedule"]["val_all"]

        # Zero group leakage across Stage A, Stage B, and Val.
        train_groups = {r["group_id"] for r in a_rows + b_rows}
        val_groups = {r["group_id"] for r in val_rows}
        self.assertTrue(len(val_groups) > 0)
        self.assertEqual(train_groups & val_groups, set())

        # Strict tier partitioning: <=64K in Stage A ($1.50/1M), >64K..256K in Stage B ($3.00/1M).
        self.assertEqual(sched_a["model"], "thinkingmachines/Inkling-2-Small")
        self.assertEqual(sched_b["model"], "thinkingmachines/Inkling-2-Small:peft:262144")
        self.assertTrue(len(a_rows) > 0 and len(b_rows) > 0)
        self.assertTrue(all(r["est_tokens"] <= vl_sft.CTX_64K for r in a_rows))
        self.assertTrue(all(vl_sft.CTX_64K < r["est_tokens"] <= vl_sft.CTX_256K for r in b_rows))

        # Exact cost and savings arithmetic.
        tok_a = sum(r["est_tokens"] for r in a_rows)
        tok_b = sum(r["est_tokens"] for r in b_rows)
        val_a_toks = sum(r["est_tokens"] for r in plan["schedule"]["val_le64k"]) * len(sched_a["eval_steps"])
        val_b_toks = sum(r["est_tokens"] for r in plan["schedule"]["val_all"]) * len(sched_b["eval_steps"])

        expected_a = tok_a * 1.50 / 1e6
        expected_b = tok_b * 3.00 / 1e6
        expected_val = (val_a_toks * 1.50 + val_b_toks * 3.00) / 1e6
        expected_total = expected_a + expected_b + expected_val
        expected_flat = (tok_a + tok_b + val_a_toks + val_b_toks) * 3.00 / 1e6
        expected_saved = (tok_a + val_a_toks) * 1.50 / 1e6

        costs = plan["costs"]
        self.assertAlmostEqual(costs["stage_a_train_usd"], expected_a, places=6)
        self.assertAlmostEqual(costs["stage_b_train_usd"], expected_b, places=6)
        self.assertAlmostEqual(costs["val_total_usd"], expected_val, places=6)
        self.assertAlmostEqual(costs["total_usd"], expected_total, places=6)
        self.assertAlmostEqual(costs["flat_256k_total_usd"], expected_flat, places=6)
        self.assertAlmostEqual(costs["savings_vs_flat_256k_usd"], expected_saved, places=6)

        # Default Dimuon polish LR is 4e-4, rank 64, linear to 0.0, epochs 1.
        cfg = plan["config"]
        self.assertEqual(cfg["optimizer"], "dimuon")
        self.assertAlmostEqual(cfg["lr"], 4.0e-4, places=12)
        self.assertEqual(cfg["lr_schedule"], "linear")
        self.assertAlmostEqual(cfg["min_lr_ratio"], 0.0, places=12)
        self.assertEqual(cfg["rank"], 64)
        self.assertEqual(cfg["epochs"], 1)

        # Multi-epoch scaling check.
        plan_2ep = vl_sft.build_plan(
            rows,
            dataset_path=Path("fake_multimodal.jsonl"),
            preset_name="multimodal-polish",
            val_frac=0.15,
            max_val_rows=8,
            epochs=2,
            seed=42,
        )
        self.assertEqual(plan_2ep["summary"]["stage_a_train_tokens"], 2 * tok_a)
        self.assertEqual(plan_2ep["summary"]["stage_b_train_tokens"], 2 * tok_b)

    def test_smoke_free_preset_is_zero_cost_and_prefers_images(self):
        rows = [
            _make_row_meta(0, group_id="g0", est_tokens=4_000, image_count=0),
            _make_row_meta(1, group_id="g1", est_tokens=5_000, image_count=2),
            _make_row_meta(2, group_id="g2", est_tokens=6_000, image_count=3),
            _make_row_meta(3, group_id="g3", est_tokens=7_000, image_count=1),
            _make_row_meta(4, group_id="g4", est_tokens=8_000, image_count=2),
            _make_row_meta(5, group_id="g5", est_tokens=9_000, image_count=4),
            _make_row_meta(6, group_id="g6", est_tokens=10_000, image_count=2),
        ]
        plan = vl_sft.build_plan(rows, dataset_path=Path("fake.jsonl"), preset_name="smoke-free")
        self.assertEqual(plan["config"]["stage_a_model"], "thinkingmachines/Inkling-2-Mini:peft:65536:free")
        self.assertFalse(plan["config"]["two_stage"])
        self.assertEqual(plan["costs"]["total_usd"], 0.0)
        self.assertEqual(plan["costs"]["total_microusd"], 0)
        self.assertEqual(plan["summary"]["stage_a_steps"], 2)
        self.assertGreater(plan["summary"]["train_images_total"], 0)
        self.assertGreater(plan["summary"]["val_images_total"], 0)


# ---------------------------------------------------------------------------
# 3. Pipelined execution, init_checkpoint handoff, Dimuon, string metadata
# ---------------------------------------------------------------------------

class TestPipelinedExecutionAndInitCheckpoint(unittest.TestCase):
    def _write_dataset(self, ds_dir: Path) -> Path:
        img_dir = ds_dir / "images"
        img_dir.mkdir(parents=True, exist_ok=True)
        img_file = img_dir / "frame.jpg"
        img_file.write_bytes(b"\xff\xd8\xff\xd9")

        ds_path = ds_dir / "multimodal_segments.jsonl"
        with ds_path.open("w", encoding="utf-8") as fh:
            # 6 short rows (<=64K) and 3 long rows (>64K) across distinct groups.
            specs = [
                (f"short_{i}", 4_000, 0 if i % 2 == 0 else 3) for i in range(7)
            ] + [
                (f"long_{i}", 80_000, 0) for i in range(3)
            ]
            for idx, (gid, est_toks, mask_prefix) in enumerate(specs):
                rec = {
                    "schema_version": vl_sft.SCHEMA_VERSION_INPUT,
                    "key": f"k_{idx:03d}",
                    "source_file": f"/tmp/loft/{gid}.jsonl",
                    "source_model": "gemini-4-neon",
                    "source_study_id": gid,
                    "quality_label": "gold",
                    "est_tokens": est_toks,
                    "image_count": 1,
                    "masked_prefix_msg_count": mask_prefix,
                    "messages": [
                        {"role": "system", "content": "Loft multimodal expert"},
                        {
                            "role": "user",
                            "content": [
                                {"type": "text", "text": f"Inspect frame for {gid}"},
                                {"type": "image_path", "path": "images/frame.jpg"},
                            ],
                        },
                        {"role": "assistant", "content": "Turn one initial analysis words"},
                        {"role": "user", "content": "Refine material roughness"},
                        {"role": "assistant", "content": "Updated ggx roughness cleanly"},
                    ],
                }
                fh.write(json.dumps(rec) + "\n")
        return ds_path

    def _make_fake_tinker_service(self):
        trace: list[tuple[str, object]] = []
        init_calls: list[dict[str, object]] = []
        opt_params_seen: list[object] = []
        metadata_seen: list[dict[str, object]] = []

        class _Future:
            def __init__(self, tag: str, step_id: object, payload: object):
                self._tag = tag
                self._step_id = step_id
                self._payload = payload

            def result(self):
                trace.append((f"await_{self._tag}", self._step_id))
                return self._payload

        class _FakeClient:
            def __init__(self, client_tag: str):
                self.client_tag = client_tag
                self.fb_count = 0
                self.opt_count = 0

            def forward_backward(self, datums, loss_fn):
                self.fb_count += 1
                sid = f"{self.client_tag}:{self.fb_count}"
                trace.append(("submit_fb", sid))
                # Verify batch weight normalization sums to 1.0 on every train step!
                total_w = sum(sum(d.loss_fn_inputs["weights"].data) for d in datums)
                assert abs(total_w - 1.0) < 1e-6, f"Expected normalized weights sum 1.0, got {total_w}"
                outputs = [
                    {"logprobs": [-0.5] * len(d.loss_fn_inputs["target_tokens"].data)}
                    for d in datums
                ]
                return _Future("fb", sid, types.SimpleNamespace(loss_fn_outputs=outputs))

            def optim_step(self, params):
                self.opt_count += 1
                sid = f"{self.client_tag}:{self.opt_count}"
                opt_params_seen.append(params)
                trace.append(("submit_opt", sid))
                return _Future("opt", sid, types.SimpleNamespace(ok=True))

            def forward(self, datums, loss_fn):
                trace.append(("val_forward", (self.client_tag, len(datums))))
                outputs = [
                    {"logprobs": [-0.25] * len(d.loss_fn_inputs["target_tokens"].data)}
                    for d in datums
                ]
                return _Future("val", self.client_tag, types.SimpleNamespace(loss_fn_outputs=outputs))

            def save_state(self, *, name, user_metadata):
                metadata_seen.append(dict(user_metadata))
                trace.append(("save_state", name))
                return _Future("save_state", name, types.SimpleNamespace(path=f"tinker://run/weights/{name}"))

            def save_weights_for_sampler(self, *, name, user_metadata):
                metadata_seen.append(dict(user_metadata))
                trace.append(("save_sampler", name))
                return _Future("save_sampler", name, types.SimpleNamespace(path=f"tinker://run/sampler/{name}"))

        class _FakeService:
            def __init__(self):
                self.closed_status: str | None = None

            def get_console_url(self):
                return "https://tinker.test/run"

            def create_training_client_from_state(self, state_path, *, base_model, optimizer=None):
                init_calls.append(
                    {
                        "method": "from_state",
                        "state_path": state_path,
                        "base_model": base_model,
                        "optimizer": optimizer,
                    }
                )
                tag = "B" if "262144" in base_model else "A"
                return _Future("init_client", tag, _FakeClient(tag))

            def create_training_client_from_state_with_optimizer(self, state_path, *, base_model):
                init_calls.append(
                    {
                        "method": "from_state_with_optimizer",
                        "state_path": state_path,
                        "base_model": base_model,
                    }
                )
                tag = "B" if "262144" in base_model else "A"
                return _Future("init_client", tag, _FakeClient(tag))

            def create_lora_training_client(self, base_model, *, rank, seed, optimizer=None):
                init_calls.append(
                    {
                        "method": "fresh_lora",
                        "base_model": base_model,
                        "rank": rank,
                        "seed": seed,
                        "optimizer": optimizer,
                    }
                )
                tag = "B" if "262144" in base_model else "A"
                return _Future("init_client", tag, _FakeClient(tag))

            def close(self, status, detail=""):
                self.closed_status = status
                return _Future("close", status, types.SimpleNamespace(ok=True))

        class _Rec:
            def __init__(self, kind: str, **kwargs):
                self.kind = kind
                self.kwargs = kwargs

        fake_tinker_mod = types.SimpleNamespace(Datum=_FakeDatum, TensorData=_FakeTensorData)
        fake_tinker_types = types.SimpleNamespace(
            DimuonOptimizerConfig=lambda: _Rec("DimuonOptimizerConfig"),
            DimuonParams=lambda **kw: _Rec("DimuonParams", **kw),
            AdamOptimizerConfig=lambda: _Rec("AdamOptimizerConfig"),
            AdamParams=lambda **kw: _Rec("AdamParams", **kw),
        )
        return _FakeService(), fake_tinker_mod, fake_tinker_types, trace, init_calls, opt_params_seen, metadata_seen

    def test_two_stage_init_checkpoint_pipelining_dimuon_and_string_metadata(self):
        with tempfile.TemporaryDirectory() as td:
            td_path = Path(td)
            ds_path = self._write_dataset(td_path / "ds")
            out_dir = td_path / "vl-run"

            rows = vl_sft.index_multimodal_jsonl(ds_path)
            self.assertEqual(len(rows), 10)

            init_ckpt = "tinker://pass1-run/weights/stage_b_final"
            plan = vl_sft.build_plan(
                rows,
                dataset_path=ds_path,
                preset_name="multimodal-polish",
                val_frac=0.15,
                max_val_rows=2,
                optimizer="dimuon",
                lr_schedule="linear",
                lr=4.0e-4,
                min_lr_ratio=0.0,
                warmup_steps=0,
                rank=64,
                max_seqs_per_batch_64k=1,
                max_seqs_per_batch_256k=1,
                pipeline=True,
                eval_every=3,
                save_every=3,
                init_checkpoint=init_ckpt,
                seed=7,
            )
            stage_a_steps = plan["summary"]["stage_a_steps"]
            stage_b_steps = plan["summary"]["stage_b_steps"]
            self.assertGreaterEqual(stage_a_steps, 4)
            self.assertGreaterEqual(stage_b_steps, 1)

            service, ft_mod, ft_types, trace, init_calls, opt_params, metadata_seen = (
                self._make_fake_tinker_service()
            )
            renderer = _FakeVLRenderer()

            with contextlib.redirect_stdout(io.StringIO()):
                summary = vl_sft.execute_training(
                    plan,
                    out_dir=out_dir,
                    execute=True,
                    allow_paid=True,
                    budget_usd=max(10.0, plan["costs"]["total_usd"] * 2.0),
                    resume=False,
                    init_checkpoint=init_ckpt,
                    service=service,
                    renderer=renderer,
                    train_on_what="ALL_ASSISTANT_MESSAGES",
                    datum_fn=_fake_datum_from_model_input_weights,
                    tinker_mod=ft_mod,
                    tinker_types=ft_types,
                )

            self.assertEqual(service.closed_status, "success")
            self.assertEqual(summary["global_steps_completed"], stage_a_steps + stage_b_steps)
            self.assertAlmostEqual(summary["last_train_loss"], 0.5, places=6)
            self.assertAlmostEqual(summary["last_validation"]["val_nll"], 0.25, places=6)

            # Verify Stage A initialized from --init-checkpoint with DimuonOptimizerConfig!
            self.assertEqual(len(init_calls), 2)
            self.assertEqual(init_calls[0]["method"], "from_state")
            self.assertEqual(init_calls[0]["state_path"], init_ckpt)
            self.assertEqual(init_calls[0]["base_model"], "thinkingmachines/Inkling-2-Small")
            self.assertEqual(init_calls[0]["optimizer"].kind, "DimuonOptimizerConfig")

            # Verify Stage B handed off seamlessly from Stage A final state on 256K tier with Dimuon!
            self.assertEqual(init_calls[1]["method"], "from_state")
            self.assertEqual(init_calls[1]["state_path"], summary["stage_a_final_state_path"])
            self.assertEqual(init_calls[1]["base_model"], "thinkingmachines/Inkling-2-Small:peft:262144")
            self.assertEqual(init_calls[1]["optimizer"].kind, "DimuonOptimizerConfig")

            # Verify DimuonParams with linear LR 4e-4 -> 0.0 across all steps.
            self.assertEqual(len(opt_params), stage_a_steps + stage_b_steps)
            self.assertTrue(all(p.kind == "DimuonParams" for p in opt_params))
            self.assertAlmostEqual(opt_params[0].kwargs["learning_rate"], 4.0e-4, places=12)
            self.assertAlmostEqual(opt_params[-1].kwargs["learning_rate"], 0.0, places=12)

            # Verify EVERY user_metadata dict has strictly string keys AND string values!
            self.assertGreaterEqual(len(metadata_seen), 4)
            for md in metadata_seen:
                for k, v in md.items():
                    self.assertIsInstance(k, str)
                    self.assertIsInstance(v, str, f"user_metadata[{k!r}] must be str, got {type(v)}")
                self.assertEqual(md["init_checkpoint"], init_ckpt)

            # Verify 1-clock-cycle lookahead pipelining on Stage A:
            # Every step pairs submit_fb + submit_opt back-to-back.
            for k in range(1, stage_a_steps + 1):
                i_fb = trace.index(("submit_fb", f"A:{k}"))
                i_opt = trace.index(("submit_opt", f"A:{k}"))
                self.assertEqual(i_opt, i_fb + 1)
            # Step 2 submitted BEFORE step 1 awaited; step 3 BEFORE step 2!
            self.assertLess(trace.index(("submit_opt", "A:2")), trace.index(("await_fb", "A:1")))
            self.assertLess(trace.index(("submit_opt", "A:3")), trace.index(("await_fb", "A:2")))
            # Barrier flush at step 3: await_opt(A:3) completes BEFORE save_state & step 4!
            i_await3 = trace.index(("await_opt", "A:3"))
            i_save3 = trace.index(("save_state", "vl-run-stage_a-step0003"))
            i_sub4 = trace.index(("submit_fb", "A:4"))
            self.assertLess(i_await3, i_save3)
            self.assertLess(i_save3, i_sub4)

            # Verify plan.json, state.json, budget.jsonl, summary.json written cleanly.
            self.assertTrue((out_dir / "plan.json").is_file())
            self.assertTrue((out_dir / "state.json").is_file())
            self.assertTrue((out_dir / "budget.jsonl").is_file())
            self.assertTrue((out_dir / "summary.json").is_file())


# ---------------------------------------------------------------------------
# 4. BudgetLedger hard cap & safety gates
# ---------------------------------------------------------------------------

class TestBudgetLedgerAndSafetyGates(unittest.TestCase):
    def test_hard_cap_reconciliation_and_safety_gates(self):
        with tempfile.TemporaryDirectory() as td:
            bpath = Path(td) / "budget.jsonl"
            ledger = vl_sft.BudgetLedger(bpath, cap_usd=3.00)

            e1 = ledger.reserve(
                operation="forward_backward",
                model="thinkingmachines/Inkling-2-Small",
                tokens=1_000_000,
                stage="stage_a",
                step=1,
            )
            self.assertEqual(e1["reserve_microusd"], 1_500_000)

            e2 = ledger.reserve(
                operation="forward",
                model="thinkingmachines/Inkling-2-Small:peft:262144",
                tokens=500_000,
                stage="stage_b",
                step=0,
            )
            self.assertEqual(e2["cumulative_microusd"], 3_000_000)

            # Even 1 token over cap must abort BEFORE writing to disk.
            before = bpath.read_text(encoding="utf-8").splitlines()
            with self.assertRaises(vl_sft.BudgetExceededError):
                ledger.reserve(
                    operation="forward_backward",
                    model="thinkingmachines/Inkling-2-Small",
                    tokens=1,
                    stage="stage_a",
                    step=2,
                )
            after = bpath.read_text(encoding="utf-8").splitlines()
            self.assertEqual(len(before), len(after))

            # Tampering fails reconciliation on reload.
            tampered = json.loads(after[-1])
            tampered["cumulative_microusd"] += 1
            bpath.write_text(after[0] + "\n" + json.dumps(tampered) + "\n", encoding="utf-8")
            with self.assertRaises(ValueError):
                vl_sft.BudgetLedger(bpath, cap_usd=5.00)

        # Safety gates: --execute, --allow-paid, --budget-usd >= planned.
        with self.assertRaises(ValueError):
            vl_sft.validate_execution_gates(planned_total_usd=0.0, execute=False, allow_paid=False, budget_usd=0.0)
        self.assertEqual(
            vl_sft.validate_execution_gates(planned_total_usd=0.0, execute=True, allow_paid=False, budget_usd=None),
            0.0,
        )
        with self.assertRaises(ValueError):
            vl_sft.validate_execution_gates(planned_total_usd=12.5, execute=True, allow_paid=False, budget_usd=20.0)
        with self.assertRaises(ValueError):
            vl_sft.validate_execution_gates(planned_total_usd=12.5, execute=True, allow_paid=True, budget_usd=10.0)
        self.assertEqual(
            vl_sft.validate_execution_gates(planned_total_usd=12.5, execute=True, allow_paid=True, budget_usd=15.0),
            15.0,
        )


# ---------------------------------------------------------------------------
# 5. LoftRLEnv include_render_image=True JPEG conversion & multipart feedback
# ---------------------------------------------------------------------------

class TestLoftRLEnvMultimodalObservations(unittest.TestCase):
    def setUp(self) -> None:
        self.task = rl_env.LoftRLTask(
            task_id="test_vl_obs",
            family="seeded",
            seed_scene=None,
            brief="Craft a glowing lantern shrine.",
            baseline="",
            goal="Include stepped plinth, lantern, and warm lighting.",
            measure="Check passes and render shows clean silhouette.",
        )

    def test_convert_render_to_jpeg_resizes_to_le_512(self):
        with tempfile.TemporaryDirectory() as td:
            src_webp = Path(td) / "render_t0.webp"
            out_jpg = Path(td) / "render_t0.jpg"
            _write_synthetic_webp(src_webp, width=640, height=360)

            res = rl_env.convert_render_to_jpeg(src_webp, out_jpg, max_dim=512)
            self.assertIsNotNone(res)
            self.assertEqual(res, out_jpg)
            self.assertTrue(out_jpg.is_file())
            w, h = _read_jpeg_dimensions(out_jpg)
            self.assertLessEqual(max(w, h), 512)
            self.assertEqual(w, 512)
            self.assertLessEqual(h, 512)

    def test_include_render_image_attaches_jpeg_and_multipart_message(self):
        minimal_scene = (
            "use stdlib::sdf::solid::{box_sdf}\n"
            "use stdlib::materials::bsdf::{lambert}\n"
            "kind Box @World () {\n"
            "  trace(p) = box_sdf(p, [0.5, 0.5, 0.5])\n"
            "  material(p, n) = lambert([0.4, 0.3, 0.2])\n"
            "}\n"
            "build { emit Box() }\n"
        )
        reply = f'Plan: simple first draft to inspect render.\n\n<file path="scene.loft">\n{minimal_scene}</file>'

        fake_check = rl_env.CheckResult(
            passed=True,
            returncode=0,
            stdout="",
            stderr="",
            elapsed_s=0.05,
            kinds=[rl_env.KindStats("Box", "sdf", 1, 1, 1.0, 1.0, 10, 0.01)],
            modules_count=1,
            max_lipschitz=1.0,
            total_derive_s=0.01,
        )

        def _fake_render(scene_path, out_image, workdir, task, visual_judge, loft_bin="loft", **kwargs):
            _write_synthetic_webp(out_image, width=640, height=360)
            # Keep visual_score modest (< 0.56 so r_visual < 0.14) so turn 0 does NOT finish early!
            return rl_env.RenderResult(
                attempted=True,
                rendered=True,
                skipped_gpu_paused=False,
                image_path=str(out_image),
                elapsed_s=0.1,
                visual_score=0.40,
                visual_metrics={"mean_lum": 0.45, "not_blank": 1.0},
            )

        with (
            mock.patch.object(rl_env, "run_loft_check", return_value=fake_check),
            mock.patch.object(rl_env, "run_loft_render", side_effect=_fake_render),
        ):
            # With include_render_image=True: multipart [text, image] + RenderResult.jpeg_path + StepOutcome.render_image_path
            with rl_env.LoftRLEnv(
                self.task,
                repo_root=REPO_ROOT,
                max_turns=2,
                enable_render=True,
                include_render_image=True,
            ) as env:
                env.reset()
                out0 = env.step(reply)
                self.assertFalse(out0.done)
                self.assertIsNotNone(out0.render_result)
                assert out0.render_result is not None
                self.assertIsNotNone(out0.render_result.jpeg_path)
                jpg_path = Path(out0.render_result.jpeg_path)
                self.assertTrue(jpg_path.is_file())
                self.assertEqual(jpg_path.name, "render_t0.jpg")
                self.assertEqual(out0.render_image_path, str(jpg_path))
                w, h = _read_jpeg_dimensions(jpg_path)
                self.assertLessEqual(max(w, h), 512)

                last_msg = env.messages[-1]
                self.assertEqual(last_msg["role"], "user")
                self.assertIsInstance(last_msg["content"], list)
                self.assertEqual(
                    last_msg["content"],
                    [
                        {"type": "text", "text": out0.feedback_text},
                        {"type": "image", "image": str(jpg_path)},
                    ],
                )

                # Turn 2 must NOT delete turn 0's render_t0.jpg so multi-turn history stays valid!
                out1 = env.step(reply)
                self.assertTrue(out1.done)
                self.assertTrue(jpg_path.is_file(), "Previous turn's render_t0.jpg must survive into Turn 2")
                self.assertIsNotNone(out1.render_result)
                assert out1.render_result is not None
                self.assertTrue(Path(out1.render_result.jpeg_path).name == "render_t1.jpg")

            # With include_render_image=False (default): feedback message stays plain text string.
            with rl_env.LoftRLEnv(
                self.task,
                repo_root=REPO_ROOT,
                max_turns=2,
                enable_render=True,
                include_render_image=False,
            ) as env_txt:
                env_txt.reset()
                out_txt = env_txt.step(reply)
                self.assertFalse(out_txt.done)
                assert out_txt.render_result is not None
                self.assertIsNone(out_txt.render_result.jpeg_path)
                self.assertEqual(out_txt.render_image_path, out_txt.render_result.image_path)
                self.assertIsInstance(env_txt.messages[-1]["content"], str)


if __name__ == "__main__":
    unittest.main()
