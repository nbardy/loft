#!/usr/bin/env python3
"""
Loft AAA Iterative Sculpt & Look-Dev Loop (`tools/aaa_sculpt_loop.py`)

Drives Codex Astra 6.2 (`codex exec` + `codex exec resume <session_id>`) through
interleaved 3D craft steps in either:
  1. **Adaptive Router Mode (`--auto-steps N`)**:
     Runs `concept`, then for `N` rounds asks the model a fast, lightweight
     structured-JSON router turn (`--output-schema`) with the latest render
     attached to choose ONE of 4 steps (`sculpt`, `shader`, `reflect`, `final`)
     plus render count (`1..3`) and target bottleneck, then executes that step
     at `--effort` (default `xhigh`). Finishes with `final` automatically if not
     chosen early.
  2. **Fixed Plan Mode (`--plan ...`)**:
     Runs an explicit comma-separated `step[:renders]` schedule.

Steps:
  - `concept`: Study brief (+ optional ref scene/image) & the Loft quickstart and stdlib index, author NOTES.md & base clay
  - `sculpt`:  Live ZBrush depth-shaping (`POST /pick`, `POST /table`, 3x3 labeled brackets, 4x crops)
  - `shader`:  Material, grooming, shared ShadowMap & atmospheric look-dev brackets
  - `reflect`: Brutally honest art-director self-critique + failure log + targeted fixes
  - `final`:   Lock winning strokes, render 768px hero, 4-view sheet, diff-geom & 4x crops

Examples:
  # Adaptive self-choosing loop (defaults --scene to scenes/<name>/main.loft):
  python3 tools/aaa_sculpt_loop.py \\
    --name hero_asset \\
    --brief /path/to/hero_asset_brief.md \\
    --port 7756 \\
    --out-dir /path/to/out/hero_asset \\
    --auto-steps 5

  # Fixed deterministic plan (explicit single-file --scene remains 100% supported):
  python3 tools/aaa_sculpt_loop.py \\
    --name hero_asset \\
    --scene scenes/hero_asset.loft \\
    --brief /path/to/hero_asset_brief.md \\
    --port 7756 \\
    --out-dir /path/to/out/hero_asset \\
    --plan concept:2,sculpt:2,shader:2,reflect:2,sculpt:2,shader:1,final:1
"""

from __future__ import annotations

import argparse
import html
import json
import re
import shutil
import subprocess
import sys
import time
from pathlib import Path
from typing import Any

SESSION_RE = re.compile(r"session id:\s*([0-9a-fA-F-]{16,})")
ROUTER_STEPS = ("sculpt", "shader", "reflect", "final")


def parse_plan(plan_str: str, default_renders: int) -> list[tuple[str, int]]:
    valid = {"concept", "sculpt", "shader", "reflect", "final"}
    steps: list[tuple[str, int]] = []
    for raw in plan_str.split(","):
        tok = raw.strip()
        if not tok:
            continue
        if ":" in tok:
            kind, n_s = tok.split(":", 1)
            n = max(1, int(n_s))
        else:
            kind, n = tok, default_renders
        kind = kind.strip().lower()
        if kind not in valid:
            raise SystemExit(f"error: unknown step type `{kind}` (expected one of {sorted(valid)})")
        steps.append((kind, n))
    if not steps:
        raise SystemExit("error: --plan produced zero steps")
    return steps


def write_router_schema(out_dir: Path, max_renders: int) -> Path:
    schema_path = out_dir / "router_schema.json"
    schema = {
        "type": "object",
        "properties": {
            "step": {"type": "string", "enum": list(ROUTER_STEPS)},
            "renders": {"type": "integer", "minimum": 1, "maximum": max(1, max_renders)},
            "score_estimate": {"type": "number"},
            "reason": {"type": "string"},
        },
        "required": ["step", "renders", "score_estimate", "reason"],
        "additionalProperties": False,
    }
    schema_path.write_text(json.dumps(schema, indent=2) + "\n")
    return schema_path


def render_images(out_dir: Path) -> list[Path]:
    return sorted(
        (p for p in out_dir.glob("*") if p.is_file() and p.suffix.lower() in {".png", ".webp"}),
        key=lambda p: (p.stat().st_mtime_ns, p.name),
    )


def latest_render_png(out_dir: Path) -> Path | None:
    """The ablation runner requests lossless PNG captures explicitly."""
    return max(out_dir.glob("*.png"), key=lambda p: p.stat().st_mtime_ns, default=None)


def latest_render(out_dir: Path) -> Path | None:
    images = render_images(out_dir)
    # The server writes the gray companion after the color plate on every preset render.
    return next((p for p in reversed(images) if not p.stem.endswith("_gray_thumb")),
                images[-1] if images else None)


