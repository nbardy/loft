# 21 — Photo-to-Continuum Calibration Teacher Receipt (Helium-H21)

> **Date:** 2026-12-29 · **Expedition:** 8-Hour Human Heads (`wave1_helium`)  
> **Scope:** Tooling & baseline measurement only — **`0 LOC` in `crates/`, `stdlib/`, `scenes/`**.  
> **Script:** [`out/expedition_8h_heads/photo_continuum_teacher.py`](file:///Users/nicholasbardy/git/loft/out/expedition_8h_heads/photo_continuum_teacher.py)  
> **Runtime:** `uv run --offline --with pillow --with numpy` (`PIL 13.0.0`, `numpy 2.6.0`, `< 1 s` CPU wall time, zero GPU lock).  
> **Note on specs:** `wave1_helium/{11_multiangle_ref_catalog,17_photo_continuum_teacher_spec}.md` were not yet on disk; curated directly from local portrait references in `out/reference_board/` (+ MetaHuman AAA-CG refs in `out/character-lab/comparison/refs/` reported separately so they never pollute real-photo targets) and baseline Loft renders in `out/tier_pyramid_v1/metal_live/` and `out/campaign_5h_hacky_stunning/round_{1,4}/metal_live/`.

---

## Usage (for Wave 1–4 regression checks)

```bash
# Run full curated benchmark (prints Markdown tables to stdout):
uv run --offline --with pillow --with numpy python3 \
  out/expedition_8h_heads/photo_continuum_teacher.py

# Evaluate any new Loft render (optionally dumping ROI verification overlays):
uv run --offline --with pillow --with numpy python3 \
  out/expedition_8h_heads/photo_continuum_teacher.py \
  --image path/to/render.png --kind loft --skin-tone dark \
  --face-box 0.24,0.22,0.70,0.80 \
  --left-eye 0.382,0.385,0.502,0.445 --right-eye 0.580,0.385,0.682,0.445 \
  --save-overlays /tmp/overlays --json-out /tmp/metrics.json
```

All ROIs in `DEFAULT_MANIFEST` were visually inspected via `--save-overlays` (saved in scratch during validation, zero extra files left in repo) to ensure clean skin (avoiding hairline wisps, beard edges, eyebrows, nose ala speculars, and background sky/backdrop edges) and tight left/right eye apertures.

---

## Baseline Measurement Tables

### 1. Multi-Scale 2D FFT PSD (Cycles per Face Width, Linear Luminance)

Non-overlapping radial frequency partition `(0, 4)`, `[4, 24)`, `[24, 96)`, `[96, nyquist]` on Hann-windowed zero-mean square face crop resampled to `512²` (capped at `native_face_px / 2` so upsampled images never count phantom high-frequency energy). All 15 sample band sums verified `== 100.00%` (`|sum - 100| < 0.05`).

| Sample | Kind | Native Face px | Coarse `<4` % | **Meso `4–24` %** | Micro `24–96` % | Fine `>96` % | M/C | μ/M | Slope β (`4–96`) |
| :--- | :--- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `photo_dark_elba` | photo | 372 | 45.07 | **36.18** | 9.72 | 9.03 | 0.803 | 0.269 | 2.28 |
| `photo_fair_hemsworth` | photo | 512 | 74.83 | **16.03** | 2.65 | 6.49 | 0.214 | 0.165 | 2.39 |
| `photo_beard_3q` | photo | 154 | 86.38 | **11.16** | 2.47 | 0.00* | 0.129 | 0.221 | 2.79 |
| `photo_freckles_bw` | photo | 1280 | 76.84 | **8.71** | 8.12 | 6.33 | 0.113 | 0.932 | 1.83 |
| `aaa_mh_dark` | aaa_cg | 633 | 71.52 | **27.43** | 0.98 | 0.07 | 0.384 | 0.036 | 3.69 |
| `aaa_mh_fair` | aaa_cg | 254 | 57.41 | **40.17** | 2.38 | 0.04 | 0.700 | 0.059 | 3.34 |
| `loft_tpv1_s0_t0` | loft | 471 | 59.38 | **36.90** | 2.99 | 0.73 | 0.621 | 0.081 | 3.31 |
| `loft_tpv1_s0_t1` | loft | 471 | 51.75 | **36.99** | 9.68 | 1.59 | 0.715 | 0.262 | 2.78 |
| `loft_tpv1_s1_t0` | loft | 471 | 74.83 | **23.14** | 1.43 | 0.60 | 0.309 | 0.062 | 3.13 |
| `loft_tpv1_s1_t1` | loft | 471 | 71.32 | **24.55** | 3.56 | 0.57 | 0.344 | 0.145 | 3.16 |
| `loft_r4_n06_studio` | loft | 486 | 44.97 | **40.80** | 11.51 | 2.71 | 0.907 | 0.282 | 2.61 |
| `loft_r4_n06_overcast` | loft | 486 | 47.03 | **38.34** | 11.99 | 2.63 | 0.815 | 0.313 | 2.57 |
| `loft_r4_n06_neon` | loft | 486 | 45.65 | **35.71** | 15.29 | 3.36 | 0.782 | 0.428 | 2.42 |
| `loft_r1_n05_macro` | loft | 922 | 31.07 | **53.23** | 8.80 | 6.90 | 1.713 | 0.165 | 2.76 |
| `loft_r1_n06_fair_f` | loft | 430 | 64.98 | **31.24** | 2.85 | 0.93 | 0.481 | 0.091 | 2.95 |

> `*` indicates native face width `<= 192 px` (Nyquist `<= 96 cyc/face`); fine band is zeroed instead of counting upsampling artifacts.

### 2. Anti-Wax Specular Index (Clean Cheek + Forehead ROI)

| Sample | Kind | Skin | p50 (lin) | p99 (lin) | **p99/p50 (lin)** | p99/p50 (sRGB) | Tail `(99.5-90)/(90-50)` | Grad p95 | Clip % | Flag |
| :--- | :--- | :--- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | :--- |
| `photo_dark_elba` | photo | dark | 0.223 | 0.564 | **2.53×** | 1.55× | 1.09 | 236.3 | 0.42 | `NATURAL` |
| `photo_fair_hemsworth` | photo | fair | 0.241 | 0.516 | **2.14×** | 1.44× | 0.66 | 183.3 | 0.00 | `NATURAL` |
| `photo_beard_3q` | photo | fair | 0.437 | 0.602 | **1.38×** | 1.16× | 0.47 | 23.3 | 0.00 | `NATURAL` |
| `photo_freckles_bw` | photo | bw | 0.485 | 0.815 | **1.68×** | 1.26× | 0.62 | 109.8 | 0.00 | `NATURAL` |
| `aaa_mh_dark` | aaa_cg | dark | 0.247 | 0.346 | **1.40×** | 1.18× | 0.88 | 30.1 | 0.00 | `NATURAL` |
| `aaa_mh_fair` | aaa_cg | fair | 0.283 | 0.409 | **1.45×** | 1.20× | 0.49 | 19.3 | 0.00 | `NATURAL` |
| `loft_tpv1_s0_t0` | loft | dark | 0.128 | 0.324 | **2.54×** | 1.62× | 0.15 | 19.9 | 0.00 | `NATURAL` |
| `loft_tpv1_s0_t1` | loft | dark | 0.118 | 0.476 | **4.05×** | 2.00× | 1.50 | 91.0 | 0.00 | `MILD_GLOSS` |
| `loft_tpv1_s1_t0` | loft | fair | 0.340 | 0.502 | **1.48×** | 1.20× | 0.10 | 9.3 | 0.00 | `NATURAL` |
| `loft_tpv1_s1_t1` | loft | fair | 0.298 | 0.628 | **2.11×** | 1.42× | 0.95 | 30.1 | 0.00 | `NATURAL` |
| `loft_r4_n06_studio` | loft | dark | 0.116 | 0.318 | **2.75×** | 1.64× | 0.87 | 142.5 | 0.00 | `NATURAL` |
| `loft_r4_n06_overcast` | loft | dark | 0.124 | 0.328 | **2.64×** | 1.61× | 0.95 | 132.3 | 0.00 | `NATURAL` |
| `loft_r4_n06_neon` | loft | dark | 0.094 | 0.218 | **2.32×** | 1.51× | 1.16 | 121.4 | 0.00 | `NATURAL` |
| `loft_r1_n05_macro` | loft | dark | 0.141 | 0.462 | **3.27×** | 1.78× | 1.58 | 441.3 | 0.00 | `MILD_GLOSS` |
| `loft_r1_n06_fair_f` | loft | fair | 0.454 | 0.543 | **1.20×** | 1.09× | 0.83 | 12.0 | 0.00 | `NATURAL` |

### 3. Dark-Skin Anti-Ashy Rim Chroma Index (Grazing Rim Skin)

| Sample | Kind | Skin | **Rim S** | Core S | S Retain | **Rim R/(G+B) sRGB** | Rim R/(G+B) lin | Warmth Retain | Flag |
| :--- | :--- | :--- | ---: | ---: | ---: | ---: | ---: | ---: | :--- |
| `photo_dark_elba` | photo | dark | **0.462** | 0.476 | 0.97× | **0.836** | 1.421 | 0.99× | `RICH_WARM` |
| `photo_fair_hemsworth` | photo | fair | **0.291** | 0.332 | 0.88× | **0.641** | 0.850 | 0.94× | `NON_DARK` |
| `photo_beard_3q` | photo | fair | **0.314** | 0.394 | 0.80× | **0.704** | 0.965 | 0.91× | `NON_DARK` |
| `aaa_mh_dark` | aaa_cg | dark | **0.582** | 0.547 | 1.06× | **0.956** | 1.874 | 1.08× | `RICH_WARM` |
| `aaa_mh_fair` | aaa_cg | fair | **0.518** | 0.495 | 1.05× | **0.872** | 1.580 | 1.01× | `NON_DARK` |
| `loft_tpv1_s0_t0` | loft | dark | **0.714** | 0.690 | 1.03× | **1.216** | 2.731 | 1.07× | `RICH_WARM` |
| `loft_tpv1_s0_t1` | loft | dark | **0.694** | 0.664 | 1.05× | **1.165** | 2.595 | 1.06× | `RICH_WARM` |
| `loft_tpv1_s1_t0` | loft | fair | **0.384** | 0.345 | 1.11× | **0.736** | 1.159 | 1.05× | `NON_DARK` |
| `loft_tpv1_s1_t1` | loft | fair | **0.403** | 0.366 | 1.10× | **0.748** | 1.190 | 1.04× | `NON_DARK` |
| `loft_r4_n06_studio` | loft | dark | **0.276** | 0.524 | 0.53× | **0.621** | 0.759 | 0.69× | `ASHY_RISK` |
| `loft_r4_n06_overcast` | loft | dark | **0.367** | 0.484 | 0.76× | **0.744** | 1.072 | 0.88× | `SLIGHT_DESAT` |
| `loft_r4_n06_neon` | loft | dark | **0.576** | 0.425 | 1.36× | **0.235** | 0.106 | 0.30× | `ASHY_RISK` |
| `loft_r1_n05_macro` | loft | dark | **0.477** | 0.519 | 0.92× | **0.861** | 1.494 | 0.96× | `RICH_WARM` |
| `loft_r1_n06_fair_f` | loft | fair | **0.266** | 0.271 | 0.98× | **0.636** | 0.849 | 0.99× | `NON_DARK` |

### 4. Eye Life Symmetry Index (Both Eye Aperture Boxes)

| Sample | Kind | Left Peak (lin/sRGB) | Right Peak (lin/sRGB) | **Sym Ratio (max)** | Sym (p99.8) | Shadow/Skin | Catch px L/R | Flag |
| :--- | :--- | ---: | ---: | ---: | ---: | ---: | ---: | :--- |
| `photo_dark_elba` | photo | 0.998 / 1.00 | 1.000 / 1.00 | **1.00** | 0.98 | 4.49× | 81 / 57 | `ALIVE` |
| `photo_fair_hemsworth` | photo | 0.972 / 0.99 | 0.992 / 1.00 | **0.98** | 0.58 | 4.04× | 19 / 7 | `ALIVE` |
| `photo_beard_3q` | photo | 0.909 / 0.96 | 0.635 / 0.82 | **0.70** | 0.88 | 1.45× | 6 / 24 | `ALIVE` |
| `aaa_mh_dark` | aaa_cg | 0.426 / 0.68 | 0.400 / 0.66 | **0.94** | 0.96 | 1.62× | 230 / 350 | `ALIVE` |
| `aaa_mh_fair` | aaa_cg | 0.294 / 0.58 | 0.331 / 0.61 | **0.89** | 0.97 | 1.04× | 8 / 5 | `WEAK_CATCHLIGHT` |
| `loft_tpv1_s0_t0` | loft | 0.552 / 0.77 | 0.118 / 0.36 | **0.21** | 0.21 | 0.92× | 56 / 0 | `DEAD_SHADOW_EYE` |
| `loft_tpv1_s0_t1` | loft | 0.684 / 0.85 | 0.081 / 0.30 | **0.12** | 0.14 | 0.69× | 51 / 0 | `DEAD_SHADOW_EYE` |
| `loft_tpv1_s1_t0` | loft | 0.565 / 0.78 | 0.328 / 0.60 | **0.58** | 0.55 | 0.96× | 774 / 4 | `WEAK_CATCHLIGHT` |
| `loft_tpv1_s1_t1` | loft | 0.719 / 0.86 | 0.182 / 0.46 | **0.25** | 0.25 | 0.61× | 89 / 0 | `DEAD_SHADOW_EYE` |
| `loft_r4_n06_studio` | loft | 0.962 / 0.98 | 0.952 / 0.98 | **0.99** | 0.95 | 8.23× | 71 / 98 | `ALIVE` |
| `loft_r4_n06_overcast` | loft | 0.922 / 0.96 | 0.959 / 0.98 | **0.96** | 0.99 | 7.44× | 71 / 101 | `ALIVE` |
| `loft_r4_n06_neon` | loft | 0.924 / 0.97 | 0.911 / 0.96 | **0.99** | 0.99 | 9.68× | 97 / 122 | `ALIVE` |
| `loft_r1_n05_macro` | loft | 0.975 / 0.99 | 0.980 / 0.99 | **0.99** | 0.89 | 6.92× | 416 / 540 | `ALIVE` |
| `loft_r1_n06_fair_f` | loft | 0.919 / 0.96 | 0.914 / 0.96 | **0.99** | 0.97 | 2.01× | 1456 / 597 | `ALIVE` |

### 5. Cohort Gap Summary (Real Photo Target vs. Loft Baselines)

| Metric | Real Photo Mean (color) | AAA-CG Mean | Loft TPv1 Mean | Loft R4 Mean | Gap (TPv1 vs Photo) |
| :--- | ---: | ---: | ---: | ---: | :--- |
| PSD Meso `4–24` (%) | 21.123 | 33.800 | 30.395 | 38.283 | `+9.272` |
| PSD Micro `24–96` (%) | 4.947 | 1.680 | 4.415 | 12.930 | `-0.532` |
| PSD Slope β (`4–96`) | 2.486 | 3.518 | 3.096 | 2.532 | `+0.610` |
| Spec `p99/p50` (lin) | 2.018 | 1.423 | 2.543 | 2.572 | `+0.525` |
| Spec Tail Ratio | 0.740 | 0.686 | 0.674 | 0.994 | `-0.066` |
| Dark Rim `S` | 0.462 | 0.582 | 0.704 | 0.406 | `+0.242` |
| Dark Rim `R/(G+B)` sRGB | 0.836 | 0.956 | 1.191 | 0.533 | `+0.355` |
| Dark Rim `S` Retention | 0.969 | 1.065 | 1.040 | 0.881 | `+0.071` |
| Eye Sym Ratio (max) | 0.893 | 0.912 | 0.292 | 0.979 | `-0.601` |
| Shadow Eye Peak (lin) | 0.868 | 0.347 | 0.177 | 0.928 | `-0.691` |

---

## Key Diagnostic Findings & Calibration Targets

1. **Fine-Frequency Deficit & Over-Smooth Skin (`PSD >96` & `β`):** Frontal real photos hold **`6.49%–9.03%`** power in fine `>96 cyc/face` detail (`β = 2.28–2.39`), whereas `TPv1` collapses to **`0.57%–1.59%`** (`β = 2.78–3.31`, `+0.61` steeper than real photos). Target **`β ∈ [2.1, 2.5]`** and **`fine > 4%`** via `PEGIM=1.6`, `kbPortre`, and folded slope variance.
2. **Waxy Specular Spike vs. Micro-Breakup (`p99/p50` & `Grad p95`):** `TPv1` dark male T1 spikes to **`4.05×` `p99/p50`** (tail `1.50`, `MILD_GLOSS`) vs. Idris Elba **`2.53×`** (tail `1.09`), yet has **`2.6×` smoother `Grad p95`** (`91` vs. `236`). Fair `TPv1` has **`6–20×` smoother `Grad p95`** (`9–30` vs. Hemsworth `183`). Target **`p99/p50 ≤ 2.6×`**, **tail `≤ 1.1`**, and **`Grad p95 ≥ 120`** on frontal portraits.
3. **Dark-Skin Rim Chromaticity Bifurcation (`R4` Ashy vs. `TPv1` Over-Orange):** `R4` studio dark male triggers **`ASHY_RISK`** (`Rim S = 0.276`, **`S Retain = 0.53×`**, `R/(G+B) = 0.621`), and neon triggers `ASHY_RISK` (`R/(G+B) = 0.235`, cyan rim kills warmth). Conversely `TPv1` dark male is **over-saturated bronze/orange** (`Rim S = 0.694–0.714`, `R/(G+B) = 1.165–1.216` vs. Idris Elba **`0.462 / 0.836`**). Target **`Rim S ∈ [0.40, 0.56]`**, **`S Retain ≥ 0.88×`**, **`R/(G+B) sRGB ∈ [0.76, 0.95]`**.
4. **Severe Shadow-Side Eye Death in `TPv1`:** **3/4 `TPv1` renders flag `DEAD_SHADOW_EYE`** (`s0_t0 = 0.21`, `s0_t1 = 0.12`, `s1_t1 = 0.25`, **`0` catchlight px in right eye**, peak `0.081–0.182` lin = `0.61–0.69×` mid-skin!) vs. real photos **`0.70–1.00`** (`0.98–1.00` frontal) and `R4` **`0.96–0.99` `ALIVE`**. Restoring lid-flagged softbox catchlight decouples eye life from `key_vis` immediately.
