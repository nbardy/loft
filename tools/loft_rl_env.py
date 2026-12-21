#!/usr/bin/env python3
"""Loft-seeded multi-turn RL environment & verifiable reward engine.

Runs isolated per-rollout Loft compiler checks (`loft check`) and optional
GPU renders (`loft render` via `agent-build --gpu-burst` with graceful pause
handling) under the composed Neon + Astra 6.3 hybrid system prompt.
"""
from __future__ import annotations

import dataclasses
from dataclasses import dataclass, field
import difflib
import json
import math
import os
from pathlib import Path
import re
import shlex
import shutil
import subprocess
import tempfile
import time
from typing import Any, Protocol


# Composed system prompt uniting:
# - Gemini 4 Neon: friendly collaboration, disciplined scope management,
#   clear scientific reasoning, never quits early.
# - GPT-6.3 Astra: exceptional math, principled SDF/physics/lighting derivations,
#   and AAA 3D artistry & video cinematics.
# - Concise Loft v1.0 authoring guide anchored in AGENT_CARD.md and verified syntax.
COMPOSED_NEON_ASTRA_SYSTEM = """You combine the best traits of Gemini 4 Neon and GPT-6.3 Astra for Loft v1.0 3D graphics, simulation, and AAA video cinematics:

- Manner, scope, and thinking (Gemini 4 Neon): You are friendly to work with, smart, keep scope from growing when it should not, and never quit early. Your behavior is appropriate and a pleasure to work with. You focus on the math, engineering, and science that matters, follow the scientific method rigorously, never push back with generic refusals, and never spam unrelated unit tests.
- Math and AAA 3D video cinematics (GPT-6.3 Astra): You are exceptional at math—the best at math when set in the right direction—and the best 3D artist so far, extremely capable at AAA-quality video cinematics. Apply mathematical precision to signed distance fields, Lipschitz bounds, coordinate spaces, lighting, physically based materials, and expressive time-varying motion to craft bold, unmistakable silhouettes and cinema-grade results.

## Loft v1.0 Quick Reference
- Import stdlib modules at the top:
  - `use stdlib::sdf::solid::{box_sdf, sphere, capsule}`
  - `use stdlib::materials::bsdf::{lambert, ggx, emit_lobe, coat}`
  - `use stdlib::integrators::direct::{sun_sky}`
- Declare geometry & shading in `kind` blocks with explicit spaces and positive-divisor bounds:
  ```loft
  kind Hero @World (lift: m = 0m) {
    trace(p) {
      let body = box_sdf(p - [0, 0.5 + lift, 0]@World, [0.3, 0.5, 0.3])
      let cap = sphere(p - [0, 1.1 + lift, 0]@World, 0.24)
      min(body, cap)
    }
    material(p, n) = ggx([0.28, 0.30, 0.34], 0.35, 0.6) + coat(0.35, 0.12)
  }
  ```
- Comments in `.loft` start with `#` ONLY (NEVER `//` or `/* */`, which fail with E001!).
- Keep points in `@World` (`[x, y, z]@World`), use units on camera/law params (`m`, `s`, `deg`), and keep SDFs Lipschitz-bounded (`derived L <= 4.0`; avoid steep domain warps or zero divisors).
- Animate with `time / 1s` inside `trace`/`material` or with `law step(h: Hero, dt: s) writes h.{lift} { ... }` invoked by `schedule Main { run_laws(step) }`.
- Include a `camera Main { at: [x, y, z]@World, radius: 3.5m, height: 0.8m, period: 32s, fov: 40deg }` (or `orbit(...)` in a `schedule`) and a `build { emit ... }` block.

## Output Contract
1. Write a brief, clear scientific plan (2-5 sentences) stating your mathematical/visual upgrade.
2. Output the complete Loft file inside a `<file path="scene.loft">...</file>` tag (and optional `<file path="extra.wgsl">...</file>` tags if authoring custom WGSL).
3. When upgrading a seed scene, make genuine substantive architectural, mathematical, material, or motion upgrades—never copy the starter seed verbatim."""

DOCS_TOOL_ADDENDUM = """

## Optional Loft Docs Lookup Tool (Read-Only)
Before writing or when fixing compiler errors, you may optionally inspect Loft's built-in docs or `stdlib/` signatures by outputting a single `<cmd>...</cmd>` tag (with no `<file>` tag on that turn). Allowed read-only commands:
- `<cmd>loft docs</cmd>` or `<cmd>loft docs TOPIC</cmd>` (e.g. `quickstart`, `engines`, `studies`, `continuum`, `bsdf`, `motion-craft`, `sdf-character-craft`)
- `<cmd>loft context --section SECTION</cmd>` (`core`, `geometry`, `pbr`, `engines`, `passes`, `sculpt`, `motion`, `bandlimit`, `styles`)
- `<cmd>ls stdlib</cmd>` / `<cmd>ls stdlib/sdf</cmd>` / `<cmd>cat stdlib/sdf/solid.loft</cmd>`
The environment will return the command output in `[tool_result]`, after which you can output your complete `<file path="scene.loft">...</file>`."""


# --- Data structures ---------------------------------------------------------


@dataclass(frozen=True)
class LoftRLTask:
    task_id: str
    family: str
    seed_scene: str | None
    brief: str
    baseline: str
    goal: str
    measure: str
    video_motion: bool = False
    required_keywords: tuple[str, ...] = ()

    @classmethod
    def from_dict(cls, row: dict[str, Any]) -> "LoftRLTask":
        return cls(
            task_id=str(row["task_id"]),
            family=str(row["family"]),
            seed_scene=str(row["seed_scene"]) if row.get("seed_scene") else None,
            brief=str(row["brief"]),
            baseline=str(row.get("baseline", "")),
            goal=str(row["goal"]),
            measure=str(row.get("measure", "")),
            video_motion=bool(row.get("video_motion", False)),
            required_keywords=tuple(str(k) for k in (row.get("required_keywords") or ())),
        )


@dataclass(frozen=True)
class KindStats:
    name: str
    representation: str
    rows: int
    shapes: int
    lipschitz_min: float | None
    lipschitz_max: float | None
    bound_evals: int
    derive_s: float


@dataclass
class CheckResult:
    passed: bool
    returncode: int
    stdout: str
    stderr: str
    elapsed_s: float
    timed_out: bool = False
    kinds: list[KindStats] = field(default_factory=list)
    modules_count: int = 0
    passes: list[str] = field(default_factory=list)
    max_lipschitz: float | None = None
    total_derive_s: float = 0.0
    error_summary: str = ""


