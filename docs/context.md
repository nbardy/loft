# Loft v0.9 Authoring Context

Loft is a general, sound GPU meta-engine: one small compiler + one generic `wgpu` runner, with every renderer, integrator, material style, culling pass, mesh baker, sculpt kernel, and motion law living as forkable `.loft`/`.wgsl` modules in `stdlib/`.

## 1. Scene & Geometry Authoring
- **Kinds & rows:** Define `kind Name @Space (col: ty, ...)` with one instance per row. Populate rows in `build { build for i in 0..n { emit Name(...) } }` or `import_table`. Default column values (`r: m > 0m = 0.35m`) and pose helper defaults cut repetition.
- **Unified `shape(q, n)` (preferred for multi-material heroes):** Write ONE CSG+material tree inside a `kind`:
  ```loft
  shape(q, n) {
    union(0.04) {
      sphere(q - at, r) with body_bsdf
      capsule(q, a, b, 0.08) with trim_bsdf
    }
  }
  ```
  Supports `union`, `union(k)`, `subtract`, `subtract(k)`, `intersect`, `intersect(k)` and compiles to sound Lipschitz bounds + exact material selection without duplicating the SDF tree. Separate `trace(p)` + `material(p, n)` remains supported for analytic/procedural scenes.
- **Spaces & units:** `p3@S` points, `v3@S` offsets, `d3@S` directions, `n3@S` normals, `xf@A>B` transforms, `m`, `s`, `rad`, `deg`. Only point literals carry `@S` (`[x, y, z]@S` or `p3(x, y, z)@S`); offsets/scales inherit the adjacent space (`at + [0, 0.2, 0]`). Midpoint is `mix(a, b, 0.5)`. Centered shapes take `p - c` (`sphere`, `box_sdf`, `round_box`, `ellipsoid`); segment shapes take `(p, a, b, ...)` (`capsule`, `round_cone`). Any field you divide by needs `> 0`. Keep every surface finite (`round_box`, never an endless plane).
- **Syntax essentials:** Comments start with `#`. Loops are `for i in 0..n { ... }` (index `i` is `u`; cast with `f32(i)` / `i32(i)`). Conditionals are `if c { a } else { b }`, `match`, or `select(false_val, true_val, cond)`. `let` binds once; `var` reassigns. Separate two statements on one line with `;`. Arrays are `array[T, N]`; typed GPU tables are `Table<Row>` (or `[Row]`).

## 2. Materials & Styles
- Stack lobes with `+` and blend BSDFs with `mix_bsdf(a, b, t)` or `select(false_b, true_b, cond)`. Builtin lobes (`lambert`, `ggx`, `coat`, `sheen`, `sss`, `film`, `emit_lobe`) take only their authored args; custom lobes end with `(..., n: rgb, v: rgb, l: rgb)`.
- Reusable PBR recipes live in `stdlib/materials/{bsdf,automotive}.loft` (`clearcoat_metallic`, `fresnel_glass_tint`, `heated_brake_rotor`, `wet_asphalt_finish`, `tire_rubber`), `stdlib/foliage/trees.loft` (`foliage_leaf`, `tree_bark`), and `stdlib/styles/`.

## 3. Schedules, Direct Naga Shaders & Native `.glb`
- **Fork stock engines:** `loft fork engines/realtime my_engine.loft` (also `woodblock`, `reference`, `act`, `roam`, `raster_pbr`).
- **Native glTF 2.0 / `.glb`:** Any `.glb`/`.gltf` renders directly via `loft still model.glb out.png`, `loft bench model.glb`, or `loft play model.glb` through `stdlib/engines/raster_pbr.loft` (`RasterPbr`, `RasterPbrRt` for half-res hardware ray-query reflections + cached 2-cascade CSM, `RasterPbrInstanced` for GPU frustum/Hi-Z/LOD culling).
- **Pure-Loft GPU shaders (Direct to Naga IR):** Annotate functions with `@compute(x, y, z)`, `@vertex`, or `@fragment` using unified `Table<Row>`, `Image<Fmt>` / `Image2D<Fmt>` / `StorageImage2D<Fmt>`, `Depth2D`, `Sampler`, and `Tlas` parameters. Schedule passes with `target Name: rgba16f view`, `table(Name, row: Row, capacity: N)`, and `pass label reads [...] writes [...] { compute(...) | dispatch(...) | draw(...) }`.
- **Procedural Baking & Sculpting:**
  - `stdlib/geometry/mesh_bake.loft` + `surface_nets.wgsl` — GPU Surface Nets SDF→triangle mesh baking (`BakeMeshSurfaceNets`).
  - `stdlib/geometry/impostor.loft` + `impostor_bake.wgsl` — octahedral impostor atlas baking.
  - `stdlib/sculpt/brick_field.loft` + `brushes.loft` + `brush_apply.wgsl` + `lipschitz_cert.wgsl` — sparse 8×8×8 Lipschitz-certified sculpt volumes (`SculptStroke`).
  - `stdlib/cull/cull.loft` + `frustum_lod.wgsl` + `hiz.wgsl` — 6-plane frustum + Hi-Z + 3-LOD GPU culling.
  - `stdlib/lighting/csm.loft` — texel-snapped 2-cascade shadow math + rotated Vogel PCF.

