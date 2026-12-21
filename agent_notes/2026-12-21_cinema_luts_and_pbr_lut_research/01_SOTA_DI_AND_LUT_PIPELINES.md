# Part 1: Bringing Loft to Full 2026 SOTA — Measured LUTs, GLUT, Neural LUTs, Headless DI Scopes, 2-Stage AOV Grading & Photochemical Optics

*Synthesizes Gemini Helium (High) Subagents #1, #2, #3, #4, #5, and #6. Strictly **0 LOC in `crates/`**.*

---

## 1. Ground-Truth Audit of Loft's Existing Post-Processing & LUT Chain

Direct inspection across `stdlib/post/`, `stdlib/render/`, `stdlib/engines/`, and `scenes/serenity_studies/` revealed six concrete architectural weaknesses compared to a true scene-referred Hollywood DI pipeline:

| Existing Module | Current Implementation | Exact Failure Mode vs. Scene-Referred DI |
| --- | --- | --- |
| `stdlib/post/forward_film.wgsl` | Narkowicz `aces_fit` `(c*(2.51*c+0.03))/(c*(2.43*c+0.59)+0.14)` directly on Rec.709 linear → `saturate()` → sRGB + uniform IGN dither `±0.5/255`. | No gamut mapping (AP1/Rec.2020), harsh channel clipping & hue skew (orange→yellow, blue→purple), non-negative clamp missing before rational curve, achromatic glare only, dither runs *before* downstream print grades (`dune_film.wgsl`). |
| `stdlib/post/agx_postfx.wgsl` | Inverts baked `aces_fit` via `inv_aces_fit_ch(clamp(y, 0, 0.996))` → Karis bloom → Blender 4.0 Rec.709 AgX + `pow(val, punch)` → FXAA → RCAS. | Hard `0.996` clamp destroys HDR peaks above ~25–30 linear; `d(aces)/dx → 0` quantizes highlights in `rgba16f`. Must consume linear HDR directly instead of inverting Narkowicz ACES. |
| `stdlib/post/dune_film.wgsl` & `cinema_looks.wgsl` | Analytic print curves operating in **display-encoded sRGB `[0,1]`** after `forward_film` (requiring `sRGB→lin→sRGB→lin` round-trips). | Post-tonemap / post-clip: cannot perform photochemical negative-density dye crosstalk, highlight-dependent chroma compression, or wide-gamut hue rotations; `dune_film_grain` uses uniform `hash-0.5` leaving 35% gain in peak highlights. |
| `stdlib/render/studio_lut_present.wgsl` | `4×4×4` RGB10 `STUDIO_LUT` (`64×u32`, `sqrt(linear)` shaper), **trilinear** lookup after `aces_fit` + brute-force 7×7 (49-tap full-res) `halation`. | Only **3 intervals per axis** (node 1 sits at `0.111` = `-3.17 EV`!); trilinear interpolation creates neutral-axis ripples; 49-tap full-res halation is bandwidth-heavy vs mip pyramid. |
| `stdlib/post/display.loft` + `render/film_present.wgsl` | `agx_display(c)` (`pow(max(outset*y, 0.0), 2.2)`). | `pow(0.0, 2.2)` is undefined on some WGSL/MSL backends (needs `max(x, 1e-6)`); Rec.709-only inset still rotates pure blue `+21.7°` violet and `1800 K` embers `+53.6°` yellow. |
| `tools/loft-tools/src/render.rs`, `continuity.py`, `render.cjs` | 3 conflicting luma formulas (BT.601 integer shift, BT.601 float, BT.709) on sRGB bytes; zero DI scopes, zero chroma/toe-drift metrics. | Agents & colorists fly blind on black-floor color cast, single-channel highlight clipping, copper/skin hue lock, and shot-to-shot perceptual continuity. |

