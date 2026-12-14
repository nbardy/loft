# Choosing a Loft renderer

Start with the data your scene can produce. Copy a matching example's `schedule Main` and its imports. Follow the linked schedule to see which tables and targets the caller must supply. A smoke scene demonstrates the interface. Its lighting, sample count and geometry are choices for that example.

## Pick an entry point

| What you have | What to call | Example to open |
| --- | --- | --- |
| Populated Loft kinds with shapes and materials | [`Realtime`](../stdlib/engines/realtime.loft) derives drawables and casters from the scene. [`RealtimeMatched`](../stdlib/engines/realtime_matched.loft) pairs raster visibility with secondary world queries. | [Lantern](../scenes/v09/01_hero_shape.loft) |
| Mesh draw rows, textures and camera transforms | [`RasterPbr`, `RasterPbrRt`, `RasterPbrInstanced`](../stdlib/engines/raster_pbr.loft) use the PBR frame, draw and vertex layouts. | [PBR schedule](../scenes/v09/03_pbr_glb_schedule.loft) · [Instances](../scenes/v09/07_gpu_cull_instanced.loft) |
| A field function returning distance and region, plus a pigment shader | [`field_study` or `field_cinema`](../stdlib/render/field_study.loft) writes linear `ColorHdr`. The latter takes a lens and world shader. Follow it with [`film_present`](../stdlib/render/bloom_kawase.loft). | [Serenity](../scenes/serenity/main.loft) · [Character](../scenes/uruk_hai/main.loft) |
| A custom geometry pass with previous-frame correspondence | [`realtime_aaa`](../stdlib/engines/realtime_aaa.loft) expects `AaaGuide`, `AaaSurface`, `AaaDirect` and `AaaMotion`. Supply the medium and lights too. | [Courtyard](../scenes/smoke_realtime_aaa.loft) |
| World-space ray hits, materials, lights, sky and extinction | [`cinema_pathtrace`](../stdlib/engines/cinema_pathtrace.loft) accumulates separate diffuse and glossy estimates. Set `pixels` to cover the frame. Supply a custom `sample_pass` to bind extra resources. | [Lantern exposure](../scenes/smoke_cinema_pathtrace.loft) · [World callbacks](../scenes/smoke_cinema_pathtrace.wgsl) |
| Your own transport producing radiance, albedo and geometry batches | [`studio_pathtrace_4k(sample_pass,film)`](../stdlib/engines/studio_pathtrace_4k.loft) accumulates the batches and runs three filter passes. | [Original North Shore showcase](../scenes/north_shore_showcase/main_4k.loft) |
| Static quads and instanced prototypes for two views | [`build_dual_tlas`](../stdlib/engines/dual_tlas_engine.loft) builds a shared hierarchy. Choose `realtime_tlas_pass` or `cinema_tlas_pass`. The material callback returns diffuse albedo and emission. | [Two renderers on one tree](../scenes/smoke_dual_tlas_engine.loft) · [Patch callbacks](../scenes/smoke_dual_tlas_engine.wgsl) |

For material iteration, start with [`micro_studio`](../scenes/smoke_moss_study.loft) for a metric slab or [`lighting_study`](../scenes/smoke_moss_lighting.loft) for curved forms under different lights. [`studio_lookdev`](../stdlib/engines/studio_lookdev.loft) combines a live volume, kinds, hair and meshes. A [creature portrait](../scenes/stormwall_armies_v10/portrait.loft) binds the shadow and `trace_creature` shaders itself, then uses [`creature_present`](../stdlib/engines/creature_continuum.loft) for display.

Specialized schedules include [`Reference`](../stdlib/engines/reference.loft) for finite-depth RGB transport, [`SpectralCaustic`](../stdlib/engines/spectral_caustic.loft) for dispersion and [`Woodblock`](../stdlib/engines/woodblock.loft) for ink rendering.

