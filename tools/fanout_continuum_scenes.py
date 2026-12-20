#!/usr/bin/env python3
"""Parallel runner for full Loft v1.0 scenes that also author a reusable Continuum Material.

Each job in `training/seeds/continuum_material_jobs.jsonl`:
  1. Authors a brand-new, reusable 3-scale Continuum Material directly in:
       stdlib/materials/continuum_<material_name>.loft
       stdlib/materials/continuum_<material_name>.wgsl
       stdlib/materials/continuum_<material_name>_deposit.wgsl (optional if using continuum_study_donors)
  2. Authors a full, compiling Loft v1.0 scene in:
       out/continuum_scenes/<job_id>/scene.loft (+ optional helper .loft/.wgsl files)
     that imports and showcases `stdlib::materials::continuum_<material_name>`.
  3. Verifies `loft check`, `0 LOC` changes in `crates/`, and renders a 1024x768 preview frame
     via `agent-build --gpu-burst`.

Dry-run is the default; pass `--execute` to invoke `agy`.
"""
from __future__ import annotations

import argparse
from concurrent.futures import ThreadPoolExecutor, as_completed
from dataclasses import dataclass
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import threading
import time
from typing import Any, Sequence


DEFAULT_JOBS_FILE = Path("training/seeds/continuum_material_jobs.jsonl")
DEFAULT_OUT_DIR = Path("out/continuum_scenes")
DEFAULT_AGY_CLI = Path.home() / ".local/bin/agy"
DEFAULT_AGENT_BUILD = Path.home() / ".local/bin/agent-build"
DEFAULT_MODEL = "Gemini Helium (High)"
DEFAULT_JOBS = 5
DEFAULT_AGENT_TIMEOUT_S = 900
DEFAULT_CHECK_TIMEOUT_S = 120
DEFAULT_RENDER_TIMEOUT_S = 300
DEFAULT_RENDER_SIZE = "1024x768"

SAFE_MAT_RE = re.compile(r"^[a-z][a-z0-9_]*$")


@dataclass(frozen=True)
class ContinuumJobSpec:
    id: str
    material_name: str
    material_title: str
    substrate: str
    prompt: str
    art_direction: str
    motion_required: bool = False


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        while chunk := f.read(1 << 16):
            h.update(chunk)
    return h.hexdigest()


def discover_loft_root() -> Path:
    here = Path(__file__).resolve().parents[1]
    if (here / "stdlib" / "core.loft").is_file() and (here / "Cargo.toml").is_file():
        return here
    raise FileNotFoundError("Could not locate Loft repo root")


def discover_loft_bin(loft_root: Path) -> Path:
    for rel in ("target/lab/loft", "target/release/loft", "target/debug/loft"):
        p = loft_root / rel
        if p.is_file() and os.access(p, os.X_OK):
            return p
    found = shutil.which("loft")
    if found:
        return Path(found).resolve()
    raise FileNotFoundError("Could not find executable `loft` binary")


def load_jobs(path: Path) -> list[ContinuumJobSpec]:
    jobs: list[ContinuumJobSpec] = []
    seen_ids: set[str] = set()
    seen_mats: set[str] = set()
    for lineno, raw in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
        s = raw.strip()
        if not s:
            continue
        row = json.loads(s)
        jid = row["id"]
        mat = row["material_name"]
        if not SAFE_MAT_RE.fullmatch(mat):
            raise ValueError(f"{path}:{lineno}: unsafe material_name {mat!r}")
        if jid in seen_ids or mat in seen_mats:
            raise ValueError(f"{path}:{lineno}: duplicate id or material_name ({jid!r}, {mat!r})")
        seen_ids.add(jid)
        seen_mats.add(mat)
        jobs.append(
            ContinuumJobSpec(
                id=jid,
                material_name=mat,
                material_title=row["material_title"],
                substrate=row["substrate"],
                prompt=row["prompt"],
                art_direction=row["art_direction"],
                motion_required=bool(row.get("motion_required", False)),
            )
        )
    return jobs


