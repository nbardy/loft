# 01 — Wave 1 `tier_pyramid_v1` & `vera_hero` Upgrade → `scenes/head_hero_v2/` Integration Patch Spec

> **Author:** Helium-H22 (Wave 1 Patch Planner, **READ-ONLY on code**)  
> **Date:** `2026-12-29`  
> **Inputs Audited:**
> - [01_audit_tier_pyramid_v1.md](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-29_heads_8h_ines_nobody_expedition/wave1_helium/01_audit_tier_pyramid_v1.md)
> - [02_audit_vera_hero_unified.md](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-29_heads_8h_ines_nobody_expedition/wave1_helium/02_audit_vera_hero_unified.md)
> - [03_audit_openpbr_skin_wiring.md](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-29_heads_8h_ines_nobody_expedition/wave1_helium/03_audit_openpbr_skin_wiring.md)
> - [05_audit_siggraph_tracks_ab.md](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-29_heads_8h_ines_nobody_expedition/wave1_helium/05_audit_siggraph_tracks_ab.md)
> - [06_ltc_softbox_math_spec.md](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-29_heads_8h_ines_nobody_expedition/wave1_helium/06_ltc_softbox_math_spec.md)
> - [07_burley_pegim_kbportre_spec.md](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-29_heads_8h_ines_nobody_expedition/wave1_helium/07_burley_pegim_kbportre_spec.md)
> - [08_ines_optics_oral_ear_spec.md](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-29_heads_8h_ines_nobody_expedition/wave1_helium/08_ines_optics_oral_ear_spec.md)
> - [02_unified_head_hero_v2_spec.md](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-29_heads_8h_ines_nobody_expedition/wave1_neon/02_unified_head_hero_v2_spec.md)
> - [beat1_heads_challenger_verdict.md](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-29_heads_8h_ines_nobody_expedition/audits/beat1_heads_challenger_verdict.md)
> - Live source inspected: [tier_pyramid_compare.loft](file:///Users/nicholasbardy/git/loft/out/tier_pyramid_v1/tier3_hair_and_scene/tier_pyramid_compare.loft), [tier_pyramid_compare.wgsl](file:///Users/nicholasbardy/git/loft/out/tier_pyramid_v1/tier3_hair_and_scene/tier_pyramid_compare.wgsl), [test_tier2_unpack.wgsl](file:///Users/nicholasbardy/git/loft/out/tier_pyramid_v1/tier2_tables/test_tier2_unpack.wgsl), [tier2_ogrenci.wgsl](file:///Users/nicholasbardy/git/loft/out/tier_pyramid_v1/tier2_tables/tier2_ogrenci.wgsl), [tier3_voronoi_skin.wgsl](file:///Users/nicholasbardy/git/loft/out/tier_pyramid_v1/tier3_optics/tier3_voronoi_skin.wgsl), [tier3_caustic_eye.wgsl](file:///Users/nicholasbardy/git/loft/out/tier_pyramid_v1/tier3_optics/tier3_caustic_eye.wgsl), [gnm_hero_unified.loft](file:///Users/nicholasbardy/git/loft/scenes/vera_hero/gnm_hero_unified.loft), [aniso_footprint.wgsl](file:///Users/nicholasbardy/git/loft/stdlib/materials/aniso_footprint.wgsl).

---

## 0. Hard Guarantees & Pre-Flight Operational Blockers

### Guaranteed Invariants for `scenes/head_hero_v2/`
| Red Line | Target | Proof Mechanism in This Spec |
|---|---|---|
| Rust core delta | **`0 LOC` in `crates/`** | Every module is zero-binding WGSL in `stdlib/`; scene lives in `scenes/head_hero_v2/`. |
| Storage buffers per stage | **`<= 6` SSBOs/stage** (counting `@group(0) @binding(2) loft_params`!) | Peak across **every** pass = `6 / 6` (`bake_tier2`, `rig_eval`); `head_pass` = **`5 / 6`**. |
| WGSL `override` keywords | **`0`** | All buffer capacities, tier modes, and view dims auto-detect via `arrayLength(&Buf)`, `textureDimensions(...)`, `sys::frame.size.xy`, and 64 B headers. |
| Determinism | **`100% det: true`** | `0` `fwidth`/`dpdx`/`dpdy`; all atlas/LUT reads use `textureLoad` (zero sampler bleed across packed sub-atlases); analytic pixel footprint via `aniso_footprint.wgsl`. |
| M4 Metal frame budget (`1024²`, `f32`, `det-only`) | **`<= 8.0–10.0 ms` p50** | Baseline `7.85–8.07 ms` minus `~1.35 ms` (31-band KM → `StaticOpticalAtlas`) + `~0.8–1.6 ms` new optics/eye/oral/glint = **`~7.3–9.2 ms`** (see §7). |
| Git hygiene | **`0` `.bin` bloat** | Reuse verified static GNM tables via symlink / external path + gitignored `scenes/head_hero_v2/tables/` packager (see §1). |

### Critical Pre-Flight Findings (MUST Execute Before First Render)
1. **All 16 `out/tier_pyramid_v1/` `.bin` tables are ABSENT from disk** (`12` runtime tables = `32.30 MiB` + `4` compact archives = `835.94 KiB`). Regenerate using the 4 intact deterministic Python bakers before packing `scenes/head_hero_v2/tables/`.
2. **`out/aaa_hero_unified/tables/` is EMPTY (`0 B`)**, **but** `/Users/nicholasbardy/git/skyrim_max/output/human-plan/experiments/skin/loft_out/aaa_hero_unified/tables/` is **100% intact** (`111` entries: `54` real files + `57` valid symlinks, **`0` broken**, `363.96 MiB`). Do **NOT** copy into git.
3. **Current SSBO red-line violations fixed by this plan:**
   - `tier_pyramid_compare.loft` `head_pass` binds **6 user SSBOs + `loft_params` = `7` SSBOs** (exceeds `<= 6`!). Fixed to **`5 / 6`** by folding `HairRootMap` into `Tier2Moments.zw` and packing `MeshTier0`/`1` → `HeadGeom`, `FacetTier0`/`1` → `HeadTopo`.
   - `scenes/vera_hero/gnm_hero_unified.loft` `actor` binds **`8` user SSBOs** (exceeds `<= 6`!). Fixed in `head_hero_v2` (and surgical `vera_hero` patch in §6).
4. **Beat-1 Camera Blind Spot ([beat1_heads_challenger_verdict.md](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-29_heads_8h_ines_nobody_expedition/audits/beat1_heads_challenger_verdict.md)):** `tier_pyramid_compare.wgsl:L56-59,L283` uses `ortho()` and constant parallel `V = view_frame()[2]`. **MUST** switch to true `85 mm` perspective at `1.5 m` with per-pixel `V = unit(cam_pos - v.p)` (see §4.2).
5. **Do NOT forget `has_tusks` guard on Orc `DrapeBasis.bin`** (`1.912 mm` leak on humans/elves if unguarded).
6. **Do NOT copy `gnm_hair_test.loft`'s `Normals` capacity bug (`17,821`).** Always size `Normals` at `2 * NUM_VERTS` (`35,642` for GNM Tier-0) so the second half stores rest-frame `F^T F - I` strain tensors.
7. **Parameter slot order rule:** Loft assigns `loft_params[3u..]` in **alphabetical (`BTreeMap`) order** (`0..2` reserved for lighting). Any edit to `param` names shifts slot indices unless locked identically in `common_abi.wgsl`!

---

## 1. Zero-Git-Bloat Asset Reuse & Packing Strategy (`scenes/head_hero_v2/tables/`)

Keep `scenes/head_hero_v2/tables/` gitignored (`.gitignore` entry `scenes/head_hero_v2/tables/*.bin` and `*.link`) and provide one idempotent local script `scenes/head_hero_v2/link_and_pack.py` that produces zero git-tracked binaries:

```text
# External / Regenerated Inputs (ZERO copies committed to git):
# (A) Verified static GNM tables (111 entries intact, 0 broken):
#     /Users/nicholasbardy/git/skyrim_max/output/human-plan/experiments/skin/loft_out/aaa_hero_unified/tables/
#     -> symlink into out/aaa_hero_unified/tables/ (keeps scenes/vera_hero/ & face_timeline.py snapshot working!)
#     -> symlink specific static files into scenes/head_hero_v2/tables/gnm_static/ (relative or absolute, gitignored)
#
# (B) Regenerated Tier Pyramid runtime tables (verify SHA-256 vs tier{1,2}_manifest.json):
#     1. out/tier_pyramid_v1/tier1_geom/build_tier1_geom.py        -> MeshTier{0,1}.bin, FacetTier{0,1}.bin
#     2. out/tier_pyramid_v1/tier2_tables/distill_portrait_table.py -> Ogrenci{Grid,Creases,Spots,TileBin}.bin
#     3. out/tier_pyramid_v1/tier3_optics/bake_cornea_caustic_lut.py -> CorneaCausticLUT.bin
#     4. out/tier_pyramid_v1/tier3_hair_and_scene/build_tier3_hair.py -> Hair{RootMap,Strands,Bind}.bin
```

### Exact Packed SSBO Files Generated Locally (`scenes/head_hero_v2/tables/`)
All multi-source SSBOs start with a **64-byte (`4 × vec4f`) header** so WGSL reads offsets dynamically with **zero `override`s**:
```wgsl
// hdr[0] = bitcast<vec4f>(vec4u(magic_u32, version_u32, num_subjects, stride_rows_per_subj))
// hdr[1] = bitcast<vec4f>(vec4u(tier_flags, aux_offset_a, aux_offset_b, aux_offset_c))
// hdr[2] = bitcast<vec4f>(vec4u(dim_x, dim_y, dim_z, extra_flags))
// hdr[3] = vec4f(scale_a, scale_b, scale_c, scale_d)
```

| Packed Table (`from:`) | Row Type | Contents (After 4-Row 64 B Header) | Size (2 Subj) | Source SHA-256 Inputs |
|---|---|---|---:|---|
| `HeadGeom.bin` | `Quad` (`v4`) | `MeshTier0` (`142,568`) + `MeshTier1` (`576,000`) | `10.97 MiB` | `a8e3035a…`, `0e32f29e…` |
| `HeadTopo.bin` | `Quad` (`v4`) | `FacetTier0` (`105,972`) + `FacetTier1` (`423,888`) | `8.09 MiB` | `45b057c1…`, `838af7b0…` |
| `SceneOpticalBuf.bin` | `Quad` (`v4`) | `CorneaCausticLUT` (`65,536`) + W2 optional entry coords (`65,536` when present) + `OralLipRim[33]` + `OralIncisal[17]` + `Cavity136B[N]` (`9` `vec4f` = `144 B` padded or packed `u32[34]` = `136 B` in `8.5`→`9` rows, `0` `f16` ext) + `KacRiceMom[4]` + `SubjectCfg[4×4]` + `PoseParams[24]` | `1.00 MiB` (W1) / `2.02 MiB` (W2+) | `249c44f8…` + `micro_cavity_136b` |
| `MacroAgeExprBuf.bin` | `Quad` (`v4`) | `Rest`/`ExprBasis` (symlinked from GNM `skyrim_max`!) + `Tier1Macro` (`XYZ` bone deltas) + `AgeShapeDeltas` + `LidSweep5` + `DrapeMeta`/`DrapeBasis` (guarded by `has_tusks`!) | `24.6 MiB` (shared!) | `Rest_*`, `ExprBasis`, `Drape*` |
| `Ogrenci{Grid,Creases,Spots,TileBin}.bin` | `Quad`/`Word` | Symlinked directly to `out/tier_pyramid_v1/tier2_tables/*.bin` (**0 duplication**) | `4.25 MiB` | `4c128451…`, `c6aa657f…`, `141e7441…`, `4e1e9e79…` |
| `Hair{RootMap,Strands,Bind}.bin` | `Quad`/`Word` | Symlinked directly to `out/tier_pyramid_v1/tier3_hair_and_scene/*.bin` (**0 duplication**) | `8.00 MiB` | `6a3bd33d…`, `03351b69…`, `289b06da…` |

> **Per-Hero Canonical Shipping Size stays `< 500 KiB`:** `Tier1SculptDelta_s{0,1}.bin` (`145.75 KiB`) + `OgrenciCompact_s{0,1}.bin` (`272.21 KiB`) = **`417.96 KiB`** (`0` PNGs, `0` neural splats).

---

## 2. Exact `scenes/head_hero_v2/` Directory & Zero-Collision Module Map

**All 9 new Wave 1 `stdlib/` modules are pure zero-binding, zero-`override`, zero-entry-point WGSL libraries** (`//@import ... as <alias>`), matching [openpbr.wgsl](file:///Users/nicholasbardy/git/loft/stdlib/materials/openpbr.wgsl) and [aniso_footprint.wgsl](file:///Users/nicholasbardy/git/loft/stdlib/materials/aniso_footprint.wgsl).

### 2.1 Complete Checklist of ALL 9 New Wave 1 `stdlib/` Modules (+ 3 Existing)

| # | Module Path | Prefix | Wave Active | Where Wired in `scenes/head_hero_v2/` | Exact Critical Contract / Audit Fix |
|---:|---|---|---|---|---|
| **E1** | `stdlib/materials/dfg_lut.wgsl` + `.loft` | `dfg_` | Existing | `main.loft` (`DfgLut` `64×64` `rgba16f`), `pass_head.wgsl` | Manual bilinear `textureLoad(..., 0)`; `.r=F0`, `.g=F90`, `.b=Charlie`. |
| **E2** | `stdlib/materials/openpbr.wgsl` | `openpbr_` / `op_` | Existing | `pass_head.wgsl` (include **after** `dfg_lut.wgsl`!) | **Single roughness squaring** (`r = sqrt(alpha)`); `roughness_x == roughness_y` bit-equal skips MLP; **double-Fresnel fix** `spec_w = (1-pay)/max(1-pay*f0,1e-4)`; `coat_normal` in **base tangent frame**; use `fast_dfg` helper (avoids 48-tap `op_coat_albedo` loop!). |
| **E3** | `stdlib/materials/aniso_footprint.wgsl` | `aniso_` | Existing | `pass_head.wgsl`, `pass_bake.wgsl` | Derivative-free `aniso_world_fp` (`0` `dpdx`/`dpdy`/`fwidth`); computes exact `mm_per_pixel` under 85 mm perspective. |
| **1** | `stdlib/lighting/ltc_rect.wgsl` | `ltc_` | **W1** | `pass_bake.wgsl` (`LtcLut` `16×16` sub-rect in `StaticOpticalAtlas`), `pass_head.wgsl` | Two-zone nested softboxes (`0.65` outer + `0.35×0.55²` core) for Key & Fill; **`2×5` rim quadrature normalized by `0.755875/0.860000 = 0.878924`** (fixes Nobody's `+13.78%` bias from [06_ltc_softbox_math_spec.md](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-29_heads_8h_ines_nobody_expedition/wave1_helium/06_ltc_softbox_math_spec.md)); Duff `|N.x|>0.9` guard on `tx`. |
| **2** | `stdlib/skin/km_lut.wgsl` | `km_` | **W1** | `pass_bake.wgsl` (`KmLut` `64×256` = 4×`64×64` slices in `StaticOpticalAtlas`), `pass_head.wgsl` | Replaces 31-band loop in `tier2_ogrenci.wgsl:L109-128` (**`-1.35 ms` in `head_pass`**); `textureLoad` trilinear lookup (`mel∈[0.005,0.15]` log, `blood∈[0.001,0.15]` log, `oxy∈[0.30,0.95]` linear; slice 3/Orc olive basis via `species_id`). |
| **3** | `stdlib/post/portrait_camera.wgsl` | `pcam_` | **W1** | `pass_finish.wgsl` | Single-pass **`√A`-split Burley resolve** (`d=(0.36,0.128,0.096) mm × (B/0.02)^(-0.13,-0.37,-0.27)`, **NO** `t3_skin_wrap`, excludes `through`/vellus/spec); Nobody portrait tone (`1.35` power, `0.006` toe, `0.35/0.65` shoulder, `2.8%` bloom, luma unsharp). |
| **4** | `stdlib/skin/micro_breakup.wgsl` | `mb_` | **W1** | `pass_head.wgsl` (skin + lips) | `PEGIM=1.6` micro-slope boost (relaxing to `1.0` on deep creases `|nf|∈[0.08,0.24]`, `FILMK=1.15`); 3-octave `kbPortre` (`0.46/1.05/2.3 mm` driving `spec_mul` at `0.309 mm/px`!); Inés **`sideLight` multiplicative oblique SH/rim** (`0.392*tanh(luma*5.75)`) for dark skin (`subject==0`/Fitzpatrick V–VI); **`film.ts` rational clip `x/(1+4.6x)`**; vermilion lip furrows (`lipA2=0.011+0.014*upper+min(0.066,0.53*var)`, clip `2.35`). |
| **5** | `stdlib/materials/micro_cavity_transport.wgsl` | `mct_` | **W1** (dual-mip + skin wiring) / **W3** (`136 B` `f16` cavities) | `pass_head.wgsl` | Dual-mip groove occlusion (`1+0.84*tanh(relief*7.6)`, **analytic `base_lod+2.95`**, zero `dpdx`); **cancellation-free `array<u32,34>` `f16` Cholesky solver** (`unpack2x16float`, **0 `enable f16;`**, Lane 7 nonnegative `project()` fix `212→0` negative diags!) for deep pores/wrinkles/Orc scar. |
| **6** | `stdlib/materials/kac_rice_glints.wgsl` | `krg_` | **W1** (stub/API locked) / **W3** (active skin micro-glints) | `pass_head.wgsl` | **Pure deterministic anisotropic Gaussian Kac–Rice reference kernel** (`ρ(s) = p_∇h(s)√H4 c(η)`, `c(η) ∈ [2/π, 2/3]`, Gardashov 2011 — **NO** killed universal `4/(3y³)` claim!); pre-whitened spectral moments in `SceneOpticalBuf` to prevent `f32` cancellation; gated off for `style >= 0.5`. |
| **7** | `stdlib/eye/wet_eye_optics.wgsl` | `weye_` | **W1** (decoupled catchlight + lid flag) / **W2** (entry LUT + parallax iris + 3D tear/caruncle) | `pass_head.wgsl` (`shade_globe`), `pass_rig.wgsl` (`lidContact`) | **Decouples `FILL_RGB`/`RIM_RGB` catchlight & tear sheen from `key_vis`!** Reflects Wave 1 LTC softbox with Inés **`1.74 mm` lid-thickness upper-edge flagging** (`14.15 mm` globe); auto-detects W2 entry coords via `arrayLength(&SceneOpticalBuf)`; adds `lidContact` `+0.14 mm` push (`r² < 42 mm²`, max `0.86 mm`). |
| **8** | `stdlib/oral/oral_aperture.wgsl` | `oral_` | **W1** (wet enamel/mucosa + baseline aperture) / **W2** (live 33-pt + 17-pt curve) | `pass_head.wgsl` (`case 3u,4u,5u` & `region==9u`) | Replaces flat Lambertian grey teeth & pitch-black oral void with `oralLight` (`spread = 0.55 + path*r`, key `r=0.36`, fill `r=0.66`), `33`-pt lip rim + `17`-pt incisal arch visibility, wet enamel (`F0=0.056`, `1.55 mm` incisal band), gingival saliva, and `has_tusks`-gated Orc tusk seal break. |
| **9** | `stdlib/rig/continuum_shape_macro.wgsl` | `csm_` | **W1** (API locked + `lid_sweep` helper) / **W3** (live `rig_eval` pass) | `pass_rig.wgsl` (`rig_eval` compute), `pass_head.wgsl` (`foldPair` normal/AO) | `Tier1Macro` XYZ bone deltas + `142` CC creases + forward-blink quadratic-Z **`lid_sweep`** (`w*(dx,dy,dz + 4*(1-w)*bulge_z)`) + neutral-anchored `8→90` aging + Inés **`foldPair`** (`0.79*exp(-0.42*(u-1.48)²)-exp(-1.71*u²)`, `0.32 mm` FD step, `-0.245*valley`) + `lidGrain` (`mip+2.12`, `exp(micro*0.88)`) + `huy` det micro-life. |

---

## 3. Exact Global Pass Schedule & SSBO Budget (`scenes/head_hero_v2/main.loft`)

### 3.1 Locked `param` Block (Alphabetical Order → Exact `loft_params[3..10]` Slots)
```loft
param age: f = 58 in 8..90         # loft_params[3].x
param angle: f = 0 in 0..3         # loft_params[4].x (0=front, 1=3/4, 2=profile, 3=low rim)
param closeup: f = 0 in 0..3       # loft_params[5].x (0=portrait, 1=eye, 2=hairline, 3=oral)
param expr: f = 0 in 0..1          # loft_params[6].x (0=neutral, 1=smile/snarl)
param rig: f = 0 in 0..2           # loft_params[7].x (0=LTC studio, 1=raking 75°, 2=overcast)
param style: f = 0 in 0..1         # loft_params[8].x (0=photoreal, 1=stylized)
param subject: f = 0 in 0..3       # loft_params[9].x (0=Elba/Dark, 1=Fair-58, 2=Elf, 3=Orc)
param tier_mode: f = 1 in 0..1     # loft_params[10].x (0=Tier0 baseline, 1=Tier1 full)
param yaw_offset: f = 0 in -55..55 # loft_params[11].x (additive turntable deg)
```
*(Wait: note alphabetical order! `age < angle < closeup < expr < rig < style < subject < tier_mode < yaw_offset` — matches `loft_params[3..11]`, zero renumbering between Wave 1 → 3! Keep `subject=0` Dark/Elba and `subject=1` Fair-58 in `tier_pyramid_v1` parity mode, OR normalize in `SubjectCfg` header inside `SceneOpticalBuf`.)*

### 3.2 `StaticOpticalAtlas` (`256×256` `rgba16f`, `on load`, `0` SSBOs, `textureLoad`-only)
| Sub-Region `(x, y)` | Size | Module | Channel Layout | Bytes |
|---|---:|---|---|---:|
| `[0..63, 0..255]` | `64×256` (`64×64×4`) | `km_lut` | `.rgb` = linear skin diffuse reflectance (`mel` X, `blood` Y, `oxy/bili/species` Z=`0..3`); `.a = 1.0` | `128 KiB` |
| `[64..79, 0..15]` | `16×16` | `ltc_rect` | Rows `0..7`: `(T00,T02,T20,T22)/T11`; Rows `8..15`: `(alb, S5, 0, 1)` | `2 KiB` |
| *(Reserved `[80..255, 0..255]`)* | — | W2/W3 | Open for Orc/Elf extended chromophore or `Np` slice | *(inside 512 KiB atlas)* |

*(Because `km_lookup_rgb` and `ltc_lookup` use explicit integer `textureLoad(StaticOpticalAtlas, coord, 0)` with clamped local coordinates, **zero cross-region bleed** is mathematically guaranteed!)*

### 3.3 Complete Pass-by-Pass Binding Verification (`<= 6` SSBOs/Stage, `<= 8` `G3` Textures in `head_pass`)

| # | Pass | Trigger | `G0` `loft_params`? | `G1` Read SSBOs | `G2` Write SSBOs | **Total SSBOs** | `G3` Read Textures | Writes |
|---|---|---|---|---|---|---:|---|---|
| **0** | `bake_static_luts` | `on load` | No (`0`) | *(none)* | *(none)* | **`0 / 6`** | *(none)* | `StaticOpticalAtlas` (`256×256` `rgba16f`) |
| **1** | `bake_dfg` (`dfg_lut.loft`) | `on load` | No (`0`) | *(none)* | *(none)* | **`0 / 6`** | *(none)* | `DfgLut` (`64×64` `rgba16f`) |
| **2** | `bake_tier2` | `on dirty(subject, style, age)` | Yes (`1`) | `OgrenciGrid`, `OgrenciCreases`, `OgrenciSpots`, `OgrenciTileBin`, `HairRootMap` | *(none)* | **`6 / 6`** | *(none)* | `Tier2Albedo`, `Tier2Relief`, `Tier2Moments` (`1024²` `rgba16f`) |
| **3** | `rig_eval` *(W3 `csm_`)* | per-frame | Yes (`1`) | `HeadGeom`, `HeadTopo`, `MacroAgeExprBuf`, `SceneOpticalBuf` | `HeadPosed` | **`6 / 6`** | *(none)* | *(SSBO: `HeadPosed`)* |
| **4** | `key_depth` | per-frame | Yes (`1`) | `HeadPosed` *(W1: `HeadGeom`)*, `HeadTopo` | *(none)* | **`3 / 6`** | *(none)* | `KeyZ` (`1024²` `depth32f`) |
| **5** | `rim_depth` | per-frame | Yes (`1`) | `HeadPosed` *(W1: `HeadGeom`)*, `HeadTopo` | *(none)* | **`3 / 6`** | *(none)* | `RimZ` (`1024²` `depth32f`) |
| **6** | `head_pass` | per-frame | Yes (`1`) | `HeadPosed` *(W1: `HeadGeom`)*, `HeadTopo`, `SceneOpticalBuf`, `HairVol` *(W2 sparse, optional)* | *(none)* | **`5 / 6`** *(W1: `4 / 6`)* | `b0: DfgLut`, `b1: StaticOpticalAtlas`, `b2: Tier2Albedo`, `b3: Tier2Relief`, `b4: Tier2Moments`, `b5: KeyZ`, `b6: RimZ`, `b7: EyeAuxTex` *(W2)* | `Plate`, `SpecPlate`, `AlbedoPlate`, `HairAccum`, `HairTau`, `Z` (`view`) |
| **7** | `hair_pass` *(W1 OIT / W2 Path B coils)* | per-frame | Yes (`1`) | `HeadPosed` *(W1: `HeadGeom`)*, `HairStrands`, `HairBind`, `SceneOpticalBuf` | *(none)* | **`5 / 6`** | `b0: Z`, `b1: KeyZ` | `HairAccum`, `HairTau` (`view`, additive) |
| **8** | `finish` | per-frame | Yes (`1`) | `SceneOpticalBuf` | *(none)* | **`2 / 6`** | `b0: Plate`, `b1: SpecPlate`, `b2: AlbedoPlate`, `b3: Z`, `b4: HairAccum`, `b5: HairTau` *(+ `b6: HairResolved` W2 Path A)* | `Swapchain` (`view`) |

> **Peak SSBO Verification:** `bake_tier2` = **`6 / 6`**, `rig_eval` = **`6 / 6`**, `head_pass` = **`4 / 6` (W1) → `5 / 6` (W2/W3)**, `hair_pass` = **`5 / 6`**, `finish` = **`2 / 6`**.  
> **Note on `head_pass` `G3` Textures:** Exact **`7 / 8` in W1**, **`8 / 8` in W2** (strictly within `FuseCostBudget::default().max_sampled_reads = 8`).  
> **Note on MRT Clear Trick:** Preserve `tier_pyramid_compare.loft:L42-43` — `head_pass` writes `HairAccum` and `HairTau` as zeros on the first opaque depth-tested draw (free zero-clear every frame without needing separate clear passes!). Note: add a tiny clear or fullscreen background check so pixels with `Z == 1.0` are handled cleanly (already guarded at `tier_pyramid_compare.wgsl:L469`).

---

## 4. Exact Line-by-Line Patch Map: `out/tier_pyramid_v1/` → `scenes/head_hero_v2/`

### 4.1 `tier_pyramid_compare.loft` (Lines `1–53`) → `scenes/head_hero_v2/main.loft`

| Old Line(s) | Exact Old Code | Exact Replacement in `scenes/head_hero_v2/main.loft` | Why |
|---|---|---|---|
| `L2` | `use wgsl "tier_pyramid_compare.wgsl" as portrait` | `use stdlib::materials::dfg_lut::{DfgLut}` + `use wgsl "pass_bake.wgsl" as bake`, `use wgsl "pass_head.wgsl" as head`, `use wgsl "pass_hair.wgsl" as hair`, `use wgsl "pass_finish.wgsl" as finish` | Modular zero-collision split + binds `DfgLut` (`64×64`). |
| `L4–8` | `closeup, expr, subject, tier_mode, yaw` | Replace with locked 9-param alphabetical block from §3.1 (`age, angle, closeup, expr, rig, style, subject, tier_mode, yaw_offset`) | Stable `loft_params[3..11]` across W1→W3. |
| `L13–20` | Fixed `1024x1024` targets, missing `StaticOpticalAtlas`, `Tier2Moments`, `RimZ`, `AlbedoPlate` | Add `StaticOpticalAtlas: rgba16f 256x256`, `Tier2Moments: rgba16f 1024x1024`, `RimZ: depth32f 1024x1024`; change `Plate`, `SpecPlate`, `Z`, `HairAccum`, `HairTau` to **`view`** + add `AlbedoPlate: rgba16f view` | Supports `1024²` M4 & `2048²` RTX with `0` `override`s; decouples `√A` for single-pass Burley. |
| `L23–34` | 12 separate `table(...)` declarations (`6` read directly by `head_pass` + `loft_params` = **`7` SSBOs!**) | Replace `MeshTier0`/`1` → `HeadGeom`, `FacetTier0`/`1` → `HeadTopo`, `CorneaCausticLUT` (+ W2 oral/cavity/ear) → `SceneOpticalBuf`; keep `Ogrenci*` and `Hair*` via symlinked paths | Drops `head_pass` from `7 → 4` SSBOs (W1) / `5` (W2/W3); removes `override`/hardcoded strides. |
| *(new)* | *(missing)* | Add `pass bake_static_luts on load reads [FrameUniform] writes [StaticOpticalAtlas]` calling `bake::static_luts_fs` (`km_bake_3d_slice` + `ltc_bake_lut_texel`) | Eliminates per-fragment 31-band KM loop (**`-1.35 ms`**) & bakes `16×16` LTC (`2 KiB`). |
| `L36–38` | `pass bake_tier2 on dirty(subject) ... writes [Tier2Albedo, Tier2Relief]` | `pass bake_tier2 on dirty(subject, style, age) reads [FrameUniform, OgrenciGrid, OgrenciCreases, OgrenciSpots, OgrenciTileBin, HairRootMap] writes [Tier2Albedo, Tier2Relief, Tier2Moments]` | Exact **`6 / 6`** SSBOs; folds `HairRootMap` into `Tier2Moments.zw` so `head_pass` drops a binding & stores fp16 slope variance + 6-bit/fp16 roughness! |
| `L40–42` | `key_depth` only | Add `pass rim_depth` writing `RimZ` (uses `HeadGeom` / `HeadPosed`, `HeadTopo` = `3 / 6` SSBOs) | Enables crisp rear rim shadowing alongside `2×5` rim quadrature. |
| `L44–46` | `head_pass` reading 10 bindings (`7` SSBOs!) | `pass head_pass reads [FrameUniform, HeadGeom, HeadTopo, SceneOpticalBuf, DfgLut, StaticOpticalAtlas, Tier2Albedo, Tier2Relief, Tier2Moments, KeyZ, RimZ] writes [Plate, SpecPlate, AlbedoPlate, HairAccum, HairTau, Z]` | Exact **`4 / 6` SSBOs**, **`7 / 8` textures**. Note: `vertices:` still uses `tier_mode` (or `HeadTopo` header count). |
| `L47–49` | `hair_pass` reading `MeshTier0`+`MeshTier1` | `hair_pass` reads `[FrameUniform, HeadGeom, HairStrands, HairBind, SceneOpticalBuf, Z, KeyZ]` (`5 / 6` SSBOs) | Eliminates dual-mesh alias bindings. |
| `L50–52` | `finish` missing `AlbedoPlate` | `finish` reads `[FrameUniform, SceneOpticalBuf, Plate, SpecPlate, AlbedoPlate, Z, HairAccum, HairTau]` writes `[Swapchain]` (`2 / 6` SSBOs) | Enables `√A * (Burley * (√A * E))` resolve & `portrait_camera` tone curve. |

### 4.2 `test_tier2_unpack.wgsl` (`L1–90`) & `tier2_ogrenci.wgsl` (`L1–192`) → `pass_bake.wgsl`

| File & Line(s) | Current Defect | Exact Patch |
|---|---|---|
| `test_tier2_unpack.wgsl:L10–13` | `struct Tier2Bake` has only `@location(0) Tier2Albedo`, `@location(1) Tier2Relief` | Add `@location(2) Tier2Moments: vec4f` = `vec4f(slope_var_x, slope_var_y, roots.x, roots.z)` (plus store **unquantized fp16 roughness** in `Tier2Relief.z` OR pack 6-bit roughness into `Tier2Moments` / `t2_pack_dome_oil` upgrade!). |
| `test_tier2_unpack.wgsl:L58–83` | Zero `HairRootMap` sampling; zero slope second moments `(E[px²], E[py²])`; zero `style >= 0.5` attenuation | Add `@group(1) @binding(4) var<storage, read> HairRootMap: array<vec4f>;`; compute `roots` (`bilerp` in `256²` slice), compute `var_sx = slope.x*slope.x + fine_var`, `var_sy = slope.y*slope.y + fine_var` (store in `Tier2Moments.xy`), pack `roots.x, roots.z` in `.zw`, and encode `roots.y, roots.w` (or `ao`+`rough`) cleanly. **Bonus:** When `style >= 0.5`, scale pore/spot relief by `0.15×`! |
| `test_tier2_unpack.wgsl:L86–89` | Hardcoded `p.xy / 1024.0` and `loft_params[5u]` | Use `p.xy / vec2f(textureDimensions(Tier2Albedo))` (or `1024.0` constant for fixed target) and updated `loft_params[9u]` (`subject`). |
| `tier2_ogrenci.wgsl:L109–128` | `t2_chromophore_to_linear_rgb` runs a **31-band loop inside `head_fs`** (`~1.35 ms`!) | Move 31-band loop into **`km_bake_3d_slice`** (`pass_bake.wgsl`, `on load`). Runtime `head_fs` calls **`km::km_lookup_rgb(StaticOpticalAtlas, ln_mel, ln_hemo, oxy, species_id)`** (1 manual trilinear `textureLoad` = `8` loads, **`~0.02 ms`**!). |
| `tier2_ogrenci.wgsl:L140–151` | `t2_pack_dome_oil` quantizes roughness to **2 bits** (`0.34 + 0.08*q` — severe contour banding!) | Upgrade to **`>= 6-bit`** roughness (store unquantized `rough_base` in `Tier2Relief.z` or pack `6-bit` into `Tier2Albedo` unused range; keep `t2_unpack_dome_oil` exact integer decode **before** `bilerp`!). |

### 4.3 `tier_pyramid_compare.wgsl` (`L1–481`) → `pass_head.wgsl` + `pass_hair.wgsl` + `pass_finish.wgsl`

| Old Line(s) | Current Defect / Code | Exact Replacement (With Module Prefix) | Module Wired |
|---|---|---|---|
| `L1–6` | Imports only `t2`, `bake`, `skin`, `eye`, `kil` | Add `//@import "../../../stdlib/materials/dfg_lut.wgsl" as dfg`, `openpbr.wgsl`, `aniso_footprint.wgsl`, `ltc_rect.wgsl`, `km_lut.wgsl`, `micro_breakup.wgsl`, `micro_cavity_transport.wgsl`, `kac_rice_glints.wgsl`, `wet_eye_optics.wgsl`, `oral_aperture.wgsl`, `continuum_shape_macro.wgsl`, `portrait_camera.wgsl` | **All 9 + 3 existing** |
| `L10–17` | 8 separate `@group(1)` bindings (`BaseMesh`, `BaseFacets`, `SculptMesh`, `SculptFacets`, `CorneaCausticLUT`, `HairRootMap`, `HairStrands`, `HairBind`) | `pass_head.wgsl` declares **ONLY 3** `@group(1)` bindings (`0: HeadGeom`, `1: HeadTopo`, `2: SceneOpticalBuf`) + `G0 b2: loft_params` = **`4 / 6` SSBOs**. Read base/sculpt offsets from `HeadGeom[0..3]` & `HeadTopo[0..3]` headers (`arrayLength` guard). | Zero `override`, `<= 6` SSBOs |
| `L19–26` | `G3` missing `DfgLut`, `StaticOpticalAtlas`, `Tier2Moments`, `RimZ`, `AlbedoPlate` | Map `G3`: `0:DfgLut`, `1:StaticOpticalAtlas`, `2:Tier2Albedo`, `3:Tier2Relief`, `4:Tier2Moments`, `5:KeyZ`, `6:RimZ` (plus `7:EyeAuxTex` in W2). | `<= 8` `G3` reads |
| `L28–32` | Old `loft_params[3..7]` | Re-bind via `common_abi.wgsl` to `loft_params[3..11]` (§3.1) + read `SubjectCfg` from `SceneOpticalBuf`. | Stable W1→W3 ABI |
| `L47–59` | **`ortho()` camera** + constant `V = view_frame()[2]` (`L283`) — **Beat-1 BLIND SPOT!** | Replace `ortho()` with true **`85 mm` perspective projection** (`cam_dist = 1500 mm` portrait, `vfov = 2*atan(crop_half_h/1500)` — scaled per `closeup` macro, `near = 250 mm, far = 2500 mm`) and compute **per-pixel** `let V = unit(cam_pos_mm - v.p);` + analytic `let fp = aniso::aniso_world_fp(...)`. | `aniso_footprint` + Beat-1 `I-1` |
| `L92–97` | Hardcoded `288000u` / `71284u` strides & `105972u` magic vertex limit | Read `stride`, `vert_count`, `tri_corner_count` from `HeadGeom[0]` / `HeadTopo[0]` headers; clamp with `arrayLength(&HeadGeom)` / `arrayLength(&HeadTopo)`. | Zero `override` |
| `L138–150` | `head_vs` applies only `rest + smile*delta` | Call `csm::csm_lid_sweep_quadz(...)` on eyelid-tagged verts (and W3 `rig_eval` outputs full `HeadPosed` including `Tier1Macro` XYZ + `142` CC creases + `age_morph`). | `continuum_shape_macro` |
| `L193–226` | `shade_globe` passes single `KEY_RGB, vis` into `eye::t3_shade_eye_nobody` (`key_vis` kills `2.4*rim` & `0.14*tear`!) | Replace with **`weye::weye_shade_eye(...)`**: pass **independent** `key_col, key_vis, fill_col, rim_col`; reflect **`ltc::ltc_cornea_softbox_hit(R, key_quad, lid_flag_1_74mm)`** + unoccluded fill strip; auto-detect W2 entry-point caustic coords via `let has_entry = arrayLength(&SceneOpticalBuf) >= (c_off + 131072u)`. | `wet_eye_optics` + `ltc_rect` |
| `L228–235` | `struct PortraitPlates` has 4 MRTs (`diffuse, specular, clear_accum, clear_tau`) | Add **`@location(2) albedo: vec4f`** (`sqrt_A` in `.rgb`, `tissue_id` or style ink ID in `.w`); shift `clear_accum` → `@location(3)`, `clear_tau` → `@location(4)`. Keep zero-clear for `HairAccum`/`HairTau`! | `portrait_camera` `√A` split |
| `L252–279` | `skin_light`: (1) calls per-frag 31-band `t2_chromophore_to_linear_rgb`; (2) `aa = (0,0)` dead domes at `0.309 mm/px`; (3) `t3_skin_ggx` `r^4` mirror bug; (4) static `coat` debit; (5) `t3_skin_wrap(3.50)` double-SSS; (6) point key spec | Replace completely with the 7-step **Wave 1 Anti-Wax Pipeline** below (§5)! | `km_lut` + `openpbr` + `ltc_rect` + `micro_breakup` + `micro_cavity_transport` + `kac_rice_glints` + `continuum_shape_macro` |
| `L295–301` | `case 3u, 4u, 5u` flat grey teeth `(0.66,0.59,0.47)` + `region==9` black void `(0.018,0.003,0.003)` | Replace with **`oral::oral_lip_window_vis(...)`** (W1 analytic ellipse fallback → W2 live `33`-pt lip rim + `17`-pt incisal arch from `SceneOpticalBuf`), **`oral::oral_shade_enamel`** (`F0=0.056`, `1.55 mm` translucent incisal band), **`oral::oral_shade_gingiva`**, **`oral::oral_shade_tongue`**, and `has_tusks`-gated **`oral::oral_tusk_seal_break`**. | `oral_aperture` |
| `L312–316` | `bind_root` hardcodes `49152u` / `24576u` | Read `strand_stride`, `tier1_offset` from `HairBind` / `SceneOpticalBuf` header (`arrayLength` guard). | Zero `override` |
| `L424–449` | `burley()` blurs **already-pigmented** `Plate` at `R = 3.5 mm` (`d_R = 0.583 mm`) | Replace with **`pcam::pcam_burley_sqrt_resolve(...)`** using Nobody **`d = (0.36, 0.128, 0.096) mm`** on `Plate` (`√A * E_diff`) and multiplying **`AlbedoPlate.rgb` (`√A`) strictly post-blur!** Skip blur for `tissue_id == 0.0` (eye/oral/dense hair) and `style >= 0.5`. | `portrait_camera` |
| `L456–478` | `develop()` ACES yellow shoulder; no bloom or luma unsharp | Replace with **`pcam::pcam_nobody_tone`** (`1.35` power, `0.006` toe, `0.35/0.65` shoulder, `2.8%` bloom, luma-only unsharp) for `style < 0.5`, or `pcam::pcam_stylized_finish` for `style >= 0.5`. | `portrait_camera` |

---

## 5. Exact `skin_light` 7-Step Anti-Wax Wiring (Copy-Paste Blueprint for `pass_head.wgsl`)

Include order inside `pass_head.wgsl`:
`frame_uniform.wgsl` → `dfg_lut.wgsl` → `openpbr.wgsl` → `aniso_footprint.wgsl` → `ltc_rect.wgsl` → `km_lut.wgsl` → `micro_breakup.wgsl` → `micro_cavity_transport.wgsl` → `kac_rice_glints.wgsl` → `wet_eye_optics.wgsl` → `oral_aperture.wgsl` → `continuum_shape_macro.wgsl`

```wgsl
// 1. Chromophore albedo from 128 KiB StaticOpticalAtlas (replaces 31-band loop -> -1.35 ms!)
let t2_rgb = km::km_lookup_rgb(StaticOpticalAtlas, alb.x, alb.y, alb.z, cfg.species_id);
let albedo = mix(t2_rgb * pigment, undercoat, smoothstep(0.0, 0.96, roots.z));
let sqrt_A = sqrt(max(albedo, vec3f(0.0)));

// 2. Analytic perspective footprint (0 dpdx/dpdy, 100% det: true) + kbPortre 3-oct breakup
let fp_world = aniso::aniso_world_fp(...); // exact mm/px from 85 mm perspective Jacobian
let fp_mm = (fp_world.width_m * 1000.0) / max(abs(dot(N, V)), 0.15);
let dome_aa = skin::t3_skin_footprint(fp_world.width_m * 1000.0, dot(N, V)); // domes fade smoothly
let mb = mb::mb_kb_portre(v.rest, fp_mm, dome_aa.x, 1.0 - roots.z, cfg.mb_gains, cfg.seed);
let fold = csm::csm_nasal_fs_normal_and_ao(v.rest.xy, gw, N, T, B); // W1 analytic foldPair pleats

// 3. PEGIM=1.6 dual-normal construction (narrow oil boosts fine relief 1.6x, relaxes to 1.0x on creases)
let nf = micro_world - fold.xyz;
let wrinkle_t = smoothstep(0.08, 0.24, length(nf));
let n_narrow = unit(fold.xyz + nf * mix(mix(1.6, 1.15, film), 1.0, wrinkle_t));
let n_broad  = unit(fold.xyz + nf * cfg.broad_pore_gain);

// 4. Single roughness squaring + EXACT factor-of-2 variance folding (Tier2Moments + curvature + kbPortre)
let var_trace = min(0.36, 2.0 * (moments.x + moments.y) + curv_dn_dm_sq); // openpbr folds 0.5*trace!
let alpha_narrow = select(clamp(0.20 + 0.14 * rough_n, 0.20, 0.34), 0.11, lip > 0.5); // vermilion lipA2!
let alpha_broad  = clamp(0.40 + 0.14 * rough_b, 0.40, 0.54);
let r_narrow = openpbr::openpbr_fold_slope_variance(sqrt(alpha_narrow), var_trace);
let r_broad  = openpbr::openpbr_fold_slope_variance(sqrt(alpha_broad),  var_trace);

// 5. Dual-mip groove occlusion (analytic LOD, zero dpdx) + Track B cavity transport (W3 136B f16)
let groove_ao = mct::mct_dual_mip_groove_ao(alb.w, broad_ao, oil);
let cavity = base_ao * groove_ao * domes.z * fold.w * exp(-0.83 * roots.y);
// Optional W3 deep pore/scar cavity: let S_cav = mct::micro_cavity_136b(cav_u32_34, r_8);

// 6. Two-zone nested LTC softboxes (Key & Fill) + normalized 2x5 Rim (0.878924 bias fix!)
//    Wired via OpenPBR fast_dfg adapter (1 extra dfg_lookup instead of 48-tap op_coat_albedo loop!)
let pay = mix(mix(0.34 + 0.30 * oil, 0.80, oil), 0.95, film);
let f0 = 0.028 * (0.8 + 0.4 * oil);
// -> single-pass energy-conserving debit: coat_pass * sheen_pass * diffuse_scale (NO double-Fresnel!)
let ltc_k = ltc::ltc_eval_two_zone(n_broad, n_narrow, V, r_broad, r_narrow, pay, f0, key_quad, StaticOpticalAtlas);
let ltc_f = ltc::ltc_eval_two_zone(n_broad, n_narrow, V, r_broad, r_narrow, pay, f0, fill_quad, StaticOpticalAtlas);
let rim_s = ltc::ltc_eval_rim_2x5_norm(n_broad, n_narrow, V, r_broad, r_narrow, pay, f0, rim_quad); // * 0.878924!

// 7. Ines anti-ashy oblique dark-skin SH + rational clip + Kac-Rice Gaussian glints (W3)
//    STRICTLY ZERO t3_skin_wrap! Store sqrt_A * E_diff in Plate, sqrt_A in AlbedoPlate!
let E_fill_safe = mb::mb_ines_sidelight(albedo, n_broad, V, fill_irrad, cfg.melanin_gate);
let E_diff = vis * ltc_k.irrad + E_fill_safe + rim_vis * rim_s.irrad; // NO diffuse wrap!
let spec_raw = (vis * ltc_k.spec + ltc_f.spec + rim_vis * rim_s.spec) * mb.spec_mul * cavity;
let spec_glint = spec_raw + krg::krg_eval_skin_glints(v.rest, fp_world, n_narrow, V, key_dir, r_narrow, oil, cfg.glint_dens);
let spec_out = mb::mb_rational_clip(spec_glint, select(4.6, 2.35, lip > 0.5)) * (1.0 - 0.88 * roots.z);
// Output:
//   Plate       = vec4f(debit * sqrt_A * E_diff + through_outside_sss + vellus, tissue_id)
//   SpecPlate   = vec4f(spec_out, d_mm_scale)
//   AlbedoPlate = vec4f(sqrt_A * cavity_exit_tint, style_ink_id)
```

*(**Important SSS Split Verification:** When `finish_fs` blurs `Plate` with `pcam_burley_sqrt_resolve` at `d=(0.36, 0.128, 0.096) mm` and multiplies by `AlbedoPlate.rgb = sqrt_A`, a uniform patch `A=1, E=1` evaluates to `1 * (Σw_i * 1) = 1.000 ± 0.001` — **0% double-SSS drift!** Keep `through` ear/ala transmission and `vellus` sheen **outside** the blurred plate (or add directly into `SpecPlate` with `.w` flag) so pores, freckles, and ear edges never smear!)*

---

## 6. Backward-Compatible Upgrade Path for `scenes/vera_hero/`

Keep `scenes/vera_hero/gnm_hero_unified.loft` strictly compatible with `tools/loft-verify/face_timeline.py snapshot` (`--table` aliases `Rest`, `TissueZone`, `ExprWeights`, `PoseParams`, `GroomMeta`, `GroomCPs`, `Style`, `Lens` MUST stay intact!):

1. **Fix `actor` Pass `8 → 6` SSBO Cap (`0` re-bake required!):**
   - Merge `Style` (`12` `v4`) + `Lens` (`3` `v4`) into one runtime/packed `SceneParams` (`16` `v4`, `-1` SSBO).
   - Expand `Normals` stride from `2` to `3` `vec4f`/vert inside `pass normals` (`gnm_unified_rig.wgsl`) to carry `Rest` UV/rest-pos (`-1` SSBO).
   - Result: `actor` reads `BodyFinal, OpaqueDraw, TissueZone, FaceAtlas, NormalsExt, SceneParams` = **`6 / 6` SSBOs**.
2. **Link Static GNM Tables into `out/aaa_hero_unified/tables/`:** Symlink the `54` intact static files from `/Users/nicholasbardy/git/skyrim_max/output/human-plan/experiments/skin/loft_out/aaa_hero_unified/tables/`, then re-run `bake_unified_tables.py` (`FaceAtlas_packed.bin` = `42.58 MiB`) and `build_grooms_v2.py` (`Groom_*_adaptive_{meta,cps}.bin`).
3. **Swap Optical Modules Only:** Import `ltc_rect`, `micro_breakup` (`PEGIM=1.6`, `sideLight`, rational clip), `wet_eye_optics` (decoupled catchlight), and `portrait_camera` (`pcam_nobody_tone`) into `gnm_face_unified.wgsl` and `gnm_unified_post.wgsl` while preserving `stdlib/groom/tile.wgsl` `K=8 + Pass-B` hair and the `3-MRT` contract.

---

## 7. M4 Metal Frame-Time Budget Proof (`1024²`, `f32`, `det-only`)

Anchored directly to live uncontended profiles [prof_s0_t1.json](file:///Users/nicholasbardy/git/loft/out/tier_pyramid_v1/metal_live/prof_s0_t1.json) (`7.85 ms` p50) and [prof_s1_t1.json](file:///Users/nicholasbardy/git/loft/out/tier_pyramid_v1/metal_live/prof_s1_t1.json) (`8.07 ms` p50):

| Pass | Baseline (`tier_pyramid_v1`, measured) | **W1 `head_hero_v2` (projected)** | Delta Reason | **W2/W3 Full 9-Module (projected)** |
|---|---:|---:|---|---:|
| `bake_static_luts` + `bake_dfg` | — | **`0.00 ms`** | `on load` once | **`0.00 ms`** |
| `bake_tier2` | `0.00 ms` | **`0.00 ms`** | `on dirty(subject, style, age)` | **`0.00 ms`** |
| `rig_eval` *(W3 `csm_`)* | — | — | — | `+0.35 ms` |
| `key_depth` + `rim_depth` | `0.40–0.43 ms` *(key only)* | **`0.68 ms`** | `+0.26 ms` for `RimZ` | **`0.68 ms`** |
| `head_pass` | `3.22–3.61 ms` | **`2.85 ms`** | **`-1.35 ms`** (KM 31-band → LUT) `+0.75 ms` (OpenPBR `fast_dfg` + LTC + `kbPortre` + `sideLight` + `weye`/`oral`) | **`3.35 ms`** (`+0.50 ms` W2/W3 `weye` parallax + `oral_33/17` + `mct_136b` + `krg_`) |
| `hair_pass` | `2.61–3.16 ms` | **`2.65 ms`** | Same `hair_pass` (W2 Path B coils = **`0.95 ms`**!) | **`0.95 ms`** *(Afro coils)* / **`2.85 ms`** *(Straight `K=8`)* |
| `finish` | `1.14–1.17 ms` | **`1.25 ms`** | `+0.09 ms` (Nobody tone + bloom + luma unsharp; single-pass `√A` Burley) | **`1.05–1.25 ms`** |
| **TOTAL p50** | **`7.85–8.07 ms`** | **`~7.43 ms`** (**`<= 8.0 ms`**) | **PASS** | **`~6.38 ms` (Afro) / `~8.48 ms` (Straight `K=8`)** (**`<= 10.0 ms`**) |

*(Note: In `pass_head.wgsl`, **do NOT** invoke `openpbr_prepare` when `coat_weight > 0` without replacing `op_coat_albedo`'s 48-tap QMC loop with `dfg_lookup` — that loop alone would add `~1.5–2.5 ms` and blow the `8 ms` budget!)*

---

## 8. Wave 2 Builder Execution Order & Acceptance Commands

1. **Regenerate & Link Tables (no git bloat):** Run the 4 `out/tier_pyramid_v1/` bakers (verify SHA-256s vs `tier{1,2}_manifest.json`), symlink `skyrim_max` GNM static tables, run `scenes/head_hero_v2/link_and_pack.py`.
2. **Wave 1 Optics Slice First (`H-G2`):** Land `main.loft` + `common_abi.wgsl` + `pass_bake.wgsl` + `pass_head.wgsl` + `pass_hair.wgsl` + `pass_finish.wgsl` wiring **`ltc_rect`, `km_lut`, `portrait_camera`, `micro_breakup`, `micro_cavity_transport` (dual-mip)**, decoupled **`wet_eye_optics`**, wet **`oral_aperture`** fallback, and **85 mm perspective** (stubbing W2/W3 `kac_rice_glints` & `continuum_shape_macro` entry points cleanly at `0` cost).
3. **Wave 2 → 3 Incremental Flip (zero shader rebinding!):** Drop in entry-point caustic coords (`SceneOpticalBuf` auto-detected via `arrayLength`), `oral_33/17` live curves, `micro_cavity_136b`, `kac_rice_glints`, and `rig_eval` (`continuum_shape_macro` + `Tier1Macro` bare-clay check `H-G3`).
4. **Mandatory Verification Commands (Run After Full File Pass — Compile Rarely!):**
   ```bash
   # 1. Zero Rust core delta & zero WGSL overrides / derivatives
   git diff --stat crates/
   rg '^\s*override\b|fwidth|dpdx|dpdy' stdlib/ scenes/head_hero_v2/

   # 2. Static hole-free & determinism/SSBO/shmem gates
   target/lab/loft wgsl-check --forbid-holes scenes/head_hero_v2/main.loft
   target/lab/loft check --offline --json scenes/head_hero_v2/main.loft
   # Assert: ok=true, all det=true, max_storage_per_stage<=6, 0 warnings

   # 3. Exclusive M4 Metal profile (1024^2, f32, det-only) & 2-run SHA-256 repeatability
   tools/gpu_lock.sh target/lab/loft profile scenes/head_hero_v2/main.loft --precision f32 --variant det-only --frames 60
   ```