### Target Scene-Referred SOTA DI Pipeline for Loft (`0 LOC` in `crates/`)
```text
Scene Linear HDR (Rec.709 / AP1 / Rec.2020) + Split AOVs (Diffuse, Glossy, Key, Emit, Bg, Albedo, F0, Geometry)
  ├──► STAGE A (Per-Stratum / Material-Aware Linear Trim — BEFORE bloom & tonemap):
  │      Exact multi-sample coverage un-premultiply -> Hero / Bg / Emit linear trims -> re-composite (0 halos!)
  │      (or Frontier PBR-LUT / PBR-GLUT operating on split BRDF lobes — see Part 2)
  └──► STAGE B (Mask-Free Shared Whole-Frame Optics -> DRT -> Unified Show LUT):
         1. Physical DOF (optional) + Anisotropic Veiling Glare (unthresholded, unit DC)
         2. Linear Exponential Red-Layer Halation (Film1..Film6 annular PSF, R:G:B = 1.00:0.24:0.03)
         3. Global Exposure (2^EV) + Working Gamut Matrix (Rec.709 -> AP1 / DWG / Rec.2020)
         4. Creative Look Stage: Parametric OKLab GLUT (3-6 KB) OR 1D Log Shaper -> 33³/65³ Tetrahedral .cube
         5. Display Rendering Transform (OpenDRT v1.1 / AgX / ACES 2.0 baked LUT / ICtCp)
         6. Density-Space 3-Octave Gaussian Silver-Halide Grain + TPDF Dither ([-1,1]/255) -> Hardware sRGB Swapchain
```

---

## 2. Measured `.cube` 3D LUTs & 2025–2026 Display Rendering Transforms (Subagent #1)

### 2.1 SOTA DRT Landscape
- **ACES 2.0 Output Transform (JMh / Hellwig & Fairchild 2022):** Replaces ACES 1.x cubic RRT+ODT (which caused red/blue highlight inversions). Operates in perceptual $JMh$ under locked dim-surround viewing conditions ($L_A=100\text{ cd/m}^2, Y_b=20\text{ cd/m}^2, F=0.9, c=0.59, N_c=0.9$, Helmholtz-Kohlrausch $J_{HK} = J + f(h)C^{0.587}$). **Loft strategy:** Bake offline via OCIO/CTL into `65³` (or `33³`) `.cube` (`ACEScct → sRGB/P3/PQ`) rather than iterating JMh inverse per pixel.
- **OpenDRT v1.1 (Jed Smith — MIT/open DCTL):** Look-neutral analytical real-time DRT (`stdlib/post/opendrt.wgsl`, 0 table RAM) built on Michaelis-Menten hyperbolic tonescale $f(x; s, p) = (x / (x + s))^p$ with exact peak-nit (`tn_Lp`), middle-grey (`tn_Lg`), HDR grey boost (`tn_gb`), shoulder, toe, and surround anchors, plus purity compression toward D65 white. Ideal procedural default replacing Narkowicz `aces_fit`.
- **JP2499DRT (Juan Pablo Zambrano) & AgX Punchy (Troy Sobotka):** JP2499DRT imparts organic print-like dye crosstalk out of the box (ideal baked LUT preset); AgX Punchy should receive direct linear HDR (dropping `inv_aces_fit_ch`) with `max(x, 1e-6)` safe `pow` and wide-gamut inset.
- **Kodak 2383 Print Film Emulation (PFE):** Expects **Cineon Log** density input targeting D55/D60/D65 projection with deep cyan-slate shadows, warm golden mids, soft ivory shoulder, and subtractive Beer-Lambert dye density.

### 2.2 Python-Verified 1D Shapers & Exact Gamut Matrices
All transfer functions verified $C^0/C^1$-continuous to $<10^{-6}$; matrices derived from official CIE $xy$ primaries to 8 decimal places:

- **ACEScct (SMPTE S-2016-001, AP1 Linear):** $X_{\text{brk}}=2^{-7}=0.0078125$, $Y_{\text{brk}}=0.155251141552511$, $A=10.5402377416545$, $B=0.0729055341958355$:
  $$y = \begin{cases} A x + B & x \le X_{\text{brk}} \\ (\log_2 x + 9.72) / 17.52 & x > X_{\text{brk}} \end{cases}$$
- **DaVinci Intermediate (DWG/DI v1.1):** Primaries (D65) R `(0.8000, 0.3130)`, G `(0.1682, 0.9877)`, B `(0.0790, -0.1155)`; `DI_A=0.0075`, `DI_B=7.0`, `DI_C=0.07329248`, `DI_M=10.44426855`, `LIN_CUT=0.00262409`, `LOG_CUT=0.02740668`:
  $$V = \begin{cases} (\log_2(L + \text{DI\_A}) + \text{DI\_B})\cdot \text{DI\_C} & L > \text{LIN\_CUT} \\ L \cdot \text{DI\_M} & L \le \text{LIN\_CUT} \end{cases}$$
