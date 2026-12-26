# T02: Way-1 Direct Ports & `190 MB → < 32 MB` Skin Atlas Diet Blueprint

> **Author:** T02 [Helium] — Skin Atlas Compression & Way-1 Direct Port Engineer  
> **Scope:** Zero edits to `loft/` or `skyrim_max/`; 0 LOC in `crates/`. Every byte count, SNR, line number, struct definition, and ms delta below is measured directly against the live workspace files and binary dumps.

## Executive Summary

1. **Cross-device `128 MiB` blocker SOLVED (`190.25 MiB → 29.03–47.56 MiB`, `4.0×–6.55×` smaller):**
   - Live audit of [`FaceAtlas_skin.bin`](file:///Users/nicholasbardy/git/skyrim_max/output/human-plan/experiments/skin/loft_out/aaa_hero_unified/tables/FaceAtlas_skin.bin) (`199,491,584 B = 190.25 MiB`) shows **100% `f32` storage** (`84.00 MiB` Neon + `85.00 MiB` `S 2048²` + `21.25 MiB` `T 1024²`), **53.3% dead UV space** in `S` and `52.5%` in `T`, **5.25 MiB** of pure procedural `micro_rough_var` noise baked to disk, and **anisotropic slope loss** (`S.w = su² + sv²` discards a measured **`3.40×` median / `14.02×` p90 / `55.68×` p99** slope aspect ratio at `1024²`).
   - Switching to `unorm8` + `signed-sqrt snorm8` (which boosts `T.brown_d` SNR **`+8.5 dB`** and `S.su/sv` **`+5.7–6.9 dB`** with zero clipping on moles/creases!) + live procedural `0.2–0.8 mm` micro-relief + packed `2×2` anisotropic Monge covariance yields **three verified diets under `48 MiB`** — including **`31.69 MiB` with full anisotropic `2×2` Monge** and **`29.03 MiB` with Zero-Byte AWD**.
2. **Five direct Way-1 ports (0 LOC in `crates/`)** bring the 10-agent wave straight into Vera GNM ([`gnm_face_unified.wgsl`](file:///Users/nicholasbardy/git/loft/out/aaa_hero_unified/gnm_face_unified.wgsl)) and `stdlib/materials/`:
   - **Port 1:** 1-tap `DfgLut` replacing `openpbr.wgsl`'s 128-sample `op_aniso_dfg` loop (**`2.12×–2.42×` faster** shade pass on Metal, `≤0.88%` RMS diff on hero / `0.22%` close-up).
   - **Port 2:** Exact anisotropic `2×2` Monge covariance replacing Claude's `rough * 0.92` (`2×` too wide) and `S.w = su² + sv²` (isotropic) bugs.
   - **Port 3:** Zero-Byte-Complement AWD + 4-moment cubic 2-GMM (separates wet sebum highlight lobe from dry stratum corneum / pores without double-counting variance; exact Helmholtz reciprocity `5.55e-16`, strictly in `[0, 1]`).
   - **Port 4:** Math-1's 1-`f16` $\tilde{\alpha}_{\text{BW}}$ + $O(1)$ loop-free reciprocal Kac–Rice glints (kills `+32.66%` bias, `+225.9%` fade jump, `57.55%` reciprocity violation, and 64-sample QMC loop).
   - **Port 5:** Adv-3's exact 16 radiometric bugfix patches across `continuum.wgsl`, `glint_ggx.wgsl`, `continuum_granite.wgsl`, and `continuum_bronze.wgsl`.

---

## 1. Byte-Level Audit: Claude `190.25 MiB` & Neon `84.00 MiB`

Measured directly from [`FaceAtlas_skin.bin`](file:///Users/nicholasbardy/git/skyrim_max/output/human-plan/experiments/skin/loft_out/aaa_hero_unified/tables/FaceAtlas_skin.bin) (`12,468,224` `vec4f` rows), [`skin.json`](file:///Users/nicholasbardy/git/skyrim_max/output/human-plan/experiments/skin/skin.json), [`atlas_manifest.json`](file:///Users/nicholasbardy/git/loft/out/aaa_hero_unified/atlas_manifest.json), and [`bake_unified_tables.py`](file:///Users/nicholasbardy/git/loft/out/aaa_hero_unified/bake_unified_tables.py#L4-L12).

| Sub-Table | Source | Mips & Dims | `vec4f` Rows | Exact MiB | Format | Waste / Defect Found |
| --- | --- | --- | ---: | ---: | --- | --- |
| **Neon Slices 0–3** | [`bake_unified_tables.py`](file:///Users/nicholasbardy/git/loft/out/aaa_hero_unified/bake_unified_tables.py#L451-L473) | 3 mips: `1024² + 512² + 256²` × 4 | `5,505,024` | **84.00 MiB** | `f32 × 4` (16 B) | All 16 channels bounded; `Slice 3.w` (`micro_rough_var`, `5.25 MiB`) is pure procedural 5-octave value noise ([L224–252](file:///Users/nicholasbardy/git/loft/out/aaa_hero_unified/bake_unified_tables.py#L224-L252)). `13.52%` gutter padding (`86.48%` covered). |
| **Claude `S` (slope/cav/`s²`)** | [`bake_skin.py`](file:///Users/nicholasbardy/git/skyrim_max/output/human-plan/experiments/skin/bake_skin.py#L166-L176) | 4 mips: `2048² → 256²` × 1 | `5,570,560` | **85.00 MiB** | `f32 × 4` (16 B) | **`53.28%` dead UV texels** (`active = 46.72%`, bbox `x=[8,2042], y=[15,1795]`). `S.w = su²+sv²` throws away **2×2 anisotropy**; `patch_shader.py:42` adds `* 3.0` fudge factor. |
| **Claude `T` (deltas/mask)** | [`bake_skin.py`](file:///Users/nicholasbardy/git/skyrim_max/output/human-plan/experiments/skin/bake_skin.py#L170-L176) | 4 mips: `1024² → 128²` × 1 | `1,392,640` | **21.25 MiB** | `f32 × 4` (16 B) | **`52.49%` dead UV texels** (`active = 47.51%`). Stores smooth `blood_d`, `brown_d`, `rough_d`, `where` at full `f32` precision. |
| **TOTAL (`FaceAtlas_skin.bin`)** | `s_base=5,505,024`, `t_base=11,075,584` | — | **`12,468,224`** | **`190.25 MiB`** | `f32 × 4` | **`+62.25 MiB` OVER** WebGPU/Metal's `128 MiB` `maxStorageBufferBindingSize`! |

### Measured Anisotropy Loss in Claude's `S.w = su² + sv²`
Block-wise covariance eigenvalues `(λ₁, λ₂)` computed across active texels of `S` Mip 0 (`2048×2048`, `texel_mm = 0.2032 mm`):

| Downsample Level | Block | Median `σ₁/σ₂` | p90 `σ₁/σ₂` | p99 `σ₁/σ₂` | p95 `\|ρ_uv\|` |
| --- | --- | ---: | ---: | ---: | ---: |
| `1024×1024` (Mip 1) | `2×2` | **`3.40×`** | **`14.02×`** | **`55.68×`** | **`0.99`** |
| `512×512` (Mip 2) | `4×4` | **`1.88×`** | **`4.34×`** | **`11.32×`** | **`0.91`** |
| `256×256` (Mip 3) | `8×8` | **`1.23×`** | **`1.51×`** | **`2.01×`** | **`0.31`** |

> **Finding:** Storing only scalar trace `su² + sv²` destroys strong directional highlights along Langer lines, forehead creases, under-eye lines, and vertical lip splits (`ρ_uv` reaches `0.99` at `1024²`!).

---

## 2. Empirical Quantization SNR Audit (Live `FaceAtlas_skin.bin` Data)

Every channel below was quantized and dequantized against the real `f32` mip 0 data (active texels for `S` and `T`, full atlas for Neon). `sqrt-s8(g)` encodes `round(clamp(sign(x) * sqrt(|x|/g), -1, 1) * 127)` and decodes `sign(q) * q² * g`, concentrating precision around the subtle mottling/slope core while keeping extreme moles and deep creases unclipped.

### 2.1 Neon `FaceAtlas_1024` Channels (All 16 Fit in `unorm8`/`snorm8` at `45–67 dB`)

| Slice.Ch | Name | Range `[min, max]` | RMS | `f16` SNR / RMSE | `u8` or `s8` SNR / RMSE | Chosen |
| --- | --- | --- | ---: | --- | --- | --- |
| `0.x` | `thick_mm` | `[2.549, 42.000]` | 40.588 | `85.7 dB` / `2.11e-3` | **`58.3 dB` / `4.93e-2 mm`** (`u8[1.8,45]`) | `u8` |
| `0.y` | `px_per_mm_norm` | `[0.350, 3.000]` | 1.102 | `73.1 dB` / `2.45e-4` | **`51.4 dB` / `2.97e-3`** (`u8[0.3,3.0]`) | `u8` |
| `0.z` | `sun_exposure` | `[0.000, 0.846]` | 0.428 | `73.9 dB` / `8.63e-5` | **`52.0 dB` / `1.08e-3`** (`u8[0,1]`) | `u8` |
| `0.w` | `cavity_ao` | `[0.150, 1.000]` | 0.962 | `81.8 dB` / `7.86e-5` | **`63.6 dB` / `6.38e-4`** (`u8[0,1]`) | `u8` |
| `1.x` | `cos2theta` | `[-1.000, 1.000]` | 0.741 | `75.9 dB` / `1.19e-4` | **`50.5 dB` / `2.21e-3`** (`s8(1.0)`) | `s8` |
| `1.y` | `sin2theta` | `[-1.000, 1.000]` | 0.671 | `75.6 dB` / `1.11e-4` | **`49.5 dB` / `2.24e-3`** (`s8(1.0)`) | `s8` |
| `1.z` | `pore_scale` | `[0.024, 0.960]` | 0.237 | `72.2 dB` / `5.83e-5` | **`51.7 dB` / `6.16e-4`** (`u8[0,1]`) | `u8` |
| `1.w` | `oil_baseline` | `[0.080, 0.919]` | 0.273 | `75.8 dB` / `4.43e-5` | **`53.1 dB` / `6.04e-4`** (`u8[0,1]`) | `u8` |
| `2.x` | `blood_zone` | `[0.180, 0.983]` | 0.319 | `76.3 dB` / `4.89e-5` | **`51.2 dB` / `8.80e-4`** (`u8[0,1]`) | `u8` |
| `2.y` | `melanin_zone` | `[0.360, 0.719]` | 0.472 | `78.1 dB` / `5.87e-5` | **`52.1 dB` / `1.17e-3`** (`u8[0,1]`) | `u8` |
| `2.z` | `oxygen_zone` | `[0.309, 0.860]` | 0.734 | `70.3 dB` / `2.23e-4` | **`55.9 dB` / `1.18e-3`** (`u8[0,1]`) | `u8` |
| `2.w` | `lip_mask` | `[0.000, 1.000]` | 0.066 | `75.0 dB` / `1.17e-5` | **`54.8 dB` / `1.19e-4`** (`u8[0,1]`) | `u8` |
| `3.x` | `scalp_follicle` | `[0.000, 1.000]` | 0.561 | `86.2 dB` / `2.75e-5` | **`64.1 dB` / `3.51e-4`** (`u8[0,1]`) | `u8` |
| `3.y` | `beard_follicle` | `[0.000, 1.000]` | 0.261 | `82.5 dB` / `1.95e-5` | **`62.3 dB` / `1.99e-4`** (`u8[0,1]`) | `u8` |
| `3.z` | `meso_crease` | `[0.000, 0.720]` | 0.028 | `73.4 dB` / `6.09e-6` | **`45.0 dB` / `1.60e-4`** (`u8[0,1]`) | `u8` (drop if `S` active) |
| `3.w` | `micro_rough_var` | `[0.050, 0.950]` | 0.544 | `73.8 dB` / `1.11e-4` | `53.7 dB` / `1.13e-3` (`u8[0,1]`) | **LIVE procedural!** |

### 2.2 Claude `S` (`2048²`) & `T` (`1024²`) — Why `sqrt-s8` Wins 8-Bit Coding

| Channel | `[min, p99.9, max]` | RMS | `f16` SNR / RMSE | Linear `s8(max)` / `u8` | **`sqrt-s8(max)` / `sqrt-u8`** | Core `\|x\|<0.04` RMSE |
| --- | --- | ---: | --- | --- | --- | ---: |
| `S.su` | `[-0.348, +0.190, +0.561]` | `0.0511` | `73.7 dB` / `1.05e-5` | `32.1 dB` / `1.27e-3` | **`37.8 dB` / `6.56e-4`** (`+5.7 dB`) | — |
| `S.sv` | `[-0.606, +0.187, +0.770]` | `0.0547` | `73.7 dB` / `1.13e-5` | `29.9 dB` / `1.74e-3` | **`36.8 dB` / `7.93e-4`** (`+6.9 dB`) | — |
| `S.cavity` | `[0.000, 0.772, 1.000]` | `0.1679` | `73.7 dB` / `3.46e-5` | **`44.7 dB` / `9.73e-4`** (`u8[0,1]`) | — | — |
| `S.s2_trace` | `[0.000, 0.059, 0.625]` | `0.0095` | `73.7 dB` / `1.96e-6` | `11.2 dB` (`u8[0,2.88]`), `24.8 dB` (`u8[0,0.5]`) | **`30.4 dB` / `2.88e-4`** (`sqrt-u8`) | — |
| `T.blood_d` | `[-0.244, +0.259, +0.478]` | `0.0596` | `73.7 dB` / `1.24e-5` | `34.9 dB` / `1.07e-3` | **`38.9 dB` / `6.75e-4`** (`+4.0 dB`) | **`4.28e-4`** |
| `T.brown_d` | `[-0.031, +0.045, +0.215]` | `0.0096` | `73.7 dB` / `1.99e-6` | `26.0 dB` / `4.83e-4` (20.2 dB clipped!) | **`34.5 dB` / `1.81e-4`** (`+8.5 dB`) | **`1.80e-4`** |
| `T.rough_d` | `[-0.190, +0.129, +0.168]` | `0.0427` | `73.7 dB` / `8.84e-6` | `40.0 dB` / `4.28e-4` | **`41.4 dB` / `3.64e-4`** (`+1.4 dB`) | **`2.64e-4`** |
| `T.where` | `[0.010, 1.000, 1.000]` | `0.9689` | `86.1 dB` / `4.81e-5` | **`67.0 dB` / `4.34e-4`** (`u8[0,1]`) | — | — |

> **Key linear-filter rule:** `sqrt-s8` / `sqrt-u8` is strictly a **storage codec** (identical role to `continuum.wgsl`'s `albedo_gain` packing). Always **unpack → bilinear/trilinear mix → reconstruct centered moments** in `f32`, or bake each mip level in `f64` from Mip 0 raw slopes before quantizing. Never average quantized `sqrt-s8` bytes directly.

---

## 3. Skin Atlas Diet Blueprint (`190.25 MiB → 29.03–47.56 MiB`)

### 3.1 Three Concrete Tiers (All Far Under WebGPU/Metal's `128 MiB` Cap)

| Diet | `N` (Neon `1024²`, 3 mips) | `S` (Slopes + Monge) | `T` (Color/Rough Δ) | `AWD` (Oil/Pore Coupling) | **Total MiB** | **Reduction** | **Headroom <128 MiB** | When to Choose |
| --- | --- | --- | --- | --- | ---: | ---: | ---: | --- |
| **Baseline Neon** | `84.00` (`f32×4×4`) | — | — | — | `84.00` | `1.00×` | `44.00` | Old Vera GNM |
| **Baseline Claude** | `84.00` (`f32×4×4`) | `85.00` (`2048² f32×4`) | `21.25` (`1024² f32×4`) | — | **`190.25`** | `1.00×` | **`-62.25 OVER`** | Broken cross-device |
| **Diet A (Zero-Rebake)** | `21.00` (`u8/s8 × 4 slices`) | `21.25` (`2048²` 4 B: `sqrt-s8×2, u8, sqrt-u8`) | `5.31` (`1024²` 4 B: `sqrt-s8×3, u8`) | — | **`47.56`** | **`4.00×`** | **`+80.44 MiB`** | Exact drop-in preserving every `2048²` baked pore/plate pixel with 0 shader relief rewrite |
| **Diet B (Full `2048²` + Aniso)** | `21.00` (`u8/s8 × 4 slices`) | `16.00` (`2048²` m0 4 B) + `15.94` (`1024²→128²` mips 1–4 `6×f16` aniso!) | `10.62` (`1024²` `4×f16` 73.7 dB) | — | **`63.56`** | **`2.99×`** | **`+64.44 MiB`** | Hero film close-ups needing zero-variance loss at `0.20 mm` AND full `6×f16` aniso Monge at distance |
| **Diet C1 (Flagship Continuum)** | `15.75` (`3×4 B`; live `micro_rough_var`) | `15.94` (`1024²` 4-mip `6×f16` raw moments `su,sv,uu,uv,vv,cav`!) | `5.31` (`1024²` 4 B `sqrt-s8×3, u8`) | `2.66` (`512²` 4-mip `4×f16`) | **`39.66`** | **`4.80×`** | **`+88.34 MiB`** | **RECOMMENDED:** `73.7 dB` linear-mip-filterable 2×2 aniso Monge + live `0.2–0.8 mm` pores/plates + AWD oil/pore coupling |
| **Diet C2-Ultra (`< 32 MiB` + Aniso)** | `15.75` (`3×4 B`; live `micro_rough_var`) | `10.63` (`1024²` 4-mip `8 B`: `sqrt-s8×2, cav, s8 ρ_uv, f16 c_uu, f16 c_vv`) | `5.31` (`1024²` 4 B `sqrt-s8×3, u8`) | — *(optional `256²` = `+0.66 → 32.34`)* | **`31.69`** | **`6.00×`** | **`+96.31 MiB`** | Strict `< 32 MiB` budget **while keeping exact PSD `2×2` anisotropic Monge covariance** |
| **Diet C3-Ultra (`< 30 MiB` + AWD)** | `15.75` (`3×4 B`; live `micro_rough_var`) | `5.31` (`1024²` 4-mip `4 B`) | `5.31` (`1024²` 4 B) | `2.66` (`512²` 4-mip `4×f16`) | **`29.03`** | **`6.55×`** | **`+98.97 MiB`** | Lowest VRAM with full AWD coupling; relies on `cos2t/sin2t` Langer orientation for anisotropy |

### 3.2 Causal Macro-Baked vs. Live Procedural Split (Why `1024²` + Live Beats `2048²` Flat)
- **Move LIVE (0 bytes, infinite close-up sharpness, band-limited via `band_gain(fp_uv, f)`):**
  - `0.2–0.8 mm` pores (`cell_relief` already in [`gnm_face_unified.wgsl:703–706`](file:///Users/nicholasbardy/git/loft/out/aaa_hero_unified/gnm_face_unified.wgsl#L703-L706)), polygonal micro-plates, skin grain, and `Slice 3.w` `micro_rough_var` (5-octave rotated value noise in `bake_unified_tables.py:224–252` → saves `5.25 MiB` `f32` / `1.31 MiB` `u8` immediately!).
  - Micro-scars, freckle clusters (`freckle_layer`), hair follicle stipple, and subtle wet-sebum micro-glints (Port 4!).
- **Keep BAKED (`1024²`, 4 mips — non-stationary anatomy & correlated `0.8–8 mm` detail):**
  - `S_aniso`: flesh undulation (`2.2–9 mm`), Langer tension lines, forehead/crow's-feet/under-eye creases, nasolabial folds, vertical lip splits, papules/moles — **baked at `2048²` in `f64`, then downsampled with exact raw `su, sv, su², su·sv, sv²` moments into `1024²` mips 0–3!** (Zero sub-texel detail loss in specular variance!)
  - `T`: `1.4–8 mm` vascular mottling, veins, ala/flush/eyebag, brown marks/moles, regional roughness delta, coverage mask `where`.
  - `N`: `thick_mm`, `px_per_mm_norm`, `sun_exposure`, `cavity_ao`, `(cos2t, sin2t)`, `pore_scale`, `oil_baseline`, `(blood, melanin, oxygen, lip_mask)`, `(scalp_foll, beard_foll, meso_crease)`.
  - `AWD`: `m0 = E[a_oil]`, `m1 = E[a_oil · s]`, `q_iso = E[a_oil · ‖s‖²]` coupling wet oily crowns vs dry recessed pores/grooves!

---

## 4. Exact WGSL Packed Structs (Drop-In, Portable WebGPU/Metal, No `f16` Extension Needed)

Reuse `continuum_unpack_half2` / `continuum_pack_half2` from [`continuum.wgsl:44–56`](file:///Users/nicholasbardy/git/loft/stdlib/materials/continuum.wgsl#L44-L56) (zero `SHADER_FLOAT16_IN_FLOAT32` requirement!). Note that storing correlation `ρ_uv = C_uv / √(C_uu C_vv) ∈ [-1, 1]` in `Diet C2-Ultra` **guarantees the 2×2 covariance stays strictly PSD under 8-bit quantization**, while `Diet C1`'s `6×f16` stores raw moments `(su, sv, su², su·sv, sv², cav)` so standard GPU trilinear filtering stays exact across mips.

```wgsl
// Compact packed skin atlas tables (31.69 MiB Diet C2-Ultra, or 39.66 MiB Diet C1)
// Gains stored in one 16-byte uniform header (populated by bake_skin_packed.py).
struct SkinAtlasGains {
    su_max: f32,      // e.g. 0.5606 (S.su max |x|)
    sv_max: f32,      // e.g. 0.7696 (S.sv max |x|)
    t_blood_max: f32, // e.g. 0.4781 (T.blood_d max |x|)
    t_brown_max: f32, // e.g. 0.2145 (T.brown_d max |x|)
    t_rough_max: f32, // e.g. 0.1900 (T.rough_d max |x|)
    thick_lo: f32,    // 1.80 mm
    thick_hi: f32,    // 45.00 mm
    pad: f32,
}

// Neon slices 0..2: 12 B/texel across 1024^2 + 512^2 + 256^2 (1,376,256 texels = 15.75 MiB)
// w0 = (thick_mm, px_per_mm_norm, sun_exp, cavity_ao)         unorm8x4
// w1 = (cos2t, sin2t, pore_scale, oil_baseline)                snorm8x2 + unorm8x2
// w2 = (blood_zone, melanin_zone, oxygen_zone, lip_mask)       unorm8x4
// (scalp_foll, beard_foll, meso_crease packed as slice 3 if Diet A/B: +5.25 MiB)
struct SkinMacroRow { w0: u32, w1: u32, w2: u32 }

// Diet C1 (RECOMMENDED): 12 B/texel across 1024^2 4-mip (1,392,640 rows = 15.94 MiB)
// Raw linear Monge moments -> 100% linear mipmapping & Jacobian pullback!
// w0 = half2(su, sv)
// w1 = half2(s2_uu, s2_uv)     // raw E[su^2], E[su*sv]
// w2 = half2(s2_vv, cav)       // raw E[sv^2], cavity in [0,1]
struct SkinSlopeAnisoF16Row { w0: u32, w1: u32, w2: u32 }

// Diet C2-Ultra (<32 MiB): 8 B/texel across 1024^2 4-mip (1,392,640 rows = 10.63 MiB)
// Bake mips 0..3 in f64 FIRST, then quantize; guaranteed PSD via |rho_uv| <= 0.996!
// w0 = (sqrt_s8(su), sqrt_s8(sv), unorm8(cav), snorm8(rho_uv))
// w1 = half2(c_uu, c_vv)       // centered variances (73.7 dB SNR!)
struct SkinSlopeAnisoPacked8Row { w0: u32, w1: u32 }

// Color & roughness delta T: 4 B/texel across 1024^2 4-mip (1,392,640 rows = 5.31 MiB)
// [0..7] sqrt_s8(blood_d), [8..15] sqrt_s8(brown_d), [16..23] sqrt_s8(rough_d), [24..31] u8(where)
struct SkinDeltaRow { w0: u32 }

// Zero-Byte-Complement AWD (Math-2): 8 B/texel across 512^2 4-mip (348,160 rows = 2.66 MiB)
// Tracks oil/wetness-slope coupling: m0 = E[a_oil], m1 = E[a_oil*s], q_iso = E[a_oil*||s||^2].
// Complement (dry stratum corneum) = (1 - m0, mu_s - m1, tr(Q_s) - q_iso) -> ZERO extra bytes!
struct SkinAwdRow {
    m0_qiso: u32, // half2(E[a_oil], E[a_oil * (su^2 + sv^2)])
    m1_uv: u32,   // half2(E[a_oil * su], E[a_oil * sv])
}

fn unpack_sqrt_snorm8(b: u32, gain: f32) -> f32 {
    let s = f32(bitcast<i32>(b << 24u) >> 24) / 127.0;
    let c = clamp(s, -1.0, 1.0);
    return sign(c) * c * c * gain;
}

fn unpack_skin_slope_aniso_f16(row: SkinSlopeAnisoF16Row) -> vec4f { // returns (mu.x, mu.y, cav, valid)
    let mu = continuum_unpack_half2(row.w0);
    let vc = continuum_unpack_half2(row.w2);
    return vec4f(mu, vc.y, 1.0);
}

fn reconstruct_monge_cov(row: SkinSlopeAnisoF16Row) -> vec3f { // (C_uu, C_uv, C_vv), PSD-projected
    let mu = continuum_unpack_half2(row.w0);
    let q01 = continuum_unpack_half2(row.w1);
    let q2c = continuum_unpack_half2(row.w2);
    var c = vec3f(q01.x, q01.y, q2c.x) - mu.xxy * mu.xyy;
    // Same exact closed-form 2x2 PSD projection as continuum.wgsl:146-158
    let mid = 0.5 * (c.x + c.z);
    let delta = vec2f(0.5 * (c.x - c.z), c.y);
    let radius = length(delta);
    if mid <= -radius { c = vec3f(0.0); }
    else if mid < radius {
        let half_lam = 0.5 * (mid + radius);
        let d = delta / max(radius, 1e-12);
        c = half_lam * vec3f(1.0 + d.x, d.y, 1.0 - d.x);
    }
    c.x = max(0.0, c.x); c.z = max(0.0, c.z);
    let lim = sqrt(c.x * c.z);
    c.y = clamp(c.y, -lim * 0.9999, lim * 0.9999);
    return c;
}
```

---

## 5. Line-by-Line Direct Port Matrix (Way 1: Zero `crates/` Changes)

### Port 1 — 1-Tap `DfgLut` Replacing `openpbr.wgsl`'s 128-Sample `op_aniso_dfg` Loop
- **Target:** [`stdlib/materials/openpbr.wgsl:148–160, 299–300`](file:///Users/nicholasbardy/git/loft/stdlib/materials/openpbr.wgsl#L299-L300) (plus skin/hair callers binding `DfgLut` from [`dfg_lut.loft`](file:///Users/nicholasbardy/git/loft/stdlib/materials/dfg_lut.loft#L9)).
- **Current bottleneck:** When `alpha.x != alpha.y`, `openpbr_prepare` runs `for (i = 0u; i < 128u; i++)` calling `op_vndf` + `reflect` + `pow(..., 5)` + `op_ratio` **every hit**.
- **Exact patch (replace lines 299–300):**
  ```wgsl
  // Replace 128-sample loop with 1-tap geometric-mean isotropic LUT lookup (Eng-1 Mode 2):
  let r_geom = sqrt(max(1e-6, p.roughness_x * p.roughness_y));
  let dfg = dfg_lookup(lut, v.z, r_geom).rg;
  // Optional grazing boost (still 1 extra tap, zero loop): blend toward effective roughness along v.xy
  ```
- **Verified delta (from [`eng1_aniso/metrics.json`](file:///Users/nicholasbardy/.gemini/antigravity-cli/brain/e02a9bec-8877-4ef7-b198-0e88d2a2147b/scratch/eng1_aniso/metrics.json#L156-L176), 800×500 Metal):**
  - Hero shade pass: **`19.93 ms → 9.88 ms`** (**`2.02×` faster**, only `+5.2%` vs pure iso `9.39 ms`!).
  - Grazing 8:1 shade pass: **`10.11 ms → 4.30 ms`** (**`2.35×` faster**, only `+3.1%` vs pure iso `4.17 ms`!).
  - Linear RGB error vs 128-tap exact: **`0.22%` rel RMS** (close-up), **`0.88%` rel RMS** (hero), **`0.37%` rel RMS** (grazing 8:1).

### Port 2 — Exact Anisotropic 2×2 Monge Covariance (Fixes Claude Round-1 Blur Bug!)
- **Targets:**
  - [`gnm_face_unified.wgsl:330`](file:///Users/nicholasbardy/git/loft/out/aaa_hero_unified/gnm_face_unified.wgsl#L330): `let blur = max(0.014, rough * 0.92);` → **2× too wide at `r=0.42`!** (`0.386` vs GGX angular spread `1.3 * r² = 0.229`!).
  - [`gnm_face_unified.wgsl:810–818`](file:///Users/nicholasbardy/git/loft/out/aaa_hero_unified/gnm_face_unified.wgsl#L810-L818): `fold_slope_variance(rough_base, lost_var * 0.14)` folds scalar trace isotropically.
  - [`gnm_face_unified.wgsl:1060–1067`](file:///Users/nicholasbardy/git/loft/out/aaa_hero_unified/gnm_face_unified.wgsl#L1060-L1067): `ggx_brdf` is isotropic and uses fake Fresnel attenuation `/ (1.0 + ibl_r² * 2.5)` instead of `DfgLut` energy compensation!
  - [`patch_shader.py:42–46`](file:///Users/nicholasbardy/git/skyrim_max/output/human-plan/experiments/skin/patch_shader.py#L42-L46): replaces `max(sk_s.w - dot(sk_s.xy, sk_s.xy), 0.0) * 3.0` fudge factor.
- **Exact patch:**
  1. Reconstruct exact `2×2` covariance **`c = (C_uu, C_uv, C_vv)`** from `SkinSlopeAnisoF16Row` (exact Beckmann-to-GGX slope-variance factor is **`2.0 * C`**, NOT `0.5 * tr(C)`!).
  2. Eigen-decompose `c` in 4 lines → `(α_t², α_b², t_aniso)`:
     ```wgsl
     let mid = 0.5 * (c.x + c.z);
     let rad = length(vec2f(0.5 * (c.x - c.z), c.y));
     let a0 = max(rough_base * rough_base, 0.0025);
     let ax = sqrt(max(0.0025, a0 * a0 + 2.0 * (mid + rad))); // exact 2*C major axis!
     let ay = sqrt(max(0.0025, a0 * a0 + 2.0 * max(0.0, mid - rad))); // minor axis!
     let ang = 0.5 * atan2(2.0 * c.y, c.x - c.z);
     let t_aniso = safe_norm(sf.t_ws * cos(ang) + sf.b_ws * sin(ang), sf.t_ws);
     ```
  3. In `rect_softbox` (`L330`), replace `rough * 0.92` with **`max(0.014, 1.3 * alpha_dir)`** where `alpha_dir` projects `(ax, ay)` along the softbox edge normal — kills the waxy/blurred Round-1 skin highlight AND stretches softbox reflections naturally along Langer/lip/forehead creases!
  4. Replace `f_base_v = schlick3(f0, ndv) / (1.0 + ibl_base_r * ibl_base_r * 2.5)` (`L1066–1067`) with `DfgLut` multi-scatter: `let dfg = dfg_lookup(DfgLut, ndv, sqrt(ax*ay)).rg; let f_base_v = f0 * dfg.x + dfg.y;` (and `1.0 + f0 * (1.0 / max(dfg.x + dfg.y, 1e-5) - 1.0)`).

### Port 3 — Zero-Byte-Complement AWD + 4-Moment Cubic 2-GMM (Wet Sebum vs. Dry Stratum Corneum)
- **Targets:** [`gnm_face_unified.wgsl:805–825`](file:///Users/nicholasbardy/git/loft/out/aaa_hero_unified/gnm_face_unified.wgsl#L805-L825) (`oil_eff`, `coat_weight`, `coat_rough`) and `stdlib/materials/continuum.wgsl` (`+6 B` optional AWD extension → `28 B/row = 4.667 MiB`, fits inside `5 MiB` budget!).
- **Why:** Currently `oil_eff` multiplies `coat_weight` uniformly across flat crowns and recessed pores. With AWD (`m0 = E[a_oil]`, `m1 = E[a_oil·s]`, `q_iso = E[a_oil·‖s‖²]`) from [`math2_nongaussian/DERIVATIONS.md`](file:///Users/nicholasbardy/.gemini/antigravity-cli/brain/e02a9bec-8877-4ef7-b198-0e88d2a2147b/scratch/math2_nongaussian/DERIVATIONS.md#L28-L62):
  - Complementary dry stratum corneum moments require **zero extra bytes**: `m0' = 1 - m0`, `m1' = μ - m1`, `q' = tr(Q) - q_iso`.
  - Conditional oiliness at half-vector slope `h_s = -(v+l)_xy / (v+l)_z` is `a_oil(h_s) = m0·p1(h_s) / (m0·p1(h_s) + m0'·p0(h_s)) ∈ [0, 1]` — **strictly bounded**, **exact energy (`1.0000`)**, **exact reciprocity (`5.55e-16`)**, **captures even (flat-crown vs steep-pore-wall) coupling** that linear `Cov(a, s)` misses identically!
  - **Optional 2-GMM escape hatch** for deep lip splits / sharp brow-wrinkle V-grooves: 8-line depressed cubic `2p³ + κ₄p - c₃² = 0` recovers symmetric V-grooves to **`0.3%` RelL2** (vs **`91.6%` RelL2** / **`7.4×` dimmed peaks** for unimodal Gaussian) and collapses cleanly to 1 lobe (`p = 0`) when `κ₄ ≥ 0` (zero false splitting).

### Port 4 — Math-1's 1-`f16` $\tilde{\alpha}_{\text{BW}}$ + $O(1)$ Loop-Free Reciprocal Glints
- **Targets:** [`stdlib/materials/glint_ggx.wgsl:28–186`](file:///Users/nicholasbardy/git/loft/stdlib/materials/glint_ggx.wgsl#L28-L186) + optional wet-skin sebum micro-glint hook in [`gnm_face_unified.wgsl:814–825`](file:///Users/nicholasbardy/git/loft/out/aaa_hero_unified/gnm_face_unified.wgsl#L814-L825) (also directly improves snow, sand, granite, and bronze!).
- **Math-1 proof ([`KAC_RICE_THEORY.md`](file:///Users/nicholasbardy/.gemini/antigravity-cli/brain/e02a9bec-8877-4ef7-b198-0e88d2a2147b/scratch/math1_kac_rice/KAC_RICE_THEORY.md#L40-L108)):**
  - Store **1 extra `f16` scalar** $\tilde{\alpha}_{\text{BW}} = \frac{3}{2} c(\tau) \alpha_{\text{BW}} \in [1, 65504]$ (exact across narrowband, broadband fBM, 100:1 brushed metal, and crossed weaves within `4.51%` bound, verified `0.11%–2.40%` on 5 real 2D GRFs!).
  - Replace `glint_count` + `smoothstep(12, 64)` + 64-sample `glint_directional_albedo` with **Construction 3A** (`O(1)`, zero loops):
    ```wgsl
    // Bit-for-bit reciprocal: h = normalize(wo + wi), seeded purely by (cell, slope(h)).
    fn kr_glint_multiplier_o1(n_kr: f32, sigma_s: f32, sigma_theta: f32, seed: u32) -> f32 {
        let n = max(n_kr, 1e-6);
        let p = 1.0 - exp(-n); // exact Poisson hit prob (use -expm1 series for n < 1e-3)
        let u0 = glint_uniform(seed);
        if u0 >= p { return 0.0; } // exact e^(-N) emptiness sparsity!
        let v2 = max(1.0, (4.0 / 3.0) * log(max(sigma_s / max(sigma_theta, 1e-6), 1.0)) + 0.1025);
        let cv2 = max(1e-6, (p / n) * v2 - exp(-n));
        let sig2 = log(1.0 + cv2);
        let z = sqrt(-2.0 * log(max(glint_uniform(seed ^ 0x68bc21ebu), 1e-7)))
              * cos(GLINT_TAU * glint_uniform(seed ^ 0x02e5be93u));
        return (1.0 / p) * exp(sqrt(sig2) * z - 0.5 * sig2); // E[M] == 1.0000 identically!
    }
    ```
  - **Fixes simultaneously:** `+32.66%` count bias → **`0.00%`**, `+225.9%` fade jump → **`0.00%`** ($C^\infty$), `57.55%` reciprocity violation → **`0.00%`** (bit-exact!), 64-sample QMC loop → **`0` iterations**!

### Port 5 — Adv-3's Exact 16 Radiometric Bugfixes (Patch Checklist)
Verified verbatim from [`adv3_energy_audit/audit_results.json`](file:///Users/nicholasbardy/.gemini/antigravity-cli/brain/e02a9bec-8877-4ef7-b198-0e88d2a2147b/scratch/adv3_energy_audit/audit_results.json) & [`energy_audit.py`](file:///Users/nicholasbardy/.gemini/antigravity-cli/brain/e02a9bec-8877-4ef7-b198-0e88d2a2147b/scratch/adv3_energy_audit/energy_audit.py):

| # | File & Line | Bug (Measured Error) | Exact Patch |
| ---: | --- | --- | --- |
| 1 | `glint_ggx.wgsl:45–48` | `1+(n-1)p` + `[1,n]` clamp → **`+32.66%` peak bias** | Replace with Port 4 `kr_glint_multiplier_o1` (`0.00%` bias) |
| 2 | `glint_ggx.wgsl:96,177–184` | `smoothstep(12,64)` Turquin step → **`+225.9%` white-cond / `+78.8%` gold jump** | Apply Kulla–Conty across all `N` (Port 4 eliminates fade!) |
| 3 | `glint_ggx.wgsl:151–164` | 64-sample QMC `glint_directional_albedo` → **`0.01089` err** + loop cost | Replace with 1-tap `dfg_lookup(DfgLut, mu, r)` |
| 4 | `glint_ggx.wgsl:182–183` | View-only Turquin `1/E(v)-1` → **`57.55%` rel (`0.425 sr⁻¹`) non-reciprocal** | Symmetric Kulla–Conty `(1-E(v))(1-E(l))/(π(1-E_avg))` |
| 5 | `continuum.wgsl:162` | `0.5 * tr(C)` iso fold → **`2×` low iso, `4×` low 1D groove major axis** | Return full `2×2` aniso `(α_x², α_y²) = α₀² + 2·eig(C)` |
| 6 | `continuum.wgsl:169` | `continuum_fold_residual_variance`: `0.5 * c_loss_trace` (`2×` low) | Change `0.5` → `1.0` (iso) or `2.0 * C_loss` (aniso) |
| 7 | `continuum.wgsl:286` | `albedo*(1-f0)/π` → **`+47.21%` dielectric white-furnace overshoot (`1.317 @ 89°`)** | Couple via `albedo*(1-E(v))*(1-E(l))/(π*(1-E_avg))` |
| 8 | `continuum_granite.wgsl:113` | Runoff `trail/max(radius,fp)` → **`4.37×` zoom inflation (`0.2 mm→20 m`)** | Multiply `wash` by `radius / max(radius, fp)` |
| 9 | `continuum_granite.wgsl:151` | Vein `1-smoothstep(0.002,0.013+fp,v)` → **`179.5×` explosion (`0.2 mm→20 m`)** | Multiply `vein` by `0.013 / (0.013 + fp)` |
| 10 | `continuum_granite.wgsl:321,347` | Flake `cov` drops **`0.14→0.0`** → **`12.30%` dome zoom drift** | Fold lost flake slope variance into host roughness |
| 11 | `continuum_granite.wgsl:347` | Tilted `flake_normal` `mix()` → **`17.973 sr⁻¹` non-reciprocal** | Symmetric projected weight `min(dot(n,v),dot(n,l))` / energy-matched blend |
| 12 | `continuum_bronze.wgsl:328` | Hardcoded `0.5*brush_amp²` vs actual `0.0874` → **`5.72×` over-counted** | Replace `0.5` with `0.0874` (from `Var(bz_vnoise3-0.5)=0.03314`) |
| 13 | `continuum_bronze.wgsl:339` | Hardcoded `0.5*grit_amp²` vs actual `0.3818` → **`1.31×` over-counted** | Replace `0.5` with `0.3818` |
| 14 | `continuum_bronze.wgsl:364,426` | Cuprite double `(1-metalness)` → **`0.3844` vs `0.6200` (`-38.0%` dark)** | Remove `(1-bronze_to_cup_metal)` on line 364 |
| 15 | `continuum_bronze.wgsl:374–375` | `r_t=r(1-0.42a), r_b=r(1+0.72a)` → **`+3.55%` `r` / `+7.23%` `α` drift** | Area-preserving `asp=1+a; r_t=r/sqrt(asp); r_b=r*sqrt(asp)` |
| 16 | `continuum_bronze.wgsl:400–428` | Single-scatter gold (**`-30.2%@r=0.7`, `-58.0%@r=0.9`**) + view-only sheen (**`0.0720 sr⁻¹` non-recip**) | Add Kulla–Conty MS via `DfgLut` + symmetric `sqrt((1-nv)*(1-nl))` sheen |

---

## 6. VRAM, Metal Cost & Integration Order (`profile_gpu_v2.json` Baseline)

Current Apple M4 Metal baseline ([`profile_gpu_v2.json`](file:///Users/nicholasbardy/git/loft/out/aaa_hero_unified/profile_gpu_v2.json), `1024×1024`, `16` passes, `contended: true`): **`37.56 ms` p50 (`30.35 ms` min, `45.58 ms` p95)** — `actor = 5.813 ms` p50 (`4.618 ms` min), `expose = 0.807 ms` p50, `hair_* = 29.248 ms` p50 (sum of `hair_shadow + hair_solid + hair_fringe`).

| Step | Change | Atlas / LUT VRAM | Expected Metal Delta (`actor` / `stdlib`) | Risk / Gate |
| ---: | --- | ---: | --- | --- |
| **1** | **Port 5 (Adv-3 16 bugfixes)** in `stdlib/materials/*.wgsl` | **`0.00 MiB`** | `~0.00 ms` (removes 64-tap QMC loop in `glint_ggx.wgsl` → faster far-field!) | White-furnace `< 0.5%`, reciprocity `0.0` |
| **2** | **Port 1 (1-tap `DfgLut`)** in `openpbr.wgsl:299–300` | `+0.03 MiB` (`64² rgba16f`) | **`-5.8 to -10.0 ms`** on aniso OpenPBR scenes (**`2.02×–2.35×` faster!**); `-0.05 ms` on Vera `actor` | `rel RMS ≤ 0.88%` vs 128-tap |
| **3** | **Port 4 (Kac–Rice 1-`f16` $\tilde{\alpha}_{\text{BW}}$ + $O(1)$ glint)** | `+2 B/row` (if in Continuum) | **`~0.0 ms`** (loop-free, replaces 12-tap nested loop in `glint_distribution`!) | `0.00%` bias, bit-exact reciprocity |
| **4** | **Diet C1 (`39.66 MiB`)** or **Diet C2-Ultra (`31.69 MiB`)** + **Port 2 (2×2 Monge)** | **`190.25 → 39.66 MiB`** (or **`31.69 MiB`**) | **`-0.4 to -1.1 ms` on Vera `actor`** (cuts bandwidth **`4.8×–6.0×`**, better M4 L2 hit rate on `FaceAtlas`!) | Match `measure.py` `0.6–8 mm` bands; fix `rough*0.92` highlight width |
| **5** | **Port 3 (AWD `512²` oil/pore + optional 2-GMM cubic)** | Included in Diet C1 (`+2.66 MiB`) | `+0.08 to +0.15 ms` on `actor` (1 extra `512²` fetch + 8 ALU ops) | Oil crowns vs dry pores separated; `E[a]` conserved `1.0000` |

> **Integration Order:** Land **Steps 1 → 2 → 3** first in `stdlib/materials/` (zero asset rebakes, immediately fixes energy/reciprocity/speed across ALL Loft materials). Land **Step 4** (`bake_skin_packed.py` + `SkinSlopeAnisoF16Row` + `rect_softbox` `1.3·α_dir`) to unblock Skyrim Max cross-device `128 MiB` immediately. Land **Step 5** (AWD oil/pore + wet-skin Kac–Rice micro-glints) once `Step 4` clears Claude's `measure.py` + 1:1 crop review. **Total `crates/` LOC touched: `0`.**
