#!/usr/bin/env python3
"""
Loft AAA Controlled Ablation Harness (`tools/ablation_runner.py`)

Runs (or prepares) a controlled 7-cell (+ optional A_prime) ablation matrix to
isolate the exact AAA visual-quality contribution of all 5 factors:
  1. Engine & Stdlib upgrade (`B - A`: pre-v0.10 `old_loft` vs v0.10+ `new_loft`)
  2. Live Studio Tools (`C - B`: static CLI render vs live `serve`/`pick`/`table`/brackets)
  3. Pure Test-Time Compute (`C_long - C`: single-turn vs budget-matched `N+2` unstructured resume turns)
  4. Adaptive Router + Structured Craft (`D - C_long`: structured adaptive loop vs unstructured at matched turns)
  5. Model Delta (`C - E` single-turn, `D - F` adaptive loop: `gpt-6.2-astra` vs `gemini-4-neon`)

Cells:
  - A       : gpt-6.2-astra + old_loft (pinned pre-v0.10 worktree, CLI only) + single-turn
  - B       : gpt-6.2-astra + new_loft_cli_only (v0.10+ engine/stdlib, NO serve/pick/table) + single-turn
  - C       : gpt-6.2-astra + new_loft_studio (full live studio) + single-turn
  - C_long  : gpt-6.2-astra + new_loft_studio + budget-matched unstructured resume loop (`N+2` turns, NO router/archetypes)
  - D       : gpt-6.2-astra + new_loft_studio + adaptive N-step loop (`aaa_sculpt_loop.py`, `N+2` turns)
  - E       : gemini-4-neon + new_loft_studio + single-turn (`agy_worker` manifest or `--execute-agy`)
  - F       : gemini-4-neon + new_loft_studio + adaptive N-step loop (`agy_worker` manifest or `--execute-agy`)
  - A_prime : gemini-4-neon + old_loft (pinned pre-v0.10 worktree, CLI only) + single-turn (optional)

Pinned `old_loft` baseline cutoff:
  `de32876ab561cdd33c3b7da70142c8692c5b5e70` (Sun Nov 29 14:52:46 2026)
  Immediately precedes `5022f014` (`VolField` middle rep, Hessian gauge Shape Op,
  Bishop fiber bundles, IQ look-dev, HDR bloom) and `75771029`/`3803b544`
  (`loft-tools serve`, `POST /pick`, `POST /table`, `C1` B-spline normals,
  shared `ShadowMap` on `VolField`). Retains clean analytical SDFs, `use self::...`,
  `loft check`, `loft still`, and static `loft-tools` CLI.

Example:
  python3 tools/ablation_runner.py \\
    --name sunken_coral_samurai \\
    --brief tools/ablation_briefs/sunken_coral_samurai.md \\
    --cells A,B,C,C_long,D,E,F \\
    --out-dir out/ablation_coral \\
    --auto-steps 5 \\
    --dry-run
"""

from __future__ import annotations

import argparse
import json
import os
import re
import shutil
import subprocess
import sys
import time
from pathlib import Path
from typing import Any

SCRIPT_DIR = Path(__file__).resolve().parent
if str(SCRIPT_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPT_DIR))

import aaa_sculpt_loop as sculpt_loop  # noqa: E402

DEFAULT_OLD_LOFT_REF = "de32876ab561cdd33c3b7da70142c8692c5b5e70"
OLD_LOFT_CUTOFF_RATIONALE = (
    "Cleanest pre-v0.10 commit immediately preceding 5022f014 (VolField middle rep, "
    "Hessian gauge Shape Op, Bishop fibers, IQ look-dev, bloom) and 75771029/3803b544 "
    "(loft-tools serve, POST /pick, POST /table, C1 tricubic B-spline normals, and "
    "shared VolField ShadowMap). Retains analytical SDFs, `use self::...` modules, "
    "`loft check`, `loft still`, and static `loft-tools` CLI."
)

CELL_ORDER = ("A", "B", "C", "C_long", "D", "E", "F", "A_prime")

CELL_SPECS: dict[str, dict[str, str]] = {
    "A": {
        "family": "codex",
        "engine": "old_loft",
        "studio": "cli_only",
        "harness": "single_turn",
        "runner": "codex_exec",
        "port_offset": "0",
        "description": "Astra 6.2 + Old Loft (pinned pre-v0.10, static CLI only) + single-turn",
    },
    "B": {
        "family": "codex",
        "engine": "new_loft",
        "studio": "cli_only",
        "harness": "single_turn",
        "runner": "codex_exec",
        "port_offset": "1",
        "description": "Astra 6.2 + New Loft (v0.10+ engine/stdlib, static CLI only — serve/pick/table forbidden) + single-turn",
    },
    "C": {
        "family": "codex",
        "engine": "new_loft",
        "studio": "live_studio",
        "harness": "single_turn",
        "runner": "codex_exec",
        "port_offset": "2",
        "description": "Astra 6.2 + New Loft + Full Live Studio (serve/pick/table/3x3 brackets/4x crops) + single-turn",
    },
    "C_long": {
        "family": "codex",
        "engine": "new_loft",
        "studio": "live_studio",
        "harness": "unstructured_resume_loop",
        "runner": "codex_unstructured_loop",
        "port_offset": "3",
        "description": "Astra 6.2 + New Loft + Full Live Studio + Budget-Matched Unstructured Resume Loop (N+2 turns, NO router/archetypes)",
    },
    "D": {
        "family": "codex",
        "engine": "new_loft",
        "studio": "live_studio",
        "harness": "adaptive_loop",
        "runner": "aaa_sculpt_loop",
        "port_offset": "4",
        "description": "Astra 6.2 + New Loft + Full Live Studio + Adaptive N-step Router Loop",
    },
    "E": {
        "family": "gemini",
        "engine": "new_loft",
        "studio": "live_studio",
        "harness": "single_turn",
        "runner": "agy_worker",
        "port_offset": "5",
        "description": "Gemini 4 Neon + New Loft + Full Live Studio + single-turn",
    },
    "F": {
        "family": "gemini",
        "engine": "new_loft",
        "studio": "live_studio",
        "harness": "adaptive_loop",
        "runner": "agy_worker",
        "port_offset": "6",
        "description": "Gemini 4 Neon + New Loft + Full Live Studio + Adaptive N-step Router Loop",
    },
    "A_prime": {
        "family": "gemini",
        "engine": "old_loft",
        "studio": "cli_only",
        "harness": "single_turn",
        "runner": "agy_worker",
        "port_offset": "7",
        "description": "Gemini 4 Neon + Old Loft (pinned pre-v0.10, static CLI only) + single-turn",
    },
}