- **Kodak Cineon Log (2383 PFE Input):** `RefWhite=685`, `RefBlack=95`, `Offset=0.0107977516132669`:
  $$V = \frac{685 + 300\log_{10}(\max(L, 0) + 0.0107977516)}{1023} \quad (L{=}0 \to 0.0929,\; L{=}0.18 \to 0.4586,\; L{=}1.0 \to 0.6710)$$
- **Exact Matrices (row-major; transpose for WGSL column-major `mat3x3f`):**
  - `Rec.709(D65) → AP1(D60, Bradford)`: `[0.61309740, 0.33952315, 0.04737945; 0.07019372, 0.91635388, 0.01345240; 0.02061559, 0.10956977, 0.86981463]`
  - `AP1(D60) → Rec.709(D65, Bradford)`: `[1.70505099, -0.62179212, -0.08325887; -0.13025642, 1.14080474, -0.01054832; -0.02400336, -0.12896898, 1.15297233]`
  - `Rec.709(D65) → DWG(D65)`: `[0.56276746, 0.32351659, 0.11371596; 0.07775464, 0.74957735, 0.17266802; 0.06466920, 0.19199869, 0.74333211]`
  - `DWG(D65) → Rec.709(D65)`: `[1.89861490, -0.79217618, -0.10643872; -0.16894879, 1.48897575, -0.32002697; -0.12153916, -0.31567585, 1.43721501]`

### 2.3 Adobe `.cube` Ordering & Sakamoto 4-Tap Tetrahedral WGSL (`stdlib/post/lut3d.{loft,wgsl}`)
- **Adobe `.cube` 1.0 ordering:** **Red varies fastest** (`idx = i_r + N * (i_g + N * i_b)`).
- **Storage layout (`0 LOC` in `crates/`):** Pack `rgba16float` into `Lut3dNodeRow { rg: u, ba: u }` (8 B/node via `pack2x16float`/`unpack2x16float`).
  - `33³` = **280.8 KiB**; `65³` = **2.10 MiB** (signed HDR-safe, zero `float32-filterable` or new `texture_3d` Rust code needed).
- **Sakamoto 6-case tetrahedral split:** Requires only **4 storage loads** (half of trilinear) and strictly preserves the neutral gray diagonal $(0,0,0)\to(1,1,1)$ (verified max affine error `8.88e-16` across 10,012 test points).
- **Permissive Measured Film LUT Sources (Never rip Resolve proprietary LUTs!):**
  1. **`JanLohse/spectral_film_lut` (MIT):** Datasheet-grounded spectral simulator generating commercially safe `33³`/`65³` `.cube` tables (incl. Kodak 2383, Vision3, slide).
  2. **ACES 2.0 Official OCIO/CTL (`aces-core`, Apache-2.0)** for master display transforms.
  3. **OpenDRT v1.1 (MIT)** & **Blender 4.x AgX (MIT/CC0-compatible)**. *(Avoid bundling copyleft CC-BY-SA `agx-emulsion` or provenance-unclear HaldCLUT packs by default.)*

---

## 3. GLUT — 3D Gaussian Lookup Tables (`CVC-Color/glut`) in Perceptual OKLab (Subagent #2)

Reference: Xue et al., *"GLUT: 3D Gaussian Lookup Table for Continuous Color Transformation"*, NeurIPS 2026 (`arXiv:2605.19889`, Apache-2.0 `github.com/CVC-Color/glut`).

### 3.1 Mathematical Formulation & Bounded GPU-Safe Extension
Instead of a rigid `33³` grid (431 KB fp32) or opaque INR, GLUT uses $N$ explicit 3D Gaussian primitives + 1 global affine (`22N + 12` floats): center $\boldsymbol{\mu}_i$, log-Cholesky covariance $\boldsymbol{\Sigma}_i = L_i L_i^\top$, opacity $o_i \in [0,1]$, local affine $(\mathbf{M}_i, \mathbf{b}_i)$, plus global $(\mathbf{G}, \mathbf{g})$.

**Loft GPU-Stabilized Residual Form (`stdlib/post/glut.wgsl`):** Pre-fold $\hat{R}_i = \sqrt{\frac{\log_2 e}{2}}\, L_i^{-1}$ and store $\log_2 o_i \le 0$. Then every exponent $s_i(\mathbf{x}) = \log_2 o_i - \|\hat{R}_i(\mathbf{x}-\boldsymbol{\mu}_i)\|_2^2 \le 0$, so $a_i(\mathbf{x}) = 2^{s_i(\mathbf{x})} \in (0, 1]$ needs **1 SFU `exp2` with zero overflow** and background weight $a_0 = 2^{\text{bg\_logit}}$ guarantees smooth OOD fallback to $f_{\text{global}}$:
$$\hat{\mathbf{y}}(\mathbf{x}) = f_{\text{global}}(\mathbf{x}) + \frac{\sum_{i=1}^N a_i(\mathbf{x})\,(\mathbf{D}_i \mathbf{x} + \tilde{\mathbf{b}}_i)}{a_0 + \sum_{i=1}^N a_i(\mathbf{x})}$$

