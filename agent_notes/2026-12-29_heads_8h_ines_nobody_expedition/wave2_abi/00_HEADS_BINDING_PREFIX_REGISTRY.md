# Human Heads Wave 1–3 `stdlib/` Global Prefix & `@group/@binding` Collision Registry

**Author:** Helium-H20 (Global Prefix & Binding Collision Guard — read-only code audit)  
**Date:** 2026-12-29  
**Scope:** All `stdlib/` modules (`lighting/`, `skin/`, `materials/`, `character/`, `groom/`, `post/`, plus global cross-checks against `stdlib/**`, `crates/**`, and `out/tier_pyramid_v1/`)  
**Hard Constraints Enforced:**
1. Zero symbol prefix collisions across all linked `stdlib/` `.wgsl` / `.loft` modules.
2. Loft ABI group contract (`BindAccess::group()` in `crates/loft-ir/src/bundle.rs:84-92` & `naga_link.rs:348-352,509-527`).
3. **`<= 6` storage buffers (SSBOs) per shader stage** across every Wave 1–3 pass (matches `FuseCostBudget::default()` in `crates/loft-passes/src/naga_fuse.rs:23`), **`<= 4` storage textures**, and **`<= 8` sampled reads** where DAG fusion applies.

> **Status Note:** Neither `stdlib/skin/` nor `stdlib/character/` exists yet in the workspace, and none of the 12 Wave 1–3 target `.wgsl` files exist on disk yet. Every collision check below was run against the live workspace via `rg` and AST/regex scans.

---

## 1. Executive Summary — Collisions Caught & Resolutions

| Severity | Proposed Prefix | Target Module | Existing Owner (Conflict) | Resolution |
|---|---|---|---|---|
| **BLOCKER** | `CSM_` / `csm_` | `stdlib/character/continuum_shape_macro.wgsl` | **`stdlib/lighting/csm.loft:5-82`** (Cascaded Shadow Maps: `CSM_CASCADE_COUNT`, `CSM_DEFAULT_PCF_TAPS`, `CSM_GOLDEN_ANGLE`, `CSM_TAU`, `CSM_DEFAULT_BLEND_MARGIN`, `CsmCascadeRow`, `csm_rotation_angle`, `csm_texel_size`, `csm_snap_texel_xy`, `csm_ndc_to_uv`, `csm_receiver_normal_bias`) | **REJECT `CSM_`/`csm_`.** Reassign to **`SHPM_` / `shpm_`** (`0` hits in `stdlib/` & `crates/`). Alternatives also clean: `CSHM_`/`cshm_`, `CSMAC_`/`csmac_`. |
| **AVOIDED** | `km_` *(rejected)* | `stdlib/skin/km_lut.wgsl` | **`stdlib/materials/karst.wgsl:20-186`** (also used by `karst_solid_bake.wgsl:65,246-268` and `continuum_nature_pages.wgsl:280`) — owns `km_Mark`, `km_tangent`, `km_random`, `km_address`, `km_noise`, `km_band`, `km_cut`, `km_oblique`, `km_profile`, `km_vein`, `km_pocket`, `km_add`, `km_rough` | **Confirmed:** **`SKM_` / `skm_`** has `0` hits in `stdlib/` & `crates/`. |
| **WATCH** | `SM_` / `sm_` | `stdlib/skin/micro_breakup.wgsl` | No exact `SM_`/`sm_` symbol collision. Proximity only: `smin`/`smax` (`stdlib/sdf/solid.loft:18,67`), `smooth01` (`stdlib/audio/core/gestures.loft:3`), `smooth_falloff` (`stdlib/sculpt/brushes.loft:35`), local `var sm` (`stdlib/field/vol_sculpt_live.wgsl:367`), local `var small` (`stdlib/materials/continuum_mucosa.wgsl:68`). | **PASS** with `sm_`/`SM_` underscore prefix. Never declare bare `sm` as a local or module-scope variable. |
| **WATCH** | `STYL_` / `styl_` | `stdlib/post/stylized_portrait.wgsl` | No exact `STYL_`/`styl_` symbol collision. `stdlib/textures/pixar_stylized_study.{loft,wgsl}` defines `stylized_plush_felt_moss`. | **PASS** with `styl_`/`STYL_` underscore prefix. Do not use `stylized_` as a prefix. |
| **WATCH** | `LTC_` / `ltc_` | `stdlib/lighting/ltc_rect.wgsl` | `0` code symbols. Comment-only mentions of Zeltner `ltc-sheen` in `openpbr.wgsl:6`, `openpbr_mx.wgsl:56`, `skin_eyes.wgsl:19`, `woven_cloth.wgsl:1-2`, `micro_surface.loft:7`. | **PASS** (`LTC_`/`ltc_`). |