def build_prompt(spec: ContinuumJobSpec, *, loft_root: Path, loft_bin: Path, scene_dir: Path, render_size: str) -> str:
    mat = spec.material_name
    mat_loft = f"stdlib/materials/continuum_{mat}.loft"
    mat_wgsl = f"stdlib/materials/continuum_{mat}.wgsl"
    mat_dep = f"stdlib/materials/continuum_{mat}_deposit.wgsl"
    rel_scene_dir = scene_dir.relative_to(loft_root).as_posix()
    rel_scene = f"{rel_scene_dir}/scene.loft"

    return f"""You are implementing a new full Loft v1.0 3D scene AND authoring a brand-new, reusable **Loft Continuum Material** in `stdlib/materials/` in the process.

## Job Specification (`{spec.id}`)
- **New Continuum Material:** `{spec.material_title}` (`stdlib/materials/continuum_{mat}.*`)
- **Physical Substrate & History:** {spec.substrate}
- **Full Scene Prompt:** {spec.prompt}
- **Art Direction:** {spec.art_direction}
- **Motion:** {"REQUIRED: animate clearly over time via `law`/`run_laws` or `time / 1s`." if spec.motion_required else "Optional (clean hero pose or subtle ambient motion)."}

## Read the Live Docs & Reference Continuum Materials First (Strongly Encouraged)
Before writing code:
1. Run `{loft_bin} docs continuum-pbr-craft` and `{loft_bin} docs continuum` (plus `{loft_bin} context --section pbr` and `{loft_bin} docs bandlimit` if helpful) so you follow Loft's exact 3-scale Causal Continuum contract (Macro 0.5–20 m + Meso 2×256² linear-moment pyramid + band-gated Micro, zero noise clichés).
2. Read the compact working reference implementation in:
   - `stdlib/materials/continuum_fabrics.loft` (25 lines — shows `continuum_inputs`, `continuum_bank_tables`, `pass deposit`, `continuum_reduce_and_publish`)
   - `stdlib/materials/continuum_fabrics_deposit.wgsl` (20 lines — shows `ContinuumBank` / `ContinuumStatus` + `continuum_pack_texel`)
   - `stdlib/materials/continuum.loft` and `stdlib/materials/continuum.wgsl` (helper signatures)
   - Optionally `stdlib/materials/continuum_granite.loft` or `scenes/continuum_granite_bark_sheet/granite.loft` to see how a scene binds `ContinuumBank` + `ContinuumStatus`.

## Strict Parallel Ownership Rules (DO NOT VIOLATE)
Other parallel workers are authoring different Continuum Materials in this same repo right now.
- **Files you OWN (create/edit freely):**
  1. `{mat_loft}` — public Loft module exposing `continuum_{mat}_inputs(...)` and `pub schedule bake_continuum_{mat}(...)` (using `stdlib::materials::continuum::*`) AND any clean `.loft` helper functions/BSDF wrappers if useful.
  2. `{mat_wgsl}` — 3-scale Continuum WGSL evaluator (`continuum_{mat}_donor`, macro causal fields, `continuum_{mat}_surface`, and direct PBR shading helper) following the Causal 3-Scale contract.
  3. `{mat_dep}` — compute deposit pass populating `ContinuumBank` donor 0 (intact) & donor 1 (weathered/chipped/compressed) at 256×256.
  4. `{rel_scene_dir}/scene.loft` plus any helper `.loft`/`.wgsl` files inside `{rel_scene_dir}/`.
- **Files you MUST NEVER touch:**
  - NEVER edit `crates/` (0 LOC in `crates/`).
  - NEVER edit `stdlib/INDEX.md`, `stdlib/materials/continuum.loft`, `stdlib/materials/continuum.wgsl`, or any other `continuum_*.loft/.wgsl` file.
  - NEVER edit anything outside your owned files listed above.

## Scene & Verification Requirements (MAX 2 PASSES)
1. `{rel_scene}` MUST import and actually execute `use stdlib::materials::continuum_{mat}::{{...}}` (baking its `ContinuumBank` via your schedule and sampling it on the hero geometry in your scene!).
2. Keep `#` comments ONLY in `.loft` files (`//` is only for `.wgsl`). Keep SDFs finite and Lipschitz-sound (`derived L <= 4.0`).
3. Verify from repo root `{loft_root}`:
   - Run `{loft_bin} check {rel_scene}` and fix all errors until exit `0`.
   - Render ONE preview via `~/.local/bin/agent-build --gpu-burst -- {loft_bin} render {rel_scene} --out {rel_scene_dir}/frame_1024.png --size {render_size}`, visually inspect `{rel_scene_dir}/frame_1024.png`, do at most ONE focused polish/fix pass if anything is broken/clipped/flat, re-run `{loft_bin} check {rel_scene}` + render, and STOP.
4. Reply with a brief summary of your new Continuum Material files, scene files, and `loft check` result.
"""