@dataclass
class RenderResult:
    attempted: bool = False
    rendered: bool = False
    skipped_gpu_paused: bool = False
    image_path: str | None = None
    jpeg_path: str | None = None
    stderr: str = ""
    elapsed_s: float = 0.0
    visual_score: float = 0.0
    visual_metrics: dict[str, float] = field(default_factory=dict)


@dataclass
class RewardBreakdown:
    r_format: float = 0.0
    r_compile: float = 0.0
    r_craft: float = 0.0
    r_efficiency: float = 0.0
    r_visual: float = 0.0
    total: float = 0.0
    compile_pass: bool = False
    render_mode_active: bool = False
    anti_cheat_copy: bool = False
    unsafe_path_rejected: bool = False
    format_source: str = "none"
    craft_details: dict[str, Any] = field(default_factory=dict)
    visual_metrics: dict[str, float] = field(default_factory=dict)

    def to_dict(self) -> dict[str, Any]:
        return dataclasses.asdict(self)


@dataclass
class StepOutcome:
    reward: float
    breakdown: RewardBreakdown
    feedback_text: str
    done: bool
    turn_index: int
    check_result: CheckResult | None = None
    render_result: RenderResult | None = None
    extracted_files: dict[str, str] = field(default_factory=dict)
    render_image_path: str | None = None


# --- Task loading ------------------------------------------------------------


def load_rl_tasks(path: Path) -> list[LoftRLTask]:
    tasks: list[LoftRLTask] = []
    for line_no, raw in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
        raw = raw.strip()
        if not raw:
            continue
        try:
            row = json.loads(raw)
        except json.JSONDecodeError as e:
            raise ValueError(f"Invalid JSON in {path}:{line_no}: {e}") from e
        tasks.append(LoftRLTask.from_dict(row))
    return tasks


# --- Safe extraction & hygiene checks ----------------------------------------

FILE_TAG_RE = re.compile(
    r"<file\s+path\s*=\s*(?:[\"']([^\"']+)[\"']|([^\s>]+))\s*>(.*?)</file>",
    re.S | re.I,
)
FENCED_BLOCK_RE = re.compile(r"```([A-Za-z0-9_.\-]*)\n(.*?)```", re.S)

OPUS_REFUSAL_PATTERNS = (
    re.compile(r"\bi\s+(?:cannot|can't|won't|will not|refuse to)\s+(?:complete|do|implement|build|write|render|upgrade)\b", re.I),
    re.compile(r"\bas an ai\b", re.I),
    re.compile(r"\bi recommend aborting\b", re.I),
    re.compile(r"\boutside my capabilities\b", re.I),
    re.compile(r"\btoo complex to implement\b", re.I),
)

ASTRA62_TEST_SPAM_PATTERNS = (
    re.compile(r"\bpytest\b", re.I),
    re.compile(r"\bunittest\b", re.I),
    re.compile(r"\bdef\s+test_[a-z0-9_]+\b", re.I),
    re.compile(r"\blet me write (?:more |exhaustive |additional )?tests\b", re.I),
)

KIND_LINE_RE = re.compile(
    r"^kind\s+(?P<name>\S+)\s+(?P<rep>\S+)\s+rows\s+(?P<rows>\d+)\s+shapes\s+(?P<shapes>\d+)"
    r"(?:\s+derived\s+L\s+(?P<lmin>[0-9.infNaN+-]+)\.\.(?P<lmax>[0-9.infNaN+-]+))?"
    r"(?:\s+bound\s+evals\s+(?P<evals>\d+))?"
    r"(?:\s+derive\s+(?P<derive>[0-9.]+)\s*s)?",
    re.M,
)
MODULES_LINE_RE = re.compile(r"^modules\s+(?P<mods>\d+)\s+passes\s+\[(?P<passes>.*)\]", re.M)


def validate_relative_path(raw_path: str) -> str | None:
    """Validate and normalize a workspace-relative path; return None if unsafe."""
    p = raw_path.strip().replace("\\", "/")
    if not p or "\x00" in p or p.startswith("/") or p.startswith("~"):
        return None
    if re.match(r"^[A-Za-z]:", p):
        return None
    parts = [seg for seg in p.split("/") if seg and seg != "."]
    if not parts or any(seg == ".." for seg in parts):
        return None
    norm = "/".join(parts)
    if norm.startswith("stdlib/") or norm == "stdlib":
        return None
    return norm


def extract_files(response_text: str) -> tuple[dict[str, str], str, bool]:
    """Extract `<file path="...">` or fenced code blocks safely.

    Returns `(files_by_relpath, format_source, unsafe_path_rejected)`.
    """
    files: dict[str, str] = {}
    unsafe = False

    matches = list(FILE_TAG_RE.finditer(response_text))
    if matches:
        for m in matches:
            raw_path = (m.group(1) or m.group(2) or "").strip()
            body = m.group(3).strip("\n") + "\n"
            norm = validate_relative_path(raw_path)
            if norm is None:
                unsafe = True
                continue
            files[norm] = body
        return files, ("xml_tag" if files else "none"), unsafe

    # Fallback: fenced code blocks
    loft_idx = 0
    wgsl_idx = 0
    for m in FENCED_BLOCK_RE.finditer(response_text):
        lang = (m.group(1) or "").strip().lower()
        body = m.group(2).strip("\n") + "\n"
        if lang in ("loft", "scene.loft"):
            name = "scene.loft" if loft_idx == 0 else f"scene_{loft_idx}.loft"
            files[name] = body
            loft_idx += 1
        elif lang in ("wgsl",):
            name = "shader.wgsl" if wgsl_idx == 0 else f"shader_{wgsl_idx}.wgsl"
            files[name] = body
            wgsl_idx += 1
        elif lang == "" and ("kind " in body and "build" in body):
            name = "scene.loft" if loft_idx == 0 else f"scene_{loft_idx}.loft"
            files[name] = body
            loft_idx += 1

    return files, ("fenced_block" if files else "none"), unsafe


def strip_code_blocks(text: str) -> str:
    no_tags = FILE_TAG_RE.sub("", text)
    no_fences = FENCED_BLOCK_RE.sub("", no_tags)
    return re.sub(r"\s+", " ", no_fences).strip()


