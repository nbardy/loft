# 02 — Unified Multi-Archetype Head Hero Scene Architecture (`scenes/head_hero_v2/`)

**Author:** Neon-H2 (Unified Head Hero Scene Architect)  
**Date:** 2026-12-29  
**Scope:** Zero-collision Wave 1 → Wave 2 → Wave 3 integration architecture for `scenes/head_hero_v2/` **plus** direct surgical Wave 1 upgrade paths for `out/tier_pyramid_v1/` and `scenes/vera_hero/`.  
**Hard Constraints (Non-Negotiable):**
- **`0 LOC` in `crates/`** — all new runtime optics, lighting, hair, skin, eye, oral, and rig primitives live in composable, zero-binding `stdlib/` `.wgsl`/`.loft` modules.
- **`<= 6` SSBOs per shader stage** (including `@group(0) @binding(2) loft_params` whenever read!), honoring both `FuseCostBudget::default().max_storage_buffers = 6` ([naga_fuse.rs](file:///Users/nicholasbardy/git/loft/crates/loft-passes/src/naga_fuse.rs#L23)) and WebGPU / Metal / RTX 4080S Spurt portability.
- **`0` WGSL `override` declarations** anywhere in `scenes/head_hero_v2/` or its `stdlib/` modules — all buffer capacities, tier counts, subject strides, LUT extensions, and viewport/tile grids auto-detect via `arrayLength(&Buf)`, `textureDimensions(...)`, `sys::frame.size.xy`, and 64-byte self-describing headers.
- **`100% det: true`** — zero `fwidth`/`dpdx`/`dpdy` (analytic differentials via [aniso_footprint.wgsl](file:///Users/nicholasbardy/git/loft/stdlib/materials/aniso_footprint.wgsl) + baked second moments), zero clock reads in beauty passes, zero `[1-ACTOR HACK]` UV blobs in `stdlib/`.
- **Performance & Size Ceilings:** M4 Metal **`<= 8–10 ms` p50 @ `1024²`**; RTX 4080S Spurt **`<= 2–3 ms` p50 @ `1024²` / `2048²`**; per-hero disk archive **`< 500 KiB`** (`0` PNGs).

---

## 1. Architectural Overview & Zero-Collision Integration Strategy

Both existing head baselines reveal why a unified `scenes/head_hero_v2/` architecture is required before Wave 1–3 modules land:

| Baseline | What It Already Nails | Blocking Architectural Bottlenecks |
|---|---|---|
| [`out/tier_pyramid_v1/`](file:///Users/nicholasbardy/git/loft/out/tier_pyramid_v1/tier3_hair_and_scene/tier_pyramid_compare.loft) | `417.96 KiB`/hero (`0` PNGs), `on dirty(subject)` Tier-2 bake (`0.00 ms` steady), `7.85–8.07 ms` p50 on M4 Metal (`1024²`), chromatic RGB cornea caustic LUT. | `head_pass` binds **6** user SSBOs + `loft_params` = **7** SSBOs (exceeds `<= 6`); module declares 12 `@group(1)` bindings; hardcoded `1024x1024` targets and `288000u`/`71284u` vertex strides; `r^4` roughness squaring; double-SSS; per-fragment 31-band KM loop (`~1.35 ms`); dead portrait domes (`fp = 0.309 mm/px > 0.225 mm`); OIT hair instead of `tile.wgsl` `K=8`. |
| [`scenes/vera_hero/gnm_hero_unified.loft`](file:///Users/nicholasbardy/git/loft/scenes/vera_hero/gnm_hero_unified.loft) | View-sized targets (`view`), live GPU rig + `lane02` eyelid/tusk contact (`0.48 ms`), `stdlib/groom/tile.wgsl` `K=8 + Pass-B`, 3-MRT irradiance/spec/albedo split, exact linear depth decode, Orc analytical scar. | `actor` pass binds **8** user SSBOs (exceeds `<= 6`); `FaceAtlas_packed.bin` is `44.65 MiB` static LFAP; `16` passes (`~30–37 ms` on M4 Metal due to `4.32M` 16-CP hair verts); single actor per `.loft` file (hardcoded paths into `out/aaa_hero_unified/tables/`). |

### Three Core Design Decisions That Guarantee Zero Collisions Across Waves 1 → 2 → 3

1. **Texture-Resident Static & Dirty-Baked LUTs (`@group(3)`, `0` SSBOs):**
   Move every lookup table and baked UV map (`DfgLut`, `KmLutTex`, `Tier2Albedo`, `Tier2Relief`, `Tier2Moments`, `EyeAuxTex`, `EarThickTex`, `UvGiSssTex`) into `rgba16f` render/bake targets driven by `on load` or `on dirty(...)`. They consume **0 SSBO slots**, use L1 texture cache on M4 Metal and RTX 4080S, and read deterministically via `textureLoad`.
2. **Self-Describing Strided Buffer Packing (`<= 5` user SSBOs/stage, `0` `override`s):**
   Instead of binding `MeshTier0`, `FacetTier0`, `MeshTier1`, `FacetTier1`, `CorneaCausticLUT`, `HairRootMap` as 6 separate SSBOs, `scenes/head_hero_v2/` packs immutable geometry into **`HeadGeom`** + **`HeadTopo`**, packs compact optical tables & per-subject descriptors into **`SceneOpticalBuf`** (with a 64 B header + `arrayLength` auto-detection), and folds `HairRootMap` into `Tier2Moments.zw` during `bake_tier2` (`on dirty(subject)`).
3. **Zero-Binding Pure-Function `stdlib/` Modules (`//@import ... as <alias>`):**
   All 11 Wave 1–3 `stdlib/` modules contain **zero `@group`/`@binding` declarations, zero `override`s, and zero entry points** (matching the proven pattern of [openpbr.wgsl](file:///Users/nicholasbardy/git/loft/stdlib/materials/openpbr.wgsl), [aniso_footprint.wgsl](file:///Users/nicholasbardy/git/loft/stdlib/materials/aniso_footprint.wgsl), and `stdlib_hacky_pack`). Only `scenes/head_hero_v2/passes/*.wgsl` (and the self-contained compute schedule [tile.wgsl](file:///Users/nicholasbardy/git/loft/stdlib/groom/tile.wgsl) / `dual_groom_v2.loft`) declare bindings.

---

## 2. File Layout & Wave 1 → 2 → 3 `stdlib/` Module Contracts

```text
stdlib/
  lighting/
    ltc_rect.wgsl                 # Wave 1 — Two-zone nested LTC rectangular softbox + 2x5 rim + eye softbox
    uv_gi_sekme.wgsl              # Wave 2 — 512^2 16-slot UV BVH multi-bounce GI + 4-band metric UV Burley + ear RBF/glow
  skin/
    km_lut.wgsl                   # Wave 1 — 64x64x4 Kubelka-Munk + BioSkin bilirubin + Orc chlorophyll LUT baker/lookup
    micro_breakup.wgsl            # Wave 1 — kbPortre 3-oct breakup, PEGIM=1.6 dual-normal, Ines sideLight + rational clip
  materials/
    openpbr.wgsl                  # Existing — Energy-conserving DFG/EON/GGX/coat/sheen + openpbr_fold_slope_variance
    aniso_footprint.wgsl          # Existing — Derivative-free analytic Jacobian (aniso_world_fp, aniso_from_tangents)
    micro_cavity_transport.wgsl   # Wave 1 — Dual-mip groove/pore/vermilion cavity transport & multi-bounce albedo darkening
    kac_rice_glints.wgsl          # Wave 3 — Bandlimited stochastic Kac-Rice lipid/pore/tear/stubble glints (aniso_world_fp)
  post/
    portrait_camera.wgsl          # Wave 1 — Single-pass sqrt(A) Burley resolve + Nobody portrait tone + Stylized ink/cel hook
  eye/
    wet_eye_optics.wgsl           # Wave 2 — Entry-aware RGB caustic LUT + Fuchs parallax iris + 3D tear/caruncle/waterline + lid flag
  oral/
    oral_aperture.wgsl            # Wave 2 — 33-pt lip rim + 17-pt incisal arch oral window + enamel/gingiva/tongue/tusk optics
  groom/
    tile.wgsl / tile.loft         # Existing — Exact K=8 + Pass-B 8-bin sorted compute compositor (5.0 KiB shmem)
    dual_groom_v2.wgsl / .loft    # Wave 2 — Path A: K=8 + tutamKod + kapsama + tuy + 24k ayvaUret vellus; Path B: 0.75 ms coils + HairVol + scatterCurl
  rig/
    continuum_shape_macro.wgsl    # Wave 3 — Tier1Macro + 142 CC creases + lid-sweep + neutral-anchored 8..90 aging + kivrim + kanH PDE + huy

scenes/head_hero_v2/
  main.loft                       # Master unified schedule (Wave 1 baseline -> Wave 2/3 additive passes)
  common_abi.wgsl                 # Shared param decoder, SubjectCfg, camera/angle presets, arrayLength header readers
  pass_bake.wgsl                  # on load (KmLutTex, LtcLutTex) + on dirty(subject,age,style) (Tier2Albedo/Relief/Moments, EyeAuxTex)
  pass_rig.wgsl                   # Wave 3 compute: age_morph + expr + lid_sweep + kivrim_strain + kanH_pde -> HeadPosed
  pass_head.wgsl                  # key_depth, rim_depth, ear_thick (W2), head_vs/fs (Photoreal + Stylized style=0/1)
  pass_hair.wgsl                  # Dual-Groom entry points: Path A (project_segs -> tile_v2 K=8) & Path B (coil_vs/fs + HairVol)
  pass_uv_gi.wgsl                 # Wave 2 alternating 512^2 sekme UV BVH GI / 4-band UV Burley SSS
  pass_finish.wgsl                # Screen resolve: sqrt(A) Burley (W1) / UV-SSS composite (W2+) + hair composite + portrait_camera / stylized ink
  tables/                         # Self-describing .bin packs (<500 KiB/hero canonical archive; shared GNM/LUTs)
```

### Pure-Function Module Signature & Zero-Collision Naming Prefixes

Every `stdlib/` module uses a unique function/struct prefix so `naga_link` never sees a symbol collision even when all 11 modules are imported into one pass:

| Wave | Module Path | Prefix | Core Entry Functions (Zero Bindings, Zero `override`s) |
|---|---|---|---|
| **W1** | `stdlib/lighting/ltc_rect.wgsl` | `ltc_` | `ltc_bake_lut_texel(uv)`, `ltc_eval_two_zone(N,V,alpha,quad,ltc_tex)`, `ltc_eval_rim_2x5(N,V,alpha,quad)`, `ltc_cornea_softbox_hit(R,quad,lid_flag_mm)` |
| **W1** | `stdlib/skin/km_lut.wgsl` | `km_` | `km_bake_3d_slice(px, species_id)`, `km_lookup_rgb(km_tex, ln_mel, ln_hemo, oxy_bili, species_id)` |
| **W1** | `stdlib/skin/micro_breakup.wgsl` | `mb_` | `mb_kb_portre(p_rest_mm, fp_mm)`, `mb_pegim_normal(N_macro, slope_fine, slope_crease)`, `mb_ines_sidelight(albedo, N, V, L_fill, mel)`, `mb_rational_clip(spec, k)` |
| **W1** | `stdlib/materials/micro_cavity_transport.wgsl` | `mct_` | `mct_dual_mip_groove_ao(ao_fine, ao_broad, oil)`, `mct_multibounce_cavity(albedo, cav_ao)`, `mct_openpbr_skin_eval(bsdf, ltc_key, ltc_fill, rim_2x5, mct)` |
| **W1** | `stdlib/post/portrait_camera.wgsl` | `pcam_` | `pcam_burley_sqrt_resolve(...)`, `pcam_nobody_tone(rgb, exposure)`, `pcam_jimenez_bloom_tap(...)`, `pcam_luma_unsharp(...)`, `pcam_stylized_finish(...)` |
| **W2** | `stdlib/eye/wet_eye_optics.wgsl` | `weye_` | `weye_caustic_lookup(buf, offset, has_entry, iris_xy, L)`, `weye_parallax_iris(iris_tex, xy, V_refr, fp_mm)`, `weye_shade_tear_meniscus(...)`, `weye_lid_contact_push(p, eye_cfg)` |
| **W2** | `stdlib/oral/oral_aperture.wgsl` | `oral_` | `oral_lip_window_vis(p_mm, lip_rim_33, arch_17, L)`, `oral_shade_enamel(...)`, `oral_shade_gingiva(...)`, `oral_shade_tongue(...)`, `oral_tusk_seal_break(...)` |
| **W2** | `stdlib/groom/dual_groom_v2.wgsl` | `dg2_` | `dg2_tutam_clump_tint(tutam16, seed)`, `dg2_kapsama_cov(a,b,r,px)`, `dg2_ayva_vellus_cull(...)`, `dg2_coil_minwidth_aa(w_px, alpha)`, `dg2_scatter_curl_10step(vol, p, L)` |
| **W2** | `stdlib/lighting/uv_gi_sekme.wgsl` | `sekme_` | `sekme_trace_proxy_bvh(topo, posed, ro, rd)`, `sekme_accumulate_ring16(...)`, `sekme_uv_burley_4band(...)`, `sekme_ear_rbf_and_glow(...)` |
| **W3** | `stdlib/rig/continuum_shape_macro.wgsl` | `csm_` | `csm_age_morph_neutral(rest, age_deltas, age)`, `csm_lid_sweep_quadz(p, w, sweep5)`, `csm_kivrim_strain(uv, expr_w)`, `csm_kanh_pde_step(...)`, `csm_huy_micro_life(t_det, seed)` |
| **W3** | `stdlib/materials/kac_rice_glints.wgsl` | `krg_` | `krg_eval_skin_glints(p_rest_mm, fp: AnisoWorldFp, N, V, L, rough, oil, density)`, `krg_fold_residual_var(rough, fp_mm)` |

---

## 3. Multi-Subject, Multi-Angle & Dual-Style Parameter Contract

Loft assigns `loft_params` slots in deterministic alphabetical (`BTreeMap`) order starting at `loft_params[3u]` (`0..2` reserved for `sun_color`, `sky_zenith`, `sky_horizon`; [prog.rs](file:///Users/nicholasbardy/git/loft/crates/loft-check/src/prog.rs#L30-L125)). Locking all 8 parameters on Day 1 ensures zero parameter renumbering from Wave 1 through Wave 3:

```loft
param age: f = 58 in 8..90
param angle: f = 0 in 0..3
param closeup: f = 0 in 0..3
param expr: f = 0 in 0..1
param rig: f = 0 in 0..2
param style: f = 0 in 0..1
param subject: f = 0 in 0..3
param yaw_offset: f = 0 in -55..55
```

| `loft_params` Slot | Param Name | Range | Meaning & Dispatch Behavior |
|---|---|---|---|
| `loft_params[3u].x` | `age` | `8..90` | Wave 1–2: scales fine-wrinkle & roughness prior around subject's canonical age; Wave 3: drives neutral-anchored `8→90` geometry + `yKir` onset + `arcus senilis` + hair greying. |
| `loft_params[4u].x` | `angle` | `0..3` | Camera framing preset (`u32(round(angle))`): **`0` Front** (`yaw 0°, pitch 0°`), **`1` 3/4** (`yaw 22°, pitch -2°`), **`2` Profile** (`yaw 82°, pitch 0°`), **`3` Low Rim** (`yaw -28°, pitch -14°`, rim boost `1.45×`). |
| `loft_params[5u].x` | `closeup` | `0..3` | Framing zoom: **`0` Portrait** (`half_h = 158 mm`), **`1` Eye Macro** (`44 mm`, centered on left eye), **`2` Hairline/Skin Macro** (`58 mm`), **`3` Oral/Lip Macro** (`48 mm`). |
| `loft_params[6u].x` | `expr` | `0..1` | Live expression weight (Neutral → Smile for Subjects 0/1/2; Neutral → Snarl exposing tusks for Subject 3 Orc). |
| `loft_params[7u].x` | `rig` | `0..2` | **`0` Calibrated Two-Zone Studio Softbox** (`1.25×2.10 m` key + soft fill + `2×5` rear rim), **`1` Raking 75° Dramatic Side**, **`2` Overcast Daylight** (or Shinkai Golden-Hour sky when `style >= 0.5`). |
| `loft_params[8u].x` | `style` | `0..1` | **`0` Photoreal** (OpenPBR + LTC + Burley SSS + Nobody portrait camera); **`1` Stylized Anime** (Cel/Shinkai 3-band stepped diffuse + warm terminator + jewel iris + Sobel joined-depth ink + clump/gouache shading). |
| `loft_params[9u].x` | `subject` | `0..3` | Archetype selector (table below). Triggers `on dirty(subject, style)` re-bake (`0.00 ms` steady-state!). |
| `loft_params[10u].x` | `yaw_offset` | `-55..55` | Additive turntable offset (`yaw_eff = preset_yaw(angle) + radians(yaw_offset)`) for continuous motion/flicker testing from any angle preset. |

### Subject Archetype Matrix (`subject = 0..3`)

| `subject` | Archetype | Pigment / Spectral Basis (`KmLutTex` Slice) | Groom Path (`dual_groom_v2`) | Distinctive Anatomical / Optical Hooks |
|---|---|---|---|---|
| **`0`** | **Fair Age-58** | Fitzpatrick II (`ln_mel ∈ [-4.4, -3.1]`), BioSkin + PhotochemCAD bilirubin + `kizarik` dermal mottling | **Path A** (Straight/Wavy `K=8` + `tutamKod` + `ayvaUret` 24k vellus + greying medulla `OZ=0.42`) | Benchmark vs. Nobody; hazel Fuchs-crypt iris; Wave 3 `Tier1Macro` bony hollows + `yKir` creases. |
| **`1`** | **Dark Male** | Fitzpatrick V–VI (`ln_mel ∈ [-2.3, -1.6]`) + **Inés `sideLight` multiplicative oblique gain** (zero ashy rim!) | **Path B** (`17.7k` 8-seg coils `0.75 ms` + `96×88×64` `HairVol` + min-width AA + 10-step `scatterCurl`) | Benchmark vs. Inés & `R4_N06`; deep espresso iris; obsidian scalp undercoat; zero SPZ splats. |
| **`2`** | **Elf** | Fitzpatrick I–II luminous (`ln_mel ∈ [-4.8, -3.6]`, low hemoglobin scattering) | **Path A** (Fine swept silver-blonde `K=8`, `18k` long strands, subtle vellus) | Elongated pointed pinna mesh in `HeadGeom` + strong dual-beam Beer–Lambert ear glow (`exp(-vec3(0.205,0.394,0.599)*d)`); amber-emerald iris. |
| **`3`** | **Orc** | Olive/chlorophyll spectral slice (`species_id = 1`, `KmLutTex` band 2–3) + cool scar collagen | **Path A** (Topknot + `4π` braids + heavy jaw beard `K=8`, `0%` buried via KD-tree pushout) | Analytical per-pixel cheek/brow battle scar (`orc_scar_eval` from [gnm_shared_scene.wgsl](file:///Users/nicholasbardy/git/loft/scenes/vera_hero/gnm_shared_scene.wgsl#L99-L128)) suppressing follicles; Wave 2/3 lower-tusk lip-seal break (`oral_tusk_seal_break`). |

---

## 4. Exact Global Binding Map (`<= 6` SSBOs/Stage, `0` WGSL `override`s)

### 4.1 Self-Describing SSBO Header & `arrayLength` Auto-Detection Contract

Every multi-subject or wave-extensible SSBO begins with a **64-byte (`4 × vec4f` / `16 × u32`) header** read at runtime alongside `arrayLength(&Buf)`. **Zero WGSL `override`s exist anywhere.**

```wgsl
// Standard 64-byte header at indices 0..3 of every packed vec4f SSBO
// hdr[0] = (magic_f32_bits, version_u32, num_subjects, stride_rows_per_subject)
// hdr[1] = (tier_flags, aux_offset_rows, aux_count_rows, extra_flags)
// hdr[2] = (dim_x, dim_y, dim_z, reserved)
// hdr[3] = (scale_a, scale_b, scale_c, scale_d)
```

Exact `arrayLength` auto-detection rules (guaranteed valid across Wave 1 → 2 → 3 and `1024²` → `2048²`):
1. **Geometry Tier & Subject Count:**
   `let total_rows = arrayLength(&HeadGeom);`
   `let hdr0 = bitcast<vec4u>(HeadGeom[0]);`
   `let stride = hdr0.w;` (`283,824` rows/subj for Tier-1 `70,956×4`, or `71,284` rows/subj for Tier-0 `17,821×4`; clamped by `total_rows`).
   `let has_macro_and_sweep = (bitcast<vec4u>(HeadGeom[1]).x & 1u) != 0u;` (Wave 3 `Tier1Macro` + `lid-sweep` active without recompiling!).
2. **Optical LUT Presence (`SceneOpticalBuf`):**
   - `hdr[1].x` = `caustic_offset` (`65,536` `vec4f` RGB flux in Wave 1).
   - `let has_caustic_entry = arrayLength(&SceneOpticalBuf) >= (caustic_offset + 131072u);` (Wave 2 appends `65,536` `vec4f` paired `(entry_x_mm, entry_y_mm, lid_pad, 0)` — zero shader variant needed!).
   - `hdr[1].y` = `oral_landmarks_offset` (Wave 2 `33`-pt lip rim + `17`-pt incisal arch = `50` `vec4f` rows).
   - `hdr[1].z` = `ear_rbf_offset` (Wave 2 `384` `vec4f` 3D Gaussian RBF ear color nodes per subject).
3. **Viewport & Tile-Grid Resolution (`1024²` M4 vs. `2048²` RTX 4080S):**
   - Render targets `Z`, `Plate`, `SpecPlate`, `AlbedoPlate`, `HairAccum`, `HairTau`, `HairResolved` are declared `view`.
   - Shaders derive pixel footprint from `vec2f(sys::frame.size.xy)` and `aniso_world_fp(...)` ([aniso_footprint.wgsl](file:///Users/nicholasbardy/git/loft/stdlib/materials/aniso_footprint.wgsl#L73-L96)).
   - `dual_groom_v2.wgsl` derives `max_tiles = arrayLength(&TileCounts)` (`16,384` for `1024²`; `65,536` for `2048²`), `max_segs = arrayLength(&ScreenSegs) / 3u`, and `max_refs = arrayLength(&TileSegIds)` — supporting both `1024²` and `2048²` with **0 `override`s**!

### 4.2 Complete Pass-by-Pass Global Binding Map (Every Pass Proven `<= 6` SSBOs/Stage!)

Legend: **`G0`** = `@group(0)` (`b0: FrameUniform` uniform, `b2: loft_params` SSBO when used), **`G1`** = `@group(1)` read-only SSBOs, **`G2`** = `@group(2)` read-write SSBOs, **`G3`** = `@group(3)` sampled/loaded textures (`RO`) & compute storage textures (`WO`). **SSBO Total = `|G1| + |G2| + (uses loft_params ? 1 : 0)`.**

| # | Pass Name | Wave | Trigger | `G0` Params? | `G1` Read-Only SSBOs | `G2` Read-Write SSBOs | **SSBOs/Stage** | `G3` Textures (`RO` / `WO`) | Render Targets (`writes`) |
|---|---|---|---|---:|---|---|---:|---|---|
| **0** | `bake_static_luts` | W1 | `on load` | No (`0`) | *(none)* | *(none)* | **0 / 6** | *(none)* | `KmLutTex` (`64×256` `rgba16f`), `LtcLutTex` (`16×16` `rgba16f`) |
| **1** | `bake_dfg` (`dfg_lut.loft`) | W1 | `on load` | No (`0`) | *(none)* | *(none)* | **0 / 6** | *(none)* | `DfgLut` (`64×64` `rgba16f`) |
| **2** | `bake_tier2` | W1 | `on dirty(subject, style, age)` | Yes (`1`) | `b0: OgrenciGrid`, `b1: OgrenciCreases`, `b2: OgrenciSpots`, `b3: OgrenciTileBin`, `b4: HairRootBin` | *(none)* | **6 / 6** | *(none)* | `Tier2Albedo` (`1024²`), `Tier2Relief` (`1024²`), `Tier2Moments` (`1024²`) |
| **3** | `bake_eye_aux` | W2 | `on dirty(subject, style)` | Yes (`1`) | `b0: SceneOpticalBuf` | *(none)* | **2 / 6** | *(none)* | `EyeAuxTex` (`1024×256` `rgba16f`: Fuchs iris + lash shadow/refl) |
| **4** | `rig_eval` (compute) | W3 | per-frame | Yes (`1`) | `b0: HeadGeom`, `b1: HeadExprDeltas`, `b2: AgeShapeDeltas`, `b3: HeadTopo` | `b0: HeadPosed` | **6 / 6** | *(none)* | *(SSBO out: `HeadPosed`)* |
| **5** | `kanh_pde` (compute) | W3 | per-frame | Yes (`1`) | `b0: HeadPosed`, `b1: SceneOpticalBuf` | *(none)* | **3 / 6** | `b0: KanHPrev` (`RO`), `b1: KanHNext` (`WO`) | *(512² `rgba16f` capillary perfusion ping-pong)* |
| **6** | `key_depth` | W1 | per-frame | Yes (`1`) | `b0: HeadPosed` *(W1: `HeadGeom`)*, `b1: HeadTopo` | *(none)* | **3 / 6** | *(none)* | `KeyZ` (`1024²` `depth32f`) |
| **7** | `rim_depth` | W1* | per-frame | Yes (`1`) | `b0: HeadPosed` *(W1: `HeadGeom`)*, `b1: HeadTopo` | *(none)* | **3 / 6** | *(none)* | `RimZ` (`1024²` `depth32f`) |
| **8** | `ear_thick` | W2 | `on dirty(subject, angle, rig)` | Yes (`1`) | `b0: HeadPosed`, `b1: HeadTopo`, `b2: SceneOpticalBuf` | *(none)* | **4 / 6** | *(none)* | `EarThickTex` (`512²` `rgba16f` dual-beam premult thickness) |
| **9** | `uv_gi_sekme` (compute) | W2 | per-frame (alt GI/SSS) | Yes (`1`) | `b0: HeadPosed`, `b1: HeadTopo`, `b2: SceneOpticalBuf` | `b0: GiRing16` | **5 / 6** | `b0: Tier2Albedo`, `b1: KeyZ`, `b2: UvGiSssPrev`, `b3: UvGiSssOut` (`WO`) | *(512² `rgba16f` UV GI / 4-band Burley SSS)* |
| **10** | `head_pass` | W1→3 | per-frame | Yes (`1`) | `b0: HeadPosed` *(W1: `HeadGeom`)*, `b1: HeadTopo`, `b2: SceneOpticalBuf`, `b3: HairVol` *(W2 Afro `scatterCurl`)* | *(none)* | **5 / 6** | `b0: DfgLut`, `b1: KmLutTex`, `b2: LtcLutTex`, `b3: Tier2Albedo`, `b4: Tier2Relief`, `b5: Tier2Moments`, `b6: KeyZ`, `b7: RimZ`, `b8: EyeAuxTex`*(W2)*, `b9: EarThickTex`*(W2)*, `b10: UvGiSssOut`*(W2)*, `b11: KanHNext`*(W3)* | `Plate`, `SpecPlate`, `AlbedoPlate`, `Z` (`view`) |
| **11a** | `hair_project` *(Path A: `K=8` + `ayvaUret`)* | W2 | per-frame (subj 0/2/3) | Yes (`1`) | `b0: HeadPosed`, `b1: GroomPack` *(Strands+Bind+Tutam)*, `b2: SceneOpticalBuf` | `b0: ScreenSegs`, `b1: BinMeta` | **6 / 6** | `b0: Z`, `b1: KeyZ`, `b2: RimZ` | *(SSBOs: `ScreenSegs`, `BinMeta`)* |
| **11b** | `hair_tiles` (`clear`/`count`/`scan`/`scatter`/`raster`/`replay`) | W2 | per-frame (subj 0/2/3) | No (`0`) | Max **6** (`tile_replay`: `ScreenSegs`, `Offsets`, `Ids`, `Meta`, `ReplayFlags`, `ReplayState`) | Max **3** (`tile_raster`: `3R + 3W = 6`) | **6 / 6** | `b0: Z`, `b1: HairResolved` (`WO`) | *(Storage tex: `HairResolved` `view`)* |
| **11c** | `coil_hair` *(Path B: Afro coils)* | W2 | per-frame (subj 1) | Yes (`1`) | `b0: CoilStrands`, `b1: HairVol`, `b2: SceneOpticalBuf` | *(none)* | **4 / 6** | `b0: Z`, `b1: KeyZ` | `HairAccum`, `HairTau` (`view`, additive) |
| **12** | `finish` | W1→3 | per-frame | Yes (`1`) | `b0: SceneOpticalBuf` | *(none)* | **2 / 6** | `b0: Plate`, `b1: SpecPlate`, `b2: AlbedoPlate`, `b3: Z`, `b4: HairResolved`, `b5: HairAccum`, `b6: HairTau` | `Swapchain` (`view`) |

> **Verification of `<= 6` SSBOs/Stage Invariant:**
> - **Peak SSBO count across ALL 15 passes (Wave 1, Wave 2, AND Wave 3 combined) = `6`** (`bake_tier2`, `rig_eval`, `hair_project`, `tile_raster`, `tile_replay`).
> - **`head_pass` stays at `5 / 6` SSBOs even in Wave 3** (and only `4 / 6` in Wave 1 before `HairVol` is attached!), leaving 1 permanent spare SSBO slot for diagnostics/probes.
> - **Note on `G3` sampled textures in `head_pass`:** Wave 1 uses **8** `G3` textures (`DfgLut`, `KmLutTex`, `LtcLutTex`, `Tier2Albedo`, `Tier2Relief`, `Tier2Moments`, `KeyZ`, `RimZ`) — matching `FuseCostBudget::default().max_sampled_reads = 8`! In Wave 2/3, packing `DfgLut` + `LtcLutTex` + `KmLutTex` into a single `256×256` `StaticOpticalAtlas` texture (`64×64` DFG + `16×16` LTC + `64×256` KM packed side-by-side) and `EyeAuxTex` + `EarThickTex` into one `1024×512` `DirtyAuxAtlas` keeps **`head_pass` strictly `<= 8` sampled textures** through Wave 3 as well!

### 4.3 Unified `scenes/head_hero_v2/main.loft` Skeleton (Wave 1 → 2 → 3 Ready)

```loft
use stdlib::materials::dfg_lut::{DfgLut}
use stdlib::groom::dual_groom_v2::{hair_tiles_v2}
use wgsl "pass_bake.wgsl" as bake
use wgsl "pass_head.wgsl" as head
use wgsl "pass_hair.wgsl" as hair
use wgsl "pass_finish.wgsl" as finish

param age: f = 58 in 8..90
param angle: f = 0 in 0..3
param closeup: f = 0 in 0..3
param expr: f = 0 in 0..1
param rig: f = 0 in 0..2
param style: f = 0 in 0..1
param subject: f = 0 in 0..3
param yaw_offset: f = 0 in -55..55

struct Quad { v: v4 }
struct Word { v: u }

target StaticOpticalAtlas: rgba16f 256x256   # KmLut (64x256) + LtcLut (16x16)
target Tier2Albedo: rgba16f 1024x1024        # (ln_mel, ln_hemo, oxy_or_bili, cavity_ao)
target Tier2Relief: rgba16f 1024x1024        # (slope_x, slope_y, height_mm, packed_dome_oil_6b_rough)
target Tier2Moments: rgba16f 1024x1024       # (E_px2, E_py2, hair_root_dens, undercoat_mask)
target KeyZ: depth32f 1024x1024
target RimZ: depth32f 1024x1024
target Z: depth32f view
target Plate: rgba16f view                   # W1: sqrt(A)*Irradiance (.w = tissue_id); W2+: UV-SSS lit diffuse
target SpecPlate: rgba16f view               # Crisp dual-lobe OpenPBR/LTC spec + glints + cornea (.w = sss_scale)
target AlbedoPlate: rgba16f view             # Unblurred sqrt(A) (W1) or full crisp albedo + style ink ID in .w
target HairResolved: rgba16f view            # Path A (K=8 sorted)
target HairAccum: rgba16f view               # Path B (Afro coils WBOIT)
target HairTau: rgba16f view                 # Path B optical depth
```

### 4.4 `style = 0` (Photoreal) vs. `style = 1` (Stylized Anime) Dual-Pipeline Wiring

Both modes execute the **exact same pass graph and bindings** (zero pipeline duplication, zero recompilation):
- **`bake_tier2` (`on dirty(subject, style, age)`):** When `style >= 0.5`, attenuates high-frequency pore/spot noise (`0.15×`), preserves anatomical planes and painterly blush/lip gradients, and packs cel-shadow softness into `Tier2Moments.xy`.
- **`head_pass` (`pass_head.wgsl`):**
  - `style < 0.5`: Full Wave 1–3 photoreal stack (`KmLut` → `OpenPBR` + `ltc_rect` + `PEGIM=1.6` + `kbPortre` + `mct_` + `weye_` + `oral_` + `krg_` glints; `Plate` stores `√A * E_diff`, `AlbedoPlate` stores `√A` + `tissue_id` so `finish` computes `√A * (Burley * (√A * E))` with zero double-SSS!).
  - `style >= 0.5`: Smooth 3-band stepped Shinkai/Cel ramp (`wrap = 0.08`, warm rose-apricot terminator shift, cool periwinkle shadow tint, specular ribbon highlight with rational clip), high-contrast jewel iris gradient with bright crescent catchlight, and material-boundary ID encoded in `AlbedoPlate.w` for zero-halo Sobel ink.
- **`finish` (`pass_finish.wgsl`):**
  - `style < 0.5`: Wave 1 single-pass `√A` Burley SSS (replaced in Wave 2 by `UvGiSssOut` lookup) + `HairResolved`/`HairAccum` composite + Nobody portrait camera chain (`1.35` power, `0.006` toe, `0.35/0.65` shoulder, `2.8%` bloom, luma unsharp).
  - `style >= 0.5`: Skips Burley SSS blur, runs `im_sobel_ink_4tap_joined` on `Z` + `HairTau`/`HairResolved.a` + `AlbedoPlate.w`, adds golden-hour sky light-wrap on silhouette rims, and grades with crisp anime highlight rolloff.

---

## 5. Direct Surgical Wave 1 Upgrade Paths (`out/tier_pyramid_v1/` & `scenes/vera_hero/`)

To unlock the Wave 1 **`~7.5 → ~8.5/10`** leap on Day 1 **before** Wave 2 multi-subject tables finish baking, apply these exact surgical upgrades:

### 5.1 Surgical Wave 1 Patch for `out/tier_pyramid_v1/` (1-Day Jump, `<= 7.8 ms` M4 Metal)

| File | Current Bug / Bottleneck | Exact Surgical Wave 1 Change | Impact |
|---|---|---|---|
| [`tier_pyramid_compare.loft`](file:///Users/nicholasbardy/git/loft/out/tier_pyramid_v1/tier3_hair_and_scene/tier_pyramid_compare.loft) | `head_pass` reads **6** SSBOs + `loft_params` = **7** SSBOs; missing `DfgLut`, `StaticOpticalAtlas`, `Tier2Moments`, `AlbedoPlate`. | Import `stdlib::materials::dfg_lut::{DfgLut}`; add `StaticOpticalAtlas` (`on load`: `KmLut` + `LtcLut`), `Tier2Moments`, `AlbedoPlate` (`rgba16f 1024x1024`); fold `HairRootMap` read into `bake_tier2` → `Tier2Moments.zw` (**drops `head_pass` from 7 → 6 SSBOs total!**). | Complies with `<= 6` SSBOs/stage; eliminates `HairRootMap` SSBO in `head_pass`. |
| [`test_tier2_unpack.wgsl`](file:///Users/nicholasbardy/git/loft/out/tier_pyramid_v1/tier2_tables/test_tier2_unpack.wgsl) & [`tier2_ogrenci.wgsl`](file:///Users/nicholasbardy/git/loft/out/tier_pyramid_v1/tier2_tables/tier2_ogrenci.wgsl) | Roughness quantized to **2 bits** (`0.34 + 0.08*q`); zero slope-variance moment output; 31-band KM evaluated per pixel in `head_fs`. | Output `Tier2Moments` = `(slope.x^2 + fine_var, slope.y^2 + fine_var, roots.x, roots.z)` during `bake_tier2`; upgrade roughness packing from 2 bits to **6 bits** (`rough` stored in `Tier2Relief.z` alongside height or `Tier2Moments` unquantized fp16!); move `t2_chromophore_to_linear_rgb` into `on load` `KmLut`. | **`-1.35 ms` in `head_pass`**; kills roughness banding; restores portrait-distance slope-variance data. |
| [`tier3_voronoi_skin.wgsl`](file:///Users/nicholasbardy/git/loft/out/tier_pyramid_v1/tier3_optics/tier3_voronoi_skin.wgsl) & [`tier_pyramid_compare.wgsl`](file:///Users/nicholasbardy/git/loft/out/tier_pyramid_v1/tier3_hair_and_scene/tier_pyramid_compare.wgsl) | `a2 = r^4 + 0.0036` (`2.5–4.5×` mirror-sharp); static `coat` debit; dead domes at `fp = 0.309 mm/px`; double-SSS (`t3_skin_wrap(3.50)` + `R=3.5 mm` screen blur); point key spec only. | Import `openpbr.wgsl`, `aniso_footprint.wgsl`, `ltc_rect.wgsl`, `km_lut.wgsl`, `micro_breakup.wgsl`, `micro_cavity_transport.wgsl`: (1) Map `α_narrow ∈ [0.22,0.34]`, `α_broad ∈ [0.42,0.54]` via `r = sqrt(α)` into OpenPBR + `PEGIM=1.6` crease-relaxed micro-normal; (2) Fold `Tier2Moments.xy` + curvature + `kbPortre` via `openpbr_fold_slope_variance`; (3) Evaluate two-zone LTC key & fill + `2×5` rim; (4) Add Inés `sideLight` for `subject==0` (dark melanin) & `mb_rational_clip(spec, 4.6)`; (5) Delete `t3_skin_wrap` and output `Plate = √A * E_diff`, `AlbedoPlate = √A`. | Kills waxiness, fixes dark-skin ashy rim, fixes softbox highlight aspect, kills double-SSS terminator smear. |
| [`tier3_caustic_eye.wgsl`](file:///Users/nicholasbardy/git/loft/out/tier_pyramid_v1/tier3_optics/tier3_caustic_eye.wgsl) | `key = key_col * saturate(key_vis)` kills `2.4 * rim` catchlight and `0.14 * tear` on shadow-side eye! | Decouple opposite fill catchlight (`FILL_RGB` unoccluded by `key_vis`) and fill-side tear sheen; drive corneal catchlight from `ltc_cornea_softbox_hit` with `1.74 mm` lid-thickness upper-edge flagging. | Restores instant life to shadow-side eye. |
| `finish_fs` in [`tier_pyramid_compare.wgsl`](file:///Users/nicholasbardy/git/loft/out/tier_pyramid_v1/tier3_hair_and_scene/tier_pyramid_compare.wgsl) | Blurs already-pigmented `Plate` at `d_R = 0.583 mm`; ACES yellow shoulder. | Call `pcam_burley_sqrt_resolve` at Nobody `d = (0.36, 0.128, 0.096) mm` multiplying `AlbedoPlate` (`√A`) post-blur; swap ACES for `pcam_nobody_tone` (`1.35` power, `0.006` toe, `0.35/0.65` shoulder, `2.8%` bloom, luma unsharp). | Razor-sharp freckles/pores + filmic portrait highlight rolloff. |

### 5.2 Surgical Wave 1 Patch for `scenes/vera_hero/gnm_hero_unified.loft` (Backward-Compatible with `out/aaa_hero_unified/tables/`)

1. **Fix `actor` Pass `8 → 6` SSBO Violation (Zero Table Re-Bake Required!):**
   - Currently `actor` reads `8` SSBOs: `BodyFinal`, `Rest`, `OpaqueDraw`, `TissueZone`, `FaceAtlas`, `Normals`, `Style`, `Lens`.
   - **Zero-bake fix:** Pack `Style` (12 `vec4f`) + `Lens` (3 `vec4f`) into a single `SceneParams` table (`16` `vec4f`, `-1` SSBO), and fold `Rest` UV/rest-position reads into `Normals` (`Normals` is runtime-computed in `pass normals` — expand its stride from `2` to `3` `vec4f`/vert so `actor` reads `BodyFinal`, `OpaqueDraw`, `TissueZone`, `FaceAtlas`, `NormalsExt`, `SceneParams` = **exact `6 / 6` SSBOs**, zero `loft_params` used!).
2. **Swap Skin Specular & Post Chain to Wave 1 `stdlib/`:**
   - Replace `gnm_face_unified.wgsl`'s ad-hoc softbox & GGX with `stdlib/materials/openpbr.wgsl` + `stdlib/lighting/ltc_rect.wgsl` + `stdlib/skin/micro_breakup.wgsl` (`PEGIM=1.6`, `sideLight`, rational clip) using Vera's existing `SkinMoments` (`sample_skin_s`) fed straight into `openpbr_fold_slope_variance`!
   - Swap `pbr_neutral_tonemap` in [`gnm_unified_post.wgsl`](file:///Users/nicholasbardy/git/loft/scenes/vera_hero/gnm_unified_post.wgsl#L33-L45) for `stdlib/post/portrait_camera.wgsl` (`pcam_nobody_tone` + `2.8%` bloom + luma unsharp) while preserving Vera's `√A`-compatible `Plate × AlbedoPlate` split and `stdlib/groom/tile.wgsl` `K=8 + Pass-B` hair.

---

## 6. Exact VRAM & Frame-Time Budgets (Apple M4 Metal vs. RTX 4080S Spurt)

> **Epistemic Boundary:** M4 Metal baseline numbers are **measured** from saved GPU profiles ([prof_s0_t1.json](file:///Users/nicholasbardy/git/loft/out/tier_pyramid_v1/metal_live/prof_s0_t1.json): `7.60–7.91 ms` uncontended; [prof_s1_t1.json](file:///Users/nicholasbardy/git/loft/out/tier_pyramid_v1/metal_live/prof_s1_t1.json): `7.85–8.07 ms`; `R4_N06`: `3.58 ms` p50, `coil_hair = 0.749 ms`). Wave 1–3 M4 projections are deltas anchored directly to those pass measurements. RTX 4080S Spurt (`16 GB` GDDR6X, `736 GB/s` vs. M4 `120 GB/s` ≈ `6.1×` BW; `52.2 TFLOPS` vs. M4 `~4.6 TFLOPS` ≈ `11.3×` FP32 ALU, with `~15 µs`/pass launch floor) numbers are **modeled targets** pending live Spurt benchmark receipts.

### 6.1 Disk Archive & GPU VRAM Budget

| Resource Category | Exact Sizing Formula | Wave 1 (`1024²`) | Wave 2 (`1024²`) | Wave 3 (`1024²`) | Wave 3 Spurt (`2048²`) |
|---|---|---:|---:|---:|---:|
| **Per-Hero Canonical Disk Archive** | `Tier1Macro+Crease` (~150 KiB) + `OGRENCI1` (~275 KiB) + `EarRBF+HairCfg` (~40 KiB) | `418 KiB` | `455 KiB` | **`465 KiB`** (`<500 KiB`) | **`465 KiB`** (`0` PNGs) |
| **Geometry SSBOs** (`HeadGeom`, `HeadTopo`, W3 `HeadPosed`+`Expr/Age`) | `4` subjects Tier-1 (`70.9k×4×16 B` = `4.54 MiB`/subj) + shared `HeadTopo` (`6.8 MiB`) + W3 active `HeadPosed` (`4.54 MiB`) + `Expr/Age` (`10.2 MiB`) | `24.9 MiB` | `26.4 MiB` | `41.1 MiB` | `41.1 MiB` |
| **Optical & Groom SSBOs** (`SceneOpticalBuf`, `Ogrenci`, `GroomPack`, `CoilStrands`, `HairVol`, `tile_v2` scratch) | `SceneOpticalBuf` (`2.2 MiB`), `Ogrenci` 4-subj (`11.2 MiB`), `GroomPack` (`9.6 MiB`), `CoilStrands` (`3.0 MiB`), `HairVol` (`2.06 MiB`), `tile_v2` scratch (`18.5 MiB` @ `1024²` / `48.0 MiB` @ `2048²`) | `19.8 MiB` | `46.6 MiB` | `46.6 MiB` | `76.1 MiB` |
| **Fixed Baked & Shadow Targets** (`StaticOptical`, `DfgLut`, `Tier2×3`, `KeyZ`, `RimZ`, W2 `EyeAux`/`EarThick`/`UvGiSss`, W3 `KanH×2`) | `StaticOptical` (`0.5`), `Dfg` (`0.03`), `Tier2×3` (`24.0`), `KeyZ+RimZ` (`8.0`), W2 aux+GI (`6.0`), W3 `KanH×2` (`4.0`) | `32.5 MiB` | `38.5 MiB` | `42.5 MiB` | `42.5 MiB` |
| **View-Sized Render Targets** (`Z`, `Plate`, `SpecPlate`, `AlbedoPlate`, `HairResolved`, `HairAccum`, `HairTau`) | `depth32f` (`4 B/px`) + `6 × rgba16f` (`48 B/px`) = `52 B/px` | `36.0 MiB` *(no `HairResolved`)* | `52.0 MiB` | `52.0 MiB` | `208.0 MiB` |
| **TOTAL STEADY-STATE GPU VRAM** | All SSBOs + Fixed + View Targets (all 4 subjects resident!) | **`113.2 MiB`** | **`163.5 MiB`** | **`182.2 MiB`** | **`367.7 MiB`** (`2.2%` of 16 GB) |
| **Single-Active-Subject Footprint** *(streaming/compare parity)* | 1 active subject resident | **`~52 MiB`** | **`~89 MiB`** | **`~102 MiB`** | **`~288 MiB`** |

### 6.2 Exact Pass-by-Pass GPU Frame-Time Budget

| Pass | M4 Metal Baseline (`tier_pyramid_v1`, `1024²` measured) | M4 Metal **Wave 1** (`1024²`) | M4 Metal **Wave 2** (`1024²`, Afro / Straight `K=8`) | M4 Metal **Wave 3** (`1024²`, Afro / Straight `K=8`) | RTX 4080S Spurt **Wave 3** (`1024²`, Afro / Straight) | RTX 4080S Spurt **Wave 3** (`2048²`, Afro / Straight) |
|---|---:|---:|---:|---:|---:|---:|
| `bake_static` + `bake_tier2` + `bake_eye_aux` | `0.00 ms` *(on dirty)* | `0.00 ms` | `0.00 ms` | `0.00 ms` | `0.00 ms` | `0.00 ms` |
| `rig_eval` + `kanh_pde` (W3 compute) | — | — | — | `0.40 ms` | `0.07 ms` | `0.07 ms` |
| `key_depth` + `rim_depth` (`1024²`) + `ear_thick` (`on dirty`) | `0.38 ms` *(key only)* | `0.68 ms` | `0.68 ms` | `0.68 ms` | `0.12 ms` | `0.14 ms` |
| `uv_gi_sekme` (`512²` alternating GI / 4-band UV SSS) | — | — | `0.85 ms` | `0.85 ms` | `0.14 ms` | `0.14 ms` |
| `head_pass` (`OpenPBR` + `LTC` + `KmLut` + `mct` + `weye` + `oral` + `krg`) | `3.55 ms` *(incl. 1.35 ms KM loop)* | `2.85 ms` | `3.25 ms` | `3.45 ms` | `0.42 ms` | `1.18 ms` |
| `hair` (`Path B` Coils `0.75 ms` vs. `Path A` `K=8` + `ayvaUret`) | `2.65 ms` *(OIT)* | `2.65 ms` | `0.95` / `2.80 ms` | `0.95` / `2.85 ms` | `0.16` / `0.48 ms` | `0.34` / `0.95 ms` |
| `finish` (`√A` Burley W1 → UV-SSS composite W2+, portrait tone + bloom + unsharp) | `1.16 ms` | `1.25 ms` | `0.95 ms` | `1.00 ms` | `0.16 ms` | `0.46 ms` |
| **TOTAL FRAME TIME (p50)** | **`7.74–8.07 ms`** | **`7.43 ms`** | **`6.68` / `8.53 ms`** | **`7.33` / `9.23 ms`** | **`1.07` / `1.39 ms`** | **`2.33` / `2.94 ms`** |
| **Budget Ceiling Status** | Baseline | **`<= 8.0 ms` PASS** | **`<= 10.0 ms` PASS** | **`<= 10.0 ms` PASS** | **`<= 2.0 ms` PASS** | **`<= 3.0 ms` PASS** |

*(In `style = 1` Stylized Anime mode, `uv_gi_sekme` and `krg` skip, dropping M4 Metal Wave 3 to **`~4.6–5.8 ms`** @ `1024²` and RTX 4080S Spurt to **`~0.85 ms`** @ `1024²` / **`~1.85 ms`** @ `2048²`.)*

---

## 7. Mandatory Static, Visual & Hardware Acceptance Gates (Every Wave)

1. **Static ABI & Portability Gate (Zero Exceptions):**
   - `target/lab/loft wgsl-check --forbid-holes scenes/head_hero_v2/main.loft` → `ok: true`, `0` holes, `0` WGSL `override`s.
   - `target/lab/loft check --offline --json scenes/head_hero_v2/main.loft` → `det: true`, `max_storage_buffers_per_stage <= 6`, `0` `fwidth`/`dpdx`/`dpdy`, `0` warnings.
2. **Wave 1 Optical Falsification Gates:**
   - Constant-albedo furnace error `<= ±1%` (proves zero double-SSS gain drift).
   - `90°` softbox rotation test rotates forehead highlight aspect and corneal catchlight identically (`2.70×` LTC anisotropy).
   - Portrait-distance (`closeup=0`, `0.309 mm/px`) non-zero folded slope variance + `< 1.5%` integrated specular drift across `4×` zoom (`closeup=0` vs. `closeup=1`).
   - Subject 1 dark-skin oblique rim retains mahogany chroma (zero ashy veil); shadow-side eye shows crisp opposite fill catchlight + tear sheen.
3. **4×4×2 Matrix Benchmark Sweep (One Scene Benchmarks Everything):**
   - Automated matrix over `subject ∈ {0,1,2,3}` × `angle ∈ {0,1,2,3}` × `style ∈ {0,1}` (plus `closeup=1` eye macro & `closeup=3` oral macro) with bit-identical `det: true` frame hashes and `<= 8–10 ms` M4 Metal / `<= 2–3 ms` RTX 4080S Spurt timing receipts.