SHOWCASE_CONTRACT = """## Standardized Ablation Showcase Contract (MANDATORY — Identical Across All Cells)
Write ALL final deliverables into `{cell_out}` with these EXACT filenames:
1. `final_hero.png` — `768×768` Hero 3/4 Beauty shot (clean framing, zero text labels burned onto Hero).
2. `final_sheet.png` — `512×512`/view 4-view turnaround strip (`2048×512` or `1024×1024` 2×2): **Front | Hero 3/4 | 90° Profile | Clay** (label views cleanly if your mode supports labels, NEVER include any cell ID, model name, or harness name!).
3. `final_crops.png` — `512×512`/view 2×2 (`1024×1024`) close-up detail inspection sheet zooming 4× into key focal landmarks (Head/Mask & Crest, Armor/Cloth seam, Organic Reef/Plumes, Grounded Plinth/Weapon).
4. `NOTES.md` — Concise technical architecture, sculpt/look-dev decisions, and verified exposure/timing telemetry.

## Strict Clean-Room Fairness & Isolation Rules
- **ZERO contamination:** Do NOT read, inspect, copy from, or reference ANY other files in `scenes/` (especially `golem_*`, `heron_*`, `mara_*`, `pixar_*`, or other `ablation_*` directories). Author every line fresh from this brief + Loft docs/stdlib.
- **Multi-file component directory:** Organize your asset cleanly inside `{scene_dir}/` with entry `{scene_entry}` importing sibling modules via `use self::<module>::{{...}}` (e.g., `head.loft`, `body.loft`, `props.loft`, `materials.loft`, `main.loft`, plus any sibling `*.wgsl` shaders and `{scene_dir}/strokes.json`). Remember: inlineable `pub schedule helper(arg = ...)` helpers require at least one parameter.
- **Strict write scope:** ONLY create/edit files inside `{scene_dir}/` and `{cell_out}/`. NEVER edit `crates/`, `stdlib/`, `tools/`, or any other scenes. NEVER run `cargo build`, `git commit`, or `git checkout`.
- **Anonymous renders:** Never burn model names, cell letters, or tool/harness names into any rendered PNG."""


def sanitize_slug(raw: str) -> str:
    slug = re.sub(r"[^a-zA-Z0-9_]+", "_", raw.strip()).strip("_").lower()
    if not slug:
        raise SystemExit(f"error: invalid --name `{raw}`")
    return slug


def parse_cells(cells_str: str) -> list[str]:
    out: list[str] = []
    lookup = {k.lower(): k for k in CELL_ORDER}
    lookup["a'"] = "A_prime"
    lookup["aprime"] = "A_prime"
    lookup["clong"] = "C_long"
    lookup["c-long"] = "C_long"
    for raw in cells_str.split(","):
        tok = raw.strip()
        if not tok:
            continue
        key = lookup.get(tok.lower())
        if not key:
            raise SystemExit(f"error: unknown cell `{tok}` (expected subset of {','.join(CELL_ORDER)})")
        if key not in out:
            out.append(key)
    if not out:
        raise SystemExit("error: --cells produced zero cells")
    return out


def cell_model(spec: dict[str, str], args: argparse.Namespace) -> str:
    return args.codex_model if spec["family"] == "codex" else args.gemini_model


def cell_effort(spec: dict[str, str], args: argparse.Namespace) -> str:
    return args.codex_effort if spec["family"] == "codex" else args.gemini_effort


def build_single_turn_prompt(
    cell: str,
    spec: dict[str, str],
    args: argparse.Namespace,
    brief_text: str,
    cell_workdir: Path,
    scene_dir: str,
    scene_entry: str,
    cell_out: Path,
    port: int,
) -> str:
    contract = SHOWCASE_CONTRACT.format(
        cell_out=str(cell_out),
        scene_dir=scene_dir,
        scene_entry=scene_entry,
    )

    if spec["engine"] == "old_loft":
        capability_block = f"""## Environment & Tooling Boundaries (Pre-v0.10 Baseline — Static CLI Only)
- **Workdir:** `{cell_workdir}` (pinned pre-v0.10 Loft baseline `{args.old_ref}`)
- **Allowed Loft tools:** `target/lab/loft check {scene_entry}`, `target/lab/loft still {scene_entry} ...`, and static `target/lab/loft-tools render` / `run` if available in this checkout.
- **No live HTTP studio:** `loft-tools serve`, `POST /pick`, `POST /table`, and `stdlib/field/` (`VolField`) do not exist in this baseline. Author clean analytical SDFs, procedural materials, cloth/geometry, and shaders using the stdlib present in `{cell_workdir}/stdlib/`.
- **Producing showcase sheets:** Render views via `target/lab/loft still` (or static `loft-tools render`) and compose `final_sheet.png` (4-view) and `final_crops.png` (2×2 4× zoom crops) cleanly via Python Pillow. Visually inspect your renders before finalizing!
- **Reading context:** Read `AGENT_CARD.md`, `stdlib/README.md` / `stdlib/REFERENCE.md`, `.agents/skills/sdf-character-craft/SKILL.md`, and `.agents/skills/visual-art-direction/SKILL.md` inside `{cell_workdir}`."""
    elif spec["studio"] == "cli_only":
        capability_block = f"""## Environment & Tooling Boundaries (v0.10+ Engine/Stdlib — STRICT Static CLI Only)
- **Workdir:** `{cell_workdir}`
- **Full v0.10+ Engine & Stdlib ALLOWED:** You MAY use ALL Loft v0.10+ compiler/stdlib capabilities (`stdlib/engines/studio_lookdev.loft`, `128³ VolField`, `vol_build_custom`, `vol_draw_custom_v2`, `C¹` tricubic B-spline normals, shared 16-tap `ShadowMap`, `stdlib/lighting/gtao_gi.loft` `gtao_gi(...)`, `stdlib/mesh/mesh.loft` `MeshSweeps`/`MeshSheets`, `VolHairLocks`, `bloom_present`, `lookdev_shade`, sibling `*.wgsl` shaders).
- **STRICTLY FORBIDDEN (Controlled Ablation Constraint):** You MUST NOT invoke `loft-tools serve`, `curl` to localhost HTTP ports, `POST /pick`, `POST /table`, `POST /reload`, `"preset": "aaa_plate"`, live 3×3 HTTP brackets, or interactive HTTP `"crop"` tiles.
- **Allowed rendering commands:** ONLY static CLI commands — `target/lab/loft check {scene_entry}`, `target/lab/loft still {scene_entry} <out.png> --size WxH`, and single-shot static `target/lab/loft-tools render` / `run` / `export` (never `serve`). Compose `final_sheet.png` (4-view) and `final_crops.png` (2×2 4× zoom crops) from static CLI renders (and Python Pillow if needed). Visually inspect EVERY render!
- **Reading context:** Start with **`docs/LOFT_QUICKSTART.md`** (compact 1-page reference); consult `stdlib/INDEX.md` and `.agents/skills/sdf-character-craft/SKILL.md` only as needed."""
    else:
        capability_block = f"""## Environment & Tooling Boundaries (Full Loft v0.10+ Live Studio — Single-Turn)
- **Workdir:** `{cell_workdir}`
- **Dedicated GPU server port:** `{port}` ONLY. Do NOT touch any other port! Do NOT wrap `loft-tools serve` or `curl` inside `agent-build --gpu`. Keep interactive tiles lean (`384x384` for 3×3 brackets, `512x512` for 4-view sheets, `768x768` for `final_hero.png`), and **ALWAYS shut down port `{port}` via `curl -s -X POST http://127.0.0.1:{port}/quit` before finishing!**
- **Use ALL Loft v0.10+ Live Studio & Step-0 Crusher Capabilities (see `docs/LOFT_QUICKSTART.md`):**
  - `stdlib/engines/studio_lookdev.loft` (`studio_lookdev(...)` forkable batteries-included schedule)
  - `128³ VolField` (`vol_build_live(..., 128)` + `vol_draw_custom_v2` with shared 16-tap `ShadowMap` & `C¹` tricubic B-spline normals)
  - `stdlib/lighting/gtao_gi.loft` (`gtao_gi(0.22, 0.68, 0.25)` — ~0.94 ms GPU Jiménez multi-horizon GTAO + bent-normal GI)
  - `stdlib/mesh/mesh.loft` (`MeshSweeps` & `MeshSheets` data-driven GPU procedural meshes via `POST /table` + `POST /pick`) + `VolHairLocks` + custom sibling `*.wgsl` passes next to `main.loft`
  - `loft-tools serve {scene_entry} --port {port} --size 512x512 --out-dir {cell_out}` with 1-call `"preset": "aaa_plate"` (Front | Hero 3/4 | 90° Profile | Resin-AO Clay + auto `*_gray_thumb.png`), `POST /pick`, `POST /table` (`"replace": true`, saved to `{scene_dir}/strokes.json`), 3×3 `"sheet"` brackets, 4× `"crop"` zooms, `POST /reload`, and optional `loft-tools export --glb`.
  - Visually inspect EVERY PNG you render before deciding the next edit!
- **Reading context:** Start with **`docs/LOFT_QUICKSTART.md`** (compact 1-page reference); consult `.agents/skills/sdf-character-craft/SKILL.md` and `stdlib/INDEX.md` only as needed."""

    return f"""# Loft AAA Standalone Asset Authoring — `{args.name}`

You are an elite AAA character/creature sculptor & look-dev technical director working in **Loft**.
Complete this entire asset from concept through clay blockout, sculpting, shader/lighting look-dev, critical self-review, and final showcase capture in this session.

## Creative Concept & AAA Brief
{brief_text}

{capability_block}

{contract}

## Execution Checklist
1. Read the allowed Loft docs/skills listed above and write your Art-Direction Brief + component module plan into `{cell_out}/NOTES.md`.
2. Author clean modular `.loft` components inside `{scene_dir}/` (entry `{scene_entry}` importing siblings via `use self::<module>::{{...}}`), verify with `target/lab/loft check {scene_entry}`.
3. Follow Clay-first silhouette verification (Front | Hero 3/4 | 90° Profile | Clay), iterate sculpt anatomy + materials + two-temperature lighting, visually inspect every render, and fix your worst flaws candidly.
4. Capture and visually verify `final_hero.png`, `final_sheet.png`, and `final_crops.png` inside `{cell_out}/`, confirm `target/lab/loft check {scene_entry}` passes cleanly, shut down port `{port}` if started, and append your final scorecard + telemetry to `{cell_out}/NOTES.md`."""