def build_gallery_html(out_dir: Path, name: str, state: dict[str, Any]) -> None:
    images = render_images(out_dir)
    notes_path = out_dir / "NOTES.md"
    notes_text = notes_path.read_text() if notes_path.exists() else "(NOTES.md not written yet)"

    cards = []
    for p in images:
        rel = html.escape(p.name)
        cards.append(
            f'<div class="card"><img src="{rel}" alt="{rel}"><div class="cap"><strong>{rel}</strong></div></div>'
        )
    step_rows = []
    for s in state.get("completed_steps", []):
        score_s = f"{s['score_estimate']:.1f}" if isinstance(s.get("score_estimate"), (int, float)) else "—"
        reason_s = html.escape(str(s.get("router_reason") or "—"))
        step_rows.append(
            f"<tr><td>{s['index']:02d}</td><td><code>{html.escape(s['kind'])}</code></td>"
            f"<td>{s['renders']}</td><td>{score_s}</td><td>{s['elapsed_s']:.1f}s</td>"
            f"<td>{s['exit_code']}</td><td>{reason_s}</td></tr>"
        )

    mode_s = f"auto-steps={state.get('auto_steps')}" if state.get("mode") == "auto" else "fixed-plan"
    doc = f"""<!DOCTYPE html>
<html lang="en"><head><meta charset="UTF-8"><title>{html.escape(name)} — Loft AAA Loop Gallery</title>
<style>
body{{margin:0;padding:24px 30px 60px;background:#0c1018;color:#e6edf7;font-family:-apple-system,sans-serif;line-height:1.5}}
.wrap{{max-width:1480px;margin:0 auto}}
h1{{margin:0 0 8px}} h2{{margin:28px 0 12px;border-left:3px solid #f59e0b;padding-left:10px}}
.meta{{color:#93a3bd;font-size:13px;font-family:ui-monospace,monospace}}
.grid{{display:grid;grid-template-columns:repeat(auto-fill,minmax(420px,1fr));gap:16px}}
.card{{background:#131926;border:1px solid #253047;border-radius:10px;overflow:hidden}}
.card img{{width:100%;display:block;background:#080b11}}
.cap{{padding:10px 14px;font-size:13px}}
table{{width:100%;border-collapse:collapse;background:#131926;border:1px solid #253047;font-size:13px}}
th,td{{padding:8px 12px;border-bottom:1px solid #253047;text-align:left;vertical-align:top}}
th{{background:#182133}}
pre{{background:#131926;border:1px solid #253047;border-radius:10px;padding:16px;white-space:pre-wrap;font-size:12.5px;overflow-x:auto}}
</style></head><body><div class="wrap">
<h1>{html.escape(name)} — Loft AAA Sculpt &amp; Look-Dev Loop</h1>
<p class="meta">mode={html.escape(mode_s)} model={html.escape(str(state.get('model')))} effort={html.escape(str(state.get('effort')))} session={html.escape(str(state.get('session_id')))} scene={html.escape(str(state.get('scene')))}</p>
<h2>Step Timeline</h2>
<table><thead><tr><th>#</th><th>Step</th><th>Renders</th><th>Est. Score</th><th>Elapsed</th><th>RC</th><th>Router Rationale</th></tr></thead><tbody>{''.join(step_rows)}</tbody></table>
<h2>Chronological Render Trail ({len(images)} images)</h2>
<div class="grid">{''.join(cards)}</div>
<h2>3D Craft Notes &amp; Failure Ledger (NOTES.md)</h2>
<pre>{html.escape(notes_text)}</pre>
</div></body></html>
"""
    (out_dir / "gallery.html").write_text(doc)


def scene_layout(scene: str) -> tuple[bool, str, str]:
    """Return `(is_component_dir, scope_dir, strokes_path)` for `--scene`.

    Component-directory mode activates when `--scene` lives inside a subdirectory
    under `scenes/` (e.g. `scenes/<name>/main.loft`), granting write scope to
    `scenes/<name>/*` and storing strokes at `scenes/<name>/strokes.json`.
    Single-file mode (e.g. `scenes/foo.loft`) stays 100% backward-compatible.
    """
    p = Path(scene)
    parent = p.parent
    parts = parent.parts
    is_component_dir = "scenes" in parts and parent.name != "scenes"
    if is_component_dir:
        scope_dir = parent.as_posix()
        return True, scope_dir, f"{scope_dir}/strokes.json"
    stem = p.stem
    parent_prefix = parent.as_posix() if parent != Path(".") else "scenes"
    return False, parent_prefix, f"{parent_prefix}/{stem}_strokes.json"


def shared_rules(args: argparse.Namespace) -> str:
    is_dir, scope_dir, strokes_path = scene_layout(args.scene)
    entry_name = Path(args.scene).name
    if is_dir:
        allowed = [
            f"`{scope_dir}/*` (`*.loft` component modules including `{args.scene}`, sibling `*.wgsl` shaders, `{strokes_path}`)",
            f"`{args.out_dir}/*` (WebP renders, `NOTES.md`, JSON reports)",
        ]
        if getattr(args, "allow_stdlib", False):
            allowed.append("`stdlib/*` (extract reusable SDF/material/skin/engine utilities and fork or improve meta-engines under `stdlib/engines/`, keeping existing exports backward-compatible!)")
            forbidden = "NEVER edit `crates/`, `tools/`, or ANY other `scenes/` outside `" + scope_dir + "/`."
        else:
            forbidden = f"NEVER edit `crates/`, `stdlib/`, `tools/`, or ANY files outside `{scope_dir}/` and `{args.out_dir}`."
        isolation_rule = (
            f"- **ONLY create/edit:** {', '.join(allowed)}. "
            f"{forbidden} "
            f"NEVER run `cargo build`, `git commit`, or `git checkout`."
        )
        modular_block = (
            f"\n- **Multi-File Loft Component Directory (`{scope_dir}/`):**\n"
            f"  - Organize complex creatures/scenes into clean, composable `.loft` modules inside `{scope_dir}/` "
            f"(e.g. `head.loft`, `body.loft`, `props.loft`, `materials.loft`, `{entry_name}`) instead of one giant monolithic file.\n"
            f"  - Export shared items with `pub fn`, `pub kind`, `pub struct`, or `pub schedule helper(arg = ...)` "
            f"(inlineable `pub schedule` helpers MUST declare at least one parameter, even a defaulted one), and import them via "
            f"`use self::<module>::{{...}}` (e.g. `use self::head::{{head_sdf}}`, `use self::materials::{{shade_hero}}`).\n"
            f"  - Sibling `.wgsl` files referenced in `draw(\"groom.wgsl\", ...)` or `dispatch(...)` resolve automatically next to the "
            f"`.loft` file containing that pass (inside `{scope_dir}/`). `loft check {args.scene}` and `loft-tools serve {args.scene}` "
            f"(including `POST /reload`) compile and hot-reload the entire module graph cleanly."
        )
    else:
        stem = Path(args.scene).stem
        allowed = [
            f"`{args.scene}`",
            f"`{strokes_path}`",
            f"`{scope_dir}/{stem}_*.wgsl` (e.g. `{scope_dir}/{stem}_groom.wgsl` or `{scope_dir}/{stem}_extra.wgsl`)",
            f"`{args.out_dir}/*` (WebP renders, `NOTES.md`, JSON reports)",
        ]
        if getattr(args, "allow_stdlib", False):
            allowed.append("`stdlib/*` (extract reusable SDF/material/skin/engine utilities and fork or improve meta-engines under `stdlib/engines/`, keeping existing exports backward-compatible!)")
            forbidden = f"NEVER edit `crates/`, `tools/`, or ANY other `scenes/` outside `{args.scene}`."
        else:
            forbidden = f"NEVER edit `crates/`, `stdlib/`, `tools/`, or other scenes outside those files and `{args.out_dir}`."
        isolation_rule = (
            f"- **ONLY create/edit:** {', '.join(allowed)}. "
            f"{forbidden} "
            f"NEVER run `cargo build`, `git commit`, or `git checkout`."
        )
        modular_block = ""
    return f"""## Strict Workspace & GPU Rules
- **Workdir:** `{args.workdir}`
{isolation_rule}{modular_block}
- **Dedicated GPU server port:** `{args.port}` ONLY. Write all renders and `NOTES.md` into `{args.out_dir}`.
- Start the server with `target/lab/loft-tools serve "{args.scene}" --port {args.port} --out-dir "{args.out_dir}"`. Use 384×384 tiles for brackets, 512×512 for plates, 768×768 for the final hero. End each step with `curl -fsS -X POST http://127.0.0.1:{args.port}/quit`.
- Keep the interactive server and its HTTP requests outside the exclusive GPU build lock.
- Save renders with a `.webp` output name. The server writes WebP q=95 directly. Use lossless inputs for pixel diffs.

## Loft v1.0 studio & engine craft
- Choose the right representation for the brief: either `use stdlib::engines::studio_lookdev::{{studio_lookdev}}` (with 128³ `VolField` + `MeshSweeps` / `MeshSheets` / `VolHairLocks`), OR pure analytical `Traced` SDFs + custom `.wgsl` / forked meta-engine under `stdlib/engines/` (often superior for crisp sub-millimeter anatomy, zero voxel stair-stepping, and animatable 4D continuum deformers).
- When using `VolField` / live tables, use `POST /pick` to locate rows and `POST /table` to edit them; when using analytic `Traced` + custom `.wgsl`, use `POST /reload` + `"live"` uniforms (`t`, pose, fold/shader parameters) and `"cols": 3` brackets with per-tile `"live"` overrides!
- The studio runs `stdlib/lighting/gtao_gi.loft` (3×3 bilateral GTAO and bent-normal GI), then `stdlib/lighting/local_lights.loft` (shadowed point sources, spots and emissive capsule lightbars). Put local emitters in `SceneLights`.
- For heterogeneous volumetric fog with a clear pocket, copy the studio schedule and replace its bloom presentation with `studio_vol_fog` then `studio_lut_present` from `stdlib/engines/studio_ray.loft` (cinematic split-tone 3D LUT and FXAA).
- When the brief calls for organic foliage, including leaves, fronds or ground cover, use `stdlib/materials/foliage.{{loft,wgsl}}`. Its thin-walled bifacial `LeafSurface` combines a proxy-shell macro normal (`n_macro`), Jiménez multi-bounce AO, waxy cuticle Fresnel and backlit translucency. For dense botanical or prop detail, you can seed hundreds to thousands of curved blades/sweeps in a startup GPU compute pass (see `scenes/queue6_foliage_smoke.loft`) at real-time `<15 ms` GPU framerates.
- Save live tables in the scene’s strokes JSON as a table-name-to-rows object. Replay each entry with `POST /table` as `{{"table":name,"rows":rows,"replace":true}}`. Record live parameter values in `NOTES.md` and send them as `live` on render requests.
- For posed or moving forms, see `stdlib/motion/{{lie,bundle,dcm,dcm_walker,cosserat,skin,pipeline}}.loft` and `stdlib/sdf/continuum_skin.loft` in the index.
- Send `{{"preset":"aaa_plate","out":"plate.webp"}}` to `POST /render` for labeled front, three-quarter, profile and clay views, a grayscale thumbnail and exposure metrics. Use `crop` for details, per-view `tables` or `live` in `sheet` brackets, and `POST /reload` after source edits.
- Visually inspect every image you render before deciding the next edit!"""


