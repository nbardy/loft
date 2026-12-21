#!/usr/bin/env python3
"""Build the Loft v1.0 Stdlib + Corrective Polish SFT dataset (`loft.sft.segment.v2`).

Packs five complementary, high-signal Loft v1.0 sources into compact (<= 48K,
stdlib chunks <= 24K) multi-turn SFT conversations ready for `tools/inkling_sft_train.py`
and `tools/inkling_sft_run.py`:

1. All `.loft` modules and `.wgsl` shaders under `stdlib/`, grouped by domain
   directory with sibling `.loft`/`.wgsl` pairing and zero mid-file splitting.
2. Reverse signature-lookup conversations grounded in live `loft context --section ...`
   (core, geometry, pbr, engines, passes, sculpt, motion, bandlimit, styles) and
   `loft docs` outputs.
3. All `training/seeds/*.loft` paired with `training/seeds/manifest.jsonl`, plus
   up to 15 compact clean hero/smoke `.loft` scenes under `scenes/` verified via
   `loft check`.
4. Core authoring guides (`AGENT_CARD.md`, `stdlib/INDEX.md`,
   `docs/LOFT_QUICKSTART.md`, `docs/LOFT_CONSUMER_CONTEXT.md`, `docs/STUDIES.md`)
   formatted as Loft syntax / architecture / `@World` / `# comments` / Lipschitz Q&A.
5. On-policy negative-contrast and error-recovery harvests (`--include-harvest DIR`),
   auto-ingesting `out/training/retry_harvest_inkling_mini_negatives` (preserving
   its quarantined `Inkling 2 Mini` negative-contrast persona) and
   `out/training/retry_harvest_dimuon_stage_a_final` (preserving `train_loss_mask`
   on failed drafts vs. docs lookups and verified compiling fixes).
"""
from __future__ import annotations

import argparse
from collections import defaultdict
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
from typing import Any

TOOLS_DIR = Path(__file__).resolve().parent
REPO_ROOT_DEFAULT = TOOLS_DIR.parent
if str(TOOLS_DIR) not in sys.path:
    sys.path.insert(0, str(TOOLS_DIR))

from loft_rl_env import (  # noqa: E402
    COMPOSED_NEON_ASTRA_SYSTEM,
    DOCS_TOOL_ADDENDUM,
    parse_loft_check_stdout,
)
import trace_to_sft as tts  # noqa: E402

SCHEMA_VERSION = "loft.sft.segment.v2"
COMPOSED_SOURCE_MODEL = "composed-neon-astra"
COMPOSED_MODEL_LABEL = "top-tier-aaa-polish"
DEFAULT_SPEC_ID = "loft_stdlib_polish_v1"

STDLIB_SYSTEM_PREAMBLE = (
    "Below is the code from the standard library in Loft v1.0 (stdlib/). "
    "It is made to be forked or to be used by scenes and shaders."
)
STDLIB_DIRECT_SYSTEM = f"{STDLIB_SYSTEM_PREAMBLE}\n\n{COMPOSED_NEON_ASTRA_SYSTEM}"

CONTEXT_SECTIONS: tuple[str, ...] = (
    "core",
    "geometry",
    "pbr",
    "engines",
    "passes",
    "sculpt",
    "motion",
    "bandlimit",
    "styles",
)

CORE_GUIDE_SPECS: tuple[tuple[str, str, str], ...] = (
    (
        "AGENT_CARD.md",
        "guide_agent_card",
        (
            "Give me the concise Loft v1.0 authoring cheat sheet from `AGENT_CARD.md`: "
            "core `kind`/`build`/`schedule` rules, `#` comments, `@World` spaces, units, "
            "`stdlib/` starting points by domain, and how to check/serve renders."
        ),
    ),
    (
        "docs/LOFT_QUICKSTART.md",
        "guide_quickstart",
        (
            "Walk through `docs/LOFT_QUICKSTART.md` end-to-end: the six-line material studio, "
            "the One-Shot Hero Recipe with `studio_lookdev`, live tables (`MeshSweeps`, "
            "`MeshSheets`, `VolHairLocks`, `SceneLights`), custom schedules, and `LeafSurface`."
        ),
    ),
    (
        "docs/LOFT_CONSUMER_CONTEXT.md",
        "guide_consumer_context",
        (
            "Summarize the flagship Loft Meta-Engine systems in `docs/LOFT_CONSUMER_CONTEXT.md` "
            "(what to import directly vs. fork): `stdlib/sdf/shape_detail`, 4D Continuum Materials, "
            "100k crowds/clash/ragdolls, unified 3D audio-motion-render, and visual reflection loops."
        ),
    ),
    (
        "docs/STUDIES.md",
        "guide_studies",
        (
            "Explain the visual study methodology in `docs/STUDIES.md`: multi-scale strips, "
            "clay/AOV/sweep comparisons, game-view profiling, and the catalog of proven reusable "
            "`.wgsl` textures and reference scene templates."
        ),
    ),
    (
        "stdlib/INDEX.md",
        "guide_stdlib_index",
        (
            "Provide the complete `stdlib/INDEX.md` reference map: the auto-loaded `core.loft` "
            "prelude, Tier 1 authoring APIs (SDFs, volumes, materials, lighting, physics, audio, "
            "crowds), engines/styles/motion, and the v1.0 Continuum & OpenPBR ecosystem."
        ),
    ),
)

# Priority list of compact, high-signal hero & smoke scenes under `scenes/`.
CURATED_SCENE_CANDIDATES: tuple[str, ...] = (
    "scenes/crab.loft",
    "scenes/crab_live.loft",
    "scenes/queue6_foliage_smoke.loft",
    "scenes/smoke_shape_detail.loft",
    "scenes/smoke_openpbr_sota.loft",
    "scenes/smoke_sota_lobes.loft",
    "scenes/smoke_realtime_aaa.loft",
    "scenes/smoke_cinema_pathtrace.loft",
    "scenes/smoke_dual_tlas_engine.loft",
    "scenes/smoke_moss_study.loft",
    "scenes/smoke_moss_lighting.loft",
    "scenes/smoke_ragdoll.loft",
    "scenes/smoke_audio_arrival.loft",
    "scenes/smoke_mesh_crowd.loft",
    "scenes/smoke_clash_physics.loft",
    "scenes/v09/01_hero_shape.loft",
    "scenes/serenity/main.loft",
    "scenes/finish_study/main.loft",
    "scenes/smoke_pbr_pack.loft",
)

DEFAULT_HARVEST_RELDIRS: tuple[str, ...] = (
    "out/training/retry_harvest_inkling_mini_negatives",
    "out/training/retry_harvest_dimuon_stage_a_final",
)

