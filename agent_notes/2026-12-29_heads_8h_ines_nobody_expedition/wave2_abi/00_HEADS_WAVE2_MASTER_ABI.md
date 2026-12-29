# `L2` Frozen Wave 2 Human Heads Master ABI & 3-Astra-Ultra Ownership Contract

> **Document Authority:** `L2` Single Source of Truth for Wave 2 Construction (Supersedes all pre-freeze draft prefixes, slot indices, and ownership notes)  
> **Author:** `Neon-H10` — Wave 2 Human Heads Master ABI & 3-Astra-Ultra Ownership Architect (**READ-ONLY on code**)  
> **Date:** `2026-12-29` · **Expedition:** 8-Hour Human Heads (`Inés × Nobody × Loft` → `9.0–9.5/10`)  
> **Git Anchor:** `aee3fe73` (`main`) + Wave 1 Cambium lanes (`exp/h1-optics`, `exp/h2-skin`, `exp/h3-shape-eye`)  
> **Target Fleet:** 3 Parallel **GPT-6.3-Astra Ultra** Builders with strictly disjoint file ownership (`Astra-H2A-CoreLibs`, `Astra-H2B-DualGroom`, `Astra-H2C-HeadHeroV2`).

---

## 0. Non-Negotiable Expedition Red Lines (Zero Exceptions)

Every file produced by `Astra-H2A`, `Astra-H2B`, and `Astra-H2C` MUST satisfy ALL eight red lines simultaneously:

| # | Red Line | Hard Quantitative Ceiling | Automated Gate |
|---:|---|---|---|
| **RL-1** | **Zero Rust Core Changes** | **`0 LOC`** added/modified/untracked in `crates/` *(ignore pre-existing Dec-21 dirty `crates/loft-passes/src/{cache,lib}.rs` in primary checkout; never stage them)* | `git diff --stat crates/` empty in every lane & commit |
| **RL-2** | **Storage Buffers per Stage** | **`<= 6` SSBOs/stage** (counting `@group(0) @binding(2) loft_params` whenever read!) | `loft check --offline --json` (`max_storage_per_stage <= 6`) |
| **RL-3** | **Zero WGSL `override` Keywords** | **`0`** occurrences of WGSL `override` anywhere (guards `wgpu 30` / `naga 29` Vulkan crash). Auto-detect capacities/tiers/dims via `arrayLength(&Buf)`, 64 B headers, `textureDimensions`, `sys::frame.size.xy`. | `rg '^\s*override\b'` returns `0` hits |
| **RL-4** | **100% Determinism** | **`100% det: true`** across every pass; **`0`** `fwidth`/`dpdx`/`dpdy`; **`0`** `sin()` hashes; **`0`** `eye.w` clock reads; bit-identical 2-run RGBA SHA-256. | `loft check --offline --json` (`all det == true`) + 2× SHA-256 |
| **RL-5** | **Workgroup Shared Memory** | **`0 B` shmem** in all skin, eye, oral, lens, post, GI, PDE, rig, and `living_huy` passes; **`<= 5,132 B` (`5.0 KiB`)** strictly inside `stdlib/groom/dual_groom_v2.wgsl` (`K=8` rasterizer) & `2.5 KiB` replay / `1.0 KiB` scan. | `loft check --offline --json` (`max_workgroup_shmem_bytes`) |
| **RL-6** | **Per-Hero Canonical Shipping Size** | **`< 500 KiB` (`<= 512,000 B`)** per hero (`Tier0Macro` `37.92 KiB` + `Tier1CreaseDelta` `145.75 KiB` + `OGRENCI1` `272.21 KiB` + `EarRbfAndOptical` `6.25 KiB` = **`462.14 KiB`**); **`0` PNGs**; **`0` Gaussian/SPZ splats**. | Manifest byte audit (`<= 512,000 B`/hero) |
| **RL-7** | **Frame-Time Ceilings (`1024²`, `f32`, `det-only`)** | **Apple M4 Metal:** **`<= 8.0 ms`** Wave 1 / **`<= 10.0 ms`** Wave 2 (`~6.4–7.5 ms` Afro coils, `~8.5–9.5 ms` Straight `K=8`). **Vast.ai RTX 4080S Spurt:** **`<= 2.0 ms`** (`1024²`) / `<= 3.0 ms` (`2048²`). | `tools/gpu_lock.sh target/lab/loft profile ... --frames 60` |
| **RL-8** | **Zero 1-Actor Hacks & `has_tusks` Guard** | **`0`** hardcoded actor IDs or UV-mm blobs in `stdlib/`; **`has_tusks == true` ONLY on `subject = 3` (Orc)** (`DrapeBasis.bin` `1.9122 mm` orc residual MUST output `0.0000 mm` on `subject ∈ {0,1,2,4}`); **0** banned datasets (MetaHuman, Digital Emily, USC-HairSalon, Hair20k, DiffLocks, CT2Hair). | `rg` audit + `H-G3` manifest proof |

---

## 1. Frozen 3-Astra-Ultra Disjoint File Ownership Contract

> **Zero-Overlap Rule:** No two Wave 2 builders may edit the same file. Cross-lane dependencies occur **strictly** through the frozen module paths, prefixes, struct layouts, and `@group/@binding` slots defined in §§2–5 below.

| Builder Lane | Exclusive File Ownership (WRITE) | Read-Only Dependencies | Assigned Prefixes | Primary Acceptance Deliverables |
|---|---|---|---|---|
| **`Astra-H2A-CoreLibs`**<br>*(Wave 2 Core Optics, Post, UV GI & Micro-Life Libraries)* | 1. `stdlib/character/portrait_lens.wgsl`<br>2. `stdlib/post/stylized_portrait.wgsl`<br>3. `stdlib/lighting/uv_gi_sekme.wgsl`<br>4. `stdlib/character/living_huy.wgsl`<br>*(Pre-merge hygiene patch on Wave 1 only if delegated by coordinator: rename `CSM_`→`SHPM_` in `stdlib/character/continuum_shape_macro.wgsl` — see §2.2!)* | `stdlib/core/frame_uniform.wgsl`, `stdlib/materials/aniso_footprint.wgsl`, `stdlib/materials/openpbr.wgsl`, `wave2_abi/{00,02,05}*.md`, `wave1_helium/{09,18,24,33}*.md` | **`PLENS_`/`plens_`**<br>**`STYL_`/`styl_`**<br>**`UGI_`/`ugi_`**<br>**`HUY_`/`huy_`** | 4 zero-override, `100% det: true`, `0 B` shmem modules passing `loft wgsl-check --forbid-holes` & `wgsl_lint.py --forbid-holes --strict-groups`; `UV=(1,1)` sentinel clamp in `UGI_`; `style=0` bit-exact bypass in `STYL_`; `enAz=0.001` & `cfl<=0.2` in `kanH` if co-housed; `has_tusks` + `lidContact` `+0.14 mm` in `HUY_`. |
| **`Astra-H2B-DualGroom`**<br>*(Wave 2 Dual-Groom v2 Engine & 5 Artist Grooms)* | 1. `stdlib/groom/dual_groom_v2.wgsl`<br>2. `stdlib/groom/dual_groom_v2.loft`<br>*(Optional builder script if needed: `scenes/head_hero_v2/build_dual_grooms_v2.py` — coordinate ONLY with H2C if adding outside `stdlib/groom/`)* | `stdlib/core/frame_uniform.wgsl`, `stdlib/groom/curve.wgsl`, `stdlib/groom/tile.wgsl` *(read-only reference — do NOT break existing `tile.wgsl` consumers!)*, `wave1_neon/03_dual_groom_v2_spec.md`, `wave1_helium/{10,34}*.md`, `wave2_abi/02_five_archetype_recipes.md` | **`DG_`/`dg_`/`Dg*`** | Path A (`K=8` SoA + 2-slot `tuy` guard + same-strand joint dedup + `tutamKod` + `kapsama` + deterministic `24k` GPU `ayvaUret` vellus + `kok`/`tau` `1/J` root coupling + Pass-B 8-bin tail, `<= 5.0 KiB` shmem, `<= 6` SSBOs/pass) + Path B (`19.2k–19.5k` 8-seg coils + baby-hair + `96×88×64` `HairVol` + 10-step `scatterCurl` + **`2.03 px` Inés min-width AA** cutting flicker `5.99% → <= 1.2–1.5%`, `0` neural splats) + all 5 artist groom recipes (`s0..s4`, `<= 2.50 ms` M4). |
| **`Astra-H2C-HeadHeroV2`**<br>*(Wave 2 Unified Multi-Archetype Scene, Bare-Clay Baker & Offline Gate)* | 1. `scenes/head_hero_v2/main.loft`<br>2. `scenes/head_hero_v2/common_abi.wgsl`<br>3. `scenes/head_hero_v2/pass_bake.wgsl`<br>4. `scenes/head_hero_v2/pass_rig.wgsl`<br>5. `scenes/head_hero_v2/pass_head.wgsl`<br>6. `scenes/head_hero_v2/pass_hair.wgsl`<br>7. `scenes/head_hero_v2/pass_uv_gi.wgsl`<br>8. `scenes/head_hero_v2/pass_finish.wgsl`<br>9. `scenes/head_hero_v2/bake_bare_clay_5archetypes.py` & `link_and_pack.py`<br>10. `tests/heads_wave1_fixtures/*` *(offline gate runner + unified root)* | All 9 Wave 1 `stdlib/` modules (`LTC_`, `SKM_`, `PCAM_`, `SM_`, `MCT_`, `KRG_`, `WEYE_`, `ORAL_`, `SHPM_`) + all 4 `Astra-H2A` modules + `Astra-H2B` `dual_groom_v2.{wgsl,loft}` + `stdlib/materials/{dfg_lut,openpbr,aniso_footprint}.wgsl` | Scene-local (`hh2_*` / pass entry points) | Unified `scenes/head_hero_v2/` wiring 85 mm lens (`PLENS_`), `clay=1` Gate `H-G3` (`>= 3.5 mm` frontal RMS across all `10` pairs of `s0..s4`), all 9 Wave 1 + 5 Wave 2 `stdlib/` modules, `5` archetypes × `4` angles × Dual-Style (`style=0|1`), **`<= 6` SSBOs/stage**, **`0` `override`s**, **`100% det: true`**, **`<= 8–10 ms` M4 Metal / `<= 2 ms` RTX 4080S**, `< 500 KiB`/hero archive. |

