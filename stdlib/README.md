# Loft Standard Library

Start with **[INDEX.md](INDEX.md)** — a ≤ 120-line progressive-disclosure map of every module and its public API so humans and AI agents can find the right import in one small read without scanning 166 files (~16.9k LOC).

## Three-Tier Mental Model

| Tier | Where | When to read |
| --- | --- | --- |
| **Tier 1 — Core Authoring APIs** | `sdf/`, `field/`, `sculpt/`, `materials/`, `noise/`, `lighting/`, `sky/`, `integrators/`, `post/`, `physics/`, `geometry/`, `frames/`, `math/`, `foliage/`, `shapes/`, `cull/` | Day-to-day scene, character, material, field, and physics authoring. |
| **Tier 2 — Reference Engines, Styles & Motion** | `engines/`, `styles/`, `motion/`, `migration/` | Forking a full render schedule (`Realtime`, `Woodblock`, `Reference`, `SpectralCaustic`, `RasterPbr`), stylized shading, or articulated walkers. |
| **Tier 0 — Compiler Internals** | `core/`, `render/` | **Do not read** unless editing `crates/loft-emit` or `stdlib/engines/raster_pbr.loft`. |

For the full stdlib audit, cross-platform compute kernel tiers, and forkability/bypass guarantees, see [docs/pipeline/META_ENGINE_AND_KERNELS.md](../docs/pipeline/META_ENGINE_AND_KERNELS.md).

## Prelude & Module Imports

Every source file automatically gets `TAU`, `Sun`, `Sky`, and the stock schedule helpers `cull_indirect`, `tile_classify`, `tonemap`, and `tonemap_aces` from [core.loft](core.loft), along with bare-name exports from `sdf::solid`, `noise::value`, `materials::bsdf`, `geometry::{analytic,layout}`, `frames::transport`, `motion::solve`, `integrators::direct`, `styles::woodblock`, `lighting::emitters`, `sky::environment`, and `post::display::{paper_grain}`. Modules with `kind`, `build`, or `schedule` declarations stay opt-in:

```loft
use stdlib::engines::woodblock
use stdlib::shapes::primitives::{Capsule, GlossBead}

build {
  emit Capsule(a: [-0.4, 0, 0]@World, b: [0.4, 0, 0]@World, r: 0.16m, albedo: [0.43, 0.14, 0.05])
  emit GlossBead(c: [0, 0.26, 0]@World, r: 0.14m, albedo: [0.82, 0.60, 0.24])
}
```

- An unaliased import qualifies by its last segment; use `as` to alias, `::{a, b}` for named exports, or `::*` for all `pub` items. `self::` resolves beside the importing file.
- The compiler locates `stdlib/` at the nearest ancestor containing `Cargo.toml`. Only the entry file's anonymous `build` blocks run.
- A scene with a complete `schedule` uses it; otherwise a directly imported public engine schedule supplies the frame (`Realtime` by default). Parameterized schedules inline at each call site.
- Frame passes use `pass <name> reads [...] writes [...] { dispatch(template, entry, extent, hole: val) }` or `draw(template, vs, fs, hole: val)` to fill WGSL `{{HOLE}}` slots.

## Image-free finishes on WebGPU

[Compare four materials](../design_docs/screen_studies/finish-study.html), [write a recipe](../docs/PROCEDURAL_FINISHES.md) or copy [finish_study](engines/finish_study.loft). The [weathered_coat schedule](materials/weathered_coat.loft) computes ten slope and coverage levels. Compose [filtered edge rolls](materials/formed_surface.wgsl), [directional grain](materials/stock_grain.wgsl) and [tapered cuts](materials/scoring.wgsl) through [wear_finish](materials/weathered_coat.wgsl). [field_film](engines/field_film.loft) integrates the coating into a moving field with bounded strip shadows and a reflected receiver. The [beta scene](../scenes/orbital_burn/beta.loft) supplies the camera, emitters and material responses.

## Browser materials