def build_ablation_scoped_brief(
    brief_text: str,
    scene_dir: str,
    scene_entry: str,
    cell_out: Path,
) -> str:
    return (
        brief_text.rstrip()
        + "\n\n---\n\n"
        + SHOWCASE_CONTRACT.format(
            cell_out=str(cell_out),
            scene_dir=scene_dir,
            scene_entry=scene_entry,
        )
        + "\n"
    )


def collect_cell_metrics(
    args: argparse.Namespace,
    cell: str,
    spec: dict[str, str],
    cell_workdir: Path,
    scene_dir: str,
    scene_entry: str,
    cell_out: Path,
    port: int,
    wall_clock_s: float,
    exit_code: int | None,
    status: str,
) -> dict[str, Any]:
    pngs = sorted(cell_out.glob("*.png")) if cell_out.exists() else []

    # Locate scene files either in active workdir or preserved scene_snapshot
    live_scene_dir = cell_workdir / scene_dir
    snap_scene_dir = cell_out / "scene_snapshot"
    scan_dir = live_scene_dir if live_scene_dir.is_dir() else (snap_scene_dir if snap_scene_dir.is_dir() else None)

    scene_files: list[str] = []
    total_loc = 0
    if scan_dir is not None:
        for p in sorted(scan_dir.rglob("*")):
            if p.is_file() and p.suffix in {".loft", ".wgsl", ".json"}:
                rel = p.relative_to(scan_dir).as_posix()
                scene_files.append(f"{scene_dir}/{rel}")
                if p.suffix in {".loft", ".wgsl"}:
                    try:
                        total_loc += sum(1 for _ in p.read_text(errors="replace").splitlines())
                    except OSError:
                        pass

    hero_p = cell_out / "final_hero.png"
    sheet_p = cell_out / "final_sheet.png"
    crops_p = cell_out / "final_crops.png"

    # Preserve prior wall_clock_s / exit_code if --collect-only is refreshing an already completed metrics.json
    prev_metrics_path = cell_out / "metrics.json"
    if status == "collected" and prev_metrics_path.is_file():
        try:
            prev = json.loads(prev_metrics_path.read_text())
            if wall_clock_s == 0.0 and isinstance(prev.get("wall_clock_s"), (int, float)):
                wall_clock_s = float(prev["wall_clock_s"])
            if exit_code is None and prev.get("exit_code") is not None:
                exit_code = int(prev["exit_code"])
        except Exception:
            pass

    if status == "collected":
        if hero_p.is_file() and sheet_p.is_file() and crops_p.is_file():
            status = "completed"
        elif hero_p.is_file():
            status = "partial"
        else:
            status = "pending"

    metrics: dict[str, Any] = {
        "ablation_name": args.name,
        "cell": cell,
        "model": cell_model(spec, args),
        "effort": cell_effort(spec, args),
        "engine": spec["engine"],
        "studio": spec["studio"],
        "harness": spec["harness"],
        "runner": spec["runner"],
        "description": spec["description"],
        "status": status,
        "old_loft_ref": args.old_ref if spec["engine"] == "old_loft" else None,
        "scene_dir": scene_dir,
        "scene_entry": scene_entry,
        "port": port if spec["studio"] == "live_studio" else None,
        "wall_clock_s": round(wall_clock_s, 2),
        "total_renders": len(pngs),
        "scene_files": scene_files,
        "total_loc": total_loc,
        "exit_code": exit_code,
        "showcase": {
            "final_hero": str(hero_p),
            "final_sheet": str(sheet_p),
            "final_crops": str(crops_p),
        },
        "showcase_present": {
            "final_hero": hero_p.is_file(),
            "final_sheet": sheet_p.is_file(),
            "final_crops": crops_p.is_file(),
        },
    }
    (cell_out / "metrics.json").write_text(json.dumps(metrics, indent=2) + "\n")
    return metrics