### 3.2 Why OKLab Beats RGB for Cinema GLUTs
- RGB Gaussians couple luma and chroma, bow straight chords across blue↔purple (Abney skew), and starve dark shadows of perceptual resolution.
- **OKLab (Ottosson 2020, signed `cbrt`)** gives straight perceptual hue loci, orthogonal $(L, a, b)$, and **zero SFU ops on the inverse** (`oklab_to_linear_srgb` is pure multiplies + cubes).
- **Packing & Speed (`GlutPrim` = 96 B, 6×`vec4f`):**
  - **$N=32$:** **3.06 KB** (`137.5×` smaller than `33³` fp32 `.cube`) → 1,466 FLOPs / 36 SFU → **~0.22–0.30 ms @ 1080p** (~0.9–1.2 ms @ 4K) on Apple Silicon.
  - **$N=64$:** **6.06 KB** → 2,842 FLOPs / 68 SFU → **~0.42–0.59 ms @ 1080p**.
  - **Hybrid fast path:** Live analytical GLUT during editing via `POST /table`, optionally baked on freeze into a `33³`/`65³` `rgba16f` texture for `<0.05 ms` 4K playback.

### 3.3 Human & AI Semantic Edit Primitives (Verified OKLab Anchors)
| Semantic Colorist Note | OKLab Anchor `(L, a, b)` / `(C, h°)` | Exact Primitive Edit |
| --- | --- | --- |
| *"Deepen cool steel shadows"* | `(0.290, -0.007, -0.033)` · `h=257.6°` | $\sigma_L{=}0.14,\sigma_{ab}{=}0.045$; `b_L -= 0.035`, nudge `(b_a,b_b)` along `258°`; keep `M_{La}=M_{Lb}=0`. |
| *"Warm copper midtones"* | `(0.614, +0.051, +0.071)` · `h=54.4°` | Rotate 2×2 `(a,b)` block toward `52°` or scale chroma `1.12×`; row 0 (`L`) unchanged. |
| *"Protect emerald O(¹S) 557.7 nm airglow"* | `(0.807, -0.140, +0.069)` · `h=153.8°` | **Identity-canceling guard primitive:** $\mathbf{D}_i = \mathbf{I} - \mathbf{G},\; \mathbf{b}_i = -\mathbf{g}$ so $\hat{\mathbf{y}}(\mathbf{x}) \equiv \mathbf{x}$ inside the airglow lobe! |
| *"Protect red O(¹D) 630 nm airglow"* | `(0.650, +0.151, +0.081)` · `h=28.3°` | Identity-canceling guard at `h=28.3°`, $\sigma_{ab}=0.05$. |

### 3.4 Fast `<5 s` Offline Fitter (`tools/fit_glut.py`)
Fits any `.cube` or paired before/after frames in **1.5–4 s** on CPU/MPS:
1. Scale coordinates to $\tilde{\mathbf{x}}=(L, 3a, 3b)$ so covariance init is isotropic ($\sigma=0.15$).
2. **Stage 0 (0.02 s):** Closed-form ridge solve for global affine $(\mathbf{G}, \mathbf{g})$.
3. **Stage 1 (0.10 s):** Anchor 4–8 primitives on the neutral $L$ ramp + residual-weighted farthest-point placement for the remaining $N-K_0$ primitives + local ridge warm-start.
4. **Stage 2 (1–3.5 s):** 350–500 AdamW steps optimizing $\mathcal{L}_{\text{rec}} + 0.15\mathcal{L}_{\text{hc}} + 0.05\mathcal{L}_{\text{neutral}} + 0.08\mathcal{L}_{\text{mono}}(\partial\hat{L}/\partial L \ge 0.05,\; \det J \ge 0.05) + 0.02\mathcal{L}_{\text{smooth}} + 0.005\mathcal{R}_{\text{sparse}} + 0.002\mathcal{R}_{\text{aff}} + 0.01\mathcal{R}_{\text{cov}}$.
5. **Stage 3 (0.02 s):** Unscale, fold $\hat{R}_i$ and $\tilde{\mathbf{b}}_i$, auto-tag `role_bits`, export `POST /table` JSON + verification stats (expect **>42–48 dB** PSNR at $N=32$ and **100% $\det J > 0$**).