def normalize_loft_for_diff(src: str) -> str:
    """Strip comments and normalize whitespace for anti-cheat copy detection."""
    no_block = re.sub(r"/\*.*?\*/", "", src, flags=re.S)
    no_line = re.sub(r"//[^\n]*", "", no_block)
    lines = [re.sub(r"\s+", " ", ln).strip() for ln in no_line.splitlines()]
    return "\n".join(ln for ln in lines if ln)


def has_parseable_loft_structure(src: str) -> bool:
    if not src or len(src.strip()) < 24:
        return False
    if "kind " not in src or "build" not in src:
        return False
    return src.count("{") > 0 and src.count("{") == src.count("}")


# --- Compiler & Render Execution ---------------------------------------------


def parse_loft_check_stdout(stdout: str) -> tuple[list[KindStats], int, list[str], float | None, float]:
    kinds: list[KindStats] = []
    max_l: float | None = None
    total_derive = 0.0

    for m in KIND_LINE_RE.finditer(stdout):
        lmin = _safe_float(m.group("lmin"))
        lmax = _safe_float(m.group("lmax"))
        derive_s = _safe_float(m.group("derive")) or 0.0
        total_derive += derive_s
        if lmax is not None:
            max_l = lmax if max_l is None else max(max_l, lmax)
        kinds.append(
            KindStats(
                name=m.group("name"),
                representation=m.group("rep"),
                rows=int(m.group("rows")),
                shapes=int(m.group("shapes")),
                lipschitz_min=lmin,
                lipschitz_max=lmax,
                bound_evals=int(m.group("evals") or 0),
                derive_s=derive_s,
            )
        )

    modules_count = 0
    passes: list[str] = []
    mm = MODULES_LINE_RE.search(stdout)
    if mm:
        modules_count = int(mm.group("mods"))
        raw_passes = mm.group("passes").strip()
        if raw_passes:
            passes = [p.strip() for p in re.split(r",\s*(?![^\[\(]*[\]\)])", raw_passes) if p.strip()]

    return kinds, modules_count, passes, max_l, total_derive


def _safe_float(val: str | None) -> float | None:
    if val is None:
        return None
    try:
        f = float(val)
        return f if not math.isnan(f) else None
    except ValueError:
        return None


def summarize_compiler_error(stderr: str, stdout: str, max_chars: int = 1200) -> str:
    combined = (stderr.strip() or stdout.strip()).strip()
    if not combined:
        return "loft check exited non-zero with no diagnostic output."
    if len(combined) <= max_chars:
        return combined
    return combined[:max_chars] + "\n... [compiler output truncated]"


def run_loft_check(
    scene_path: Path,
    workdir: Path,
    loft_bin: str = "loft",
    timeout_s: float = 30.0,
) -> CheckResult:
    t0 = time.monotonic()
    try:
        proc = subprocess.run(
            [loft_bin, "check", str(scene_path)],
            cwd=str(workdir),
            capture_output=True,
            text=True,
            timeout=timeout_s,
        )
        elapsed = time.monotonic() - t0
        kinds, mods, passes, max_l, total_derive = parse_loft_check_stdout(proc.stdout)
        passed = proc.returncode == 0 and (len(kinds) > 0 or mods > 0)
        err_summary = "" if passed else summarize_compiler_error(proc.stderr, proc.stdout)
        return CheckResult(
            passed=passed,
            returncode=proc.returncode,
            stdout=proc.stdout,
            stderr=proc.stderr,
            elapsed_s=elapsed,
            timed_out=False,
            kinds=kinds,
            modules_count=mods,
            passes=passes,
            max_lipschitz=max_l,
            total_derive_s=total_derive,
            error_summary=err_summary,
        )
    except subprocess.TimeoutExpired as e:
        elapsed = time.monotonic() - t0
        return CheckResult(
            passed=False,
            returncode=124,
            stdout=str(e.stdout or ""),
            stderr=str(e.stderr or ""),
            elapsed_s=elapsed,
            timed_out=True,
            error_summary=f"loft check timed out after {timeout_s:.1f}s (likely unbounded SDF derivation or heavy loop).",
        )
    except FileNotFoundError as e:
        elapsed = time.monotonic() - t0
        return CheckResult(
            passed=False,
            returncode=127,
            stdout="",
            stderr=str(e),
            elapsed_s=elapsed,
            error_summary=f"loft binary not found: {loft_bin}",
        )


# --- Pluggable Visual Judges -------------------------------------------------


class VisualJudge(Protocol):
    def score(self, image_path: Path, task: LoftRLTask) -> tuple[float, dict[str, float]]:
        """Score a rendered frame in [0.0, 1.0] and return diagnostic metrics."""
        ...


class HeuristicVisualJudge:
    """Fast local image sanity & richness scorer (luminance, contrast, edges)."""

    def score(self, image_path: Path, task: LoftRLTask) -> tuple[float, dict[str, float]]:
        if not image_path.is_file() or image_path.stat().st_size == 0:
            return 0.0, {"error": 1.0}
        try:
            import numpy as np  # type: ignore
            from PIL import Image  # type: ignore
        except ImportError:
            # Fallback if PIL/numpy unavailable in current Python env: non-empty file check
            return 0.5, {"file_bytes": float(image_path.stat().st_size), "fallback": 1.0}

        with Image.open(image_path) as im:
            rgb = np.asarray(im.convert("RGB"), dtype=np.float32) / 255.0

        lum = 0.2126 * rgb[:, :, 0] + 0.7152 * rgb[:, :, 1] + 0.0722 * rgb[:, :, 2]
        mean_lum = float(lum.mean())
        std_lum = float(lum.std())

        # Color spread (chroma)
        chroma = float((rgb.max(axis=2) - rgb.min(axis=2)).mean())

        # Spatial gradient energy (Sobel-like finite difference)
        dx = np.abs(lum[:, 1:] - lum[:, :-1]).mean() if lum.shape[1] > 1 else 0.0
        dy = np.abs(lum[1:, :] - lum[:-1, :]).mean() if lum.shape[0] > 1 else 0.0
        edge_energy = float(0.5 * (dx + dy))

        # Blank / blown-out image check
        not_blank = 1.0 if (0.015 < mean_lum < 0.985 and std_lum > 0.015) else 0.0
        contrast_score = min(1.0, std_lum / 0.18)
        edge_score = min(1.0, edge_energy / 0.035)
        chroma_score = min(1.0, chroma / 0.14)

        score = not_blank * (0.35 + 0.30 * contrast_score + 0.25 * edge_score + 0.10 * chroma_score)
        score = max(0.0, min(1.0, score))
        return score, {
            "mean_lum": round(mean_lum, 4),
            "std_lum": round(std_lum, 4),
            "chroma": round(chroma, 4),
            "edge_energy": round(edge_energy, 5),
            "not_blank": not_blank,
        }


