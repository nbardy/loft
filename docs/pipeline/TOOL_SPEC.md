# Loft Manipulation & Look-Dev DAG Tooling (`tools/loft-tools/`)

This specification defines the **lean, dialed-in API** of `tools/loft-tools/`: a tiny sibling workspace crate (~600 LOC) that runs a composable **DAG pipeline (`loft-tools run GRAPH.json`)** over a small set of high-ROI tools — zero `crates/` bloat, zero mini-Bazel over-engineering, zero fragile regex AST rewriters.

---

## 1. Clear Boundary

- **Core Engine (`loft` — `crates/loft-cli`):** `check`, `build`, `still`, `clip`, `play`, `context`, `inspect`.
- **Pipeline Runner (`loft-tools` — `tools/loft-tools`):**
  - Links `loft-passes`, `loft-native`, and `loft-cli` directly in-process.
  - Compiles each `(scene, overrides, aov)` **once**, initializes Metal/Vulkan **lazily** (never touches the GPU if a CPU gate fails!), caches `Loaded` GPU pipelines across steps, and supports `blake3` step skip-caching (`"cache": true`).

---

## 2. The Dialed-In 7-Tool Vocabulary

### Shipped in Wave 1 (`tools/loft-tools/`)
1. **`inspect`** *(CPU, <50 ms)* — Per-kind world AABBs, `l_max`, shadow `mm/texel`, screen `v_fill`, `clipped_edges`, pairwise AABB clearances. Optional fail-fast gates: `max_shadow_mm`, `max_l`.
2. **`slice`** *(CPU, <250 ms)* — Exact 2D colored orthographic cross-section PNGs (`plane: "x=0" | "y=1.82" | "z=0.14"`, optional `bounds`, `res`, `kinds`) evaluating both `Traced` SDFs and `Surface` triangle-plane intersections on a 5 cm / 25 cm metric grid.
3. **`render`** *(GPU, shared session + automatic exposure audit)* — One unified capture tool with 4 modes:
   - **Still** (default): single frame + `p50_luma`, `p95_luma`, `blown_white_pct`, `crushed_black_pct`, `gpu_ms` + optional `max_blown_white_pct` gate.
   - **AOV strip (`aov: ["clay", "normal", "albedo", "depth", "id", "beauty"]`)**: synthesizes a neutral studio **Clay Matcap** directly from `Normal` AOV alongside raw AOV channels.
   - **Multi-view sheet (`sheet: [{ t, set, clay }, ...]`)**: tiled contact sheet in one GPU load.
   - **Parameter sweep (`sweep: { param_a: [...], param_b: [...] }`)**: compiles once, mutates live uniforms (`set_param_word`), renders an `M×N` grid in ~0.3 s.
4. **`clip`** *(GPU, shared session)* — Multi-frame animation capture + automatic QuickTime/browser H.264 `.mp4` encoding (`libx264 -crf 17 -pix_fmt yuv420p -movflags +faststart`) + `p50_ms` / `p95_ms` + sampled exposure check.
5. **`trail`** *(CPU)* — Generates a self-contained HTML look-dev dashboard (`trail.html`) embedding all upstream PNGs, looping `.mp4` videos, gate statuses, and JSON metrics.

### Planned for Wave 2 (When Hybrid `.glb` PBR in `Vis64` Lands)
6. **`import`** *(CPU)* — `hero.glb` → `hero.gen.loft` (`Draw::Mesh` + auto-fitted exact `L = 1.00` capsule colliders + `ANCHOR_*` constants; never hand-edited).
7. **`export`** *(CPU/GPU)* — Loft SDF/`Surface` → `.glb` mesh or procedural pattern → seamless 2K PBR PNGs (`albedo`, `normal`, `roughness`, `ao`).

---

## 3. Example DAG Graph (`loft-tools run lookdev.json`)

```json
{
  "scene": "scenes/boss_heron_v13.loft",
  "out_dir": "out/boss_v14",
  "steps": [
    { "id": "xray",   "tool": "inspect", "gate": true, "args": { "t": 1.4, "max_shadow_mm": 12.0, "max_l": 1.05 } },
    { "id": "cut_x",  "tool": "slice",   "after": ["xray"], "cache": true, "args": { "plane": "x=0", "res": 384, "bounds": [-0.45, 0.55, 1.55, 2.35], "out": "slice_head_x0.png" } },
    { "id": "cut_y",  "tool": "slice",   "after": ["xray"], "cache": true, "args": { "plane": "y=1.82", "res": 384, "bounds": [-0.40, 0.40, -0.40, 0.40], "out": "slice_collar_y182.png" } },
    { "id": "aovs",   "tool": "render",  "after": ["xray"], "gate": true, "args": { "t": 1.4, "size": "640x360", "aov": ["clay", "normal", "beauty"], "max_blown_white_pct": 2.0, "out": "aov_strip.png" } },
    { "id": "views",  "tool": "render",  "after": ["aovs"], "args": { "size": "640x360", "sheet": [{ "t": 0.0 }, { "t": 1.4 }, { "t": 4.2 }, { "t": 1.4, "set": { "close_up": 1 } }], "out": "sheet.png" } },
    { "id": "idle",   "tool": "clip",    "after": ["aovs"], "args": { "frames": 120, "fps": 30, "start": 1.2, "size": "1280x720", "set": { "idle_shot": 1 }, "out": "idle.mp4" } },
    { "id": "board",  "tool": "trail",   "after": ["cut_x", "cut_y", "aovs", "views", "idle"], "args": { "out": "trail.html", "title": "Boss Heron v14 Look-Dev" } }
  ]
}
```

- Exit code `0`: all steps succeeded (`report.json` written).
- Exit code `2`: a `gate: true` step failed and cleanly short-circuited downstream steps (e.g., before touching the GPU).
- Exit code `1`: usage/compile/runtime error.