SHAPE_DETAIL_GUIDANCE = """## No Soft Vinyl Creatures — Raymarched + Shape/Location-Aware Detail
Put silhouette relief in raymarched `Traced` SDFs or `VolField`. Use `stdlib::sdf::shape_detail` for joint flexion creases, stepped hide and armor plates, and local nodules. Check the clay profile and confirm the derived `L` for `Traced` fields.
Drive edge wear and crevice grime by curvature, tack chafe and patina by exact contact distance, mud and dust by ground height and normal, and horn or bone relief by arc-aligned growth rings and flutes. Reserve noise for variation inside these masks. Uniform tiling on a smooth `surface(u,v)` patch reads as soft vinyl."""


def router_prompt(
    round_idx: int,
    total_rounds: int,
    args: argparse.Namespace,
    history: list[dict[str, Any]],
) -> str:
    hist_lines = [
        f"  - Step {s['index']:02d}: `{s['kind']}` ({s['renders']} renders, {s['elapsed_s']:.0f}s)"
        + (f" — {s['router_reason']}" if s.get("router_reason") else "")
        for s in history
    ]
    hist_block = "\n".join(hist_lines) if hist_lines else "  (none)"
    stdlib_note = (
        "\nNote: `--allow-stdlib` is ENABLED — you should actively extract reusable fold/deformer/material helpers into `stdlib/` "
        "and fork or improve Loft meta-engines under `stdlib/engines/` (0 LOC in `crates/`, keeping existing stdlib exports backward-compatible)."
        if getattr(args, "allow_stdlib", False)
        else ""
    )
    return f"""# Quick Adaptive Router — Decision {round_idx}/{total_rounds} (`{args.name}`)

**DO NOT run commands, start servers, or edit any files on this turn.**
Inspect your attached latest render and your current `NOTES.md` mental state, then choose **ONE** of the 4 steps below that will create the **largest single jump in AAA visual quality** right now:

1. `sculpt` — Live depth shaping (`POST /pick`, `POST /table`, analytic SDF anatomy/overhanging folds/feet/4D deformers, 3×3 brackets, 4× crops), silhouette/proportion/anatomy fixes, or geometric/stdlib restructuring.
2. `shader` — Tactile realism of the materials in the brief, 4D rest-space texture stretch/shrink & crease shading, meta-engine lighting/AA/GTAO upgrades, soft shadows, lighting drama, exposure, and atmospheric depth.
3. `reflect` — Brutal art-director self-critique, failure ledger, comparing directly against real reference photos, subtracting distracting artifacts, and targeted before-vs-after remediation of the top 3 visual flaws.
4. `final` — Lock and capture the complete final AAA showcase package (ONLY choose `final` early if your honest estimate is **>= 9.0 / 10** and no major silhouette, anatomy, fold, foot, motion, or lighting flaw remains; otherwise keep iterating!).{stdlib_note}

For a soft vinyl finish, choose `sculpt` when raymarched silhouette relief is missing, `shader` when wear and weathering ignore form or location, or `reflect` when both need a joint fix.

## Completed Steps So Far
{hist_block}

Return **strictly** a JSON object matching the schema:
- `step`: one of `"sculpt"`, `"shader"`, `"reflect"`, `"final"`
- `renders`: integer `1..{args.max_renders_per_step}` (how many focused render iterations this step needs)
- `score_estimate`: honest current 1.0–10.0 AAA score (zero grade inflation!)
- `reason`: 1–2 crisp sentences naming the exact #1 visual flaw or bottleneck this step will attack."""