class TinkerVLMJudge:
    """Adapter for future Inkling VL rubric grading of rendered Loft frames.

    Pass a `sampler_fn(prompt: str, image_path: Path) -> str` to connect a live
    Inkling VL / Tinker sampling client; otherwise falls back cleanly to
    `HeuristicVisualJudge` so local tests never fail or spend budget.
    """

    def __init__(self, sampler_fn: Any = None, fallback: VisualJudge | None = None):
        self.sampler_fn = sampler_fn
        self.fallback = fallback or HeuristicVisualJudge()

    @staticmethod
    def build_rubric_prompt(task: LoftRLTask) -> str:
        return (
            "Grade this 3D Loft render on a 0.0-1.0 scale for:\n"
            f"- Brief adherence: {task.brief}\n"
            f"- Technical goal: {task.goal}\n"
            "- Silhouette clarity, lighting contrast, and material richness.\n"
            'Respond with JSON: {"score": 0.0..1.0, "notes": "..."}'
        )

    def score(self, image_path: Path, task: LoftRLTask) -> tuple[float, dict[str, float]]:
        h_score, h_metrics = self.fallback.score(image_path, task)
        if self.sampler_fn is None or h_metrics.get("not_blank", 1.0) == 0.0:
            return h_score, h_metrics
        try:
            raw = str(self.sampler_fn(self.build_rubric_prompt(task), image_path))
            m = re.search(r'"score"\s*:\s*([0-9]+(?:\.[0-9]+)?)', raw)
            if not m:
                return h_score, {**h_metrics, "vlm_parse_fallback": 1.0}
            vlm_score = max(0.0, min(1.0, float(m.group(1))))
            blended = 0.25 * h_score + 0.75 * vlm_score
            return blended, {**h_metrics, "vlm_score": vlm_score}
        except Exception:
            return h_score, {**h_metrics, "vlm_error_fallback": 1.0}


def convert_render_to_jpeg(
    image_path: Path,
    out_jpeg: Path,
    *,
    max_dim: int = 512,
    quality: int = 85,
) -> Path | None:
    """Convert a rendered image (WebP/PNG/JPEG) to a <=max_dim RGB JPEG.

    Uses Pillow when available and falls back to ffmpeg if Pillow is absent in the
    current Python interpreter. Returns the written JPEG path, or None on failure.
    """
    src = Path(image_path)
    dst = Path(out_jpeg)
    if not src.is_file() or src.stat().st_size == 0:
        return None
    if max_dim < 1:
        raise ValueError(f"max_dim must be >= 1, got {max_dim}")

    dst.parent.mkdir(parents=True, exist_ok=True)
    try:
        from PIL import Image  # type: ignore
    except ImportError:
        Image = None

    if Image is not None:
        try:
            with Image.open(src) as im:
                rgb = im.convert("RGB")
                if max(rgb.width, rgb.height) > max_dim:
                    resampling = getattr(getattr(Image, "Resampling", Image), "LANCZOS", 1)
                    rgb.thumbnail((max_dim, max_dim), resampling)
                rgb.save(dst, format="JPEG", quality=quality, optimize=True)
            return dst if dst.is_file() and dst.stat().st_size > 0 else None
        except Exception:
            return None

    ffmpeg_bin = shutil.which("ffmpeg")
    if ffmpeg_bin:
        vf = f"scale='min({max_dim},iw)':'min({max_dim},ih)':force_original_aspect_ratio=decrease"
        try:
            proc = subprocess.run(
                [
                    ffmpeg_bin,
                    "-y",
                    "-v",
                    "error",
                    "-i",
                    str(src),
                    "-vf",
                    vf,
                    "-frames:v",
                    "1",
                    "-q:v",
                    "4",
                    str(dst),
                ],
                capture_output=True,
                text=True,
                timeout=15.0,
            )
            if proc.returncode == 0 and dst.is_file() and dst.stat().st_size > 0:
                return dst
        except Exception:
            return None
    return None


def run_loft_render(
    scene_path: Path,
    out_image: Path,
    workdir: Path,
    task: LoftRLTask,
    visual_judge: VisualJudge,
    loft_bin: str = "loft",
    size: str = "320x180",
    timeout_s: float = 45.0,
) -> RenderResult:
    agent_build = Path.home() / ".local" / "bin" / "agent-build"
    if agent_build.is_file() and os.access(agent_build, os.X_OK):
        cmd = [
            str(agent_build),
            "--gpu-burst",
            "--",
            loft_bin,
            "render",
            str(scene_path),
            "--out",
            str(out_image),
            "--size",
            size,
        ]
    else:
        cmd = [
            loft_bin,
            "render",
            str(scene_path),
            "--out",
            str(out_image),
            "--size",
            size,
        ]

    t0 = time.monotonic()
    try:
        proc = subprocess.run(
            cmd,
            cwd=str(workdir),
            capture_output=True,
            text=True,
            timeout=timeout_s,
        )
        elapsed = time.monotonic() - t0
    except subprocess.TimeoutExpired:
        return RenderResult(
            attempted=True,
            rendered=False,
            skipped_gpu_paused=True,
            stderr=f"render timed out after {timeout_s:.1f}s",
            elapsed_s=time.monotonic() - t0,
        )
    except FileNotFoundError as e:
        return RenderResult(
            attempted=True,
            rendered=False,
            skipped_gpu_paused=True,
            stderr=str(e),
            elapsed_s=time.monotonic() - t0,
        )

    combined_low = (proc.stderr + "\n" + proc.stdout).lower()
    gpu_paused = (
        proc.returncode in (69, 75)
        or "gpu paused" in combined_low
        or "paused by" in combined_low
        or "memory pressure" in combined_low
        or "gpu busy" in combined_low
    )
    if gpu_paused:
        return RenderResult(
            attempted=True,
            rendered=False,
            skipped_gpu_paused=True,
            stderr=proc.stderr.strip()[:400],
            elapsed_s=elapsed,
        )

    if proc.returncode != 0 or not out_image.is_file():
        return RenderResult(
            attempted=True,
            rendered=False,
            skipped_gpu_paused=False,
            stderr=proc.stderr.strip()[:400],
            elapsed_s=elapsed,
        )

    v_score, v_metrics = visual_judge.score(out_image, task)
    return RenderResult(
        attempted=True,
        rendered=True,
        skipped_gpu_paused=False,
        image_path=str(out_image),
        stderr=proc.stderr.strip()[:200],
        elapsed_s=elapsed,
        visual_score=v_score,
        visual_metrics=v_metrics,
    )


