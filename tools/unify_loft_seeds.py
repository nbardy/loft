#!/usr/bin/env python3
"""Unify multiple Loft v1.0 seed-generation directories and prompt catalogs into one self-contained dataset.

Merges:
  1. Prompt catalogs (default: `creative/training/loft_reward_v2/environments.jsonl` +
     `training/seeds/environments_v2_extra150.jsonl`) into `training/seeds/environments_v3_250.jsonl`
     preserving the canonical 20 held-out `eval` splits on `loft_0001..0100` and `train` on `loft_0101..0250`.
  2. Verified passing seed folders from `--sources` (default: `out/seeds_v1`, `out/seeds_v1_codex_sol`,
     `out/seeds_v2_helium`) into `out/seeds_v1_unified/`:
       - Priority rule: prefer a verified passing source that already has a valid 512x512 `frame_512.png`;
         break ties by first source listed in `--sources`.
       - Copies only authored `.loft`/`.wgsl` files, `seed_meta.json`, and `frame_512.png` (if present),
         recreates a clean `stdlib` symlink to `<loft_root>/stdlib`, and never copies `target/`.
       - Copies the merged prompt JSONL into `out/seeds_v1_unified/` for self-contained upload.
       - Exports `seeds.jsonl` and `manifest.json` matching the exact `loft-seeds-v1` schema.
  3. Optional `--render-missing --jobs N` (default OFF) renders any missing `frame_512.png` frames via
     `agent-build --gpu-burst` (when present) + `loft render scene.loft --out frame_512.png --size 512x512`.
"""
from __future__ import annotations

import argparse
from concurrent.futures import ThreadPoolExecutor, as_completed
from dataclasses import dataclass
import json
from pathlib import Path
import shutil
import sys
import threading
from typing import Any, Callable, Sequence

TOOLS_DIR = Path(__file__).resolve().parent
if str(TOOLS_DIR) not in sys.path:
    sys.path.insert(0, str(TOOLS_DIR))

import fanout_loft_v1_seeds as fanout


DEFAULT_PROMPTS_V2 = Path.home() / "git/creative/training/loft_reward_v2/environments.jsonl"
DEFAULT_PROMPTS_EXTRA_REL = Path("training/seeds/environments_v2_extra150.jsonl")
DEFAULT_OUT_PROMPTS_REL = Path("training/seeds/environments_v3_250.jsonl")
DEFAULT_SOURCES_REL = (
    Path("out/seeds_v1"),
    Path("out/seeds_v1_codex_sol"),
    Path("out/seeds_v2_helium"),
)
DEFAULT_OUT_DIR_REL = Path("out/seeds_v1_unified")
DEFAULT_RENDER_JOBS = 2

REQUIRED_SEED_ROW_KEYS = (
    "id",
    "environment",
    "split",
    "folder",
    "entry",
    "files",
    "siblings",
    "code",
    "sha256",
    "bundle_sha256",
    "derived_L",
    "derive_s",
    "check_ms",
    "scores",
    "frames",
    "frame_512",
    "provenance",
)


@dataclass(frozen=True)
class SeedCandidate:
    env_id: str
    source_index: int
    source_dir: Path
    seed_dir: Path
    meta: dict[str, Any]
    frame_512: dict[str, Any] | None

    @property
    def selection_rank(self) -> tuple[int, int]:
        # Prefer seeds that already have a valid 512x512 frame; break ties by source priority order.
        return (0 if self.frame_512 is not None else 1, self.source_index)


# --- Frame Inspection --------------------------------------------------------


