# Loft v2.1 studio quickstart

Before polishing, try [a small visual study](STUDIES.md). With the CLI built, `target/lab/loft docs` lists skills and `target/lab/loft context --guide studies` shows the examples.

## A six-line material studio

```loft
use stdlib::textures::micro_materials::{wave1_studio}

# Granite, nephrite, hammered bronze.
param specimen: f = 0.0 in 0.0..2.0
fn selected_specimen() -> f { specimen }
schedule Main { wave1_studio(selected_specimen) }
```

With `loft` on `PATH`, run `loft render scenes/smoke_micro_studio.loft --live specimen=1 --size 1200x1200 --out jade.png`. The selector photographs nephrite across a 96 mm field. Wave 2 uses the same six-line pattern with `wave2_studio` and selectors 0 through 3.

Build a specimen in roughly 60 lines of WGSL with `micro_filter`, `micro_atoms` and the `MicroSurface` contract. The studio supplies lighting and capture. For a 3D scene, `micro_atlas_baker` bakes the same evaluator once for filtered lookups in raster or path shading. [Seven runnable specimens and the atlas recipe](TEXTURE_CRAFT_GUIDE.md#seven-specimens-in-five-material-classes) · [Wave 2 scene](../scenes/smoke_micro_studio_wave2.loft)

## Large stills on a shared GPU

For expensive full-screen fragment shaders, use `loft render SCENE --band-rows 32 --size 1920x800 --out frame.webp`.
Each selected raster pass covers at most 32 rows per submission, including offscreen targets such as shadow maps.
The viewport, sampling and camera stay fixed. A 2048-square map takes 64 strips and an 800-row image takes 25.
Smaller strips reduce the work per submission and increase attachment traffic. Full textures still need to fit in memory.

Use this for single untimed stills with independent pixels and side-effect-free vertex shaders.
Compute passes run as usual. Keep timing gates, preroll and repeated ranges on the ordinary path.
Stop a batch on a GPU reset or unexpected black frame and inspect the log before resuming.

## Loft v2.1 authoring idioms

Prefer zero-hole modular WGSL and fused pointwise pipelines over legacy `{{HOLE}}` templates and `Unused*` binding stubs (deprecated for new code). See `corpus/seeds_v2/` for 10 runnable v2.1 exemplars.

- **`use wgsl` + `//@import` + `override` + `reads/writes` aliases:** Per-entry `naga::compact` strips unused globals automatically — no `Unused*` dummy stubs required.

  ```loft
  use wgsl "entry.wgsl" as fx override { GAIN: 1.45, BANDS: 6u }
  pass gen reads [FrameUniform] writes [Hdr as DstImg] {
    dispatch(fx::render_bands, Hdr, tint_mix: 0.55)
  }
  ```

- **Pointwise DAG fusion (`fuse { ... |> ... }`):** Fuses pure `fn(vec4f[, PixelCtx]) -> vec4f` stages into one pass and splits at neighborhood `@compute` barriers. Pass `--no-fuse` (or `LOFT_NO_FUSE=1`) for A/B parity checks.

  ```loft
  fuse {
    let base = Beauty |> post::expose |> post::grade
    let halo = base |> post::blur_halo
    Swapchain = (base + halo) |> post::present
  }
  ```

- **Grouped `param` structs, arrays, spaces & combinators:** Declare `param look: LookCfg = LookCfg { exposure: 1.15, rough: 0.28 }` and override fields via dotted `--live look.exposure=1.3` or `--set look.exposure=1.3`. Use `[T; N]` typed arrays, space-qualified `p3`/`v3`/`d3`/`n3(...)@Space` constructors, `with_normal(n2, bsdf)` lobe combinators, brace struct literals, and named GPU `fn` arguments.
- **Verification CLI:**

  ```sh
  loft check --json --offline scene.loft
  loft wgsl-check --forbid-holes entry.wgsl
  loft test-gpu parity.wgsl --json
  ```

## One-Shot Hero Recipe

Save this starter as `scenes/hero/main.loft`. Shape the main mass in `body`, shade it in `resin`, and emit at least one analytic caster for the shared shadow frustum.

```loft
use stdlib::engines::studio_lookdev::{studio_lookdev}

fn body(p: p3@World) -> f { length(p - [0,0,0]@World) - 0.18 }
fn resin(p: rgb, n: rgb, v: rgb, sun: rgb, geom: v4, d1: rgb, occ: v4) -> rgb {
  [0.70,0.45,0.30] * (0.18*occ.x + max(dot(n,sun),0.0)*min(occ.y,occ.z))
}
kind Stud @World (at: p3@World) {
  trace(q) = sphere(q-at,0.04)
  material(q,n) = ggx([0.82,0.54,0.18],0.3,0.8)
}
build { emit Stud(at: [0.13,0.09,0.12]@World) }
schedule Main {
  orbit(at: [0,0,0]@World, radius: 0.85m, height: 0.1m, period: 12s, fov: 38deg)
  studio_lookdev(body,resin,sun_sky,sky_color,Stud)
}
```

From the checkout root, check the scene and start the server. Give each concurrent run its own port and output directory.

```sh
tools/dev.sh build loft-tools --fast
target/lab/loft check scenes/hero/main.loft
target/lab/loft-tools serve scenes/hero/main.loft --port 7742 --size 512x512 --out-dir out/hero
```

In another terminal, capture the front, three-quarter, profile and clay views. Inspect `out/hero/plate.webp` and `plate_gray_thumb.webp` alongside the exposure and focal-contrast metrics in the reply. The `.webp` extension selects WebP q=95, method 6 (`cwebp` on PATH). Use lossless PNG for pixel diffs.

```sh
url=http://127.0.0.1:7742
curl -fsS "$url/render" -d '{"preset":"aaa_plate","size":"512x512","out":"plate.webp"}'
curl -fsS "$url/pick" -d '{"points":[[0.5,0.5]],"t":1.5}'
curl -fsS "$url/render" -d '{"preset":"aaa_plate","crop":[0.25,0.15,0.75,0.85],"out":"detail.webp"}'
```

## Sculpt, sweep, drape and groom

The studio already builds a live 128³ `VolField` across −0.35 to +0.35 m on each axis. `VolSculptOps` rows edit the field. The material callback receives the tricubic normal, `geom = (mean curvature, Gaussian curvature, cavity, thickness)`, principal direction `d1` and `occ = (AO, volume shadow, map shadow, residual distance in metres)`. Return linear HDR RGB. For metric material detail, follow the [texture craft guide](TEXTURE_CRAFT_GUIDE.md).

The studio declares the following live tables. Pack each row as consecutive groups of four floats. Units are world metres unless specified.

| Table | Capacity × floats | Groups in upload order |
| --- | --- | --- |
| `MeshSweeps` | 256 × 24 | Bézier P0/start radius, P1/end radius, P2/aspect, P3/twist (rad), flute count/amplitude/cap/material, linear RGB/roughness |
| `MeshSheets` | 64 × 28 | Top left/active, top right/flare, bottom left/pleat count, bottom right/amplitude, sag XYZ/flutter speed, scallop count/depth/collar bow/material, linear RGB/trim width |
| `VolHairLocks` | 128 × 16 | Bézier root/half-width, handle/half-thickness, handle/wave amplitude, tip/tint multiplier |

A positive first W activates each row. Negative mesh material IDs or lock tints skip shadow casting. Pick a row via `sweep_id`, `sheet_id` or `lock_id`. Upload one table per request. `replace` clears the unused tail.

```sh
curl -fsS "$url/table" -d '{"table":"MeshSweeps","replace":true,"rows":[[-0.2,0,0,0.02,-0.2,0.2,0,0.01,0,0.25,0,1,0.2,0.1,0,0,6,1,0,1,0.75,0.4,0.12,0.3]]}'
```

## Compose a custom studio schedule

For custom passes, copy the body of [studio_lookdev](../stdlib/engines/studio_lookdev.loft) into your schedule and substitute your scene's callbacks and values. The following top-level imports cover mesh, hair, lighting and the alternate finish.

```loft
use stdlib::mesh::mesh::{mesh_sweeps_shadow, mesh_sweeps_draw, mesh_sheets_shadow, mesh_sheets_draw}
use stdlib::field::field::{vol_build_live, vol_cast_shadow, vol_draw_custom_v2, vol_hair_locks_shadow, vol_hair_locks_draw}
use stdlib::lighting::gtao_gi::{gtao_gi}
use stdlib::lighting::local_lights::{local_lights_apply, local_lights_vol_apply}
use stdlib::engines::studio_ray::{studio_vol_fog, studio_lut_present}
```

1. Build the field, draw analytic visibility and call `find_shadow_map`. Add `vol_cast_shadow`, `vol_hair_locks_shadow()`, `mesh_sweeps_shadow(256)` and `mesh_sheets_shadow(64)`.
2. After analytic shading and `vol_draw_custom_v2`, call `vol_hair_locks_draw(shadow_soft: 3.2)`, `mesh_sweeps_draw(256,3.2)` and `mesh_sheets_draw(64,3.2)`. Match field bounds/resolution, mesh capacities and hair pivot/tilt across shadow and draw passes.
3. Call `gtao_gi(0.22,0.68,0.25)` for 3×3 bilateral GTAO and bent-normal GI (radius in metres, strength, bounce). Then call `local_lights_vol_apply(-0.35,-0.35,-0.35,0.35,0.35,0.35,128)` with your bake bounds and resolution. For a scene without a field, use `local_lights_apply(64,16)` (capacity, contact steps).
4. Replace the studio's final `bloom_present` call with the pair below for heterogeneous fog. Set the clear-pocket centre and radius in metres. Both passes use the same sky callback. The second reads `VolFogHdr` and presents a cinematic split-tone 3D LUT (cool shadow toe, warm highlight roll-off) and FXAA.

```loft
studio_vol_fog(sky_color, lx: 0.0, ly: 0.12, lz: 0.16, clear_r: 0.07)
studio_lut_present(sky_color, contrast: 1.08, vignette: 0.14)
```

For a lantern or emissive lightbar, pair the visible emitter with a `SceneLights` row. Pack XYZ/range, endpoint B or outward spot axis/type (0 point, 1 capsule, 2 spot), linear RGB/intensity, emitter radius/wrap/contact length/shadow flags. For spots, wrap is the outer cosine. Set bit 0 to cast shadows. Update world positions with the pose.

```sh
curl -fsS "$url/table" -d '{"table":"SceneLights","replace":true,"rows":[[0,0.12,0.16,0.56,0,0,0,0,1,0.36,0.085,0.24,0.031,0.17,0.35,1]]}'
```

## LeafSurface and the Lantern Test

Use thin-walled bifacial shading on authored leaf, fern or moss geometry. Draw both sides with `cull: none`. The [Lantern Test scene](../scenes/queue6_foliage_smoke.loft) binds the typed callbacks below. Its [fragment shader](../scenes/queue6_fronds.wgsl) compares front- and backlit tissue under matched lighting.

```loft
use stdlib::materials::foliage::{LeafSurface, broadleaf_material, build_leaf_surface, eval_leaf_direct_light, eval_leaf_ibl, foliage_chlorophyll_color, foliage_shade}
```

> **Legacy note (deprecated for new code):** `{{FOLIAGE}}` / `{{HOLE}}` template substitution and `Unused*` WGSL dummy binding stubs below are kept for backward compatibility only — prefer `use wgsl`, `//@import`, `override`, and `reads`/`writes ... as Alias` in new modules.

Place `{{FOLIAGE}}` at module scope in your sibling WGSL. In the Loft `draw(...)` arguments below, the include path is relative to `scenes/hero/main.loft`. The fragment's legacy helpers also require the `color` and `shade` bindings.

```loft
foliage: "../../stdlib/materials/foliage.wgsl", color: foliage_chlorophyll_color, shade: foliage_shade,
material: broadleaf_material, surface: build_leaf_surface, direct: eval_leaf_direct_light, ibl: eval_leaf_ibl
```

Inside your WGSL fragment, use a single coordinate space. Supply normalized view and light directions pointing away from the sheet, an anatomical frame, an outward proxy-shell normal and the rasterizer's `@builtin(front_facing)`. The surface blends the proxy into `n_macro` and carries face-specific waxy cuticle Fresnel and backlit transmission.

```wgsl
let footprint = fwidth(leaf_vein_phase(uv, half_width_ratio));
let blade = leaf_blade(uv, half_width_ratio, footprint); // two normal slopes and thickness (mm)
let s = {{SURFACE}}({{MATERIAL}}(), n_raw, across, along, n_proxy_shell, front_facing, blade, instance_jitter, view);
return {{DIRECT}}(s, view, light_dir, light_radiance) + {{IBL}}(s, sky_front, sky_back, ao);
```

Include visibility and falloff in incident radiance. Pass front/back irradiance divided by π to IBL, which applies Jiménez `multi_bounce_ao(ao, rho_d)`. For paths, the WGSL fragment also provides `sample_leaf_bsdf(s, wo, u_lobe, u_dir)` and `leaf_bsdf_pdf(s, wo, wi)`. Terminate on zero PDF.

## North Shore clearing

The [game camera](../scenes/north_shore_showcase/main.loft) and [progressive camera](../scenes/north_shore_showcase/main_4k.loft) call the same `clearing` schedule. It grows surface patches in metres from a fixed seed. A fixed-count Strauss process positions 96 stems around five foreground anchors. Change the rock, branch or fern definition in [grow.wgsl](../scenes/north_shore_showcase/grow.wgsl) to change both views.

A 64 × 64 terrain chart evolves the mobile water film, pore storage and biomass in forty explicit steps. Flux and biomass diffuse across the entire catchment, with no-flow faces at its outer boundary. Flood height, slope and exposure constrain the moss cover. Each material receives the local stores and the actual surface normal. The game camera caches static directional irradiance, then resolves contact AO and lantern lighting for the current view.

The thin-surface BSDF accepts independent front and back reflectance, an outward proxy normal, physical thickness in millimetres and wavelength-dependent extinction in inverse millimetres. `sample_slab_bsdf` returns a direction, PDF and throughput multiplier. The compatibility path `materials/foliage.wgsl` uses the same implementation. Include `materials/layers.wgsl` alone for paper, cloth or any other sheet. The legacy foliage file assembles the generic equations with the analytical botanical maps and leaf adapters and retains the original `color` and `shade` bindings. Run `python3 tools/loft-verify/foliage_compat.py --write` after editing these fragments.

The progressive engine accepts a sample schedule and film callback. The sample schedule fills `TraceBatch` with the radiance sum and count, `BatchAlbedo` with mean reflectance and mean squared luminance, and `BatchGeometry` with mean normal and depth. The film retains these statistics across batches and applies three variance-guided À-Trous passes at strides 1, 2 and 4. Each dispatch adds eight jittered finite-aperture paths per pixel in this scene. The camera matrix and eye identify an exposure. A single Loft Tools graph keeps its GPU buffers alive across captures.

From the repository root, assign the installed binary directory to `LOFT_BIN` and the destination for native intermediates to `WORK`.

```sh
"$LOFT_BIN/loft" check scenes/north_shore_showcase/main.loft
"$LOFT_BIN/loft" render scenes/north_shore_showcase/main.loft --size 1280x720 --out "$WORK/game.png"
"$LOFT_BIN/loft" profile scenes/north_shore_showcase/main.loft --size 1280x720 --warmup 24 --frames 300 --timestamps ring --json "$WORK/profile.json"
python3 tools/loft-verify/forest_bake.py --loft-tools "$LOFT_BIN/loft-tools" --work "$WORK/trace" --spp 64
```

The plate uses four 640 × 360 tiles. Run the graph from the repository root, then package the ICC-tagged q95 WebPs and score the two decoded beauty images against the five reference files.

```sh
cat > "$WORK/plate.json" <<EOF
{"scene":"$PWD/scenes/north_shore_showcase/main.loft","out_dir":"$WORK","steps":[
  {"id":"plate","tool":"render","args":{"preset":"aaa_plate","size":"640x360","out":"plate.png"}}
]}
EOF
"$LOFT_BIN/loft-tools" run "$WORK/plate.json"
python3 tools/loft-verify/forest_bundle.py --raster "$WORK" --trace "$WORK/trace" --references "$REFS" --out "$OUT" --previous "$OUT/v1"
python3 tools/loft-verify/forest_parity.py --loft-tools "$LOFT_BIN/loft-tools" --work "$WORK/parity" --out "$OUT/parity.json"
```

## Iterate and export

After source edits, reload and re-upload live rows. Export a sculpted field with a table-name-to-rows JSON object or a `VolSculptOps` row array. Find motion modules and other public APIs in the [stdlib index](../stdlib/INDEX.md).

```sh
curl -fsS "$url/reload" -d '{}'
curl -fsS "$url/quit" -d '{}'
target/lab/loft-tools export scenes/hero/main.loft --out out/hero/asset.glb --tables strokes.json
```

## Finding a failed still on Apple silicon

Each updated `loft render` writes start and finish records to
`~/Library/Logs/Loft/renders.jsonl`. Pair them by `pid` and `start_ms` (Unix milliseconds).
The log includes the argument vector, working directory, scene, output, size, elapsed
wall time in milliseconds and exit code. An unmatched start can indicate interruption.
The GPU counter covers the whole system. A change rejects the frame before saving.
If the counter is unavailable, normal renders warn and banded renders stop.