def ensure_old_loft_worktree(workdir: Path, wt_dir: Path, old_ref: str) -> None:
    if not wt_dir.exists():
        wt_dir.parent.mkdir(parents=True, exist_ok=True)
        print(f"[ablation] creating ephemeral old_loft worktree at {wt_dir} @ {old_ref}", flush=True)
        subprocess.run(
            ["git", "-C", str(workdir), "worktree", "add", "--detach", str(wt_dir), old_ref],
            check=True,
        )
    loft_bin = wt_dir / "target" / "lab" / "loft"
    tools_bin = wt_dir / "target" / "lab" / "loft-tools"
    env = dict(os.environ)
    env["CARGO_BUILD_JOBS"] = env.get("CARGO_BUILD_JOBS", "2")
    if not loft_bin.exists():
        print(f"[ablation] building old_loft loft-cli in {wt_dir}...", flush=True)
        subprocess.run(["tools/dev.sh", "build", "loft-cli", "--fast"], cwd=str(wt_dir), env=env, check=True)
    if not tools_bin.exists() and (wt_dir / "tools" / "loft-tools").is_dir():
        print(f"[ablation] building old_loft loft-tools in {wt_dir}...", flush=True)
        subprocess.run(["tools/dev.sh", "build", "loft-tools", "--fast"], cwd=str(wt_dir), env=env, check=True)


def snapshot_scene_dir(cell_workdir: Path, scene_dir: str, cell_out: Path) -> None:
    src = cell_workdir / scene_dir
    if not src.is_dir():
        return
    dst = cell_out / "scene_snapshot"
    if dst.exists():
        shutil.rmtree(dst)
    shutil.copytree(src, dst)


def remove_old_loft_worktree(workdir: Path, wt_dir: Path) -> None:
    if not wt_dir.exists():
        return
    print(f"[ablation] removing ephemeral old_loft worktree {wt_dir}", flush=True)
    subprocess.run(
        ["git", "-C", str(workdir), "worktree", "remove", "--force", str(wt_dir)],
        check=False,
    )


def run_codex_single_turn(
    workdir: Path,
    cell_out: Path,
    model: str,
    effort: str,
    prompt: str,
) -> tuple[int, float]:
    out_md = cell_out / "single_turn_report.md"
    log_path = cell_out / "single_turn.log"
    cmd = [
        "codex", "exec",
        "-m", model,
        "-c", f'model_reasoning_effort="{effort}"',
        "-C", str(workdir),
        "--add-dir", str(cell_out),
        "-o", str(out_md),
        "-",
    ]
    print(f"[ablation] running: {' '.join(cmd)}", flush=True)
    t0 = time.monotonic()
    proc = subprocess.run(
        cmd,
        input=prompt,
        text=True,
        cwd=str(workdir),
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
    )
    elapsed = time.monotonic() - t0
    log_path.write_text(proc.stdout or "")
    return proc.returncode, elapsed


def build_unstructured_loop_prompts(
    args: argparse.Namespace,
    brief_text: str,
    cell_workdir: Path,
    scene_dir: str,
    scene_entry: str,
    cell_out: Path,
    port: int,
) -> tuple[str, str, str]:
    """Build the 3 prompt templates for budget-matched unstructured `C_long` (`N + 2` turns).

    Turn 1 (`init`): Same brief, clean-room fairness rules, and full Loft v0.10+ live
      studio tooling as `C`/`D`, WITHOUT structured `concept`/`sculpt`/`shader`/`reflect`
      archetypes or a forced `NOTES.md` failure ledger.
    Turns 2..N+1 (`iter`): Plain identical unstructured improvement prompt across `N` turns.
    Turn N+2 (`final`): Final standardized showcase capture (`final_hero.png`, `final_sheet.png`,
      `final_crops.png`) matching all other cells.
    """
    total_turns = args.auto_steps + 2
    contract = SHOWCASE_CONTRACT.format(
        cell_out=str(cell_out),
        scene_dir=scene_dir,
        scene_entry=scene_entry,
    )
    init_prompt = f"""# Turn 01/{total_turns:02d} — Loft AAA Asset Authoring (`{args.name}`)

You are an elite AAA character/creature sculptor & look-dev technical director working in **Loft**.
You will work across `{total_turns}` turns on this asset. On this first turn, read the Loft docs/skills, author the initial modular scene inside `{scene_dir}/` (entry `{scene_entry}`), verify with `target/lab/loft check {scene_entry}`, render initial views into `{cell_out}/`, and shut down the server cleanly when done.

## Creative Concept & AAA Brief
{brief_text}

## Environment & Tooling (Full Loft v0.10+ Live Studio)
- **Workdir:** `{cell_workdir}`
- **Dedicated GPU server port:** `{port}` ONLY. Do NOT touch any other port or wrap `loft-tools serve`/`curl` in `agent-build --gpu`. Keep tiles lean (`384x384` for 3×3 brackets, `512x512` for 4-view sheets, `768x768` for `final_hero.png`), and **ALWAYS shut down port `{port}` via `curl -s -X POST http://127.0.0.1:{port}/quit` before ending EVERY turn!**
- **Full Loft v0.10+ Live Studio & Step-0 Crusher Tools available:** `stdlib/engines/studio_lookdev.loft`, `128³ VolField` (`vol_build_live(..., 128)` + `vol_draw_custom_v2` with shared 16-tap `ShadowMap` & `C¹` tricubic B-spline normals), `stdlib/lighting/gtao_gi.loft` (`gtao_gi(0.22, 0.68, 0.25)`), `stdlib/mesh/mesh.loft` (`MeshSweeps` & `MeshSheets`), `VolHairLocks`, sibling `*.wgsl` passes, `loft-tools serve {scene_entry} --port {port} --size 512x512 --out-dir {cell_out}`, `"preset": "aaa_plate"` (Front | Hero 3/4 | 90° Profile | Resin-AO Clay + auto `*_gray_thumb.png`), `POST /pick`, `POST /table`, 3×3 `"sheet"` brackets, 4× `"crop"` zooms, `POST /reload`, and `loft-tools export --glb`.
- **Docs to read:** Start with **`docs/LOFT_QUICKSTART.md`** (compact 1-page reference); consult `stdlib/INDEX.md` and `.agents/skills/sdf-character-craft/SKILL.md` only as needed.

{contract}"""

    iter_prompt = (
        "Inspect your latest render and improve the scene further until it reaches AAA quality. "
        "Render updated views and close the server when done.\n\n"
        f"(Keep edits strictly inside `{scene_dir}/` and `{cell_out}/`, use port `{port}` only, "
        f"and run `curl -s -X POST http://127.0.0.1:{port}/quit` before finishing this turn.)"
    )

    final_prompt = f"""# Final Turn ({total_turns:02d}/{total_turns:02d}) — Final Showcase Capture (`{args.name}`)

Lock your best version of `{scene_entry}` and capture the final standardized showcase deliverables into `{cell_out}/`:
1. Ensure `target/lab/loft check {scene_entry}` passes cleanly with zero errors (and save any final `VolSculptOps` / `live` params to `{scene_dir}/strokes.json`).
2. Start `loft-tools serve` on port `{port}` (loading `{scene_dir}/strokes.json` via `POST /table` with `"replace": true` if used) and render:
   - `final_hero.png` (`768×768` Hero 3/4 Beauty shot, zero burned text)
   - `final_sheet.png` (`512×512`/view 4-view turnaround: Front | Hero 3/4 | 90° Profile | Clay)
   - `final_crops.png` (`512×512`/view 2×2 close-up 4× crops of hero focal details)
3. Cleanly `POST /quit` port `{port}`, visually verify all final PNGs, and write a brief final summary to `{cell_out}/NOTES.md`."""

    return init_prompt, iter_prompt, final_prompt