Start with the [offline Serenity Ultra player](../design_docs/screen_studies/serenity-ultra.html) for the moving drive or open [Swarm lab](../design_docs/screen_studies/serenity-ultra.html#swarm) to experiment with a live emitter. For GPU particle systems, fork the [four-pass swarm schedule](../scenes/orbital_burn/swarm.loft) and [indirect draw](../scenes/orbital_burn/swarm-gpu.js). The lab keeps the fireflies on the GPU. The film samples a seeded recording so it can seek and stay synchronized with sound. The [build script](../scenes/orbital_burn/README.md#reproduce) supplies the weather, chamber and time-varying swarm tables. The [orbital film](../scenes/orbital_burn/main.loft) owns its camera, field traversal and drive effects. It imports [field lighting](../stdlib/render/field_transport.wgsl) and film presentation. The [Apex comparison](../stdlib/engines/loft_apex_merged.loft) references shaders under [the shootout scene](../scenes/meta_engine_shootout/). Include those dependencies when forking it.

## Two speeds for the same field

For a shader returning distance and material ID, use [field_cinema](../stdlib/render/field_study.loft). Keep the same field, lens, materials and world while switching between lookdev, adaptive film and a fixed control. The [sampling guide](BANDLIMIT_AND_AA.md#field-cameras-and-motion) explains the controls. [Orbital flight](../scenes/orbital_burn/main.loft) uses the same sampling and light functions with a moving camera, a separate irradiance bake, shutter limits and a shock front.

## North Shore v5 and v6

North Shore is a creek in a cedar forest with a carved stone lantern, translucent water, moss, rock and ground cover. It was an art and rendering comparison against a separately dressed Blender Cycles scene. The wide view tests lighting and composition. The [native crops](../scenes/north_shore_v5/proof.py) test bark relief, rock clefts and the scale of the grain. The comparison imports saved Cycles images. The [four-engine comparison](../scenes/meta_engine_shootout.loft) is a different experiment. Its [reference transport](../stdlib/engines/ref_pbrt_cycles.loft) uses PBRT-v4 kernels.

The [v4 review](research/AAA_REALISM_POSTMORTEM.md) identifies missing physical relief and a lack of bounced light. The [v5 record](../stdlib/INDEX.md) reports 8m44s at 128 samples on M4 Metal against 71m45s on CPU Cycles. Treat those as historical results with different hardware and independently authored scene details. The [granite study](research/GRANITE_CRAFT_STUDY.md) shows why increasing high-frequency detail alone made some later edits worse.

Both versions call `creek_forest(524288)` from their own [v5 world](../scenes/north_shore_v5/world.loft) or [v6 world](../scenes/north_shore_v6/world.loft). That schedule builds the material atlas, creek, habitat, patches and hierarchy. Both cameras share those definitions. Each scene entry builds its own resources and runs its own transport passes. Neither version calls `realtime_aaa`, `cinema_pathtrace` or `build_dual_tlas`.

| Entry | Scene-owned work after the world build |
| --- | --- |
| [v5 realtime](../scenes/north_shore_v5/main.loft) · [v6 realtime](../scenes/north_shore_v6/main.loft) | Nine passes covering spray impostors, cached lighting, creek probes, raster level of detail, visibility, shading and display. |
| [v5 cinema](../scenes/north_shore_v5/main_4k.loft) · [v6 cinema](../scenes/north_shore_v6/main_4k.loft) | Four passes for a sun visibility hint, path samples, camera history and readout. [The integrator](../scenes/north_shore_v6/cinema.wgsl) handles refraction, underwater absorption and lantern sampling. |

### What moved into the library

- Earlier forest work added [stream probes](../stdlib/render/stream_probes.wgsl), [surface evaluation](../stdlib/materials/surface_eval.loft) and [understory shrubs](../stdlib/botany/understory_shrubs.loft) in `a7f2fec9` and `4733295d`.
- V5 contributed [cambered leaves](../stdlib/botany/cambered_leaves.loft) in `d3ca8a32`, [forest litter](../stdlib/botany/forest_litter.loft) in `4b8c9821` and [trunk relief](../stdlib/botany/trunk_relief.loft) in `1105e6b5`. The reusable dual-mode patch renderer landed separately in `ac4e77b4`.
- V6 changed the scene in `0a65dc8a` and `78e640b2`. Its [material bake](../scenes/north_shore_v6/craft_bake.wgsl) uses shared granite, bark and moss studies. Its [surface evaluator](../scenes/north_shore_v6/surfaces.wgsl) adds thin-sheet transmission and mica glints. The [CC0 reader](../scenes/north_shore_v6/cc0_pack.wgsl) accepts two packs in the [PBR pack layout](../stdlib/materials/pbr_pack.loft). With no mip levels supplied it retains the procedural material. Record the supplied packs when comparing images.
- The [micro atlas baker](../stdlib/textures/micro_atlas_baker.loft) from `1edbd313` takes a specimen callback and publishes ten levels per tile. The forest's older [horizon filter](../scenes/north_shore_v6/craft_filter.wgsl) writes a 16-bit float slope target. The newer atlas publishes a 32-bit float slope moment and uses different height units. A direct reinterpretation would change roughness and occlusion.

### Reuse the camera outputs

Both forest versions now import [film_readout](../stdlib/engines/film_readout.loft). The world builder and transport remain scene-owned. The extraction preserved all 100 generated WGSL module texts and all 98 pass descriptions across the four schedules in a same-compiler comparison. This checks the move in isolation, with the same shared noise source on both sides.

- For preview, import `SensorInput` and `sensor_preview`. Write linear RGB and positive distance in metres into the four channels. Call `sensor_preview(grade, focus, pupil, fov)`. The five taps use a lens blur radius derived from pixel pitch, focus and entrance pupil. The grade maps linear RGB to display-linear RGB. See [the real-time call](../scenes/north_shore_v6/main.loft).
- For accumulated images, import `film_planes`. Supply one four-float row per pixel in each of `Exposure`, `AlbedoMoment` and `NormalDepth`. The RGB channels hold sums. Exposure alpha holds the sample count. Call `film_planes(grade, read_plane)` with a live plane selector. Plane 0 presents beauty. Planes 1–6 encode low and high bytes of linear radiance, albedo and normalized normals. Plane 7 encodes the count. Keep byte captures lossless. The [capture script](../scenes/north_shore_v6/cinema.py) checks the count and feeds the reconstructed guides to OIDN. It uses the checkout's `target/lab/loft-tools` unless `--loft-tools` overrides it.

## Porting a forest feature

1. **Share material inputs first.** Keep physical scale, chart orientation and channel meanings fixed. Check a close crop and a distant view in both cameras. Keep species placement, color grading, water paths and view-dependent caches with the scene.
2. **Translate patch records explicitly.** [Forest quads](../scenes/north_shore_showcase/geometry.wgsl) pack two 12-bit UVs into a numerical float and combine material with organ ID. [Forest instances](../scenes/north_shore_v6/types.wgsl) index separate leaves through `n[1].w`. [Dual patches](../stdlib/engines/dual_tlas_scene.wgsl) use two 16-bit normalized UVs, signed tags in `n[0].w` and one patch table. The forest borrows Morton sorting and publication from [`tlas_blas.wgsl`](../stdlib/render/tlas_blas.wgsl). The [full triangle builder](../stdlib/render/tlas_blas.loft) requires different inputs. Compare hit IDs, UVs and depths before changing shading.
3. **Preserve film semantics.** [Forest readout](../stdlib/engines/film_planes.wgsl) divides accumulated sums by sample count. `AlbedoMoment.w` stores the crop flag and `NormalDepth.w` is zero. [Studio accumulation](../stdlib/engines/exposure.wgsl) expects weighted guide means. The [split-lobe film](META_ENGINE_ARCHITECTURE.md) uses five tables. Reuse readout math only after checking sample counts, signed normals and linear radiance at a fixed camera.
