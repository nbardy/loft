# Writing Loft v0.10

Start with [stdlib/INDEX.md](stdlib/INDEX.md) (87-line stdlib map) and [docs/pipeline/LOFT_TOOLS_GUIDE.md](docs/pipeline/LOFT_TOOLS_GUIDE.md) (`loft-tools serve` 15 ms live sculpting & asset baking). Run `loft context` for the full catalog (`--section core|engines|motion|styles|passes|pbr|geometry|sculpt|cull`).

## Core Model
- **One row = one instance.** Declare `kind Name @Space (columns...)`, populate rows with `build for` + `emit` (or `import_table`), and put reusable math in `fn`.
- **Prefer unified `shape(q, n)`** for multi-material heroes: write ONE CSG tree (`union(k) { ... with bsdf }`, `subtract { ... }`, `intersect { ... }`) instead of duplicating `trace` and `material`.
- **Sound spaces & units:** `p3@S`, `v3@S`, `d3@S`, `n3@S`, `xf@A>B`, `m`/`s`/`rad`/`deg`. Only point literals carry `@S`. Any divisor column needs `> 0`. Keep every SDF finite (use `round_box`, never an infinite plane).
- **Unified GPU resources:** Use `Table<Row>`, `Image2D<Fmt>`, `StorageImage2D<Fmt>`, `Depth2D`, `Tlas` in `@compute`/`@vertex`/`@fragment` functions lowered directly to Naga IR.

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
- **Editable engines:** `stdlib/engines/{realtime,woodblock,reference,raster_pbr}.loft`; fork via `loft fork engines/realtime my_engine.loft`.
- **Native `.glb`/`.gltf`:** `loft still|play|bench model.glb` runs `RasterPbr`, `RasterPbrRt` (RT reflections + CSM), or `RasterPbrInstanced` (GPU frustum/Hi-Z culling in `stdlib/cull/cull.loft`).
- **VolField, gauge shading & look-dev:** `stdlib/field/` provides 96³ live residual sculpting (`vol_build_custom` + `brushes.loft`), O(1) Hessian `(H,K,d1,cavity)` shading (`vol_draw_custom`, `materials.loft`), zero-capsule cloth (`vol_cloth_custom_*`), and Bishop hair (`vol_hair_*`, `pixar_hair_*`). Light with `stdlib/lighting/{lookdev,pixar_eye}.loft` + `stdlib/post/bloom.loft`.
- **Baking, foliage & bump PBR:** `mesh_bake.loft` (Surface Nets), `impostor.loft` (8×8 octahedral LOD), `foliage/trees.loft`, `sculpt/brick_field.loft`, `sdf::solid::{taper,shell,plane_cut}`, `bsdf::{ggx,coat,sheen}_bump` + `noise::pattern::*_bump`.

## Verify Look, Soundness & Speed
1. `loft check scene.loft` — types, `@Space`, Lipschitz bounds, CPU GPU-bundle dry-run, and GPU `check` verdicts (`loft lint`, `loft show --plan`).
2. `loft-tools serve scene.loft --port 7742 --size 512x512` — zero-recompile HTTP render server (~15 ms/view live `param` nudges & 4-view `sheet`) or `loft-tools run graph.json` (`inspect`, `slice`, `aov`, `sheet`, `clip` + auto 4×2 filmstrip, `diff`, `trail`).
3. `loft play scene.loft --watch` / `loft still` / `loft clip` / `loft profile`.
4. **Look-based & Metal checks:** Inspect `aov` (`silhouette|clay|normal|beauty`) and 4-view `sheet` first. Never write `pow(neg, 2.0)` (Apple Metal returns `NaN` -> black); square explicitly (`u * u`) and clamp `pow(max(x, 1e-5), p)`.