def inspect_frame_512(seed_dir: Path) -> dict[str, Any] | None:
    """Return verified `frame_512` metadata if `<seed_dir>/frame_512.png` is a valid 512x512 PNG."""
    frame_path = seed_dir / "frame_512.png"
    if not frame_path.is_file() or frame_path.is_symlink():
        return None
    try:
        dims = fanout.read_png_dimensions(frame_path)
    except (OSError, ValueError):
        return None
    if dims != fanout.MANDATORY_FRAME_SIZE:
        return None
    return {
        "path": f"{seed_dir.name}/frame_512.png",
        "seconds": 0.0,
        "sha256": fanout.sha256_file(frame_path),
        "size": [dims[0], dims[1]],
    }


def _frames_list_from_frame_512(frame_512: dict[str, Any] | None) -> list[dict[str, Any]]:
    if not frame_512:
        return []
    return [
        {
            "path": frame_512["path"],
            "seconds": float(frame_512.get("seconds", 0.0)),
            "sha256": frame_512["sha256"],
        }
    ]


# --- Prompt Merging ----------------------------------------------------------


def merge_prompt_files(
    prompt_paths: Sequence[Path],
    out_prompts_path: Path,
    *,
    eval_ids: frozenset[str] = fanout.CANONICAL_EVAL_IDS,
    default_split: str = "train",
) -> list[dict[str, Any]]:
    """Merge multiple `environments*.jsonl` files into one deduplicated, split-tagged JSONL."""
    if not prompt_paths:
        raise ValueError("At least one prompt JSONL path is required")

    merged_rows: list[dict[str, Any]] = []
    seen_ids: dict[str, Path] = {}

    for raw_path in prompt_paths:
        src = raw_path.expanduser().resolve()
        # Validate schema and resolve canonical split using the shared loader.
        specs = fanout.load_prompts(
            src,
            default_split=default_split,
            eval_ids=eval_ids,
            use_canonical_eval_splits=True,
        )
        spec_by_id = {s.id: s for s in specs}

        for lineno, raw_line in enumerate(src.read_text(encoding="utf-8").splitlines(), 1):
            stripped = raw_line.strip()
            if not stripped:
                continue
            row = json.loads(stripped)
            env_id = row["id"]
            if env_id in seen_ids:
                raise ValueError(
                    f"Duplicate environment id {env_id!r} in {src}:{lineno} "
                    f"(already defined in {seen_ids[env_id]})"
                )
            seen_ids[env_id] = src
            out_row = dict(row)
            out_row["split"] = spec_by_id[env_id].split
            merged_rows.append(out_row)

    merged_rows.sort(key=lambda r: r["id"])
    out_resolved = out_prompts_path.expanduser().resolve()
    out_resolved.parent.mkdir(parents=True, exist_ok=True)
    text = "".join(json.dumps(r, ensure_ascii=False) + "\n" for r in merged_rows)
    out_resolved.write_text(text, encoding="utf-8")
    return merged_rows


# --- Seed Discovery & Priority Selection -------------------------------------


def discover_winning_candidates(
    sources: Sequence[Path],
    loft_root: Path,
    *,
    max_lipschitz: float = fanout.DEFAULT_MAX_LIPSCHITZ,
) -> tuple[dict[str, SeedCandidate], dict[str, int]]:
    """Scan `--sources` and select the winning verified passing seed for each environment ID."""
    winners: dict[str, SeedCandidate] = {}
    scanned_invalid = 0
    total_passing_candidates = 0

    for source_index, raw_source in enumerate(sources):
        source_dir = raw_source.expanduser().resolve()
        if not source_dir.is_dir():
            raise FileNotFoundError(f"Seed source directory not found: {source_dir}")
        for child in sorted(source_dir.iterdir(), key=lambda p: p.name):
            if not child.is_dir() or child.is_symlink():
                continue
            meta_path = child / "seed_meta.json"
            if not meta_path.is_file():
                continue
            meta = fanout.is_verified_passing_seed(
                child,
                source_dir,
                loft_root,
                max_lipschitz=max_lipschitz,
                require_render=False,
            )
            if meta is None:
                scanned_invalid += 1
                continue

            total_passing_candidates += 1
            env_id = str(meta.get("environment") or child.name)
            frame_512 = inspect_frame_512(child)
            candidate = SeedCandidate(
                env_id=env_id,
                source_index=source_index,
                source_dir=source_dir,
                seed_dir=child,
                meta=meta,
                frame_512=frame_512,
            )
            prev = winners.get(env_id)
            if prev is None or candidate.selection_rank < prev.selection_rank:
                winners[env_id] = candidate

    stats = {
        "total_passing_candidates": total_passing_candidates,
        "skipped_invalid_or_failed": scanned_invalid,
    }
    return winners, stats