## 4. Motion Laws & Authored Checks
Write fixed-tick deterministic laws with `law step(h: Kind, dt: s) writes h.{field} { ... }` and schedule them with `run_laws(step)`. Verify pin drift, limb length, or contact invariants with `check` declarations (`loft check scene.loft` fails with exit code 2 if any invariant breaks).

```loft
use stdlib::sdf::solid::{sphere}
use stdlib::materials::bsdf::{lambert}
use stdlib::integrators::direct::{sun_sky}
use stdlib::sky::environment::{sky_color}

fn bands(b: Bsdf, n: rgb, v: rgb, sun: rgb, shadow: f, ao: f) -> rgb {
  let lit = sun_sky(b, n, v, sun, shadow, ao)
  floor(lit * 4.0) / 4.0
}

kind Beacon @World (at: p3@World, radius: m > 0m, phase: s = 0s) {
  shape(q, n) {
    sphere(q - at, radius) with lambert(mix([0.12, 0.22, 0.48], [0.9, 0.45, 0.1], fract(phase / 2s)))
  }
}

law tick(h: Beacon, dt: s) writes h.{phase} {
  h.phase = h.phase + dt
}

build {
  build for i in 0..3 {
    emit Beacon(at: [f32(i) * 0.8 - 0.8, 0, 0]@World, radius: 0.3m)
  }
}

schedule Print {
  run_laws(tick)
  orbit(at: [0, 0, 0]@World, radius: 3m, height: 0.5m, period: 24s, fov: 40deg)
  cull_indirect(Beacon)
  render_bundle(Vis64) { draw_indirect(Beacon) }
  tile_classify(Vis64, tile: 8)
  shade_tiles(Vis64, light: bands, sun: [0.5, 0.75, 0.35])
  tonemap_aces(ColorHdr, sky: sky_color)
}
```

## 5. Verify Look, Soundness & Speed
- `loft check scene.loft` (types, Lipschitz bounds, GPU checks) · `loft lint scene.loft` · `loft show scene.loft --plan`.
- `loft play scene.loft --watch` (3-frames-in-flight real-time loop with live sub-100 ms reload; also works on `.glb`).
- `loft still scene.loft out.png [--aov albedo|normal]` · `loft clip` · `loft profile` · `loft bench model.glb`.
- Exit codes: 0 ok, 1 compile, 2 truth, 3 parity, 4 load, 5 usage, 6 device, 7 budget.

## Five Silent Picture Mistakes
- **Misplaced geometry:** Check axes, pose direction, and metre scale in a still. Map mirrors create a fresh space; map back before mixing spaces.
- **Mismatched coverage:** Keep analytic `visible`, distance `trace`, and shadow proxies aligned.
- **Wrong light space:** Keep `n`, `v`, `l` in the same frame and lighting linear until display.
- **Plastic or clay surfaces:** Under `sun_sky`, narrow glossy lobes (< 0.6 rad) show individual sky samples as plastic dots; keep sky-facing roughness broad or use `RasterPbr` / environment reflections. Add micro-structure in shape/normals so cloth, feathers, and bark never read as flat clay.
- **Frozen motion:** Schedule every `law` with `run_laws` and read its updated columns in the pose or material.
