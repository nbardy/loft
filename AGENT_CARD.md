# Writing Loft v0.9

Run `loft context` for the full authoring guide and source-generated stdlib catalog. Filter by domain with `--section core|engines|motion|styles|passes|pbr|geometry|sculpt|cull`.

## Core Model
- **One row = one instance.** Declare `kind Name @Space (columns...)`, populate rows with `build for` + `emit` (or `import_table` for binary `.lofttab`), and put reusable geometry/pose/BSDF math in `fn`.
- **Prefer unified `shape(q, n)`** inside a `kind` whenever a hero object has multiple materials: write ONE CSG tree (`union(k) { ... with bsdf }`, `subtract { ... }`, `intersect { ... }`) instead of duplicating `trace(p)` and `material(p, n)`.
- **Spaces & units are sound:** `p3@S` points, `v3@S` offsets, `d3@S` directions, `n3@S` normals, `xf@A>B` transforms, `m`/`s`/`rad`/`deg`. Only point literals carry a space (`[x, y, z]@S` or `p3(x, y, z)@S`). Any divisor column needs `> 0` (e.g. `radius: m > 0m`). Keep every SDF finite (use `round_box`, never an infinite plane).
- **Unified GPU resources:** Use `Table<Row>` (alias of `[Row]`) for typed storage buffers and `Image<Fmt>` / `Image2D<Fmt>` / `StorageImage2D<Fmt>` / `Depth2D` / `Tlas` for GPU handles in `@compute(x, y, z)`, `@vertex`, and `@fragment` functions lowered directly to Naga IR.

```loft
use stdlib::sdf::solid::{sphere, capsule}
use stdlib::materials::bsdf::{ggx, coat}

kind Relic @World (at: p3@World, r: m > 0m = 0.35m) {
  shape(q, n) {
    let base = ggx([0.10, 0.14, 0.18], 0.35, 0.85) + coat(0.8, 0.08)
    let core = ggx([0.85, 0.62, 0.18], 0.25, 0.90)
    union(0.05) {
      capsule(q, at, at + [0, 0.7, 0], r * 0.45) with base
      sphere(q - (at + [0, 0.85, 0]), r) with core
    }
  }
}

build { emit Relic(at: [0, 0, 0]@World) }
```

## Engines, PBR Assets & Stdlib
- **Stock & PBR schedules:** `stdlib/engines/{realtime,woodblock,reference,act,roam,raster_pbr}.loft` are editable Loft source. Fork any engine with `loft fork engines/realtime my_engine.loft`.
- **Native glTF 2.0 / `.glb`:** Render or benchmark any `.glb`/`.gltf` directly via `loft still model.glb out.png`, `loft bench model.glb`, or `loft play model.glb` (runs `stdlib/engines/raster_pbr.loft` on generic `loft-runner`). Use `RasterPbr`, `RasterPbrRt` (half-res hardware RT reflections + cached 2-cascade CSM), or `RasterPbrInstanced` (GPU frustum/Hi-Z/LOD culling via `stdlib/cull/cull.loft`).
- **Procedural baking & sculpting:** Bake procedural SDFs to triangle meshes with `stdlib/geometry/mesh_bake.loft` (`surface_nets.wgsl`), bake distant LOD cards with `stdlib/geometry/impostor.loft`, scatter branching trees with `stdlib/foliage/trees.loft`, and layer Lipschitz-certified voxel sculpt edits with `stdlib/sculpt/brick_field.loft` + `brushes.loft`.
- **SDF solids & bump-mapped PBR:** `stdlib::sdf::solid` provides `taper`, `bezier_taper`, `shell(d, half_thickness)` (wall `2 * half_thickness`), and `plane_cut` (clip inside `intersect`/`max`/`smax`, never bare). Pair `stdlib::materials::bsdf::{ggx_bump, coat_bump, sheen_bump}` with `stdlib::noise::pattern::{warped_fbm, cloth_bump, feather_bump, stone_bump, hammered_bump}` (`v4(tilt, height)`) for micro-relieved cloth, feathers, stone, and hammered metal.

## Verify Look, Soundness & Speed
1. `loft check scene.loft` — types, `@Space`, Lipschitz bounds, and GPU `check` verdicts; `loft lint` & `loft show --plan`.
2. `loft play scene.loft --watch` — 3-frames-in-flight live viewport loop with sub-100 ms hot-reload.
3. `loft still scene.loft shot.png` / `loft clip` / `loft profile` (or `loft bench model.glb`) — measure warmed median/p95 GPU ms.
4. **Look-based debugging:** When a material or silhouette looks wrong, render `--aov albedo` and `--aov normal` to isolate base color vs geometry normal before editing lighting or BSDFs.