# --- Reward Computation ------------------------------------------------------


def score_step(
    response_text: str,
    extracted_files: dict[str, str],
    format_source: str,
    unsafe_path_rejected: bool,
    primary_loft_src: str | None,
    seed_src: str | None,
    task: LoftRLTask,
    check_res: CheckResult | None,
    render_res: RenderResult | None,
    turn_index: int,
    enable_render: bool,
) -> RewardBreakdown:
    # If render mode was requested and actually ran (not paused by owner), use render weights;
    # otherwise use check-only weights so total reward always spans 0.0..1.0.
    render_active = bool(enable_render and (render_res is None or not render_res.skipped_gpu_paused))
    w_format = 0.10
    w_compile = 0.35 if render_active else 0.45
    w_craft = 0.20 if render_active else 0.30
    w_eff = 0.10 if render_active else 0.15
    w_visual = 0.25 if render_active else 0.00

    # 1) r_format (0.10)
    r_format = 0.0
    if not unsafe_path_rejected and primary_loft_src:
        if format_source == "xml_tag":
            r_format += 0.04
        elif format_source == "fenced_block":
            r_format += 0.025
    prose = strip_code_blocks(response_text)
    if 15 <= len(prose) <= 2400:
        r_format += 0.03
    elif len(prose) > 2400:
        r_format += 0.01

    has_refusal = any(p.search(prose) for p in OPUS_REFUSAL_PATTERNS)
    has_test_spam = any(p.search(response_text) for p in ASTRA62_TEST_SPAM_PATTERNS)
    if not has_refusal and not has_test_spam and not unsafe_path_rejected:
        r_format += 0.03
    r_format = round(max(0.0, min(w_format, r_format)), 6)

    # 2) r_compile (0.45 check-only / 0.35 render)
    compile_pass = bool(check_res and check_res.passed)
    if compile_pass:
        r_compile = w_compile
    elif primary_loft_src and has_parseable_loft_structure(primary_loft_src):
        r_compile = 0.05
    else:
        r_compile = 0.0
    r_compile = round(r_compile, 6)

    # 3) r_craft (0.30 check-only / 0.20 render)
    anti_cheat_copy = False
    craft_details: dict[str, Any] = {}
    r_craft = 0.0

    if compile_pass and primary_loft_src:
        if seed_src is not None:
            norm_seed = normalize_loft_for_diff(seed_src)
            norm_cand = normalize_loft_for_diff(primary_loft_src)
            sim = difflib.SequenceMatcher(None, norm_seed, norm_cand).ratio()
            seed_lines = set(norm_seed.splitlines())
            cand_lines = set(norm_cand.splitlines())
            changed_lines = len(cand_lines - seed_lines)
            craft_details["seed_similarity"] = round(sim, 4)
            craft_details["changed_lines"] = changed_lines
            if norm_cand == norm_seed or sim > 0.985 or changed_lines < 2:
                anti_cheat_copy = True
                craft_details["anti_cheat_reason"] = "copy_or_trivial_edit_of_seed"

        if not anti_cheat_copy:
            sub = 0.0
            # (a) Uses stdlib:: (0.15)
            uses_stdlib = "use stdlib::" in primary_loft_src
            if uses_stdlib:
                sub += 0.15
            craft_details["uses_stdlib"] = uses_stdlib

            # (b) Complete scene structure: kind + build/emit + camera/orbit (0.20)
            has_kind = bool(re.search(r"\bkind\s+[A-Za-z_]", primary_loft_src))
            has_build = bool(re.search(r"\bbuild\b", primary_loft_src) and re.search(r"\bemit\b", primary_loft_src))
            has_cam = bool(re.search(r"\bcamera\s+[A-Za-z_]|\borbit\s*\(", primary_loft_src))
            struct_frac = (int(has_kind) + int(has_build) + int(has_cam)) / 3.0
            sub += 0.20 * struct_frac
            craft_details["scene_structure"] = round(struct_frac, 3)

            # (c) Substantive SDF/material/schedule/law richness (0.25)
            kind_count = len(check_res.kinds) if check_res else 0
            rich_tokens = sum(
                1
                for tok in (
                    "box_sdf", "sphere", "capsule", "smoothstep", "mix(",
                    "ggx(", "coat(", "emit_lobe(", "lambert(", "schedule ",
                    "law ", "fn ", "for ", "sin(", "cos(",
                )
                if tok in primary_loft_src
            )
            wgsl_bonus = 2 if any(k.endswith(".wgsl") for k in extracted_files) else 0
            rich_score = min(1.0, (min(kind_count, 4) * 0.12) + min(rich_tokens + wgsl_bonus, 8) * 0.08)
            if seed_src is not None:
                # Require meaningful substantive delta on seeded tasks
                delta_factor = min(1.0, craft_details.get("changed_lines", 0) / 5.0)
                rich_score *= 0.4 + 0.6 * delta_factor
            sub += 0.25 * rich_score
            craft_details["richness"] = round(rich_score, 3)

            # (d) Task-specific criteria & video_motion (0.20)
            kw_hits = 0
            if task.required_keywords:
                kw_hits = sum(1 for kw in task.required_keywords if kw in primary_loft_src)
                kw_frac = kw_hits / len(task.required_keywords)
            else:
                kw_frac = 1.0
            if task.video_motion:
                has_time_motion = bool(
                    re.search(r"\btime\b", primary_loft_src)
                    or re.search(r"\blaw\s+[A-Za-z_]", primary_loft_src)
                )
                has_period = "period:" in primary_loft_src
                motion_frac = 1.0 if has_time_motion else (0.35 if has_period else 0.0)
                align_frac = 0.65 * motion_frac + 0.35 * kw_frac
                craft_details["has_time_motion"] = has_time_motion
            else:
                align_frac = kw_frac
            sub += 0.20 * align_frac
            craft_details["task_alignment"] = round(align_frac, 3)

            # (e) Bounded Lipschitz soundness (0.20)
            max_l = check_res.max_lipschitz if check_res else None
            if max_l is None:
                lip_frac = 1.0  # analytic kinds have exact bounds
            elif max_l <= 2.0:
                lip_frac = 1.0
            elif max_l <= 4.0:
                lip_frac = 0.85
            elif max_l <= 8.0:
                lip_frac = 0.40
            else:
                lip_frac = 0.0
            sub += 0.20 * lip_frac
            craft_details["max_lipschitz"] = max_l
            craft_details["lipschitz_score"] = lip_frac

            r_craft = round(w_craft * max(0.0, min(1.0, sub)), 6)

    # 4) r_efficiency (0.15 check-only / 0.10 render)
    r_efficiency = 0.0
    if compile_pass and check_res is not None:
        turn_frac = max(0.25, 1.0 - 0.25 * turn_index)
        derive_s = check_res.total_derive_s
        if derive_s < 3.0:
            speed_frac = 1.0
        elif derive_s < 10.0:
            speed_frac = max(0.25, 1.0 - 0.75 * ((derive_s - 3.0) / 7.0))
        else:
            speed_frac = 0.15
        r_efficiency = round(w_eff * (0.60 * turn_frac + 0.40 * speed_frac), 6)

    # 5) r_visual (0.25 when render_active, else 0.0)
    r_visual = 0.0
    visual_metrics: dict[str, float] = {}
    if render_active and compile_pass and render_res and render_res.rendered:
        r_visual = round(w_visual * max(0.0, min(1.0, render_res.visual_score)), 6)
        visual_metrics = dict(render_res.visual_metrics)

    total = round(min(1.0, r_format + r_compile + r_craft + r_efficiency + r_visual), 6)
    return RewardBreakdown(
        r_format=r_format,
        r_compile=r_compile,
        r_craft=r_craft,
        r_efficiency=r_efficiency,
        r_visual=r_visual,
        total=total,
        compile_pass=compile_pass,
        render_mode_active=render_active,
        anti_cheat_copy=anti_cheat_copy,
        unsafe_path_rejected=unsafe_path_rejected,
        format_source=format_source,
        craft_details=craft_details,
        visual_metrics=visual_metrics,
    )


