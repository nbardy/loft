# Helium-H17 — Multi-View Photo-to-Continuum Calibration Teacher Spec

**Target Script (spec only; implementation deferred to Wave 2):** `out/expedition_8h_heads/photo_continuum_teacher.py`
**Runtime Contract:** Offline, CPU-only, pure **Python 3.12 + NumPy + Pillow** (`uv run --offline --with numpy --with pillow python3 ...`). Verified locally: `numpy 2.6.0`, `PIL 13.0.0`. **Zero SciPy, zero OpenCV, zero PyTorch, zero network access, zero downloads.**
**Source Code Impact:** Strictly read-only on `crates/`, `stdlib/`, `scenes/`, `out/reference_board/`, and render directories. Writes only report JSON + debug overlay PNG(s) under `out/expedition_8h_heads/teacher/`.
**Compatibility Anchor:** Matches `out/expedition_8h_heads/build_head_eval_plates.py` subject keys (`fair58`, `dark_male`, `elf`, `orc`), angle keys (`front`, `three_quarter`, `profile`, `rim`), and `uv run --offline` invocation pattern.

---

## 1. Local Reference Corpus Manifest (Audited, No Downloads)

All ground-truth portraits live in `out/reference_board/`. Every image was opened and visually inspected before locking its role, physical scale (`px/mm`), and validity flags.

| ID | File (`out/reference_board/...`) | Raw Size & Mode | Subject / Role | Nominal `px/mm` | Nyquist `f_nyq` (cyc/mm) | Bands Fully Resolved | Mandatory Caveats / Flags |
|---|---|---|---:|---:|---:|---|---|
| `ref_elba` | `ref_human_dark_skin.jpg` | `1280×960` `RGB` | **Idris Elba** — rich dark male, front event-flash portrait | `2.65` | `1.325` | `coarse`, `meso`; `micro` partial (`33%`) | Flat front flash (weak terminator); high JPEG/grain floor (`nf = -18.8 dB`). Anchor for dark-skin rim hue/chroma & eye catchlight. |
| `ref_hems` | `ref_human_fair_beard_smile.jpg` | `1280×1600` `RGB` (EXIF orientation tag) | **Chris Hemsworth** — fair bearded male, directional stage key | `4.00` | `2.000` | `coarse`, `meso`; `micro` partial (`56%`) | Must call `ImageOps.exif_transpose()`. **Magenta/cool stage gel** pushes forehead `h° = 356.8°` (vs neutral `40–55°`) — flag `illuminant_tinted=true`, do NOT fit skin albedo hue to it! |
| `ref_unsplash_beard` | `ref_human_beard_unsplash.jpg` | `1280×853` `RGB` | Environmental 3/4 bearded male, strong window key/shadow | `~1.15` | `0.575` | `coarse`, `meso` only (`micro` `7%`) | Wide framing; face is small (`~160 px` tall) with high-ISO film grain. Use **only** for `meso` slope, terminator gradient, and warm/cool ratio. |
| `ref_freckles_mono` | `ref_human_freckles_unsplash.jpg` | `1280×1811` **`L` (grayscale!)** | Ultra-macro B&W half-face (freckles, pores, stray hairs, eye) | `~9.00` | `4.500` | `meso`, **`micro` (`100%`)**; `subpx` partial | **1-channel monochrome:** set all chroma / `AAI` metrics to `null` (`mono_skip`). Stray hairs cross cheek — teacher must mask dark linear outliers before PSD! Ultra-clean noise floor (`nf = -61.2 dB`). |
| `ref_lotr_orc` | `ref_lotr_orc.jpg` | `478×641` `RGB` | LOTR practical prosthetic orc close-up | `~2.00` | `1.000` | `coarse`, `meso`; `micro` partial (`22%`) | Heavy prosthetic pigment/paint boosts `meso` energy (`-4.07 dB`). Good upper bound for orc dermal relief & terminator width. |
| `ref_lotr_uruk_hai` | `ref_lotr_uruk_hai.jpg` | `447×685` `RGB` | LOTR Uruk-hai practical head, backlit exterior | `~2.10` | `1.050` | `coarse`, `meso`; `micro` partial (`24%`) | Strong war-paint & specular blood/grease; use for `orc` terminator & rim contrast only. |
| `ref_lotr_cave_troll` | `ref_lotr_cave_troll.jpg` | `385×258` `RGB` | LOTR CGI cave troll still | `~0.90` | `0.450` | `coarse` only | Low resolution, progressive JPEG, blue cave grade; auxiliary silhouette/relief check only. |
| `ref_weta_trolls` | `ref_weta_trolls.jpg` | `1280×1707` `RGB` | Painted Weta sculpture outdoor sunlight | `~1.65` | `0.825` | `coarse`, `meso`; `micro` partial (`16%`) | Painted matte stone sculpture, NOT live skin — **exclude** from live specular/chroma targets; optional coarse orc-hide PSD reference. |
| ~~`ref_orc_practical_1`~~ | ~~`ref_orc_practical_1.jpg`~~ | `1280×1792` `RGB` | **REJECTED** | — | — | — | Wide convention cosplay shot (human face in armor, tiny head). Excluded from teacher calibration. |

