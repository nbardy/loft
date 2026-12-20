#!/usr/bin/env python3
"""Strictly Tinker-only + $0.00 local 356-pair within-group GRPO SNR judge bake-off.

NEVER calls OpenRouter or Codex/OpenAI. Uses ONLY TINKER_API_KEY via tinker.ServiceClient
with a hard $1.50 cumulative USD ledger cap enforced before every batch submission, plus
$0.00 offline evaluation against cached nace-ai/drex-max, google/gemini-decision-1, and
archived Sol low/high receipts.

Run with:
  uv run --no-project --with tinker --with tinker-cookbook --with tml-renderers \
    --with pillow --with numpy python tools/bench_tinker_judges_356.py <sanity|sweep|report>
"""
from __future__ import annotations

import argparse
import base64
import gzip
import hashlib
import io
import json
import math
import os
import re
import statistics
import subprocess
import sys
import time
from collections import defaultdict
from concurrent.futures import ThreadPoolExecutor
from dataclasses import asdict, dataclass
from pathlib import Path
from typing import Any

from PIL import Image

HARD_BUDGET_CAP_USD = 1.50
# Sunk cost from the initial 3-context inkling2_small_e0 sanity probe (max_tokens=160)
# before increasing max_tokens to 640 so effort=0.0 thinking could complete; preserved in ledger!
SUNK_SANITY_USD = 0.001404
SIGMA_J_EB = 0.018

REPO_ROOT = Path(__file__).resolve().parent.parent
OUT_DIR = REPO_ROOT / "out" / "judge_bakeoff_356"
ARMS_DIR = OUT_DIR / "arms"

OLD_ARCHIVE = Path(
    "/private/var/folders/dp/c0lrxwd17xj7ygmjxcpfmbsw0000gn/T/opencode/"
    "sol-judge-screen/agent_notes/2026-11-30-sol-judge-screen"
)
TOP_ARCHIVE = Path.home() / "git" / "_artifacts" / "creative" / "sol-judge-topoff"
J356_ARCHIVE = Path.home() / "git" / "_artifacts" / "creative" / "judge-drex-gemini-356"
CREATIVE_REPO = Path.home() / "git" / "creative"
RUBRIC_COMMIT = "e668c246e199"
RUBRIC_RELPATH = "training/loft/rubric_sol_low.json"

NOV13_AXES = ("gist", "readability", "commitment", "mood", "intrigue")
EDIT_AXES = (*NOV13_AXES, "command")


@dataclass(frozen=True)
class ArmSpec:
    arm_id: str
    model: str
    renderer: str
    effort: float | None
    max_tokens: int
    prefill_per_m: float
    cached_prefill_per_m: float
    sample_per_m: float
    temperature: float = 0.0
    notes: str = ""

    @property
    def is_free(self) -> bool:
        return (
            self.prefill_per_m == 0.0
            and self.cached_prefill_per_m == 0.0
            and self.sample_per_m == 0.0
        )


ARM_REGISTRY: dict[str, ArmSpec] = {
    "inkling2_mini_e0": ArmSpec(
        arm_id="inkling2_mini_e0",
        model="thinkingmachines/Inkling-2-Mini:peft:65536:free",
        renderer="tml_v0",
        effort=0.0,
        max_tokens=1024,
        prefill_per_m=0.0,
        cached_prefill_per_m=0.0,
        sample_per_m=0.0,
        notes="Free Tinker vision MoE (26.4B-A5.4B), effort=0.0",
    ),
    "inkling2_mini_e02": ArmSpec(
        arm_id="inkling2_mini_e02",
        model="thinkingmachines/Inkling-2-Mini:peft:65536:free",
        renderer="tml_v0",
        effort=0.2,
        max_tokens=1024,
        prefill_per_m=0.0,
        cached_prefill_per_m=0.0,
        sample_per_m=0.0,
        notes="Free Tinker vision MoE (26.4B-A5.4B), effort=0.2",
    ),
    "inkling2_small_e0": ArmSpec(
        arm_id="inkling2_small_e0",
        model="thinkingmachines/Inkling-2-Small",
        renderer="tml_v0",
        effort=0.0,
        max_tokens=1024,
        prefill_per_m=0.30,
        cached_prefill_per_m=0.03,
        sample_per_m=1.00,
        notes="Tinker 594B-A17B vision MoE, effort=0.0",
    ),
    "inkling2_small_e02": ArmSpec(
        arm_id="inkling2_small_e02",
        model="thinkingmachines/Inkling-2-Small",
        renderer="tml_v0",
        effort=0.2,
        max_tokens=1024,
        prefill_per_m=0.30,
        cached_prefill_per_m=0.03,
        sample_per_m=1.00,
        notes="Tinker 594B-A17B vision MoE, effort=0.2",
    ),
    "inkling2_small_e04": ArmSpec(
        arm_id="inkling2_small_e04",
        model="thinkingmachines/Inkling-2-Small",
        renderer="tml_v0",
        effort=0.4,
        max_tokens=1536,
        prefill_per_m=0.30,
        cached_prefill_per_m=0.03,
        sample_per_m=1.00,
        notes="Tinker 594B-A17B vision MoE, effort=0.4",
    ),
    "qwen4_35b_nothink": ArmSpec(
        arm_id="qwen4_35b_nothink",
        model="Qwen/Qwen4-35B-A3B",
        renderer="qwen4_disable_thinking",
        effort=None,
        max_tokens=160,
        prefill_per_m=0.12,
        cached_prefill_per_m=0.012,
        sample_per_m=0.96,
        notes="Tinker Qwen4-35B-A3B vision MoE, disable_thinking",
    ),
    "qwen4_35b_low": ArmSpec(
        arm_id="qwen4_35b_low",
        model="Qwen/Qwen4-35B-A3B",
        renderer="qwen4_low_reasoning",
        effort=None,
        max_tokens=768,
        prefill_per_m=0.12,
        cached_prefill_per_m=0.012,
        sample_per_m=0.96,
        notes="Tinker Qwen4-35B-A3B vision MoE, low_reasoning",
    ),
    "nemotron35_vl_nothink": ArmSpec(
        arm_id="nemotron35_vl_nothink",
        model="nvidia/NVIDIA-Nemotron-3.5-Super-VL-120B-A12B-BF16",
        renderer="nemotron3_ultra_disable_thinking",
        effort=None,
        max_tokens=160,
        prefill_per_m=0.57,
        cached_prefill_per_m=0.114,
        sample_per_m=1.44,
        notes="Tinker Nemotron-3.5-Super-VL-120B-A12B, disable_thinking",
    ),
    "qwen38_27b_nothink": ArmSpec(
        arm_id="qwen38_27b_nothink",
        model="Qwen/Qwen3.8-27B",
        renderer="qwen3_8_disable_thinking",
        effort=None,
        max_tokens=160,
        prefill_per_m=0.50,
        cached_prefill_per_m=0.10,
        sample_per_m=3.50,
        notes="Tinker Qwen3.8-27B dense VLM, disable_thinking",
    ),
    "deepseek_v41_flash_nothink": ArmSpec(
        arm_id="deepseek_v41_flash_nothink",
        model="deepseek-ai/DeepSeek-V4.1-Flash-1214:peft:262144",
        renderer="deepseekv4_1_disable_thinking",
        effort=None,
        max_tokens=160,
        prefill_per_m=0.35,
        cached_prefill_per_m=0.035,
        sample_per_m=1.40,
        notes="Probe: DeepSeek-V4.1-Flash-1214 Tinker renderer vision support",
    ),
    "glm53_flash_low": ArmSpec(
        arm_id="glm53_flash_low",
        model="zai-org/GLM-5.3-Flash:peft:262144",
        renderer="glm5_3_low_reasoning",
        effort=None,
        max_tokens=768,
        prefill_per_m=0.60,
        cached_prefill_per_m=0.12,
        sample_per_m=1.40,
        notes="Probe: GLM-5.3-Flash Tinker renderer vision support",
    ),
}