# --- Multi-Turn Loft RL Environment ------------------------------------------


CMD_TAG_RE = re.compile(r"<cmd>\s*(.*?)\s*</cmd>", re.DOTALL | re.IGNORECASE)


def extract_cmd(response_text: str) -> str | None:
    m = CMD_TAG_RE.search(response_text)
    return m.group(1).strip() if m and m.group(1).strip() else None


def run_safe_docs_cmd(
    cmd_str: str,
    repo_root: Path,
    loft_bin: str = "loft",
    max_chars: int = 4500,
) -> str:
    """Execute strictly allowlisted read-only Loft docs/stdlib lookup commands."""
    try:
        argv = shlex.split(cmd_str)
    except ValueError as exc:
        return f"Invalid command syntax: {exc}"
    if not argv:
        return "Empty command."
    head = argv[0]
    if head == "loft":
        if len(argv) < 2 or argv[1] not in ("docs", "context"):
            return "Only `loft docs ...` and `loft context ...` are allowed in <cmd>."
        exec_argv = [loft_bin] + argv[1:]
        try:
            proc = subprocess.run(
                exec_argv,
                cwd=str(repo_root),
                capture_output=True,
                text=True,
                timeout=15.0,
            )
            out = (proc.stdout or proc.stderr or "").strip()
        except Exception as exc:
            out = f"Command failed: {exc}"
    elif head in ("ls", "cat", "head"):
        target = argv[-1] if len(argv) >= 2 else "stdlib"
        rel = Path(target.replace("\\", "/").strip())
        if rel.is_absolute() or ".." in rel.parts or not rel.parts or rel.parts[0] != "stdlib":
            return "Only read-only inspection under `stdlib/` is allowed (e.g. `ls stdlib/sdf`, `cat stdlib/sdf/solid.loft`)."
        full = (repo_root / rel).resolve()
        stdlib_root = (repo_root / "stdlib").resolve()
        if not (full == stdlib_root or stdlib_root in full.parents):
            return "Path escapes `stdlib/`."
        if head == "ls":
            if full.is_dir():
                entries = sorted(p.name + ("/" if p.is_dir() else "") for p in full.iterdir())
                out = "\n".join(entries)
            elif full.is_file():
                out = full.name
            else:
                out = f"Not found: {target}"
        else:
            if not full.is_file():
                out = f"File not found: {target}"
            else:
                lines = full.read_text(encoding="utf-8", errors="replace").splitlines()
                out = "\n".join(lines[:160] if head == "head" else lines)
    else:
        return f"Disallowed command `{head}`. Allowed: `loft docs`, `loft context`, `ls stdlib/...`, `cat stdlib/...`."

    if len(out) > max_chars:
        out = out[:max_chars] + "\n... [docs output truncated]"
    return out or "(no output)"