---

## 4. Neural LUT Literature Audit (2022–2026) & Adopt-vs-Reject Verdict (Subagent #3)

### 4.1 Verified Technical Comparison Matrix
| Model (Venue, Year) | Architecture | Params | LUT Form | Latency | Code & Weights / Legal Status |
| --- | --- | --- | --- | --- | --- |
| **Image-Adaptive 3D LUT** (TPAMI 2022) | CNN weight net + $K=3$ basis LUTs | `~593.5K` | `33³` uniform | `<2 ms` @ 4K (Titan RTX) | Open (`HuiZeng/Image-Adaptive-3DLUT`), paired FiveK sRGB. |
| **AdaInt** (CVPR 2022) | CNN + learned non-uniform intervals | `~619.7K` | `33³` adaptive | `<2 ms` @ 4K | Open (`ImCharlesY/AdaInt`), paired FiveK/PPR10K. |
| **SepLUT** (ECCV 2022) | CNN + 1D + small 3D cascade | `~120K` | 1D + 3D | `~1.2 ms` @ 4K | Open (`ImCharlesY/SepLUT`), pretrained FiveK/PPR10K. |
| **CLUT-Net** (ACM MM 2022) | Low-rank compressed basis LUT | `~278.7K` | Compressed `33³` | `<2 ms` @ 4K | Open (`Xian-Bei/CLUT`). |
| **NILUT / CNILUT** (AAAI 2024) | Coordinate MLP / SIREN | `~8.7K` (32 KB) | Implicit MLP | `47.9–75 ms` @ 1080p mobile | Open (`mv-lab/nilut`); pixel MLP slower than 3D LUT on GPU. |
| **SA-LUT** (ICCV 2025, `2506.13465`) | VGG style encoder + cross-attn context $\Gamma$ + 4D LUT | Multi-M (`~208 MB` ckpt) | `17³×2` 4D ($K{=}64$ bases) | `~62.5 ms` (16 FPS RTX 3090) | Open (`Ry3nG/SA-LUT`, CUDA `quadrilinear_cpp`, `PST50` dataset). |
| **Deep Analog** (`2608.14702`, Aug 2026) | `StyleLUTNet` (open-set residual `17³→33³`) + CDF match + `FilmAnalyzerNet` (11 params) + 3-oct grain + per-ch halation | Dual-net | Residual `33³` `.cube` | `5.2 ms` @ 1080p color path | **NO open weights** (`EtonMu/deep-analog`). **CRITICAL: U.S. Patent Pending — NO patent license / NO commercial rights!** |
| **StatLUT** (NeurIPS 2026, `2607.08227`) | `Lab-Extractor` (2304-d, 0 params) + `MR-Mapper` Transformer Seq2Seq + `H-Diffuser` DiT (8 blk, d=768) | `MR-Mapper`: `0.38M`* (`H-Diffuser`: ~60–90M est.) | Seq2Seq `16³` residual | `<50 ms` img (`<0.1 ms` apply); `~2 s` text | **CLOSED:** No public repo or weights as of Dec 2026. |

### 4.2 Two Critical Technical & Legal Audits
1. **`EtonMu/deep-analog` IP & ML Hygiene Lessons:**
   - **Legal hard stop:** Do **NOT** copy `EtonMu/deep-analog` code or patented pipeline. Implement clean-room textbook film optics instead (§7).
   - **Key ML insight (gate & residual-scale collapse):** MoE basis banks suffer softmax gate collapse onto 1 LUT; conditional residual LUTs suffer residual-scale collapse ($\Delta\text{LUT}\to 0$) if smoothness/identity regularizers are not kept strictly subordinate to reconstruction loss.