---

## 2. Canonical Wave 1–3 Prefix Registry (Zero-Collision Verified)

Every `const`, `override` *(avoid — use uniform/const per `09_uv_gi_pde_strain_spec.md`)*, `struct`, `fn`, `alias`, and module-scope `var` in each file **MUST** start with its assigned prefix (UPPER_CASE for `const`, PascalCase `Prefix*` or `PREFIX_*` for structs, snake_case `prefix_*` for functions/vars).

| Wave | Module Path | Approved Prefix (Const / Fn) | Type Prefix | Collision Check (`stdlib/` + `crates/` + `out/tier_pyramid_v1/`) | Notes & Spec Alignment |
|---|---|---|---|---|---|
| W1 | `stdlib/lighting/ltc_rect.wgsl` | `LTC_` / `ltc_` | `Ltc*` | **0 code hits** | Pure helper + `16×16` `rgba16float` LUT (`06_ltc_softbox_math_spec.md`). Do not collide with `openpbr.wgsl` `op_zeltner_albedo`. |
| W1 | `stdlib/skin/km_lut.wgsl` | `SKM_` / `skm_` | `Skm*` | **0 hits** | Avoids `karst.wgsl` `km_*`. Runtime `64×64×4` `rgba16float` 3D LUT (`128 KiB`, `07_burley_pegim_kbportre_spec.md`). |
| W1 | `stdlib/post/portrait_camera.wgsl` | `PCAM_` / `pcam_` | `Pcam*` | **0 hits** | 85 mm pinhole portrait camera helpers; must not redefine `Frame` (`prelude.wgsl:1`). |
| W1 | `stdlib/skin/micro_breakup.wgsl` | `SM_` / `sm_` | `Sm*` | **0 exact hits** | Avoid bare `sm` local name. Watch `smin`/`smax` (`sdf/solid.loft`). |
| W1 | `stdlib/materials/micro_cavity_transport.wgsl` | `MCT_` / `mct_` | `Mct*` | **0 hits** | Pure math / helper module; 0 SSBOs required if using passed params/textures. |
| W1 | `stdlib/materials/kac_rice_glints.wgsl` | `KRG_` / `krg_` | `Krg*` | **0 hits** | Coexists cleanly with `stdlib/materials/glint_ggx.wgsl` (`GLINT_`/`glint_`/`GlintParams`). |
| W1 | `stdlib/character/wet_eye_optics.wgsl` | `WEYE_` / `weye_` | `Weye*` | **0 hits** | Do not reuse `eye_tissue` (`stdlib/textures/skin_maps.wgsl:28`) or `corneal_offset` (`stdlib/domains/skin_eyes.wgsl:15`). |
| W1 | `stdlib/character/oral_aperture.wgsl` | `ORAL_` / `oral_` | `Oral*` | **0 hits** | 33-pt lip aperture + 17-pt incisal arch (`08_ines_optics_oral_ear_spec.md` recommends `INES_ORAL_*` — normalize to `ORAL_*`/`oral_*` in `stdlib/`). |
| W1 | `stdlib/character/continuum_shape_macro.wgsl` | **`SHPM_` / `shpm_`** *(replaces colliding `CSM_`)* | `Shpm*` | **0 hits** (`CSM_` **REJECTED** — owned by `stdlib/lighting/csm.loft`) | Also clean if preferred: `CSHM_`/`cshm_`, `CSMAC_`/`csmac_`. Avoid `MSH_`/`msh_` (owned by `stdlib/mesh/mesh_surface.wgsl:8-41`). |
| W2 | `stdlib/groom/dual_groom_v2.wgsl` | `DG_` / `dg_` | `Dg*` | **0 hits** | Avoid `HairParams` & `hair_fresnel` (already duplicated in `stdlib/physics/hair*` vs `stdlib/materials/hair_marschner*`). |
| W2 | `stdlib/lighting/uv_gi_sekme.wgsl` | `UGI_` / `ugi_` | `Ugi*` | **0 hits** | UV-space GI `sekme`/`topla` passes (`09_uv_gi_pde_strain_spec.md`); **0 B workgroup shmem, 0 `override`**. |
| W2 | `stdlib/post/stylized_portrait.wgsl` | `STYL_` / `styl_` | `Styl*` | **0 exact hits** | Coexists with `pixar_stylized_study` (`stylized_plush_felt_moss`). |