### Loft Render Scale (`px/mm`) — Exact from Camera Contract
From `agent_notes/2026-12-28_tier_pyramid_vertical_slice/00_CONTRACT_AND_COORDINATES.md` (`1024×1024` output):
- `closeup = 0` (Full Portrait, half-height `158.0 mm`): **`ppm = 1024 / (2 × 158.0) = 3.2405 px/mm`** (`f_nyq = 1.620 cyc/mm`, covers `coarse`, `meso`, and `43%` of `micro`)
- `closeup = 1` (Eye + Cheek Macro, half-height `44.0 mm`): **`ppm = 1024 / (2 × 44.0) = 11.636 px/mm`** (`f_nyq = 5.818 cyc/mm`, covers `100%` of `meso` and **`100%` of `micro`**)
- `closeup = 2` (Hairline + Brow Macro, half-height `58.0 mm`): **`ppm = 1024 / (2 × 58.0) = 8.828 px/mm`** (`f_nyq = 4.414 cyc/mm`, covers `coarse`, `meso`, and **`100%` of `micro`**)

> **Prior Baseline Reuse:** Existing ROI ellipse centers in `out/tier_pyramid_v1/tier2_tables/distill_portrait_table.py` (`WINDOWS`) and native `56×56` patch PSD protocol in `agent_notes/2026-12-26_character_engine_master/paper_figures/scripts/lane4_verify_continuum_psd.py` provide direct provenance; this spec upgrades them from fixed `56×56` cycles/patch bins to **physical-unit (`cyc/mm`) PSD density with noise-floor subtraction, quadratic detrending, spectral slope `β`, and per-zone optics/chroma metrics**.

---

## 2. Exact Mathematical Specification

### 2.1 Color Pipeline & Preprocessing
1. Open image via `PIL.ImageOps.exif_transpose(Image.open(path))`.
2. Record `is_mono = (im.mode in ("L", "LA", "1"))`.
3. Convert `RGB` (or replicate `L` to 3 equal channels for luminance-only PSD), normalize to `[0, 1]` `float64`, apply exact **sRGB EOTF**:
   $$c_{\text{lin}} = \begin{cases} c / 12.92 & c \le 0.04045 \\ ((c + 0.055)/1.055)^{2.4} & \text{otherwise} \end{cases}$$
4. Linear relative luminance:
   $$Y = 0.2126\,R + 0.7152\,G + 0.0722\,B$$
5. Colorimetric conversions (skipped when `is_mono == True`):
   - **CIE $L^*a^*b^*$ (D65):** `sRGB_lin -> XYZ -> Lab` using whitepoint `(0.95047, 1.0, 1.08883)`. Compute $C^*_{ab} = \sqrt{a^{*2}+b^{*2}}$, $h_{ab} = \operatorname{atan2}(b^*, a^*) \bmod 360^\circ$.
   - **Oklab (Ottosson):** Compute $(L_{\text{ok}}, a_{\text{ok}}, b_{\text{ok}})$, $C_{\text{ok}} = \sqrt{a_{\text{ok}}^2 + b_{\text{ok}}^2}$.

### 2.2 Hair / Specular Outlier Masking (Pure NumPy)
For skin-only PSD patches (especially `ref_freckles_mono` where stray hairs cross the cheek):
- Compute local 1D-separable box-filtered median/mean residual `r = log(Y) - blur_sigma(log(Y), sigma=2.5 px)`.
- Mark pixels outside `[-2.5·MAD_σ, +2.5·MAD_σ]` (dark hair strands or hard specular glints) as invalid; smoothly replace masked pixels by local blurred value before FFT and record `outlier_mask_frac`. Reject patch if `outlier_mask_frac > 0.20` (avoid measuring hair as skin).
- **Pure-NumPy Gaussian Blur (zero SciPy):** Implement `gaussian_blur_1d(arr, sigma, axis)` with truncated kernel radius `ceil(3 * sigma)` and `reflect` edge padding via `np.pad` + `np.apply_along_axis` or vectorized shifted sums.