2. **`StatLUT` (`2607.08227`) Discrepancy Audit & Exact Reproduction Cost:**
   - **Parameter discrepancy:** Abstract cites `0.38M` for `MR-Mapper`, while an implementation excerpt mentions 6 Transformer decoder layers at `d=512, 8 heads` (~25–30M params). Verify exact `d_model` before budgeting.
   - **Reproduction feasibility:**
     - `Lab-Extractor` ($H_L, H_{ab}, M_{L|ab}$): **Trivial (1 day, `$0`)** — adopt immediately (upgraded to OKLab-PBR in Part 2).
     - `MR-Mapper` (self-supervised synthetic LUT pairs): **Feasible (`~$50–$200` on 1× H100/4090, or `~$5–$10` for `0.38M` narrow config)** — worth reproducing & upgrading to `PBR-StatLUT` (Part 2 §5).
     - `H-Diffuser` (text→stats DiT, 500K iters @ BS 4096 on 8× A800 ≈ 400 GPU-hrs): **Expensive (`~$720–$1,200` + 2 s/prompt latency)** — **REJECT** for Loft; LLM agents can author parametric GLUTs directly at `$0` training cost.
3. **Cinema Animation Failure Modes (Why Runtime Neural LUTs Fail Movies):**
   - Per-frame CNN weight/context prediction or per-frame CDF matching causes catastrophic **exposure/color pumping across cuts and moving silhouettes**. **Rule:** Shot-lock static LUTs/GLUTs per cut.
   - 2022–2024 LUTs are trained in display-referred sRGB (FiveK/PPR10K) and lack strict `det(J) > 0` topology constraints, causing gamut folding on HDR speculars and semantic entanglement across mismatched subjects.

---

## 5. Headless DI Scopes & Closed-Loop AI Colorist Protocol (Subagent #4)

### 5.1 How Resolve / Baselight Scopes Work & What `tools/loft_scopes.py` Outputs
Standardizes Loft on a single exact **BT.709 EOTF/luma** (`0.2126 R + 0.7152 G + 0.0722 B`, eliminating the 3 conflicting BT.601/BT.709 formulas audited across `render.rs`, `continuity.py`, and `render.cjs`) plus optional **ST 2084 PQ** (`203 nit = 58.1% PQ`, `1000 nit = 75.2% PQ`) and **OKLab** moments:

1. **RGB Parade:** Log-compressed phosphor density per column for `R, G, B` (`0–100 IRE`). Fastest diagnostic for **black-floor toe drift** (`toe_drift_b_minus_r_ire`), white-balance highlight tilt, and single-channel ember clipping.
2. **Luma Waveform:** Full-width `0–100 IRE` trace with `18%` mid-gray datum (`45.6 IRE` sRGB) and soft-rolloff vs pancake-clip detection (`>=99.2 IRE`).
3. **Rec.709 `Cb/Cr` Vectorscope:** Exact `75%` & `100%` primary/secondary targets, **`123°` Skin/Copper I-line**, **`303°` Complementary Teal/Slate axis**, and shadow/global/highlight chroma centroids (verifying clean `123° ↔ 303°` cinema color dipole). Optional `--cie` **CIE 1976 `u'v'`** chromaticity inset with Planckian blackbody curve.
4. **ARRI IRE & EL-Zone False Color:** Spatial exposure map (`<3` Purple crush, `3–10` Blue deep shadow, `38–42` Green 18% gray, `52–58` Pink hero key, `90–97` Yellow shoulder, `>=97` Red clip; or Ed Lachman 15-stop scene-linear EL Zone centered at `0 EV` neutral gray).

### 5.2 Closed-Loop AI Colorist Protocol (`Observe → Diagnose → Edit Knobs → Re-Verify`)
Runs over `loft-tools serve` (zero recompile) + `tools/loft_scopes.py` (~250 ms CPU, zero GPU lock):

| Scope Symptom (`loft_scopes.v1` JSON) | Root Cause | Bounded Loft Knob Edit (Max 1–2 Edits/Iter) |
| --- | --- | --- |
| `clip_hi_any > 1.5%` or flat `100 IRE` ceiling | Exposure hot or weak shoulder | Lower `Lens[0].x` by `0.85–0.92×` (`-0.12` to `-0.22 EV`) OR raise highlight rolloff. |
| `channel_clip_hi_pct.r >> g,b` | Saturated emitter clipping red | Raise AgX inset / bone-ivory shoulder desat; do **not** crush global exposure. |
| `toe_p02_ire < 0.5` & FG `crushed_lt3 > 25%` | Crushed digital black | Raise `toeLift` `+0.20` or `nadirFill` `+0.05`. |
| `toe_drift_b_minus_r_ire > +4.5` | Over-tinted electric-blue shadows | Lower `toeLift` `-0.20` or `zenithFill` `-0.03`. |
| `copper_line_err_deg > 12°` | Warm alloy drifts green/magenta | Rotate warm OKLab GLUT primitive toward `123°` (`h_OK ≈ 52°`). |
| `subject_background.delta_ire_p50 < 12` | Hero ship melts into backdrop | Raise `sunScale` `+10–15%` or apply Stage A ship trim; cut `broadScale` / `horizonHaze`. |
| `temporal.delta_oklab_mean_e > 0.045` | Auto-exposure or cut jump | Lock `Lens[0].x` per shot; match `mid_p50_ire` & `toe_drift_b_minus_r_ire` to hero anchor. |