def step_prompt(
    step_idx: int,
    total_label: str,
    kind: str,
    renders: int,
    args: argparse.Namespace,
    brief_text: str,
    router_reason: str = "",
) -> str:
    tag = f"step{step_idx:02d}_{kind}"
    notes = f"{args.out_dir}/NOTES.md"
    is_dir, scope_dir, strokes = scene_layout(args.scene)
    stem = Path(args.scene).stem
    entry_name = Path(args.scene).name
    focus_block = f"\n## Router Focus for This Step\n{router_reason}\n" if router_reason else ""

    discovery = (
        "\nFirst read only `docs/LOFT_QUICKSTART.md` and `stdlib/INDEX.md`, in that order. "
        "Use the recipe to start the scene and the index to find individual signatures as needed.\n"
        if step_idx == 1 else ""
    )

    if kind == "concept":
        ref_line = f"- Original reference scene to study & dramatically surpass: `{args.ref_scene}`\n" if args.ref_scene else ""
        ref_img = f"- Original reference render attached via `-i` (`{args.ref_image}`)\n" if args.ref_image else ""
        if is_dir:
            arch_plan_line = (
                f"   - Technical architecture & component module plan inside `{scope_dir}/` "
                f"(how you split the asset across composable `.loft` modules like `head.loft`, `body.loft`, `props.loft`, `materials.loft`, and `{entry_name}` via `use self::<module>::{{...}}`; "
                f"what lives in `128³ VolField` for live ZBrush depth shaping, what lives in crisp analytical `Traced` SDFs, and what lives in sibling `*.wgsl` or `VolHairLocks`)."
            )
            author_line = (
                f"2. Author clean, modular `.loft` component files inside `{scope_dir}/` "
                f"(e.g. `head.loft`, `body.loft`, `props.loft`, `materials.loft`, optional sibling `*.wgsl`, and entry `{args.scene}` importing them via `use self::<module>::{{...}}`), "
                f"then verify with `target/lab/loft check {args.scene}`."
            )
        else:
            arch_plan_line = (
                "   - Technical architecture plan (what lives in `128³ VolField` for live ZBrush depth shaping, "
                "what lives in crisp analytical `Traced` SDFs, and what lives in procedural meshes, `VolHairLocks` or sibling WGSL)."
            )
            author_line = f"2. Author `{args.scene}` (and optional `{scope_dir}/{stem}_groom.wgsl`), verify with `target/lab/loft check {args.scene}`."
        return f"""# Step {step_idx:02d}/{total_label} — CONCEPT & CLAY-FIRST BASE (`{args.name}`)
{discovery}

You are an elite AAA character/creature sculptor & look-dev technical director working in **Loft**.

## Creative Concept & AAA Brief
{brief_text}

{ref_line}{ref_img}

{shared_rules(args)}

## Deliverables for This Step ({renders} Render Iteration(s))
1. Create `{notes}` with:
   - Your AAA Art-Direction Brief (silhouette hierarchy, focal anchor, 5-pigment palette, light story, quiet-area budget, and how your sculptural massing & material contrast achieve feature-film / AAA boss quality).
{arch_plan_line}
{author_line}
3. Start `loft-tools serve` on port `{args.port}` and perform **{renders}** clay-first + beauty turnaround iteration(s) (`{tag}_r1.webp` ... `{tag}_r{renders}.webp`) using **`"preset": "aaa_plate"`** (1-call Front | Hero 3/4 | 90° Profile | Resin-AO Clay + automatic `*_gray_thumb.webp` + focal-contrast telemetry!), visually inspecting EVERY render to nail bold silhouette, massing, and framing BEFORE fine detail.
4. Append your Step {step_idx:02d} 3D learnings (what worked, what failed, next priorities) to `{notes}`, save the initial table map in `{strokes}` (use `{{}}` for no uploads), and cleanly `POST /quit` port `{args.port}`."""

    if kind == "sculpt":
        geom_edit_line = (
            f"   - If geometric changes also belong in the analytical `.loft` component modules (`{scope_dir}/*.loft`), procedural meshes (`MeshSweeps` / `MeshSheets`), or groom curves (`VolHairLocks` / `{scope_dir}/*.wgsl`), make them in the owning module/table and `POST /reload`!"
            if is_dir
            else "   - If geometric changes also belong in the analytical `.loft` base, procedural meshes (`MeshSweeps` / `MeshSheets`), or groom curves (`VolHairLocks` / `.wgsl`), make them and `POST /reload`!"
        )
        return f"""# Step {step_idx:02d}/{total_label} — LIVE ZBRUSH DEPTH SHAPING & ANATOMY SCULPT (`{args.name}`)
{discovery}

Continue directly from your previous step and `{notes}`.
Focus ruthlessly on **3D silhouette, depth shaping, sculptural planes, crevices, and micro-anatomy** using Loft's live ZBrush & procedural mesh tools!
{focus_block}
{shared_rules(args)}

{SHAPE_DETAIL_GUIDANCE}

## Deliverables for This Step ({renders} Render Iteration(s))
1. Start `loft-tools serve` on port `{args.port}`.
2. Use **`POST /pick`** (inspecting `p`, `n`, `surface`, `vis_id`, `sweep_id`, `sheet_id`, `lock_id`) across the primary focal landmarks & secondary props specified in your brief to verify world-space contact, fold overhangs, joint alignment, and/or place `VolSculptOps` / `MeshSweeps` / `MeshSheets` / `VolHairLocks` rows (`POST /table` with `"replace": true`!).
3. Run **{renders}** live sculpting iteration(s) saving `{tag}_r1.webp` ... `{tag}_r{renders}.webp`:
   - Include at least ONE **3×3 or 2×2 multi-variant live bracket** (`"cols": 3` or `2`, `"burn_labels": true`, using per-tile `"live"` overrides for analytic SDF/deformer/fold/pose parameters or `"tables": {{"VolSculptOps": ...}}` when using `VolField`) testing meaningfully different fold overhang depths, anatomy proportions, or motion poses (`t = 0, 1, 2`).
   - Include at least ONE **close-up `"crop"` + clay/diagnostic check** of the primary focal regions (shoulder/flank folds, leg/knee flexion rolls, feet/toes, horn root, gear contact) to catch carved-groove artifacts or weak silhouette planes.
{geom_edit_line}
4. Save your updated winning stroke/table recipe to `{strokes}` (or `{{}}` if pure analytic), append concrete 3D sculpting learnings (exact picked coords, what improved form vs. what created artifacts, and any `stdlib/` extractions) to `{notes}`, and cleanly `POST /quit` port `{args.port}`."""

    if kind == "shader":
        shader_target = (
            f"`{scope_dir}/*.loft` (e.g. `materials.loft`, `{entry_name}`) and sibling `{scope_dir}/*.wgsl` files"
            if is_dir
            else f"`{args.scene}` and companion `.wgsl` files"
        )
        return f"""# Step {step_idx:02d}/{total_label} — SHADER, GROOM, LIGHTING & ATMOSPHERE LOOK-DEV (`{args.name}`)
{discovery}

Continue directly from your previous step and `{notes}`.
Focus ruthlessly on **material richness, believable tactile surfaces, shared soft `ShadowMap` shadows, GPU multi-horizon `gtao_gi(...)` crevice AO + bent-normal GI, lighting drama, and atmospheric depth**—zero flat plastic, zero washed-out whites, zero muddy midtones!
{focus_block}
{shared_rules(args)}

{SHAPE_DETAIL_GUIDANCE}

## Deliverables for This Step ({renders} Render Iteration(s))
1. Upgrade shaders in {shader_target}:
   - Use the studio’s **`gtao_gi`** after opaque geometry and before local lighting, and tune Loft's **shared 16-tap world-unit `ShadowMap` soft shadows** across `VolField`, analytic SDFs, `MeshSweeps`/`MeshSheets`, and `VolHairLocks` / custom `.wgsl` passes (ensure `find_shadow_map` tightly covers the full character & casters at `2048px`!).
   - Push tactile material contrast: curvature-driven cavity darkening & edge wear (`mean_h`, `cavity`, `thickness`, `occ` from `vol_draw_custom_v2`), directional specular roughness breakup, rich warm-to-cool key/fill/rim separation, and living micro-surface detail matching every material in your brief.
2. Start `loft-tools serve` on port `{args.port}`, replay each table from `{strokes}` via `POST /table`, and run **{renders}** look-dev render iteration(s) (`{tag}_r1.webp` ... `{tag}_r{renders}.webp`):
   - Include at least ONE **3×3 labeled look-dev/lighting bracket** (`"burn_labels": true`, varying key angle/gain, rim/atmosphere, and material richness).
   - Verify exposure telemetry (`blown_white_pct == 0.0`, `crushed_black_pct <= 1.0`, clean `pass_ms`) and inspect a **grayscale thumbnail value hierarchy check** (via `"preset": "aaa_plate"` or Pillow)!
3. Append shader & lighting learnings (what elevated realism/style vs. what looked plastic or flat) to `{notes}`, and cleanly `POST /quit` port `{args.port}`."""

    if kind == "reflect":
        fix_targets = (
            f"`{scope_dir}/*.loft` / `{scope_dir}/*.wgsl` / `{strokes}`"
            if is_dir
            else f"`{args.scene}` / `.wgsl` / `{strokes}`"
        )
        return f"""# Step {step_idx:02d}/{total_label} — BRUTAL ART-DIRECTOR REFLECTION & SURGICAL REMEDIATION (`{args.name}`)
{discovery}

**STOP DEFENDING YOUR OWN WORK.** Put on the hat of a ruthless AAA Art Director (*FromSoftware / Pixar / Arcane / Sony Imageworks*) inspecting your latest renders with fresh eyes.
{focus_block}
{shared_rules(args)}

{SHAPE_DETAIL_GUIDANCE}

## Deliverables for This Step ({renders} Targeted Fix Render(s))
1. Re-read `{notes}` and visually inspect your most recent Hero, 4-view turnaround, and close-up renders.
2. Write a **Candid Critique & Failure Ledger** section in `{notes}` answering brutally:
   - Honest **1–10 score** against genuine AAA game/film concept art (no grade inflation!).
   - What STILL looks amateur, stiff, repetitive, uncanny, flat, or disconnected? Name the **Top 3 worst visual flaws** with exact locations and root causes.
   - For soft vinyl surfaces, identify which features need relief in the clay silhouette and where wear or buildup should follow anatomy, contact, gravity, or growth.
   - What did you try in earlier steps that **FAILED** or didn't move the needle, and what structural change (subtracting noise, re-proportioning silhouette, re-grooming clusters, fixing lighting contrast) will make the biggest single leap?
3. Immediately execute those surgical fixes in {fix_targets}, start `loft-tools serve` on port `{args.port}`, and run **{renders}** before-vs-after verification render(s) (`{tag}_r1.webp` ... `{tag}_r{renders}.webp`, including `"crop"` close-ups of the fixed areas and `"burn_labels": true`).
4. Visually verify the fixes actually worked (no rubber-stamping!), update `{notes}` with the verified delta, and cleanly `POST /quit` port `{args.port}`."""

    # kind == "final"
    clean_note = f" (and keep `{scope_dir}/` free of unused scratch files)" if is_dir else ""
    return f"""# Step {step_idx:02d}/{total_label} — FINAL AAA LOCK, SHOWCASE CAPTURE & LEARNINGS SYNTHESIS (`{args.name}`)
{discovery}

Lock your best sculpt, groom, shaders, and lighting for `{args.name}` and capture the definitive AAA showcase package!
{focus_block}
{shared_rules(args)}

## Final Deliverables
1. Ensure `target/lab/loft check {args.scene}` passes cleanly with zero errors and `{strokes}` contains the winning table rows{clean_note}.
2. Start `loft-tools serve` on port `{args.port}`, replay each table from `{strokes}` via `POST /table`, and render:
   - `final_hero.webp` (`768×768` Hero 3/4 Beauty Portrait/Shot)
   - `final_sheet.webp` (via `"preset": "aaa_plate"` or `512×512`/view 4-view `"burn_labels": true`: Front | Hero 3/4 | 90° Profile | Resin-AO Clay)
   - `final_inspect.webp` (`512×512`/view 4-panel `"burn_labels": true`: Beauty | Mean H | Darboux d1 | Exact Residual Delta)
   - `final_crops.webp` (`512×512`/view 2×2 `"burn_labels": true` with 4× `"crop"` close-ups of your hero focal details!)
   - `final_sheet_gray_thumb.webp` (grayscale thumbnail value-hierarchy check — emitted automatically by `"preset": "aaa_plate"` or Pillow)
   - Optional glTF 2.0 export: `target/lab/loft-tools export {args.scene} --out {args.out_dir}/{args.name}.glb --tables {strokes}` (when your scene uses `VolField`).
3. Cleanly `POST /quit` port `{args.port}` and verify port closed.
4. Visually inspect all final renders, write a concise **Final AAA Scorecard & Distilled 3D Craft Learnings** section in `{notes}` (honest 1–10 score, verified metrics `p50`/`p95`/`blown`/`gpu_ms`/`pass_ms`, and top takeaways for Loft's AAA modeling workflow), and return a crisp summary."""