def sha256_bytes(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def load_tinker_api_key() -> str:
    """Load ONLY TINKER_API_KEY from env, .env, ~/.env, or ~/git/creative/.env."""
    if os.environ.get("TINKER_API_KEY"):
        return os.environ["TINKER_API_KEY"]
    candidates = [
        REPO_ROOT / ".env",
        Path.home() / ".env",
        CREATIVE_REPO / ".env",
    ]
    for path in candidates:
        if not path.is_file():
            continue
        for raw_line in path.read_text().splitlines():
            line = raw_line.strip()
            if not line or line.startswith("#"):
                continue
            if line.startswith("export "):
                line = line[len("export ") :].strip()
            if line.startswith("TINKER_API_KEY="):
                val = line.split("=", 1)[1].strip().strip('"').strip("'")
                if val:
                    os.environ["TINKER_API_KEY"] = val
                    return val
    raise RuntimeError(
        "TINKER_API_KEY not found in environment, .env, ~/.env, or ~/git/creative/.env"
    )


def load_rubric_sol_low() -> dict[str, Any]:
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    cached = OUT_DIR / "rubric_sol_low.json"
    if cached.is_file():
        return json.loads(cached.read_bytes())
    raw = subprocess.check_output(
        ["git", "-C", str(CREATIVE_REPO), "show", f"{RUBRIC_COMMIT}:{RUBRIC_RELPATH}"]
    )
    cached.write_bytes(raw)
    return json.loads(raw)


def load_dataset() -> tuple[dict[str, dict], list[dict], list[dict], dict[str, str], dict[str, dict]]:
    if not (OLD_ARCHIVE / "jobs.json").is_file():
        raise FileNotFoundError(
            f"Missing extracted sol-judge-screen archive at {OLD_ARCHIVE}"
        )
    old_names = {
        u["job"]: u["file"]
        for u in json.loads((OLD_ARCHIVE / "usage.json").read_bytes())
    }
    ledger = {
        u["job"]: u for u in json.loads((TOP_ARCHIVE / "usage.json").read_bytes())
    }
    jobs = {
        k: j
        for p in (OLD_ARCHIVE, TOP_ARCHIVE)
        for k, j in json.loads((p / "jobs.json").read_bytes()).items()
        if j["mode"] == "score" and j["effort"] == "low"
    }
    panels = json.loads((OLD_ARCHIVE / "panels.json").read_bytes()) + json.loads(
        (TOP_ARCHIVE / "panels.json").read_bytes()
    )
    edges = json.loads((TOP_ARCHIVE / "edges.json").read_bytes())
    assert len(jobs) == 522, f"Expected 522 jobs, got {len(jobs)}"
    assert len(panels) == 268, f"Expected 268 panels, got {len(panels)}"
    assert len(edges) == 356, f"Expected 356 edges, got {len(edges)}"
    assert set(jobs) == {
        k for p in panels for side in p["scores"]["low"] for k in side
    }
    return jobs, panels, edges, old_names, ledger


def load_context_images(
    key: str,
    job: dict[str, Any],
    old_names: dict[str, str],
    ledger: dict[str, dict],
) -> list[tuple[str, Image.Image]]:
    """Extract verbatim <=512px PNG images from frozen Sol request receipts."""
    if key in old_names:
        base = OLD_ARCHIVE / "raw" / old_names[key]
        gz_path = base.with_suffix(".request.json.gz")
        raw_path = base.with_suffix(".request.json")
        wire = gzip.decompress(gz_path.read_bytes()) if gz_path.is_file() else raw_path.read_bytes()
    else:
        gz_path = (TOP_ARCHIVE / "raw" / key).with_suffix(".request.json.gz")
        wire = gzip.decompress(gz_path.read_bytes())
    assert sha256_bytes(wire) == ledger[key]["request_sha256"], f"Request hash mismatch for {key}"
    req = json.loads(wire)
    img_parts = [
        x for x in req["messages"][1]["content"] if x.get("type") == "image_url"
    ]
    assets = ([job["reference"]] if job["reference"] else []) + job["sides"]["A"]["media"]
    assert len(assets) == len(img_parts), f"Asset count mismatch for {key}"
    labeled: list[tuple[str, Image.Image]] = []
    labels = (["Original"] if job["reference"] else []) + ["Result"]
    for label, asset, part in zip(labels, assets, img_parts, strict=True):
        png_bytes = base64.b64decode(part["image_url"]["url"].split(",", 1)[1])
        assert sha256_bytes(png_bytes) == asset["file_sha256"], f"Image hash mismatch for {key}"
        im = Image.open(io.BytesIO(png_bytes))
        im.load()
        if max(im.size) > 512:
            im.thumbnail((512, 512), Image.Resampling.LANCZOS)
        im = im.convert("RGB")
        labeled.append((label, im))
    return labeled


def build_messages(
    job: dict[str, Any],
    labeled_images: list[tuple[str, Image.Image]],
    rubric_sol_low: dict[str, Any],
) -> tuple[list[dict[str, Any]], tuple[str, ...]]:
    ctx = job["context"]
    is_edit = ctx["kind"] == "Edit"
    rubric = dict(rubric_sol_low["scores"])
    if is_edit:
        rubric["command"] = rubric_sol_low["command"]
    expected_axes = tuple(rubric.keys())
    system_text = (
        "Score Result on each axis from 0 to 1000. The five descriptions anchor "
        "0, 250, 500, 750 and 1000. Interpolate between anchors. "
        + json.dumps(rubric)
        + "\n\nRespond with ONLY a single JSON object containing numeric scores "
        + "from 0 to 1000 for these exact keys: "
        + json.dumps(list(expected_axes))
        + ". Output raw JSON only with no markdown fences and no explanation."
    )
    user_content: list[dict[str, Any]] = [{"type": "text", "text": json.dumps(ctx)}]
    for label, img in labeled_images:
        user_content.append({"type": "text", "text": label})
        user_content.append({"type": "image", "image": img})
    messages = [
        {"role": "system", "content": system_text},
        {"role": "user", "content": user_content},
    ]
    return messages, expected_axes


def extract_visible_and_thinking(renderer: Any, tokenizer: Any, tokens: list[int]) -> tuple[str, str, str]:
    """Return (visible_text, thinking_text, termination_str)."""
    try:
        parsed, termination = renderer.parse_response(tokens)
        term_str = str(termination)
        content = parsed.get("content", "")
        if isinstance(content, str):
            return content, "", term_str
        text_parts = []
        think_parts = []
        for block in content:
            if isinstance(block, dict):
                btype = block.get("type")
                if btype == "text":
                    text_parts.append(block.get("text", ""))
                elif btype == "thinking":
                    think_parts.append(block.get("thinking", block.get("text", "")))
        return "".join(text_parts), "".join(think_parts), term_str
    except Exception as exc:
        decoded = tokenizer.decode(tokens, skip_special_tokens=True)
        return decoded, "", f"parse_exc:{type(exc).__name__}"


def parse_score_json(
    text: str, expected_axes: tuple[str, ...]
) -> tuple[dict[str, float] | None, dict[str, float] | None, bool, str | None]:
    """Parse 0-1000 JSON scores. Returns (axes_01, raw_1000, strict_json, error_msg)."""
    stripped = text.strip()
    if not stripped:
        return None, None, False, "empty_visible_text"

    def _validate(obj: Any) -> tuple[dict[str, float] | None, dict[str, float] | None, str | None]:
        if not isinstance(obj, dict):
            return None, None, f"not_dict:{type(obj).__name__}"
        if set(obj.keys()) != set(expected_axes):
            return None, None, f"keys_mismatch:got={sorted(obj.keys())}"
        axes_01: dict[str, float] = {}
        raw_1000: dict[str, float] = {}
        for k in expected_axes:
            v = obj[k]
            if isinstance(v, bool) or not isinstance(v, (int, float)):
                return None, None, f"non_numeric:{k}={v!r}"
            fv = float(v)
            if not math.isfinite(fv) or not (0.0 <= fv <= 1000.0):
                return None, None, f"out_of_range:{k}={fv!r}"
            raw_1000[k] = fv
            axes_01[k] = fv / 1000.0
        return axes_01, raw_1000, None

    # 1. Strict raw JSON attempt
    try:
        obj = json.loads(stripped)
        axes_01, raw_1000, err = _validate(obj)
        if err is None:
            return axes_01, raw_1000, True, None
    except Exception:
        pass

    # 2. Strip markdown code fence if present
    fence = re.sub(r"^```(?:json)?\s*|\s*```$", "", stripped, flags=re.IGNORECASE | re.DOTALL).strip()
    if fence != stripped:
        try:
            obj = json.loads(fence)
            axes_01, raw_1000, err = _validate(obj)
            if err is None:
                return axes_01, raw_1000, False, None
        except Exception:
            pass

    # 3. Last balanced {...} JSON object extraction
    starts = [m.start() for m in re.finditer(r"\{", stripped)]
    for start in reversed(starts):
        end = stripped.rfind("}")
        if end > start:
            candidate = stripped[start : end + 1]
            try:
                obj = json.loads(candidate)
                axes_01, raw_1000, err = _validate(obj)
                if err is None:
                    return axes_01, raw_1000, False, None
            except Exception:
                continue

    return None, None, False, f"json_parse_failed:{stripped[:160]!r}"


def compute_call_cost(
    spec: ArmSpec, prompt_tokens: int, cache_hit_tokens: int, completion_tokens: int
) -> tuple[float, float]:
    """Return (actual_usd_with_cache, uncached_upper_usd)."""
    cache_hit = max(0, min(cache_hit_tokens, prompt_tokens))
    uncached_prompt = prompt_tokens - cache_hit
    actual = (
        uncached_prompt * spec.prefill_per_m
        + cache_hit * spec.cached_prefill_per_m
        + completion_tokens * spec.sample_per_m
    ) / 1_000_000.0
    uncached_upper = (
        prompt_tokens * spec.prefill_per_m + completion_tokens * spec.sample_per_m
    ) / 1_000_000.0
    return actual, uncached_upper


def total_ledger_spend_usd() -> tuple[float, float, dict[str, dict[str, Any]]]:
    """Compute exact total spend directly from all saved .row receipts across all arms + sunk sanity."""
    total_actual = SUNK_SANITY_USD
    total_uncached = SUNK_SANITY_USD
    by_arm: dict[str, dict[str, Any]] = {}
    if not ARMS_DIR.exists():
        return 0.0, 0.0, by_arm
    for arm_dir in sorted(ARMS_DIR.iterdir()):
        if not arm_dir.is_dir():
            continue
        arm_id = arm_dir.name
        actual = 0.0
        uncached = 0.0
        calls = 0
        prompt_toks = 0
        cache_toks = 0
        out_toks = 0
        parse_ok = 0
        for row_path in arm_dir.glob("*.row"):
            r = json.loads(row_path.read_bytes())
            calls += 1
            actual += float(r["usd"])
            uncached += float(r["uncached_usd"])
            prompt_toks += int(r["prompt_tokens"])
            cache_toks += int(r["cache_hit_tokens"])
            out_toks += int(r["completion_tokens"])
            if r.get("parse_ok"):
                parse_ok += 1
        if calls:
            by_arm[arm_id] = {
                "calls": calls,
                "parse_ok": parse_ok,
                "actual_usd": round(actual, 6),
                "uncached_usd": round(uncached, 6),
                "prompt_tokens": prompt_toks,
                "cache_hit_tokens": cache_toks,
                "completion_tokens": out_toks,
                "cache_hit_rate": round(cache_toks / prompt_toks, 4) if prompt_toks else 0.0,
            }
            total_actual += actual
            total_uncached += uncached
    return total_actual, total_uncached, by_arm


def save_ledger() -> dict[str, Any]:
    actual, uncached, by_arm = total_ledger_spend_usd()
    data = {
        "hard_cap_usd": HARD_BUDGET_CAP_USD,
        "total_actual_usd": round(actual, 6),
        "total_uncached_upper_usd": round(uncached, 6),
        "remaining_actual_usd": round(HARD_BUDGET_CAP_USD - actual, 6),
        "updated_at": time.strftime("%Y-%m-%dT%H:%M:%S%z"),
        "arms": by_arm,
    }
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    (OUT_DIR / "ledger.json").write_text(json.dumps(data, indent=2) + "\n")
    return data


def init_tinker_arm(spec: ArmSpec, service_client: Any) -> tuple[Any, Any, Any, Any]:
    """Initialize tokenizer, image_processor, renderer, and SamplingClient for spec."""
    from tinker_cookbook import image_processing_utils, renderers, tokenizer_utils

    tokenizer = tokenizer_utils.get_tokenizer(spec.model)
    image_processor = image_processing_utils.get_image_processor(spec.model)
    renderer = renderers.get_renderer(
        spec.renderer,
        tokenizer,
        image_processor=image_processor,
        model_name=spec.model,
    )
    sampling_client = service_client.create_sampling_client(base_model=spec.model)
    if hasattr(sampling_client, "result"):
        sampling_client = sampling_client.result()
    return tokenizer, image_processor, renderer, sampling_client


def build_model_input(renderer: Any, spec: ArmSpec, messages: list[dict[str, Any]]) -> Any:
    if spec.effort is not None:
        return renderer.build_generation_prompt(messages, effort=spec.effort)
    return renderer.build_generation_prompt(messages)


def sample_with_retry(
    sampling_client: Any,
    model_input: Any,
    sampling_params: Any,
    max_attempts: int = 5,
) -> Any:
    import tinker

    attempt = 0
    while True:
        try:
            fut = sampling_client.sample(
                prompt=model_input,
                num_samples=1,
                sampling_params=sampling_params,
            )
            return fut.result()
        except Exception as exc:
            attempt += 1
            transient = isinstance(
                exc,
                (
                    TimeoutError,
                    ConnectionError,
                    tinker.APIConnectionError,
                    tinker.APIStatusError,
                    tinker.RequestFailedError,
                ),
            )
            if isinstance(exc, tinker.APIStatusError) and exc.status_code not in (
                408,
                429,
                500,
                502,
                503,
                504,
                520,
                522,
                524,
            ):
                transient = False
            if not transient or attempt >= max_attempts:
                raise
            sleep_s = min(60.0, 2.0 ** attempt)
            print(
                f"  [retry {attempt}/{max_attempts}] {type(exc).__name__}: {str(exc)[:120]} (sleep {sleep_s:.1f}s)",
                file=sys.stderr,
                flush=True,
            )
            time.sleep(sleep_s)


def run_batch(
    spec: ArmSpec,
    keys: list[str],
    jobs: dict[str, dict],
    old_names: dict[str, str],
    ledger_meta: dict[str, dict],
    rubric_sol_low: dict[str, Any],
    tokenizer: Any,
    renderer: Any,
    sampling_client: Any,
    prep_pool: ThreadPoolExecutor,
    obs_mean_out: float | None = None,
) -> list[dict[str, Any]]:
    """Build prompts in parallel, check hard $1.50 budget BEFORE submitting, fire concurrent Tinker futures."""
    import tinker

    arm_dir = ARMS_DIR / spec.arm_id
    arm_dir.mkdir(parents=True, exist_ok=True)

    # Filter out already-done keys
    todo = [k for k in keys if not (arm_dir / f"{k}.row").is_file()]
    if not todo:
        return []

    def _prepare(k: str) -> tuple[str, Any, tuple[str, ...]]:
        imgs = load_context_images(k, jobs[k], old_names, ledger_meta)
        msgs, expected_axes = build_messages(jobs[k], imgs, rubric_sol_low)
        mi = build_model_input(renderer, spec, msgs)
        return k, mi, expected_axes

    prepared = list(prep_pool.map(_prepare, todo))

    # Hard budget check BEFORE submitting any paid calls!
    if not spec.is_free:
        spent_actual, _, _ = total_ledger_spend_usd()
        est_out = (
            min(spec.max_tokens, max(160.0, 2.0 * obs_mean_out))
            if obs_mean_out is not None
            else float(spec.max_tokens)
        )
        # Conservative reserve: assume 0 cache hits for worst-case single batch protection
        batch_reserve = sum(
            (mi.length * spec.prefill_per_m + est_out * spec.sample_per_m) / 1_000_000.0
            for _, mi, _ in prepared
        )
        if spent_actual + batch_reserve > HARD_BUDGET_CAP_USD:
            raise RuntimeError(
                f"HARD BUDGET CAP EXCEEDED BEFORE SUBMIT: spent=${spent_actual:.4f} + "
                f"batch_reserve=${batch_reserve:.4f} > ${HARD_BUDGET_CAP_USD:.2f} "
                f"(arm={spec.arm_id}, batch_size={len(prepared)})"
            )

    stop_seqs = renderer.get_stop_sequences()
    sampling_params = tinker.SamplingParams(
        max_tokens=spec.max_tokens,
        temperature=spec.temperature,
        stop=stop_seqs,
        seed=42,
    )

    t0 = time.monotonic()
    # Submit all futures concurrently!
    submitted: list[tuple[str, Any, tuple[str, ...], Any]] = []
    for k, mi, expected_axes in prepared:
        fut = sampling_client.sample(
            prompt=mi,
            num_samples=1,
            sampling_params=sampling_params,
        )
        submitted.append((k, mi, expected_axes, fut))

    results: list[dict[str, Any]] = []
    for k, mi, expected_axes, fut in submitted:
        try:
            resp = fut.result()
        except Exception as exc:
            print(
                f"  [fallback retry {spec.arm_id}/{k[:10]}] {type(exc).__name__}: {str(exc)[:100]}",
                file=sys.stderr,
                flush=True,
            )
            resp = sample_with_retry(sampling_client, mi, sampling_params)

        seq = resp.sequences[0]
        tokens = list(seq.tokens)
        prompt_tokens = int(mi.length)
        cache_hit_tokens = int(getattr(resp, "prompt_cache_hit_tokens", 0) or 0)
        completion_tokens = len(tokens)
        actual_usd, uncached_usd = compute_call_cost(
            spec, prompt_tokens, cache_hit_tokens, completion_tokens
        )
        visible_text, thinking_text, termination = extract_visible_and_thinking(
            renderer, tokenizer, tokens
        )
        axes_01, raw_1000, strict_json, parse_err = parse_score_json(
            visible_text, expected_axes
        )
        score = statistics.mean(axes_01.values()) if axes_01 is not None else None

        raw_payload = {
            "key": k,
            "arm_id": spec.arm_id,
            "model": spec.model,
            "renderer": spec.renderer,
            "effort": spec.effort,
            "kind": jobs[k]["context"]["kind"],
            "expected_axes": list(expected_axes),
            "prompt_tokens": prompt_tokens,
            "cache_hit_tokens": cache_hit_tokens,
            "completion_tokens": completion_tokens,
            "stop_reason": str(seq.stop_reason),
            "termination": termination,
            "visible_text": visible_text,
            "thinking_text": thinking_text,
            "tokens": tokens,
            "parse_ok": axes_01 is not None,
            "strict_json": strict_json,
            "parse_error": parse_err,
            "raw_1000": raw_1000,
            "axes": axes_01,
            "score": score,
            "usd": actual_usd,
            "uncached_usd": uncached_usd,
            "batch_elapsed_s": round(time.monotonic() - t0, 3),
        }
        (arm_dir / f"{k}.raw.json.gz").write_bytes(
            gzip.compress(json.dumps(raw_payload, ensure_ascii=False).encode(), compresslevel=1)
        )
        row = {
            "key": k,
            "arm_id": spec.arm_id,
            "model": spec.model,
            "renderer": spec.renderer,
            "effort": spec.effort,
            "kind": jobs[k]["context"]["kind"],
            "prompt_tokens": prompt_tokens,
            "cache_hit_tokens": cache_hit_tokens,
            "completion_tokens": completion_tokens,
            "stop_reason": str(seq.stop_reason),
            "termination": termination,
            "parse_ok": axes_01 is not None,
            "strict_json": strict_json,
            "parse_error": parse_err,
            "axes": axes_01,
            "score": score,
            "usd": actual_usd,
            "uncached_usd": uncached_usd,
        }
        (arm_dir / f"{k}.row").write_text(json.dumps(row) + "\n")
        results.append(row)

    save_ledger()
    return results


def pick_sanity_keys(jobs: dict[str, dict]) -> list[str]:
    """Pick 3 deterministic contexts: 1 Generate, 1 Improve, 1 Edit."""
    out = []
    for kind in ("Generate", "Improve", "Edit"):
        k = sorted(k for k, j in jobs.items() if j["context"]["kind"] == kind)[0]
        out.append(k)
    return out


def cmd_sanity(args: argparse.Namespace) -> None:
    load_tinker_api_key()
    import tinker

    rubric_sol_low = load_rubric_sol_low()
    jobs, _, _, old_names, ledger_meta = load_dataset()
    sanity_keys = pick_sanity_keys(jobs)
    arm_ids = args.arms if args.arms else list(ARM_REGISTRY.keys())

    sc = tinker.ServiceClient()
    summary: dict[str, Any] = {
        "sanity_keys": {k: jobs[k]["context"]["kind"] for k in sanity_keys},
        "arms": {},
    }

    with ThreadPoolExecutor(max_workers=4) as prep_pool:
        for arm_id in arm_ids:
            spec = ARM_REGISTRY[arm_id]
            print(f"\n=== SANITY: {arm_id} ({spec.model} / {spec.renderer} / effort={spec.effort}) ===", flush=True)
            # First test offline image renderer support!
            try:
                tokenizer, _ip, renderer, sampling_client = init_tinker_arm(spec, sc)
                imgs0 = load_context_images(sanity_keys[0], jobs[sanity_keys[0]], old_names, ledger_meta)
                msgs0, _ = build_messages(jobs[sanity_keys[0]], imgs0, rubric_sol_low)
                mi0 = build_model_input(renderer, spec, msgs0)
                has_img_chunk = any(type(c).__name__ == "ImageChunk" for c in mi0.chunks)
                assert has_img_chunk, f"No ImageChunk produced! Chunks={mi0.chunks}"
            except Exception as exc:
                err_msg = f"{type(exc).__name__}: {exc}"
                print(f"  [RENDERER/VISION UNSUPPORTED] {err_msg}", flush=True)
                summary["arms"][arm_id] = {
                    "spec": asdict(spec),
                    "vision_ok": False,
                    "error": err_msg,
                }
                continue

            # Run 1st call (Generate, uncached warm-up), then 2nd (Improve, same 5-axis prefix -> tests cache!), then 3rd (Edit, 6-axis)
            rows: list[dict[str, Any]] = []
            try:
                for k in sanity_keys:
                    arm_dir = ARMS_DIR / spec.arm_id
                    rp = arm_dir / f"{k}.row"
                    if rp.is_file():
                        rows.append(json.loads(rp.read_bytes()))
                    else:
                        batch_rows = run_batch(
                            spec,
                            [k],
                            jobs,
                            old_names,
                            ledger_meta,
                            rubric_sol_low,
                            tokenizer,
                            renderer,
                            sampling_client,
                            prep_pool,
                        )
                        rows.extend(batch_rows)
            except Exception as exc:
                err_msg = f"{type(exc).__name__}: {exc}"
                print(f"  [SAMPLE FAILED] {err_msg}", flush=True)
                summary["arms"][arm_id] = {
                    "spec": asdict(spec),
                    "vision_ok": True,
                    "sample_ok": False,
                    "error": err_msg,
                }
                continue

            mean_prompt = statistics.mean(r["prompt_tokens"] for r in rows)
            mean_out = statistics.mean(r["completion_tokens"] for r in rows)
            parse_ok = sum(1 for r in rows if r["parse_ok"])
            # Estimate cached 522-call cost: ~80% of prompt tokens are shared system prefix!
            # Use Improve (rows[1]) cache hit ratio if > 0, else conservative 75% prefix cache estimate
            imp_cache_frac = (
                rows[1]["cache_hit_tokens"] / rows[1]["prompt_tokens"]
                if rows[1]["prompt_tokens"] > 0
                else 0.0
            )
            est_uncached_522 = (
                522 * (mean_prompt * spec.prefill_per_m + mean_out * spec.sample_per_m) / 1_000_000.0
            )
            est_cached_522 = (
                522
                * (
                    mean_prompt * (1.0 - imp_cache_frac) * spec.prefill_per_m
                    + mean_prompt * imp_cache_frac * spec.cached_prefill_per_m
                    + mean_out * spec.sample_per_m
                )
                / 1_000_000.0
            )
            for r in rows:
                print(
                    f"  {r['kind']:8s} prompt={r['prompt_tokens']:4d} cache={r['cache_hit_tokens']:4d} "
                    f"out={r['completion_tokens']:3d} stop={r['stop_reason']:6s} "
                    f"parse_ok={r['parse_ok']} score={r['score']} usd=${r['usd']:.5f} err={r['parse_error']}",
                    flush=True,
                )
            print(
                f"  -> parse={parse_ok}/3 imp_cache_frac={imp_cache_frac:.1%} "
                f"proj_522_cached=${est_cached_522:.3f} proj_522_uncached=${est_uncached_522:.3f}",
                flush=True,
            )
            summary["arms"][arm_id] = {
                "spec": asdict(spec),
                "vision_ok": True,
                "sample_ok": True,
                "parse_ok": parse_ok,
                "mean_prompt_tokens": round(mean_prompt, 1),
                "mean_completion_tokens": round(mean_out, 1),
                "improve_cache_hit_frac": round(imp_cache_frac, 4),
                "projected_522_cached_usd": round(est_cached_522, 4),
                "projected_522_uncached_usd": round(est_uncached_522, 4),
                "rows": rows,
            }

    ledger_now = save_ledger()
    summary["ledger"] = ledger_now
    (OUT_DIR / "sanity.json").write_text(json.dumps(summary, indent=2) + "\n")
    print(
        f"\nSanity complete. Cumulative spend: ${ledger_now['total_actual_usd']:.5f} / ${HARD_BUDGET_CAP_USD:.2f}",
        flush=True,
    )


def cmd_sweep(args: argparse.Namespace) -> None:
    load_tinker_api_key()
    import tinker

    rubric_sol_low = load_rubric_sol_low()
    jobs, _, _, old_names, ledger_meta = load_dataset()
    sc = tinker.ServiceClient()
    batch_size = args.batch_size

    # Prefix-cache-friendly ordering: 5-axis (366) first, then 6-axis Edit (156)
    five_axis_keys = sorted(k for k, j in jobs.items() if j["context"]["kind"] != "Edit")
    six_axis_keys = sorted(k for k, j in jobs.items() if j["context"]["kind"] == "Edit")
    assert len(five_axis_keys) == 366 and len(six_axis_keys) == 156

    with ThreadPoolExecutor(max_workers=8) as prep_pool:
        for arm_id in args.arms:
            spec = ARM_REGISTRY[arm_id]
            arm_dir = ARMS_DIR / spec.arm_id
            arm_dir.mkdir(parents=True, exist_ok=True)
            already = sum(1 for k in jobs if (arm_dir / f"{k}.row").is_file())
            if already == len(jobs):
                print(f"[SKIP] {arm_id}: all {len(jobs)}/522 contexts already saved.", flush=True)
                continue

            print(
                f"\n=== SWEEP: {arm_id} ({spec.model} / {spec.renderer} / effort={spec.effort}) "
                f"[{already}/522 done] ===",
                flush=True,
            )
            tokenizer, _ip, renderer, sampling_client = init_tinker_arm(spec, sc)
            t_arm = time.monotonic()

            for group_label, group_keys in (("5-axis", five_axis_keys), ("6-axis", six_axis_keys)):
                todo = [k for k in group_keys if not (arm_dir / f"{k}.row").is_file()]
                if not todo:
                    continue
                # 1-call warm-up to populate KV prefix cache on Tinker before concurrent batches!
                existing_rows = [
                    json.loads(p.read_bytes()) for p in arm_dir.glob("*.row")
                ]
                obs_out = (
                    statistics.mean(r["completion_tokens"] for r in existing_rows)
                    if existing_rows
                    else None
                )
                run_batch(
                    spec,
                    todo[:1],
                    jobs,
                    old_names,
                    ledger_meta,
                    rubric_sol_low,
                    tokenizer,
                    renderer,
                    sampling_client,
                    prep_pool,
                    obs_mean_out=obs_out,
                )
                todo = todo[1:]
                idx = 0
                while idx < len(todo):
                    chunk = todo[idx : idx + batch_size]
                    existing_rows = [
                        json.loads(p.read_bytes()) for p in arm_dir.glob("*.row")
                    ]
                    obs_out = (
                        statistics.mean(r["completion_tokens"] for r in existing_rows)
                        if existing_rows
                        else None
                    )
                    run_batch(
                        spec,
                        chunk,
                        jobs,
                        old_names,
                        ledger_meta,
                        rubric_sol_low,
                        tokenizer,
                        renderer,
                        sampling_client,
                        prep_pool,
                        obs_mean_out=obs_out,
                    )
                    idx += len(chunk)
                    done_now = sum(1 for k in jobs if (arm_dir / f"{k}.row").is_file())
                    spent_actual, _, by_arm = total_ledger_spend_usd()
                    arm_info = by_arm.get(arm_id, {})
                    print(
                        f"  [{arm_id} {group_label}] {done_now:3d}/522 "
                        f"parse_ok={arm_info.get('parse_ok', 0)}/{arm_info.get('calls', 0)} "
                        f"cache={arm_info.get('cache_hit_rate', 0.0):.1%} "
                        f"arm_usd=${arm_info.get('actual_usd', 0.0):.4f} "
                        f"total_usd=${spent_actual:.4f}/${HARD_BUDGET_CAP_USD:.2f} "
                        f"elapsed={time.monotonic() - t_arm:.1f}s",
                        flush=True,
                    )

            ledger_now = save_ledger()
            print(
                f"Finished {arm_id}. Arm summary: {ledger_now['arms'].get(arm_id)}",
                flush=True,
            )


# ---------------------------------------------------------------------------
# Offline evaluation & metrics ($0.00)
# ---------------------------------------------------------------------------


def load_baseline_scores(
    jobs: dict[str, dict], old_names: dict[str, str]
) -> dict[str, dict[str, float | None]]:
    """Load Sol low, Sol high, Drex, Gemini Decision per-context scores offline ($0.00)."""
    baselines: dict[str, dict[str, float | None]] = {}

    # 1. Sol low (exact 522 contexts)
    sol_low: dict[str, float | None] = {}
    for k in jobs:
        if k in old_names:
            rp = OLD_ARCHIVE / "raw" / (old_names[k] + ".response.json")
            raw = json.loads(rp.read_bytes())
        else:
            rp = TOP_ARCHIVE / "raw" / (k + ".response.json.gz")
            raw = json.loads(gzip.decompress(rp.read_bytes()))
        content = json.loads(raw["choices"][0]["message"]["content"])
        sol_low[k] = statistics.mean(content.values()) / 1000.0
    baselines["Sol low (archived)"] = sol_low

    # 2. Drex (522 contexts)
    drex: dict[str, float | None] = {}
    for k in jobs:
        rp = J356_ARCHIVE / "raw" / "drex-max" / f"{k}.row"
        if rp.is_file():
            r = json.loads(rp.read_bytes())
            drex[k] = statistics.mean(r["axes"].values())
        else:
            drex[k] = None
    baselines["nace-ai/drex-max"] = drex

    # 3. Gemini Decision (521 contexts, 1 blocked)
    gem: dict[str, float | None] = {}
    for k in jobs:
        rp = J356_ARCHIVE / "raw" / "gemini-decision-1" / f"{k}.row"
        if rp.is_file():
            r = json.loads(rp.read_bytes())
            gem[k] = statistics.mean(r["axes"].values())
        else:
            gem[k] = None
    baselines["google/gemini-decision-1"] = gem

    return baselines


def load_tinker_arm_scores(
    jobs: dict[str, dict],
) -> tuple[dict[str, dict[str, float | None]], dict[str, dict[str, Any]]]:
    arm_scores: dict[str, dict[str, float | None]] = {}
    arm_meta: dict[str, dict[str, Any]] = {}
    if not ARMS_DIR.exists():
        return arm_scores, arm_meta
    for arm_dir in sorted(ARMS_DIR.iterdir()):
        if not arm_dir.is_dir():
            continue
        arm_id = arm_dir.name
        rows = {}
        for k in jobs:
            rp = arm_dir / f"{k}.row"
            if rp.is_file():
                rows[k] = json.loads(rp.read_bytes())
        if len(rows) < len(jobs):
            # Only include full 522-context arms in main evaluation
            continue
        scores: dict[str, float | None] = {
            k: (float(rows[k]["score"]) if rows[k].get("parse_ok") else None)
            for k in jobs
        }
        actual_usd = sum(float(r["usd"]) for r in rows.values())
        uncached_usd = sum(float(r["uncached_usd"]) for r in rows.values())
        prompt_toks = sum(int(r["prompt_tokens"]) for r in rows.values())
        cache_toks = sum(int(r["cache_hit_tokens"]) for r in rows.values())
        out_toks = sum(int(r["completion_tokens"]) for r in rows.values())
        parse_fails = sum(1 for r in rows.values() if not r.get("parse_ok"))
        strict_fails = sum(1 for r in rows.values() if not r.get("strict_json"))
        arm_scores[arm_id] = scores
        arm_meta[arm_id] = {
            "calls": len(rows),
            "parse_fails": parse_fails,
            "strict_json_nonexact": strict_fails,
            "actual_522_usd": actual_usd,
            "uncached_522_usd": uncached_usd,
            "rl_2176_usd": actual_usd * (2176.0 / 522.0),
            "rl_2176_uncached_usd": uncached_usd * (2176.0 / 522.0),
            "cache_hit_rate": cache_toks / prompt_toks if prompt_toks else 0.0,
            "mean_prompt_tokens": prompt_toks / len(rows),
            "mean_completion_tokens": out_toks / len(rows),
        }
    return arm_scores, arm_meta


def compute_image_style_features(
    jobs: dict[str, dict], old_names: dict[str, str], ledger_meta: dict[str, dict]
) -> dict[str, dict[str, float]]:
    """Compute cached visual features per context Result image for style/biolume bias auditing."""
    cache_path = OUT_DIR / "image_style_features.json"
    if cache_path.is_file():
        return json.loads(cache_path.read_bytes())
    import numpy as np

    feats: dict[str, dict[str, float]] = {}
    for k, j in jobs.items():
        imgs = load_context_images(k, j, old_names, ledger_meta)
        im = imgs[-1][1]  # Result image
        arr = np.asarray(im, dtype=np.float32) / 255.0
        lum = 0.2126 * arr[..., 0] + 0.7152 * arr[..., 1] + 0.0722 * arr[..., 2]
        cmax = arr.max(axis=-1)
        cmin = arr.min(axis=-1)
        sat = np.where(cmax > 1e-5, (cmax - cmin) / np.maximum(cmax, 1e-5), 0.0)
        border = np.concatenate(
            [lum[:8, :].ravel(), lum[-8:, :].ravel(), lum[:, :8].ravel(), lum[:, -8:].ravel()]
        )
        bg_dark = float((border < 0.18).mean())
        neon_frac = float(((sat > 0.65) & (cmax > 0.45)).mean())
        # Biolume/glow proxy: high border darkness + high saturation neon highlights
        feats[k] = {
            "bg_dark": bg_dark,
            "mean_lum": float(lum.mean()),
            "lum_std": float(lum.std()),
            "mean_sat": float(sat.mean()),
            "sat_p90": float(np.percentile(sat, 90)),
            "neon_frac": neon_frac,
            "biolume_proxy": bg_dark * float(np.percentile(sat, 90)),
        }
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    cache_path.write_text(json.dumps(feats, indent=2) + "\n")
    return feats


def _pearson(xs: list[float], ys: list[float]) -> float:
    if len(xs) < 3:
        return 0.0
    mx, my = statistics.mean(xs), statistics.mean(ys)
    dx = [x - mx for x in xs]
    dy = [y - my for y in ys]
    vx = sum(a * a for a in dx)
    vy = sum(b * b for b in dy)
    if vx <= 0 or vy <= 0:
        return 0.0
    return sum(a * b for a, b in zip(dx, dy)) / math.sqrt(vx * vy)


def evaluate_judge(
    name: str,
    ctx_scores: dict[str, float | None],
    panels: list[dict],
    meta: dict[str, Any] | None = None,
    group_z_override: dict[str, list[float | None]] | None = None,
    style_feats: dict[str, dict[str, float]] | None = None,
) -> dict[str, Any]:
    """Compute exact 356-pair & within-group GRPO SNR metrics + style-bias & compression diagnostics."""
    by_ballot: dict[str, list[float | None]] = defaultdict(list)
    by_task_acc: dict[str, list[float | None]] = defaultdict(list)
    by_task_diff: dict[str, list[float]] = defaultdict(list)
    pooled_vals: list[float | None] = []
    ties = 0
    missing_pairs = 0

    winners_all: list[float | None] = []
    winners_gen: list[float | None] = []

    pair_dz: list[float] = []
    pair_deb: list[float] = []
    group_means_z: list[float] = []
    abest_z: list[float] = []
    abest_eb_raw: list[float] = []
    abest_fl01: list[float] = []
    abest_fl05: list[float] = []
    aworst_z: list[float] = []
    all_eb_raw: list[float] = []
    group_sds: list[float] = []
    groups_task_dz: dict[str, list[float]] = defaultdict(list)
    groups_task_deb: dict[str, list[float]] = defaultdict(list)
    groups_task_acc: dict[str, list[float]] = defaultdict(list)

    # Style / biolume directional bias counters on cross-style pairs
    dark_own_dark_pick_dark: list[float] = []
    dark_own_light_pick_dark: list[float] = []
    sat_own_hi_pick_hi: list[float] = []
    sat_own_lo_pick_hi: list[float] = []

    for p in panels:
        split = p["split"]
        kind = p["context"]["kind"]
        views = [[ctx_scores.get(k) for k in side] for side in p["scores"]["low"]]
        scores_p = [
            statistics.mean(v) if (v and None not in v) else None for v in views
        ]

        if split == "groups":
            assert p["best"] is not None and len(scores_p) == 4
            if None not in scores_p:
                sc = [float(x) for x in scores_p]
                best_val = max(sc)
                win = (1.0 if sc[p["best"]] == best_val else 0.0) / sc.count(best_val)
                winners_all.append(win)
                if kind == "Generate":
                    winners_gen.append(win)

                mu = statistics.mean(sc)
                sd_pop = statistics.pstdev(sc)
                group_sds.append(sd_pop)

                if group_z_override is not None and p["id"] in group_z_override:
                    ov = group_z_override[p["id"]]
                    z = [float(x) for x in ov]
                else:
                    z = [(x - mu) / sd_pop if sd_pop > 0 else 0.0 for x in sc]
                eb = [(x - mu) / math.sqrt(sd_pop ** 2 + SIGMA_J_EB ** 2) for x in sc]
                fl01 = [(x - mu) / max(sd_pop, 0.01) for x in sc]
                fl05 = [(x - mu) / max(sd_pop, 0.05) for x in sc]

                all_eb_raw.extend(eb)
                abest_z.append(z[p["best"]])
                abest_eb_raw.append(eb[p["best"]])
                abest_fl01.append(fl01[p["best"]])
                abest_fl05.append(fl05[p["best"]])

                win_counts = {i: 0 for i in range(4)}
                g_dz = []
                for w, l in p["preferred"]:
                    win_counts[w] += 1
                    dz = z[w] - z[l]
                    deb = eb[w] - eb[l]
                    pair_dz.append(dz)
                    pair_deb.append(deb)
                    g_dz.append(dz)
                    groups_task_dz[kind].append(dz)
                    groups_task_deb[kind].append(deb)
                    groups_task_acc[kind].append((int(sc[w] > sc[l]) + int(sc[w] >= sc[l])) / 2.0)
                worst_idx = min(win_counts, key=lambda i: win_counts[i])
                aworst_z.append(z[worst_idx])
                group_means_z.append(statistics.mean(g_dz))
            else:
                winners_all.append(None)
                if kind == "Generate":
                    winners_gen.append(None)

        # Style feature per candidate side if available
        side_dark = None
        side_sat = None
        if style_feats is not None:
            side_dark = [
                statistics.mean(style_feats[k]["bg_dark"] for k in side)
                for side in p["scores"]["low"]
            ]
            side_sat = [
                statistics.mean(style_feats[k]["sat_p90"] for k in side)
                for side in p["scores"]["low"]
            ]

        for i, j in p["preferred"]:
            a, b = scores_p[i], scores_p[j]
            if a is None or b is None:
                val = None
                missing_pairs += 1
            else:
                val = (int(a > b) + int(a >= b)) / 2.0
                if a == b:
                    ties += 1
                by_task_diff[kind].append(a - b)
                if side_dark is not None and abs(side_dark[i] - side_dark[j]) >= 0.25:
                    if side_dark[i] > side_dark[j]:
                        # Owner picked darker candidate
                        dark_own_dark_pick_dark.append(val)
                    else:
                        # Owner picked lighter candidate; did judge still pick darker?
                        dark_own_light_pick_dark.append(1.0 - val)
                if side_sat is not None and abs(side_sat[i] - side_sat[j]) >= 0.15:
                    if side_sat[i] > side_sat[j]:
                        sat_own_hi_pick_hi.append(val)
                    else:
                        sat_own_lo_pick_hi.append(1.0 - val)
            by_ballot[split].append(val)
            by_task_acc[kind].append(val)
            pooled_vals.append(val)

    valid_pooled = [x for x in pooled_vals if x is not None]
    pooled_acc = statistics.mean(valid_pooled) if valid_pooled else float("nan")
    ballot_accs = {
        b: statistics.mean(x for x in vs if x is not None)
        for b, vs in by_ballot.items()
        if any(x is not None for x in vs)
    }
    equal_ballot_acc = statistics.mean(ballot_accs.values()) if ballot_accs else float("nan")
    groups_acc = ballot_accs.get("groups", float("nan"))

    per_task: dict[str, dict[str, Any]] = {}
    for kind in ("Generate", "Edit", "Improve", "Fork"):
        vs = [x for x in by_task_acc.get(kind, []) if x is not None]
        diffs = by_task_diff.get(kind, [])
        raw_snr = (
            statistics.mean(diffs) / statistics.stdev(diffs)
            if len(diffs) >= 2 and statistics.stdev(diffs) > 0
            else 0.0
        )
        per_task[kind] = {
            "n_pairs": len(vs),
            "acc": statistics.mean(vs) if vs else float("nan"),
            "raw_pair_snr": raw_snr,
            "mean_diff": statistics.mean(diffs) if diffs else 0.0,
        }

    pair_grpo_snr = (
        statistics.mean(pair_dz) / statistics.stdev(pair_dz)
        if len(pair_dz) >= 2 and statistics.stdev(pair_dz) > 0
        else 0.0
    )
    smooth_eb_snr = (
        statistics.mean(pair_deb) / statistics.stdev(pair_deb)
        if len(pair_deb) >= 2 and statistics.stdev(pair_deb) > 0
        else 0.0
    )
    group_level_snr = (
        statistics.mean(group_means_z) / statistics.stdev(group_means_z)
        if len(group_means_z) >= 2 and statistics.stdev(group_means_z) > 0
        else 0.0
    )
    eb_rms = math.sqrt(statistics.mean(x * x for x in all_eb_raw)) if all_eb_raw else 1.0
    abest_eb_rms = statistics.mean(x / eb_rms for x in abest_eb_raw) if abest_eb_raw else float("nan")

    mean_group_sd = statistics.mean(group_sds) if group_sds else float("nan")
    median_group_sd = statistics.median(group_sds) if group_sds else float("nan")
    frac_groups_sd_lt_0015 = (
        sum(1 for s in group_sds if s < 0.015) / len(group_sds) if group_sds else float("nan")
    )
    frac_groups_sd_lt_0020 = (
        sum(1 for s in group_sds if s < 0.020) / len(group_sds) if group_sds else float("nan")
    )
    all_ctx_vals = sorted(float(v) for v in ctx_scores.values() if v is not None)
    global_sd = statistics.pstdev(all_ctx_vals) if len(all_ctx_vals) >= 2 else 0.0
    p10 = all_ctx_vals[int(0.10 * len(all_ctx_vals))] if all_ctx_vals else float("nan")
    p90 = all_ctx_vals[int(0.90 * len(all_ctx_vals))] if all_ctx_vals else float("nan")

    # Visual style / biolume bias correlations
    style_diag: dict[str, Any] = {}
    if style_feats is not None:
        valid_keys = [k for k, v in ctx_scores.items() if v is not None and k in style_feats]
        ys = [float(ctx_scores[k]) for k in valid_keys]
        style_diag = {
            "r_bg_dark": _pearson([style_feats[k]["bg_dark"] for k in valid_keys], ys),
            "r_sat_p90": _pearson([style_feats[k]["sat_p90"] for k in valid_keys], ys),
            "r_neon_frac": _pearson([style_feats[k]["neon_frac"] for k in valid_keys], ys),
            "r_biolume_proxy": _pearson([style_feats[k]["biolume_proxy"] for k in valid_keys], ys),
            "n_dark_pairs_own_dark": len(dark_own_dark_pick_dark),
            "n_dark_pairs_own_light": len(dark_own_light_pick_dark),
            "p_pick_dark_when_own_light": (
                statistics.mean(dark_own_light_pick_dark) if dark_own_light_pick_dark else float("nan")
            ),
            "p_pick_light_when_own_dark": (
                1.0 - statistics.mean(dark_own_dark_pick_dark) if dark_own_dark_pick_dark else float("nan")
            ),
            "dark_bias_asymmetry": (
                (statistics.mean(dark_own_light_pick_dark) - (1.0 - statistics.mean(dark_own_dark_pick_dark)))
                if (dark_own_light_pick_dark and dark_own_dark_pick_dark)
                else float("nan")
            ),
            "n_sat_pairs_own_hi": len(sat_own_hi_pick_hi),
            "n_sat_pairs_own_lo": len(sat_own_lo_pick_hi),
            "sat_bias_asymmetry": (
                (statistics.mean(sat_own_lo_pick_hi) - (1.0 - statistics.mean(sat_own_hi_pick_hi)))
                if (sat_own_lo_pick_hi and sat_own_hi_pick_hi)
                else float("nan")
            ),
        }

    # Empirical judge noise estimate from groups accuracy & mean within-group SD:
    # p_acc = 0.5 + (1/pi)*arcsin(rho) => rho = sin(pi*(p_acc - 0.5)), sigma_J = sd * sqrt(1 - rho^2)
    rho_groups = math.sin(math.pi * max(0.0, groups_acc - 0.5)) if not math.isnan(groups_acc) else 0.0
    emp_sigma_j_groups = (
        mean_group_sd * math.sqrt(max(0.0, 1.0 - rho_groups ** 2))
        if not math.isnan(mean_group_sd)
        else float("nan")
    )
    emp_tau_groups = mean_group_sd * rho_groups if not math.isnan(mean_group_sd) else float("nan")

    valid_w_all = [x for x in winners_all if x is not None]
    valid_w_gen = [x for x in winners_gen if x is not None]

    groups_by_task = {}
    for kind, dzs in groups_task_dz.items():
        debs = groups_task_deb[kind]
        groups_by_task[kind] = {
            "n_edges": len(dzs),
            "acc": statistics.mean(groups_task_acc[kind]),
            "pair_snr": statistics.mean(dzs) / statistics.stdev(dzs) if len(dzs) >= 2 and statistics.stdev(dzs) > 0 else 0.0,
            "eb_snr": statistics.mean(debs) / statistics.stdev(debs) if len(debs) >= 2 and statistics.stdev(debs) > 0 else 0.0,
        }

    return {
        "name": name,
        "valid_pairs": len(valid_pooled),
        "missing_pairs": missing_pairs,
        "ties": ties,
        "pooled_acc": pooled_acc,
        "equal_ballot_acc": equal_ballot_acc,
        "groups_acc": groups_acc,
        "top1_all": statistics.mean(valid_w_all) if valid_w_all else float("nan"),
        "top1_all_n": len(valid_w_all),
        "top1_gen": statistics.mean(valid_w_gen) if valid_w_gen else float("nan"),
        "top1_gen_n": len(valid_w_gen),
        "mean_group_sd": mean_group_sd,
        "median_group_sd": median_group_sd,
        "frac_groups_sd_lt_0015": frac_groups_sd_lt_0015,
        "frac_groups_sd_lt_0020": frac_groups_sd_lt_0020,
        "global_sd": global_sd,
        "score_p10": p10,
        "score_p90": p90,
        "pair_grpo_snr": pair_grpo_snr,
        "smooth_eb_snr": smooth_eb_snr,
        "group_level_snr": group_level_snr,
        "a_best_z": statistics.mean(abest_z) if abest_z else float("nan"),
        "a_best_eb_raw": statistics.mean(abest_eb_raw) if abest_eb_raw else float("nan"),
        "a_best_eb_rms": abest_eb_rms,
        "a_best_fl01": statistics.mean(abest_fl01) if abest_fl01 else float("nan"),
        "a_best_fl05": statistics.mean(abest_fl05) if abest_fl05 else float("nan"),
        "a_worst_z": statistics.mean(aworst_z) if aworst_z else float("nan"),
        "emp_rho_groups": rho_groups,
        "emp_sigma_j_groups": emp_sigma_j_groups,
        "emp_tau_groups": emp_tau_groups,
        "per_ballot": ballot_accs,
        "per_task": per_task,
        "groups_by_task": groups_by_task,
        "style_diag": style_diag,
        "meta": meta or {},
    }


def make_ensemble_scores(
    a: dict[str, float | None],
    b: dict[str, float | None],
    mode: str = "raw",
) -> dict[str, float | None]:
    keys = list(a.keys())
    if mode == "raw":
        return {
            k: (0.5 * (a[k] + b[k]) if (a.get(k) is not None and b.get(k) is not None) else None)
            for k in keys
        }
    elif mode == "z_rescaled":
        va = [x for x in a.values() if x is not None]
        vb = [x for x in b.values() if x is not None]
        ma, sda = statistics.mean(va), statistics.pstdev(va)
        mb, sdb = statistics.mean(vb), statistics.pstdev(vb)
        avg_sd = 0.5 * (sda + sdb)
        avg_mu = 0.5 * (ma + mb)
        out: dict[str, float | None] = {}
        for k in keys:
            if a.get(k) is None or b.get(k) is None:
                out[k] = None
            else:
                za = (a[k] - ma) / sda if sda > 0 else 0.0
                zb = (b[k] - mb) / sdb if sdb > 0 else 0.0
                out[k] = avg_mu + avg_sd * 0.5 * (za + zb)
        return out
    raise ValueError(f"Unknown ensemble mode {mode}")


def cmd_report(_args: argparse.Namespace) -> None:
    jobs, panels, _edges, old_names, ledger_meta = load_dataset()
    style_feats = compute_image_style_features(jobs, old_names, ledger_meta)
    baselines = load_baseline_scores(jobs, old_names)
    tinker_scores, tinker_meta = load_tinker_arm_scores(jobs)

    baseline_costs = {
        "Sol low (archived)": {"actual_522_usd": 0.875, "rl_2176_usd": 3.65, "parse_fails": 0},
        "nace-ai/drex-max": {"actual_522_usd": 0.0566, "rl_2176_usd": 0.236, "parse_fails": 0},
        "google/gemini-decision-1": {"actual_522_usd": 0.150, "rl_2176_usd": 0.627, "parse_fails": 0, "blocked": 1},
    }

    single_results: list[dict[str, Any]] = []
    for name, sc in baselines.items():
        single_results.append(
            evaluate_judge(name, sc, panels, baseline_costs.get(name), style_feats=style_feats)
        )
    for arm_id, sc in tinker_scores.items():
        single_results.append(
            evaluate_judge(arm_id, sc, panels, tinker_meta[arm_id], style_feats=style_feats)
        )

    # Offline 2-judge ensembles ($0.00): every Tinker arm paired with Drex + top Tinker-Tinker pairs
    drex_sc = baselines["nace-ai/drex-max"]
    drex_rl_cost = baseline_costs["nace-ai/drex-max"]["rl_2176_usd"]
    ensemble_results: list[dict[str, Any]] = []

    arm_ids = list(tinker_scores.keys())
    for arm_id in arm_ids:
        for mode in ("raw", "z_rescaled"):
            comb = make_ensemble_scores(drex_sc, tinker_scores[arm_id], mode=mode)
            emeta = {
                "rl_2176_usd": drex_rl_cost + tinker_meta[arm_id]["rl_2176_usd"],
                "parse_fails": tinker_meta[arm_id]["parse_fails"],
                "mode": mode,
            }
            ensemble_results.append(
                evaluate_judge(
                    f"Drex + {arm_id} ({mode})", comb, panels, emeta, style_feats=style_feats
                )
            )

    for i in range(len(arm_ids)):
        for j in range(i + 1, len(arm_ids)):
            a_id, b_id = arm_ids[i], arm_ids[j]
            for mode in ("raw", "z_rescaled"):
                comb = make_ensemble_scores(tinker_scores[a_id], tinker_scores[b_id], mode=mode)
                emeta = {
                    "rl_2176_usd": tinker_meta[a_id]["rl_2176_usd"] + tinker_meta[b_id]["rl_2176_usd"],
                    "parse_fails": max(tinker_meta[a_id]["parse_fails"], tinker_meta[b_id]["parse_fails"]),
                    "mode": mode,
                }
                ensemble_results.append(
                    evaluate_judge(
                        f"{a_id} + {b_id} ({mode})", comb, panels, emeta, style_feats=style_feats
                    )
                )

    ledger_now = save_ledger()
    report_payload = {
        "ledger": ledger_now,
        "singles": single_results,
        "ensembles": ensemble_results,
    }
    (OUT_DIR / "report_data.json").write_text(json.dumps(report_payload, indent=2) + "\n")

    # Pretty console table
    print("\n=== SINGLE JUDGE SCOREBOARD (356 PAIRS / 522 CONTEXTS) ===")
    hdr = (
        f"{'Arm':28s} | {'Pool':6s} | {'EqBal':6s} | {'Grps':6s} | {'Top1':5s} | "
        f"{'GRPO_SNR':8s} | {'EB_SNR':7s} | {'A_best':7s} | {'GrpSD':6s} | {'sigJ':6s} | {'PF':2s} | {'$/2176':7s}"
    )
    print(hdr)
    print("-" * len(hdr))
    for r in single_results:
        m = r["meta"]
        print(
            f"{r['name']:28s} | {r['pooled_acc']:6.1%} | {r['equal_ballot_acc']:6.1%} | "
            f"{r['groups_acc']:6.1%} | {r['top1_all']:5.1%} | {r['pair_grpo_snr']:+8.3f} | "
            f"{r['smooth_eb_snr']:+7.3f} | {r['a_best_z']:+7.3f} | {r['mean_group_sd']:6.4f} | "
            f"{r['emp_sigma_j_groups']:6.4f} | {m.get('parse_fails', 0):2d} | ${m.get('rl_2176_usd', 0.0):6.3f}"
        )

    print("\n=== TOP 12 OFFLINE 2-JUDGE ENSEMBLES (SORTED BY PURE GRPO SNR) ===")
    top_ens = sorted(ensemble_results, key=lambda x: x["pair_grpo_snr"], reverse=True)[:12]
    print(hdr)
    print("-" * len(hdr))
    for r in top_ens:
        m = r["meta"]
        print(
            f"{r['name'][:28]:28s} | {r['pooled_acc']:6.1%} | {r['equal_ballot_acc']:6.1%} | "
            f"{r['groups_acc']:6.1%} | {r['top1_all']:5.1%} | {r['pair_grpo_snr']:+8.3f} | "
            f"{r['smooth_eb_snr']:+7.3f} | {r['a_best_z']:+7.3f} | {r['mean_group_sd']:6.4f} | "
            f"{r['emp_sigma_j_groups']:6.4f} | {m.get('parse_fails', 0):2d} | ${m.get('rl_2176_usd', 0.0):6.3f}"
        )


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(dest="cmd", required=True)

    p_san = sub.add_parser("sanity", help="Run 3-context vision + JSON + cost sanity test")
    p_san.add_argument("--arms", nargs="*", choices=list(ARM_REGISTRY.keys()))

    p_swp = sub.add_parser("sweep", help="Run full 522-context Tinker sweep under $1.50 cap")
    p_swp.add_argument("--arms", nargs="+", required=True, choices=list(ARM_REGISTRY.keys()))
    p_swp.add_argument("--batch-size", type=int, default=16)

    sub.add_parser("report", help="Compute offline 356-pair & GRPO SNR scoreboard ($0.00)")

    args = parser.parse_args()
    if args.cmd == "sanity":
        cmd_sanity(args)
    elif args.cmd == "sweep":
        cmd_sweep(args)
    elif args.cmd == "report":
        cmd_report(args)


if __name__ == "__main__":
    main()