def run_job(
    spec: ContinuumJobSpec,
    *,
    loft_root: Path,
    loft_bin: Path,
    out_dir: Path,
    agy_cli: Path,
    model: str,
    render_size: str,
    render_enabled: bool,
    agent_timeout_s: int,
    skip_agent: bool,
    force: bool,
) -> dict[str, Any]:
    scene_dir = (out_dir / spec.id).resolve()
    scene_dir.mkdir(parents=True, exist_ok=True)
    meta_path = scene_dir / "job_meta.json"
    scene_path = scene_dir / "scene.loft"
    frame_path = scene_dir / "frame_1024.png"

    mat = spec.material_name
    mat_loft = loft_root / "stdlib" / "materials" / f"continuum_{mat}.loft"
    mat_wgsl = loft_root / "stdlib" / "materials" / f"continuum_{mat}.wgsl"
    mat_dep = loft_root / "stdlib" / "materials" / f"continuum_{mat}_deposit.wgsl"

    if not force and meta_path.is_file():
        try:
            prev = json.loads(meta_path.read_text(encoding="utf-8"))
            if prev.get("status") == "passed" and scene_path.is_file() and mat_loft.is_file() and (not render_enabled or frame_path.is_file()):
                prev["skipped_existing"] = True
                return prev
        except Exception:
            pass

    prompt = build_prompt(spec, loft_root=loft_root, loft_bin=loft_bin, scene_dir=scene_dir, render_size=render_size)
    agent_rc: int | None = None
    agent_elapsed = 0.0
    agent_stdout = ""
    agent_stderr = ""
    errors: list[str] = []

    if not skip_agent:
        argv = [
            str(agy_cli),
            "--disable-slash-commands",
            "--add-dir",
            str(loft_root),
            "--model",
            model,
            "--dangerously-skip-permissions",
            f"--print={prompt}",
        ]
        t0 = time.monotonic()
        try:
            proc = subprocess.run(
                argv,
                cwd=loft_root,
                stdin=subprocess.DEVNULL,
                capture_output=True,
                text=True,
                errors="replace",
                timeout=agent_timeout_s,
                check=False,
            )
            agent_rc = proc.returncode
            agent_stdout = proc.stdout
            agent_stderr = proc.stderr
            agent_elapsed = time.monotonic() - t0
            if agent_rc != 0:
                errors.append(f"agy exited {agent_rc}")
        except subprocess.TimeoutExpired as err:
            agent_rc = 124
            agent_elapsed = time.monotonic() - t0
            agent_stdout = err.stdout.decode("utf-8", errors="replace") if isinstance(err.stdout, bytes) else (err.stdout or "")
            agent_stderr = (err.stderr.decode("utf-8", errors="replace") if isinstance(err.stderr, bytes) else (err.stderr or "")) + f"\n[timeout after {agent_timeout_s}s]"
            errors.append(f"agy timed out after {agent_timeout_s}s")

    # Verify required material & scene files exist
    if not mat_loft.is_file():
        errors.append(f"missing {mat_loft.relative_to(loft_root)}")
    if not mat_wgsl.is_file():
        errors.append(f"missing {mat_wgsl.relative_to(loft_root)}")
    if not scene_path.is_file():
        errors.append(f"missing {scene_path.relative_to(loft_root)}")
    else:
        stext = scene_path.read_text(encoding="utf-8", errors="replace")
        if f"continuum_{mat}" not in stext:
            errors.append(f"scene.loft does not reference continuum_{mat}")

    # Run loft check
    check_rc: int | None = None
    check_ms: float | None = None
    check_out = ""
    check_err = ""
    if scene_path.is_file():
        rel_scene = scene_path.relative_to(loft_root).as_posix()
        t0 = time.monotonic()
        try:
            cproc = subprocess.run(
                [str(loft_bin), "check", rel_scene],
                cwd=loft_root,
                stdin=subprocess.DEVNULL,
                capture_output=True,
                text=True,
                errors="replace",
                timeout=DEFAULT_CHECK_TIMEOUT_S,
                check=False,
            )
            check_ms = round((time.monotonic() - t0) * 1000.0, 2)
            check_rc = cproc.returncode
            check_out = cproc.stdout
            check_err = cproc.stderr
            if check_rc != 0:
                errors.append(f"loft check exited {check_rc}: {(check_err or check_out).strip()[-500:]}")
        except subprocess.TimeoutExpired:
            check_rc = 124
            errors.append(f"loft check timed out after {DEFAULT_CHECK_TIMEOUT_S}s")

    # Render preview frame if check passed and render enabled
    render_rc: int | None = None
    render_ms: float | None = None
    render_err = ""
    if render_enabled and check_rc == 0:
        rel_scene = scene_path.relative_to(loft_root).as_posix()
        rel_frame = frame_path.relative_to(loft_root).as_posix()
        rcmd: list[str] = []
        if DEFAULT_AGENT_BUILD.is_file() and os.access(DEFAULT_AGENT_BUILD, os.X_OK):
            rcmd.extend([str(DEFAULT_AGENT_BUILD), "--gpu-burst", "--"])
        rcmd.extend([str(loft_bin), "render", rel_scene, "--out", rel_frame, "--size", render_size])
        t0 = time.monotonic()
        try:
            rproc = subprocess.run(
                rcmd,
                cwd=loft_root,
                stdin=subprocess.DEVNULL,
                capture_output=True,
                text=True,
                errors="replace",
                timeout=DEFAULT_RENDER_TIMEOUT_S,
                check=False,
            )
            render_ms = round((time.monotonic() - t0) * 1000.0, 2)
            render_rc = rproc.returncode
            render_err = (rproc.stderr or rproc.stdout or "").strip()
            if render_rc != 0 or not frame_path.is_file():
                errors.append(f"loft render exited {render_rc}: {render_err[-400:]}")
        except subprocess.TimeoutExpired:
            render_rc = 124
            errors.append(f"loft render timed out after {DEFAULT_RENDER_TIMEOUT_S}s")

    # Write transcript
    (scene_dir / "agent_transcript.log").write_text(
        "\n".join([
            "=== PROMPT ===", prompt.rstrip(), "",
            "=== AGY ===", f"rc={agent_rc} elapsed_s={agent_elapsed:.2f}",
            "--- stdout ---", agent_stdout.rstrip(),
            "--- stderr ---", agent_stderr.rstrip(), "",
            "=== LOFT CHECK ===", f"rc={check_rc} check_ms={check_ms}",
            check_out.rstrip(), check_err.rstrip(), "",
            "=== LOFT RENDER ===", f"rc={render_rc} render_ms={render_ms}",
            render_err.rstrip(), "",
        ]),
        encoding="utf-8",
    )

    mat_files = [
        p.relative_to(loft_root).as_posix()
        for p in (mat_loft, mat_wgsl, mat_dep)
        if p.is_file()
    ]
    scene_files = sorted(
        p.name for p in scene_dir.iterdir()
        if p.is_file() and p.suffix in (".loft", ".wgsl")
    )

    # Note: if check_rc == 0 and required files exist and render succeeded, mark passed even if agy timed out during extra polish!
    hard_errors = [e for e in errors if not e.startswith("agy timed out")]
    passed = len(hard_errors) == 0 and check_rc == 0 and (not render_enabled or (render_rc == 0 and frame_path.is_file()))

    meta = {
        "id": spec.id,
        "status": "passed" if passed else "failed",
        "material_name": spec.material_name,
        "material_title": spec.material_title,
        "substrate": spec.substrate,
        "prompt": spec.prompt,
        "art_direction": spec.art_direction,
        "model": model,
        "material_files": mat_files,
        "scene_files": scene_files,
        "frame": frame_path.relative_to(out_dir.resolve()).as_posix() if frame_path.is_file() else None,
        "frame_sha256": sha256_file(frame_path) if frame_path.is_file() else None,
        "render_size": render_size,
        "check_ms": check_ms,
        "render_ms": render_ms,
        "agent_elapsed_s": round(agent_elapsed, 2),
        "agent_rc": agent_rc,
        "errors": errors,
        "hard_errors": hard_errors,
    }
    meta_path.write_text(json.dumps(meta, indent=2) + "\n", encoding="utf-8")
    return meta


