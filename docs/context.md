# Loft authoring context

Loft is a sound GPU meta-engine: one compiler + one generic `wgpu` runner; all renderers, integrators, styles, culling, mesh baking, sculpting, and motion laws are forkable `.loft`/`.wgsl` modules in `stdlib/`.

## Choose a renderer

- Loft kinds with shapes and materials → `use stdlib::engines::realtime::{Realtime}`.
- Imported meshes → `loft play model.glb` or `RasterPbr` for your own draw rows.
- HTML, orbit controls or Three.js → `loft docs web`. Loft compiles typed math and schedules GPU passes. WGSL is native shader input. A browser can load the built bundle without Node.
- Articulated mesh → `scenes/orbital_burn/fitted.loft` uses `forward_film` and `lighting::radiance_volume` for live motion. `scenes/orbital_burn/cinema.loft` uses `cinema_pathtrace` with the same mesh and finish for traced reflections, diffuse bounce and glass. Follow its README to supply geometry tables and use `--repeat open_exposure..expose_mesh=24` for a still. See `extras/loft-web` for the browser host. Build one bundle with `loft build SCENE -o view.loftb --size 1280x800 --manifest view.json`.
- Distance field with a pigment shader → `field_study` for studio light or `field_cinema` for a custom lens and world. Finish with `film_present`.
- Custom geometry and motion buffers → `realtime_aaa`. World ray hits and light callbacks → `cinema_pathtrace`.
- No texture images → fork `scenes/finish_study/main.loft`. Run `loft docs continuum-pbr-craft` to design the material and `loft docs multi-scale-material-study` to check it. For a moving field with cached wear and occluded strip lights, see `scenes/orbital_burn/beta.loft`.

Run `loft context --guide engines` (or `loft docs engines`) for required inputs and examples. Use `loft context --section engines` for signatures.

## 1. Scene & Geometry Authoring
- **Kinds & rows:** Declare `kind Name @Space (col: ty, ...)`; populate in `build { build for i in 0..n { emit Name(...) } }` or `import_table`. Column defaults (`r: m > 0m = 0.35m`) cut repetition.
- **Unified `shape(q, n)` (preferred for multi-material heroes):** Write ONE CSG+material tree inside a `kind`:

```loft
kind Badge @World (at: p3@World, r: f > 0, a: p3@World, b: p3@World) {
  shape(q, n) {
    union(0.04) {
      sphere(q - at, r) with lambert([0.35, 0.34, 0.32])
      capsule(q, a, b, 0.08) with ggx([0.12, 0.12, 0.13], 0.25, 0.0)
    }
  }
}
```

  Supports `union`, `union(k)`, `subtract`, `subtract(k)`, `intersect`, `intersect(k)` with sound Lipschitz bounds and exact material selection. Separate `trace(p)` + `material(p, n)` also works.
- **Spaces & units:** `p3@S` points, `v3@S` offsets, `d3@S` directions, `n3@S` normals, `xf@A>B` transforms; units `m`, `s`, `rad`, `deg`. Only point literals take `@S` (`[x, y, z]@S`); offsets inherit the adjacent space. Midpoint: `mix(a, b, 0.5)`. Centered shapes take `p - c` (`sphere`, `box_sdf`, `round_box`, `ellipsoid`); segment/curve shapes take `(p, a, b, ...)` (`capsule`, `round_cone`, `taper`, `bezier_taper`). Use `shell(d, half_thickness)` for thin walls (`2 * half_thickness`) and `plane_cut(p, origin, normal)` only inside `intersect`/`max`/`smax` (never bare). Divisors need `> 0`; keep surfaces finite (`round_box`, never endless planes).
- **Syntax:** `#` comments; `for i in 0..n` (`i: u`, cast via `f32(i)`/`i32(i)`); `if`/`else`, `match`, `select(f, t, cond)`; `let` (immutable), `var` (mutable); `;` separates inline statements; `array[T, N]`; GPU tables `Table<Row>` (or `[Row]`).