def resolve_cli(name: str, fallback: str) -> str:
    return shutil.which(name) or fallback


def is_claude_model(model: str, backend: str = "auto") -> bool:
    if backend == "claude":
        return True
    if backend == "codex":
        return False
    return model.lower().startswith("claude") or "opus" in model.lower() or "fable" in model.lower()


def run_claude_step(
    args: argparse.Namespace,
    session_id: str | None,
    prompt: str,
    step_out_file: Path,
    step_log: Path,
    attach_image: Path | None = None,
    output_schema: Path | None = None,
) -> tuple[int, str | None]:
    claude_bin = resolve_cli("claude", "/Users/nicholasbardy/.local/bin/claude")
    full_prompt = prompt
    if attach_image and attach_image.exists():
        full_prompt = (
            f"IMPORTANT: First visually inspect the attached render/reference image using your Read tool at:\n"
            f"  {attach_image}\n\n"
            + prompt
        )
    if output_schema and output_schema.exists():
        schema_txt = output_schema.read_text().strip()
        full_prompt += (
            "\n\nReturn ONLY a single raw JSON object (no markdown fences, no prose) matching this schema:\n"
            + schema_txt
            + "\n"
        )
    cmd = [
        claude_bin, "-p",
        "--model", args.model,
        "--permission-mode", "bypassPermissions",
        "--output-format", "json",
    ]
    if session_id:
        cmd.extend(["--resume", session_id])
    print(f"[aaa-loop] running (claude): {' '.join(cmd)}", flush=True)
    proc = subprocess.run(
        cmd,
        input=full_prompt,
        text=True,
        cwd=str(args.workdir),
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
    )
    raw = proc.stdout or ""
    step_log.write_text(raw)
    found_sid = session_id
    result_text = raw
    try:
        # Claude JSON output is a single JSON object on stdout (may have trailing lines)
        obj = json.loads(raw.strip().splitlines()[-1]) if raw.strip() else {}
        if isinstance(obj, dict):
            if obj.get("session_id"):
                found_sid = str(obj["session_id"])
            if "result" in obj and obj["result"] is not None:
                result_text = str(obj["result"])
    except Exception:
        pass
    # If router asked for JSON, strip markdown fences cleanly
    if output_schema and output_schema.exists():
        m = re.search(r"\{.*\}", result_text, re.DOTALL)
        if m:
            result_text = m.group(0)
    step_out_file.write_text(result_text)
    return proc.returncode, found_sid


