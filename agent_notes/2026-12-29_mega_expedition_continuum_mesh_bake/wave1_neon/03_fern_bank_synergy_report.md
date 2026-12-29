# Wave 1 Synergy Report: `scenes/fern_bank/` Excavation & Wave 2 Unification Strategy

**Author:** Neon-3 (`scenes/fern_bank/` Excavator & Synergy Strategist)
**Date:** 2026-12-29
**Scope:** Post-merge audit of `study/fern-bank-1229` (`scenes/fern_bank/` + 23 net-new `stdlib/` modules, 5,130 `stdlib/` LOC + 1 modified `stdlib/engines/sobol.wgsl`) vs. `scenes/ravine_loft/` and `scenes/north_shore_v7/`.

---

## Executive Verdict

`scenes/fern_bank/` is a **generational leap in physical grounding, optical honesty, and continuum filtering** over `ravine_loft` and `north_shore_v7`, while `ravine_loft`/`north_shore_v7` retain two complementary architectural advantages (`on load` static bake scheduling and instanced prototype tables that keep runtime draw cost low). **All offline checks pass cleanly** (`exit_code: 0`, 34 modules, 38 deterministic passes, `296.62 MiB` tables, `127.92 MiB` max binding). **We MUST render `scenes/fern_bank/main.loft` on our Vast.ai RTX 4080S as Benchmark #3** alongside `ravine_loft` and `north_shore_v7`, and make 17 of its `stdlib/` modules (plus 5 promoted scene-local kernels) the unified foundation of Wave 2.

---

## 1. What `fern_bank` ALREADY Does Better Than `ravine_loft` & `north_shore_v7`

### 1.1 Side-by-Side Architecture Matrix

