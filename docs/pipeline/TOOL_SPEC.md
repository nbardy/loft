# Loft Manipulation & Look-Dev Tooling Specification (`tools/loft-tools/`)

This document specifies the concrete design of Loft's **Data Pipeline runner** (`loft-tools`, optionally surfaced as `loft tool <name>` / `loft tool run <graph.json>`), keeping `crates/` lean (~10k LOC core) while letting authoring and look-dev tooling grow cleanly.

---

## 1. Boundary: Core `loft` vs. `loft-tools`

- **Core `loft` (`crates/loft-cli`)** stays focused on the 6 engine verbs: `check`, `build`, `still`, `clip`, `play`, `context` (plus lightweight `inspect`).
- **Pipeline tools (`tools/loft-tools/`)** is a sibling workspace crate (like `tools/loft-verify` and `tools/loft-vir`) that links `loft-parse`, `loft-passes`, `loft-native`, and `extras/loft-gltf` directly.
- Because it links the compiler and runner in-process, a multi-step pipeline graph **compiles the scene once, acquires the GPU once, and shares loaded pipelines across steps** instead of spawning 8 separate CLI processes.

---

## 2. Uniform Tool Contract

Every tool implements one small interface:

```text
Tool::run(ctx: &mut PipelineSession, step: &StepSpec) -> Result<ToolResult, ToolError>
```

Where:
- **`PipelineSession`** caches:
  - Parsed & compiled `.loft` programs (keyed by content hash + `--set` overrides)
  - Lazy GPU context (`Option<NativeGpu>`) — **never initialized if only CPU tools run, or if a CPU gate fails!**
  - Loaded `wgpu` pipelines per compiled program hash
  - Named outputs (`outputs[step_id]`) so downstream steps reference upstream files/JSON directly
- **`ToolResult`** returns:
  - `status`: `Ok` | `Warn` | `Fail` (a `Fail` on a `gate: true` step short-circuits the graph!)
  - `metrics`: structured JSON (`serde_json::Value`)
  - `artifacts`: list of written files (`.loft`, `.glb`, `.png`, `.mp4`, `.html`, `.json`)

---

## 3. The 4 Tool Classes

### Class 1 — Analyze (CPU-Only, <100 ms, Zero GPU Lock)

| Tool | Inputs | Outputs | Purpose |
| :--- | :--- | :--- | :--- |
| `inspect` | `.loft`, `t` | JSON bounds, shadow `mm/texel`, screen fill `%`, clipped edges, pairwise AABB gaps | Instant framing & frustum sanity check (already prototyped in `crates/loft-cli/src/inspect.rs`) |
| `slice` | `.loft`, planes (`x=0`, `y=2.04`, `z=0.14`), `res` | Labeled 2D colored cross-section PNG(s) + 5 cm grid + per-kind contours | Exposes floating hoods, skull profiles, and nested garment collisions on CPU via `cpu_query` / surface grid evaluation |
| `clearance` | `.loft`, kind pairs (`[(WardenCapelet, WardenDrape)]`), `min_gap_m` | Exact surface-to-surface min gap JSON + worst `(x, y, z)` point + pass/fail gate | Replaces throwaway Python collision checks with exact sampled clearance gates |
| `probe` | `.loft`, points or rays | Exact SDF distance, normal, material albedo at queried points | Surgical geometric debugging without rendering a frame |

### Class 2 — Capture (Single GPU Session)

| Tool | Inputs | Outputs | Purpose |
| :--- | :--- | :--- | :--- |
| `sheet` | `.loft`, `views` (`front`, `side`, `3q`, `back`, `top`, `closeup`), `clay: bool`, `ruler: bool`, `ref_img?` | 1 labeled multi-view contact sheet PNG | Blender Numpad `1/3/7` orthographic + perspective review in one image |
| `aov` | `.loft`, `channels` (`clay`, `normal`, `ao`, `shadow`, `albedo`, `depth`, `beauty`) | 1 horizontal strip PNG + per-channel stats (`crushed_black_pct`, `blown_white_pct`) | Separates geometry bugs from AO, shadow, albedo, and specular bugs immediately |
| `sweep` | `.loft`, 1–2 `param` arrays (e.g. `iris_emit × hood_droop`), `t`, `size` | 1 labeled `M×N` contact sheet PNG | Compiles once, mutates live uniforms, renders 12 variants in ~0.3 s |
| `lookdev` | `.loft`, `frames`, `fps`, `light_orbit: bool` | H.264 `.mp4` turntable (idle + 360° light sweep + clay→beauty wipe) | Standard VFX look-dev review clip exposing specular/normal defects |
| `clip` | `.loft`, `frames`, `fps`, `start`, `set`, `encode: h264` | H.264 `.mp4` + `meta.json` (`p50_ms`, `p95_ms`) | Fast single-session animation capture |
| `trail` | Upstream `artifacts` + `metrics` | Updated `trail.html` (version log, video players, AOVs, before/after swipe diff) | Persistent visual memory across iterations |

### Class 3 — Transform `.loft` (AST-Safe Code & Data Manipulation)

All mutating tools default to `--out <new.loft>` (or `--in-place` with an **atomic `loft check` gate** — if the modified file fails type/space/AD/Lipschitz checks, the original file is never overwritten).