### Additional Reserved Prefixes Already Owned by Adjacent `stdlib/` Modules (Do Not Reuse)
- `OP_` / `op_` / `openpbr_` (`stdlib/materials/openpbr.wgsl`)
- `GLINT_` / `glint_` (`stdlib/materials/glint_ggx.wgsl`)
- `CONTINUUM_` / `continuum_` (`stdlib/materials/continuum.wgsl`)
- `CSM_` / `csm_` (`stdlib/lighting/csm.loft` — Cascaded Shadow Maps)
- `KM_` / `km_` (`stdlib/materials/karst.wgsl`)
- `KMB_` / `kmb_` (`stdlib/geometry/karst_mesh_bake.wgsl`)
- `MSH_` / `msh_` (`stdlib/mesh/mesh_surface.wgsl`)
- `LOFT_` / `loft_` (`stdlib/core/prelude.wgsl` + compiler-emitted symbols)
- `HAIR_` / `hair_` (existing modules — see §3)
- `SKIN_` / `skin_` (existing `skin_eyes`, `skin_maps`, `continuum_skin`, `stretching_dermis`, `anisotropic_dermis`)

---

## 3. Pre-Existing `stdlib/` Symbol Collisions (Import Hazard Watchlist)

Do **not** transitively `//@import` both sides of any pair below into the same linked shader module:

1. **`HairParams` struct:** `stdlib/physics/hair.{loft,wgsl}` (`hair_sim.wgsl:20`) **vs.** `stdlib/materials/hair_marschner.{loft,wgsl}` (`hair_marschner.wgsl:5`).
2. **`hair_fresnel` fn:** `stdlib/physics/hair_draw.wgsl:356` **vs.** `stdlib/materials/hair_marschner.wgsl:68`.
3. **`skin_tangent` fn:** `stdlib/materials/stretching_dermis.wgsl:60` **vs.** `stdlib/materials/anisotropic_dermis.loft:7`.
4. **`skin_deformation_strain` fn:** `stdlib/sdf/continuum_skin.loft:4` **vs.** `stdlib/materials/stretching_dermis.wgsl:3`.
5. **`Frame` struct:** `stdlib/core/prelude.wgsl:1` **vs.** `stdlib/core/frame_uniform.wgsl:5` (identical ABI; `naga_link.rs:348-352` deduplicates `@group(0) @binding(0)` when address space matches).

---

## 4. Loft `@group` ABI & Resource Budget Rules