### 2.3 Radial 2D FFT Multi-Scale PSD (4 Physical Bands)
Given an $H \times W$ linear-light skin patch with calibrated pixel scale $p$ (`px/mm`, Nyquist $f_{\text{nyq}} = p / 2$):

1. **Log-luminance transform:**
   $$u(x,y) = \ln(\max(Y(x,y), 10^{-6}))$$
2. **Degree-2 polynomial detrending (CRITICAL):**
   Subtract the least-squares fit of $\{1, x_n, y_n, x_n^2, x_n y_n, y_n^2\}$ ($x_n, y_n \in [-1, 1]$) so macro spherical curvature shading (diffuse light falloff across forehead/cheek) does **not** leak into the mesoscale texture band:
   $$\tilde{u} = u - \mathbf{B}\hat{\boldsymbol{\beta}}$$
   *(Also support `--detrend-deg 1` strictly for reproducing legacy `lane4_verify_continuum_psd.py` parity.)*
3. **2D Hann window:**
   $$w(x,y) = w_H(y)\,w_W(x), \qquad E_w = \sum_{x,y} w(x,y)^2$$
4. **Parseval-normalized 2D PSD density** in units of $(\ln Y)^2 / (\text{cyc}/\text{mm})^2$:
   $$P(f_x, f_y) = \frac{|\mathcal{F}_2(w \cdot \tilde{u})|^2}{E_w \cdot p^2}$$
   with physical frequencies $f_x = \text{fftfreq}(W, d=1/p)$, $f_y = \text{fftfreq}(H, d=1/p)$, $f_r = \sqrt{f_x^2 + f_y^2}$ (cyc/mm).
   *(Check: $\sum P(f_x,f_y)\,\Delta f_x\,\Delta f_y = \operatorname{Var}(\tilde{u})$, where $\Delta f_x \Delta f_y = p^2/(WH)$ — **independent of patch size $W, H$ and independent of `px/mm`!**)*