> **Ownership Boundary Clarification:**
> - `Astra-H2A` owns **only** the 4 new `stdlib/` library files (`portrait_lens`, `stylized_portrait`, `uv_gi_sekme`, `living_huy`). It does **not** touch `scenes/head_hero_v2/` or `stdlib/groom/`.
> - `Astra-H2B` owns **only** `stdlib/groom/dual_groom_v2.{wgsl,loft}`. It does **not** mutate `stdlib/groom/tile.{wgsl,loft}` (keeping `scenes/vera_hero/` 100% backward-compatible!).
> - `Astra-H2C` owns **only** `scenes/head_hero_v2/*` and `tests/heads_wave1_fixtures/*`. It consumes `Astra-H2A`, `Astra-H2B`, and Wave 1 `stdlib/` modules strictly via `//@import` / `use stdlib::...`.

---

## 2. Frozen Global Prefix Registry & Resolution of ALL Flagged Drifts

### 2.1 Complete 14-Module `stdlib/` Prefix & Binding Registry (Zero Collisions Verified)

All 9 Wave 1 modules (verified live in `exp_h1_optics`, `exp_h2_skin`, `exp_h3_shape_eye`) + 5 Wave 2 modules:

| Wave | Owner | Canonical File Path | Frozen Prefix (`CONST` / `fn` / `Struct`) | Global Bindings Allowed | Live Worktree Status (2026-12-29) |
|---|---|---|---|---|---|
| W1 | `Astra-H1` | `stdlib/lighting/ltc_rect.wgsl` | `LTC_` / `ltc_` / `LTC_*` | **0 globals, 0 SSBOs** | Landed in `exp_h1_optics` — **CLEAN** (`0` bindings/overrides/derivs, exact cell-overlap rim fix!) |
| W1 | `Astra-H1` | `stdlib/post/portrait_camera.wgsl` | `PCAM_` / `pcam_` / `PCAM_*` | **0 globals, 0 SSBOs** | Landed in `exp_h1_optics` — **CLEAN** (`0` bindings/overrides/derivs) |
| W1 | `Astra-H1` | `stdlib/skin/km_lut.wgsl` | **`SKM_` / `skm_` / `SKM_*`** *(NEVER `km_`!)* | **1 SSBO (`SkmLut` `@group(1) @binding(2)`)** — *see Drift #8 below!* | Landed in `exp_h1_optics` — prefix **CLEAN**, **binding watch** (`@group(1) @binding(2)` + `@group(2) @binding(2)` + `@compute` entry!) |
| W1 | `Astra-H2` | `stdlib/skin/micro_breakup.wgsl` | **`SM_` / `sm_` / `SM_*`** *(NEVER `mb_` or bare local `sm`!)* | **0 globals, 0 SSBOs** | Landed in `exp_h2_skin` — **CLEAN** (`0` bindings/overrides/derivs, exact `2.0*curvature` factor-of-2!) |
| W1 | `Astra-H2` | `stdlib/materials/micro_cavity_transport.wgsl` | `MCT_` / `mct_` / `MCT_*` | **0 globals, 0 SSBOs** | Landed in `exp_h2_skin` — **CLEAN** (`0` bindings/overrides/derivs) |
| W1 | `Astra-H2` | `stdlib/materials/kac_rice_glints.wgsl` | `KRG_` / `krg_` / `KRG_*` | **0 globals, 0 SSBOs** | Landed in `exp_h2_skin` — **CLEAN** (`0` bindings/overrides/derivs) |
| W1 | `Astra-H3` | `stdlib/character/wet_eye_optics.wgsl` | `WEYE_` / `weye_` / `WEYE_*` | **0 globals, 0 SSBOs** *(pure helper!)* | Landed in `exp_h3_shape_eye` — **CLEAN** (`0` bindings/overrides/derivs); check GNM radii (§2.2 Drift #9) |
| W1 | `Astra-H3` | `stdlib/character/oral_aperture.wgsl` | `ORAL_` / `oral_` / `ORAL_*` | **0 globals, 0 SSBOs** *(pure helper!)* | Landed in `exp_h3_shape_eye` — **CLEAN** (`0` bindings/overrides/derivs); verify closed-lip `open_gate` (§2.2 Drift #10) |
| W1 | `Astra-H3` | `stdlib/character/continuum_shape_macro.wgsl` | **`SHPM_` / `shpm_` / `SHPM_*`** *(NEVER `CSM_`!)* | **0 globals, 0 SSBOs** | **LIVE BLOCKER in `exp_h3_shape_eye`:** currently uses `CSM_`/`csm_` → **MUST rename to `SHPM_`/`shpm_` before merge!** |
| **W2** | **`Astra-H2A`** | **`stdlib/character/portrait_lens.wgsl`** *(canonical path!)* | **`PLENS_` / `plens_` / `PLENS_*`** | **0 globals, 0 SSBOs** | New Wave 2 deliverable (§3.1) |
| **W2** | **`Astra-H2A`** | **`stdlib/post/stylized_portrait.wgsl`** | **`STYL_` / `styl_` / `STYL_*`** *(NEVER `SP_` or `stylized_`!)* | **0 globals, 0 SSBOs** *(pure helper — caller binds `G3` textures!)* | New Wave 2 deliverable (§3.2) |
| **W2** | **`Astra-H2A`** | **`stdlib/lighting/uv_gi_sekme.wgsl`** | **`UGI_` / `ugi_` / `UGI_*`** *(NEVER `sekme_` or `gi_`!)* | Pass-level `G1/G2/G3` **`<= 4` SSBOs/stage, `0 B` shmem** | New Wave 2 deliverable (§3.3) |
| **W2** | **`Astra-H2A`** | **`stdlib/character/living_huy.wgsl`** | **`HUY_` / `huy_` / `HUY_*`** | **0 globals, 0 SSBOs, `0 B` shmem** | New Wave 2 deliverable (§3.4) |
| **W2** | **`Astra-H2B`** | **`stdlib/groom/dual_groom_v2.{wgsl,loft}`** | **`DG_` / `dg_` / `DG_*`** *(NEVER `dg2_`!)* | Per-pass **`<= 6` SSBOs/stage, `<= 5.0 KiB` shmem** | New Wave 2 deliverable (§4) |

> **Pre-Existing Import Hazard Watchlist (Never pair in one Naga link unit):**
> `stdlib/physics/hair*` vs `stdlib/materials/hair_marschner*` (`HairParams`, `hair_fresnel`); `stdlib/materials/stretching_dermis.wgsl` vs `stdlib/materials/anisotropic_dermis.loft` (`skin_tangent`); `stdlib/sdf/continuum_skin.loft` vs `stdlib/materials/stretching_dermis.wgsl` (`skin_deformation_strain`).

---

### 2.2 Master Drift-Resolution Ledger (12 Flagged Drifts — Every One Permanently Closed)

| # | Flagged Drift / Bug | Where Detected | Frozen Mandatory Resolution |
|---:|---|---|---|
| **D1** | **`CSM_`/`csm_` collision with `stdlib/lighting/csm.loft`** | `wave1_neon/02_unified_head_hero_v2_spec.md`, `wave2_abi/01_...`, `wave1_helium/16_...`, AND **live in `exp_h3_shape_eye/stdlib/character/continuum_shape_macro.wgsl`!** | **HARD REJECT `CSM_`/`csm_`.** Every symbol in `stdlib/character/continuum_shape_macro.wgsl` MUST use **`SHPM_` / `shpm_`** (`SHPM_Archetype`, `SHPM_Expression`, `SHPM_Anatomy`, `SHPM_Aging`, `SHPM_Strain`, `shpm_eval_macro_anatomy`, `shpm_eval_kivrim_strain`, `shpm_eval_aging`, `shpm_fold_pair`, `shpm_lid_sweep`, `shpm_tusk_drape_delta`). Rename in `exp_h3_shape_eye` prior to/during integration! |
| **D2** | **`km_` collision with `stdlib/materials/karst.wgsl`** | `wave1_neon/02_unified_head_hero_v2_spec.md`, `wave2_abi/01_...` | **HARD REJECT `km_`.** Canonical prefix is **`SKM_` / `skm_`** (already honored in `exp_h1_optics/stdlib/skin/km_lut.wgsl`). |
| **D3** | **`mb_` / bare `sm` drift in `micro_breakup.wgsl`** | `wave1_neon/02_unified_head_hero_v2_spec.md`, `wave2_abi/01_...` | **HARD REJECT `mb_`.** Canonical prefix is **`SM_` / `sm_`** (already honored in `exp_h2_skin/stdlib/skin/micro_breakup.wgsl`). Never declare bare local `var sm`. |
| **D4** | **`RIM_2X5_FLUX_FIX = 0.8789244` (`+13.78%` rim quadrature bias)** | `wave1_helium/06_ltc_softbox_math_spec.md` (`0.860000` vs exact `0.755875`) | **Resolved two ways (mathematically exact `0.000%` flux bias):** (a) `exp_h1_optics/stdlib/lighting/ltc_rect.wgsl:L255-256` uses exact per-row cell-overlap integration `overlap_y = saturate((LTC_CORE + 0.2 - abs(y)) / 0.4); weight = mix(LTC_DIFFUSER, 1.0, LTC_CORE * overlap_y)` (verified exact mean `= 0.7558750`!), (b) any point-sampled `kutuPay(c)` rim integrator MUST multiply by **`RIM_2X5_FLUX_FIX = 0.8789244`** (`0.755875 / 0.860000`). **Do NOT double-apply `0.8789244` on top of `ltc_rim_quadrature_2x5`!** |
| **D5** | **`openpbr_fold_slope_variance` factor-of-2** | `stdlib/materials/openpbr.wgsl:L44` computes `sqrt(sqrt(alpha^2 + 0.5 * slope_var_trace))` | Callers MUST pass **`slope_var_trace = 2.0 * k_curv + gain^2 * missing_var`** (`k_curv = min(0.18, 0.5*(dot(dn,dn)+dot(dm,dm)))`, so `2.0 * k_curv = min(0.36, dot(dn,dn)+dot(dm,dm))`), AND pass perceptual **`r = sqrt(alpha)`** (single roughness squaring — never `r^4`!). Verified ALREADY CORRECT in `exp_h2_skin/stdlib/skin/micro_breakup.wgsl:L147,L174-175`! |
| **D6** | **`UV = (1.0, 1.0)` → `0xFFFFFFFF` sentinel collision in `uv_gi_sekme.wgsl`** | `wave1_helium/24_uv_gi_pde_verify_receipt.md` §1.1 | `0xFFFFFFFFu` = room escape (miss), `0xFFFFFFFEu` = eyeball/aperture hit. When packing a skin hit UV into `gi_hits` via `pack2x16unorm(uv)`, `uv_gi_sekme.wgsl` MUST clamp: `let packed = min(pack2x16unorm(saturate(hit_uv)), 0xFFFFFFFDu);` (or clamp `hit_uv <= vec2f(0.99997)`). Guarantees **`0`** sentinel collisions. |
| **D7** | **`portrait_lens.wgsl` path & `SP_`/`dg2_`/`sekme_` prefix drifts** | `wave2_abi/06_...` had `stdlib/post/portrait_lens.wgsl`; `18_...` used `SP_`/`sp_`; `02_...` used `dg2_`/`sekme_` | **FROZEN:** (1) `portrait_lens.wgsl` lives at **`stdlib/character/portrait_lens.wgsl`** with prefix **`PLENS_`/`plens_`** (set `LOFT_HEADS_PORTRAIT_LENS=stdlib/character/portrait_lens.wgsl` in gate script). (2) `stdlib/post/stylized_portrait.wgsl` uses **`STYL_`/`styl_`** (pure function — zero globals, converts `SP_`→`STYL_`, encodes `pack_half2(t_2d * 0.5 + 0.5)` so negative tangents don't clamp to `0.0`!). (3) `stdlib/lighting/uv_gi_sekme.wgsl` uses **`UGI_`/`ugi_`**. (4) `stdlib/groom/dual_groom_v2.wgsl` uses **`DG_`/`dg_`**. |
| **D8** | **`km_lut.wgsl` `@group(1) @binding(2)` SSBO + `@compute` in shared library** | Live audit of `exp_h1_optics/stdlib/skin/km_lut.wgsl:L32-33,245` | `km_lut.wgsl` declares `@group(1) @binding(2) SkmLut` (`16384 vec4f = 256 KiB`) and `@group(2) @binding(2) SkmLutOut`. **Rule for `Astra-H2C`:** Reserve `@group(1) @binding(2)` in `pass_head.wgsl` exclusively for `SkmLut` (`SceneOpticalBuf` takes `@group(1) @binding(3)`!), keeping `head_pass` at **`5 / 6` SSBOs** (W1) / **`6 / 6` SSBOs** (W2 with `HairVol`) — OR bind `SkmLut` exclusively in `pass_bake.wgsl` (`on load` `skm_bake_lut_cs`) and bake `StaticOpticalAtlas` (`texture_2d`) from `SkmLut` so `pass_head.wgsl` uses **`0` SSBOs** for KM! *(Recommended: bake `SkmLut` via `skm_bake_lut_cs` `on load`, read `SkmLut` at `G1 b2` in `pass_head.wgsl` — total `head_pass` SSBOs = `5/6` W1, `6/6` W2, `0` edits to `km_lut.wgsl`!)* |
| **D9** | **GNM v4.0 Exact Eye Radii vs. Inés Radii + Posterior Cornea `want_exit` Bug** | `wave2_abi/05_gnm_exact_landmarks_mm.md` §2 & `wave1_helium/31_eye_oral_shape_verify_receipt.md` | (1) GNM v4.0 outer eyeball shell is **`R_globe = 14.600 mm`** (`+0.450 mm` vs Inés `14.15 mm`), corneal cap **`R_cornea = 7.242 mm`**, center offset **`+8.980 mm`** anterior to globe center, apex **`+16.223 mm`**, limbus **`5.256 mm`**, pupil **`2.625 mm`**. `Astra-H2C` MUST pass GNM v4.0 `WEYE_Eye` / `SHPM_` constants from `05_gnm_exact_landmarks_mm.md` (not Inés's `14.15 / 8.0 / 7.27` or legacy `11.6 / 7.8`!) when shading GNM meshes. (2) Any two-boundary Snell refraction in `wet_eye_optics.wgsl` MUST use front-cap hit (`want_exit = false`, `+h2.normal`) + limbal clamp (`if p2.z <= z_iris(r) { return p2; }`). |
| **D10** | **Closed-lip `oral_aperture` `19.3%` fill leak & Subject-Index ABI v2** | `wave1_helium/31_eye_oral_shape_verify_receipt.md` & `wave2_abi/02_five_archetype_recipes.md` | (1) Closed-lip aperture visibility MUST gate by `open_gate = smoothstep(0.0, 0.35, y_upper - y_lower)` (0.0000 leak when lips touch). (2) Lock **`subject_abi_version = 2u`** across all of `head_hero_v2`: **`0 = Fair-58M`**, **`1 = Dark-46M (Idris-like)`**, **`2 = Silvan-28F (Tauriel)`**, **`3 = Scarred Orc-45M` (`has_tusks = true` ONLY!)**, **`4 = Elder-74F (Marta-fix)`**. |
| **D11** | **`kanH` Perfusion PDE `rgba16float` stall (`gap = 0.4219` at age `90`, `240 Hz`) & Hitch CFL** | `wave1_helium/24_uv_gi_pde_verify_receipt.md` §2 | Whenever `kanH` runs in `rgba16float` (`6 MiB`), enforce **`step_min = 0.001`** (`enAz`) and **`cfl = min(0.2, D * dt_sub / (dx*dx))`** (or use `rgba32float` `12 MiB` with `step_min = 0.0`). Always guard inputs with IEEE-754 bitmask `finite4` (`0` NaN/Inf leak). |
| **D12** | **Orthographic Camera Blind Spot & `0` WGSL `override`s / `< 500 KiB` / `0 LOC` `crates/`** | `audits/beat1_heads_challenger_verdict.md` §1 Tell #3 | **Delete `ortho()` completely in `scenes/head_hero_v2/`.** All shots (both `clay=1` and `clay=0`) MUST use **`PLENS_` 85 mm pinhole perspective** (`per-pixel V = normalize(cam_pos - P)`) and `aniso_footprint.wgsl` (`0` `dpdx`/`dpdy`/`fwidth`). Enforce `0` WGSL `override`s, `< 500 KiB`/hero, and `0 LOC` in `crates/`. |

---

## 3. Frozen Wave 2 Module Contracts (`Astra-H2A-CoreLibs`)

### 3.1 `stdlib/character/portrait_lens.wgsl` (`PLENS_` / `plens_`, `0` Globals, `0` SSBOs, `0 B` Shmem)

*(Note: `03_portrait_85mm_lens_spec.md` was not present on disk at ABI freeze time; this section locks the canonical 85 mm portrait lens contract reconciled from `beat1_heads_challenger_verdict.md`, `02_five_archetype_recipes.md`, `04_bare_clay_4archetype_bake_plan.md`, `05_gnm_exact_landmarks_mm.md`, and `12_aniso_skin_uv_adapter.md`. If `03_portrait_85mm_lens_spec.md` adds optional thin-lens CoC/vignette helpers later, `Astra-H2A` keeps them additive under `PLENS_`/`plens_` without altering the core structs below.)*

- **Optics Standard:** Full-frame 35 mm vertical sensor `PLENS_SENSOR_H_MM = 24.0`, focal length `PLENS_FOCAL_MM = 85.0` → **`tan_half_fov = 12.0 / 85.0 = 0.14117647`**, `vFOV = 16.0736°`, `near_mm = 200.0`, `far_mm = 3000.0`.
- **Canonical Framing Presets (`closeup = 0..3`, GNM v4.0 mm frame, `+X` subject left, `+Y` up, `+Z` front):**
  - `closeup = 0` (**Portrait**): `dist_mm = 1500.0`, `target_mm = vec3f(0.0, 278.0, 68.0)` (half-height at face plane `z≈125 mm` ≈ `194 mm`, `0.379 mm/px` @ `1024²`; optional Nobody tight portrait crop `focal_mm = 105.0` or `dist_mm = 1250.0` gives `~0.31 mm/px` — expose `focal_mm` & `dist_mm` in `PLENS_Camera`!).
  - `closeup = 1` (**Eye Macro**): `dist_mm = 420.0`, `target_mm = vec3f(31.5, 302.5, 112.0)` (left eye + caruncle + lateral canthus, `~0.085 mm/px` @ `1024²`).
  - `closeup = 2` (**Hairline / Forehead Macro**): `dist_mm = 550.0`, `target_mm = vec3f(0.0, 345.0, 114.0)` (`~0.115 mm/px` @ `1024²`).
  - `closeup = 3` (**Oral / Lip Macro**): `dist_mm = 480.0`, `target_mm = vec3f(0.0, 232.0, 128.0)` (`~0.100 mm/px` @ `1024²`).
- **Angle Presets (`angle = 0..3` + additive `yaw_offset` in deg):**
  - `0` Front: `yaw = 0°`, `pitch = 0°` (Bare-clay `H-G3` uses `angle=0` + `yaw_offset ∈ {0, 35, 75}`)
  - `1` 3/4 Portrait: `yaw = 22°`, `pitch = -2°`
  - `2` Profile: `yaw = 82°`, `pitch = 0°`
  - `3` Low Dramatic Rim: `yaw = -28°`, `pitch = -14°`
- **Mandatory Exported API (`PLENS_`/`plens_`):**
  ```wgsl
  const PLENS_FOCAL_MM: f32 = 85.0;
  const PLENS_SENSOR_H_MM: f32 = 24.0;
  const PLENS_NEAR_MM: f32 = 200.0;
  const PLENS_FAR_MM: f32 = 3000.0;

  struct PLENS_Camera {
      eye_mm: vec3f,         // Perspective camera origin (mm)
      target_mm: vec3f,      // Look-at target (mm)
      right: vec3f,          // Orthonormal camera +X
      up: vec3f,             // Orthonormal camera +Y
      forward: vec3f,        // Unit vector from eye toward target
      tan_half_fov_y: f32,   // 0.5 * sensor_h_mm / focal_mm
      aspect: f32,           // viewport_w / viewport_h
      near_mm: f32,
      far_mm: f32,
      pixel_scale_at_1mm: f32, // 2.0 * tan_half_fov_y / viewport_h_px (for aniso_world_fp!)
  }

  fn plens_build_camera(angle_id: u32, closeup_id: u32, yaw_offset_deg: f32, viewport_px: vec2f) -> PLENS_Camera;
  fn plens_project_clip(cam: PLENS_Camera, p_mm: vec3f) -> vec4f;               // WebGPU [0,1] NDC z
  fn plens_view_dir(cam: PLENS_Camera, p_mm: vec3f) -> vec3f;                   // Per-pixel unit V = normalize(eye - p)
  fn plens_linear_depth_mm(cam: PLENS_Camera, z_ndc: f32) -> f32;               // Exact depth decode from Z tex
  fn plens_world_fp_mm(cam: PLENS_Camera, p_mm: vec3f, n_geo: vec3f) -> mat2x3f;// Returns (dx_mm, dy_mm) tangent-pure!
  fn plens_vignette(uv01: vec2f, f_stop: f32) -> f32;                           // Subtle cos^4 physical 85 mm f/2.8 falloff
  ```
- **Contract Guarantee:** `plens_world_fp_mm` computes exact tangent-pure `(dx_mm, dy_mm)` with `dot(dx_mm, n_geo) == 0` and `dot(dy_mm, n_geo) == 0` (matching `stdlib/materials/aniso_footprint.wgsl:L85-88`) and feeds straight into `sm_chart_footprint` and `sm_kb_portre` (`0` `dpdx`/`dpdy`/`fwidth`)!

### 3.2 `stdlib/post/stylized_portrait.wgsl` (`STYL_` / `styl_`, `0` Globals, `0` SSBOs, `0 B` Shmem)

Ported from `wave1_helium/18_dual_style_anime_adapter_spec.md` with **two mandatory normalizations**:
1. **Prefix normalized `SP_`/`sp_` → `STYL_`/`styl_`** (`STYL_Params`, `STYL_Inputs`, `styl_preset(mode: u32) -> STYL_Params`, `styl_eval_facial_planes(...)`, `styl_eval_angel_ring(...)`, `styl_eval_eye(...)`, `styl_ink_edge(...)`, `styl_ink_color(...)`, `styl_apply_portrait(...)`).
2. **Zero global `@group/@binding` declarations inside `stdlib/post/stylized_portrait.wgsl`** — accepts `texture_2d<f32>` / `texture_depth_2d` (or preloaded neighborhood structs) as function arguments so `pass_finish.wgsl` composes `PCAM_` and `STYL_` in one unified pass with `<= 2` SSBOs!
3. **Mandatory invariants:**
   - `--set style=0` (`style_mix <= 0.0`) executes bit-identical bypass (`return base;`).
   - Melanin-safe coral SSS terminator band (`mu_skin = smoothstep(0.06, 0.42, y_a)`) + chromatic warm umber/crimson/plum ink (zero `#000000` soot; min skin ink `Y > 0.015` linear).
   - Angel-ring hair supports both `HairTangentTex` sidecar (packed via `fiber::pack_half2(t_2d * 0.5 + 0.5)`!) and 3×3 Sobel structure-tensor fallback on `HairResolved`.
   - Zero `dpdx`/`dpdy`/`fwidth`, zero `eye.w`, integer `textureLoad` only, `<= 0.45 ms` M4 Metal.

### 3.3 `stdlib/lighting/uv_gi_sekme.wgsl` (`UGI_` / `ugi_`, `<= 4` SSBOs/Stage, `0 B` Shmem, `0` `override`)

Ported from `wave1_helium/09_uv_gi_pde_strain_spec.md` + `24_uv_gi_pde_verify_receipt.md`:
- **All symbols use `UGI_` / `ugi_`** (`UGI_Uniforms`, `UGI_PerfParams`, `ugi_hash3`, `ugi_pcg_next`, `ugi_finite4`, `ugi_pack_hit_uv`, `ugi_unpack_hit_uv`, `ugi_trace_bvh_ray`, `ugi_sekme_cs`, `ugi_topla_cs`, `ugi_cikis_cs`, `ugi_perfuse_kanh_cs`).
- **Mandatory sentinel clamp (Drift #6):**
  ```wgsl
  const UGI_HIT_MISS: u32 = 0xFFFFFFFFu;
  const UGI_HIT_EYE:  u32 = 0xFFFFFFFEu;
  fn ugi_pack_hit_uv(uv: vec2f) -> u32 {
      return min(pack2x16unorm(clamp(uv, vec2f(0.0), vec2f(0.99997))), 0xFFFFFFFDu);
  }
  ```
- **Exact pass budgets (`0 B` shmem, `0` `override`, `100% det: true`, `@workgroup_size(8, 8)`):**
  - `ugi_sekme_cs`: `G0 b2: loft_params` (#1) + `G1 b0: ugi_bvh_nodes` (#2) + `G1 b1: ugi_bvh_tris` (#3) + `G2 b0: ugi_hits` (#4) = **`4 / 6` SSBOs**, `G3`: `ugi_uv_pos`, `ugi_uv_nrm`, `ugi_pay512`. Uses thread-private `var stack: array<u32, 32>;` (`0 B` workgroup shmem!).
  - `ugi_topla_cs`: `G1 b0: ugi_hits_rd` (#1) = **`1 / 6` SSBOs**, `G3`: `ugi_exit_uv`, `ugi_irrad_prev`, `ugi_irrad_out` (`WO`).
  - `ugi_perfuse_kanh_cs` (optional W3 ping-pong): `G0 b2: loft_params` (#1) = **`1 / 6` SSBOs**, `G3`: `ugi_gerinim_h`, `ugi_kan_prev`, `ugi_kan_next` (`WO`). Enforces **`cfl = min(0.2, ...)`**, **`step_min = 0.001` (`enAz`)**, and `ugi_finite4` poison guard.
- **Note on Wave 2 Execution Order (Beat-1 Challenger Mandate):** `Astra-H2A` delivers `uv_gi_sekme.wgsl` verified offline (`wgsl-check`, `check --offline`), while `Astra-H2C` wires it behind a clean pass toggle (`pass_uv_gi.wgsl`, default fast hemisphere+bent-normal bounce during initial `H-G2`/`H-G3` bring-up, enabled once bare clay & eyes pass and M4 budget has `>= 0.9 ms` headroom!).

### 3.4 `stdlib/character/living_huy.wgsl` (`HUY_` / `huy_`, `0` Globals, `0` SSBOs, `0 B` Shmem)

Ported from `wave1_helium/33_living_huy_and_lip_drape_spec.md` + `16_archetype_lip_gender_expr_safety.md` §3:
- **Stateless `t`-driven `100% det: true`** (`huy_pcg3`, `huy_hash01`, `huy_gecis`, `huy_rail`, `huy_soft_clamp`, `huy_pupil_radius_mm`, `huy_blink_curve`, `huy_pulse_env`, `huy_breath_eval`, `huy_eval(params: HUY_Params) -> HUY_State`).
- **Mandatory anatomical safety helpers included in `living_huy.wgsl`:**
  1. `huy_lid_contact_push_mm(p_eye_mm, globe_r_mm, cornea_z_mm, cornea_r_mm)` — parameterized with GNM v4.0 defaults (`14.600 / 8.980 / 7.242 mm`, `+0.14 mm` clear, `<= 0.86 mm` clamp)!
  2. `huy_lid_aperture_correction_mm(...)` — Tobias/grins safety floor **`>= 72%`** rest fissure while releasing smoothly for `blink_w >= 0.25` (`31_eye_oral_shape_verify_receipt.md` verified!).
  3. `huy_tusk_drape_cm(raw_drape_cm, has_tusks)` — **strict `has_tusks` guard** (`0.0` on `s0,1,2,4`; active only on `s3` Orc).
  4. `huy_lip_seal_clamp_cm(...)` — closed-mouth analytical mid-plane unilateral clamp (`0.20 mm` separation, `0.35×` forward bulge) closing `14_LIP_FLESH.md`'s missing closed-lip rule.
- **Units contract:** Internal math in **mm / deg / s**; spatial rig deltas exported in **mm** (`huy_state_mm`) with explicit `× 0.1` helper for `cm` GNM rigs.

---

## 4. Frozen Wave 2 Dual-Groom Contract (`Astra-H2B-DualGroom`)

**Owned Files:** `stdlib/groom/dual_groom_v2.wgsl` + `stdlib/groom/dual_groom_v2.loft`  
**Frozen Prefix:** **`DG_` / `dg_` / `DG_*`** (replaces `dg2_` from early drafts).  
**Authoritative Spec:** `wave1_neon/03_dual_groom_v2_spec.md` + `wave1_helium/34_five_artist_grooms_spec.md` + `wave2_abi/02_five_archetype_recipes.md`.

### 4.1 Hard ABI & Budget Invariants for `dual_groom_v2.{wgsl,loft}`

1. **Zero `override`s, Zero `enable f16;`, Zero `dpdx`/`dpdy`/`fwidth`:**
   - All tunables live in `DG_Cfg` (`16 × vec4f = 256 B` SSBO, including `groom_path: 0=TileK8 | 1=CoilsHairVol`, `min_span_px = 2.03`, `tutam` params, `HairVol` bbox, `ellip` fade, tip-bend spring).
   - Portable packing via `fiber::pack_half2` / `fiber::unpack_half2` (from `stdlib/groom/curve.wgsl`).
   - Dynamic viewport read exclusively from **`sys::frame.size.xy`** (kills R4's hardcoded `512.0`/`1024.0` bug!).
   - Capacities auto-detected via `arrayLength(&ScreenSegs)`, `arrayLength(&TileCounts)`, `arrayLength(&TileSegIds)` (zero `override`s for `1024²` M4 vs `2048²` RTX!).
2. **Path A — Straight / Wavy / Silvan Braids / Orc Topknot / Elder Silver (`s0, s2, s3, s4`):**
   - `K = 8` exact SoA (`f0..f7`, `5.0 KiB` shmem) + dedicated **2-slot `tuy` vellus registers (`v0, v1`)** + associative `u32` vellus tail `v_tail` + Pass-B 8-bin ordered tail (`2.5 KiB` shmem, `< 4%` active tiles).
   - **`DG_TUY_BIT = 0x80000000u`** in `ScreenSegs.w2.w` + **`DG_STRAND_MASK = 0x003FFFFFu`** same-strand segment-joint additive alpha merge (`0` white-dot vellus halos, `0` segment-joint notches!).
   - **Deterministic `24k` live GPU silhouette-culled `ayvaUret` vellus (`<= 48,000` segs):** 3-step `dg_vellus_count` → `dg_vellus_scan` (Blelloch `1.0 KiB` shmem) → `dg_vellus_emit` reusing `TileCounts`/`TileOffsets` (**`0` non-deterministic `atomicAdd` races** even when saturated > `24k`!).
   - **`16-bit` `tutamKod`** 8-corner (`2×2×2`) anisotropic 3D Voronoi clumping (`GORUNEN = 0.65`, `UZAMA`, `D_mm`) for scalp, beard, AND brows, plus `kapsama` trapezoidal coverage for resolved macro strands (`r_px > 0.45 px`).
   - **`kok` (`1024²`) + `tau` (`512²`) skin-root coupling** (`dg_skin_root_couple`) with skin-stretch Jacobian dilution `1/J` (`tau_eff = tau / J`, `pow(kok.rgb, 1/J)`), `braid_part_alley` clearing, and Orc `scar_weight > 0.35 → density = 0.0` cutout.
   - **Optional `HairTangentTex` nematic sidecar** (packing `fiber::pack_half2(t_2d * 0.5 + 0.5)`!) for `STYL_` angel-ring highlights.
3. **Path B — Coiled / Afro + Baby-Hair Hairline (`s1` Dark-46M — ZERO Neural Splats!):**
   - `19,200–19,500` 8-seg vertex-shaded ribbon coils (`17,700–18,500` bulk Afro/fade/beard + `1,000–1,500` `FAMILY_BABY_HAIR` micro-ribbons, `stride = 11 vec4f`) + `96×88×64` `HairVol` (`2.06 MiB`, **`sqrt(rgb)` & `sqrt(sigma)` squared on read**).
   - **Inés Min-Width Coverage AA (`DG_MIN_SPAN_PX = 2.03`):** `span_px = max(2.03, 1.58 * w_phys_px)`, `cov_scale = min(1.0, 1.11 * w_phys_px / span_px)`, `C1` cross-profile `1.0 - smoothstep(0.13, 1.0, abs(edge))` + **`fiber::curvature_var` specular AA** → cuts `R4-N06`'s **`5.99%` flicker to `<= 1.2–1.5%`** at `0.5°/f`!
   - **10-step `dg_scatter_curl_skin`** using **2-anchor interpolated 4-tap `HairVol` visibility** (`k=2` at `4.125 mm`, `k=7` at `12.375 mm` → `18` taps total, gated strictly to scalp/nape/beard `undercoat_mask > 0.01` → `~0.26 ms` M4 Metal!).
4. **All 5 Artist Groom Segment & Timing Budgets (Hard Cap `<= 472,000` segs & `<= 2.50 ms` M4):**
   - `s0` Fair-58M (`TileK8`): `<= 338,610` segs (`71.7%`), `~1.88 ms` M4
   - `s1` Dark-46M (`Coils+HairVol` + `28k` vellus): `156,000` coils + `28,000` vellus, **`~1.25 ms` M4** (`0` splats)
   - `s2` Silvan-28F (`TileK8` copper flow + twin 3-strand braids + `1.2k` flyaways): `<= 365,450` segs (`77.4%`), `~2.18 ms` M4
   - `s3` Orc-45M (`TileK8` topknot + wind-clumped brows + sparse chin bristles, `0` scar hits, `has_tusks=true`): `<= 221,320` segs (`46.9%`), `~1.34 ms` M4
   - `s4` Elder-74F (`TileK8` wispy silver bun + `tau=0.46` pale undercoat + `6.5k` rim-lit baby hairs): `<= 318,100` segs (`67.4%`), `~1.82 ms` M4
5. **Exact Per-Pass SSBO Cap (`<= 6` Everywhere — Every Pass Verified):**
   - `dg_project_strands`: `4R + 2W = 6 / 6` (does NOT read `loft_params` — uses `DG_Cfg`!)
   - `dg_vellus_emit`: `5R + 1W = 6 / 6` (does NOT read `loft_params`!)
   - `dg_tile_raster`: `3R + 3W = 6 / 6`, `5.0 KiB` shmem (reads `Z`, `Plate` from `G3` textures!)
   - `dg_tile_replay`: `6R + 0W = 6 / 6`, `2.5 KiB` shmem *(or fold `ReplayFlags` into `BinMeta` for `5 / 6`!)*
   - `dg_coil_hair`: `3R + 0W = 3 / 6`, `0 B` shmem.

---

## 5. Frozen Unified Scene ABI (`Astra-H2C-HeadHeroV2` — `scenes/head_hero_v2/`)

### 5.1 Locked Alphabetical `param` Block (`loft_params[3..12]`, Zero Renumbering!)

Loft binds `param` declarations into `loft_params[3u..]` in strict alphabetical (`BTreeMap`) order (`0..2` reserved for sun/sky). **`scenes/head_hero_v2/main.loft` MUST declare this exact 10-param block:**

```loft
param age: f = 58 in 8..90         # loft_params[3].x  — continuous 8->90 neutral-anchored aging
param angle: f = 0 in 0..3         # loft_params[4].x  — 0=Front(0°), 1=3/4(22°), 2=Profile(82°), 3=LowRim(-28°,-14°)
param clay: f = 0 in 0..1          # loft_params[5].x  — 0=Shaded, 1=Gate H-G3 honest matte grey bare clay (0 hair!)
param closeup: f = 0 in 0..3       # loft_params[6].x  — 0=Portrait(1500mm), 1=Eye(420mm), 2=Hairline(550mm), 3=Oral(480mm)
param expr: f = 0 in 0..1          # loft_params[7].x  — 0=Neutral, 1=Smile (s0,1,2,4) / Snarl+Tusks (s3 Orc)
param rig: f = 0 in 0..2           # loft_params[8].x  — 0=Archetype LTC Studio, 1=Raking 75° Drama/Clay, 2=Overcast/GoldenHour
param style: f = 0 in 0..1         # loft_params[9].x  — 0=Photoreal (PCAM_ bypass), 1=Stylized Anime (STYL_), 0.85=Arcane
param subject: f = 0 in 0..4       # loft_params[10].x — 0=Fair-58M, 1=Dark-46M, 2=Silvan-28F, 3=Orc-45M, 4=Elder-74F
param tier_mode: f = 1 in 0..1     # loft_params[11].x — 0=Tier0(17.8k), 1=Tier1(70.9k)+Macro+142 CC
param yaw_offset: f = 0 in -55..55 # loft_params[12].x — additive yaw deg (supports H-G3 0/35/75° & 0.5°/f flicker sweep!)
```
*(Expand `yaw_offset` range to `-90..90` so `angle=0` + `yaw_offset=75` works directly for Gate `H-G3` bare-clay 3-view plates!)*

### 5.2 Exact Pass-by-Pass Global Binding Proof (`<= 6` SSBOs/Stage, `<= 8` Sampled Tex, `0` `override`s)

**Note on `km_lut.wgsl` (`SkmLut` at `G1 b2`):** Because Wave 1's `stdlib/skin/km_lut.wgsl` declares `@group(1) @binding(2) var<storage, read> SkmLut: array<vec4f, 16384>;` and `@group(2) @binding(2) var<storage, read_write> SkmLutOut: array<vec4f, 16384>;`, `scenes/head_hero_v2/` locks `@group(1) @binding(2)` to `SkmLut` in `pass_head.wgsl` and runs `skm_bake_lut_cs` once `on load` (`0.00 ms` steady-state!). `ltc_rect.wgsl` embeds `LTC_TABLE` as a compile-time `const` array (`0` SSBOs, `0` textures!).

| # | Pass Name | Trigger | `G0 b2` `loft_params`? | `G1` Read SSBOs (`@binding`) | `G2` RW SSBOs (`@binding`) | **Total SSBOs** | `G3` Textures (`RO` / `WO`) | Writes |
|---|---|---|---:|---|---|---:|---|---|
| **0** | `bake_skm_lut` | `on load` | No (`0`) | *(none)* | `b2: SkmLutOut` | **`1 / 6`** | *(none)* | *(SSBO: `SkmLut`)* |
| **1** | `bake_dfg` (`dfg_lut.loft`) | `on load` | No (`0`) | *(none)* | *(none)* | **`0 / 6`** | *(none)* | `DfgLut` (`64×64` `rgba16f`) |
| **2** | `bake_tier2` | `on dirty(subject, style, age)` | Yes (`1`) | `b0: OgrenciGrid`, `b1: OgrenciCreases`, `b2: OgrenciSpots`, `b3: OgrenciTileBin`, `b4: HairRootMap` | *(none)* | **`6 / 6`** | *(none)* | `Tier2Albedo`, `Tier2Relief`, `Tier2Moments` (`1024²` `rgba16f`) |
| **3** | `bake_groom_luts` (`dual_groom_v2`) | `on dirty(subject)` | No (`0`) | `b0..b2: HairStrands, HairBind, DeformedMesh` | *(none)* | **`3 / 6`** | `WO: HairNpLut, HairAlbumLut, HairRootTau, HairRootKok` | *(0.00 ms steady)* |
| **4** | `rig_eval` (`pass_rig.wgsl`: `SHPM_` + `HUY_` + `DrapeBasis` gated by `has_tusks`) | per-frame | Yes (`1`) | `b0: HeadGeom`, `b1: HeadTopo`, `b2: MacroAgeExprBuf`, `b3: SceneOpticalBuf` | `b0: HeadPosed` | **`6 / 6`** | *(none)* | *(SSBO: `HeadPosed`)* |
| **5** | `key_depth` | per-frame | Yes (`1`) | `b0: HeadPosed`, `b1: HeadTopo` | *(none)* | **`3 / 6`** | *(none)* | `KeyZ` (`1024²` `depth32f`) |
| **6** | `rim_depth` | per-frame | Yes (`1`) | `b0: HeadPosed`, `b1: HeadTopo` | *(none)* | **`3 / 6`** | *(none)* | `RimZ` (`1024²` `depth32f`) |
| **7** | `uv_gi_sekme` *(optional toggle, `UGI_`)* | per-frame (alt) | Yes (`1`) | `b0: UgiBvhNodes`, `b1: UgiBvhTris` | `b0: UgiHits` | **`4 / 6`** | `RO: UgiUvPos, UgiUvNrm, UgiPay512` | *(SSBO: `UgiHits` → `ugi_topla_cs` `1/6` → `UgiIrrad`)* |
| **8** | `head_pass` (`pass_head.wgsl`: `PLENS_` + `LTC_` + `SKM_` + `SM_` + `OpenPBR` + `MCT_` + `KRG_` + `WEYE_` + `ORAL_` + `SHPM_` + `clay=1` + `dg_scatter_curl_skin`) | per-frame | Yes (`1`) | `b0: HeadPosed`, `b1: HeadTopo`, **`b2: SkmLut`**, `b3: SceneOpticalBuf`, `b4: HairVol` *(Path B)* | *(none)* | **`6 / 6`** *(5/6 w/o `HairVol`)* | `b0: DfgLut`, `b1: Tier2Albedo`, `b2: Tier2Relief`, `b3: Tier2Moments`, `b4: KeyZ`, `b5: RimZ`, `b6: HairRootTau`, `b7: HairRootKok` *(or `UgiIrrad`)* | `Plate`, `SpecPlate`, `AlbedoPlate`, `MacroNormalTex`, `HairAccum`, `HairTau`, `Z` (`view`) |
| **9a** | `hair_path_a` (`dual_groom_v2.loft`: `K=8` + `tuy` + `24k` `ayvaUret`) | per-frame (`s0,2,3,4`, `clay<0.5`) | No (`0`) | Max `6` (`dg_project_strands`, `dg_vellus_emit`, `dg_tile_raster`, `dg_tile_replay`) | Max `3` | **`6 / 6`** | `RO: Z, KeyZ, Plate, HairNpLut, HairAlbumLut`; `WO: HairResolved`, `HairTangentTex` | `HairResolved`, `HairTangentTex` (`view`) |
| **9b** | `hair_path_b` (`dual_groom_v2.loft`: Coils + Baby-Hair + `2.03 px` AA + `28k` Vellus) | per-frame (`s1`, `clay<0.5`) | No (`0`) | `b0: DG_Cfg`, `b1: CoilsBuf`, `b2: HairVol` | *(none)* | **`3 / 6`** | `RO: Z, Plate` | `HairAccum`, `HairTau` (`view`, additive) |
| **10** | `finish` (`pass_finish.wgsl`: `SM_` `√A` Burley + `PCAM_` tone/bloom/unsharp + `STYL_` dual-style) | per-frame | Yes (`1`) | `b0: SceneOpticalBuf` | *(none)* | **`2 / 6`** | `b0: Plate`, `b1: SpecPlate`, `b2: AlbedoPlate`, `b3: Z`, `b4: MacroNormalTex`, `b5: HairResolved`, `b6: HairAccum`, `b7: HairTau` | `Swapchain` (`view`) |

> **Hard Ceiling Audit:**
> - **Peak SSBOs/stage across ALL 11 passes:** **`6 / 6`** (`bake_tier2`, `rig_eval`, `head_pass`, `hair_path_a`). Zero violations!
> - **Peak Sampled Textures/stage:** **`8 / 8`** (`head_pass`, `finish`). Matches `FuseCostBudget::default().max_sampled_reads = 8`!
> - **Peak Shmem:** `0 B` everywhere except `dual_groom_v2` (`5.0 KiB` `dg_tile_raster`, `2.5 KiB` `dg_tile_replay`, `1.0 KiB` Blelloch scan).
> - **Zero WGSL `override`s:** Every multi-subject SSBO begins with the 64-byte (`4 × vec4f`) self-describing header (`magic, version, num_subjects, stride_rows_per_subj`, offsets, dims, scales) verified via `arrayLength(&Buf)`.

### 5.3 Mandatory Execution Sequence for `Astra-H2C` (Beat-1 Challenger Order — Anti-Math-Theatre!)

1. **Step 1 — Tables & Bare-Clay Gate `H-G3` FIRST (`clay = 1`):**
   - Run zero-download Track A (`out/aaa_hero_unified/tables/` single-hop symlinks from `skyrim_max`, repairing 3 broken symlinks in `out/aaa_face_sprint/tables/`) + Track C `bake_bare_clay_5archetypes.py` (`< 45 s` CPU from `out/character-weights/gnm_head.npz` with `142` semi-sharp CC creases + `4–15 mm` `Tier1Macro` bony planes + `5×5` frontal-face RMS check **`>= 3.5 mm` on all 10 pairs** + `< 500 KiB` per-hero archive check!).
   - Verify `s0..s4` in matte grey clay (`albedo=0.50, rough=0.72, F0=0.04`, `0` hair) at `0° / 35° / 75°` under **`PLENS_` 85 mm perspective** (proves `4/4` core ID + **Elder-74F reads female, 70+** before tuning skin!).
2. **Step 2 — Wave 1 Anti-Wax, Eyes, Oral & `√A` Burley (`H-G2`):**
   - Wire all 9 Wave 1 modules (`LTC_`, `SKM_`, `PCAM_`, `SM_`, `MCT_`, `KRG_`, `WEYE_`, `ORAL_`, `SHPM_`) into `pass_head.wgsl` + `pass_finish.wgsl`.
   - Enforce: single roughness squaring (`r = sqrt(alpha)`), `PEGIM = 1.6` crease-relaxed dual-normal, `openpbr_fold_slope_variance` (`2.0 * k_curv + gain^2 * missing`), `sm_ines_sidelight_sh` + `sm_ines_rational_clip` (`4.6` skin / `2.35` lips), dual-compartment Fitz I–VI lips (`ΔE >= 7.6`, `h <= 35.6°`), decoupled shadow-side fill catchlight (`>= 3×` iris median) + `1.74 mm` lid flagging, `ORAL_` `33+17` aperture with `open_gate`, single-pass `√A` Burley (`d=(0.36,0.128,0.096) mm`, zero `t3_skin_wrap`).
3. **Step 3 — Dual-Groom v2 (`DG_`) + Dual-Style (`STYL_`) + Living `HUY_` (`style = 0|1`):**
   - Attach `Astra-H2B`'s `dual_groom_v2.loft` (`Path A` `K=8` + `24k` vellus for `s0,2,3,4`; `Path B` coils + `HairVol` + `scatterCurl` + `2.03 px` AA for `s1`).
   - Attach `Astra-H2A`'s `STYL_` in `pass_finish.wgsl` (`style=0` bit-exact bypass ↔ `style=1` anime/cel) and `HUY_` in `pass_rig.wgsl` (`lidContact +0.14 mm`, `>= 72%` grin aperture guard, `has_tusks` Orc isolation).
4. **Step 4 — Offline Gate (`tests/heads_wave1_fixtures/run_heads_wave1_gate.sh`) + Hardware Cert:**
   - Run all 7 offline stages (`0 LOC` in `crates/`, `0` `override`s, `0` prefix collisions, `loft wgsl-check --forbid-holes`, `wgsl_lint.py --forbid-holes --strict-groups`, `loft check --offline --precision f32 --json` on micro-fixtures + unified root).
   - Run `tools/gpu_lock.sh` M4 Metal `1024²` `f32` `det-only` 60-frame profiles (`<= 8–10 ms` p50, 2× SHA-256 bit-exact) across `5` archetypes × `4` angles × `style=0|1`; only after local M4 clears blind Opus `>= 9.0/10`, run fail-closed Vast.ai RTX 4080S spurt via `out/expedition_8h_heads/spurt_rtx_runner.py` (`<= 2.0 ms`, verified `$0.00/hr` teardown!).

---

## 6. Consolidated Hardware & Archive Budget Table

| Budget Dimension | Target (`H-G4`) | Projected Wave 2 (`head_hero_v2`) | Margin |
|---|---:|---:|---:|
| **Canonical Per-Hero Disk Archive** (`Tier0Macro` + `Tier1Crease` + `OGRENCI1` + `EarRBF/Optical`) | `< 512,000 B` (`500 KiB`) | **`473,231 B` (`462.14 KiB`)** (`0` PNGs, `0` splats) | **`+37.86 KiB`** |
| **Apple M4 Metal (`1024²`, `f32`, `det-only`) — Afro Path B (`s1`)** | `<= 8.0–10.0 ms` p50 | **`~6.4–7.3 ms`** (`head 2.95 + coils/vellus 1.25 + depth 0.68 + finish 1.15 + rig 0.35`) | **`+2.7 ms`** |
| **Apple M4 Metal (`1024²`, `f32`, `det-only`) — Straight `K=8` Path A (`s0,2,3,4`)** | `<= 10.0 ms` p50 | **`~8.2–9.3 ms`** (`head 2.85–3.25 + K=8/vellus 1.34–2.18 + depth 0.68 + finish 1.15 + rig 0.35`) | **`+0.7–1.8 ms`** |
| **Apple M4 Metal (`1024²`) — Stylized Anime (`style = 1`)** | `<= 8.0 ms` p50 | **`~4.8–6.2 ms`** (skips Burley SSS & micro-glints; `STYL_ <= 0.45 ms`) | **`+1.8–3.2 ms`** |
| **Vast.ai RTX 4080S Spurt (`1024²`, `f32`, `det-only`)** | `<= 2.0 ms` p50 | **`~1.1–1.5 ms`** (`~2.3–2.9 ms` @ `2048²`) | **`+0.5 ms`** |
| **Steady-State VRAM (All 5 Subjects Resident)** | `<= 256 MiB` (`<= 64 MiB` 1-subj bare clay) | **`~185 MiB` all 5** (`~52–102 MiB` single active subject) | **PASS** |
| **Peak SSBOs/Stage · `override`s · `crates/` LOC** | `<= 6` · `0` · `0` | **`6 / 6` · `0` · `0 LOC`** | **EXACT** |

---

## 7. Quick Sign-Off Checklist Before Any Wave 2 Builder Reports Done

- [ ] **Prefix Purity:** Every top-level `const`/`struct`/`fn`/`var` uses its frozen §2.1 prefix (`PLENS_`, `STYL_`, `UGI_`, `HUY_`, `DG_`, `SHPM_`, `SKM_`, `SM_`, `LTC_`, `PCAM_`, `MCT_`, `KRG_`, `WEYE_`, `ORAL_`). Zero `CSM_`, `km_`, `mb_`, `SP_`, `dg2_`, `sekme_`.
- [ ] **Red-Line Zero-Leak:** `git diff --stat crates/` is empty; `rg '^\s*override\b|fwidth|dpdx|dpdy'` returns `0` matches; `loft wgsl-check --forbid-holes` and `wgsl_lint.py --forbid-holes --strict-groups` return `ok: true`; `loft check --offline --precision f32 --json` returns `100% det: true`, `max_storage_per_stage <= 6`, `0` diagnostics.
- [ ] **Drift Traps Closed:** Exact `0.755875` rim flux (`ltc_rect` overlap or `0.8789244`), `2.0 * curvature` factor-of-2 into `openpbr_fold_slope_variance`, `min(pack2x16unorm(uv), 0xFFFFFFFDu)` in `uv_gi_sekme`, `open_gate` in `oral_aperture`, front-cap posterior cornea + GNM `14.600 / 7.242 mm` radii, `has_tusks` isolation on `s0,1,2,4`, `2.03 px` coil AA (`<= 1.5%` flicker), and `85 mm` perspective (`0` `ortho()`).