### Exact Compiler / Linker Group Mapping (`crates/loft-ir/src/bundle.rs:84-92`)
| Group | `BindAccess` / Purpose | WGSL Declaration | Linker / Fuse Rule |
|---|---|---|---|
| **`@group(0)`** | Engine-global (reserved) | `@binding(0) var<uniform> frame: Frame;` (`prelude.wgsl:10`)<br>`@binding(2) var<storage, read> loft_params: array<vec4<f32>>;` (`prelude.wgsl:12`)<br>`@binding(3)` reserved for `step_u` (`online_nrc.wgsl:59`) | `naga_link.rs:348-352` deduplicates by `(0, binding)` and fails with `E520` on address-space mismatch. **Never put module-specific textures or SSBOs in `@group(0)`.** *(Note: standalone unlinked post shaders `agx_postfx.wgsl`, `dual_kawase.wgsl`, `preview_blit.wgsl` use `@group(0)` only as standalone passes; `portrait_camera.wgsl` and `stylized_portrait.wgsl` must NOT declare `@group(0)` bindings if linked with `prelude.wgsl`.)* |
| **`@group(1)`** | `BindAccess::ReadStorage` | `var<storage, read>` | Read-only SSBOs. Counted toward the `<= 6` SSBO/stage budget. |
| **`@group(2)`** | `BindAccess::ReadWriteStorage` | `var<storage, read_write>` | Read-write SSBOs. Counted toward the `<= 6` SSBO/stage budget. |
| **`@group(3)`** | Textures, samplers, TLAS | `texture_2d`, `texture_3d`, `texture_depth_2d`, `texture_storage_2d`, `sampler`, `acceleration_structure` | Does **not** consume SSBO slots. `bake_tex.rs:35,39` reserves `@group(3) @binding(2)` for sampler and `3+i` for baked textures inside bake kernels. |

### Hard Per-Stage Limits (`crates/loft-passes/src/naga_fuse.rs:23,194`)
- **`max_storage_buffers`: `6`** (fusion hard clamp: `.min(8)`; device ray-query request cap: `32` in `crates/loft-native/src/ray_query.rs:17`).
- **`max_storage_textures`: `4`** (fusion hard clamp: `.min(4)`).
- **`max_sampled_reads`: `8`**.
- **Rule for Human Head Wave 1–3:** Every pass (including `loft_params` at `@group(0) @binding(2)` whenever referenced!) **MUST keep active SSBOs `<= 6`**, storage textures `<= 4`, and sampled textures `<= 8` (preferring `@group(3)` LUT/G-buffer textures over SSBOs for read-only tables like LTC, KM, and UV GI radiance).

> **Note on Legacy Baseline Debt (Do NOT Copy!):**
> - `out/tier_pyramid_v1/tier3_hair_and_scene/tier_pyramid_compare.wgsl` binds **12** read SSBOs in `@group(1)` (`@binding(0..11)`) + `loft_params` = **13 SSBOs**.
> - `stdlib/groom/tile.wgsl` declares **13 SSBOs** across the module (`@group(1) @binding(0..6)` + `@group(2) @binding(0..5)`). **Verify individual entry-point counts** (e.g., `bin_scatter` uses `ScreenSegs`, `MetaIn`, `OffsetsIn`, `TileCursors`, `TileSegIds` = 5 SSBOs; `resolve_main` uses `ScreenSegs`, `IdsIn`, `OffsetsIn`, `TileCursors`, `BinMeta`, `ReplayStateOut` = 6 SSBOs — **at ceiling, 0 headroom!**).
> - `stdlib/lighting/reciprocal_hrc.wgsl` (16 SSBOs) and `stdlib/lighting/online_nrc.wgsl` (11 SSBOs) exceed the fusion cap.

---

## 5. Collision-Free `@group/@binding` Allocation & `<= 6` SSBO Proof per Pass

Pure helper modules (`ltc_rect.wgsl`, `km_lut.wgsl`, `portrait_camera.wgsl`, `micro_breakup.wgsl`, `micro_cavity_transport.wgsl`, `kac_rice_glints.wgsl`, `continuum_shape_macro.wgsl`, `stylized_portrait.wgsl`) **MUST declare zero global `@group/@binding` variables** — accept resources/textures/structs as function arguments so callers compose them freely without binding collisions or hidden SSBO inflation.