# --- Materialization ---------------------------------------------------------


def _read_existing_bundle_sha(dest_dir: Path) -> str | None:
    meta_path = dest_dir / "seed_meta.json"
    if not meta_path.is_file():
        return None
    try:
        meta = json.loads(meta_path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError):
        return None
    val = meta.get("bundle_sha256")
    return val if isinstance(val, str) and val else None


def materialize_seed_folder(
    candidate: SeedCandidate,
    out_dir: Path,
    loft_root: Path,
    *,
    prompt_row: dict[str, Any] | None = None,
    preserve_existing_frame: bool = True,
) -> dict[str, Any]:
    """Copy a winning seed folder into `<out_dir>/<env_id>/` with clean `stdlib` symlink."""
    out_resolved = out_dir.expanduser().resolve()
    dest_dir = fanout.stage_seed_folder(out_resolved, candidate.env_id, loft_root)

    prev_bundle_sha = _read_existing_bundle_sha(dest_dir)
    files, errors = fanout.collect_seed_files(candidate.seed_dir, loft_root)
    if errors:
        raise ValueError(f"Winning seed {candidate.seed_dir} failed file validation: {errors}")

    # Remove stale authored files left over from any previous source swap.
    for existing in list(dest_dir.iterdir()):
        if existing.name in fanout.IGNORED_FOLDER_NAMES:
            continue
        if existing.is_symlink():
            existing.unlink()
        elif existing.is_file() and existing.suffix in (".loft", ".wgsl") and existing.name not in files:
            existing.unlink()

    for name in sorted(files):
        shutil.copy2(candidate.seed_dir / name, dest_dir / name)

    # Sync or preserve valid 512x512 frame.
    dest_frame = dest_dir / "frame_512.png"
    frame_512: dict[str, Any] | None = None
    if candidate.frame_512 is not None:
        src_frame = candidate.seed_dir / "frame_512.png"
        shutil.copy2(src_frame, dest_frame)
        frame_512 = inspect_frame_512(dest_dir)
    elif (
        preserve_existing_frame
        and prev_bundle_sha is not None
        and prev_bundle_sha == candidate.meta.get("bundle_sha256")
    ):
        frame_512 = inspect_frame_512(dest_dir)
    elif dest_frame.exists() or dest_frame.is_symlink():
        dest_frame.unlink()

    # Build normalized seed_meta.json preserving provenance plus source origin.
    provenance = dict(candidate.meta.get("provenance") or {})
    provenance["source_name"] = candidate.source_dir.name
    provenance["source_path"] = str(candidate.source_dir)
    if prompt_row is not None:
        provenance.setdefault("prompt", prompt_row.get("prompt"))
        provenance.setdefault("art_direction", prompt_row.get("art_direction"))
        provenance.setdefault("motion_required", prompt_row.get("motion_required", False))

    split = str(prompt_row["split"]) if (prompt_row and prompt_row.get("split")) else str(candidate.meta.get("split", "train"))
    meta: dict[str, Any] = dict(candidate.meta)
    meta.update({
        "status": "passed",
        "environment": candidate.env_id,
        "split": split,
        "folder": candidate.env_id,
        "entry": fanout.ENTRY_FILENAME,
        "files": sorted(files.keys()),
        "frame_512": frame_512,
        "frames": _frames_list_from_frame_512(frame_512),
        "scores": meta.get("scores") if isinstance(meta.get("scores"), dict) else {},
        "gate_errors": [],
        "provenance": provenance,
    })
    (dest_dir / "seed_meta.json").write_text(json.dumps(meta, indent=2) + "\n", encoding="utf-8")
    return meta