def run_codex_unstructured_loop(
    args: argparse.Namespace,
    workdir: Path,
    scene_entry: str,
    cell_out: Path,
    port: int,
    asset_slug: str,
    init_prompt: str,
    iter_prompt: str,
    final_prompt: str,
) -> tuple[int, float]:
    """Run budget-matched `N + 2` unstructured Codex resume turns (NO router, NO craft archetypes)."""
    total_turns = args.auto_steps + 2
    state_path = cell_out / "loop_state.json"
    state: dict[str, Any] = {
        "mode": "unstructured_resume_loop",
        "auto_steps": args.auto_steps,
        "total_turns": total_turns,
        "name": asset_slug,
        "scene": scene_entry,
        "model": args.codex_model,
        "effort": args.codex_effort,
        "port": port,
        "session_id": None,
        "completed_steps": [],
    }
    ns = argparse.Namespace(
        model=args.codex_model,
        workdir=str(workdir),
        out_dir=str(cell_out),
    )

    t_all = time.monotonic()
    turns: list[tuple[int, str, str]] = [(1, "init", init_prompt)]
    for r in range(1, args.auto_steps + 1):
        turns.append((r + 1, "iter", iter_prompt))
    turns.append((total_turns, "final", final_prompt))

    rc = 0
    for idx, kind, prompt in turns:
        t0 = time.monotonic()
        attach = None if idx == 1 else sculpt_loop.latest_render_png(cell_out)
        turn_md = cell_out / f"turn_{idx:02d}_{kind}.md"
        turn_log = cell_out / f"turn_{idx:02d}_{kind}.log"
        (cell_out / f"turn_{idx:02d}_{kind}_prompt.md").write_text(prompt)

        rc, sid = sculpt_loop.run_codex_step(
            ns,
            state["session_id"],
            prompt,
            turn_md,
            turn_log,
            effort=args.codex_effort,
            attach_image=attach,
        )
        elapsed = round(time.monotonic() - t0, 1)
        if sid:
            state["session_id"] = sid
        state["completed_steps"].append({
            "index": idx,
            "kind": kind,
            "renders": 0,
            "elapsed_s": elapsed,
            "exit_code": rc,
            "report": str(turn_md),
            "router_reason": "unstructured_resume_turn",
            "score_estimate": None,
        })
        state_path.write_text(json.dumps(state, indent=2) + "\n")
        sculpt_loop.build_gallery_html(cell_out, asset_slug, state)
        print(
            f"[ablation] C_long turn {idx:02d}/{total_turns:02d} ({kind}) rc={rc} "
            f"elapsed={elapsed}s session={state['session_id']}",
            flush=True,
        )
        if rc != 0:
            return rc, time.monotonic() - t_all
        if idx == 1 and not state.get("session_id"):
            print("[ablation] error: failed to capture Codex session_id after C_long Turn 01", file=sys.stderr)
            return 2, time.monotonic() - t_all

    return rc, time.monotonic() - t_all


def run_codex_adaptive_loop(
    args: argparse.Namespace,
    workdir: Path,
    scene_entry: str,
    scoped_brief_path: Path,
    cell_out: Path,
    port: int,
    asset_slug: str,
) -> tuple[int, float]:
    loop_script = SCRIPT_DIR / "aaa_sculpt_loop.py"
    log_path = cell_out / "adaptive_loop.log"
    cmd = [
        sys.executable,
        str(loop_script),
        "--name", asset_slug,
        "--scene", scene_entry,
        "--brief", str(scoped_brief_path),
        "--port", str(port),
        "--out-dir", str(cell_out),
        "--workdir", str(workdir),
        "--model", args.codex_model,
        "--effort", args.codex_effort,
        "--router-effort", args.router_effort,
        "--auto-steps", str(args.auto_steps),
    ]
    print(f"[ablation] running: {' '.join(cmd)}", flush=True)
    t0 = time.monotonic()
    proc = subprocess.run(
        cmd,
        text=True,
        cwd=str(workdir),
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
    )
    elapsed = time.monotonic() - t0
    log_path.write_text(proc.stdout or "")
    return proc.returncode, elapsed


def agy_base_cmd(
    model: str,
    effort: str,
    cell_out: Path,
    conversation_id: str | None = None,
    json_schema: Path | None = None,
) -> list[str]:
    cmd = [
        "agy",
        "--print",
        "--model", model,
        "--effort", effort,
        "--mode", "auto",
        "--add-dir", str(cell_out),
        "--output-format", "json",
    ]
    if conversation_id:
        cmd.extend(["--conversation", conversation_id])
    if json_schema:
        cmd.extend(["--json-schema", str(json_schema)])
    return cmd


def extract_agy_session_id(raw_stdout: str) -> str | None:
    try:
        parsed = json.loads(raw_stdout)
        for key in ("conversation_id", "session_id", "conversationId", "sessionId"):
            val = parsed.get(key)
            if isinstance(val, str) and val.strip():
                return val.strip()
    except Exception:
        pass
    m = re.search(r'"(?:conversation_id|session_id|conversationId|sessionId)"\s*:\s*"([^"]+)"', raw_stdout)
    return m.group(1) if m else None