### A. Pure-Function Modules (`0` Global Bindings, `0` SSBOs)
| Module | Global Bindings | Signature Strategy |
|---|---|---|
| `stdlib/lighting/ltc_rect.wgsl` | **None** | Take `ltc_lut: texture_2d<f32>, smp: sampler` (or pass sampled `vec4f`) |
| `stdlib/skin/km_lut.wgsl` | **None** | Take `km_lut: texture_3d<f32>, smp: sampler` (`64×64×4 rgba16float`, `128 KiB`) |
| `stdlib/post/portrait_camera.wgsl` | **None** | Pure math on `PcamParams` struct / `Frame` uniform |
| `stdlib/skin/micro_breakup.wgsl` | **None** | Pure math on `SmParams` + footprint inputs |
| `stdlib/materials/micro_cavity_transport.wgsl` | **None** | Pure math on `MctParams` |
| `stdlib/materials/kac_rice_glints.wgsl` | **None** | Pure math on `KrgParams` |
| `stdlib/character/continuum_shape_macro.wgsl` | **None** | Pure math on `ShpmParams` |
| `stdlib/post/stylized_portrait.wgsl` | **None** | Helper called by a thin post pass declaring `@group(3)` textures only |

### B. Stateful / Multi-Pass Modules (`@group/@binding` Allocation Table)

Every pass below uses **`<= 6` SSBOs** (including `@group(0) @binding(2) loft_params` when used) and keeps `@group(3)` storage textures `<= 4`.