# Regexes for extracting real signatures and sanitizing leaked wire control tags.
LOFT_PUB_DECL_RE = re.compile(
    r"^\s*(pub\s+(?:fn|lobe|kind|record|schedule|law|const|struct|table)\s+[^\n{;]+)",
    re.M,
)
WGSL_DECL_RE = re.compile(
    r"^\s*((?:fn|struct)\s+[A-Za-z0-9_]+[^\n{;]*)",
    re.M,
)
WIRE_THINK_BLOCK_RE = re.compile(r"<\|content_thinking\|>.*?(?:<\|end_message\|>|$)", re.S)
WIRE_SPECIAL_TOKEN_RE = re.compile(r"<\|[a-z0-9_]+\|>")

DOMAIN_PROMPTS: dict[str, str] = {
    "_root": "auto-loaded prelude & core helpers",
    "audio": "spatial audio, event bus, and bio-acoustic synthesis",
    "botany": "botanical growth, bark/trunk relief, and foliage prototypes",
    "core": "core WGSL kernel fragments used by stock passes",
    "crowd": "100k crowd simulation, melee clash physics, and impostor rendering",
    "cull": "GPU frustum/LOD and Hi-Z culling tables and passes",
    "domains": "domain-specific world surfaces (roads, meadows, terrain)",
    "ecology": "ecological surface moisture, scour, and biomass fields",
    "engines": "render engine schedules (`Realtime`, `studio_lookdev`, path tracing, studies)",
    "field": "live `VolField` sculpting, tricubic curvature, and hair locks",
    "foliage": "procedural branching trees and foliage SDF/BSDF helpers",
    "frames": "rotation-minimizing Bishop frame transport",
    "geometry": "analytic ray intersections, revolves, arches, drapes, and mesh baking",
    "integrators": "direct lighting and ReSTIR integrators",
    "lighting": "GTAO/GI, local shadowed lights, IBL, CSM, lookdev, and atmosphere",
    "materials": "OpenPBR, Continuum Materials, BSDF lobes, foliage, water, and dermis",
    "math": "Monte Carlo sampling and core math helpers",
    "mesh": "Bézier `MeshSweeps` and two-sided `MeshSheets`",
    "migration": "legacy migration/observation helpers",
    "motion": "articulated IK, springs, Lie groups, DCM walkers, Cosserat rods, and skinning",
    "noise": "value/cellular/gradient/domain-warp/curl/ridged procedural noise",
    "physics": "XPBD cloth, hair, fur, ragdoll, and FLIP particle simulation",
    "post": "HDR bloom, AgX/ACES display transforms, and film grain",
    "ref": "upstream Apache/MIT reference BRDF and GTAO shaders",
    "render": "raster, path-tracing, BVH TLAS/BLAS, SVGF, and studio render kernels",
    "sampling": "PMJ02 low-discrepancy sampling sequences",
    "sculpt": "sparse 8^3 brick residual fields and Lipschitz-certified sculpt brushes",
    "sdf": "Lipschitz-bounded SDF primitives, smooth/chamfer CSG, and shape-aware detail",
    "shapes": "stock drawable kinds and outline shapes",
    "sky": "procedural sky dome and atmosphere",
    "styles": "stylized shading callbacks (woodblock, cel, watercolour, backlight)",
    "textures": "footprint-filtered micro-surface texture craft and atlas baking",
}


# ---------------------------------------------------------------------------
# Token estimation & text hygiene helpers
# ---------------------------------------------------------------------------