def run_codex_step(
    args: argparse.Namespace,
    session_id: str | None,
    prompt: str,
    step_out_file: Path,
    step_log: Path,
    effort: str,
    attach_image: Path | None = None,
    output_schema: Path | None = None,
) -> tuple[int, str | None]:
    if is_claude_model(args.model, getattr(args, "backend", "auto")):
        return run_claude_step(
            args, session_id, prompt, step_out_file, step_log,
            attach_image=attach_image, output_schema=output_schema,
        )
    codex_bin = resolve_cli("codex", "/Users/nicholasbardy/.bun/bin/codex")
    if session_id is None:
        cmd = [
            codex_bin, "exec",
            "--dangerously-bypass-approvals-and-sandbox",
            "-m", args.model,
            "-c", f'model_reasoning_effort="{effort}"',
            "-C", str(args.workdir),
            "--add-dir", str(args.out_dir),
            "-o", str(step_out_file),
        ]
        if output_schema and output_schema.exists():
            cmd.extend(["--output-schema", str(output_schema)])
        if attach_image and attach_image.exists():
            cmd.extend(["-i", str(attach_image)])
        cmd.append("-")
    else:
        cmd = [
            codex_bin, "exec", "resume",
            "--dangerously-bypass-approvals-and-sandbox",
            "-m", args.model,
            "-c", f'model_reasoning_effort="{effort}"',
            "-o", str(step_out_file),
        ]
        if output_schema and output_schema.exists():
            cmd.extend(["--output-schema", str(output_schema)])
        if attach_image and attach_image.exists():
            cmd.extend(["-i", str(attach_image)])
        cmd.extend([session_id, "-"])

    print(f"[aaa-loop] running: {' '.join(cmd)}", flush=True)
    proc = subprocess.run(
        cmd,
        input=prompt,
        text=True,
        cwd=str(args.workdir),
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
    )
    step_log.write_text(proc.stdout or "")
    found_sid = session_id
    if not found_sid and proc.stdout:
        m = SESSION_RE.search(proc.stdout)
        if m:
            found_sid = m.group(1)
    return proc.returncode, found_sid


