# 4-Tier Pyramid Vertical Slice — Master Coordination Contract & ABI

**Date:** 2026-12-28
**Goal:** Build and prove the **4-Tier Pyramid** (Tier 0 GNM Coarse Rig + Tier 1 Subdivided Mesoscale Sculpt + Tier 2 Compact `Nobody`-style Distilled Portrait Tables + Tier 3 `Nobody`-inspired Voronoi Skin / Caustic Eye / `K=3` Hair) in Loft (`0 LOC` in `crates/`), runnable side-by-side (`tier_mode=0` Baseline GNM vs `tier_mode=1` Full 4-Tier Pyramid) on locked cameras and live Apple M4 Metal.

---

## 1. Strict Global Rules (ALL 4 Astra Ultra Workers MUST Follow)

1. **`0 LOC` in `crates/`** — Do NOT edit any Rust file under `crates/`. All work lives strictly under `out/tier_pyramid_v1/` and `agent_notes/2026-12-28_tier_pyramid_vertical_slice/`.
2. **NO live GPU execution inside workers** — Workers MUST NOT call `loft render`, `loft profile`, or `tools/gpu_lock.sh`. Workers MUST run CPU Python (`$HOME/.local/share/uv/tools/mflux/bin/python -B -u` with `PYTHONPATH="$HOME/.cache/uv/wheels-v6/pypi/scipy/1.18.1-cp312-cp312-macosx_14_0_arm64"` if SciPy is needed), `target/lab/loft wgsl-check --forbid-holes --json <file.wgsl>`, and `target/lab/loft check --offline --json <file.loft>`. The Orchestrator runs all live Apple M4 Metal renders & profiles after integration.
3. **Zero file collisions** — Each worker writes ONLY inside its assigned directory and its assigned coordination note:
   - **Worker 1 (Tier 0 + Tier 1 Geometry):** `out/tier_pyramid_v1/tier1_geom/` + `agent_notes/2026-12-28_tier_pyramid_vertical_slice/01_tier1_subdiv_sculpt_notes.md`
   - **Worker 2 (Tier 2 Distilled Tables):** `out/tier_pyramid_v1/tier2_tables/` + `agent_notes/2026-12-28_tier_pyramid_vertical_slice/02_tier2_distilled_tables_notes.md`
   - **Worker 3 (Tier 3A Skin & Eye Optics):** `out/tier_pyramid_v1/tier3_optics/` + `agent_notes/2026-12-28_tier_pyramid_vertical_slice/03_tier3_skin_eye_optics_notes.md`
   - **Worker 4 (Tier 3B Hair & Side-by-Side Scene):** `out/tier_pyramid_v1/tier3_hair_and_scene/` + `agent_notes/2026-12-28_tier_pyramid_vertical_slice/04_tier3_hair_integration_notes.md`
4. **Coordination via Notes Subfolder:** Read `00_CONTRACT_AND_COORDINATES.md` first. Record exact formulas, measured statistics, table byte sizes, verification logs, and any subtle integration assumptions in your `0X_*_notes.md` file (and check sibling `0X_*_notes.md` if already written!).
5. **Determinism & WGSL hygiene:** `0` WGSL holes (`loft wgsl-check --forbid-holes`), `0 B` workgroup shared memory unless strictly justified, `100% det: true`, no NaNs/Infs, and `<= 6` storage buffers per shader stage.

---

## 2. Canonical Coordinates, Subjects, and Camera Presets

* **Source GNM Data (read-only):**
  * `out/vertical_9_head/02_red_contour_sculpt_loop/elba_gnm.npz` (`17,821` verts, `17,662` quads, `35,324` tris, `46` vertex groups, `253` identity basis, `383` expression basis)
  * `out/vertical_9_head/02_red_contour_sculpt_loop/elba_warp.npz` (`vertices_mm`, `delta_sculpt_mm`, `smile_mm`, `blink_mm`)
  * `out/reference_board/ref_human_dark_skin.jpg` (Subject 0 real portrait reference)
  * `out/reference_board/ref_human_fair_beard_smile.jpg` & `out/reference_board/ref_human_beard_unsplash.jpg` (Subject 1 real portrait references)
  * `/tmp/ediz_nobody_repo/` (MIT-licensed `Nobody` reference codebase: `src/hucre/kubbe.wgsl`, `src/goz/kostik.ts`, `src/goz/goz.wgsl`, `src/kil/kil.wgsl`, `src/doku/ogrencikur.ts`, `src/doku/uret.wgsl`, `src/cizici/yuzey.wgsl`)