def estimate_turn_tokens(role: str, content: str) -> int:
    """Estimate Inkling tokens accurately (real H200k tokenizer when available, else conservative)."""
    tok = tts.get_real_tokenizer()
    if tok is not None:
        # +16 covers tml_v0 role header/footer tokens and [tool_result] framing.
        return len(tok.encode_ordinary(content)) + 16
    # Conservative code-heavy fallback (~2.2 chars/token + per-turn template overhead)
    # so chunks built without tml_renderers never overflow when rendered later.
    return (len(content) * 5 // 11) + 64


def estimate_turns_tokens(turns: list[dict[str, Any]]) -> int:
    return sum(estimate_turn_tokens(str(t["role"]), str(t["content"])) for t in turns)


def estimate_trainable_tokens(turns: list[dict[str, Any]]) -> int:
    return sum(
        estimate_turn_tokens(str(t["role"]), str(t["content"]))
        for t in turns
        if int(t.get("mask", 0)) == 1
    )


def sanitize_wire_tokens(text: str) -> str:
    """Strip leaked Inkling control markers (`<|content_thinking|>`, `<|message_model|>`, etc.).

    If stripping `<|content_thinking|>...<|end_message|>` leaves visible output,
    keep only the clean visible output. If a truncated negative turn consisted
    solely of an unclosed thinking ramble, strip just the `<|...|>` wire markers
    so the turn stays non-empty and never triggers `thinking channel rendered`.
    """
    if "<|" not in text:
        return text.strip()
    without_thinking = WIRE_SPECIAL_TOKEN_RE.sub("", WIRE_THINK_BLOCK_RE.sub("", text)).strip()
    if without_thinking:
        return without_thinking
    return WIRE_SPECIAL_TOKEN_RE.sub("", text).strip()


def resolve_loft_binary(repo_root: Path, explicit: str | None = None) -> str | None:
    if explicit:
        p = Path(explicit)
        if p.is_file():
            return str(p)
        found = shutil.which(explicit)
        return found
    for rel in ("target/lab/loft", "target/release/loft", "target/debug/loft"):
        cand = repo_root / rel
        if cand.is_file() and os.access(cand, os.X_OK):
            return str(cand)
    return shutil.which("loft")


def extract_signatures(path: Path, text: str, max_sigs: int = 10) -> list[str]:
    regex = LOFT_PUB_DECL_RE if path.suffix == ".loft" else WGSL_DECL_RE
    sigs: list[str] = []
    seen: set[str] = set()
    for m in regex.finditer(text):
        sig = re.sub(r"\s+", " ", m.group(1)).strip().rstrip("{").strip()
        if sig and sig not in seen:
            seen.add(sig)
            sigs.append(sig)
            if len(sigs) >= max_sigs:
                break
    return sigs


def extract_leading_comment(text: str, suffix: str) -> str:
    prefix = "#" if suffix == ".loft" else "//"
    lines: list[str] = []
    for raw in text.splitlines()[:12]:
        s = raw.strip()
        if not s:
            if lines:
                break
            continue
        if s.startswith(prefix):
            cleaned = s.lstrip(prefix).strip()
            if cleaned and not cleaned.startswith("context "):
                lines.append(cleaned)
        else:
            break
    note = " ".join(lines).strip()
    return note[:260] + ("..." if len(note) > 260 else "")


def loft_module_name(rel_path: str) -> str:
    no_ext = rel_path.removesuffix(".loft")
    return no_ext.replace("/", "::")


def make_turn(role: str, content: str, mask: int) -> dict[str, Any]:
    return {"role": role, "content": content.strip(), "mask": int(mask)}


# ---------------------------------------------------------------------------
# Section 1: All `stdlib/` `.loft` modules + `.wgsl` shaders
# ---------------------------------------------------------------------------


def _pair_domain_files(stdlib_root: Path, files: list[Path]) -> list[list[Path]]:
    """Order files within a domain directory, pairing `<stem>.loft` with `<stem>.wgsl`."""
    # Group by (relative parent dir, stem) while preserving deterministic sorted order.
    by_stem: dict[tuple[str, str], list[Path]] = defaultdict(list)
    for f in sorted(files, key=lambda p: p.relative_to(stdlib_root).as_posix()):
        rel = f.relative_to(stdlib_root)
        by_stem[(rel.parent.as_posix(), f.stem)].append(f)

    groups: list[list[Path]] = []
    for key in sorted(by_stem):
        # Put `.loft` before `.wgsl` within each matching stem pair.
        pair = sorted(by_stem[key], key=lambda p: (0 if p.suffix == ".loft" else 1, p.name))
        groups.append(pair)
    return groups


def _format_stdlib_file_block(repo_root: Path, path: Path) -> str:
    rel = path.relative_to(repo_root).as_posix()
    body = path.read_text(encoding="utf-8", errors="replace").rstrip("\n")
    return f"Filename: {rel}\nCode:\n{body}"


def build_stdlib_segments(
    repo_root: Path,
    max_chunk_tokens: int,
) -> tuple[list[dict[str, Any]], dict[str, Any]]:
    stdlib_root = repo_root / "stdlib"
    loft_files = sorted(stdlib_root.rglob("*.loft"))
    wgsl_files = sorted(stdlib_root.rglob("*.wgsl"))

    by_domain: dict[str, list[Path]] = defaultdict(list)
    for f in loft_files + wgsl_files:
        rel = f.relative_to(stdlib_root)
        domain = rel.parts[0] if len(rel.parts) > 1 else "_root"
        by_domain[domain].append(f)

    sys_turn = make_turn("system", STDLIB_DIRECT_SYSTEM, 0)
    sys_toks = estimate_turn_tokens("system", sys_turn["content"])
    # Reserve small template + user-prompt safety headroom below max_chunk_tokens.
    effective_cap = max(4096, max_chunk_tokens - 384)

    records: list[dict[str, Any]] = []
    packed_files: set[str] = set()
    files_split = 0

    for domain in sorted(by_domain):
        pairs = _pair_domain_files(stdlib_root, by_domain[domain])
        # Build atomic whole-file (or paired .loft+.wgsl) blocks. If a paired stem exceeds
        # chunk budget together, emit each file as its own atomic block; NEVER split a file.
        atomic_blocks: list[tuple[list[Path], str, int]] = []
        for group in pairs:
            combined = "\n\n".join(_format_stdlib_file_block(repo_root, f) for f in group)
            toks = estimate_turn_tokens("assistant", combined)
            if len(group) > 1 and sys_toks + toks > effective_cap:
                for single in group:
                    sb = _format_stdlib_file_block(repo_root, single)
                    atomic_blocks.append(([single], sb, estimate_turn_tokens("assistant", sb)))
            else:
                atomic_blocks.append((group, combined, toks))

        # Pack whole atomic blocks into <= effective_cap chunks for this domain.
        domain_chunks: list[tuple[list[str], list[str]]] = []
        cur_blocks: list[str] = []
        cur_files: list[str] = []
        cur_toks = sys_toks

        for group, block_text, block_toks in atomic_blocks:
            if cur_blocks and cur_toks + block_toks > effective_cap:
                domain_chunks.append((cur_files, cur_blocks))
                cur_blocks = []
                cur_files = []
                cur_toks = sys_toks
            cur_blocks.append(block_text)
            cur_toks += block_toks
            for f in group:
                rel = f.relative_to(repo_root).as_posix()
                cur_files.append(rel)
                packed_files.add(rel)

        if cur_blocks:
            domain_chunks.append((cur_files, cur_blocks))

        n_chunks = len(domain_chunks)
        for chunk_idx, (chunk_files, chunk_blocks) in enumerate(domain_chunks):
            if domain == "_root":
                user_prompt = "Show the Loft v1.0 standard library prelude in stdlib/core.loft."
            elif n_chunks == 1:
                user_prompt = f"Show the Loft v1.0 standard library files in stdlib/{domain}/."
            else:
                user_prompt = (
                    f"Show the Loft v1.0 standard library files in stdlib/{domain}/ "
                    f"(part {chunk_idx + 1}/{n_chunks})."
                )
            assistant_body = "\n\n".join(chunk_blocks)
            turns = [
                dict(sys_turn),
                make_turn("user", user_prompt, 0),
                make_turn("assistant", assistant_body, 1),
            ]
            records.append(
                {
                    "category": "stdlib_reference",
                    "source_file": f"stdlib/{domain}" if domain != "_root" else "stdlib/core.loft",
                    "source_model": COMPOSED_SOURCE_MODEL,
                    "source_study_id": f"stdlib_{domain}_chunk_{chunk_idx:02d}",
                    "segment_index": chunk_idx,
                    "quality_label": f"gold Loft v1.0 stdlib/{domain} raw source ({len(chunk_files)} files)",
                    "model_label": COMPOSED_MODEL_LABEL,
                    "turns": turns,
                    "_included_files": list(chunk_files),
                }
            )

    stats = {
        "loft_files": len(loft_files),
        "wgsl_files": len(wgsl_files),
        "total_files": len(loft_files) + len(wgsl_files),
        "packed_unique_files": len(packed_files),
        "mid_file_splits": files_split,
        "domains": len(by_domain),
        "segments": len(records),
    }
    return records, stats


# ---------------------------------------------------------------------------
# Section 2: Reverse signature-lookup turns (`loft context` & `loft docs`)
# ---------------------------------------------------------------------------


def _run_loft_cmd(loft_bin: str | None, args: list[str], repo_root: Path, timeout_s: float = 15.0) -> str | None:
    if not loft_bin:
        return None
    try:
        proc = subprocess.run(
            [loft_bin, *args],
            cwd=str(repo_root),
            capture_output=True,
            text=True,
            timeout=timeout_s,
        )
        if proc.returncode == 0 and proc.stdout.strip():
            return proc.stdout.strip()
    except (OSError, subprocess.TimeoutExpired):
        return None
    return None


def _summarize_context_output(section: str, raw_out: str) -> str:
    """Build a concise, grounded synthesis quoting real signatures from `loft context`."""
    lines = [ln.rstrip() for ln in raw_out.splitlines() if ln.strip()]
    sig_lines: list[str] = []
    module_headers: list[str] = []
    for ln in lines:
        s = ln.strip()
        if s.startswith(("## ", "### ", "stdlib/", "use stdlib::")):
            if len(module_headers) < 12:
                module_headers.append(s)
        elif re.match(r"^(?:pub\s+)?(?:fn|lobe|kind|record|schedule|law|struct)\s+", s):
            if len(sig_lines) < 18:
                sig_lines.append(s)
        elif "(" in s and "->" in s and len(s) <= 140 and len(sig_lines) < 18:
            sig_lines.append(s)

    parts = [
        f"From `loft context --section {section}`, here are the verified Loft v1.0 signatures and modules to use directly (never guess parameter counts, space annotations, or units):"
    ]
    if module_headers:
        parts.append("**Modules & sections reported:**\n" + "\n".join(f"- `{h}`" for h in module_headers[:10]))
    if sig_lines:
        parts.append("**Verified signatures:**\n```loft\n" + "\n".join(sig_lines[:16]) + "\n```")
    parts.append(
        "When authoring a scene with this section, import only symbols listed above via "
        "`use stdlib::<dir>::<mod>::{...}`, keep comments starting with `#`, annotate world-space "
        "points with `@World`, keep divisors strictly positive, and verify with `loft check`."
    )
    return "\n\n".join(parts)


def build_context_lookup_segments(
    repo_root: Path,
    loft_bin: str | None,
    max_chunk_tokens: int,
) -> tuple[list[dict[str, Any]], dict[str, Any]]:
    records: list[dict[str, Any]] = []
    sections_captured: list[str] = []
    sys_prompt = COMPOSED_NEON_ASTRA_SYSTEM + DOCS_TOOL_ADDENDUM
    sys_turn = make_turn("system", sys_prompt, 0)
    effective_cap = max(4096, max_chunk_tokens - 256)

    # 1. `loft docs` index lookup turn.
    docs_out = _run_loft_cmd(loft_bin, ["docs"], repo_root)
    if docs_out:
        sections_captured.append("docs")
        turns = [
            dict(sys_turn),
            make_turn(
                "user",
                "Before starting a new Loft v1.0 scene, inspect the built-in Loft documentation index "
                "using the read-only lookup tool and explain which guides and context sections cover "
                "rendering, PBR materials, sculpting, and motion.",
                0,
            ),
            make_turn("assistant", "<cmd>loft docs</cmd>", 1),
            make_turn("tool", f"$ loft docs\n{docs_out}", 0),
            make_turn(
                "assistant",
                (
                    "The live `loft docs` output shows the exact built-in topics and context sections:\n\n"
                    "- **Scene & renderer setup**: `loft docs quickstart`, `loft docs engines`, `loft docs consumer`, `loft docs studies`.\n"
                    "- **Materials & optics**: `loft docs bsdf`, `loft docs continuum`, `loft docs micro`, `loft docs bandlimit`.\n"
                    "- **Signature inspection (`loft context --section <sec>`)**: `core`, `geometry`, `pbr`, `engines`, "
                    "`passes`, `sculpt`, `motion`, `bandlimit`, `styles`, and `cull`.\n\n"
                    "Whenever an exact `stdlib::...` signature or schedule binding is uncertain, run "
                    "`<cmd>loft context --section SECTION</cmd>` first before writing `<file path=\"scene.loft\">...</file>`."
                ),
                1,
            ),
        ]
        records.append(
            {
                "category": "context_lookup",
                "source_file": "loft_docs_index",
                "source_model": COMPOSED_SOURCE_MODEL,
                "source_study_id": "loft_context_docs_index",
                "segment_index": 0,
                "quality_label": "gold live loft docs tool-lookup exemplar",
                "model_label": COMPOSED_MODEL_LABEL,
                "turns": turns,
            }
        )

    # 2. All 9 `loft context --section <sec>` reverse signature-lookup conversations.
    for sec in CONTEXT_SECTIONS:
        raw_out = _run_loft_cmd(loft_bin, ["context", "--section", sec], repo_root)
        if not raw_out:
            continue
        sections_captured.append(sec)
        # Keep the full live output whenever it fits inside the chunk budget; only cap if gigantic.
        tool_payload = f"$ loft context --section {sec}\n{raw_out}"
        max_tool_chars = max(8000, (effective_cap - 4000) * 2)
        if len(tool_payload) > max_tool_chars:
            tool_payload = tool_payload[:max_tool_chars] + "\n... [context output truncated]"

        synthesis = _summarize_context_output(sec, raw_out)
        turns = [
            dict(sys_turn),
            make_turn(
                "user",
                f"Look up the live Loft v1.0 `{sec}` stdlib signatures using `loft context --section {sec}` "
                f"and distill the exact public functions, types, and authoring rules for this section.",
                0,
            ),
            make_turn("assistant", f"<cmd>loft context --section {sec}</cmd>", 1),
            make_turn("tool", tool_payload, 0),
            make_turn("assistant", synthesis, 1),
        ]
        records.append(
            {
                "category": "context_lookup",
                "source_file": f"loft_context_{sec}",
                "source_model": COMPOSED_SOURCE_MODEL,
                "source_study_id": f"loft_context_section_{sec}",
                "segment_index": 0,
                "quality_label": f"gold live loft context --section {sec} lookup exemplar",
                "model_label": COMPOSED_MODEL_LABEL,
                "turns": turns,
            }
        )

    return records, {
        "sections_captured": sections_captured,
        "count": len(sections_captured),
        "segments": len(records),
    }


# ---------------------------------------------------------------------------
# Section 3: `training/seeds/*.loft` + `manifest.jsonl` + verified hero scenes
# ---------------------------------------------------------------------------


def build_seeds_and_scenes_segments(
    repo_root: Path,
    loft_bin: str | None,
    max_chunk_tokens: int,
    max_scenes: int = 15,
    skip_loft_check: bool = False,
) -> tuple[list[dict[str, Any]], dict[str, Any]]:
    records: list[dict[str, Any]] = []
    sys_turn = make_turn("system", COMPOSED_NEON_ASTRA_SYSTEM, 0)
    sys_toks = estimate_turn_tokens("system", sys_turn["content"])
    effective_cap = max(4096, max_chunk_tokens - 256)

    # 3a. All 12 `training/seeds/*.loft` + `training/seeds/manifest.jsonl`, grouped by family.
    seeds_dir = repo_root / "training" / "seeds"
    manifest_path = seeds_dir / "manifest.jsonl"
    manifest_by_scene: dict[str, dict[str, Any]] = {}
    if manifest_path.is_file():
        for raw in manifest_path.read_text(encoding="utf-8").splitlines():
            raw = raw.strip()
            if not raw:
                continue
            row = json.loads(raw)
            manifest_by_scene[str(row["scene"])] = row

    seed_files = sorted(seeds_dir.glob("*.loft")) if seeds_dir.is_dir() else []
    by_family: dict[str, list[Path]] = defaultdict(list)
    for sf in seed_files:
        fam = str(manifest_by_scene.get(sf.name, {}).get("family") or "general")
        by_family[fam].append(sf)

    seeds_packed = 0
    for fam in sorted(by_family):
        cur_turns: list[dict[str, Any]] = [dict(sys_turn)]
        cur_toks = sys_toks
        chunk_idx = 0

        for sf in by_family[fam]:
            meta = manifest_by_scene.get(sf.name, {})
            brief = meta.get("brief") or f"Seed Loft v1.0 scene `{sf.name}`."
            baseline = meta.get("baseline") or "Clean self-contained Loft v1.0 baseline."
            improve = meta.get("improve") or "Preserve exact Loft v1.0 syntax and Lipschitz bounds."
            measure = meta.get("measure") or "Verify compilation and visual parity."
            body = sf.read_text(encoding="utf-8", errors="replace").rstrip("\n") + "\n"
            rel = sf.relative_to(repo_root).as_posix()

            u_msg = (
                f"Author the verified Loft v1.0 seed scene `{sf.name}` ({fam} family).\n"
                f"- Brief: {brief}\n"
                f"- Baseline design: {baseline}\n"
                f"- Future upgrade target: {improve}\n"
                f"- Verification metric: {measure}\n\n"
                f"Provide a concise scientific plan and the complete `<file path=\"scene.loft\">...</file>`."
            )
            a_msg = (
                f"Plan: Implement `{sf.name}` as a clean, Lipschitz-bounded Loft v1.0 `{fam}` baseline "
                f"matching the brief ({brief}) with explicit `@World` coordinates, physical units, and `#` comments. "
                f"This baseline directly sets up the target upgrade ({improve}) and benchmark ({measure}).\n\n"
                f'<file path="{rel}">\n{body}</file>'
            )
            ut = make_turn("user", u_msg, 0)
            at = make_turn("assistant", a_msg, 1)
            pair_toks = estimate_turn_tokens("user", ut["content"]) + estimate_turn_tokens("assistant", at["content"])
            if len(cur_turns) > 1 and cur_toks + pair_toks > effective_cap:
                records.append(
                    {
                        "category": "seeds_and_scenes",
                        "source_file": "training/seeds/manifest.jsonl",
                        "source_model": COMPOSED_SOURCE_MODEL,
                        "source_study_id": f"loft_seeds_{fam}_{chunk_idx:02d}",
                        "segment_index": chunk_idx,
                        "quality_label": f"gold Loft v1.0 {fam} seed scenes",
                        "model_label": COMPOSED_MODEL_LABEL,
                        "turns": cur_turns,
                    }
                )
                chunk_idx += 1
                cur_turns = [dict(sys_turn)]
                cur_toks = sys_toks
            cur_turns.append(ut)
            cur_turns.append(at)
            cur_toks += pair_toks
            seeds_packed += 1

        if len(cur_turns) > 1:
            records.append(
                {
                    "category": "seeds_and_scenes",
                    "source_file": "training/seeds/manifest.jsonl",
                    "source_model": COMPOSED_SOURCE_MODEL,
                    "source_study_id": f"loft_seeds_{fam}_{chunk_idx:02d}",
                    "segment_index": chunk_idx,
                    "quality_label": f"gold Loft v1.0 {fam} seed scenes",
                    "model_label": COMPOSED_MODEL_LABEL,
                    "turns": cur_turns,
                }
            )

    # Also include `training/seeds/manifest.jsonl` itself as an index reference turn if present.
    if manifest_path.is_file():
        m_body = manifest_path.read_text(encoding="utf-8", errors="replace").rstrip("\n") + "\n"
        records.append(
            {
                "category": "seeds_and_scenes",
                "source_file": "training/seeds/manifest.jsonl",
                "source_model": COMPOSED_SOURCE_MODEL,
                "source_study_id": "loft_seeds_manifest_reference",
                "segment_index": 0,
                "quality_label": "gold Loft v1.0 seed manifest benchmark specification",
                "model_label": COMPOSED_MODEL_LABEL,
                "turns": [
                    dict(sys_turn),
                    make_turn(
                        "user",
                        "Show the complete `training/seeds/manifest.jsonl` benchmark specification covering "
                        "all 12 Loft v1.0 rendering, motion, and simulation upgrade tasks.",
                        0,
                    ),
                    make_turn(
                        "assistant",
                        "Each row in `training/seeds/manifest.jsonl` specifies the baseline `.loft` scene, "
                        "domain family, visual brief, architectural upgrade goal, and quantitative verification metric:\n\n"
                        f'<file path="training/seeds/manifest.jsonl">\n{m_body}</file>',
                        1,
                    ),
                ],
            }
        )

    # 3b. Up to `max_scenes` compact clean verified `.loft` scenes under `scenes/`.
    verified_scenes: list[tuple[Path, str]] = []
    for rel_s in CURATED_SCENE_CANDIDATES:
        if len(verified_scenes) >= max_scenes:
            break
        sp = repo_root / rel_s
        if not sp.is_file() or sp.stat().st_size > 24_000:
            continue
        check_note = "verified syntax"
        if not skip_loft_check and loft_bin:
            try:
                proc = subprocess.run(
                    [loft_bin, "check", str(sp)],
                    cwd=str(repo_root),
                    capture_output=True,
                    text=True,
                    timeout=10.0,
                )
                if proc.returncode != 0:
                    continue
                kinds, mods, passes, max_l, _ = parse_loft_check_stdout(proc.stdout)
                l_str = f", max derived L={max_l:.3f}" if max_l is not None else ""
                p_str = f", passes=[{', '.join(passes[:6])}]" if passes else ""
                check_note = f"`loft check` passed (kinds={len(kinds)}, modules={mods}{l_str}{p_str})"
            except (OSError, subprocess.TimeoutExpired):
                continue
        verified_scenes.append((sp, check_note))

    scene_turns: list[dict[str, Any]] = [dict(sys_turn)]
    scene_toks = sys_toks
    scene_chunk = 0
    for sp, check_note in verified_scenes:
        rel = sp.relative_to(repo_root).as_posix()
        body = sp.read_text(encoding="utf-8", errors="replace").rstrip("\n") + "\n"
        comment = extract_leading_comment(body, ".loft")
        brief_line = comment or f"Verified Loft v1.0 hero/smoke scene `{rel}`."
        ut = make_turn(
            "user",
            f"Write the verified Loft v1.0 scene `{rel}`.\n"
            f"Goal: {brief_line}\n"
            f"Include a concise scientific plan and the complete `<file path=\"{rel}\">...</file>`.",
            0,
        )
        at = make_turn(
            "assistant",
            f"Plan: Author `{rel}` using verified `stdlib::` imports, explicit spaces/units, and `#` comments "
            f"({check_note}).\n\n"
            f'<file path="{rel}">\n{body}</file>',
            1,
        )
        ptoks = estimate_turn_tokens("user", ut["content"]) + estimate_turn_tokens("assistant", at["content"])
        if len(scene_turns) > 1 and scene_toks + ptoks > effective_cap:
            records.append(
                {
                    "category": "seeds_and_scenes",
                    "source_file": "scenes/",
                    "source_model": COMPOSED_SOURCE_MODEL,
                    "source_study_id": f"loft_verified_scenes_{scene_chunk:02d}",
                    "segment_index": scene_chunk,
                    "quality_label": "gold verified Loft v1.0 hero & smoke scenes",
                    "model_label": COMPOSED_MODEL_LABEL,
                    "turns": scene_turns,
                }
            )
            scene_chunk += 1
            scene_turns = [dict(sys_turn)]
            scene_toks = sys_toks
        scene_turns.append(ut)
        scene_turns.append(at)
        scene_toks += ptoks

    if len(scene_turns) > 1:
        records.append(
            {
                "category": "seeds_and_scenes",
                "source_file": "scenes/",
                "source_model": COMPOSED_SOURCE_MODEL,
                "source_study_id": f"loft_verified_scenes_{scene_chunk:02d}",
                "segment_index": scene_chunk,
                "quality_label": "gold verified Loft v1.0 hero & smoke scenes",
                "model_label": COMPOSED_MODEL_LABEL,
                "turns": scene_turns,
            }
        )

    return records, {
        "seeds_packed": seeds_packed,
        "manifest_included": manifest_path.is_file(),
        "verified_scenes": [sp.relative_to(repo_root).as_posix() for sp, _ in verified_scenes],
        "verified_scene_count": len(verified_scenes),
        "segments": len(records),
    }


# ---------------------------------------------------------------------------
# Section 4: Core Authoring Guides (syntax / architecture / @World / Lipschitz)
# ---------------------------------------------------------------------------


def build_guide_segments(
    repo_root: Path,
    max_chunk_tokens: int,
) -> tuple[list[dict[str, Any]], dict[str, Any]]:
    records: list[dict[str, Any]] = []
    guides_included: list[str] = []
    sys_turn = make_turn("system", COMPOSED_NEON_ASTRA_SYSTEM, 0)
    effective_cap = max(4096, max_chunk_tokens - 256)

    # First: a focused Loft v1.0 syntax & compiler-pitfalls Q&A anchored in real E001/E211/E405 rules.
    syntax_turns = [
        dict(sys_turn),
        make_turn(
            "user",
            "What are the non-negotiable Loft v1.0 syntax, space, unit, and Lipschitz rules that "
            "prevent common `loft check` failures (`E001`, `E003`, `E011`, `E211`, `E405`)?",
            0,
        ),
        make_turn(
            "assistant",
            (
                "Follow these verified Loft v1.0 compiler contracts on every scene:\n\n"
                "1. **Comments (`E001`)**: Use `#` ONLY for comments in `.loft` files. Never write `//` or `/* ... */`.\n"
                "2. **Explicit spaces & units**: Keep traced points in `@World` (`p - [0, 0.5, 0]@World`) and "
                "give physical units on camera/law/bounded parameters (`m`, `s`, `deg`). Use `time / 1s` or `dt / 1s` "
                "when converting time to dimensionless floats.\n"
                "3. **Kind queries (`E405`)**: Valid `kind` body clauses are `shape`, `trace`, `material`, `visible`, "
                "`surface`, and `bound` — never invent ad-hoc clauses inside a `kind` block.\n"
                "4. **Law write sets (`E001`)**: Always wrap mutated fields in braces: "
                "`law step(h: Hero, dt: s) writes h.{lift, phase} { ... }` and invoke via `schedule Main { run_laws(step) }`.\n"
                "5. **Positive divisors (`E211`)**: Never divide by an unbounded row column or variable that could reach 0 "
                "(e.g. `0.30 / squash` fails E211 unless `squash` has a strictly positive range bound or is clamped via "
                "`max(squash, 0.25)`).\n"
                "6. **Verified stdlib imports & arities (`E011`, `E003`)**: Never invent modules like `stdlib::anim`; "
                "motion helpers live in `stdlib::motion::{solve,springs,mood,act,body,gait,legs,lie,dcm,cosserat,skin,pipeline}`. "
                "Match exact signatures such as `capsule(p, a, b, r)` (4 args), `box_sdf(p, half_extents)` (2 args), "
                "`sphere(p, r)` (2 args).\n"
                "7. **Lipschitz certification (`derived L <= 4.0`)**: Avoid steep domain warps or large coordinate scales "
                "inside `trace(p)`. Prefer exact/smooth primitives (`smin`, `smax`, `ssub`, `chamfer_union`) and bounded "
                "relief helpers from `stdlib::sdf::shape_detail`."
            ),
            1,
        ),
    ]
    records.append(
        {
            "category": "authoring_guides",
            "source_file": "AGENT_CARD.md",
            "source_model": COMPOSED_SOURCE_MODEL,
            "source_study_id": "guide_syntax_and_compiler_rules",
            "segment_index": 0,
            "quality_label": "gold Loft v1.0 syntax & compiler error prevention Q&A",
            "model_label": COMPOSED_MODEL_LABEL,
            "turns": syntax_turns,
        }
    )

    # Core markdown guides as clean Q&A exemplars (kept whole, <= max_chunk_tokens).
    for rel_path, study_id, question in CORE_GUIDE_SPECS:
        gp = repo_root / rel_path
        if not gp.is_file():
            continue
        guides_included.append(rel_path)
        body = gp.read_text(encoding="utf-8", errors="replace").rstrip("\n") + "\n"
        answer = (
            f"Here is the authoritative Loft v1.0 reference from `{rel_path}`:\n\n"
            f'<file path="{rel_path}">\n{body}</file>'
        )
        turns = [
            dict(sys_turn),
            make_turn("user", question, 0),
            make_turn("assistant", answer, 1),
        ]
        # Every guide is <= 36 KB (~13K tokens), well below 24K. Guard just in case.
        if estimate_turns_tokens(turns) <= effective_cap:
            records.append(
                {
                    "category": "authoring_guides",
                    "source_file": rel_path,
                    "source_model": COMPOSED_SOURCE_MODEL,
                    "source_study_id": study_id,
                    "segment_index": 0,
                    "quality_label": f"gold Loft v1.0 authoring guide ({rel_path})",
                    "model_label": COMPOSED_MODEL_LABEL,
                    "turns": turns,
                }
            )

    return records, {
        "guides_included": guides_included,
        "count": len(guides_included),
        "segments": len(records),
    }


# ---------------------------------------------------------------------------
# Section 5: On-policy Negative-Contrast & Error-Recovery Harvests
# ---------------------------------------------------------------------------


def _format_harvest_quality_label(raw_ql: Any, source_model: str) -> str:
    if isinstance(raw_ql, str) and raw_ql.strip():
        return raw_ql.strip()
    if isinstance(raw_ql, dict):
        tier = str(raw_ql.get("final_tier") or "harvest")
        parts = [tier]
        if raw_ql.get("compiled_turn") is not None:
            parts.append(f"compiled_turn={raw_ql['compiled_turn']}")
        if raw_ql.get("turns_used") is not None:
            parts.append(f"turns={raw_ql['turns_used']}")
        if raw_ql.get("docs_calls"):
            parts.append(f"docs_calls={raw_ql['docs_calls']}")
        if raw_ql.get("max_L") is not None:
            parts.append(f"max_L={raw_ql['max_L']}")
        return " ".join(parts)
    if "negative-contrast" in source_model.lower():
        return "negative_contrast_quarantined_persona"
    return "on_policy_corrective_recovery"


def _resolve_harvest_jsonl(harvest_path: Path) -> Path | None:
    if harvest_path.is_file():
        return harvest_path
    cand = harvest_path / "sft_corrective.jsonl"
    if cand.is_file():
        return cand
    return None


def build_harvest_segments(
    harvest_dirs: list[Path],
    repo_root: Path,
    max_segment_tokens: int,
) -> tuple[list[dict[str, Any]], dict[str, Any]]:
    records: list[dict[str, Any]] = []
    ingested_files: list[str] = []
    rows_read = 0
    rows_kept = 0
    rows_skipped_no_trainable = 0
    by_harvest_model: dict[str, int] = defaultdict(int)
    seen_paths: set[Path] = set()

    for raw_dir in harvest_dirs:
        resolved = _resolve_harvest_jsonl(raw_dir)
        if resolved is None:
            continue
        canon = resolved.resolve()
        if canon in seen_paths:
            continue
        seen_paths.add(canon)
        try:
            rel_str = resolved.resolve().relative_to(repo_root.resolve()).as_posix()
        except ValueError:
            rel_str = str(resolved)
        ingested_files.append(rel_str)

        harvest_tag = resolved.parent.name
        for row_idx, raw_line in enumerate(resolved.read_text(encoding="utf-8", errors="replace").splitlines()):
            raw_line = raw_line.strip()
            if not raw_line:
                continue
            rows_read += 1
            row = json.loads(raw_line)
            if row.get("training_eligible") is False:
                rows_skipped_no_trainable += 1
                continue

            messages = row.get("messages") or []
            if not isinstance(messages, list) or not messages:
                rows_skipped_no_trainable += 1
                continue

            source_model = str(row.get("source_model") or "unknown")
            turns: list[dict[str, Any]] = []
            for m in messages:
                if not isinstance(m, dict):
                    continue
                role = str(m.get("role") or "").strip()
                content = sanitize_wire_tokens(str(m.get("content") or ""))
                if not content:
                    continue
                if role == "system":
                    turns.append(make_turn("system", content, 0))
                elif role in ("user", "tool"):
                    turns.append(make_turn(role, content, 0))
                elif role in ("assistant", "assistant_tool_call"):
                    # Strictly preserve explicit `train_loss_mask` (False -> 0, True -> 1).
                    if "train_loss_mask" in m and m["train_loss_mask"] is not None:
                        mask = 1 if bool(m["train_loss_mask"]) else 0
                    elif "mask" in m and m["mask"] is not None:
                        mask = 1 if bool(m["mask"]) else 0
                    else:
                        mask = 1
                    turns.append(make_turn(role, content, mask))

            # Trim any trailing non-assistant turns so every row ends on a supervised assistant turn.
            while turns and turns[-1]["role"] not in ("assistant", "assistant_tool_call"):
                turns.pop()

            if not any(t["role"] in ("assistant", "assistant_tool_call") and t["mask"] == 1 for t in turns):
                rows_skipped_no_trainable += 1
                continue

            # Ensure segment fits cleanly under `max_segment_tokens` (<= 64K) by pruning
            # oldest masked (mask=0) intermediate draft turns only if ever over budget.
            cap = max(4096, max_segment_tokens - 256)
            while estimate_turns_tokens(turns) > cap and len(turns) > 3:
                # Find the earliest non-system, non-first-user turn with mask=0 to prune.
                drop_idx = next(
                    (i for i in range(2, len(turns) - 1) if turns[i]["mask"] == 0),
                    None,
                )
                if drop_idx is None:
                    break
                turns.pop(drop_idx)

            row_id = str(row.get("id") or f"row_{row_idx}")
            q_label = _format_harvest_quality_label(row.get("quality_label"), source_model)
            model_label = (
                "negative-contrast-quarantined"
                if "negative-contrast" in source_model.lower()
                else "on-policy-corrective-recovery"
            )
            records.append(
                {
                    "category": "harvest_corrective",
                    "source_file": rel_str,
                    "source_model": source_model,
                    "source_study_id": f"harvest_{harvest_tag}_{row_id}",
                    "segment_index": 0,
                    "quality_label": q_label,
                    "model_label": model_label,
                    "turns": turns,
                }
            )
            rows_kept += 1
            by_harvest_model[source_model] += 1

    return records, {
        "harvest_files": ingested_files,
        "rows_read": rows_read,
        "rows_kept": rows_kept,
        "rows_skipped_no_trainable": rows_skipped_no_trainable,
        "by_source_model": dict(by_harvest_model),
        "segments": len(records),
    }


# ---------------------------------------------------------------------------
# Assembly & CLI
# ---------------------------------------------------------------------------


def build_dataset(
    *,
    repo_root: Path,
    out_dir: Path,
    loft_bin: str | None = None,
    max_chunk_tokens: int = 20_000,
    max_segment_tokens: int = 48_000,
    max_scenes: int = 15,
    include_harvests: list[Path] | None = None,
    use_default_harvests: bool = True,
    skip_loft_check: bool = False,
) -> dict[str, Any]:
    if max_chunk_tokens > 24_000:
        raise ValueError(f"max_chunk_tokens must be <= 24000, got {max_chunk_tokens}")
    if max_segment_tokens > 65_536:
        raise ValueError(f"max_segment_tokens must be <= 65536, got {max_segment_tokens}")

    resolved_loft = None if skip_loft_check else resolve_loft_binary(repo_root, loft_bin)
    # Still allow `loft context` / `loft docs` if explicit loft_bin was passed or auto-detected,
    # unless skip_loft_check is True and no explicit binary was requested.
    context_loft = resolve_loft_binary(repo_root, loft_bin) if (loft_bin or not skip_loft_check) else None

    stdlib_recs, stdlib_stats = build_stdlib_segments(repo_root, max_chunk_tokens=max_chunk_tokens)
    ctx_recs, ctx_stats = build_context_lookup_segments(repo_root, context_loft, max_chunk_tokens=max_chunk_tokens)
    seed_recs, seed_stats = build_seeds_and_scenes_segments(
        repo_root,
        resolved_loft,
        max_chunk_tokens=max_chunk_tokens,
        max_scenes=max_scenes,
        skip_loft_check=skip_loft_check,
    )
    guide_recs, guide_stats = build_guide_segments(repo_root, max_chunk_tokens=max_chunk_tokens)

    harvest_paths: list[Path] = []
    if use_default_harvests:
        for rel in DEFAULT_HARVEST_RELDIRS:
            p = repo_root / rel
            if _resolve_harvest_jsonl(p) is not None:
                harvest_paths.append(p)
    for hp in include_harvests or []:
        harvest_paths.append(hp if hp.is_absolute() else (repo_root / hp))

    harvest_recs, harvest_stats = build_harvest_segments(
        harvest_paths, repo_root=repo_root, max_segment_tokens=max_segment_tokens
    )

    all_raw = stdlib_recs + ctx_recs + seed_recs + guide_recs + harvest_recs

    out_dir.mkdir(parents=True, exist_ok=True)
    seg_path = out_dir / "segments.jsonl"
    seen_hashes: set[str] = set()
    by_category: dict[str, dict[str, int]] = {}
    by_model: dict[str, dict[str, int]] = {}
    total_est = 0
    total_trainable = 0
    max_est_seen = 0
    duplicates_dropped = 0
    written = 0

    with seg_path.open("w", encoding="utf-8") as fh:
        for raw in all_raw:
            turns = raw["turns"]
            clean_turns = [
                {"role": str(t["role"]), "content": str(t["content"]), "mask": int(t["mask"])}
                for t in turns
                if str(t.get("content", "")).strip()
            ]
            if not any(t["role"] in ("assistant", "assistant_tool_call") and t["mask"] == 1 for t in clean_turns):
                continue

            dedup_key = hashlib.sha256(
                json.dumps([(t["role"], t["content"], t["mask"]) for t in clean_turns]).encode("utf-8")
            ).hexdigest()
            if dedup_key in seen_hashes:
                duplicates_dropped += 1
                continue
            seen_hashes.add(dedup_key)

            est = estimate_turns_tokens(clean_turns)
            tr_est = estimate_trainable_tokens(clean_turns)
            if est > max_segment_tokens:
                raise ValueError(
                    f"Segment {raw['source_study_id']} estimated {est} tokens > cap {max_segment_tokens}"
                )

            rec: dict[str, Any] = {
                "schema_version": SCHEMA_VERSION,
                "global_index": written,
                "source_file": raw["source_file"],
                "source_format": "loft-stdlib-polish",
                "source_model": raw["source_model"],
                "source_spec_id": DEFAULT_SPEC_ID,
                "source_study_id": raw["source_study_id"],
                "segment_index": int(raw.get("segment_index", 0)),
                "est_tokens": est,
                "trainable_est_tokens": tr_est,
                "quality_label": raw["quality_label"],
                "model_label": raw["model_label"],
                "turns": clean_turns,
            }
            fh.write(json.dumps(rec, ensure_ascii=False) + "\n")
            written += 1
            total_est += est
            total_trainable += tr_est
            max_est_seen = max(max_est_seen, est)

            cat = str(raw["category"])
            cagg = by_category.setdefault(cat, {"segments": 0, "est_tokens": 0, "trainable_est_tokens": 0})
            cagg["segments"] += 1
            cagg["est_tokens"] += est
            cagg["trainable_est_tokens"] += tr_est

            smodel = str(raw["source_model"])
            magg = by_model.setdefault(smodel, {"segments": 0, "est_tokens": 0, "trainable_est_tokens": 0})
            magg["segments"] += 1
            magg["est_tokens"] += est
            magg["trainable_est_tokens"] += tr_est

    report: dict[str, Any] = {
        "schema_version": SCHEMA_VERSION,
        "tokenizer": "H200kBaseChatTokenizer" if tts.get_real_tokenizer() is not None else "char_estimate",
        "segments": written,
        "duplicates_dropped": duplicates_dropped,
        "est_tokens": total_est,
        "trainable_est_tokens": total_trainable,
        "max_est_tokens": max_est_seen,
        "max_chunk_tokens": max_chunk_tokens,
        "max_segment_tokens": max_segment_tokens,
        "stdlib": stdlib_stats,
        "context_lookups": ctx_stats,
        "seeds_and_scenes": seed_stats,
        "authoring_guides": guide_stats,
        "harvests": harvest_stats,
        "by_category": by_category,
        "by_model": by_model,
    }
    (out_dir / "report.json").write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
    return report


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--repo-root", type=Path, default=REPO_ROOT_DEFAULT)
    ap.add_argument("--out-dir", type=Path, required=True)
    ap.add_argument("--loft-bin", default=None, help="Path to loft binary (auto-detected if omitted)")
    ap.add_argument("--max-chunk-tokens", type=int, default=20_000, help="Target max tokens per stdlib/guide chunk (<= 24000)")
    ap.add_argument("--max-segment-tokens", type=int, default=48_000, help="Hard max tokens per segment (<= 65536)")
    ap.add_argument("--max-scenes", type=int, default=15, help="Max verified hero/smoke scenes from scenes/")
    ap.add_argument(
        "--include-harvest",
        action="append",
        type=Path,
        default=[],
        help="Repeatable path to a retry-harvest directory (or sft_corrective.jsonl file) to ingest",
    )
    ap.add_argument(
        "--no-default-harvests",
        action="store_true",
        help="Do not auto-ingest out/training/retry_harvest_* directories",
    )
    ap.add_argument(
        "--skip-loft-check",
        action="store_true",
        help="Skip invoking `loft check` / `loft context` (useful for hermetic unit tests)",
    )
    args = ap.parse_args(argv)

    report = build_dataset(
        repo_root=args.repo_root.resolve(),
        out_dir=args.out_dir,
        loft_bin=args.loft_bin,
        max_chunk_tokens=args.max_chunk_tokens,
        max_segment_tokens=args.max_segment_tokens,
        max_scenes=args.max_scenes,
        include_harvests=list(args.include_harvest),
        use_default_harvests=not args.no_default_harvests,
        skip_loft_check=args.skip_loft_check,
    )
    print(json.dumps(report, indent=2))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