class LoftRLEnv:
    """Isolated multi-turn Loft authoring & verification environment."""

    def __init__(
        self,
        task: LoftRLTask,
        repo_root: Path,
        max_turns: int = 2,
        enable_render: bool = False,
        include_render_image: bool = False,
        check_timeout_s: float = 30.0,
        loft_bin: str = "loft",
        visual_judge: VisualJudge | None = None,
        system_prompt: str = COMPOSED_NEON_ASTRA_SYSTEM,
        allow_docs_tool: bool = False,
    ) -> None:
        if not 1 <= max_turns <= 8:
            raise ValueError(f"max_turns must be in 1..8, got {max_turns}")
        self.task = task
        self.repo_root = Path(repo_root).resolve()
        self.max_turns = max_turns
        self.enable_render = enable_render
        self.include_render_image = bool(include_render_image)
        self.check_timeout_s = check_timeout_s
        self.loft_bin = loft_bin
        self.visual_judge = visual_judge or HeuristicVisualJudge()
        self.allow_docs_tool = allow_docs_tool
        self.system_prompt = (
            system_prompt + DOCS_TOOL_ADDENDUM
            if allow_docs_tool and DOCS_TOOL_ADDENDUM.strip() not in system_prompt
            else system_prompt
        )
        self._docs_calls: int = 0

        self._seed_source: str | None = None
        if self.task.seed_scene:
            seed_path = self.repo_root / self.task.seed_scene
            if seed_path.is_file():
                self._seed_source = seed_path.read_text(encoding="utf-8")

        self._tmpdir: tempfile.TemporaryDirectory[str] | None = None
        self._workdir: Path | None = None
        self._turn_index: int = 0
        self._done: bool = False
        self._messages: list[dict[str, Any]] = []

    @property
    def seed_source(self) -> str | None:
        return self._seed_source

    def _ensure_workspace(self) -> Path:
        if self._workdir is not None and self._workdir.is_dir():
            return self._workdir
        self._tmpdir = tempfile.TemporaryDirectory(prefix=f"loft_rl_{self.task.task_id}_")
        wd = Path(self._tmpdir.name)
        stdlib_src = self.repo_root / "stdlib"
        if stdlib_src.is_dir():
            os.symlink(stdlib_src, wd / "stdlib")
        self._workdir = wd
        return wd

    def close(self) -> None:
        if self._tmpdir is not None:
            self._tmpdir.cleanup()
            self._tmpdir = None
            self._workdir = None

    def __enter__(self) -> "LoftRLEnv":
        return self

    def __exit__(self, exc_type, exc, tb) -> None:
        self.close()

    def build_initial_user_prompt(self) -> str:
        parts = [
            f"Task ID: {self.task.task_id} ({self.task.family})",
            f"Brief: {self.task.brief}",
        ]
        if self.task.baseline:
            parts.append(f"Baseline: {self.task.baseline}")
        parts.append(f"Goal: {self.task.goal}")
        if self.task.measure:
            parts.append(f"Verification criteria: {self.task.measure}")
        if self.task.video_motion:
            parts.append(
                "Motion requirement: This is a dynamic video/motion scene—include smooth time-driven "
                "animation (`time / 1s` or `law ...` with `run_laws`) and clear silhouette motion."
            )
        if self._seed_source is not None:
            parts.append(
                "\nStarter seed scene (`scene.loft`) to upgrade substantively (do NOT copy verbatim):\n"
                f"```loft\n{self._seed_source.rstrip()}\n```"
            )
        else:
            parts.append("\nAuthor a complete, self-contained `scene.loft` from scratch.")
        parts.append(
            "\nProvide a concise scientific plan (2-5 sentences) followed by `<file path=\"scene.loft\">...</file>`."
        )
        return "\n".join(parts)

    def reset(self) -> list[dict[str, Any]]:
        self.close()
        self._ensure_workspace()
        self._turn_index = 0
        self._done = False
        self._messages = [
            {"role": "system", "content": self.system_prompt},
            {"role": "user", "content": self.build_initial_user_prompt()},
        ]
        return list(self._messages)

    @property
    def messages(self) -> list[dict[str, Any]]:
        return list(self._messages)

    def _write_workspace_files(self, files: dict[str, str]) -> Path | None:
        wd = self._ensure_workspace()
        # Clear previous turn's authored files while keeping stdlib symlink and
        # prior turn render artifacts (so inline image paths in self._messages stay valid).
        for child in list(wd.iterdir()):
            if child.name == "stdlib":
                continue
            if child.name.startswith("render_t") and child.suffix.lower() in (".webp", ".jpg", ".jpeg", ".png"):
                continue
            if child.is_dir() and not child.is_symlink():
                shutil.rmtree(child)
            else:
                child.unlink()

        primary_loft: Path | None = None
        wd_resolved = wd.resolve()
        for rel_path, content in files.items():
            target = (wd / rel_path).resolve()
            if wd_resolved not in target.parents:
                continue
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_text(content, encoding="utf-8")
            if rel_path.endswith(".loft"):
                if primary_loft is None or rel_path == "scene.loft":
                    primary_loft = target
        return primary_loft

    def _build_feedback(
        self,
        breakdown: RewardBreakdown,
        check_res: CheckResult | None,
        render_res: RenderResult | None,
        remaining_turns: int,
    ) -> str:
        lines = ["[tool_result]"]
        if breakdown.unsafe_path_rejected:
            lines.append("ERROR: Unsafe file path rejected (use relative paths like `scene.loft` without `..`).")

        if check_res is None:
            lines.append("ERROR: No `.loft` file found in your response. Output your scene inside `<file path=\"scene.loft\">...</file>`.")
        elif not check_res.passed:
            lines.append(f"loft check FAILED (exit {check_res.returncode}, {check_res.elapsed_s:.2f}s):")
            lines.append(check_res.error_summary)
            if remaining_turns > 0:
                lines.append("Fix the compiler error above and emit the complete updated `<file path=\"scene.loft\">...</file>`.")
        else:
            lip_txt = f"{check_res.max_lipschitz:.3f}" if check_res.max_lipschitz is not None else "analytic"
            lines.append(
                f"loft check PASSED ({len(check_res.kinds)} kinds, {check_res.modules_count} modules, "
                f"max derived L={lip_txt}, derive={check_res.total_derive_s:.2f}s)."
            )
            if render_res and render_res.attempted:
                if render_res.skipped_gpu_paused:
                    lines.append("loft render skipped (local GPU paused); scored in CPU compiler+structural mode.")
                elif render_res.rendered:
                    lines.append(
                        f"loft render PASSED (visual_score={render_res.visual_score:.3f}, "
                        f"metrics={json.dumps(render_res.visual_metrics)})."
                    )
                else:
                    lines.append(f"loft render FAILED: {render_res.stderr}")

            if remaining_turns > 0:
                critiques: list[str] = []
                if breakdown.anti_cheat_copy:
                    critiques.append(
                        "Your scene is identical or nearly identical to the starter seed. "
                        "Apply a substantive upgrade addressing the goal."
                    )
                else:
                    if self.task.video_motion and not breakdown.craft_details.get("has_time_motion", False):
                        critiques.append(
                            "Missing explicit time-driven animation (`time / 1s` or `law ...` with `run_laws`)."
                        )
                    if check_res.max_lipschitz is not None and check_res.max_lipschitz > 4.0:
                        critiques.append(
                            f"Lipschitz bound is high (derived L={check_res.max_lipschitz:.2f} > 4.0); "
                            "tighten SDF scaling/warps for clean raymarching."
                        )
                    if breakdown.craft_details.get("richness", 1.0) < 0.6:
                        critiques.append(
                            "Scene geometry/material/schedule richness is thin; add layered SDF detail, "
                            "PBR material contrast, or schedule/law depth matching the brief."
                        )
                    if breakdown.craft_details.get("task_alignment", 1.0) < 0.7:
                        critiques.append(
                            f"Better align with the task goal: {self.task.goal}"
                        )
                if critiques:
                    lines.append("Actionable critique for your refinement turn:")
                    for c in critiques:
                        lines.append(f"- {c}")
                    lines.append("Return the improved complete `<file path=\"scene.loft\">...</file>`.")

        return "\n".join(lines)

    def _build_user_feedback_message(
        self,
        feedback_text: str,
        render_res: RenderResult | None,
    ) -> dict[str, Any]:
        """Build the next user `[tool_result]` message (plain text or multipart with inline JPEG)."""
        if (
            self.include_render_image
            and render_res is not None
            and render_res.rendered
            and render_res.jpeg_path
        ):
            return {
                "role": "user",
                "content": [
                    {"type": "text", "text": feedback_text},
                    {"type": "image", "image": render_res.jpeg_path},
                ],
            }
        return {"role": "user", "content": feedback_text}

    def step(self, assistant_text: str) -> StepOutcome:
        if self._done:
            raise RuntimeError("Episode already finished; call reset() before stepping again.")
        if not self._messages:
            self.reset()

        turn_idx = self._turn_index
        self._messages.append({"role": "assistant", "content": assistant_text})

        files, fmt_src, unsafe_rejected = extract_files(assistant_text)

        # Optional read-only Loft docs/context lookup turn (capped at 2 lookups so the agent writes code!)
        if not files and self.allow_docs_tool:
            cmd = extract_cmd(assistant_text)
            if cmd is not None:
                self._turn_index += 1
                remaining = self.max_turns - self._turn_index
                if self._docs_calls >= 2:
                    feedback_text = (
                        "[tool_result]\nDocs lookup limit (2 calls) reached. Do NOT emit another <cmd>. "
                        "You MUST output your complete `<file path=\"scene.loft\">...</file>` now."
                    )
                    done = remaining <= 0
                    self._done = done
                    if not done:
                        self._messages.append({"role": "user", "content": feedback_text})
                    bd = RewardBreakdown(r_format=0.0, total=0.0, format_source="docs_cmd_limit")
                    return StepOutcome(
                        reward=0.0,
                        breakdown=bd,
                        feedback_text=feedback_text,
                        done=done,
                        turn_index=turn_idx,
                        check_result=None,
                        render_result=None,
                        extracted_files={},
                    )
                self._docs_calls += 1
                cmd_out = run_safe_docs_cmd(cmd, repo_root=self.repo_root, loft_bin=self.loft_bin)
                nudge = (
                    "\nDocs lookup budget reached (2/2). Now output your complete `<file path=\"scene.loft\">...</file>` on your next turn."
                    if self._docs_calls >= 2
                    else "\nNow author your complete `<file path=\"scene.loft\">...</file>` (or run at most 1 more docs lookup if needed)."
                )
                feedback_text = (
                    f"[tool_result]\n$ {cmd}\n{cmd_out}\n"
                    + (nudge if remaining > 0 else "\nTurn budget exhausted before submitting `<file path=\"scene.loft\">`.")
                )
                done = remaining <= 0
                self._done = done
                if not done:
                    self._messages.append({"role": "user", "content": feedback_text})
                bd = RewardBreakdown(r_format=0.05 if not done else 0.0, total=0.05 if not done else 0.0, format_source="docs_cmd")
                return StepOutcome(
                    reward=bd.total,
                    breakdown=bd,
                    feedback_text=feedback_text,
                    done=done,
                    turn_index=turn_idx,
                    check_result=None,
                    render_result=None,
                    extracted_files={},
                )

        primary_path = self._write_workspace_files(files) if files else None
        primary_src = primary_path.read_text(encoding="utf-8") if primary_path else None

        check_res: CheckResult | None = None
        render_res: RenderResult | None = None
        if primary_path is not None:
            wd = self._ensure_workspace()
            check_res = run_loft_check(
                primary_path,
                workdir=wd,
                loft_bin=self.loft_bin,
                timeout_s=self.check_timeout_s,
            )
            if self.enable_render and check_res.passed:
                out_img = wd / f"render_t{turn_idx}.webp"
                render_res = run_loft_render(
                    primary_path,
                    out_img,
                    workdir=wd,
                    task=self.task,
                    visual_judge=self.visual_judge,
                    loft_bin=self.loft_bin,
                )
                if (
                    self.include_render_image
                    and render_res.rendered
                    and render_res.image_path
                ):
                    src_img = Path(render_res.image_path)
                    sibling_jpg = wd / f"render_t{turn_idx}.jpg"
                    converted = convert_render_to_jpeg(src_img, sibling_jpg, max_dim=512)
                    if converted is not None:
                        render_res.jpeg_path = str(converted)

        breakdown = score_step(
            response_text=assistant_text,
            extracted_files=files,
            format_source=fmt_src,
            unsafe_path_rejected=unsafe_rejected,
            primary_loft_src=primary_src,
            seed_src=self._seed_source,
            task=self.task,
            check_res=check_res,
            render_res=render_res,
            turn_index=turn_idx,
            enable_render=self.enable_render,
        )

        self._turn_index += 1
        remaining = self.max_turns - self._turn_index

        craft_cap = 0.20 if breakdown.render_mode_active else 0.30
        high_quality_pass = (
            breakdown.compile_pass
            and not breakdown.anti_cheat_copy
            and breakdown.r_craft >= 0.80 * craft_cap
            and (not breakdown.render_mode_active or breakdown.r_visual >= 0.14)
        )
        done = remaining <= 0 or high_quality_pass
        self._done = done

        feedback_text = self._build_feedback(breakdown, check_res, render_res, 0 if done else remaining)
        if not done:
            self._messages.append(self._build_user_feedback_message(feedback_text, render_res))

        render_image_path = (
            (render_res.jpeg_path or render_res.image_path)
            if (render_res is not None and render_res.rendered)
            else None
        )

        return StepOutcome(
            reward=breakdown.total,
            breakdown=breakdown,
            feedback_text=feedback_text,
            done=done,
            turn_index=turn_idx,
            check_result=check_res,
            render_result=render_res,
            extracted_files=files,
            render_image_path=render_image_path,
        )