* **Coordinate Frame:** Millimeters (`mm`), right-handed, `+X` subject left (viewer right), `+Y` up, `+Z` forward (nose).
  * Approximate GNM bounds: `X ∈ [-134, +134]`, `Y ∈ [65, 408]`, `Z ∈ [-94, +154]`.
  * Head center for camera framing:
    * `closeup = 0` (Full Portrait): target `(0.0, 278.0, 68.0)`, ortho/persp half-height `158.0 mm` (approx 85 mm portrait lens at `dist = 950 mm`, vertical FOV `~19°` so face fills frame cleanly with full crown headroom).
    * `closeup = 1` (1:1 Eye + Cheek + Pore Macro): target `(32.0, 286.0, 118.0)` (left eye + upper cheek + crow's feet), framing half-height `44.0 mm`.
    * `closeup = 2` (1:1 Hairline + Brow + Forehead Macro): target `(0.0, 326.0, 108.0)`, framing half-height `58.0 mm`.
* **Locked Subjects (`subject: 0 | 1`):**
  * **`subject = 0` — Idris Elba / Mature Rich Dark Male:** Uses `elba_warp.npz` likeness base (`vertices_mm` + closed-mouth composed neutral, `smile_mm` for `expr=1`), dark melanin skin (`ref_human_dark_skin.jpg`), tight dark textured fade + crisp short beard + brows/lashes.
  * **`subject = 1` — Weathered Mature Fair Male (~Age 58, `Nobody`-style photoreal study):** Built from `elba_gnm.npz` template + structured mature Northern European identity/age offset (strong brow ridge, subtle cheek/jowl age droop, deep nasolabial + crow's feet + forehead creases, ear cartilage detail), fair weathered skin (`ref_human_fair_beard_smile.jpg` + `ref_human_beard_unsplash.jpg`), swept salt-and-pepper mature hair + brows + lashes + short beard.
* **Canonical Component IDs (`comp_id` in Facet `.w`):**
  * `0 = skin` (head, face, ears, neck)
  * `1 = left_eye` (eyeball globe)
  * `2 = right_eye` (eyeball globe)
  * `3 = upper_teeth_and_gums`
  * `4 = lower_teeth_and_gums`
  * `5 = tongue`
* **Canonical Anatomical Region IDs (`region_id` in Mesh `row0.w`):**
  * `0 = skin_general`
  * `1 = upper_lip`
  * `2 = lower_lip`
  * `3 = left_eye_globe`
  * `4 = right_eye_globe`
  * `5 = teeth`
  * `6 = gums`
  * `7 = tongue`
  * `8 = ears`
  * `9 = mouth_sock`
  * `10 = eyelids_orbital`
  * `11 = nose`
  * `12 = forehead_brow`
  * `13 = cheek_zygomatic`
  * `14 = chin_jaw`
  * `15 = neck`

---

## 3. Exact Binary Table ABI (Little-Endian `f32` / `u32`, Exact Capacities)

All binary files are raw little-endian arrays matching Loft's `struct Quad { v: v4 }` (16 bytes/row) or `struct Word { v: u }` (4 bytes/row).

### A. Worker 1 — `out/tier_pyramid_v1/tier1_geom/`
1. **`MeshTier0.bin`** (`Quad`, capacity **`142,568`** = `2 subjects × 17,821 verts × 4 rows`):
   - Subject `s ∈ {0, 1}`, vertex `vi ∈ [0, 17821)`: base row = `s * 71284 + vi * 4`
   - `row + 0`: `vec4f(pos_neutral_mm.xyz, f32(region_id))`
   - `row + 1`: `vec4f(norm_neutral.xyz, base_ao)` (`base_ao ∈ [0, 1]`)
   - `row + 2`: `vec4f(smile_delta_mm.xyz, strain_smile)` (`strain_smile ∈ [-1, 1]`, negative = compression/wrinkle bunching, positive = stretch)
   - `row + 3`: `vec4f(tan_neutral.xyz, tan_sign)` (unit tangent in UV `u` direction; bitangent = `tan_sign * cross(N, T)`)
2. **`FacetTier0.bin`** (`Quad`, capacity **`105,972`** = `35,324 tris × 3 corners`):
   - Corner `c ∈ [0, 105972)`: `vec4f(f32(vert_idx), u, v, f32(comp_id))`
3. **`MeshTier1.bin`** (`Quad`, capacity **`576,000`** = `2 subjects × 72,000 padded verts × 4 rows`):
   - Exact `1×` Catmull–Clark subdivision of GNM's `17,662` quads → `70,648` quads = `141,296` tris (`V1 <= 72,000` unique verts, unused slots zero-padded).
   - Subject `s ∈ {0, 1}`, vertex `vi ∈ [0, V1)`: base row = `s * 288000 + vi * 4`
   - Exact same 4-row layout as `MeshTier0.bin`, EXCEPT `pos_neutral_mm` and `norm_neutral` include the **Tier 1 tangent-space mesoscale sculpt** (eyelid crease folds, infraorbital tear trough, nasolabial fold shelf, ear helix/antihelix/tragus relief, crow's-feet geometry, brow/glabella furrow, philtrum/lip vermilion roll, SCM neck bands, and subject-specific bone/likeness sculpting) AND `row + 1.w` carries high-res geometric mesoscale cavity/AO!
4. **`FacetTier1.bin`** (`Quad`, capacity **`423,888`** = `141,296 tris × 3 corners`):
   - Corner `c ∈ [0, 423888)`: `vec4f(f32(v1_idx), u, v, f32(comp_id))`
5. **Compact Sculpt Table Proof:** Also emit `Tier1SculptDelta_s0.bin` & `Tier1SculptDelta_s1.bin` (quantized 8-bit/16-bit tangent-space mesoscale displacements) + `tier1_manifest.json` reporting exact vertex/tri counts, zero degenerate faces, zero flipped normals, eye centers (`left_eye_center_mm`, `right_eye_center_mm`, `eye_radius_mm`) for BOTH subjects, and compressed delta KB!

### B. Worker 2 — `out/tier_pyramid_v1/tier2_tables/`
1. **`OgrenciGrid.bin`** (`Quad`, capacity **`73,728`** = `2 subjects × 4 layers × 96 × 96`):
   - Subject `s ∈ {0, 1}`, layer `L ∈ [0, 4)`, texel `(x, y) ∈ [0, 96)²`: row = `s * 36864 + L * 9216 + y * 96 + x`
   - `L = 0`: `(ln_melanin, ln_hemoglobin, color_weight, macro_height_mm)`
   - `L = 1`: `(relief_weight, fine_relief_mm, fine_mel_var, fine_hemo_var)`
   - `L = 2`: `(residual_h_mm, hair_gap_mask, neck_crease_gain, roughness_base)`
   - `L = 3`: `(dome_amp_mm, dome_scale_01, diffuse_redness, oil_sheen_mask)`
2. **`OgrenciCreases.bin`** (`Quad`, capacity **`32,768`** = `2 subjects × 8,192 strokes × 2 rows`):
   - Subject `s`, stroke `i ∈ [0, 8192)`: base row = `s * 16384 + i * 2`
   - `row + 0`: `(u_mm, v_mm, cos_a, sin_a)` (where UV `[0,1]²` maps to `[0, 400]² mm`, matching `Nobody`)
   - `row + 1`: `(sigma_mm, half_len_mm, sym_amp_mm, asym_amp_mm)` (`sigma_mm <= 0` marks unused slot)
3. **`OgrenciSpots.bin`** (`Quad`, capacity **`32,768`** = `2 subjects × 8,192 spots × 2 rows`):
   - Subject `s`, spot `i ∈ [0, 8192)`: base row = `s * 16384 + i * 2`
   - `row + 0`: `(u_mm, v_mm, cos_a, sin_a)`
   - `row + 1`: `(sigma_mm, len_mm, d_ln_melanin, d_ln_hemoglobin)` (`sigma_mm <= 0` marks unused slot)
4. **`OgrenciTileBin.bin`** (`Word`, capacity **`557,056`** = `2 subjects × 278,528` u32s):
   - Tile grid `64 × 64` covering UV `[0, 1]²`.
   - For subject `s`, base word = `s * 278528`:
     * Tile header `t = ty * 64 + tx` (`t ∈ [0, 4096)`): 4 words at `base + t * 4`: `(crease_off, crease_cnt, spot_off, spot_cnt)` where offsets are relative to `base + 16384` (for creases, max `131,072` indices) and `base + 147456` (for spots, max `131,072` indices).
     * Indices store local atom ID `i ∈ [0, 8192)`.
5. **`tier2_ogrenci.wgsl`** (`//@import`-able pure WGSL helper module — NO `@group/@binding` declarations inside imported helper; pass storage arrays/pointers or provide clean pure math functions AND a ready-to-wire `bake_tier2_eval` pattern):
   - NOTE ON LOFT WGSL IMPORT RULES: Remember in WGSL you cannot pass `var<storage>` pointers as function parameters easily in all Naga versions unless declared cleanly; verify with `target/lab/loft wgsl-check --forbid-holes --json`! Provide BOTH:
     1. Pure stateless math functions in `tier2_ogrenci.wgsl` (`t2_bspline_weights(f: f32) -> vec4f`, `t2_eval_crease_atom(...) -> vec3f`, `t2_eval_spot_atom(...) -> vec2f`, `t2_chromophore_to_linear_rgb(ln_mel: f32, ln_hemo: f32, oxy: f32) -> vec3f`, `t2_baseline_gnm_skin(region_id: u32, subj: u32, uv: vec2f) -> vec4f` for `tier_mode=0`), AND
     2. A standalone verified `tier2_unpack_pass.wgsl` / exact copy-ready `bake_tier2_fs` fragment entry showing exact bindings for `OgrenciGrid`, `OgrenciCreases`, `OgrenciSpots`, `OgrenciTileBin` outputting `Tier2Albedo` (`vec4f(ln_mel, ln_hemo, oxy, micro_ao)`) and `Tier2Relief` (`vec4f(dh_du, dh_dv, h_mm, pack_dome_oil)`).
6. **Compact 6-bit Archive Proof:** Also emit `OgrenciCompact_s0.bin` & `OgrenciCompact_s1.bin` (`Nobody` 6-bit delta-encoded equivalent) + `tier2_manifest.json` reporting exact compact byte sizes (target `~250–450 KB` per subject!).

### C. Worker 3 — `out/tier_pyramid_v1/tier3_optics/`
1. **`CorneaCausticLUT.bin`** (`Quad`, capacity **`65,536`** = `64 × 64 × 16`):
   - Indexed as `(lz * 64 + iy) * 64 + ix` where:
     * `ix ∈ [0, 64)`: radial iris position `r_norm ∈ [0, 1]` (`r / R_iris`)
     * `iy ∈ [0, 64)`: azimuth angle relative to projected light direction `phi ∈ [0, pi]` (symmetric)
     * `lz ∈ [0, 16)`: light elevation/incidence `cos_theta_l ∈ [0.05, 1.0]`
   - `Quad = vec4f(caustic_r, caustic_g, caustic_b, focus_sharpness)` (physically normalized so uniform diffuse irradiance integrates cleanly without blowouts, capturing `Nobody`'s opposite-side warm golden caustic crescent through the `IOR=1.376` corneal dome!).
2. **`tier3_voronoi_skin.wgsl`** (`//@import`-able pure WGSL module, zero global bindings, checked with `loft wgsl-check --forbid-holes`):
   - `fn t3_voronoi_skin_domes(p_rest_mm: vec3f, n_macro: vec3f, t_macro: vec3f, b_macro: vec3f, dome_amp_mm: f32, dome_scale_01: f32, pore_mask: f32, strain: f32) -> vec4f` — returns `(dn_t, dn_b, micro_cavity, micro_rough_delta)` using 3D-mm hexagonal/Voronoi cell domes + micro-pores (`Nobody` `kubbe.wgsl` math, evaluated in 3D millimeters!).
   - `fn t3_shade_skin_nobody(P: vec3f, N_macro: vec3f, N_micro: vec3f, V: vec3f, L_key: vec3f, key_col: vec3f, key_vis: f32, fill_col: vec3f, rim_col: vec3f, albedo_lin: vec3f, ln_hemo: f32, rough_base: f32, oil_mask: f32, cavity_ao: f32, thickness_mm: f32, region_id: u32) -> vec4f` — returns `vec4f(diffuse_sss_rgb, spec_luma_hint)` plus helper `fn t3_skin_spec_dual_lobe(...) -> vec3f` implementing `Nobody`'s separate-normal dual-lobe GGX specular (broad macro lobe + sharp micro-dome sebum lobe + grazing LTC sheen) + 4-band wavelength-dependent Burley/hemoglobin SSS wrap!
3. **`tier3_caustic_eye.wgsl`** (`//@import`-able pure WGSL module, zero global bindings, checked with `loft wgsl-check --forbid-holes`):
   - `fn t3_eye_refracted_iris_uv(P_local_mm: vec3f, V_local: vec3f, cornea_r_mm: f32, iris_plane_z_mm: f32) -> vec4f` — returns `(iris_x_mm, iris_y_mm, r_norm, fresnel)` via exact Snell refraction (`IOR=1.376`) through spherical cornea onto recessed concave iris!
   - `fn t3_shade_eye_nobody(P_local_mm: vec3f, N_local: vec3f, V_local: vec3f, L_key_local: vec3f, key_col: vec3f, key_vis: f32, caustic_rgb: vec3f, iris_col_base: vec3f, subj: u32, lid_ao: f32) -> vec3f` — concave fibrous iris (radial stroma, collarette, crypts, limbal ring, dark pupil), opposite-side corneal caustic glow, sclera micro-vessels + pinkish caruncle transition, wet corneal Fresnel catchlights, and lower-lid tear meniscus sparkle!
   - Plus helper `fn t3_sample_caustic_lut_coords(iris_xy_mm: vec2f, iris_r_mm: f32, L_local: vec3f) -> vec3f` returning normalized `(u_r, v_phi, w_elev)` for exact trilinear lookup of `CorneaCausticLUT`!

### D. Worker 4 — `out/tier_pyramid_v1/tier3_hair_and_scene/`
1. **`HairStrands.bin`** (`Quad`, capacity **`294,912`** = `2 subjects × 24,576 strands × 6 rows`):
   - Subject `s ∈ {0, 1}`, strand `i ∈ [0, 24576)`: base row = `s * 147456 + i * 6`
   - `row 0..4`: `vec4f(cp_pos_mm.xyz, radius_mm)` (5 control points = 4 quadratic/linear tapered segments per strand; `radius_mm <= 0` skips unused strand; tip tapers naturally to `0.35×` root radius!)
   - `row 5`: `vec4f(melanin_01, grey_01, family_id_f32, root_ao)` (`family_id`: `0=scalp`, `1=brow`, `2=lash`, `3=beard/stubble`)
   - Draw vertex count per subject: `24,576 strands × 4 segments × 6 verts = 589,824` verts (`cull: none`), `< 1.2 ms` on M4 Metal!
2. **`HairRootMap.bin`** (`Quad`, capacity **`131,072`** = `2 subjects × 256 × 256`):
   - Indexed in GNM UV `[0, 1]²`: `vec4f(kok_follicle_density, tau_root_shadow, scalp_tint_darkness, stubble_mask)` — gives `Nobody`'s smooth root-into-skin fade and micro-follicle shadow!
3. **`tier3_hair_k3.wgsl`** (`//@import`-able module, checked with `loft wgsl-check --forbid-holes`):
   - Faithful Loft WGSL port of `Nobody`'s `kil.wgsl` Marschner R / TT / TRT hair shading + soft root-to-tip alpha fade + `K=3` deterministic front-weighted coverage/transmittance composite (`HairAccum` + `HairTau` + depth-priority front-bias weight so outer strands don't bleed ghosted scalp!).
4. **`tier_pyramid_compare.loft` & `tier_pyramid_compare.wgsl`**:
   - Complete integrated dual-mode Loft scene (`1024×1024`) with strictly alphabetical `param`s:
     * `param closeup: f = 0 in 0..2`
     * `param expr: f = 0 in 0..1`
     * `param subject: f = 0 in 0..1`
     * `param tier_mode: f = 1 in 0..1`
     * `param yaw: f = 17 in -55..55`
   - Pass DAG (max `<= 6` storage buffers per pass, `0 B` shmem, `100% det: true`):
     1. `bake_tier2 on dirty(subject)` → writes `Tier2Albedo` (`rgba16f 1024x1024`), `Tier2Relief` (`rgba16f 1024x1024`)
     2. `key_depth` → writes `KeyZ` (`depth32f 1024x1024`)
     3. `head_pass` → writes `Plate` (`rgba16f 1024x1024`), `SpecPlate` (`rgba16f 1024x1024`), `Z` (`depth32f 1024x1024`)
        - When `tier_mode < 0.5`: draws **Baseline GNM (Tier 0)** (`MeshTier0`/`FacetTier0`, `105,972` verts, flat generic baseline skin, simple glossy eye, no Voronoi domes, no Tier 2 tables, no root fade).
        - When `tier_mode >= 0.5`: draws **Full 4-Tier Pyramid** (`MeshTier1`/`FacetTier1`, `423,888` verts, `Tier2Albedo` + `Tier2Relief` unpacked live from compact ~300 KB tables, `tier3_voronoi_skin` 3D-mm epidermal domes + dual-lobe specular + 4-band SSS, `tier3_caustic_eye` with `CorneaCausticLUT`, and `HairRootMap` root fade!).
     4. `hair_pass` → writes `HairAccum` (`rgba16f 1024x1024`), `HairTau` (`rgba16f 1024x1024`) (`blend: additive`; in `tier_mode < 0.5`, draws a minimal coarse baseline cap/strands or skips to isolate full pyramid gain — let's make `tier_mode=0` show **Baseline GNM + simple un-faded baseline hair** OR raw baseline head with clean hair comparison clearly documented!).
     5. `finish` → writes `Swapchain` (screen-space 4-band SSS blur on `Plate` + separate `SpecPlate` re-addition + `K=3` hair transmittance resolve + clean studio portrait backdrop + AgX/filmic tone map!).
   - Also write a small helper `test_stub_tables.py` ONLY if needed for Worker 4's isolated `loft check --offline`, OR simply verify WGSL with `loft wgsl-check --forbid-holes` and `loft check --offline` once all 4 workers' `.bin` files exist!

---

## 4. Verification Gate (Orchestrator Post-Merge)

After all 4 Astra Ultra workers complete and post their coordination notes (`01_*` .. `04_*`), the Orchestrator will:
1. Verify all 4 binary outputs + WGSL modules with `target/lab/loft wgsl-check --forbid-holes --json` and `target/lab/loft check --offline --json`.
2. Render **locked-camera side-by-side plates** live on Apple M4 Metal (`--precision f32 --variant det-only`):
   - Subject 0 (Idris Elba): `tier_mode=0` vs `tier_mode=1` (portrait, 1:1 eye+cheek macro, 1:1 hairline+brow macro, AND `expr=1` GNM smile!).
   - Subject 1 (Weathered Fair Mature): `tier_mode=0` vs `tier_mode=1` (portrait, 1:1 eye+cheek macro, 1:1 hairline+brow macro, AND `expr=1` GNM smile!).
3. Profile live M4 Metal frame times (`tier_mode=0` vs `tier_mode=1`).
4. Visually inspect all renders and native 1:1 crops and deliver a brutal, honest side-by-side comparison.