# --- Optional Missing-Frame Rendering ----------------------------------------


def render_missing_frames(
    out_dir: Path,
    loft_root: Path,
    loft_bin: Path,
    *,
    jobs: int = DEFAULT_RENDER_JOBS,
    agent_build: Path = fanout.DEFAULT_AGENT_BUILD,
    timeout_s: int = fanout.DEFAULT_RENDER_TIMEOUT_S,
    log_fn: Callable[[str], None] | None = None,
) -> dict[str, Any]:
    """Render missing `frame_512.png` files via `agent-build --gpu-burst` + `loft render`."""
    if jobs < 1:
        raise ValueError(f"jobs must be >= 1, got {jobs}")
    out_resolved = out_dir.expanduser().resolve()
    missing_dirs: list[Path] = []

    for child in sorted(out_resolved.iterdir(), key=lambda p: p.name):
        if not child.is_dir() or child.is_symlink():
            continue
        meta_path = child / "seed_meta.json"
        if not meta_path.is_file():
            continue
        if inspect_frame_512(child) is None:
            missing_dirs.append(child)

    rendered = 0
    failed: dict[str, str] = {}
    skipped_gpu_paused: list[str] = []
    log_lock = threading.Lock()

    def _log(msg: str) -> None:
        if log_fn is not None:
            with log_lock:
                log_fn(msg)

    def _render_one(seed_dir: Path) -> tuple[str, fanout.RenderCheckResult]:
        res = fanout.run_loft_render(
            loft_bin,
            seed_dir,
            out_resolved,
            entry=fanout.ENTRY_FILENAME,
            agent_build=agent_build,
            timeout_s=timeout_s,
        )
        return seed_dir.name, res

    with ThreadPoolExecutor(max_workers=jobs) as pool:
        futures = [pool.submit(_render_one, sd) for sd in missing_dirs]
        for fut in as_completed(futures):
            env_id, res = fut.result()
            if res.passed and res.frame_relpath and res.sha256:
                seed_dir = out_resolved / env_id
                meta_path = seed_dir / "seed_meta.json"
                meta = json.loads(meta_path.read_text(encoding="utf-8"))
                frame_512 = {
                    "path": res.frame_relpath,
                    "seconds": 0.0,
                    "sha256": res.sha256,
                    "size": list(res.size or fanout.MANDATORY_FRAME_SIZE),
                }
                meta["frame_512"] = frame_512
                meta["frames"] = _frames_list_from_frame_512(frame_512)
                meta_path.write_text(json.dumps(meta, indent=2) + "\n", encoding="utf-8")
                rendered += 1
                _log(f"[rendered] {env_id} ({res.render_ms:.0f} ms)")
            elif res.skipped_gpu_paused:
                skipped_gpu_paused.append(env_id)
                _log(f"[gpu_paused] {env_id}: {res.error}")
            else:
                failed[env_id] = res.error or "unknown render error"
                _log(f"[render_failed] {env_id}: {res.error}")

    return {
        "missing_before": len(missing_dirs),
        "rendered": rendered,
        "skipped_gpu_paused": sorted(skipped_gpu_paused),
        "failed": dict(sorted(failed.items())),
    }


# --- Catalog Export & Orchestration ------------------------------------------