**3 Quantitative Pass/Fail Gate Presets:**
- `neutral_rec709`: `clip_hi_any <= 0.5%`, FG `crushed_lt3 <= 5%`, `toe_b_minus_r ∈ [-0.8, +0.8]`, `ΔIRE_fg_bg >= 10`.
- `serenity_chiaroscuro`: `clip_hi_any <= 1.5%`, FG `crushed_lt3 <= 15%`, `toe_b_minus_r ∈ [+0.2, +2.8]`, `copper_err <= 10°`, `ΔIRE_fg_bg >= 18`, `pct_oob_100 <= 0.10%`.
- `dune_orbital`: `clip_hi_any <= 1.0%`, FG `crushed_lt3 <= 18%`, `toe_p02 ∈ [1.5, 5.5]`, `toe_b_minus_r ∈ [+0.8, +3.5]`, `ΔIRE_fg_bg >= 22`, `Δtoe_temporal <= 0.8`.

---

## 6. Two-Stage Hollywood AOV Grading vs. 2D Spatial Neural LUTs (`SA-LUT`) (Subagent #5)

### 6.1 Mathematical Commutativity Rule (Why Stage Order Is Sacred)
- **Linear operators** ($M_k L_i$: exposure EV, $3\times 3$ WB/sat matrix) commute with Monte Carlo averaging and linear à-trous denoising.
- **Non-linear operators** (CDL power/offset, lift/gamma/gain, log contrast) violate Jensen's inequality ($\mathbb{E}[f(X)] \neq f(\mathbb{E}[X])$) on noisy samples and corrupt `atrous_split`'s variance/demodulation math.
- **Rule:** Keep `trace.wgsl` + `atrous_split.wgsl` **strictly linear**; execute **Stage A** immediately *after* `atrous_split` reconstruction on premultiplied strata, and **Stage B** (shared bloom, halation, DRT, unified Show LUT, grain) strictly *without* object masks.

### 6.2 Minimal Zero-Halo AOV Extension & Edge-Case Mitigations
Route primary geometry emissions out of `CinemaKey` into `CinemaEmit` (16 B/px, `.w = w_emit`) and sky/planet misses into `CinemaBg` (16 B/px, `.w = w_bg`), plus `CinemaClass` (`w_metal, w_dielectric, w_glass, crypt_id_hash`). Conservation gives exact hero coverage $w_{\text{hero}} = 1 - w_{\text{bg}} - w_{\text{emit}}$:
$$c_k = \frac{L_k}{\max(10^{-4}, w_k)}, \qquad L_{\text{StageA}}(p) = w_{\text{hero}} G_{\text{hero}}(c_{\text{hero}}) + w_{\text{bg}} G_{\text{bg}}(c_{\text{bg}}) + w_{\text{emit}} G_{\text{emit}}(c_{\text{emit}})$$
- **Comparison vs `SA-LUT`:** Replaces `~208 MB` / `~60 ms` CUDA VGG cross-attention (which produces silhouette cutout halos & temporal shimmer on LDR pixels) with `~20–40 MB` exact multi-sample AOV strata + `0.28 MB` `33³` Show LUT at **`<0.15 ms` pure WGSL**, zero halos, 100% temporal determinism, and true linear HDR bloom wrap.
- **Edge Case 1 — `CINE_SHEET` Glass (Canopy `code==146`, Firefly Bulb `kind==1`):** Assign transmitted path's semantic ID from the *first non-sheet hit* behind the glass; tag Fresnel reflection (`saved`) with `w_glass` so exterior planet reflections stay crisp; route bulb plasma (`hit.transmitted * power * gas.rgb`) exclusively to `CinemaEmit`, keeping `CinemaKey.w` intact for `fitted-motes.wgsl`.
- **Edge Case 2 — DOF & Motion Blur:** Classify strata *per individual path sample* before accumulation (never threshold averaged ghost depths in `CinemaGeometry.w`), and run Stage A **before** `lensColor` post-DOF.
- **Edge Case 3 — Single-Owner Emission (Zero Double-Grading):** Zero primary emission in `CinemaKey`/`Diffuse`/`Glossy`; do **not** apply $G_{\text{emit}}$ to indirect bounces; share one $G_{\text{emit}}$ uniform row between `CinemaEmit` and raster spark overlays (`fitted-motes.wgsl`).