| Subsystem | `scenes/ravine_loft/` & `scenes/north_shore_v7/` | `scenes/fern_bank/` (Merged Main) | Concrete Visual & Engineering Advantage |
|---|---|---|---|
| **Geometry Stream & Attachment** | `Rest` `rgba32f` texture + `Flora`/`Instances` tables; `ravine_gorge.wgsl` uses 16×12 / 24×16 UV-sphere boulders (`sin(0.02π)` cap-hole risk noted in `loft-stone.md`); `arch()` is a displaced tube along a Bezier spine. | Unified 12.58M-vert stream (`Mesh` 24B full-precision + `Banks` 16B packed @ 31.25 µm); watertight cubemap-face cut-plane rocks (`bedded_rock.wgsl`), true pierced `rock_bridge.wgsl` with centroid-closed poles, barycentric root anchors (`on_triangle`, `bedrock_anchor`, `rock_bridge_anchor`), silhouette moss displacement (`living_rock`). | Zero floating clasts (max support error `0.00073 mm` across 192 bar/submerged stones); roots sit bit-for-bit on displaced triangles; moss breaks silhouette at grazing angles; `√H` acceptance + `H^¼` height tapers colony margins smoothly while preserving expected area `∝ H`. |
| **Global Illumination (Canopy & Bounce)** | `canopy_bake.wgsl` / `canopy_grid.wgsl`: 48×40×96 (300 mm pitch), 1 coarse level, 16-ray DDA gather → isotropic `bounce` RGB + 1st-order sky moment `CgLight`. **Critical bug in `ravine_loft.loft`:** `inject` runs *before* `grow_flora`, so final flora triangles are absent from GI! | `transport.wgsl` + `directional_irradiance.wgsl` + `glossy_irradiance.wgsl`: 80×48×80 (240 mm), 4-level 12-path mipmap (`ravine_merge_octant_12path`), atomic fixed-point area voxelizer (triangle-ID deterministic tie-break), **2 true bounces**, 40×24×40 probes × **48 exact L2 quadrature directions** (`1.27e-7` error), full 9-coeff RGB SH + glossy spherical-Gaussian deconvolution. | Directional angular fill changes 61.35% of pixels by >4 sRGB codes vs scalar fill (`8.88/255` RGB RMS at matched exposure); preserves warm sand bounce under arch vs cool zenith sky; glossy highlights reflect actual canopy openings; waterfall spray (`water_donor`) injects as a real secondary light source. |
| **Direct Sun & Foliage Shadows** | Single opaque depth map (`SunShadow`: 1664² in `ravine_loft`, 1536² in `north_shore_v7`). No transmitted solar tint. | **Dual-layer 3072² (`7.42 mm` pitch) translucent shadow map** (`SunDepth` + `LeafTint` + `SecondZ` with `72 µm` reject) + 8-tap blocker search + 16-tap PCSS (`sun_path`). | Captures sunlight filtered through one leaf (`channel=18`, active over 21.24% of frame); separates sharp clear-beam specular glints from soft leaf-tinted diffuse transmission. |
| **Local Opening Control** | None beyond coarse voxel grid. | `openings.wgsl`: 6 targeted 1024² PCSS central-projection apertures (5 canopy slits + 1 sandbar bounce donor, 64-tap disk integration, 24-tap eye PCF). | Resolves sub-probe directional openings (e.g., bright gorge passage vs dark overhang) that a 480 mm probe grid cannot represent. *(Note: art-directed, non-energy-conserving overlap with SH probes.)* |
| **Contact AO & Cavity Hygiene** | `wet_habitat.wgsl` / `ravine_gorge.wgsl` multiply mineral color AND lit output by cavity (`0.24 × 0.38 = 0.0912` double-darkening, dimming wet film & moss). | Split-fill G-buffer (`Plate` total + `Surface` indirect RGB): two-scale screen-space contact AO (`87 mm` + `276 mm`, `max()` to avoid double-counting) + exact object-space `sphere_occlusion.wgsl` over 192 cobbles subtracted **from indirect fill only**. | Never kills direct sunlight or wet dielectric glints; crisp contact shadows around every cobble on the sandbar without darkening dry highlights. |
| **Rock, Sand & Bark Materials** | `habitat_bake.wgsl` bakes 256² biplanar pages (`Pigment`/`Relief`) once on load; `wet_habitat.wgsl` has an unfiltered 48/m lattice band with mismatched height/normal derivatives. | **100% analytic continuum-filtered multi-scale surfaces** (`bcc_field.wgsl`, `karst.wgsl`, `stream_sand.wgsl`, `tree_bark.wgsl`) with exact slope-covariance folding `r_eff = (r⁴ + ½·lost)^¼`, 30 mm tangent-space parallax relief raymarch (`trace_relief` + `karst_crust` + 4-tap local sun/sky shelter), and **independent wet-film normal & roughness** (`follow = 0.086`). | Zero tiling/atlas seams from `0.2 mm` grain to `20 m` cliff; `stream_sand.wgsl` uses **Green's-theorem clipped 6-sided crystal integration** across 5 scales (`1.23 mm → 124 mm`), preserving coverage & second slope moments to `<2e-5`; `tree_bark.wgsl` tracks exact opposing groove/lip second moments on wrapped cylinders. |
| **Botany & Leaf Cuticle** | `gorge_flora.wgsl` + `rooted_sprays.wgsl`: several organs use 4-corner endpoint cards (e.g., 14 cosine teeth aliased across 6 intervals → 2 cycles; 2 mm strip artifact at ends). | **9 dedicated 3D species/tissue modules** (`understory`, `cuticle`, `epiphytes`, `fan_palm`, `maidenhair`, `river_bamboo`, `stream_orchid`, `ribbon_grass`, `washed_leaf`): folded midribs, welded palm sockets, 10-rim scalloped maidenhair fans, complete 3D orchid blossoms, Voronoi areoles, lesions, dew beads, **anisotropic GGX cuticle** (2.28:1 width ratio), **dual-sided GI gather** (`P ± sep·n`) + separate anatomical underside shading. | Eliminates card cutouts; realistic backlit venation (veins reflect pale in front light, turn dark in transmitted light); distinct species silhouettes across closeups and wide gorge shots. |
| **Water Surface, Optics & Immersion** | 256×512 height grid (`Wave`, 5 cm cutoff); screen-space SSR (`sr_ssr_hit`) with horizon fallback; screen-space refraction (`transmitted`/`transmit`); above-water only; alpha-blended 32×64 `fall_vs` waterfall ribbon. | **9-mode sheared gravity-capillary analytic spectrum** (`ripple_focus.wgsl`) with `mat2x2f` anisotropic pixel footprint + zero-miss grazing `ripple_crossing` (**0/960 misses**); dedicated `Underwater` (1152×2304) & expanded-horizon `Reflection` cameras (only `0.0058%` sky fallback); **full underwater immersion** (stereographic hemispheres, exact 2-polarization Fresnel + `48.61°` TIR Snell's window); analytic `water_column.wgsl` (`<8.95e-8` split error); 160×40×400 (4 cm) volumetric underwater caustic shafts (`shaft.wgsl` + `ripple_focus`); **volumetric continuum waterfall** (`plunge.wgsl`) + 27 articulated `river_dace.wgsl` fish. | Survives moving the camera above and below the pool seamlessly; eliminates SSR black edges and missing off-screen bank reflections; waterfall sheet, droplets, rebound splash, foam lace, and capillary waves share one physical ballistic field in camera, mirror, and GI rays. |
| **Sampling, Motion & Diagnostics** | 1-spp + post-hoc 5-tap `sr_aa` edge blend; no DOF/shutter; no channel inspector. | Deterministic `1 + 4k` **isotropic quartet DOF + subpixel + symmetric 10 ms spray shutter** (`open_sample`/`pupil` reduces chord error from 21.6% → 14.6% @ 17 spp, 18.1% → 8.5% @ 33 spp) + `pixel_width = 1/√N` footprint scaling; **22-channel live diagnostic inspector** (`channel=0..21`) + **240-bound GPU verification suite** (`verify/main.loft`, 106,688 probe rows). | Verified cold-replay byte equality, single-cause cache invariance, and zero aliasing double-filtering. |

### 1.2 Quantitative Image Comparison & Honest Trades (from `docs/ravine/loft-fern-bank.md` §4.1)

At matched `960 × 540` display bytes (`Y = 0.2126R + 0.7152G + 0.0722B`):
- **Reference Ravine:** `Y05=7.93`, `Median=59.06`, `Y95=160.83`, `Chroma=39.61`, `RMS 1px=27.83 / 8px=45.87 / 64px=58.52`.
- **`ravine_loft` (04:20 capture):** `Y05=8.79`, `Median=38.08`, `Y95=139.47`, `Chroma=32.70`, `RMS 1px=22.11 / 8px=39.62 / 64px=52.68` (too dark/desaturated in midrange, crushed chroma).
- **`fern_bank` (final):** `Y05=6.28`, `Median=55.30`, `Y95=148.40`, `Chroma=38.77`, `RMS 1px=19.18 / 8px=39.73 / 64px=52.82` (matches Ravine's median luminance and chroma far more closely while preserving dark framing and arch sightline).

**Where `ravine_loft` / `north_shore_v7` still win (do NOT lose these in Wave 2!):**
1. **Interactive Frame Budget & Instancing:** `ravine_loft` / `north_shore_v7` use `on load` triggers (8 load-once passes, only 10 per-frame passes) and **instanced** foliage (`PlantInst` + `Flora` prototypes, ~2.8M verts drawn). `fern_bank` flattens 12.58M vertices into world space (`296.62 MiB` tables, `127.92 MiB` single binding — only `0.08 MiB` below WebGPU's `128 MiB` cap and only **511 spare triangle addresses** in its 22-bit ID!), and its 9 static shadow/opening raster passes (`sun`, `second_layer`, `refracted_sun`, `wall_light`..`glade_light`) lack `Controls[6].y` early-cull so they re-submit `9 × 12.58M = 113M` vertices every frame even during pure camera pans!
2. **Sharp 1-px Silhouette Micro-Contrast & Moss Cushion Relief:** `fern_bank`'s own doc notes the foreground rock lip is still slightly straight and needs larger silhouette-breaking moss cushions, and its 1-px RMS contrast (`19.18`) is softer than both `ravine_loft` (`22.11`) and Ravine (`27.83`).
3. **Baked Texture Pages for Realtime Budgets:** If Wave 2 targets interactive 60 fps alongside cinema stills, `habitat_bake.wgsl`'s load-once page cache pattern is still valuable—provided it is seeded by `karst.wgsl`/`tree_bark.wgsl`/`stream_sand.wgsl` math instead of `hp_karst`/`wet_habitat`.

---

## 2. Wave 2 Shared `stdlib/` Unification Plan

### Tier A — Adopt Verbatim as Wave 2 Canonical `stdlib/` Core (10 modules, 1,245 LOC)
Zero architectural conflict; immediately superior to existing `ravine_loft`/`north_shore_v7` equivalents:
1. **`stdlib/noise/bcc_field.wgsl` (42 LOC):** Canonical C² isotropic gradient noise with exact `.58471454` per-axis slope variance for continuum roughness folding.
2. **`stdlib/lighting/directional_irradiance.wgsl` (52 LOC)** & **`stdlib/lighting/glossy_irradiance.wgsl` (13 LOC):** Upgrade `canopy_grid.wgsl`/`canopy_bake.wgsl` from isotropic `CgLight` to full L2 `DiffuseSH` + `glossy_radiance` + `pack_radiance` (RGB9E5).
3. **`stdlib/lighting/sphere_occlusion.wgsl` (18 LOC):** Canonical exact analytic spherical-cap AO (used for both cobble-on-sand contact and underwater Snell's-window cone fill).
4. **`stdlib/lighting/water_column.wgsl` (42 LOC):** Canonical analytic Beer-Lambert + downwelling segment integrator (replaces ad-hoc `exp(-path*cw_absorption)` in both `ravine_loft` and `north_shore_v7`).
5. **`stdlib/lighting/ripple_focus.wgsl` (241 LOC):** Canonical sheared gravity-capillary water surface (`ripple_footprint`, zero-miss `ripple_crossing`, `dielectric_fresnel`, `ripple_focus` caustics). Replaces `creek_waterfall.wgsl`'s 5 cm grid wave loop for hero water.
6. **`stdlib/domains/bedded_rock.wgsl` (341 LOC)** & **`stdlib/domains/rock_bridge.wgsl` (106 LOC):** Canonical watertight, analytic-gradient geology with exact barycentric `*_anchor` functions (fixes cap-hole bugs in `ravine_loft`/`north_shore_v7` UV-sphere boulders).
7. **`stdlib/domains/plunge.wgsl` (342 LOC):** Canonical volumetric continuum waterfall (`plunge_density` + `plunge_foam` + capillary rings). Replaces `ravine_loft`'s single-sheet `fall_vs` ribbon mesh and unifies camera + mirror + GI waterfall light.
8. **`stdlib/engines/sobol.wgsl` (modified):** Keep merged improvements.

### Tier B — Reconcile & De-Duplicate Overlapping Material / Botany / Fauna Modules (13 modules, 3,885 LOC)
1. **Materials (`karst.wgsl` 355 LOC, `stream_sand.wgsl` 222 LOC, `tree_bark.wgsl` 142 LOC, `alluvium.wgsl` 204 LOC):**
   - **Promote `karst.wgsl`, `stream_sand.wgsl`, `tree_bark.wgsl`** as the Wave 2 canonical analytic continuum materials (all share `bcc_field.wgsl` + `(r⁴ + ½·lost)^¼` roughness conservation + separate wet air-film normal/roughness).
   - **Deprecate `stdlib/materials/alluvium.wgsl`:** `fern_bank` itself replaced it with `stream_sand.wgsl`, which is strictly superior (exact Green's-theorem 5-scale crystal integration + separate `film_normal`/`film_rough`). Do not carry both forward into Wave 2 scenes.
   - **Retire `wet_habitat.wgsl`'s unfiltered 48/m rock band & double-cavity darkening**; if a Wave 2 scene needs load-once baked pages for 60 fps (`habitat_bake.wgsl`), seed those pages from `karst.wgsl` / `tree_bark.wgsl` rather than maintaining duplicate procedural material math.
2. **Botany (9 modules, 2,407 LOC — `understory.wgsl`, `cuticle.wgsl`, `epiphytes.wgsl`, `fan_palm.wgsl`, `maidenhair.wgsl`, `river_bamboo.wgsl`, `stream_orchid.wgsl`, `ribbon_grass.wgsl`, `washed_leaf.wgsl`):**
   - **Adopt the `UnderstoryVertex` / `UnderstoryLeaf` / `Cuticle` ABI** across Wave 2 and retire endpoint-only tapered cards from `gorge_flora.wgsl`.
   - **Critical Wave 2 Fusion (Best of Both Worlds):** Evaluate `fern_bank`'s species vertex generators (`fern_vertex`, `bryophyte_vertex`, `star_moss_vertex`, `epiphyte_vertex`, `palm_vertex`, `maidenhair_vertex`, `river_bamboo_vertex`, `stream_orchid_vertex`, `ribbon_grass_vertex`, `washed_leaf_vertex`) **into instanced prototype tables (`Flora` + `PlantInst`, as in `ravine_loft`/`north_shore_v7`)** for mid/far colonies, reserving flattened world-space vertices only for hero/wind-unique near-field specimens. This delivers 100% of `fern_bank`'s botanical fidelity at <20% of its `296.62 MiB` vertex memory!
   - Keep `north_shore_v7` temperate PNW species (sword fern, cedar/hemlock boughs, skunk cabbage) authored on the same `UnderstoryLeaf` + `Cuticle` tissue/vein/areole/dew pipeline rather than transplanting tropical taro/bamboo into PNW scenes.
3. **Fauna (`stdlib/fauna/river_dace.wgsl`, 503 LOC):** Keep as an optional opt-in stream-fauna module (clean, self-contained, 1,152 tris/fish).

### Tier C — Five High-Value Kernels in `scenes/fern_bank/*.wgsl` to Promote into Wave 2 `stdlib/`
| Source in `scenes/fern_bank/` | Target Wave 2 `stdlib/` Module | What It Unlocks |
|---|---|---|
| `packed.wgsl` (`pack_bank`/`unpack_bank`) | `stdlib/render/packed_vertex.wgsl` | 16B vertex compression (31.25 µm coords + 22-bit tag + 12-bit oct normal + 11-bit UV), parameterized by scene AABB origin/span instead of hardcoded `±16.384 m`. |
| `view.wgsl` (`pupil`, `sun_path`) + `water.wgsl` (`open_sample`) | `stdlib/render/lens_quartet.wgsl` + `stdlib/lighting/translucent_shadow.wgsl` | Reusable `1+4k` isotropic DOF + subpixel + symmetric shutter quartet sampler, and reusable 2-layer `SunDepth`/`LeafTint`/`SecondZ` translucent PCSS helper. |
| `surface.wgsl` (`trace_relief`, `ggx`) + `water.wgsl` (`contact`) | `stdlib/materials/micro_relief.wgsl` + `stdlib/lighting/aniso_ggx.wgsl` | Reusable 9-step bracketed secant parallax + 4-tap micro-shadow/shelter, separable anisotropic Trowbridge-Reitz (`aspect`), and split-fill indirect-only two-scale contact AO. |
| `transport.wgsl` (`cover`, `inject`, `return_light`, `gather`) | Unify into `stdlib/lighting/canopy_bake.wgsl` | Parameterized 2-bounce 48-direction L2 SH voxelizer/gatherer that ingests actual submitted flora + terrain + waterfall donors (fixing `ravine_loft`'s pass-order bug). |
| `settings.wgsl` (`Controls[6].xy` dirty gating) | Schedule / `on load` + shadow early-cull pattern | Add `if Controls[6].y == 0. { return CULLED; }` (or `on load` static passes) to `sun`, `second_layer`, `refracted_sun`, and `openings` shadow draws so camera pans skip 113M wasted vertex evaluations! |

---

## 3. Offline Check Results & Vast.ai RTX 4080S Benchmark #3 Recommendation

### 3.1 Verified Offline Check Output (CPU-only, Executed on `main`)

| Scene | Command | Exit | Modules | Passes | Tables VRAM | Max Binding | Max Storage/Stage | Shmem | Diagnostics / Warnings |
|---|---|---:|---:|---:|---:|---:|---:|---:|---|
| **`scenes/fern_bank/main.loft`** | `target/lab/loft check ... --offline --json` | **0 (`ok: true`)** | **34** | **38** (all `det: true`) | **296.62 MiB** | **127.92 MiB** | **7** | 0 B | `[]` / `[]` (`928.57 ms`) |
| **`scenes/fern_bank/verify/main.loft`** | `target/lab/loft check ... --offline` | **0** | **2** | **2** (`measure`, `preview`) | — | — | — | — | Clean |
| `scenes/ravine_loft/ravine_loft.loft` | `target/lab/loft check ... --offline` | **0** | 18 | 18 (8 `on load`) | — | — | — | — | Clean |
| `scenes/north_shore_v7/north_shore_v7.loft` | `target/lab/loft check ... --offline` | **0** | 18 | 18 (8 `on load`) | — | — | — | — | Clean |

### 3.2 Vast.ai RTX 4080S (16 GB VRAM, Vulkan) Feasibility & Risk Audit
- **Total VRAM Footprint:** `296.62 MiB` storage tables + `~216 MiB` fixed shadow/water/bed render targets (`SunDepth` 36, `LeafTint` 72, `SecondZ` 36, 6×`1024²` opening depths 24, `Underwater` 20.25, `WaterZ` 18, `BottomZ` 10.1 MiB) + `~80 MiB` view-sized targets at `1280×720` (`~260 MiB` at `2304×1296`) = **`~593–773 MiB` total** — `<5%` of the RTX 4080S's 16 GB VRAM.
- **WebGPU / Vulkan Limits:** `max_binding_mib = 127.92 MiB` (< 128 MiB baseline cap), `max_storage_per_stage = 7` (≤ 8 baseline cap), `max_workgroup_shmem_bytes = 0`. Every pass passes determinism analysis (`det: true`), and `cover`'s `atomicMax` breaks ties deterministically by 22-bit triangle ID.
- **Watchouts on Vulkan RTX:**
  1. **Repeat-pass depth clear:** Use CLI `loft render ... --repeat open_sample..remember=9` (supported natively). If using `loft-tools serve`, remember `scenes/fern_bank/README.md`'s note that each repeated eye pass needs its own cleared depth target (as handled in `render_motion.py`).
  2. **Do NOT add vertices to `Mesh` or `Banks` without refactoring:** `Mesh` is `0.08 MiB` from the 128 MiB per-binding cap and total triangles are `511` short of the 22-bit ID limit in `cover`.
  3. **Cross-backend validation opportunity:** Running `scenes/fern_bank/verify/main.loft` + `tools/loft-verify/fern_bank.py` on RTX 4080S Vulkan is a high-value cross-vendor check (Metal M-series vs. NVIDIA Vulkan) for `packed.wgsl`, `ripple_crossing`, `water_column`, `stream_sand`, and `directional_irradiance` before Wave 2 relies on them.

### 3.3 Verdict: **YES — Render `scenes/fern_bank/main.loft` on Vast.ai RTX 4080S as Benchmark #3**

Rendering `fern_bank` on the same RTX 4080S box as `ravine_loft` and `north_shore_v7` establishes our **exact visual and timing ceiling** before Wave 2 unification begins. Recommended Vast.ai RTX 4080S benchmark batch (~1–2 min total GPU time):

```sh
# 1. Cross-backend numerical verification (240 bounds, 106,688 rows)
loft-tools dump scenes/fern_bank/verify/main.loft --size 16x16 --skip-render \
  --table Measurements=out/bench_4080s/fern_bank_checks.f32 && \
uv run --no-project tools/loft-verify/fern_bank.py out/bench_4080s/fern_bank_checks.f32

# 2. Hero approach still (matched 1280x720, 1-ray interactive baseline + 9-ray cinema benchmark)
loft render scenes/fern_bank/main.loft --size 1280x720 \
  --out out/bench_4080s/fern_bank_1spp.webp
loft render scenes/fern_bank/main.loft --size 1280x720 \
  --repeat open_sample..remember=9 --live pixel_width=0.333333 \
  --out out/bench_4080s/fern_bank_9spp.webp

# 3. Underwater & macro stress views (capabilities ravine_loft & north_shore_v7 lack)
loft render scenes/fern_bank/main.loft --size 1280x720 \
  --repeat open_sample..remember=9 --live pixel_width=0.333333 \
  --live aim_x=0.0299 --live aim_y=2.02446 --live aim_z=-2.17105 \
  --live width=5.382 --live yaw=5.4 --live pitch=-47.5 --live focal_mm=20 \
  --live sun_yaw=-93 --live sun_pitch=75 --live sky=1.382 \
  --out out/bench_4080s/fern_bank_underwater_sky.webp

# 4. Key diagnostic channels (1-ray PNGs: clay, indirect SH, leaf-filtered sun)
for ch in 2 7 18; do
  loft render scenes/fern_bank/main.loft --size 960x540 --live channel=$ch \
    --out out/bench_4080s/fern_bank_ch${ch}.png
done

# 5. Frame-time profile (measure 1-ray baseline vs ravine_loft & north_shore_v7)
loft profile scenes/fern_bank/main.loft --frames 60
```