def export_unified_catalog(
    out_dir: Path,
    loft_root: Path,
    *,
    prompts_path: Path,
    sources: Sequence[Path],
    source_counts: dict[str, int],
    loft_bin: Path,
    max_lipschitz: float = fanout.DEFAULT_MAX_LIPSCHITZ,
    render_enabled: bool = False,
    expected_ids: Sequence[str] | None = None,
) -> dict[str, Any]:
    """Write `seeds.jsonl` and `manifest.json` matching the exact `loft-seeds-v1` schema."""
    out_resolved = out_dir.expanduser().resolve()
    manifest = fanout.export_catalog(
        out_resolved,
        loft_root,
        prompts_path=prompts_path,
        harness="unified",
        model="unified",
        loft_bin=loft_bin,
        max_lipschitz=max_lipschitz,
        render_enabled=render_enabled,
        selected_ids=expected_ids,
    )
    prompts_resolved = prompts_path.expanduser().resolve()
    manifest["sources"] = [str(s.expanduser().resolve()) for s in sources]
    manifest["source_counts"] = dict(sorted(source_counts.items()))
    manifest["unified_prompts_file"] = prompts_resolved.name
    (out_resolved / "manifest.json").write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
    return manifest


def unify_seeds(
    *,
    prompt_paths: Sequence[Path],
    out_prompts_path: Path,
    sources: Sequence[Path],
    out_dir: Path,
    loft_root: Path,
    loft_bin: Path,
    max_lipschitz: float = fanout.DEFAULT_MAX_LIPSCHITZ,
    render_missing: bool = False,
    jobs: int = DEFAULT_RENDER_JOBS,
    agent_build: Path = fanout.DEFAULT_AGENT_BUILD,
    preserve_existing_frames: bool = True,
    strict: bool = False,
    log_fn: Callable[[str], None] | None = None,
) -> dict[str, Any]:
    """Run the full prompt + seed unification pipeline."""
    merged_prompts = merge_prompt_files(prompt_paths, out_prompts_path)
    prompt_by_id = {row["id"]: row for row in merged_prompts}

    out_resolved = out_dir.expanduser().resolve()
    out_resolved.mkdir(parents=True, exist_ok=True)

    # Copy merged prompt JSONL into out_dir so the unified folder is 100% self-contained.
    out_prompts_resolved = out_prompts_path.expanduser().resolve()
    bundled_prompts_path = out_resolved / out_prompts_resolved.name
    shutil.copy2(out_prompts_resolved, bundled_prompts_path)

    winners, scan_stats = discover_winning_candidates(
        sources,
        loft_root,
        max_lipschitz=max_lipschitz,
    )

    missing_ids = sorted(set(prompt_by_id) - set(winners))
    extra_ids = sorted(set(winners) - set(prompt_by_id))
    if strict and missing_ids:
        raise RuntimeError(f"Missing verified passing seeds for {len(missing_ids)} prompt(s): {missing_ids[:20]}")

    source_counts: dict[str, int] = {}
    for env_id in sorted(winners):
        cand = winners[env_id]
        materialize_seed_folder(
            cand,
            out_resolved,
            loft_root,
            prompt_row=prompt_by_id.get(env_id),
            preserve_existing_frame=preserve_existing_frames,
        )
        src_key = cand.source_dir.name
        source_counts[src_key] = source_counts.get(src_key, 0) + 1

    render_summary: dict[str, Any] | None = None
    if render_missing:
        render_summary = render_missing_frames(
            out_resolved,
            loft_root,
            loft_bin,
            jobs=jobs,
            agent_build=agent_build,
            log_fn=log_fn,
        )

    manifest = export_unified_catalog(
        out_resolved,
        loft_root,
        prompts_path=out_prompts_resolved,
        sources=sources,
        source_counts=source_counts,
        loft_bin=loft_bin,
        max_lipschitz=max_lipschitz,
        render_enabled=render_missing,
        expected_ids=list(prompt_by_id.keys()),
    )

    summary: dict[str, Any] = {
        "out_dir": str(out_resolved),
        "out_prompts": str(out_prompts_resolved),
        "bundled_prompts": str(bundled_prompts_path),
        "prompts_total": len(merged_prompts),
        "prompts_train": sum(1 for r in merged_prompts if r["split"] == "train"),
        "prompts_eval": sum(1 for r in merged_prompts if r["split"] == "eval"),
        "missing_ids": missing_ids,
        "extra_ids": extra_ids,
        "scan_stats": scan_stats,
        "source_counts": dict(sorted(source_counts.items())),
        "manifest": manifest,
    }
    if render_summary is not None:
        summary["render_summary"] = render_summary
    return summary