def ask_router(
    args: argparse.Namespace,
    out_dir: Path,
    schema_path: Path,
    session_id: str,
    round_idx: int,
    total_rounds: int,
    history: list[dict[str, Any]],
) -> dict[str, Any]:
    r_prompt = router_prompt(round_idx, total_rounds, args, history)
    r_json = out_dir / f"router_r{round_idx:02d}.json"
    r_log = out_dir / f"router_r{round_idx:02d}.log"
    (out_dir / f"router_r{round_idx:02d}_prompt.md").write_text(r_prompt)

    t0 = time.monotonic()
    rc, _ = run_codex_step(
        args,
        session_id,
        r_prompt,
        r_json,
        r_log,
        effort=args.router_effort,
        attach_image=latest_render(out_dir),
        output_schema=schema_path,
    )
    elapsed = round(time.monotonic() - t0, 1)

    fallback_order = ["sculpt", "shader", "reflect", "sculpt", "shader"]
    fallback_step = fallback_order[(round_idx - 1) % len(fallback_order)]
    decision: dict[str, Any] = {
        "step": fallback_step,
        "renders": min(args.renders_per_step, args.max_renders_per_step),
        "score_estimate": None,
        "reason": f"Router fallback (rc={rc})",
        "router_elapsed_s": elapsed,
    }
    if rc == 0 and r_json.exists():
        raw = r_json.read_text().strip()
        try:
            parsed = json.loads(raw)
            step = str(parsed.get("step", "")).strip().lower()
            if step in ROUTER_STEPS:
                decision["step"] = step
            renders = int(parsed.get("renders", args.renders_per_step))
            decision["renders"] = max(1, min(args.max_renders_per_step, renders))
            score = parsed.get("score_estimate")
            if isinstance(score, (int, float)):
                decision["score_estimate"] = float(score)
            reason = str(parsed.get("reason", "")).strip()
            if reason:
                decision["reason"] = reason
        except Exception as exc:
            decision["reason"] = f"Router JSON parse fallback ({exc})"

    # Guardrail: don't bail to `final` before completing at least `min_rounds` adaptive passes.
    min_rounds = max(1, int(getattr(args, "min_rounds", 1)))
    if decision["step"] == "final" and round_idx <= min_rounds and total_rounds > round_idx:
        fallback_pick = ["sculpt", "shader", "reflect"][(round_idx - 1) % 3]
        decision["step"] = fallback_pick
        decision["reason"] = f"[guardrail: round {round_idx} <= min_rounds={min_rounds}, continuing with {fallback_pick}] {decision['reason']}"

    print(
        f"[aaa-loop] router round {round_idx}/{total_rounds} ({elapsed}s) -> "
        f"step={decision['step']} renders={decision['renders']} score={decision['score_estimate']} "
        f"reason={decision['reason']}",
        flush=True,
    )
    return decision


def execute_step(
    args: argparse.Namespace,
    out_dir: Path,
    state: dict[str, Any],
    state_path: Path,
    idx: int,
    total_label: str,
    kind: str,
    renders: int,
    brief_text: str,
    attach_image: Path | None = None,
    router_reason: str = "",
    score_estimate: float | None = None,
) -> int:
    t0 = time.monotonic()
    prompt = step_prompt(idx, total_label, kind, renders, args, brief_text, router_reason=router_reason)
    step_md = out_dir / f"step_{idx:02d}_{kind}.md"
    step_log = out_dir / f"step_{idx:02d}_{kind}.log"
    (out_dir / f"step_{idx:02d}_{kind}_prompt.md").write_text(prompt)

    rc, sid = run_codex_step(
        args,
        state["session_id"],
        prompt,
        step_md,
        step_log,
        effort=args.effort,
        attach_image=attach_image,
    )
    elapsed = round(time.monotonic() - t0, 1)
    if sid:
        state["session_id"] = sid
    state["completed_steps"].append({
        "index": idx,
        "kind": kind,
        "renders": renders,
        "elapsed_s": elapsed,
        "exit_code": rc,
        "report": str(step_md),
        "router_reason": router_reason,
        "score_estimate": score_estimate,
    })
    state_path.write_text(json.dumps(state, indent=2) + "\n")
    build_gallery_html(out_dir, args.name, state)
    print(
        f"[aaa-loop] step {idx:02d}/{total_label} ({kind}, {renders} renders) rc={rc} elapsed={elapsed}s session={state['session_id']}",
        flush=True,
    )
    return rc