| Tool | Inputs | Outputs | Purpose |
| :--- | :--- | :--- | :--- |
| `set-params` | `.loft`, `{ name: value, ... }` | Updated `.loft` with new `param` defaults | Bakes winning `sweep` or optimizer values cleanly back into source |
| `snap-ground` | `.loft`, `kinds`, `ground_y` | Updated `.loft` with adjusted `emit` Y positions | Guarantees feet/props sit flush at exact `y = 0` |
| `auto-frame` | `.loft`, `subject_kinds`, `fill_ratio`, `azimuth_deg` | Updated `.loft` with fitted `orbit(...)` | Eliminates trial-and-error camera framing |
| `fit-clearance` | `.loft`, `outer_param`, `inner_kind`, `target_gap_m` | Updated `.loft` + convergence report | Automatically adjusts a garment/shell parameter until clearance holds |

### Class 4 — Asset & Simulation Baking Pipelines (Mesh / Physics / Texture I/O)

| Tool | Inputs | Outputs | Purpose |
| :--- | :--- | :--- | :--- |
| `asset-import` | `hero.glb`, `capsules: N` | Normalized `.glb` + `hero.loft` (`Draw::Mesh` + auto-fit `L=1` SDF capsule collider + semantic anchors `ANCHOR_CROWN/NECK/SHOULDERS/GRIP`) | One-command Blender / 3D-Gen → hybrid Loft hero |
| `cloth-rest-bake` | `.loft`, `collider_fn`, `steps: 240`, `wind` | Draped rest-state `ClothNodes` binary/table + `.loft` snippet | Replaces hand-typed sine-wave cloth with physically settled gravity drape |
| `bake-mesh` | `.loft`, `kind`, `resolution` | `.glb` / `.obj` triangle mesh (Surface Nets / grid export) | Round-trip Loft SDF or `Surface` back into Blender, Unreal, or 3D printing |
| `bake-tex` | `.loft` pattern fn, `size: 2048` | Tileable `albedo.png`, `normal.png`, `roughness.png`, `ao.png` | Pre-bakes expensive multi-octave procedural materials into fast GPU textures |

---

## 4. Pipeline Graph Format (`loft tool run graph.json`)

```json
{
  "scene": "scenes/boss_heron_v13.loft",
  "out_dir": "out/boss_v14",
  "steps": [
    { "id": "xray",   "tool": "inspect",   "gate": true, "args": { "t": 1.4, "max_shadow_mm": 10.0 } },
    { "id": "cuts",   "tool": "slice",     "args": { "planes": ["x=0", "y=2.04", "y=1.82"], "res": 512 } },
    { "id": "aovs",   "tool": "aov",       "after": ["xray"], "args": { "t": 1.4, "channels": ["clay", "normal", "ao", "beauty"], "max_blown_white_pct": 1.5 } },
    { "id": "grid",   "tool": "sweep",     "after": ["xray"], "args": { "t": 1.4, "set": { "close_up": 1 }, "params": { "eye_coat": [0.02, 0.06, 0.12], "rim_gain": [2.0, 3.2, 4.5] } } },
    { "id": "views",  "tool": "sheet",     "after": ["xray"], "args": { "views": ["front", "side", "3q", "portrait"], "clay": true } },
    { "id": "report", "tool": "trail",     "after": ["cuts", "aovs", "grid", "views"] }
  ]
}
```

Execution semantics:
1. Topological sort of `steps` via `after` dependencies.
2. All CPU-only steps with no GPU ancestors run first; any `gate: true` failure exits non-zero immediately without acquiring a GPU lock.
3. GPU steps share one `NativeGpu` + compiled `Program` cache inside a single `agent-build --gpu` lock.
4. Writes `out_dir/pipeline_report.json` summarizing every step's status, timing, metrics, and artifact paths.

---

## 5. Build Order & YAGNI Discipline (Don't Over-Build!)

Build strictly in order of measured iteration speedup, verifying each tool on real scenes before adding the next:

- **Wave 1 (Immediate 5× iteration speedup — ~450 LOC):**
  1. `tools/loft-tools/` skeleton + `run <graph.json>` topological runner + shared `Program`/`NativeGpu` cache
  2. `inspect` (moved/shared from `loft-cli`) + `exposure` stats (`crushed_black_pct`, `blown_white_pct`)
  3. `slice` (CPU 2D cross-section PNGs with 5 cm grid & kind colors)
  4. `sweep` (single-compile `M×N` live `param` grid PNG)
  5. `set-params` (AST-safe `.loft` `param` updater with `loft check` verification gate)
- **Wave 2 (VFX Look-Dev & Hybrid Assets — ~600 LOC):**
  6. `sheet` (`clay` matcap + ortho multi-view) & `aov` (`clay`, `normal`, `ao`, `shadow`, `beauty` strip)
  7. `asset-import` (`.glb` → `Draw::Mesh` + auto-fitted `L = 1` SDF capsule colliders + semantic anchors)
  8. `trail` (automated HTML dashboard replacing hand-edited trail files)
- **Wave 3 (Interactive Human Co-Authoring & Heavy Bakes — only when Waves 1–2 are battle-tested):**
  9. `loft play --watch --hud` (`param` sliders + `Shift+Click` 3D world/UV coordinate picker)
  10. `cloth-rest-bake`, `bake-mesh`, `bake-tex`, `lookdev` turntable
- **Explicitly YAGNI (do NOT build now):**
  - Do NOT build a full Blender clone (no viewport mesh sculpting, no timeline keyframe editor, no node-graph GUI). Use Blender when you need a mouse-driven sculpt, and round-trip cleanly via `asset-import` / `bake-mesh`.
  - Do NOT invent a new general-purpose scripting language for pipelines; JSON (or thin `.loft` data declarations later) is readable, diffable, and trivial for both LLMs and shell scripts to emit.