## 2. Materials & Styles
- Stack lobes with `+`; blend BSDFs with `mix_bsdf(a, b, t)` or `select(false_b, true_b, cond)`. Stock lobes (`lambert`, `ggx`, `coat`, `sheen`, `sss`, `film`, `emit_lobe`, `ggx_bump`, `coat_bump`, `sheen_bump`) omit trailing `(n, v, l)`; custom lobes end with `(..., n: rgb, v: rgb, l: rgb)`.
- Bump/pattern helpers: `stdlib::noise::pattern::{warped_fbm, cloth_bump, feather_bump, stone_bump, hammered_bump}` (return `v4(tilt, height)` for `*_bump` lobes). PBR recipes: `stdlib/materials/{bsdf,automotive}.loft` (`clearcoat_metallic`, `fresnel_glass_tint`, `heated_brake_rotor`, `wet_asphalt_finish`, `tire_rubber`), `stdlib/foliage/trees.loft` (`foliage_leaf`, `tree_bark`), `stdlib/styles/`.
- Import assets with `tools/fetch_cc0_packs.py` and `tools/import_{pbr_pack,mtlx,blend,shader,shadergraph,fal_patina}.py` (CC0, image maps, MaterialX, Blender, GLSL/SPIR-V/Shadertoy, Unity ShaderGraph, fal.ai). `stdlib/materials/pbr_pack` adds mips, Toksvig roughness and Heitz–Neyret untiling.
- Use extended `openpbr` (F82, coat normals/darkening, bent normals) and the `hair_marschner`, `glint_ggx` and `woven_cloth` lobes from `stdlib/materials/`.
- Choose AA per pipeline. Prevent moiré and sub-pixel shimmer on SDF edges, foliage, fences, and textures with `stdlib/textures/{bandlimit_lod,micro_filter}` and `stdlib/materials/continuum` (`strength = 0.0` bypass). Dump full recipes via `loft context --guide bandlimit` (`docs/BANDLIMIT_AND_AA.md`).

## 3. Schedules, Direct Naga Shaders & Native `.glb`
- For adaptive field sampling during lighting edits and final renders, run `loft docs bandlimit`.
- **Fork engines:** `loft fork engines/realtime my_engine.loft` (`woodblock`, `reference`, `act`, `roam`, `raster_pbr`).
- **glTF 2.0 / `.glb`:** `loft still|bench|play model.glb` runs `stdlib/engines/raster_pbr.loft` (`RasterPbr`, `RasterPbrRt` for half-res RT reflections + 2-cascade CSM, `RasterPbrInstanced` for GPU frustum/Hi-Z/LOD culling).
- **Direct Naga shaders:** Annotate `@compute(x, y, z)`, `@vertex`, or `@fragment` with `Table<Row>`, `Image<Fmt>`/`Image2D<Fmt>`/`StorageImage2D<Fmt>`, `Depth2D`, `Sampler`, `Tlas`. Schedule with `target`, `table(...)`, and `pass label reads [...] writes [...] { compute|dispatch|draw(...) }`.
- **Baking, sculpting & culling:** `stdlib/geometry/{mesh_bake,impostor}.loft` (Surface Nets & octahedral impostors), `stdlib/sculpt/{brick_field,brushes}.loft` (8×8×8 Lipschitz-certified `SculptStroke`), `stdlib/cull/cull.loft` (frustum/Hi-Z/LOD), `stdlib/lighting/csm.loft` (2-cascade CSM + Vogel PCF).

## 4. Motion Laws & Authored Checks
Write fixed-tick laws with `law step(h: Kind, dt: s) writes h.{field} { ... }` and schedule via `run_laws(step)`. Assert invariants with `check` (`loft check` fails with exit 2).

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
- Try a small study before polishing. Compare angles in clay or shader balls under two lights. Change one control, then check a fresh view. `loft docs` lists skills and guides. `loft docs studies` shows the runnable graph. For movement and frame budgets see `loft docs game-view-study`.
- `loft check|lint|show --plan` · `loft play scene.loft --watch` (sub-100 ms reload; also `.glb`) · `loft still scene.loft out.png [--aov albedo|normal]` · `loft clip|profile` · `loft bench model.glb`.
- Exit codes: 0 ok, 1 compile, 2 truth, 3 parity, 4 load, 5 usage, 6 device, 7 budget.
- Pick source scenes from the canonical hero roster and check the deprecated look-alikes. See `docs/CORE_RENDERS.md`.

## Five Silent Picture Mistakes
- **Misplaced geometry:** Verify axes, pose, and metre scale; map mirrors create fresh spaces.
- **Mismatched coverage:** Keep analytic `visible`, `trace`, and shadow proxies aligned.
- **Wrong light space:** Keep `n`, `v`, `l` in one frame and lighting linear.
- **Plastic/clay surfaces:** Keep sky-facing roughness broad under `sun_sky` or use `RasterPbr`; add shape/normal micro-structure.
- **Frozen motion:** Schedule every `law` with `run_laws` and read its columns.