def emit_gemini_adaptive_templates(
    args: argparse.Namespace,
    workdir: Path,
    scene_entry: str,
    scoped_brief_text: str,
    cell_out: Path,
    port: int,
    asset_slug: str,
) -> dict[str, Any]:
    schema_path = sculpt_loop.write_router_schema(cell_out, max_renders=3)
    tmpl_dir = cell_out / "step_templates"
    tmpl_dir.mkdir(parents=True, exist_ok=True)

    ns = argparse.Namespace(
        name=asset_slug,
        scene=scene_entry,
        ref_scene="",
        ref_image="",
        port=port,
        out_dir=str(cell_out),
        workdir=str(workdir),
        max_renders_per_step=3,
    )
    total_label = f"{args.auto_steps + 2:02d}"
    concept_prompt = sculpt_loop.step_prompt(1, total_label, "concept", 2, ns, scoped_brief_text)
    concept_path = tmpl_dir / "step01_concept_prompt.md"
    concept_path.write_text(concept_prompt)

    router_tmpl = sculpt_loop.router_prompt(1, args.auto_steps, ns, [])
    router_tmpl_path = tmpl_dir / "router_prompt_template.md"
    router_tmpl_path.write_text(router_tmpl)

    step_paths: dict[str, str] = {"concept": str(concept_path)}
    for kind in ("sculpt", "shader", "reflect", "final"):
        p_text = sculpt_loop.step_prompt(
            2, total_label, kind, 2 if kind != "final" else 1, ns, scoped_brief_text,
            router_reason="<INSERT ROUTER REASON HERE>",
        )
        p_file = tmpl_dir / f"step_{kind}_template.md"
        p_file.write_text(p_text)
        step_paths[kind] = str(p_file)

    return {
        "auto_steps": args.auto_steps,
        "router_schema": str(schema_path),
        "router_prompt_template": str(router_tmpl_path),
        "step_templates": step_paths,
        "router_effort": args.router_effort,
        "step_effort": args.gemini_effort,
    }