In a Loft mesh pass, upload [packed alloy](materials/pack_alloy.js) and include [the WGSL reader](materials/rolled_alloy.wgsl). Use `formedAlloy` for real folded edges and fasteners, then apply `wearCoat`, `scourAlloy` and `scoreAlloy` to the same rest surface. For local reflections and bounce from posed triangles see [the schedule](lighting/radiance_volume.loft), [grid](lighting/radiance_grid.wgsl), [fill](lighting/radiance_fill.wgsl), [cone sampling](lighting/radiance_trace.wgsl) and [integration notes](../scenes/orbital_burn/fitted-lighting.md#nearby-surfaces).

[Form a sheet](mesh/pressed_sheet.js) with a curved mount for screws and latches. Test a near highlight with `metalRectangle` or `metalSphere` in the alloy shader. For a fixed strip, [bake visibility](lighting/strip_visibility.js) and [read its visible interval](lighting/strip_visibility.wgsl). See [geometry, units and shadow limits](../scenes/orbital_burn/fitted-lighting.md#lighting-a-small-fitting).

For WebGL 2 use the [rolled metal and enamel generator](materials/rolled_alloy.js), [fragment material](materials/rolled_alloy.glsl) and [anisotropic light response](materials/metal_light.glsl). See [how to bind the stock](../scenes/orbital_burn/lighting.md#orbital-light) or inspect the [live example](../design_docs/screen_studies/serenity-orbit.html). The same generator packs [Continuum rows](materials/continuum.loft) for WebGPU.

For a cockpit or vehicle interior, use `BLACKENED` and `NICKEL` for the housings and trim. Use `LEATHER` and `RUBBER` for grips, upholstery and seals. [Compare the finishes](../design_docs/screen_studies/cinema/serenity-bridge-stock.webp) or [inspect them in the pilot seat](../design_docs/screen_studies/serenity-orbit.html?view=Pilot). These four finishes use the WebGL 2 material. The WebGPU flight retains its original two stock layers.

For pitted enamel, use the [wear tile](materials/weathered_coat.js) and [wear shader](materials/weathered_coat.glsl) between rolled stock and scoring. [Compare three strengths](../design_docs/screen_studies/cinema/serenity-skin-wear.webp). For long highlights, see [the binding notes](../scenes/orbital_burn/lighting.md#exterior-close-ups) and [the native Loft strip-light example](../scenes/smoke_strip_light.loft).

For close-ups add the [scoring generator](materials/scoring.js) and [scratch and roughness shader](materials/scoring.glsl). Use the [aperture pass](post/aperture.glsl) with HDR color and camera depth. [Bind the layers](../scenes/orbital_burn/lighting.md#reuse-the-close-up-layers) or [inspect the live collar](../design_docs/screen_studies/serenity-orbit.html?view=Collar).

## GPU Bakes, Live Fields & Sculpting

- **Live `VolField` (`stdlib/field/`):** `vol_build(field: my_sdf)` bakes any compiled `.loft` SDF into a 96³ GPU volume on Frame 0, runs declarative sculpt ops + PDE smoothing, and feeds `vol_draw_scene` (Hessian `H/K/d1`, cavity, thickness), `vol_cast_shadow`, and zero-preset `vol_cloth_sim` directly from one source of truth. [field.loft](field/field.loft)
- **Surface Nets (`stdlib/geometry/mesh_bake.loft`):** `BakeMeshSurfaceNets` takes a 1-row `BakeUniform` and `(dim + 1)³` signed distances in `SdfGrid` (X fastest, `1 <= dim <= bake_dim`, default 32) and emits 32-byte `MeshVertices`, `uint32` `MeshIndices`, 20-byte `MeshIndirect` draw args, and per-tri `MeshTris`. [mesh_bake.loft](geometry/mesh_bake.loft) · [surface_nets.wgsl](geometry/surface_nets.wgsl)
- **Octahedral Impostors (`stdlib/geometry/impostor.loft`):** `BakeImpostorAtlas` renders an 8×8 grid of 32 px tiles (default 256²) storing material RGBA8 + UNORM8 octahedral normal + UNORM16 depth. [impostor.loft](geometry/impostor.loft) · [impostor_bake.wgsl](geometry/impostor_bake.wgsl)
- **Sparse Brick Sculpt (`stdlib/sculpt/`):** `SculptStroke` stamps disjoint 512-voxel `8×8×8` residual bricks (modes 0–5: add, carve, smooth, inflate, flatten, paint) and certifies brick-local trilinear Lipschitz bounds in `lipschitz_cert.wgsl`. [brick_field.loft](sculpt/brick_field.loft) · [brushes.loft](sculpt/brushes.loft) · [brush_apply.wgsl](sculpt/brush_apply.wgsl) · [lipschitz_cert.wgsl](sculpt/lipschitz_cert.wgsl)

## Fork a Renderer or Tune a Gait

Copy any engine or style module into your scene folder and redirect its `use` import:

```sh
mkdir -p scenes/harbor/ink
cp stdlib/engines/woodblock.loft scenes/harbor/render.loft
cp stdlib/styles/woodblock.loft scenes/harbor/ink/woodblock.loft
```

Change `use stdlib::styles::woodblock as ink` → `use self::ink::woodblock as ink` in `render.loft`, select `use self::render` in `scenes/harbor/main.loft`, and inspect the linked WGSL with `loft show`.

For motion gait tuning, pass `swing_lift: 0.185m` (default `0.115m`) or `crab_details: false` to `walker`, `walker_plan`, or `trunk_plan`; fork [shapes/crab.loft](shapes/crab.loft) to change the torso silhouette.

## Legacy Migration Aliases

The module loader maps `std::geom` → `geometry/{analytic,mesh,layout}` + `sdf/solid` + `frames/transport`; `std::light` → `lighting/{world,emitters}` + `sky/environment` + `integrators/direct` + `materials/bsdf`; `std::noise` → `noise/value`; and `engines/{realtime,woodblock,reference,spectral_caustic}` → `stdlib/engines/*`. `std::math`, `std::color`, and `std::quant` are language intrinsics. See [REFERENCE.md](REFERENCE.md) for the tagged legacy source index (`legacy/2026-11-19`).