# --- CLI ---------------------------------------------------------------------


def build_arg_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(
        description="Unify Loft v1.0 seed catalogs and prompt JSONLs into one self-contained dataset."
    )
    parser.add_argument(
        "--prompts",
        nargs="+",
        type=Path,
        default=None,
        help="Input environments*.jsonl files to merge (default: creative v2 100 + extra150).",
    )
    parser.add_argument(
        "--out-prompts",
        type=Path,
        default=None,
        help=f"Output merged prompt JSONL (default: {DEFAULT_OUT_PROMPTS_REL}).",
    )
    parser.add_argument(
        "--sources",
        nargs="+",
        type=Path,
        default=None,
        help="Seed source directories in priority order (default: out/seeds_v1 out/seeds_v1_codex_sol out/seeds_v2_helium).",
    )
    parser.add_argument(
        "--out-dir",
        type=Path,
        default=None,
        help=f"Output unified seed directory (default: {DEFAULT_OUT_DIR_REL}).",
    )
    parser.add_argument("--loft-root", type=Path, default=None, help="Loft repository root (auto-detected).")
    parser.add_argument("--loft-bin", type=Path, default=None, help="Executable `loft` binary (auto-detected).")
    parser.add_argument("--agent-build", type=Path, default=fanout.DEFAULT_AGENT_BUILD, help="Path to `agent-build` GPU guard.")
    parser.add_argument("--max-lipschitz", type=float, default=fanout.DEFAULT_MAX_LIPSCHITZ, help="Max allowed derived L.")
    parser.add_argument("--render-missing", action="store_true", help="Render missing 512x512 frames via `agent-build --gpu-burst`.")
    parser.add_argument("--jobs", type=int, default=DEFAULT_RENDER_JOBS, help="Parallel worker count for --render-missing.")
    parser.add_argument("--no-preserve-existing-frames", action="store_true", help="Do not retain existing rendered frames in out-dir when source has none.")
    parser.add_argument("--strict", action="store_true", help="Exit non-zero if any prompt lacks a verified passing seed.")
    return parser


def main(argv: Sequence[str] | None = None) -> int:
    parser = build_arg_parser()
    args = parser.parse_args(argv)

    loft_root = fanout.discover_loft_root(args.loft_root)
    loft_bin = fanout.discover_loft_binary(loft_root, args.loft_bin)
    prompt_paths = list(args.prompts) if args.prompts else [DEFAULT_PROMPTS_V2, loft_root / DEFAULT_PROMPTS_EXTRA_REL]
    out_prompts_path = args.out_prompts if args.out_prompts else loft_root / DEFAULT_OUT_PROMPTS_REL
    sources = list(args.sources) if args.sources else [loft_root / p for p in DEFAULT_SOURCES_REL]
    out_dir = args.out_dir if args.out_dir else loft_root / DEFAULT_OUT_DIR_REL

    summary = unify_seeds(
        prompt_paths=prompt_paths,
        out_prompts_path=out_prompts_path,
        sources=sources,
        out_dir=out_dir,
        loft_root=loft_root,
        loft_bin=loft_bin,
        max_lipschitz=args.max_lipschitz,
        render_missing=args.render_missing,
        jobs=args.jobs,
        agent_build=args.agent_build,
        preserve_existing_frames=not args.no_preserve_existing_frames,
        strict=args.strict,
        log_fn=lambda msg: print(msg, file=sys.stderr, flush=True),
    )
    print(json.dumps(summary, indent=2))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