---

## 7. Physical Photochemical Film Optics (`stdlib/post/optical_film.wgsl`) (Subagent #6)

Zero extra render targets, zero extra mip passes, **0 LOC in `crates/`** — reuses `forward_film.loft`'s existing `Film0..Film8` linear HDR mip pyramid (~0.08–0.18 ms @ 1080p on Apple Silicon).

1. **Linear Exponential Base-Bounce Halation (Pre-Tonemap):**
   - Kodak Vision3 stack (top→rear): Blue → Yellow filter → Green → **Red (deepest, next to ~130 µm triacetate base + Rem-Jet)**. Breakthrough light bounces off the base and re-exposes layers with weights **`(1.00, 0.24, 0.03)`** and heavy radial exponential PSF $K(r) = \frac{1}{2\pi r_0^2} e^{-r/r_0}$.
   - **Exact annular mass decomposition on `Film1..Film6`:** Integrating $E(a,b) = (1+u_a)e^{-u_a} - (1+u_b)e^{-u_b}$ ($u=r/r_0$) over bins `[0,2,4,8,16,32,64]` px covers a `64+ px` isotropic exponential tail in **~24 `textureLoad`s**!
   - **35mm vs 65mm scale:** Fixed base thickness against 2.1× taller 65mm gate makes 65mm halation **~2.1× tighter** (`r0 = 2.8 px` vs `6.0 px` @ 900p) and `0.5–0.7×` softer.
2. **3-Octave Gaussian Silver-Halide Grain + Dye-Cloud Correlation (Post-Tonemap Density Space):**
   - Replace uniform `hash-0.5` with Irwin-Hall 3-hash Gaussian + bilinear clump interpolation across **3 octaves (`50%` fine / `33%` mid / `17%` coarse)**, scaled by resolution & format pitch.
   - **Beta density bell envelope** (vanishes cleanly at both D-min highlights and D-max blacks, peaking at lower-midtone $d \approx 0.324$):
     $$e(d) = 2.91 \cdot d^{0.55}(1-d)^{1.15}, \qquad d = \operatorname{sat}(1 - y_{\text{display}})$$
   - **82% shared luminance core + 18% per-layer dye-cloud spread** (never uncorrelated CMOS chroma snow).
3. **Anisotropic Veiling Glare, Zero-Pass MTF, Radial TCA & 24 fps Gate Weave:**
   - Keep unthresholded achromatic veiling glare (`Film2/4/6`, unit DC gain), add area-preserving `stretch` (`2.0` anamorphic) in `spread_aniso`.
   - **Zero-pass optical MTF rolloff:** Blend `0.025–0.10` of `Film1` into `sharp` pre-tonemap to soften sterile Nyquist video edges without haloing.
   - **Radial lateral CA:** `k_ca ∈ [0.0005, 0.0018]` shifting R/B `±0.5–2 px` at corners.
   - **24 fps Micro-Gate-Weave:** Quantized `floor(t*24)` low-freq pull-down + hash jitter (`σ_x = 0.5 σ_y`, Arricam `±0.035% H` / print `±0.12% H`) with `1.003×` overscan guard.

### Calibrated Format Presets (`OpticalFilmParams`)
| Format Preset | `halation (str, thr, r0, scale)` | `lens (glare, aniso, mtf, ca)` | `emulsion (amp, pitch, chroma, weave)` |
| --- | --- | --- | --- |
| **35mm Vision3 250D (Spherical)** | `(0.30, 1.00, 6.0, 1.0)` | `(0.119, 1.0, 0.060, 0.0009)` | `(0.018, 1.15, 0.18, 0.00035)` |
| **35mm Vision3 500T (Anamorphic 2×)** | `(0.45, 0.85, 7.5, 1.0)` | `(0.150, 2.0, 0.100, 0.0014)` | `(0.030, 1.30, 0.22, 0.00060)` |
| **65mm Vision3 250D (IMAX-Style)** | `(0.14, 1.25, 2.8, 1.0)` | `(0.095, 1.0, 0.025, 0.0004)` | `(0.009, 0.65, 0.14, 0.00018)` |