def run_agy_single_turn(
    workdir: Path,
    cell_out: Path,
    model: str,
    effort: str,
    prompt: str,
) -> tuple[int, float]:
    log_path = cell_out / "agy_single_turn.json"
    cmd = agy_base_cmd(model, effort, cell_out) + [prompt]
    print(f"[ablation] running agy single-turn ({model}, effort={effort})...", flush=True)
    t0 = time.monotonic()
    proc = subprocess.run(cmd, text=True, cwd=str(workdir), stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    elapsed = time.monotonic() - t0
    log_path.write_text(proc.stdout or "")
    return proc.returncode, elapsed


def run_agy_adaptive_loop(
    args: argparse.Namespace,
    workdir: Path,
    scene_entry: str,
    scoped_brief_text: str,
    cell_out: Path,
    port: int,
    asset_slug: str,
) -> tuple[int, float]:
    schema_path = sculpt_loop.write_router_schema(cell_out, max_renders=3)
    ns = argparse.Namespace(
        name=asset_slug,
        scene=scene_entry,
        ref_scene="",
        ref_image="",
        port=port,
        out_dir=str(cell_out),
        workdir=str(workdir),
        max_renders_per_step=3,
    )
    state_path = cell_out / "loop_state.json"
    state: dict[str, Any] = {
        "mode": "auto",
        "auto_steps": args.auto_steps,
        "name": asset_slug,
        "scene": scene_entry,
        "model": args.gemini_model,
        "effort": args.gemini_effort,
        "router_effort": args.router_effort,
        "port": port,
        "session_id": None,
        "completed_steps": [],
    }
    total_label = f"{args.auto_steps + 2:02d}"
    t_all = time.monotonic()

    def run_step(idx: int, kind: str, renders: int, reason: str = "", score: float | None = None) -> int:
        prompt = sculpt_loop.step_prompt(idx, total_label, kind, renders, ns, scoped_brief_text, router_reason=reason)
        (cell_out / f"step_{idx:02d}_{kind}_prompt.md").write_text(prompt)
        cmd = agy_base_cmd(args.gemini_model, args.gemini_effort, cell_out, conversation_id=state["session_id"]) + [prompt]
        t0 = time.monotonic()
        proc = subprocess.run(cmd, text=True, cwd=str(workdir), stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
        elapsed = round(time.monotonic() - t0, 1)
        (cell_out / f"step_{idx:02d}_{kind}.log").write_text(proc.stdout or "")
        if not state["session_id"]:
            state["session_id"] = extract_agy_session_id(proc.stdout or "")
        state["completed_steps"].append({
            "index": idx,
            "kind": kind,
            "renders": renders,
            "elapsed_s": elapsed,
            "exit_code": proc.returncode,
            "router_reason": reason,
            "score_estimate": score,
        })
        state_path.write_text(json.dumps(state, indent=2) + "\n")
        sculpt_loop.build_gallery_html(cell_out, asset_slug, state)
        return proc.returncode

    rc = run_step(1, "concept", 2)
    if rc != 0:
        return rc, time.monotonic() - t_all

    finished_early = False
    for r in range(1, args.auto_steps + 1):
        step_idx = r + 1
        r_prompt = sculpt_loop.router_prompt(r, args.auto_steps, ns, state["completed_steps"])
        latest_png = sculpt_loop.latest_render_png(cell_out)
        if latest_png:
            r_prompt += f"\n\nInspect the latest render file at `{latest_png}` before returning JSON."
        (cell_out / f"router_r{r:02d}_prompt.md").write_text(r_prompt)
        rcmd = agy_base_cmd(
            args.gemini_model,
            args.router_effort,
            cell_out,
            conversation_id=state["session_id"],
            json_schema=schema_path,
        ) + [r_prompt]
        rproc = subprocess.run(rcmd, text=True, cwd=str(workdir), stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
        (cell_out / f"router_r{r:02d}.log").write_text(rproc.stdout or "")

        fallback_order = ["sculpt", "shader", "reflect", "sculpt", "shader"]
        kind = fallback_order[(r - 1) % len(fallback_order)]
        renders = 2
        score: float | None = None
        reason = f"Router fallback (rc={rproc.returncode})"
        try:
            outer = json.loads((rproc.stdout or "").strip())
            payload = outer.get("result", outer)
            if isinstance(payload, str):
                payload = json.loads(payload)
            if isinstance(payload, dict):
                cand_step = str(payload.get("step", "")).strip().lower()
                if cand_step in sculpt_loop.ROUTER_STEPS:
                    kind = cand_step
                renders = max(1, min(3, int(payload.get("renders", 2))))
                if isinstance(payload.get("score_estimate"), (int, float)):
                    score = float(payload["score_estimate"])
                if str(payload.get("reason", "")).strip():
                    reason = str(payload["reason"]).strip()
        except Exception:
            pass
        if kind == "final" and r == 1 and args.auto_steps > 1:
            kind = "sculpt"
            reason = f"[guardrail: round 1 needs sculpt before final] {reason}"

        rc = run_step(step_idx, kind, 1 if kind == "final" else renders, reason=reason, score=score)
        if rc != 0:
            return rc, time.monotonic() - t_all
        if kind == "final":
            finished_early = True
            break

    if not finished_early:
        rc = run_step(len(state["completed_steps"]) + 1, "final", 1, reason="Final AAA lock after adaptive rounds.")
    return rc, time.monotonic() - t_all


def main() -> int:
    ap = argparse.ArgumentParser(description="Loft AAA Controlled Ablation Harness (7-cell incl. C_long + optional A_prime)")
    ap.add_argument("--name", required=True, help="Ablation asset slug (e.g. sunken_coral_samurai)")
    ap.add_argument("--brief", required=True, help="Path to standalone concept brief .md/.txt file")
    ap.add_argument(
        "--cells",
        default="A,B,C,C_long,D,E,F",
        help="Comma-separated cells to run/prepare (default: A,B,C,C_long,D,E,F; optional A_prime)",
    )
    ap.add_argument("--out-dir", required=True, help="Root output directory for cell runs, manifests & metrics")
    ap.add_argument("--workdir", default=".", help="Current Loft repo/worktree directory (new_loft)")
    ap.add_argument(
        "--old-ref",
        default=DEFAULT_OLD_LOFT_REF,
        help=f"Git SHA/tag for old_loft baseline worktree (default: {DEFAULT_OLD_LOFT_REF[:10]})",
    )
    ap.add_argument(
        "--old-worktree-dir",
        default="",
        help="Optional path for ephemeral old_loft worktree (default: ~/git/_wt/ablation_<name>_old_loft)",
    )
    ap.add_argument("--auto-steps", type=int, default=5, help="Adaptive router rounds for cells D and F (default: 5)")
    ap.add_argument("--base-port", type=int, default=7760, help="Base HTTP port for live studio cells (default: 7760)")
    ap.add_argument("--codex-model", default="gpt-6.2-astra", help="Model for Codex cells A/B/C/D")
    ap.add_argument("--codex-effort", default="xhigh", help="Reasoning effort for Codex craft turns")
    ap.add_argument("--router-effort", default="low", help="Reasoning effort for adaptive router turns")
    ap.add_argument("--gemini-model", default="gemini-4-neon", help="Model for Gemini/AGY cells E/F/A_prime")
    ap.add_argument("--gemini-effort", default="xhigh", help="Reasoning effort for Gemini/AGY craft turns")
    ap.add_argument(
        "--execute-agy",
        action="store_true",
        help="Directly execute Gemini cells (E/F/A_prime) via `agy --print` instead of emitting agy_worker manifests",
    )
    ap.add_argument(
        "--collect-only",
        action="store_true",
        help="Refresh standardized metrics.json & ablation_manifest.json from existing cell outputs without running",
    )
    ap.add_argument("--keep-worktree", action="store_true", help="Keep ephemeral old_loft worktree after completion")
    ap.add_argument(
        "--dry-run",
        action="store_true",
        help="Emit all cell manifests, prompts, router schemas, and ablation_manifest.json without running models or git worktree",
    )
    args = ap.parse_args()

    slug = sanitize_slug(args.name)
    args.name = slug
    cells = parse_cells(args.cells)

    workdir = Path(args.workdir).resolve()
    out_dir = Path(args.out_dir).resolve()
    out_dir.mkdir(parents=True, exist_ok=True)

    brief_path = Path(args.brief)
    if not brief_path.is_file():
        raise SystemExit(f"error: brief file not found: {brief_path}")
    brief_text = brief_path.read_text()
    (out_dir / "brief_frozen.md").write_text(brief_text)

    old_wt_dir = (
        Path(args.old_worktree_dir).expanduser().resolve()
        if args.old_worktree_dir
        else (Path.home() / "git" / "_wt" / f"ablation_{slug}_old_loft")
    )

    agy_bin = shutil.which("agy")
    codex_bin = shutil.which("codex")
    needs_old_wt = (
        not args.dry_run
        and not args.collect_only
        and any(
            CELL_SPECS[c]["engine"] == "old_loft"
            and (CELL_SPECS[c]["family"] == "codex" or args.execute_agy)
            for c in cells
        )
    )
    created_old_wt = False

    all_metrics: dict[str, Any] = {}
    cell_manifests: dict[str, Any] = {}

    try:
        if needs_old_wt:
            existed_before = old_wt_dir.exists()
            ensure_old_loft_worktree(workdir, old_wt_dir, args.old_ref)
            created_old_wt = not existed_before

        for cell in cells:
            spec = CELL_SPECS[cell]
            cell_slug = cell.lower()
            asset_slug = f"ablation_{slug}_{cell_slug}"
            scene_dir = f"scenes/{asset_slug}"
            scene_entry = f"{scene_dir}/main.loft"
            port = args.base_port + int(spec["port_offset"])
            cell_workdir = old_wt_dir if spec["engine"] == "old_loft" else workdir
            cell_out = out_dir / f"cell_{cell}"
            cell_out.mkdir(parents=True, exist_ok=True)

            scoped_brief_text = build_ablation_scoped_brief(brief_text, scene_dir, scene_entry, cell_out)
            scoped_brief_path = cell_out / "brief_scoped.md"
            scoped_brief_path.write_text(scoped_brief_text)

            manifest: dict[str, Any] = {
                "ablation_name": slug,
                "cell": cell,
                "model": cell_model(spec, args),
                "effort": cell_effort(spec, args),
                "engine": spec["engine"],
                "studio": spec["studio"],
                "harness": spec["harness"],
                "runner": spec["runner"],
                "description": spec["description"],
                "workdir": str(cell_workdir),
                "old_loft_ref": args.old_ref if spec["engine"] == "old_loft" else None,
                "scene_dir": scene_dir,
                "scene_entry": scene_entry,
                "out_dir": str(cell_out),
                "port": port if spec["studio"] == "live_studio" else None,
                "brief_scoped": str(scoped_brief_path),
                "showcase_targets": {
                    "final_hero": str(cell_out / "final_hero.png"),
                    "final_sheet": str(cell_out / "final_sheet.png"),
                    "final_crops": str(cell_out / "final_crops.png"),
                },
                "cli_availability": {
                    "codex": codex_bin,
                    "agy": agy_bin,
                },
            }

            prompt_text = ""
            c_long_prompts: tuple[str, str, str] | None = None
            if spec["harness"] == "single_turn":
                prompt_text = build_single_turn_prompt(
                    cell, spec, args, brief_text, cell_workdir, scene_dir, scene_entry, cell_out, port
                )
                prompt_path = cell_out / "prompt.md"
                prompt_path.write_text(prompt_text)
                manifest["prompt_file"] = str(prompt_path)
                if spec["family"] == "gemini":
                    manifest["agy_command"] = agy_base_cmd(
                        args.gemini_model, args.gemini_effort, cell_out
                    ) + [f"@<{prompt_path}>"]
            elif spec["harness"] == "unstructured_resume_loop":
                init_p, iter_p, final_p = build_unstructured_loop_prompts(
                    args, brief_text, cell_workdir, scene_dir, scene_entry, cell_out, port
                )
                c_long_prompts = (init_p, iter_p, final_p)
                init_path = cell_out / "turn_01_init_prompt.md"
                iter_path = cell_out / "turn_iter_prompt.md"
                final_path = cell_out / "turn_final_prompt.md"
                init_path.write_text(init_p)
                iter_path.write_text(iter_p)
                final_path.write_text(final_p)
                manifest["unstructured_loop"] = {
                    "total_turns": args.auto_steps + 2,
                    "middle_iter_turns": args.auto_steps,
                    "init_prompt": str(init_path),
                    "iter_prompt": str(iter_path),
                    "final_prompt": str(final_path),
                }
            elif spec["family"] == "gemini":
                manifest["adaptive_loop"] = emit_gemini_adaptive_templates(
                    args, cell_workdir, scene_entry, scoped_brief_text, cell_out, port, asset_slug
                )
                manifest["agy_step1_command"] = agy_base_cmd(
                    args.gemini_model, args.gemini_effort, cell_out
                ) + [f"@<{manifest['adaptive_loop']['step_templates']['concept']}>"]
                manifest["agy_router_command_template"] = agy_base_cmd(
                    args.gemini_model,
                    args.router_effort,
                    cell_out,
                    conversation_id="<CONVERSATION_ID>",
                    json_schema=Path(manifest["adaptive_loop"]["router_schema"]),
                ) + ["<ROUTER_PROMPT>"]
            else:
                manifest["loop_command"] = [
                    sys.executable,
                    str(SCRIPT_DIR / "aaa_sculpt_loop.py"),
                    "--name", asset_slug,
                    "--scene", scene_entry,
                    "--brief", str(scoped_brief_path),
                    "--port", str(port),
                    "--out-dir", str(cell_out),
                    "--workdir", str(cell_workdir),
                    "--model", args.codex_model,
                    "--effort", args.codex_effort,
                    "--router-effort", args.router_effort,
                    "--auto-steps", str(args.auto_steps),
                ]

            (cell_out / "cell_manifest.json").write_text(json.dumps(manifest, indent=2) + "\n")
            cell_manifests[cell] = manifest

            if args.collect_only:
                m = collect_cell_metrics(
                    args, cell, spec, cell_workdir, scene_dir, scene_entry, cell_out, port,
                    wall_clock_s=0.0, exit_code=None, status="collected",
                )
                all_metrics[cell] = m
                print(
                    f"[ablation] collected cell {cell}: status={m['status']} renders={m['total_renders']} "
                    f"loc={m['total_loc']} hero={m['showcase_present']['final_hero']}",
                    flush=True,
                )
                continue

            if args.dry_run:
                m = collect_cell_metrics(
                    args, cell, spec, cell_workdir, scene_dir, scene_entry, cell_out, port,
                    wall_clock_s=0.0, exit_code=0, status="dry_run",
                )
                all_metrics[cell] = m
                print(
                    f"[ablation] [dry-run] cell {cell} ({spec['runner']}, {m['model']}, "
                    f"{spec['engine']}/{spec['studio']}/{spec['harness']}) -> {scene_entry} port={m['port']}",
                    flush=True,
                )
                continue

            # Create component directory only when executing
            if spec["family"] == "codex" or args.execute_agy:
                (cell_workdir / scene_dir).mkdir(parents=True, exist_ok=True)

            if spec["runner"] == "codex_exec":
                rc, elapsed = run_codex_single_turn(
                    cell_workdir, cell_out, args.codex_model, args.codex_effort, prompt_text
                )
                if spec["engine"] == "old_loft":
                    snapshot_scene_dir(cell_workdir, scene_dir, cell_out)
                status = "completed" if rc == 0 else "failed"
                m = collect_cell_metrics(
                    args, cell, spec, cell_workdir, scene_dir, scene_entry, cell_out, port,
                    wall_clock_s=elapsed, exit_code=rc, status=status,
                )
            elif spec["runner"] == "codex_unstructured_loop":
                assert c_long_prompts is not None
                rc, elapsed = run_codex_unstructured_loop(
                    args, cell_workdir, scene_entry, cell_out, port, asset_slug,
                    c_long_prompts[0], c_long_prompts[1], c_long_prompts[2],
                )
                status = "completed" if rc == 0 else "failed"
                m = collect_cell_metrics(
                    args, cell, spec, cell_workdir, scene_dir, scene_entry, cell_out, port,
                    wall_clock_s=elapsed, exit_code=rc, status=status,
                )
            elif spec["runner"] == "aaa_sculpt_loop":
                rc, elapsed = run_codex_adaptive_loop(
                    args, cell_workdir, scene_entry, scoped_brief_path, cell_out, port, asset_slug
                )
                status = "completed" if rc == 0 else "failed"
                m = collect_cell_metrics(
                    args, cell, spec, cell_workdir, scene_dir, scene_entry, cell_out, port,
                    wall_clock_s=elapsed, exit_code=rc, status=status,
                )
            elif args.execute_agy:
                if not agy_bin:
                    raise SystemExit("error: --execute-agy requested but `agy` binary not found in PATH")
                if spec["harness"] == "single_turn":
                    rc, elapsed = run_agy_single_turn(
                        cell_workdir, cell_out, args.gemini_model, args.gemini_effort, prompt_text
                    )
                else:
                    rc, elapsed = run_agy_adaptive_loop(
                        args, cell_workdir, scene_entry, scoped_brief_text, cell_out, port, asset_slug
                    )
                if spec["engine"] == "old_loft":
                    snapshot_scene_dir(cell_workdir, scene_dir, cell_out)
                status = "completed" if rc == 0 else "failed"
                m = collect_cell_metrics(
                    args, cell, spec, cell_workdir, scene_dir, scene_entry, cell_out, port,
                    wall_clock_s=elapsed, exit_code=rc, status=status,
                )
            else:
                m = collect_cell_metrics(
                    args, cell, spec, cell_workdir, scene_dir, scene_entry, cell_out, port,
                    wall_clock_s=0.0, exit_code=None, status="awaiting_agy_worker",
                )
                print(
                    f"[ablation] cell {cell} ready for agy_worker (manifest: {cell_out / 'cell_manifest.json'}). "
                    f"Re-run with --collect-only once finished, or pass --execute-agy to run via `agy` CLI.",
                    flush=True,
                )

            all_metrics[cell] = m
            print(
                f"[ablation] cell {cell} finished: status={m['status']} rc={m['exit_code']} "
                f"elapsed={m['wall_clock_s']}s renders={m['total_renders']} loc={m['total_loc']}",
                flush=True,
            )
    finally:
        if created_old_wt and not args.keep_worktree:
            remove_old_loft_worktree(workdir, old_wt_dir)

    ablation_manifest = {
        "ablation_name": slug,
        "brief_source": str(brief_path.resolve()),
        "workdir": str(workdir),
        "out_dir": str(out_dir),
        "old_loft_ref": args.old_ref,
        "old_loft_rationale": OLD_LOFT_CUTOFF_RATIONALE,
        "auto_steps": args.auto_steps,
        "base_port": args.base_port,
        "cells": cells,
        "dry_run": args.dry_run,
        "metrics": all_metrics,
        "manifests": {c: str(out_dir / f"cell_{c}" / "cell_manifest.json") for c in cells},
    }
    (out_dir / "ablation_manifest.json").write_text(json.dumps(ablation_manifest, indent=2) + "\n")
    print(f"[ablation] wrote {out_dir / 'ablation_manifest.json'} ({len(cells)} cells)", flush=True)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