#### Pass 1 — `stdlib/character/wet_eye_optics.wgsl` (`WEYE_`/`weye_`)
| Group / Binding | Resource Name | Access / Type | Role |
|---|---|---|---|
| `@group(0) @binding(0)` | `frame` | `uniform Frame` | Camera / sun (shared prelude) |
| `@group(0) @binding(2)` | `loft_params` | `storage, read array<vec4f>` *(SSBO #1)* | Tunables (optional) |
| `@group(1) @binding(0)` | `weye_lid_profile` | `storage, read array<f32>` *(SSBO #2)* | 128-pt live lid-crest `uv.y` profile (`08_ines_optics_oral_ear_spec.md:396`) |
| `@group(3) @binding(0)` | `weye_caustic_lut` | `texture_2d<f32>` | Cornea caustic LUT (moved out of `@group(1)` SSBO!) |
| `@group(3) @binding(1)` | `weye_iris_tex` | `texture_2d<f32>` | Iris albedo / height |
| `@group(3) @binding(2)` | `weye_smp` | `sampler` | Linear clamp sampler |
- **Stage Totals:** **SSBO = 2 / 6**, StorageTex = 0 / 4, SampledTex = 2 / 8.

#### Pass 2 — `stdlib/character/oral_aperture.wgsl` (`ORAL_`/`oral_`)
| Group / Binding | Resource Name | Access / Type | Role |
|---|---|---|---|
| `@group(0) @binding(0)` | `frame` | `uniform Frame` | Camera / sun |
| `@group(1) @binding(0)` | `oral_contour_buf` | `storage, read array<vec4f>` *(SSBO #1)* | Packed 33-pt lip rim + 17-pt incisal arch (`50 vec4f = 800 B`) |
| `@group(3) @binding(0)` | `oral_mucosa_tex` | `texture_2d<f32>` | Optional wet mucosa / tongue map |
| `@group(3) @binding(1)` | `oral_smp` | `sampler` | Linear sampler |
- **Stage Totals:** **SSBO = 1 / 6**, StorageTex = 0 / 4, SampledTex = 1 / 8.
- *Combined Head Shade Pass (`wet_eye_optics` + `oral_aperture` + `ltc_rect` + `km_lut` + `micro_breakup` + `mct` + `krg` + `shpm`):*
  - SSBOs: `loft_params` (#1) + `weye_lid_profile` (#2) + `oral_contour_buf` (#3) + optional `head_verts` (#4) + optional `head_facets` (#5) = **5 / 6 SSBOs** (1 slot spare!).
  - Sampled textures: `ltc_lut` (#1) + `km_lut` (#2) + `weye_caustic_lut` (#3) + `weye_iris_tex` (#4) + `ugi_irradiance` (#5) + `key_depth` (#6) = **6 / 8** (2 slots spare!).

#### Pass 3 — `stdlib/lighting/uv_gi_sekme.wgsl` (`UGI_`/`ugi_`, 2 compute passes)
Per `09_uv_gi_pde_strain_spec.md` (`512×512` UV atlas, 16-slot hit reservoir, **0 B shmem, 0 `override`**):

*3a. `ugi_sekme_cs` (raytrace 1 ray/texel into 16-slot reservoir)*
| Group / Binding | Resource Name | Access / Type | Role |
|---|---|---|---|
| `@group(0) @binding(0)` | `frame` | `uniform Frame` | Frame / seed / eye |
| `@group(0) @binding(2)` | `loft_params` | `storage, read array<vec4f>` *(SSBO #1)* | Bounce params (replaces WGSL `override`) |
| `@group(1) @binding(0)` | `ugi_bvh_nodes` | `storage, read array<vec4f>` *(SSBO #2)* | Deterministic 16-bin SAH proxy BVH |
| `@group(1) @binding(1)` | `ugi_bvh_tris` | `storage, read array<vec4f>` *(SSBO #3)* | Proxy triangle vertices + packed UVs |
| `@group(2) @binding(0)` | `ugi_hits` | `storage, read_write array<u32>` *(SSBO #4)* | `512×512×16` hit-UV reservoir (`16.0 MiB`) |
| `@group(3) @binding(0)` | `ugi_uv_pos` | `texture_2d<f32>` | UV G-buffer position |
| `@group(3) @binding(1)` | `ugi_uv_nrm` | `texture_2d<f32>` | UV G-buffer normal |
- **Stage Totals:** **SSBO = 4 / 6**, StorageTex = 0 / 4, SampledTex = 2 / 8.

*3b. `ugi_topla_cs` (gather reservoir into `rgba16float` UV irradiance texture)*
| Group / Binding | Resource Name | Access / Type | Role |
|---|---|---|---|
| `@group(0) @binding(0)` | `frame` | `uniform Frame` | Frame / sun |
| `@group(1) @binding(0)` | `ugi_hits_rd` | `storage, read array<u32>` *(SSBO #1)* | Read-only view of `ugi_hits` |
| `@group(3) @binding(0)` | `ugi_direct_uv` | `texture_2d<f32>` | Direct irradiance in UV space |
| `@group(3) @binding(1)` | `ugi_albedo_uv` | `texture_2d<f32>` | Albedo in UV space |
| `@group(3) @binding(2)` | `ugi_irrad_prev` | `texture_2d<f32>` | Temporal history |
| `@group(3) @binding(3)` | `ugi_irrad_out` | `texture_storage_2d<rgba16float, write>` | Output UV GI texture (StorageTex #1) |
- **Stage Totals:** **SSBO = 1 / 6**, StorageTex = 1 / 4, SampledTex = 3 / 8.

#### Pass 4 — `stdlib/groom/dual_groom_v2.wgsl` (`DG_`/`dg_`, tiled hair/vellus v2)
Fits `vellus` inside `tile.wgsl`'s segment budget (`10_vellus_tutamkod_spec.md:144` — `48,000` vellus segs = `10.2%` of `472,000`). To stay strictly `<= 6` SSBOs per entry point (fixing `tile.wgsl`'s 6/6 ceiling):
- **Consolidate** `MetaIn`/`CountsIn`/`OffsetsIn`/`IdsIn`/`ReplayFlagsIn` reads per stage and **pack `dg_bin_meta`** into a single `array<u32>` header region where needed.
- **Stage `dg_vellus_emit_cs`:** `loft_params` (g0b2, #1), `dg_tris_uv` (g1b0, #2), `dg_ayva_mask` (g1b1, #3), `dg_screen_segs` (g2b0, #4), `dg_bin_meta` (g2b1, #5) → **SSBO = 5 / 6**, StorageTex = 0 / 4.
- **Stage `dg_bin_count_cs` / `dg_bin_scatter_cs`:** `dg_screen_segs` (g1b0, #1), `dg_bin_meta` (g1b1, #2), `dg_tile_offsets` (g1b2, #3), `dg_tile_counts_or_cursors` (g2b0, #4), `dg_tile_seg_ids` (g2b1, #5) → **SSBO = 5 / 6**, StorageTex = 0 / 4.
- **Stage `dg_resolve_main_cs`:** `dg_screen_segs` (g1b0, #1), `dg_tile_offsets` (g1b1, #2), `dg_tile_seg_ids` (g1b2, #3), `dg_bin_meta_rw` (g2b0, #4), `dg_replay_state_rw` (g2b1, #5), `dg_depth` (g3b0, sampled depth), `dg_hair_out` (g3b1, `rgba16float` storage) → **SSBO = 5 / 6**, StorageTex = 1 / 4, SampledTex = 1 / 8.
- **Stage `dg_resolve_replay_cs`:** `dg_screen_segs` (g1b0, #1), `dg_tile_offsets` (g1b1, #2), `dg_tile_seg_ids` (g1b2, #3), `dg_bin_meta` (g1b3, #4), `dg_replay_state_in` (g1b4, #5), `dg_depth` (g3b0), `dg_hair_out` (g3b1) → **SSBO = 5 / 6**, StorageTex = 1 / 4, SampledTex = 1 / 8. *(Replay flags folded into `dg_bin_meta` to drop from 6 → 5 SSBOs!)*

#### Pass 5 — `stdlib/post/stylized_portrait.wgsl` (`STYL_`/`styl_`)
| Group / Binding | Resource Name | Access / Type | Role |
|---|---|---|---|
| `@group(0) @binding(0)` | `frame` | `uniform Frame` | Frame params |
| `@group(0) @binding(2)` | `loft_params` | `storage, read array<vec4f>` *(SSBO #1)* | Style weights |
| `@group(3) @binding(0)` | `styl_color_in` | `texture_2d<f32>` | HDR portrait plate |
| `@group(3) @binding(1)` | `styl_depth_in` | `texture_depth_2d` | Scene depth |
| `@group(3) @binding(2)` | `styl_guide_in` | `texture_2d<f32>` | Normal / mask guide |
| `@group(3) @binding(3)` | `styl_out` | `texture_storage_2d<rgba16float, write>` | Output (compute path; omit if frag) |
- **Stage Totals:** **SSBO = 1 / 6**, StorageTex = 1 / 4, SampledTex = 3 / 8.

---

## 6. Verification Checklist for Wave 2–3 Implementers

Before merging any Wave 1–3 `.wgsl` file into `stdlib/`, run:
1. `rg -n '^\s*(fn|struct|const|override|var(<[^>]+>)?|alias)\s+' <new_file.wgsl>` — verify 100% of top-level symbols use the assigned prefix from §2 (**never** `CSM_`/`csm_`, `km_`, `MSH_`/`msh_`).
2. `rg -n 'var<storage' <new_file.wgsl>` — verify **every individual entry point** references **`<= 6`** storage buffers (counting `@group(0) @binding(2) loft_params` if referenced).
3. `rg -n 'var<workgroup>|^override\s+' <new_file.wgsl>` — confirm `0` hits in deterministic/fusion-safe modules (`uv_gi_sekme.wgsl` mandates `0 B` shmem and `0` `override`).
4. `rg -n '@group\(0\)' <new_file.wgsl>` — only `frame` (`@binding(0)`) and `loft_params` (`@binding(2)`), matching `stdlib/core/prelude.wgsl:10,12`.
5. Avoid pairing `stdlib/physics/hair*` with `stdlib/materials/hair_marschner*` or `stdlib/materials/stretching_dermis.wgsl` with `stdlib/materials/anisotropic_dermis.loft` in the same link unit (§3).

*Generated from read-only inspection of `stdlib/`, `crates/`, and `agent_notes/2026-12-29_heads_8h_ines_nobody_expedition/wave1_helium/`. Zero source files modified.*