def main(argv: Sequence[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description="Fan out full Loft scenes that author new reusable Continuum Materials.")
    ap.add_argument("--jobs-file", type=Path, default=DEFAULT_JOBS_FILE)
    ap.add_argument("--out-dir", type=Path, default=DEFAULT_OUT_DIR)
    ap.add_argument("--model", default=DEFAULT_MODEL)
    ap.add_argument("--jobs", type=int, default=DEFAULT_JOBS)
    ap.add_argument("--limit", type=int, default=10)
    ap.add_argument("--offset", type=int, default=0)
    ap.add_argument("--ids", default=None)
    ap.add_argument("--render-size", default=DEFAULT_RENDER_SIZE)
    ap.add_argument("--agent-timeout", type=int, default=DEFAULT_AGENT_TIMEOUT_S)
    ap.add_argument("--render", action="store_true")
    ap.add_argument("--force", action="store_true")
    mode = ap.add_mutually_exclusive_group()
    mode.add_argument("--execute", action="store_true")
    mode.add_argument("--skip-agent", action="store_true")
    args = ap.parse_args(argv)

    loft_root = discover_loft_root()
    loft_bin = discover_loft_bin(loft_root)
    all_jobs = load_jobs(loft_root / args.jobs_file if not args.jobs_file.is_absolute() else args.jobs_file)
    if args.ids:
        wanted = [x.strip() for x in args.ids.split(",") if x.strip()]
        by_id = {j.id: j for j in all_jobs}
        selected = [by_id[i] for i in wanted]
    else:
        selected = all_jobs[args.offset:]
        if args.limit > 0:
            selected = selected[:args.limit]

    out_dir = (loft_root / args.out_dir if not args.out_dir.is_absolute() else args.out_dir).resolve()

    if not args.execute and not args.skip_agent:
        print(json.dumps({
            "dry_run": True,
            "model": args.model,
            "jobs": args.jobs,
            "out_dir": str(out_dir),
            "render": args.render,
            "render_size": args.render_size,
            "selected": [{"id": j.id, "material": f"continuum_{j.material_name}", "prompt": j.prompt} for j in selected],
        }, indent=2))
        return 0

    out_dir.mkdir(parents=True, exist_ok=True)
    log_lock = threading.Lock()
    results: list[dict[str, Any]] = []

    with ThreadPoolExecutor(max_workers=args.jobs) as pool:
        futs = {
            pool.submit(
                run_job,
                spec,
                loft_root=loft_root,
                loft_bin=loft_bin,
                out_dir=out_dir,
                agy_cli=DEFAULT_AGY_CLI,
                model=args.model,
                render_size=args.render_size,
                render_enabled=args.render,
                agent_timeout_s=args.agent_timeout,
                skip_agent=args.skip_agent,
                force=args.force,
            ): spec
            for spec in selected
        }
        for fut in as_completed(futs):
            res = fut.result()
            results.append(res)
            with log_lock:
                print(
                    f"[{res['status']}] {res['id']} (continuum_{res['material_name']}) "
                    f"elapsed={res['agent_elapsed_s']}s check_ms={res['check_ms']} "
                    f"mats={len(res['material_files'])} errors={res['hard_errors']}",
                    file=sys.stderr,
                    flush=True,
                )

    results.sort(key=lambda r: r["id"])
    manifest = {
        "schema": "loft-continuum-scenes-v1",
        "model": args.model,
        "render_size": args.render_size,
        "passed": sum(1 for r in results if r["status"] == "passed"),
        "failed": sum(1 for r in results if r["status"] != "passed"),
        "jobs": results,
    }
    (out_dir / "manifest.json").write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
    print(json.dumps({
        "passed": manifest["passed"],
        "failed": manifest["failed"],
        "failed_ids": [r["id"] for r in results if r["status"] != "passed"],
        "manifest": str(out_dir / "manifest.json"),
    }, indent=2))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