def main() -> int:
    ap = argparse.ArgumentParser(description="Loft AAA iterative Codex resume sculpt & look-dev loop")
    ap.add_argument("--name", required=True, help="Short asset name (e.g. hero_asset)")
    ap.add_argument(
        "--scene",
        default="",
        help="Target entry scene path relative to workdir (default: scenes/<name>/main.loft; single-file scenes/<foo>.loft also supported)",
    )
    ap.add_argument("--ref-scene", default="", help="Optional original reference .loft scene path")
    ap.add_argument("--ref-image", default="", help="Optional reference image attached on Step 1")
    ap.add_argument("--brief", default="", help="Concept brief text or path to a .md/.txt file")
    ap.add_argument("--port", type=int, default=7756, help="Dedicated loft-tools serve port")
    ap.add_argument("--out-dir", required=True, help="Output directory for renders, NOTES.md, logs, gallery.html")
    ap.add_argument("--workdir", default=".", help="Loft repo/worktree directory")
    ap.add_argument("--model", default="gpt-6.2-astra", help="Model name (Codex gpt-6.2-sol/astra or Claude claude-opus-5-5)")
    ap.add_argument("--backend", default="auto", choices=["auto", "codex", "claude"], help="CLI backend (auto infers from --model)")
    ap.add_argument("--start-from-draft", action="store_true", help="Copy --ref-scene to --scene (keeping --ref-scene frozen) and start Step 1 at `reflect` on --ref-image instead of `concept`")
    ap.add_argument("--effort", default="xhigh", help="Codex reasoning effort for craft steps (default: xhigh)")
    ap.add_argument("--router-effort", default="low", help="Codex reasoning effort for quick router turns (default: low)")
    ap.add_argument(
        "--auto-steps",
        type=int,
        default=0,
        help="Adaptive router mode: run concept + N self-chosen steps (choosing 1 of sculpt/shader/reflect/final each turn) + final",
    )
    ap.add_argument("--concept-renders", type=int, default=2, help="Render iterations for Step 1 concept in --auto-steps mode")
    ap.add_argument("--max-renders-per-step", type=int, default=3, help="Max renders router may choose per step (default: 3)")
    ap.add_argument(
        "--plan",
        default="concept:2,sculpt:2,shader:2,reflect:2,sculpt:2,shader:1,final:1",
        help="Fixed comma-separated step_type[:renders] sequence (used when --auto-steps 0)",
    )
    ap.add_argument("--renders-per-step", type=int, default=2, help="Default render iterations per step")
    ap.add_argument("--allow-stdlib", action="store_true", help="Allow extracting reusable utilities into stdlib/ and improving/forking stdlib/engines/ (still forbids crates/ and tools/)")
    ap.add_argument("--min-rounds", type=int, default=1, help="Minimum adaptive router rounds before `final` is permitted (default: 1)")
    ap.add_argument("--resume-state", default="", help="Optional path to existing loop_state.json to continue")
    args = ap.parse_args()

    args.workdir = str(Path(args.workdir).resolve())
    args.out_dir = str(Path(args.out_dir).resolve())
    out_dir = Path(args.out_dir)
    out_dir.mkdir(parents=True, exist_ok=True)

    resumed_state: dict[str, Any] | None = None
    if args.resume_state and Path(args.resume_state).is_file():
        resumed_state = json.loads(Path(args.resume_state).read_text())

    if not args.scene:
        if resumed_state and resumed_state.get("scene"):
            args.scene = str(resumed_state["scene"])
        else:
            args.scene = f"scenes/{args.name}/main.loft"

    is_dir, scope_dir, _ = scene_layout(args.scene)
    if is_dir:
        (Path(args.workdir) / scope_dir).mkdir(parents=True, exist_ok=True)

    brief_text = args.brief
    if brief_text and Path(brief_text).is_file():
        brief_text = Path(brief_text).read_text()
    if not brief_text:
        brief_text = f"Elevate `{args.name}` to unmistakable AAA feature-film / game-boss quality."

    state_path = out_dir / "loop_state.json"
    ref_img_path = Path(args.ref_image) if args.ref_image else None

    # When starting from a frozen Pass-1 draft, copy --ref-scene -> --scene (never mutating Pass-1!)
    # and copy --ref-image -> out_dir/pass1_first_draft.png so the gallery and router see before/after.
    if args.start_from_draft:
        if args.ref_scene:
            src_scene = Path(args.workdir) / args.ref_scene
            dst_scene = Path(args.workdir) / args.scene
            dst_scene.parent.mkdir(parents=True, exist_ok=True)
            if src_scene.is_file() and not dst_scene.exists():
                shutil.copy2(src_scene, dst_scene)
        if ref_img_path and ref_img_path.is_file():
            seed_img = out_dir / f"step_00_pass1_draft{ref_img_path.suffix}"
            if not seed_img.exists():
                shutil.copy2(ref_img_path, seed_img)
            ref_img_path = seed_img

    if args.auto_steps > 0:
        schema_path = write_router_schema(out_dir, args.max_renders_per_step)
        if resumed_state is not None:
            state = resumed_state
        else:
            state = {
                "mode": "auto",
                "auto_steps": args.auto_steps,
                "name": args.name,
                "scene": args.scene,
                "ref_scene": args.ref_scene,
                "start_from_draft": bool(args.start_from_draft),
                "model": args.model,
                "backend": "claude" if is_claude_model(args.model, args.backend) else "codex",
                "effort": args.effort,
                "router_effort": args.router_effort,
                "port": args.port,
                "session_id": None,
                "completed_steps": [],
            }

        total_label = f"{args.auto_steps + 2:02d}"
        first_kind = "reflect" if args.start_from_draft else "concept"
        # Step 01: concept (or reflect when starting from frozen Pass-1 draft)
        if len(state["completed_steps"]) == 0:
            rc = execute_step(
                args, out_dir, state, state_path,
                idx=1, total_label=total_label, kind=first_kind,
                renders=args.concept_renders, brief_text=brief_text,
                attach_image=ref_img_path,
                router_reason=("Initial Pass-2 visual reflection on frozen Pass-1 blind first draft." if args.start_from_draft else ""),
            )
            if rc != 0:
                return rc
            if not state.get("session_id"):
                print("[aaa-loop] error: failed to capture session_id after Step 01", file=sys.stderr)
                return 2

        # Adaptive rounds 1..N (Steps 02 .. N+1)
        finished_early = any(s["kind"] == "final" for s in state["completed_steps"])
        for r in range(1, args.auto_steps + 1):
            step_idx = r + 1
            if finished_early:
                break
            if len(state["completed_steps"]) >= step_idx:
                print(f"[aaa-loop] skipping already-completed adaptive step {step_idx:02d}", flush=True)
                continue
            decision = ask_router(
                args, out_dir, schema_path, state["session_id"],
                round_idx=r, total_rounds=args.auto_steps,
                history=state["completed_steps"],
            )
            kind = decision["step"]
            renders = decision["renders"] if kind != "final" else 1
            attach = latest_render(out_dir) if kind in ("reflect", "sculpt", "shader") else None
            rc = execute_step(
                args, out_dir, state, state_path,
                idx=step_idx, total_label=total_label, kind=kind,
                renders=renders, brief_text=brief_text,
                attach_image=attach,
                router_reason=decision["reason"],
                score_estimate=decision["score_estimate"],
            )
            if rc != 0:
                return rc
            if kind == "final":
                finished_early = True
                break

        # Final lock if not chosen early
        if not finished_early:
            final_idx = len(state["completed_steps"]) + 1
            rc = execute_step(
                args, out_dir, state, state_path,
                idx=final_idx, total_label=total_label, kind="final",
                renders=1, brief_text=brief_text,
                attach_image=latest_render(out_dir),
                router_reason="Final AAA lock after completing all adaptive rounds.",
            )
            if rc != 0:
                return rc

        print(f"[aaa-loop] ADAPTIVE LOOP COMPLETE ({len(state['completed_steps'])} steps)! Gallery: {out_dir / 'gallery.html'}", flush=True)
        return 0

    # Fixed plan mode
    plan = parse_plan(args.plan, args.renders_per_step)
    if resumed_state is not None:
        state = resumed_state
    else:
        state = {
            "mode": "plan",
            "name": args.name,
            "scene": args.scene,
            "model": args.model,
            "effort": args.effort,
            "port": args.port,
            "plan": plan,
            "session_id": None,
            "completed_steps": [],
        }

    done_count = len(state["completed_steps"])
    total = len(plan)
    total_label = f"{total:02d}"

    for idx, (kind, renders) in enumerate(plan, start=1):
        if idx <= done_count:
            print(f"[aaa-loop] skipping already-completed step {idx:02d} ({kind})", flush=True)
            continue
        latest_image = ref_img_path if idx == 1 else (latest_render(out_dir) if kind == "reflect" else None)
        rc = execute_step(
            args, out_dir, state, state_path,
            idx=idx, total_label=total_label, kind=kind,
            renders=renders, brief_text=brief_text,
            attach_image=latest_image,
        )
        if rc != 0:
            return rc

    print(f"[aaa-loop] ALL {total} STEPS COMPLETE! Gallery: {out_dir / 'gallery.html'}", flush=True)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