5. **High-Frequency Noise / JPEG Floor Estimate:**
   $$\hat{N}_0 = \operatorname{median}\!\left\{P(f_x,f_y) : 0.80\,f_{\text{nyq}} \le f_r \le f_{\text{nyq}}\right\}$$
   *(Flag `noise_floor_db = 10·log10(max(N_0, 1e-12))`. In real photos, JPEG + ISO grain sits at `-19` to `-31 dB` vs Loft's `-53` to `-70 dB`!)*
6. **Four Exact Physical Bands:**

| Band Key | Spatial Wavelength $\lambda$ | Frequency Range $f_r$ (cyc/mm) | Min `ppm` for Full Band Coverage | Anatomical Meaning |
|---|---|---:|---:|---|
| `coarse_gt3cm` | `> 30 mm` (`> 3 cm`) | `(0, 0.0333)` | `≥ 0.07` (needs patch `≥ 60 mm` wide!) | Cranial silhouette, zygomatic/jaw macro planes, brow ridge |
| `meso_3mm_3cm` | `3 – 30 mm` (`3 mm – 3 cm`) | `[0.0333, 0.3333)` | `≥ 0.67` | Nasolabial fold, tear trough, crow's feet, forehead furrows, skin blotch/mottle, ear helix |
| `micro_03_3mm` | `0.3 – 3.0 mm` | `[0.3333, 3.3333)` | `≥ 6.67` | Sebaceous pores, epidermal cell domes, fine creases, vellus follicle pits |
| `subpx_lt03mm` | `< 0.3 mm` | `[3.3333, ∞)` | `> 6.67` | Sub-pore keratin texture / camera grain / Nyquist roll-off |

7. **Per-Band Summary Metrics (both Raw and Noise-Floor-Subtracted):**
   - `cov_frac`: $\operatorname{clip}\!\left(\frac{\min(f_{\text{hi}}, f_{\text{nyq}}) - f_{\text{lo}}}{f_{\text{hi}} - f_{\text{lo}}}, 0, 1\right)$ (coverage inside Nyquist).
   - `psd_raw_db`: $10\log_{10}(\max(\overline{P_{\text{band}}}, 10^{-12}))$.
   - `psd_net_db`: $10\log_{10}(\max(\overline{P_{\text{band}}} - \hat{N}_0, 10^{-12}))$.
   - `band_var_net`: $\Delta f_x \Delta f_y \sum_{\text{band}} \max(P - \hat{N}_0, 0)$.
   - **Exact Missing-Energy Deficit (`ΔdB`):** Only computed when `cov_frac >= 0.30` for **both** render and photo, on the **overlapping frequency interval** `[f_lo, min(f_hi, f_nyq_render, f_nyq_photo)]`:
     $$\Delta\text{dB}_{\text{band}} = \text{PSD}^{\text{render}}_{\text{net, dB}} - \text{PSD}^{\text{photo}}_{\text{net, dB}}$$
     Negative $\Delta\text{dB}$ = **exact missing energy** (e.g., `-14.0 dB` = render has `25×` less texture power than the photo in that physical band!).
8. **Anti-Wax Spectral Slope $\beta$ ($1/f^\beta$ fit):**
   Linear regression of $\log_{10} P(f_r)$ on $\log_{10} f_r$ over `[0.0333, min(0.3333, 0.8·f_nyq)]` (and separately over `[0.3333, min(3.3333, 0.8·f_nyq)]` when `ppm >= 6.67`):
   $$\log_{10} P(f_r) \approx c - \beta \log_{10} f_r$$
   Real photographic human skin follows **$\beta \approx 1.4\text{–}2.4$**. Smooth CG/waxy SDF or over-blurred mipmaps steepen sharply to **$\beta \approx 3.4\text{–}4.5$**!

### 2.4 Per-Zone Optics, Terminator & Anti-Ashy Metrics (6 Locked Zones)

| Zone | Metrics Computed | Exact Definition | Failure Signature Caught |
|---|---|---|---|
| `forehead` | `spec_to_diff_99`, `spec_to_diff_95`, `clip_frac`, `michelson`, `meso_net_db`, `beta` | `p99(Y) / max(p50(Y), 1e-6)`; `clip = mean(Y > 0.90)`; `michelson = (p99-p10)/(p99+p10)` | Waxy/plastic forehead highlight (`p99/p50 > 2.6×`), missing frontalis lines (`β > 2.8`) |
| `cheek` | Same as `forehead` + baseline `(L*, C*, h°)` & Oklab `(L_ok, C_ok)` | Mid-malar pure skin interior, excluding beard & orbital crease | Baby-cheek flatness, missing Voronoi pore breakup, over-oily sheen |
| `nose_tip` | `spec_to_diff_99`, `spec_to_diff_95`, `clip_frac`, `peak_area_frac` | Peak area fraction = `mean(Y > 0.75 * p99(Y))` | Pinpoint wet-latex nose hotspot (`p99/p50 > 2.5×`, tiny `peak_area_frac`) |
| `shadow_terminator` | `w_20_80_mm`, `max_grad_per_mm`, `rb_mid_to_lit`, `sss_warmth_delta_a` | 1D profile averaged across minor axis of strip crossing lit→shadow; smooth 2 px; distance between `80%` and `20%` of `[p10, p90]` in **mm**; `rb_mid_to_lit = median(R/B)_{mid} / median(R/B)_{lit}`; `Δa* = median(a*)_{mid} - median(a*)_{lit}` | Hard CG Lambert cutoff (`w_20_80 < 3 mm`), grey/dead terminator without hemoglobin SSS scatter (`Δa* ≤ 0` or `rb_mid_to_lit < 1.0`) |
| `dark_skin_rim` | **Anti-Ashy Index (`AAI`)**, `C*_ret`, `ok_CL_ret`, `Δh_ab`, `rim_L*` | `C*_ret = C*_rim / C*_cheek`; **`AAI = (C*_rim / L*_rim) / (C*_cheek / L*_cheek)`**; `ok_CL_ret = (C_ok/L_ok)_rim / (C_ok/L_ok)_cheek`; `Δh_ab = wrap180(h_rim - h_cheek)` | Chalky/ashy dark-skin rim caused by un-tinted white Fresnel/cool fill (`AAI < 0.85` or `ok_CL_ret < 0.85` or `|Δh_ab| > 18°` drifting cool/blue) |
| `eye_catchlight` | `p99_Y`, `p99_over_p50`, `clip_frac`, `sclera_p90_Y`, `catchlight_px` | Inside palpebral aperture ROI; `catchlight_px = count(Y > 0.50)`; `sclera_p90` excludes iris center | Dead/dim CG eyes (`p99_Y < 0.35`, `catchlight_px == 0`) or blown-out cartoon white globes |

---

## 3. Verified Pilot Metrics Table (Measured Read-Only on Local Corpus)

Every number below was actually measured via `uv run --offline --with numpy --with pillow` on the local images in `out/reference_board/` and `out/tier_pyramid_v1/metal_live/` (degree-2 detrended log-luminance PSD density, Parseval normalized in `(ln Y)^2/(cyc/mm)^2`).

### 3.1 Multi-Scale PSD Density & Anti-Wax Slope $\beta$

| Sample | `ppm` | Noise Floor `nf` (dB) | Slope `β` | `meso` 3–30 mm Raw (dB) | `meso` Net (dB) | `micro` 0.3–3 mm Raw (dB) | `micro` Net (dB) | `micro` Cov |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| **`ref_elba_forehead`** (photo) | `2.65` | `-18.8` | **`1.47`** | `-13.56` | `-15.11` | `-16.39` | `-20.13` | `0.33` |
| **`ref_elba_cheek_L`** (photo) | `2.65` | `-22.2` | **`1.52`** | `-17.90` | `-19.90` | `-19.96` | `-23.88` | `0.33` |
| **`ref_hems_forehead`** (photo) | `4.00` | `-31.3` | **`1.73`** | `-18.15` | `-18.36` | `-27.21` | `-29.36` | `0.56` |
| **`ref_hems_cheek_R`** (photo) | `4.00` | `-28.3` | **`2.43`** | `-16.38` | `-16.67` | `-25.72` | `-29.17` | `0.56` |
| **`ref_freckles_cheek`** (mono macro) | `9.00` | **`-61.2`** | **`1.46`** | `-16.66` | `-16.66` | **`-40.61`** | **`-40.65`** | **`1.00`** |
| **`ref_lotr_orc_fh`** (prosthetic) | `2.00` | `-27.7` | **`2.17`** | **`-4.05`** | **`-4.07`** | `-19.23` | `-19.90` | `0.22` |
| `loft_s0_fh_portrait` (Tier 1) | `3.24` | `-53.6` | **`3.75`** | `-9.59` | `-9.59` | `-37.11` | `-37.21` | `0.43` |
| `loft_s1_fh_portrait` (Tier 1) | `3.24` | `-53.3` | **`3.44`** | `-15.00` | `-15.00` | `-42.16` | `-42.51` | `0.43` |
| `loft_s0_cheek_macro` (Tier 1) | `11.64` | `-55.6` | **`3.22`** | `-10.22` | `-10.22` | `-38.04` | `-38.12` | `1.00` |
| `loft_s1_cheek_macro` (Tier 1) | `11.64` | `-69.4` | **`4.50`** | `-12.44` | `-12.44` | **`-54.40`** | **`-54.54`** | **`1.00`** |
| `loft_s0_fh_hairline` (Tier 1) | `8.83` | `-66.4` | **`2.28`** | `-17.11` | `-17.11` | `-47.59` | `-47.64` | `1.00` |
| `loft_s1_fh_hairline` (Tier 1) | `8.83` | `-70.3` | **`3.82`** | `-20.29` | `-20.29` | **`-56.80`** | **`-57.00`** | **`1.00`** |

**Key Quantitative Diagnoses Already Proven by This Pilot:**
1. **Huge `micro_03_3mm` deficit at macro scale (`100%` coverage):** Compared against ultra-clean `ref_freckles_cheek` (`-40.65 dB`, `nf = -61.2 dB`), `loft_s1_fh_hairline` is **`-16.35 dB` deficient** (`43×` too little pore power), `loft_s1_cheek_macro` is **`-13.89 dB` deficient** (`25×` too little), and `loft_s0_fh_hairline` is **`-6.99 dB` deficient**.
2. **Severe Anti-Wax Slope Gap (`β`):** Every Tier 1 portrait/cheek patch shows `β = 3.22–4.50` vs real photos' **`β = 1.46–2.43`** — proving quantitative over-smoothing across the `meso → micro` boundary (exactly matching the visual diagnosis in `05_SIDE_BY_SIDE_REPORT.md`!).
3. **35–50 dB Synthetic-vs-Photo Noise Floor Warning:** `ref_elba` (`nf = -18.8 dB`) vs `loft_s1_fh_hairline` (`nf = -70.3 dB`) proves raw un-subtracted FFT sums would mis-reward adding camera noise instead of biological pores!

### 3.2 Per-Zone Specular, Eye Catchlight, Terminator & Anti-Ashy Pilot Table

| Sample / Zone | `Y p50` | `Y p99` | `p99/p50` | `clip (>0.9)` | `L*` | `C*` | `C*/L*` | `h°` | Key Verdict |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---|
| `elba_forehead` (ref) | `0.272` | `0.595` | **`2.19×`** | `0.00%` | `59.2` | `25.0` | `0.42` | `44.3°` | Balanced soft flash |
| `loft_s0_forehead` | `0.152` | `0.516` | **`3.38×`** | `0.00%` | `46.0` | `31.2` | `0.68` | `56.3°` | **`1.54×` too waxy/sharp** |
| `elba_nose_tip` (ref) | `0.360` | `0.664` | **`1.85×`** | `0.00%` | `66.5` | `33.5` | `0.50` | `47.0°` | Broad natural sebum roll-off |
| `loft_s0_nose_tip` | `0.130` | `0.524` | **`4.03×`** | `0.00%` | `42.8` | `35.2` | `0.82` | `53.9°` | **`2.18×` too glossy/hotspot!** |
| `elba_eye_R` (ref) | `0.082` | **`0.616`** | `7.54×` | **`0.25%`** | `34.4` | `22.0` | `0.64` | `46.9°` | Crisp live corneal catchlight |
| `loft_s0_eye_L_macro` | `0.004` | **`0.074`** | `17.42×` | `0.00%` | `3.8` | `4.8` | `1.25` | `44.4°` | **`8.3×` too dim catchlight!** |
| `hems_forehead` (ref) | `0.288` | `0.502` | **`1.74×`** | `0.00%` | `60.6` | `26.5` | `0.44` | `356.8°`* | *Magenta gel tint flag!* |
| `loft_s1_forehead` | `0.313` | `0.641` | `2.05×` | `0.00%` | `62.8` | `21.8` | `0.35` | `55.8°` | Mildly hot peak (`+0.14` Y) |
| `hems_nose_tip` (ref) | `0.297` | `0.539` | **`1.82×`** | `0.00%` | `61.4` | `28.1` | `0.46` | `345.0°`* | *Magenta gel tint flag!* |
| `loft_s1_nose_tip` | `0.341` | `0.642` | `1.88×` | `0.00%` | `65.0` | `22.8` | `0.35` | `53.7°` | Broad ratio OK; `p99` high |
| `hems_eye_R` (ref) | `0.117` | **`0.263`** | `2.26×` | `0.00%` | `40.7` | `19.6` | `0.48` | `359.5°`* | Soft overhead stage fill |
| `loft_s1_eye_L_macro` | `0.011` | **`0.201`** | `18.11×` | `0.00%` | `9.9` | `6.5` | `0.66` | `41.3°` | Dim sclera/catchlight lift |

**Terminator & Dark-Skin Rim Anti-Ashy Pilot:**
- **Terminator width (`w_20_80_mm`):** `ref_hemsworth = 6.25 mm`, `ref_unsplash_beard = 9.57 mm`, `ref_lotr_orc = 6.00 mm`, `loft_s0_t1 = 6.48 mm` (`R/B_mid/lit = 1.20`), `loft_s1_t1 = 5.86 mm` (`R/B_mid/lit = 1.43`). *(Note: `ref_elba` flat flash shows `3.77 mm` with `R/B = 0.96` — exclude flat-flash photos from SSS terminator gate!)*
- **Dark-skin rim chroma (Anti-Ashy Index):**
  - `ref_elba` (`cheek -> rim`): `L* 57.9 → 38.9`, `C* 32.5 → 24.6`, `h° 48.8° → 49.3°` (`Δh = +0.5°`, `C*_ret = 0.75`, **`AAI = 1.08`**, **`ok_CL_ret = 0.99`**)
  - `loft_s0_t1` (`cheek -> rim`): `L* 41.9 → 19.4`, `C* 32.0 → 26.9`, `h° 54.6° → 49.3°` (`Δh = -5.3°`, `C*_ret = 0.84`, **`AAI = 1.47`**, **`ok_CL_ret = 1.20`**) — **Pass** (warm copper rim, NOT ashy yet!). Keep as hard regression guard when adding bright neutral Fresnel / sky fill!

> **Mandatory Debug Overlay Lesson:** Preliminary un-verified boxes in our pilot briefly hit background/shadow edge on `loft_s1_t1_portrait` and magenta stage light on `ref_hemsworth`. Therefore, **`photo_continuum_teacher.py` MUST ALWAYS emit `teacher_rois_debug_<wave>.png`** drawing every ROI box, terminator scan strip, and masked hair pixels directly onto both the photo and render before any metric is trusted.

---

## 4. Target Calibration Gates & Shader Knob Mapping

| Metric | `dark_male` Target | `fair58` Target | `elf` Target | `orc` Target | Primary Loft Knob if Failing |
|---|---|---|---|---|---|
| `β` (meso→micro spectral slope) | **`1.4 – 2.3`** | **`1.5 – 2.5`** | **`1.8 – 2.7`** | **`1.4 – 2.4`** | Tier 2 mesoscale atoms + Tier 3 Voronoi dome amp & LEAN/Toksvig variance |
| `ΔdB` `meso_3mm_3cm` (net, overlap) | **`±3.5 dB`** vs `ref_elba` | **`±3.5 dB`** vs `ref_hems` | `±4.0 dB` vs soft fair | **`≥ -3.0 dB`** vs `ref_lotr_orc` | Tier 1 macro/meso sculpt + Tier 2 crease/spot amplitude |
| `ΔdB` `micro_03_3mm` (macro, `cov=1.0`) | **`≥ -5.0 dB`** vs `ref_freckles` | **`≥ -6.0 dB`** vs `ref_freckles` | `≥ -8.0 dB` | `≥ -3.0 dB` | Tier 3 3D-mm Voronoi domes + pore cavity + AA transition width |
| `forehead` `p99/p50` | **`1.6 – 2.4×`** | **`1.5 – 2.2×`** | `1.5 – 2.3×` | `1.6 – 2.8×` | Dual-lobe specular roughness (`rough_base`), oil mask cap |
| `nose_tip` `p99/p50` | **`1.5 – 2.3×`** | **`1.5 – 2.3×`** | `1.5 – 2.3×` | `1.6 – 2.7×` | Tip oil lobe amplitude + micro-dome breakup |
| `terminator` `w_20_80_mm` (`3/4` key) | **`4.5 – 10.0 mm`** | **`5.0 – 11.0 mm`** | **`5.5 – 11.0 mm`** | **`4.0 – 9.0 mm`** | 4-band Burley SSS wrap radius (skin depth `mm`) |
| `terminator` `R/B_mid/lit` | **`≥ 1.05`** | **`≥ 1.05`** | **`≥ 1.06`** | `≥ 0.95` (green/grey hide) | Wavelength-dependent hemoglobin absorption / SSS tint |
| `dark_skin_rim` `AAI` (`C*/L*` ret) | **`≥ 0.90`** | `≥ 0.85` (info) | info | info | Dark-skin Fresnel energy balance + warm bounce/rim tint |
| `dark_skin_rim` `\|Δh_ab\|` | **`≤ 12°`** | `≤ 18°` (no gel) | `≤ 20°` | `≤ 20°` | Prevent cool grey ambient lift / un-tinted white clearcoat |
| `eye_catchlight` `p99_Y` | **`≥ 0.45`** | **`≥ 0.40`** | **`≥ 0.45`** | **`≥ 0.30`** | LTC dual-softbox corneal reflection gain + shadow-side eye fill |

---

## 5. Implementation Blueprint for `out/expedition_8h_heads/photo_continuum_teacher.py`

### 5.1 CLI Interface
```bash
uv run --offline --with numpy --with pillow python3 \
  out/expedition_8h_heads/photo_continuum_teacher.py \
  --wave w1 \
  --render-dir out/expedition_8h_heads/plates/w1 \
  --manifest out/expedition_8h_heads/teacher_rois.json \
  --out-dir out/expedition_8h_heads/teacher/
```
Optional flags:
- `--refs-dir out/reference_board` (default; zero network fallback!)
- `--subject dark_male|fair58|elf|orc|all`
- `--detrend-deg 2` (`1` for legacy `lane4` parity check)
- `--save-debug-overlay` (default `true`; writes `teacher_rois_debug_<wave>.png`)
- `--self-test` (runs built-in synthetic falsification suite in `< 1 s`, no GPU needed)
- `--dry-run` (validates manifests, image modes, and ROI bounds without writing)

### 5.2 Module Layout (Single Clean File, ~450 LOC)
1. `load_linear_image(path)` — EXIF transpose, mono detection, exact sRGB→linear `float64`.
2. `rgb_lin_to_lab(rgb)` / `rgb_lin_to_oklab(rgb)` — pure vectorized NumPy.
3. `gaussian_blur_1d(arr, sigma, axis)` / `mask_skin_outliers(patch_lin)` — zero-SciPy outlier mask for hair/glint exclusion.
4. `compute_radial_psd(patch_lin, ppm, detrend_deg=2)` — quad-detrend, Hann, Parseval `(ln Y)^2/(cyc/mm)^2`, noise floor `nf_dB`, 4 physical bands + `cov_frac` + `β` slopes.
5. `compare_band_overlap(ref_psd, ren_psd)` — computes exact `ΔdB_band` strictly on the shared frequency interval `[f_lo, min(f_hi, f_nyq_ref, f_nyq_ren)]`.
6. `measure_zone_specular(patch_lin)` / `measure_terminator(strip_lin, ppm)` / `measure_anti_ashy(cheek_lin, rim_lin, is_mono)` / `measure_eye_catchlight(patch_lin)`.
7. `render_debug_overlay(img_lin, rois, title)` — draws color-coded boxes, terminator scan arrows, and magenta outlier-mask tint via `PIL.ImageDraw`.
8. `run_self_tests()` — synthetic assertions (Section 6).

### 5.3 Output JSON Schema (`teacher_report_<wave>.json`)
```json
{
  "schema": "loft.photo_continuum_teacher.v1",
  "wave": "w1",
  "detrend_deg": 2,
  "units": {"psd_density": "(ln Y)^2 / (cyc/mm)^2", "width": "mm", "hue": "deg"},
  "references": {
    "ref_elba": {"file": "ref_human_dark_skin.jpg", "ppm": 2.65, "is_mono": false, "illuminant_tinted": false, "noise_floor_db": -18.8, "bands": {}, "zones": {}}
  },
  "renders": {
    "dark_male": {"file": "...", "closeup": 0, "ppm": 3.2405, "noise_floor_db": -53.6, "bands": {}, "zones": {}, "delta_vs_ref": {"meso_db": 0.0, "micro_db": 0.0, "beta_delta": 0.0}, "gates": {"beta": "FAIL", "nose_spec": "FAIL", "eye_catchlight": "FAIL", "anti_ashy": "PASS"}}
  },
  "summary": {"pass_count": 0, "fail_count": 0, "top_deficits": []}
}
```

### 5.4 Mandatory Pure-NumPy Self-Tests (`--self-test`)
1. **Flat patch invariance:** constant image → `band_var_net < 1e-20`, `spec_to_diff_99 == 1.0`.
2. **Parseval & scale invariance:** resizing a band-limited synthetic texture by `2×` while updating `ppm` by `2×` leaves `psd_raw_db` within `±0.3 dB`.
3. **Synthetic $1/f^\beta$ slope recovery:** generated Gaussian field with `β_true ∈ {1.5, 2.0, 3.5}` recovers `|β_hat - β_true| <= 0.15`.
4. **White-noise floor subtraction:** adding `σ = 0.02` i.i.d. noise shifts `psd_raw_db` up dramatically in `micro`, while `psd_net_db` recovers within `±1.5 dB`.
5. **Monochrome guard:** 1-channel `L` image returns `null` for all chroma/`AAI` fields (never raises, never emits fake RGB chroma).
6. **Ashy-rim regression trigger:** blending a dark-skin rim patch 40% toward neutral grey drops `AAI` below `0.85` and triggers `FAIL`.
7. **Terminator width accuracy:** synthetic logistic ramp of exact `6.0 mm` width recovers `w_20_80_mm` within `±0.5 mm`.
8. **Outlier/hair-line masking:** overlaying 3 dark 2-px hair streaks across a smooth cheek flags `outlier_mask_frac > 0` and suppresses spurious `micro` energy spike by `> 6 dB`.
