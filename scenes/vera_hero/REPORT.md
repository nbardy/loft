# Unified AAA Hero Pipeline — Post-Claude-Opus Review (All 33 Items Fixed)

**Status:** Complete & Verified (`0 LOC` in `crates/`, `0` tracked repo files modified).  
**Workflow Executed:**
1. **6-Agent Gemini Helium (High) Parallel Implementation Sprint** → built the unified 15-pass hero stack (`AAA Skin + 48k Depth-Tested Solid Hair + lane02 0.116 ms Contact + 1024² Atlas + Softbox IBL`).
2. **Ruthless Adversarial Code + Visual Review by `claude -p --model opus`** → saved verbatim in [`CLAUDE_OPUS_REVIEW.md`](file:///Users/nicholasbardy/git/loft/out/aaa_hero_unified/CLAUDE_OPUS_REVIEW.md) (33 numbered P0/P1/P2 items + NumPy verification scripts copied to [`tests/`](file:///Users/nicholasbardy/git/loft/out/aaa_hero_unified/tests/)).
3. **5-Agent Gemini Helium (High) Fix Wave** → implemented **all 33 review items**, re-baked 16-CP grooms & 3-mip `1024²` atlas, validated all 16 passes via `loft check --offline`, rendered 16 `2048×2048 → 1024×1024` linear-light SSAA stills + true unscaled 1:1 native crops, and profiled on Apple M4 Metal.

---

## 1. Visual Verification Sheets (Post-Claude-Opus Fixes)

- **Matched Before (`lane03`) vs. After (Unified AAA Hero):** [`before_vs_after_hair_and_hero.webp`](file:///Users/nicholasbardy/git/loft/out/aaa_hero_unified/before_vs_after_hair_and_hero.webp)
- **3 Groomed Heroes Studio Comparison (Fair Freckled Human / Dark-Skinned Human / Scarred Orc Warlord):** [`unified_3heroes_studio.webp`](file:///Users/nicholasbardy/git/loft/out/aaa_hero_unified/unified_3heroes_studio.webp)
- **3 Calibrated Lighting Rigs (Studio Softbox / Raking 75° Side / Overcast Daylight):** [`unified_3rigs_sheet.webp`](file:///Users/nicholasbardy/git/loft/out/aaa_hero_unified/unified_3rigs_sheet.webp)
- **True 1:1 Native 512px Crops (Zero Downscaling):** [`unified_closeup_1to1.webp`](file:///Users/nicholasbardy/git/loft/out/aaa_hero_unified/unified_closeup_1to1.webp)
- **1024×1024 4-Slice Atlas Preview (16 Channels):** [`unified_atlas_preview.webp`](file:///Users/nicholasbardy/git/loft/out/aaa_hero_unified/unified_atlas_preview.webp)

---

## 2. Quantitative Verification Against Claude Opus's Exact Gates

| Metric | Before Claude Review | After All 33 Fixes | Claude Gate / Prediction | Status |
|---|---|---|---|---|
| **Fair human crown hair sRGB** | `222 / 198 / 119` (yellow blowout) | **`90 / 62 / 42`** | Rich chestnut brown (`~128/83/56` pre-shadow) | **PASS** |
| **Dark human crown hair sRGB** | `188 / 131 / 41` (bright orange) | **`49 / 37 / 30`** | Espresso `52 / 38 / 29` (within 3 sRGB!) | **PASS** |
| **Pupil linear luminance (`p0.5`)** | `0.060` (milky blind look) | **`0.00002`** | `< 0.006` linear | **PASS** |
| **Orc topknot buried seg0 / inward** | `62%` pointing inward | **`0.00%` buried / `0.00%` inward** | `0%` buried | **PASS** |
| **Orc braid buried seg0** | `100%` (`6,500` buried `7.3 mm`) | **`0.00%` buried** (`16` CPs, `4π` twist) | `0%` buried | **PASS** |
| **Bend per segment (`p95`)** | `34°` human / `69°` orc / `134°` braids | **`15.87°` human / `18.11°` orc / `19.22°` braids** | `< 30°` scalp / `< 55°` braids | **PASS** |
| **Orc strands inside sharp scar** | Blurry 43-vert smudge | **`0` strands** (analytical per-pixel curve) | `0` strands | **PASS** |
| **Static check (`loft check`)** | 15 passes | **`16` passes, `ok: true`, `0` warnings, `det: true`, `max_storage: 8`** | Pass | **PASS** |

---

## 3. All 33 Claude Opus Review Items Implemented

- **P0 (#1–#11):**
  - `#1` Chiang 2016 / PBRT-v4 reflectance-based linear volume albedo `C` (`hair_sigma_from_reflectance`), deleted `exp(-1.65·σ)` & melanin blowout.
  - `#2` Separate `L_key` + `L_env` storage (`3` vec4f/CP), shadow side shaded as `L_key * hair_trans_rgb * face_vis + L_env * root_ao` (deleted `dual_bounce`/`cast_fill`).
  - `#3` 12-node midpoint azimuthal quadrature (`h = -1 + (k+0.5)/6`) with hoisted `M_p`.
  - `#4` Exact 400k-sample KD-tree head+ear collision pushout (`3` iterations) + scalp-gliding braid tie points (`0.00%` buried scalp/topknot/braids).
  - `#5` 16 control points / 15 smooth segments per strand (`48,000 × 16 = 768k` Groom, `2.304M` Fibers, `4.32M` hair verts) + smooth `4π` braid twist.
  - `#6` Face-only `RimLight` (`1536×1536`) gating `spec_r`, `coat_r`, `rim_glow`, rim fuzz, `back_rim`, cornea rim, and hair `S_r`; deleted `is_ala` (kills white nose frosting & red nostril).
  - `#7` Cornea reflects studio softboxes by pure `schlick` at physical panel radiance (`~11.0` key / `~9.4` fill), duplicate point speculars deleted.
  - `#8` Exact sphere-fit eye centers (`Human (3.021, 30.314, 9.823) / (-3.004, 30.304, 9.786)`, `Orc (2.995, 30.234, 9.789) / (-2.998, 30.188, 9.790)`), `r_iris = 0.356`, `0.62×` lid/caruncle thresholds (kills grey iris ring).
  - `#9` Unbiased `0.5` solid hair cut + `min(1, phys_rad_px / radius_px)` coverage scaling + `150` upper / `70` lower lashes per eye (`0.009 cm` roots).
  - `#10` Single-attenuation teeth mouth-corner falloff (`corner = exp(-0.11*x^2) * smoothstep(7.0, 11.4, z)`), kills chrome/rotten side teeth.
  - `#11` Exact linear depth decode `10.0 * (Z_NEAR + z_ndc * (Z_FAR - Z_NEAR))` in shared module (kills 4.5–21 mm SSS edge bleed).
- **P1 (#12–#26):**
  - `#12`, `#13` Rebalanced 48k budgets (`Human: 26k scalp / 16.86k beard / 2.3k stache / 2.4k brows / 440 lashes`; `Orc: 9k topknot / 6.5k braids / 27.06k beard / 1.4k stache / 3.6k brows / 440 lashes`) and physical root widths (`0.0205 / 0.022 / 0.026 cm`).
  - `#14` Height-above-scalp root AO in cm (kills black hairline stubs).
  - `#15` `0%` grey wire strands on humans, `4%` neutral `(.30, .29, .28)` on Orc.
  - `#16` Behind-ear hairline (`9.5 * smooth(-1.0, 2.5, z)`) mirrored in groom & atlas + KD-tree ear pushout.
  - `#17` Per-pixel analytical Orc battle scar (`scene::orc_scar_eval`) mirrored verbatim in Python follicle suppression.
  - `#18` Single-counted skin specular via softbox panels (key × `vis`, fill unoccluded) + GGX only for shadowed rim.
  - `#19` Cool blue-grey jaw stubble blend toward `(.16, .17, .18)` (kills orange chin).
  - `#20` Halved ear backlight gain + cartilage/vein thickness modulation + `vis_hair * rim_vis`.
  - `#21` Tongue smoothly blended toward exact `SE(3)` jaw transform from root to tip in `gnm_unified_rig.wgsl`.
  - `#22` Group 5 eyelashes excluded from `HairLight` shadow map.
  - `#23` `2048×2048 → 1024×1024` exact linear-light 2×2 supersampled stills.
  - `#24` Chromatic RGB hair shadow transmission `exp(-92 * dz * (1 - sqrt(C)))`.
  - `#25` Hardcoded temple-patch literal deleted; real independent 400k KD-tree burial/bend gates; true unscaled 512px 1:1 crops; matched Before/After cameras.
  - `#26` Re-profiled on Apple M4 Metal (`profile_gpu_v2.json`; note `--zero-contention` was paused on this shared host so `--gpu-burst` recorded `contended: true` honestly).
- **P2 (#27–#33):**
  - `#27` Shared [`gnm_shared_scene.wgsl`](file:///Users/nicholasbardy/git/loft/out/aaa_hero_unified/gnm_shared_scene.wgsl).
  - `#28` Single-source-of-truth `Lens_*.bin` exclusively in `bake_unified_tables.py`.
  - `#29` Hue-preserving Khronos PBR Neutral filmic tonemap + calibrated exposure `1.02–1.06`.
  - `#30` 3-MRT (`Plate` irradiance + `SpecPlate` + `AlbedoPlate`) + per-pixel Interleaved Gradient Noise rotated 24-tap Burley SSS spiral blurring irradiance only (freckles/pores stay razor-sharp).
  - `#31` 3-level mipmapped `FaceAtlas_1024.bin` (`1024² + 512² + 256²` = `5,505,024` vec4f = `84.0 MiB`) with trilinear LOD sampling.
  - `#32` Accurate Chiang 2016 / PBRT-v4 hair BSDF labels.
  - `#33` Log-normal randomized eyelash clump widths and natural angle jitter.

---

## 4. Apple M4 Metal GPU Profile (`profile_gpu_v2.json`)

- **Adapter:** `Apple M4 (Metal)` (`precision: half`, `1024×1024`, `60` frames after `15` warmup, `contended: true` — `--zero-contention` exclusive mode was paused on this shared host).
- **Frame time (`16` passes, `4.32M` 16-CP hair ribbon verts × 3 hair passes):** `min = 30.35 ms`, `p50 ≈ 37.5 ms` (`~27–33 FPS`).
- **Key Pass Breakdown (early steady frames):**
  - Full live deformation + `lane02` contact + normals (`5` passes): **`~0.48 ms`**
  - `rim_shadow` (`1536²`): **`~0.09 ms`**
  - `comb` (`768k` CPs × 12-node hoisted Chiang BSDF + `RimLight`): **`~3.2 ms`**
  - `actor` (3-mip `1024²` atlas + 3-MRT + softbox IBL + 3 shadow maps): **`~4.8 ms`**
  - `expose` (rotated irradiance-only 24-tap Burley SSS + PBR Neutral): **`~0.75 ms`**
  - Hair rasterization (`4.32M` verts across `hair_shadow` `~4.9 ms`, `hair_solid` `~12.1 ms`, `hair_fringe` `~8.1 ms`): **`~25.1 ms`** (next obvious perf win when needed: keep 16 CPs for long scalp/braids and use 4–6 CPs for short beard/brows/lashes to cut hair raster ~2.5×!).
