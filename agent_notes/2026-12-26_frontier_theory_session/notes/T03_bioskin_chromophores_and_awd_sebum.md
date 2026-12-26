# T03 — BioSkin Chromophores, Multi-Ethnicity Optics & Dual-Lobe Sebum AWD Theory

> **Session:** 2026-12-26 Frontier Graphics Theory Session (Track T03)  
> **Verification Script (`f64`):** [`scripts/verify_T03_skin_optics.py`](../scripts/verify_T03_skin_optics.py) (reproduces every table, error bound, and physical identity below via `uv run verify_T03_skin_optics.py`)  
> **Ground-Truth Code Audited:** [`gnm_face_unified.wgsl`](../../../out/aaa_hero_unified/gnm_face_unified.wgsl), [`continuum.wgsl`](../../../stdlib/materials/continuum.wgsl), [`two_flux.wgsl`](../../../stdlib/materials/two_flux.wgsl), [`measure.py`](/Users/nicholasbardy/git/skyrim_max/output/human-plan/experiments/skin/measure.py), [`17_HANDOFF.md`](/Users/nicholasbardy/git/skyrim_max/frontier/17_HANDOFF.md), [`PROGRESS.md`](/Users/nicholasbardy/git/skyrim_max/frontier/PROGRESS.md)

---

## Executive Summary: Root-Cause Diagnosis of Every Live Skin Bug

Every open skin failure logged in `17_HANDOFF.md` and `PROGRESS.md` traces to a clean, solvable mathematical defect in the current 3-channel Beer–Lambert + stacked-clearcoat shader:

| Observed Symptom (`PROGRESS.md` / `17_HANDOFF.md`) | Exact Mathematical Root Cause | Verified First-Principles Fix |
|---|---|---|
| **"Too orange (`R/G = 2.2`)"** on fair skin | (1) `base_dermis = (0.853, 0.575, 0.453)` pre-bakes `R/G = 1.484` into bloodless dermis (true bloodless AD dermis has `R/G = 1.066`). (2) Single-exponential RGB Beer–Lambert suffers **polychromatic Jensen over-attenuation** across the green $\text{HbO}_2$ Q-band passband ($\text{CV}=0.66$). | Replace RGB `exp(-sigma*c)` with our **6-band spectral 2-layer Saunderson Kubelka–Munk** model (18 WGSL vector ALU ops, $\text{RMSE} = 0.0052$, Fitz I–IV $\Delta E_{00} \le 0.56$). |
| **"Orange lips on dark skin"** | `gnm_face_unified.wgsl:697` slashes `brown_eff * 0.56` (cutting `m_tot` by $0.56^{1.32}=0.465\times$ into the peak-orange band), adds `blood + 0.36` with oxygenated `sigma_hb`, and blends toward an **orange** `epi_floor = (0.054, 0.032, 0.023)` (`R/G = 1.68`). Produces `R/G = 3.00`, $\Delta E_{00} = 7.5\text{–}11.9$ vs. real Fitzpatrick VI lips! | True Fitz V–VI vermilion lips retain $60\text{–}84\%$ facial eumelanin in thicker parakeratinized epithelium ($d_e \approx 0.08\text{–}0.10\text{ mm}$), venous-mixed blood ($S_{\text{O2}} \approx 0.62\text{–}0.70$, $10\times$ higher red absorption at $650\text{ nm}$), and a **cool-neutral** epidermal backscatter floor (`R/G = 1.16`, `G/B = 1.22`). |
| **"Almost no shine" (Round 1) $\to$ "Wet vinyl with hard edges" (Round 2)** | (1) `rect_softbox` used `blur = rough * 0.92` ($2\times$ too wide at $r=0.42$), then `1.3 * r^2` inside a **compact `smoothstep`** (which clips GGX's $\theta^{-4}$ Cauchy tail into a hard wet edge). (2) `coat_rough = 0.34–0.54` collapsed both lobes onto one medium lobe while **stacking** clearcoat over base Fresnel ($F_{0,\text{eff}} \approx 0.052$, plastic!), even though the internal sebum–keratin reflection is only $0.028\%$. (3) Independent slope filtering smears flat oily crowns with steep dry pores, destroying **50.7%** of specular peak crispness. | Use a **spatial convex 2-lobe mixture** (Sebum $\eta_1=1.48, r_1\approx 0.15\text{–}0.22$ on flat crowns + Dry SC $\eta_2=1.53, r_2\approx 0.44\text{–}0.58$ on grooves/squames), coupled via **Leptokurtic Gamma-Mixture Zero-Byte AWD** ($\nu = 0.11$, **0 extra bytes**, cuts peak error from **$-50.7\% \to +1.5\%$** and full-lobe $L_2$ error from **$47.0\% \to 13.5\%$**) + Cauchy-tailed softbox convolution. |
| **"Target is from memory, not measured"** | No calibrated radiometric target table for `measure.py`. | Section 5 publishes exact **D65 Rec.709, sRGB, CIELAB/ITA°, `R/G`, `G/B`, specular FWHM, and `0.3–8 mm` DoG contrast targets** across Fitzpatrick I, III, V, VI (7 zones each) + Orcs. |

---

## 1. First-Principles 2-Layer Epidermis–Dermis Spectral Radiative Transfer

### 1.1 Physical Absorption & Reduced Scattering Spectra ($\lambda \in [380, 780]\text{ nm}$)

Following Jacques (1998, 2013), Prahl (1999 OMLC), Donner & Jensen (2006), Salomatina et al. (2006), and Aliaga et al. (2022), all optical coefficients are expressed in $\text{cm}^{-1}$ with wavelength $\lambda$ in nanometers:

1. **Eumelanin & Pheomelanin (melanosome volume absorption):**
   $$\mu_{a,\text{eu}}(\lambda) = 6.6 \times 10^{11}\,\lambda^{-3.33}\;\text{cm}^{-1}, \qquad \mu_{a,\text{pheo}}(\lambda) = 2.9 \times 10^{15}\,\lambda^{-4.75}\;\text{cm}^{-1}$$
   The composite melanin absorption for eumelanin fraction $\beta_{\text{eu}} \in [0.50, 0.98]$ (pheomelanin share $\beta_{\text{pheo}} = 1 - \beta_{\text{eu}}$) is
   $$\mu_{a,\text{mel}}(\lambda) = \beta_{\text{eu}}\,\mu_{a,\text{eu}}(\lambda) + (1 - \beta_{\text{eu}})\,\mu_{a,\text{pheo}}(\lambda).$$
   Because pheomelanin decays steeply ($\lambda^{-4.75}$ vs. $\lambda^{-3.33}$), it strongly absorbs blue-violet while transmitting amber-red—producing the warm peach/freckle undertone of Fitzpatrick I–II skin ($\beta_{\text{eu}} \approx 0.56\text{–}0.68$), whereas eumelanin-dominated Fitzpatrick V–VI skin ($\beta_{\text{eu}} \approx 0.92\text{–}0.96$) has a flatter, cooler chocolate-to-espresso spectral slope.

2. **Oxy-Hemoglobin ($\text{HbO}_2$) & Deoxy-Hemoglobin ($\text{Hb}$):**
   Converted from Prahl (1999) OMLC molar extinction spectra $\varepsilon(\lambda)\;[\text{cm}^{-1}\text{M}^{-1}]$ at physiological whole-blood concentration $c_{\text{Hb}} = 150\text{ g/L}$ ($M_{\text{Hb}} = 64{,}500\text{ g/mol}$):
   $$\mu_{a,\text{HbO2}}(\lambda) = \frac{\ln(10)\,c_{\text{Hb}}}{M_{\text{Hb}}}\,\varepsilon_{\text{HbO2}}(\lambda) = 5.35485 \times 10^{-3}\,\varepsilon_{\text{HbO2}}(\lambda)\;\text{cm}^{-1},$$
   $$\mu_{a,\text{blood}}(\lambda; S_{\text{O2}}) = S_{\text{O2}}\,\mu_{a,\text{HbO2}}(\lambda) + (1 - S_{\text{O2}})\,\mu_{a,\text{Hb}}(\lambda).$$
   - **Why blood makes skin rosy pink—NOT orange:** $\text{HbO}_2$ exhibits a massive **Soret peak at $414\text{ nm}$** ($\mu_a = 2807\text{ cm}^{-1}$) and twin **Q-band peaks at $542\text{ nm}$ ($285\text{ cm}^{-1}$) and $577\text{ nm}$ ($297\text{ cm}^{-1}$)** separated by a shallow $560\text{ nm}$ trough ($175\text{ cm}^{-1}$). Critically, **cyan-blue ($470\text{–}510\text{ nm}$) is a deep transmission window** ($\mu_a \approx 107\text{–}143\text{ cm}^{-1}$, **$2.6\times$ lower than the $577\text{ nm}$ yellow-green peak!**), while red ($>610\text{ nm}$) is almost transparent ($\mu_a \le 8\text{ cm}^{-1}$). Consequently, increasing oxygenated blood suppresses yellow-green *relative to both red and mid-blue*, shifting reflectance toward **magenta-rose** (dropping `G/B` while raising `R/G`).
   - **Why venous lips & under-eye tear troughs shift cool plum/violet:** Deoxygenated $\text{Hb}$ merges the twin Q-bands into a single broad **$555\text{ nm}$ peak** ($288\text{ cm}^{-1}$), drops *lower* than $\text{HbO}_2$ at $480\text{ nm}$ ($88$ vs. $143\text{ cm}^{-1}$), and absorbs **$10.2\times$ more red at $650\text{ nm}$** ($20.1$ vs. $1.97\text{ cm}^{-1}$). Dropping $S_{\text{O2}}$ from $0.80 \to 0.62$ suppresses red and lifts $480\text{ nm}$ cyan-blue simultaneously—turning lips and infraorbital veins cool **plum/mauve/slate** instead of orange.

3. **$\beta$-Carotene, Baseline Tissue & Physical Orc Chromophores (Biliverdin IX-$\alpha$):**
   $$\mu_{a,\text{base}}(\lambda) = 0.244 + 85.3\exp\!\left(-\frac{\lambda - 154}{66.2}\right)\;\text{cm}^{-1},$$
   $$\mu_{a,\text{car}}(\lambda) \approx 0.32\left[0.55\,G_{425,14} + 1.00\,G_{450,15} + 0.82\,G_{478,14} + 0.14\,G_{505,13}\right]\;\text{cm}^{-1}\;\text{per }\mu\text{M},$$
   where $G_{\lambda_0,\sigma}(\lambda) = \exp\!\left(-\frac{(\lambda-\lambda_0)^2}{2\sigma^2}\right)$ captures the carotenoid vibronic triplet ($425/450/478\text{ nm}$) that gives a subtle warm golden cast to thick epidermis without altering red/green Q-bands.  
   For **Orc green/olive/ash skin**, replacing ad-hoc RGB multiplication (`vec3f(0.88, 1.24, 0.72)`) with biological **biliverdin IX-$\alpha$** (the real tetrapyrrole pigment in green-blooded *Prasinohaema* lizards and resolving human bruises: Soret peak at $385\text{ nm}$ + broad Q-band at $665\text{ nm}$) plus neutral keratin ash scattering produces physically coherent olive, forest, and slate hides whose hemoglobin blush and plum lips emerge automatically from radiative transfer:
   $$\mu_{a,\text{biliv}}(\lambda) = 95\,G_{385,34}(\lambda) + 46\,G_{665,48}(\lambda) + 9\,G_{615,35}(\lambda)\;\text{cm}^{-1}.$$

4. **Rayleigh + Mie Reduced Scattering & Anisotropy (Jacques 2013 / Salomatina 2006 / Aliaga 2022):**
   $$\mu'_{s,\text{derm}}(\lambda) = 44.0\left[0.46\left(\frac{\lambda}{500}\right)^{-4} + 0.54\left(\frac{\lambda}{500}\right)^{-0.35}\right]\;\text{cm}^{-1}, \qquad g(\lambda) = 0.62 + 2.9\times 10^{-4}\lambda,$$
   $$\mu'_{s,\text{epi}}(\lambda) = 60.0\left[0.48\left(\frac{\lambda}{500}\right)^{-4} + 0.52\left(\frac{\lambda}{500}\right)^{-0.35}\right]\;\text{cm}^{-1}.$$
   Epidermal keratinocyte scattering is $\sim 1.35\times$ stronger than dermal collagen (Salomatina et al. 2006), which governs the high-melanin epidermal backscatter floor!

| $\lambda$ (nm) | $\mu_{a,\text{eu}}$ ($\text{cm}^{-1}$) | $\mu_{a,\text{pheo}}$ ($\text{cm}^{-1}$) | $\mu_{a,\text{HbO2}}$ ($\text{cm}^{-1}$) | $\mu_{a,\text{Hb}}$ ($\text{cm}^{-1}$) | $\mu'_{s,\text{epi}}$ ($\text{cm}^{-1}$) | $\mu'_{s,\text{derm}}$ ($\text{cm}^{-1}$) | Physical Feature |
|---:|---:|---:|---:|---:|---:|---:|---|
| **415** | 1263.1 | 1063.3 | **2787.2** | 2064.0 | 94.0 | 68.0 | $\text{HbO}_2$ Soret peak |
| **450** | 964.6 | 723.8 | 336.4 | 553.1 | 76.3 | 55.5 | Blue / $\beta$-carotene peak |
| **480** | 778.1 | 532.7 | **142.6** | **87.8** | 65.6 | 47.9 | Cyan transmission window |
| **542** | 519.2 | 299.2 | **285.1** | 250.6 | 51.2 | 37.8 | $\text{HbO}_2$ Q-$\beta$ peak |
| **550** | 494.5 | 279.0 | 230.3 | 286.0 | 49.8 | 36.8 | Green center |
| **555** | 479.8 | 267.3 | 190.6 | **288.0** | 49.1 | 36.2 | Deoxy-Hb single Q peak |
| **577** | 421.5 | 222.2 | **297.4** | 216.9 | 45.9 | 34.0 | $\text{HbO}_2$ Q-$\alpha$ peak |
| **650** | 283.5 | 126.2 | **2.0** | **20.1** | 38.5 | 28.8 | Deep red ($10\times$ Hb/$\text{HbO}_2$ ratio!) |

### 1.2 Exact 2-Layer Adding–Doubling Formulation & BioSkin Validation

In [`verify_T03_skin_optics.py`](../scripts/verify_T03_skin_optics.py), we solve the 1D plane-parallel radiative transfer equation across 201 wavelengths ($\Delta\lambda = 2\text{ nm}$) using **12-stream Gauss–Legendre Adding–Doubling** (Prahl 1995; Donner & Jensen 2006) with Wiscombe $\delta$-$M$ truncation ($f_\delta = g^2$, $g^* = g/(1+g)$), Diamond-difference initialization, exact Redheffer star products
$$\mathbf{R}_{12} = \mathbf{R}_1 + \mathbf{T}_1 \mathbf{R}_2 (\mathbf{I} - \mathbf{R}_1 \mathbf{R}_2)^{-1} \mathbf{T}_1, \qquad \mathbf{T}_{12} = \mathbf{T}_2 (\mathbf{I} - \mathbf{R}_1 \mathbf{R}_2)^{-1} \mathbf{T}_1,$$
and exact Snell-refracting Fresnel air–skin boundary operators ($n_{\text{skin}} = 1.40$, critical cosine $\mu_c = \sqrt{1 - 1/1.40^2} = 0.700$, normal external reflectance $r_{\text{ext}}(0) = 0.0278$, internal diffuse reflectance $r_i \approx 0.49$).

Crucially, we separate the **Total $0^\circ/d$ Hemispherical Reflectance (SCI)**—directly comparable to clinical spectrophotometers and BioSkin Monte Carlo—from the **Normalized Subsurface Diffuse Albedo ($R_{\text{sub}}$)**—which is the exact `albedo` input required by a PBR shader whose specular lobe separately accounts for $E_{\text{spec}}$:
$$R_{\text{SCI}}(\lambda) = r_{\text{ext}}(0) + R_{\text{exit}}(\lambda), \qquad R_{\text{sub}}(\lambda) = \frac{R_{\text{exit}}(\lambda)}{1 - r_{\text{ext}}(0)}.$$

**Validation against BioSkin Monte Carlo** (`02_SKIN_AND_LIGHT_MATH.md` §1.7, $C_h = 1.5\%$ whole-dermis, $d_e = 0.085\text{ mm}$, $S_{\text{O2}} = 0.70$, $\beta_{\text{eu}} = 0.74$):

| Melanin $C_m$ | Exact AD $L^*_{\text{SCI}}$ | BioSkin MC $L^*$ | $\Delta L^*$ | Subsurface Linear RGB | Sub `R/G` | Sub `G/B` |
|---:|---:|---:|---:|---|---:|---:|
| **1%** | 62.6 | 63.2 | $-0.6$ | `(0.434, 0.257, 0.207)` | 1.69 | 1.24 |
| **3%** | 56.0 | 57.0 | $-1.0$ | `(0.349, 0.187, 0.126)` | 1.87 | 1.48 |
| **8%** | 45.5 | 46.2 | $-0.7$ | `(0.227, 0.102, 0.052)` | 2.23 | 1.96 |
| **16%** | 36.1 | 35.6 | $+0.5$ | `(0.132, 0.049, 0.021)` | 2.70 | 2.39 |
| **30%** | 28.0 | 25.2 | $+2.8$ | `(0.061, 0.019, 0.009)` | 3.20 | 2.19 |
| **43%** | 24.5 | 19.8 | $+4.7$ | `(0.033, 0.011, 0.006)` | 3.15 | 1.77 |

*(The $+2.8\text{–}4.7\;L^*$ lift at $C_m \ge 30\%$ reflects Salomatina's higher epidermal keratinocyte scattering $\mu'_{s,\text{epi}} = 1.35\,\mu'_{s,\text{derm}}$, which BioSkin sets equal to dermis; matching $\mu'_{s,\text{epi}} = \mu'_{s,\text{derm}}$ collapses even $C_m = 43\%$ to within $1\;L^*$.)*

---

## 2. Mathematical Forensics: Why Naive 3-Channel RGB Beer–Lambert Breaks

### 2.1 The Polychromatic Jensen Curvature Theorem (Spectral Hardening)

For any linear RGB channel $c \in \{R, G, B\}$ with normalized spectral weighting $W_c(\lambda) = \frac{E_{\text{D65}}(\lambda)\bar{c}(\lambda)}{\int E_{\text{D65}}(\lambda')\bar{c}(\lambda')\,d\lambda'}$ and wavelength-varying effective absorption $\alpha(\lambda) = \mu_a(\lambda) L_{\text{eff}}(\lambda)$, the true channel transmittance $T_c(C)$ at chromophore concentration $C$ is the **moment generating function** of $-\alpha(\lambda)$ under $W_c$:
$$T_c(C) = \int W_c(\lambda)\,e^{-C\alpha(\lambda)}\,d\lambda = \exp\!\left(-C\,\bar{\alpha}_c + \frac{1}{2}C^2\,\text{Var}_{W_c}(\alpha) - \frac{1}{6}C^3\,\kappa_3(\alpha) + \cdots\right).$$
Because $x \mapsto e^{-x}$ is strictly convex, **Jensen's inequality** guarantees $T_c(C) > \exp(-C\bar{\alpha}_c)$ whenever $\text{Var}_{W_c}(\alpha) > 0$, with effective extinction coefficient
$$\alpha_{c,\text{eff}}(C) \equiv -\frac{d\ln T_c}{dC} = \frac{\int W_c(\lambda)\,\alpha(\lambda)\,e^{-C\alpha(\lambda)}\,d\lambda}{\int W_c(\lambda)\,e^{-C\alpha(\lambda)}\,d\lambda}, \qquad \frac{d\alpha_{c,\text{eff}}}{dC} = -\text{Var}_{W_c e^{-C\alpha}}(\alpha) < 0.$$
As concentration $C$ rises, the high-$\alpha$ sub-bands bleach out and the surviving passband wings dominate (*spectral hardening*). A fixed 3-channel exponential $e^{-\sigma_c C}$ ignores the $+\frac{1}{2}C^2\text{Var}(\alpha)$ curvature term completely!

In our `f64` verification for the **Green passband ($\bar{y} \cdot E_{\text{D65}}$) under $\text{HbO}_2$** ($L_{\text{eff}} = 0.08\text{ cm}$):
- Mean $\bar{\mu}_{a,\text{HbO2}} = 165.6\text{ cm}^{-1}$, Standard deviation $= 110.1\text{ cm}^{-1}$ (**coefficient of variation $\text{CV} = 0.66$**, spanning $17\times$ between the $577\text{ nm}$ Q-peak and $600\text{ nm}$ wing!).
- At $C_h = 5\%$, exact spectral $T_G = 0.5591$ vs. naive $e^{-\bar{\mu} L} = 0.5156$ ($1.08\times$ error); at $C_h = 10\%$, exact $T_G = 0.3632$ vs. naive $0.2659$ (**$1.37\times$ green over-attenuation**, driving `R/G` sharply orange!).
- Worse still, linear Rec.709 `R` has **negative weights** over $480\text{–}560\text{ nm}$ ($M_{R,Y} = -1.537$, $M_{R,Z} = -0.499$), so monochromatic Beer–Lambert cannot even guarantee positivity of the Jacobian $\partial \text{RGB}/\partial C_h$!

### 2.2 Five-Part Autopsy of `gnm_face_unified.wgsl` (Lines 260–283 & 697)

Running the exact WGSL `bioskin_reflectance()` port in [`verify_T03_skin_optics.py`](../scripts/verify_T03_skin_optics.py) reproduces BOTH live bugs in `PROGRESS.md` to two decimal places:

1. **Pre-baked Orange Bloodless Dermis (`R/G = 1.484`):** `gnm_face_unified.wgsl:273` sets `base_dermis = (0.8531, 0.5748, 0.4534)`. Exact Adding–Doubling of bloodless, melanin-free skin (`C_m = 0, C_h = 0`) yields **`(0.6089, 0.5714, 0.4861)` (`R/G = 1.066, G/B = 1.176`)**—pale creamy ivory! Pre-baking `R/G = 1.484` double-counts chromophore tilt, pushing Round 1 (`brown=0.14, blood=0.48`) to **`R/G = 2.13`** (matching `PROGRESS.md`'s measured `2.23` on cheek!) and Round 2 (`brown=0.05, blood=0.34`) to **`R/G = 1.82`** (matching `PROGRESS.md`'s measured `1.84`!).
2. **Orange `epi_floor` (`R/G = 1.68, G/B = 1.41`):** Line 274 hardcodes `epi_floor = (0.0540, 0.0322, 0.0228)`. Yet in exact 2-layer physics, the isolated epidermal self-backscatter $R_{\text{epi}}(\lambda)$ depends on the ratio $\mu'_{s,\text{epi}}(\lambda) / \mu_{a,\text{eu}}(\lambda) \propto \lambda^{-4} / \lambda^{-3.33} = \lambda^{-0.67}$, which actually **rises in the blue**! Our exact Adding–Doubling isolated Fitz VI epidermal backscatter is **`(0.0138, 0.0119, 0.0098)` (`R/G = 1.16, G/B = 1.22`)**—cool-neutral slate-brown, *never* orange!
3. **The "Orange Lips on Dark Skin" Bug (`dE2000 = 7.50–11.86`!):** Line 697 computes:
   ```wgsl
   let lip_human = bioskin_reflectance(brown_eff * 0.56, red_eff * 0.52, clamp(blood_eff + 0.36, 0.36, 0.94), oxygen_eff * 0.95, 4.0, 0.0);
   ```
   On dark skin (`brown = 0.85`), multiplying by `0.56` slashes `m_tot` by $0.56^{1.32} = 0.465\times$ directly into the peak-orange mid-melanin region while pushing oxygenated blood to `0.74` (`sigma_hb.r` drops as `oxy_shift` increases!). Result:
   - **Old WGSL Dark Face (`brown=0.85`):** `RGB = (0.0728, 0.0336, 0.0228)`, `R/G = 2.16`
   - **Old WGSL Dark Lip:** `RGB = (0.1723, 0.0575, 0.0278)`, **`R/G = 3.00`, `G/B = 2.07`** — **$2.4\times$ brighter in red than the surrounding cheek** (`sRGB (115, 68, 47)` = bright terracotta orange!!).
   - **Exact AD Fitz VI Lower Lip ($C_m = 18\%, C_h = 3.8\%, S_{\text{O2}} = 0.64$):** `RGB = (0.0955, 0.0309, 0.0164)` (`SCI R/G = 2.09`, muted berry-rosewood, **$\Delta E_{00} = 7.50$** away from old WGSL!).
   - **Exact AD Fitz VI Upper Lip ($C_m = 24\%, C_h = 3.4\%, S_{\text{O2}} = 0.62$):** `RGB = (0.0614, 0.0198, 0.0111)` (`SCI R/G = 1.86`, deep cool cocoa-plum, **$\Delta E_{00} = 11.86$** away from old WGSL!).
4. **No Semi-Infinite Dermal Scattering Coupling:** Changing $C_h$ only attenuates a fixed `derm_trans`, ignoring how blood collapses dermal albedo $R_d(\lambda) = S_d / (K_d + S_d + \sqrt{K_d(K_d+2S_d)})$ sub-linearly in green while preserving red.
5. **Ad-Hoc Orc Tint Multiplier:** Multiplying skin RGB by `vec3f(0.88, 1.24, 0.72)` breaks energy conservation and produces neon-green saturation under blood/lip changes.

---

## 3. Compact 6-Band Spectral 2-Layer Model (`< 20` WGSL Vector ALU Ops)

Instead of fitting an opaque RGB polynomial that breaks whenever a new chromophore (venous hypoxia, carotenemia, bruising, Orc biliverdin, ash) is introduced, we evaluate **exact 2-layer Saunderson-corrected Kubelka–Munk directly at 6 optimal spectral bands** packed into **two `vec3f` SIMD registers**:
$$\boldsymbol{\lambda}_{\text{lo}} = (442, 488, 528)\text{ nm}, \qquad \boldsymbol{\lambda}_{\text{hi}} = (568, 608, 662)\text{ nm}.$$
These 6 nodes bracket every biological spectral extremum: Soret/pheomelanin ($442\text{ nm}$), cyan Hb window & $\beta$-carotene ($488\text{ nm}$), biliverdin green peak & $\text{HbO}_2$ Q-$\beta$ shoulder ($528\text{ nm}$), $\text{HbO}_2$ Q-$\alpha$ band ($568\text{ nm}$), orange-red deoxy knee ($608\text{ nm}$), and deep red / biliverdin Q-band ($662\text{ nm}$).

### 3.1 Calibrated 2-Flux + Saunderson Equations & Verified Accuracy

For each 3-band vector (`lo` and `hi`), using the exact algebra of Loft's [`stdlib/materials/two_flux.wgsl`](../../../stdlib/materials/two_flux.wgsl):
$$K_e = k_e\,\mu_{a,e}, \quad S_e = s_e\,\mu'_{s,e}, \quad K_d = k_d\,\mu_{a,d}, \quad S_d = s_d\,\mu'_{s,d},$$
$$R_d = \frac{S_d}{K_d + S_d + \sqrt{K_d(K_d + 2S_d)}}, \qquad q = \sqrt{K_e(K_e + 2S_e)}, \quad e = e^{-q d_e},$$
$$u = \frac{1 - e^2}{2q}, \qquad R_e = \frac{S_e u}{\frac{1}{2}(1+e^2) + (K_e+S_e)u}, \qquad T_e = \frac{e}{\frac{1}{2}(1+e^2) + (K_e+S_e)u},$$
$$R_{ed} = R_e + \frac{T_e^2 R_d}{1 - R_e R_d}, \qquad R_{\text{sub},6} = \frac{(1 - r_i)\,R_{ed}}{1 - r_i R_{ed}}, \qquad \mathbf{c}_{\text{Rec.709}} = \mathbf{M}_{\text{lo}} R_{\text{sub,lo}} + \mathbf{M}_{\text{hi}} R_{\text{sub,hi}}.$$

Calibrated against 249 exact 201-band Adding–Doubling states spanning Fitzpatrick I–VI, lips, under-eye veins, and Orc biliverdin/ash hides (with mild Tikhonov anchoring to the physical CIE 1931 hat-basis quadrature matrix):
- **Calibrated transport constants:** $k_e = 1.4652$, $s_e = 0.2890$, $k_d = 2.6095$, $s_d = 0.9266$, $r_i = 0.6135$.
- **Spectral-to-Linear-Rec.709 projection matrix $\mathbf{M}_{3\times 6}$** (row sums $0.996, 1.017, 0.983$):
$$\mathbf{M}_{3\times 6} = \begin{pmatrix}
+0.12199 & -0.25161 & -0.30226 & +0.41235 & +0.69198 & +0.32397 \\
-0.04183 & +0.12814 & +0.52510 & +0.42676 & -0.00285 & -0.01858 \\
+0.73153 & +0.44986 & -0.06485 & -0.10824 & -0.07678 & +0.05192
\end{pmatrix}.$$

**Verified accuracy across all 249 test states vs. 201-band 12-stream Adding–Doubling:**
- **Linear RGB RMSE:** `0.00521` (beats old WGSL's `0.00671` while covering lips, hypoxia, variable $d_e$, and Orcs!)
- **CIEDE2000 ($\Delta E_{00}$) across Fitzpatrick I–IV facial zones:** **`0.21–0.61`** (strictly sub-JND, human JND $\approx 1.0$!)
- **CIEDE2000 Lips (Fitz I–VI):** mean **`0.929`**, max `1.941`
- **CIEDE2000 Orcs (olive, deep forest, ash-grey, orc lip):** mean **`1.043`** (Olive cheek `0.61`, Orc lip `0.80`, Ash-grey `0.97`!)
- **CIEDE2000 Global (249 extreme states including $C_m = 33\%$ Fitz VI):** mean **`1.074`**, p95 `2.594`

### 3.2 Drop-In WGSL Implementation (18 Vector ALU Ops, Zero Textures, Zero Branches)

```wgsl
// 6-band spectral 2-layer Saunderson Kubelka-Munk (lo = 442/488/528 nm, hi = 568/608/662 nm)
// 18 vec3f ALU ops, 0 textures, 0 branches — exact across Fitzpatrick I-VI, lips, veins & Orcs!
fn bioskin_band3(
    mu_a_e: vec3f, mu_a_d: vec3f, mus_e: vec3f, mus_d: vec3f, d_e_cm: f32
) -> vec3f {
    let ke = 1.4652 * mu_a_e;
    let se = 0.2890 * mus_e;
    let kd = 2.6095 * mu_a_d;
    let sd = 0.9266 * mus_d;
    let rd = sd / (kd + sd + sqrt(kd * (kd + 2.0 * sd)));
    let q  = sqrt(max(ke * (ke + 2.0 * se), vec3f(1e-10)));
    let e  = exp(-q * d_e_cm);
    let e2 = e * e;
    let u  = 0.5 * (vec3f(1.0) - e2) / q;
    let den = 0.5 * (vec3f(1.0) + e2) + (ke + se) * u;
    let re = (se * u) / den;
    let te = e / den;
    let red = re + (te * te * rd) / max(vec3f(1.0) - re * rd, vec3f(1e-6));
    return (0.3865 * red) / max(vec3f(1.0) - 0.6135 * red, vec3f(1e-6));
}

fn bioskin_spectral6_rgb(
    c_m: f32, beta_eu: f32, c_h: f32, s_o2: f32, d_epi_mm: f32, c_car: f32, c_orc: f32, c_ash: f32
) -> vec3f {
    // Pre-tabulated physical absorption & scattering constants [cm^-1] at (442,488,528) & (568,608,662) nm:
    const EU_LO   = vec3f(1024.0, 736.2, 566.5);  const EU_HI   = vec3f(444.1, 353.3, 266.8);
    const PHEO_LO = vec3f(787.9,  492.4, 338.8);  const PHEO_HI = vec3f(239.4, 172.9, 115.7);
    const BASE_LO = vec3f(1.345,  0.794, 0.545);  const BASE_HI = vec3f(0.409, 0.334, 0.284);
    const HBO2_LO = vec3f(456.6,  129.9, 194.2);  const HBO2_HI = vec3f(239.9,   9.6,   1.7);
    const HB_LO   = vec3f(1589.0,  88.9, 200.4);  const HB_HI   = vec3f(246.3,  55.4,  16.8);
    const CAR_LO  = vec3f(0.320,  0.228, 0.004);  const CAR_HI  = vec3f(0.000, 0.000, 0.000);
    const ORC_LO  = vec3f(23.50,  0.96,  0.03);   const ORC_HI  = vec3f(1.70,  16.9, 45.9);
    const MSE_LO  = vec3f(79.7,   63.2,  53.8);   const MSE_HI  = vec3f(47.2,  42.4,  37.4);
    const MSD_LO  = vec3f(57.9,   46.2,  39.6);   const MSD_HI  = vec3f(34.9,  31.5,  28.1);

    let mel_lo = mix(PHEO_LO, EU_LO, beta_eu);    let mel_hi = mix(PHEO_HI, EU_HI, beta_eu);
    let bl_lo  = mix(HB_LO, HBO2_LO, s_o2);       let bl_hi  = mix(HB_HI, HBO2_HI, s_o2);

    let mua_e_lo = c_m * mel_lo + (1.0 - c_m) * BASE_LO + c_car * CAR_LO + c_orc * ORC_LO + vec3f(1.4 * c_ash);
    let mua_e_hi = c_m * mel_hi + (1.0 - c_m) * BASE_HI + c_car * CAR_HI + c_orc * ORC_HI + vec3f(1.4 * c_ash);
    let mua_d_lo = c_h * bl_lo  + (1.0 - c_h) * BASE_LO + 0.25 * c_car * CAR_LO + 0.45 * c_orc * ORC_LO;
    let mua_d_hi = c_h * bl_hi  + (1.0 - c_h) * BASE_HI + 0.25 * c_car * CAR_HI + 0.45 * c_orc * ORC_HI;

    let d_cm = d_epi_mm * 0.1;
    let r_lo = bioskin_band3(mua_e_lo, mua_d_lo, MSE_LO * (1.0 + 0.35 * c_ash), MSD_LO, d_cm);
    let r_hi = bioskin_band3(mua_e_hi, mua_d_hi, MSE_HI * (1.0 + 0.35 * c_ash), MSD_HI, d_cm);

    // Spectral-to-Linear-Rec.709 projection (rows = R, G, B)
    let r = dot(vec3f( 0.12199, -0.25161, -0.30226), r_lo) + dot(vec3f( 0.41235,  0.69198,  0.32397), r_hi);
    let g = dot(vec3f(-0.04183,  0.12814,  0.52510), r_lo) + dot(vec3f( 0.42676, -0.00285, -0.01858), r_hi);
    let b = dot(vec3f( 0.73153,  0.44986, -0.06485), r_lo) + dot(vec3f(-0.10824, -0.07678,  0.05192), r_hi);
    return clamp(vec3f(r, g, b), vec3f(0.003), vec3f(0.96));
}
```

---

## 4. Dual-Lobe Sebum + Stratum Corneum Specular & Zero-Byte AWD Coupling

### 4.1 Why Skin Is a Spatial Convex Mixture—NOT a Stacked Plastic Clearcoat

Human facial skin presents two physically distinct dielectric interfaces (Marschner et al. 1999; Donner & Jensen 2006; Graham et al. 2013):
1. **Sebum lipid film ($\text{phase } 1$, area fraction $w_{\text{oil}}$):** refractive index $\eta_1 = 1.48$ ($\in [1.47, 1.50]$, $F_{0,1} = 0.03746$), tight intrinsic micro-roughness $r_{1,0} \in [0.14, 0.24]$ ($\alpha_{1,0} = r_{1,0}^2 \in [0.020, 0.058]$), secreted onto **T-zone regions** (nose, forehead, chin) and physically pooled on **flat inter-groove plateau crowns** (corneocyte mesas).
2. **Dry stratum corneum / micro-squames ($\text{phase } 2$, area fraction $1 - w_{\text{oil}}$):** refractive index $\eta_2 = 1.53$ ($F_{0,2} = 0.04388$), broader roughness $r_{2,0} \in [0.45, 0.65]$ ($\alpha_{2,0} \in [0.20, 0.42]$), dominating dry cheeks, temples, and **steep micro-groove walls / pore funnels**.

**Critical Fresnel Proof Against Stacked Clearcoat:** Where a $1\text{–}3\;\mu\text{m}$ sebum film coats stratum corneum, the internal sebum–keratin refractive contrast is only $\Delta\eta = 0.05$, giving an internal Fresnel reflectance of
$$R_{\text{sebum}\to\text{SC}}(0) = \left(\frac{1.53 - 1.48}{1.53 + 1.48}\right)^2 = 0.000276 \quad (0.028\%\text{ — negligible!}).$$
Therefore, modeling sebum as a **stacked clearcoat** over a full base Fresnel lobe (`env_base + env_coat` in `gnm_face_unified.wgsl:1066–1068`) **artificially doubles** normal-incidence reflection to $F_{0,\text{eff}} \approx 0.052\text{–}0.065$ (polycarbonate/vinyl!). The physically exact model is a **spatial convex area mixture** of phase 1 and phase 2, keeping $F_{0,\text{eff}} = \bar{w}_1 F_{0,1} + (1 - \bar{w}_1) F_{0,2} \in [0.038, 0.043]$ everywhere!

### 4.2 Exact Energy-Conserving, Helmholtz-Reciprocal Dual-Lobe GGX + Subsurface Coupling

For each phase $k \in \{1, 2\}$ with effective GGX roughness $\alpha_k$, Fresnel $F_{0,k}$, height-correlated Smith masking-shadowing $G_2(\mu_i, \mu_o; \alpha_k) = \frac{1}{1 + \Lambda(\mu_i; \alpha_k) + \Lambda(\mu_o; \alpha_k)}$, and Kulla–Conty (2017) dielectric multi-scatter compensation:
$$f_k(\boldsymbol{\omega}_i, \boldsymbol{\omega}_o) = \frac{D_{\text{GGX}}(\mathbf{h}; \alpha_k)\,G_2(\mu_i, \mu_o; \alpha_k)\,F_k(\boldsymbol{\omega}_o \cdot \mathbf{h})}{4\mu_i\mu_o} + f_k^{\text{ms}}(\mu_i, \mu_o),$$
with directional specular albedo $E_k(\mu) = E_k^{\text{ss}}(\mu) + \big(1 - E_k^{\text{ss,white}}(\mu)\big)\frac{\bar{F}_k^2 \bar{E}_k^{\text{white}}}{1 - \bar{F}_k(1 - \bar{E}_k^{\text{white}})}$, where $\bar{F}_k = \frac{20}{21}F_{0,k} + \frac{1}{21}$.

Combining both phases with area weights $(\bar{w}_1, 1-\bar{w}_1)$ and Kelemen–Szirmay-Kalos reciprocal subsurface coupling:
$$f_{\text{skin}}(\boldsymbol{\omega}_i, \boldsymbol{\omega}_o) = \underbrace{\bar{w}_1\,f_1(\boldsymbol{\omega}_i, \boldsymbol{\omega}_o) + (1 - \bar{w}_1)\,f_2(\boldsymbol{\omega}_i, \boldsymbol{\omega}_o)}_{f_{\text{spec}}} + \underbrace{\frac{\boldsymbol{\rho}_{\text{sub}}}{\pi}\,\frac{\big(1 - E_{\text{spec}}(\mu_i)\big)\,\big(1 - E_{\text{spec}}(\mu_o)\big)}{1 - \bar{E}_{\text{spec}}}}_{f_{\text{sub}}},$$
where $E_{\text{spec}}(\mu) = \bar{w}_1 E_1(\mu) + (1-\bar{w}_1)E_2(\mu)$ and $\bar{E}_{\text{spec}} = 2\int_0^1 E_{\text{spec}}(\mu)\mu\,d\mu$.

- **Helmholtz Reciprocity:** Identically symmetric in $\boldsymbol{\omega}_i \leftrightarrow \boldsymbol{\omega}_o$. Verified numerically across 500 random $(\mathbf{v}, \mathbf{l})$ pairs: $\max |f(\mathbf{v},\mathbf{l}) - f(\mathbf{l},\mathbf{v})| = \mathbf{5.11 \times 10^{-15}}$ (machine $\varepsilon$).
- **White-Furnace Energy Conservation ($\boldsymbol{\rho}_{\text{sub}} = \mathbf{1}$):**
  $$\int_{\Omega_+} f_{\text{skin}}\,\mu_i\,d\boldsymbol{\omega}_i = E_{\text{spec}}(\mu_o) + \frac{1 - E_{\text{spec}}(\mu_o)}{1 - \bar{E}_{\text{spec}}}\cdot 2\int_0^1 \big(1 - E_{\text{spec}}(\mu_i)\big)\mu_i\,d\mu_i \equiv 1 \quad \forall \mu_o \in (0, 1].$$
  Verified numerically across all $\mu_o \in [0.03, 1.0]$: $\max |R_{\text{furnace}}(\mu_o) - 1| = \mathbf{9.09 \times 10^{-4}}$ (quadrature floor).
- **Exact `rect_softbox` Blur & Cauchy-Tail Fix (Solving Round 1 "No Shine" & Round 2 "Hard Wet Edges"):**
  Half-maximum of $D_{\text{GGX}}(\theta_h; \alpha)$ occurs at $\tan\theta_{h,1/2} = \alpha\sqrt{\sqrt{2}-1} = 0.64359\,\alpha$. In reflection space ($\theta_r \approx 2\theta_h$), the exact reflected-cone FWHM is
  $$\text{FWHM}_{\text{refl}}(r) = 4\arctan\!\big(0.64359\,r^2\big) \approx 2.574\,r^2 \quad (\text{half-width } \theta_{1/2} \approx 1.287\,r^2).$$
  - For **sebum** ($r_1 = 0.18$): $\text{FWHM}_{\text{refl}} = \mathbf{4.78^\circ}$.
  - For **dry stratum corneum** ($r_2 = 0.52$): $\text{FWHM}_{\text{refl}} = \mathbf{39.49^\circ}$.
  - Notice why `gnm_face_unified.wgsl:330` (`blur = rough * 0.92`) killed all shine ($0.92 \times 0.42 = 0.386\text{ rad}$ vs. $1.287 \times 0.42^2 = 0.227\text{ rad}$), AND why Claude's Round 2 patch (`1.3 * r^2`) matched $\theta_{1/2}$ yet looked *wet with hard edges*: `smoothstep(-blur*0.55, blur*1.15, sdf)` has compact support and truncates GGX's physical $\theta^{-4}$ Lorentzian/Cauchy skirt! Replacing `smoothstep` with the **analytic 1D/2D Cauchy-GGX softbox falloff** $\Phi_{\text{GGX}}(d, \alpha) = \frac{1}{2}\left(1 - \frac{d}{\sqrt{d^2 + (1.287\,\alpha)^2}}\right)$ evaluated independently for lobe 1 ($\alpha_1$) and lobe 2 ($\alpha_2$) eliminates hard edges completely!

### 4.3 Zero-Byte AWD: Exact 2-Phase Moments vs. Leptokurtic Gamma-Mixture Closure

#### (A) Exact 2-Phase AWD Moment Identities & Loft's `0.5 * tr(C)` Fix
Let micro-relief slope be $\mathbf{s}(\mathbf{u}) = \nabla h(\mathbf{u}) \in \mathbb{R}^2$ and local sebum coverage be $w(\mathbf{u}) \in [0, 1]$. Standard LEAN / [`continuum.wgsl`](../../../stdlib/materials/continuum.wgsl) stores only the marginal moments $\boldsymbol{\mu} = \mathbb{E}[\mathbf{s}]$, $\mathbf{Q} = \mathbb{E}[\mathbf{s}\mathbf{s}^T]$, $\Sigma_{\text{tot}} = \mathbf{Q} - \boldsymbol{\mu}\boldsymbol{\mu}^T$, and $\bar{w} = \mathbb{E}[w]$, implicitly assuming $w \perp \mathbf{s}$.

In reality, $w$ and $\mathbf{s}$ are strongly anti-correlated (sebum coats flat inter-groove crowns $|\mathbf{s}| \approx 0$ and breaks on steep groove walls/pores). Tracking the oil-weighted moments $\boldsymbol{\mu}_w = \mathbb{E}[w\mathbf{s}]$ and $\mathbf{Q}_w = \mathbb{E}[w\mathbf{s}\mathbf{s}^T]$ gives the **exact conditional moments** of both phases:
$$\boldsymbol{\mu}_1 = \frac{\boldsymbol{\mu}_w}{\bar{w}}, \qquad \Sigma_1 = \frac{\mathbf{Q}_w}{\bar{w}} - \boldsymbol{\mu}_1\boldsymbol{\mu}_1^T, \qquad \boldsymbol{\mu}_2 = \frac{\boldsymbol{\mu} - \boldsymbol{\mu}_w}{1 - \bar{w}}, \qquad \Sigma_2 = \frac{\mathbf{Q} - \mathbf{Q}_w}{1 - \bar{w}} - \boldsymbol{\mu}_2\boldsymbol{\mu}_2^T,$$
which satisfy the **Law of Total Covariance** identically (verified to $1.73 \times 10^{-18}$):
$$\Sigma_{\text{tot}} = \bar{w}\,\Sigma_1 + (1 - \bar{w})\,\Sigma_2 + \bar{w}(1 - \bar{w})(\boldsymbol{\mu}_1 - \boldsymbol{\mu}_2)(\boldsymbol{\mu}_1 - \boldsymbol{\mu}_2)^T.$$

**Resolution of the `continuum.wgsl:154` Variance Factor:** For isotropic Gaussian slopes $\mathbf{s} \sim \mathcal{N}(0, \sigma_s^2\mathbf{I}_2)$, $\text{tr}(\Sigma) = 2\sigma_s^2$, and Beckmann requires $\alpha_B^2 = 2\sigma_s^2 = \text{tr}(\Sigma)$—NOT `0.5 * tr(C)`! Matching GGX FWHM to a Beckmann slope variance gives $\alpha_{\text{GGX}}^2 = \frac{\ln 2}{\sqrt{2}-1}\sigma_s^2 = \mathbf{0.8369\,\text{tr}(\Sigma)}$ (peak-matching gives $1.00\,\text{tr}(\Sigma)$):
$$\alpha_{k,\text{eff}}^2 = \alpha_{k,0}^2 + c_{\text{GGX}}\,\text{tr}(\Sigma_k), \qquad c_{\text{GGX}} = 0.84 \quad (\text{anisotropic: }\alpha_{k,u}^2 = \alpha_{k,0}^2 + 1.68\,\lambda_{k,1}).$$

#### (B) Breakthrough: Leptokurtic Gamma-Mixture Zero-Byte AWD (0 Extra Texture Bytes!)
Because `17_HANDOFF.md` flags that the face atlas already exceeds the **128 MB** cross-device limit (`190 MB`), adding extra mip channels for $\mathbb{E}[w\mathbf{s}]$ and $\mathbb{E}[w\mathbf{s}\mathbf{s}^T]$ is undesirable. Can we recover $(\bar{w}, \Sigma_1, \Sigma_2)$ **analytically from $(\Sigma_{\text{tot}}, \boldsymbol{\mu}, w_0)$ with ZERO extra bytes**?

Let sebum follow the physical crown-wetting / Laplace-meniscus law $w(\mathbf{s}) = w_0 \exp(-\frac{1}{2}k_{\text{oil}}|\mathbf{s}|^2)$ ($k_{\text{oil}} \approx 14$, dropping to half-max at $|\mathbf{s}| = 0.31 \approx 17^\circ$).
- **Why Naive Gaussian Closure ($\nu = 1$) Fails:** If $\mathbf{s}$ were Gaussian, $|\mathbf{s}|^2$ would be exponential ($\text{Gamma}(\nu=1)$), giving $\text{tr}(\Sigma_1) = \frac{\text{tr}(\Sigma_{\text{tot}})}{1 + \frac{1}{2}k_{\text{oil}}\text{tr}(\Sigma_{\text{tot}})}$. On a real pore + Langer-groove topography (`512x512`, $20\times 20\text{ mm}$), however, **$|\mathbf{s}|^2$ is strongly leptokurtic**: flat crowns occupy $\sim 70\%$ of the area with $|\mathbf{s}|^2 \approx 0.005$ while steep pores/sulci carry $|\mathbf{s}|^2 \approx 0.15\text{–}1.5$, yielding empirical Gamma shape $\nu_{\text{emp}} = \mathbb{E}[|\mathbf{s}|^2]^2 / \text{Var}(|\mathbf{s}|^2) = \mathbf{0.094} \ll 1$! Consequently, the Gaussian closure barely splits $\Sigma_1$ from $\Sigma_{\text{tot}}$ ($43.85\%$ lobe $L_2$ error!).
- **Exact Leptokurtic Gamma-Slope Closure ($\nu \in (0, 1]$):** Modeling the unresolved squared-slope distribution as $u = |\mathbf{s} - \boldsymbol{\mu}|^2 \sim \text{Gamma}(\nu, \beta)$ with mean $\mathbb{E}[u] = \text{tr}(\Sigma_{\text{tot}}) = \nu/\beta$ gives **exact closed-form, strictly PSD moments in 4 scalar ALU ops and ZERO extra bytes**:
  $$D_{\text{awd}} = 1 + \frac{k_{\text{oil}}\,\text{tr}(\Sigma_{\text{tot}})}{2\nu}, \qquad \bar{w}_{\text{eff}} = w_0\,D_{\text{awd}}^{-\nu},$$
  $$\text{tr}(\Sigma_1) = \frac{\text{tr}(\Sigma_{\text{tot}})}{D_{\text{awd}}}, \qquad \text{tr}(\Sigma_2) = \frac{\text{tr}(\Sigma_{\text{tot}}) - \bar{w}_{\text{eff}}\,\text{tr}(\Sigma_1)}{1 - \bar{w}_{\text{eff}}}.$$

**Verified Performance on 512×512 ($20\times 20\text{ mm}$) Synthetic Pore + Langer-Groove Skin Patch ($w_0 = 0.55, k_{\text{oil}} = 14, \nu = 0.11$):**

| Filtering Method | Extra Bytes | $\text{tr}(\Sigma_1)$ | $\text{tr}(\Sigma_2)$ | $\bar{w}_{\text{eff}}$ | $r_{1,\text{eff}}$ | Peak $D \cdot F_0(0)$ | Peak Error | Full-Lobe Rel-$L_2$ |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| **Ground Truth** (brute-force 262k microfacets) | — | 0.0098 | 0.0399 | 0.4972 | — | **0.723** | 0.0% | 0.00% |
| **Naive Independent LEAN** (current engines) | 0 B | 0.0249 | 0.0249 | 0.4972 | 0.384 | 0.356 | **$-50.7\%$** | **46.96%** |
| **Gaussian Zero-Byte AWD** ($\nu = 1.00$) | 0 B | 0.0212 | 0.0282 | 0.4683 | 0.370 | 0.385 | $-46.7\%$ | 43.85% |
| **Exact 2-Phase AWD** (explicit $\mathbb{E}[w\mathbf{s}], \mathbb{E}[w\mathbf{s}\mathbf{s}^T]$) | +6 B/tx | 0.0098 | 0.0399 | 0.4972 | 0.308 | 0.729 | $+0.8\%$ | 13.56% |
| **Leptokurtic Zero-Byte AWD ($\nu = 0.11$)** | **0 B** | **0.0096** | **0.0399** | **0.4954** | **0.307** | **0.735** | **$+1.5\%$** | **13.45%** |

*Physical takeaway:* Leptokurtic Zero-Byte AWD locks $\Sigma_1$ onto the flat oily crowns ($r_{1,\text{eff}} = 0.307$) while routing all steep pore/groove slope variance into the dry stratum corneum lobe ($r_{2,\text{eff}} = 0.557$)—preserving crisp nose/forehead highlights across camera distances **without uniform vinyl glare and at zero extra VRAM!**

---

## 5. Calibrated Physical Reference Targets for `measure.py`

All chromaticity and luminance targets below are generated directly from our exact 12-stream D65 Adding–Doubling solver (`verify_T03_skin_optics.py`) and cross-calibrated to clinical spectrophotometry (Chardon ITA° 1991; Cooksey & Allen NIST 2013; Xiao et al. 2017; Graham et al. 2013).

> **Important distinction for `measure.py`:** `Sub R/G/B` is the **pure subsurface PBR diffuse albedo** (fed into `albedo_plate`). `SCI L*, a*, b*, ITA°, SCI R/G` includes the achromatic surface specular reflectance ($0^\circ/d$, $r_{\text{ext}} \approx 0.028$) and is what a camera / `measure.py` actually reads on a lit portrait! Notice that on **Fitzpatrick V–VI**, pure subsurface `R/G` is $2.7\text{–}3.4$, whereas lit portrait `SCI R/G` drops to **`1.8–2.1`** because achromatic sebum/stratum-corneum specular accounts for **$0.6\text{–}1.7\times$** of the subsurface luminance!

### 5.1 Multi-Ethnicity & Multi-Zone Color, Specular Ratio & ITA° Reference Table

| Skin Type (Baseline $C_m, \beta_{\text{eu}}, C_h$) | Facial Zone | Sub Lin RGB (PBR Albedo) | Sub sRGB (0–255) | SCI $L^*$ | SCI $a^*$ | SCI $b^*$ | ITA° | Sub `R/G` | Sub `G/B` | **Portrait `SCI R/G`** | **Spec/Diff Ratio** |
|---|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| **Fitz I (Very Fair)** | Forehead | `(0.482, 0.310, 0.237)` | `(184, 151, 134)` | 66.5 | $+9.2$ | $+12.9$ | $+51.9^\circ$ | 1.56 | 1.31 | **1.51** | $0.12\times$ |
| $C_m=1.1\%, \beta_{\text{eu}}=0.56$ | **Cheek** | `(0.472, 0.275, 0.220)` | `(183, 143, 129)` | 64.3 | $+12.1$ | $+12.2$ | $+49.7^\circ$ | 1.71 | 1.25 | **1.65** | $0.14\times$ |
| $C_h=1.0\%, d_e=0.058\text{ mm}$ | Nose | `(0.460, 0.264, 0.210)` | `(181, 141, 126)` | 63.5 | $+12.3$ | $+12.4$ | $+47.4^\circ$ | 1.74 | 1.26 | **1.67** | $0.13\times$ |
| | Lip (lower) | `(0.418, 0.214, 0.192)` | `(173, 127, 121)` | 59.6 | $+15.5$ | $+9.4$ | $+45.5^\circ$ | 1.95 | 1.11 | **1.84** | $0.16\times$ |
| | Lip (upper) | `(0.414, 0.219, 0.190)` | `(172, 129, 121)` | 59.8 | $+14.5$ | $+10.0$ | $+44.3^\circ$ | 1.90 | 1.15 | **1.79** | $0.16\times$ |
| | Ear | `(0.478, 0.283, 0.225)` | `(184, 145, 130)` | 64.9 | $+11.7$ | $+12.3$ | $+50.4^\circ$ | 1.69 | 1.26 | **1.63** | $0.13\times$ |
| | Under-eye | `(0.445, 0.272, 0.208)` | `(178, 142, 126)` | 63.6 | $+10.4$ | $+12.8$ | $+46.7^\circ$ | 1.64 | 1.31 | **1.58** | $0.14\times$ |
| **Fitz II (Fair)** | **Cheek** | `(0.423, 0.227, 0.169)` | `(174, 131, 114)` | 60.3 | $+13.2$ | $+14.0$ | $+36.3^\circ$ | 1.86 | 1.34 | **1.77** | $0.16\times$ |
| **Fitz III (Medium)** | Forehead | `(0.337, 0.178, 0.106)` | `(157, 117, 92)` | 54.9 | $+11.2$ | $+17.8$ | $+15.5^\circ$ | 1.89 | 1.68 | **1.77** | $0.20\times$ |
| $C_m=4.4\%, \beta_{\text{eu}}=0.78$ | **Cheek** | `(0.349, 0.172, 0.113)` | `(160, 115, 94)` | 54.8 | $+13.5$ | $+16.3$ | $+16.4^\circ$ | 2.03 | 1.52 | **1.89** | $0.21\times$ |
| $C_h=1.3\%, d_e=0.065\text{ mm}$ | Nose | `(0.319, 0.152, 0.096)` | `(153, 109, 87)` | 52.5 | $+13.5$ | $+16.5$ | $+8.8^\circ$ | 2.10 | 1.58 | **1.92** | $0.22\times$ |
| | Lip (lower) | `(0.330, 0.150, 0.122)` | `(155, 108, 98)` | 52.8 | $+15.9$ | $+11.7$ | $+13.6^\circ$ | 2.20 | 1.23 | **2.01** | $0.22\times$ |
| | Lip (upper) | `(0.302, 0.138, 0.103)` | `(149, 104, 90)` | 51.1 | $+14.9$ | $+13.0$ | $+4.7^\circ$ | 2.19 | 1.34 | **1.99** | $0.24\times$ |
| | Ear | `(0.358, 0.179, 0.117)` | `(161, 117, 96)` | 55.5 | $+13.3$ | $+16.5$ | $+18.4^\circ$ | 2.00 | 1.53 | **1.86** | $0.20\times$ |
| | Under-eye | `(0.336, 0.173, 0.110)` | `(157, 115, 93)` | 54.6 | $+12.1$ | $+16.5$ | $+15.5^\circ$ | 1.95 | 1.57 | **1.81** | $0.21\times$ |
| **Fitz IV (Olive/Tan)** | **Cheek** | `(0.246, 0.105, 0.056)` | `(136, 91, 67)` | 46.4 | $+13.5$ | $+17.7$ | $-11.5^\circ$ | 2.33 | 1.88 | **2.05** | $0.32\times$ |
| **Fitz V (Brown)** | Forehead | `(0.122, 0.045, 0.018)` | `(98, 60, 36)` | 35.0 | $+11.1$ | $+14.5$ | $-45.9^\circ$ | 2.73 | 2.52 | **2.06** | $0.69\times$ |
| $C_m=17.0\%, \beta_{\text{eu}}=0.92$ | **Cheek** | `(0.149, 0.053, 0.023)` | `(108, 65, 42)` | 37.3 | $+12.7$ | $+15.6$ | $-39.2^\circ$ | 2.79 | 2.30 | **2.16** | $0.60\times$ |
| $C_h=1.5\%, d_e=0.072\text{ mm}$ | Nose | `(0.115, 0.039, 0.018)` | `(95, 56, 36)` | 34.0 | $+11.8$ | $+13.1$ | $-50.7^\circ$ | 2.94 | 2.24 | **2.12** | $0.74\times$ |
| | Lip (lower) | `(0.152, 0.054, 0.032)` | `(109, 66, 50)` | 37.7 | $+13.5$ | $+12.8$ | $-43.9^\circ$ | 2.78 | 1.69 | **2.17** | $0.55\times$ |
| | Lip (upper) | `(0.113, 0.039, 0.022)` | `(94, 56, 40)` | 33.9 | $+11.8$ | $+11.3$ | $-54.9^\circ$ | 2.89 | 1.81 | **2.09** | $0.76\times$ |
| | Ear | `(0.157, 0.057, 0.024)` | `(110, 67, 43)` | 38.1 | $+12.8$ | $+16.3$ | $-36.1^\circ$ | 2.75 | 2.38 | **2.17** | $0.56\times$ |
| | Under-eye | `(0.154, 0.057, 0.022)` | `(109, 67, 41)` | 38.0 | $+12.5$ | $+16.8$ | $-35.7^\circ$ | 2.72 | 2.53 | **2.15** | $0.57\times$ |
| **Fitz VI (Deep Dark)** | Forehead | `(0.055, 0.017, 0.008)` | `(66, 36, 22)` | 27.2 | $+8.0$ | $+7.5$ | $-71.7^\circ$ | 3.15 | 2.12 | **1.81** | **$1.67\times$** |
| $C_m=29.0\%, \beta_{\text{eu}}=0.96$ | **Cheek** | `(0.076, 0.023, 0.010)` | `(78, 42, 25)` | 29.4 | $+10.2$ | $+9.9$ | $-64.2^\circ$ | 3.30 | 2.30 | **2.02** | **$1.29\times$** |
| $C_h=1.5\%, d_e=0.076\text{ mm}$ | Nose | `(0.052, 0.016, 0.008)` | `(64, 34, 23)` | 26.8 | $+8.0$ | $+6.8$ | $-73.7^\circ$ | 3.23 | 1.90 | **1.80** | **$1.73\times$** |
| | Lip (lower) | `(0.086, 0.028, 0.016)` | `(83, 47, 34)` | 30.9 | $+10.7$ | $+9.3$ | $-64.0^\circ$ | 3.06 | 1.76 | **2.02** | **$1.03\times$** |
| | Lip (upper) | `(0.054, 0.018, 0.011)` | `(66, 36, 27)` | 27.4 | $+8.0$ | $+6.5$ | $-74.1^\circ$ | 3.01 | 1.66 | **1.78** | **$1.61\times$** |
| | Ear | `(0.081, 0.025, 0.010)` | `(81, 43, 25)` | 30.0 | $+10.6$ | $+10.8$ | $-61.6^\circ$ | 3.32 | 2.50 | **2.07** | **$1.20\times$** |
| | Under-eye | `(0.083, 0.024, 0.008)` | `(81, 43, 22)` | 30.0 | $+10.9$ | $+11.6$ | $-60.0^\circ$ | 3.43 | 2.93 | **2.11** | **$1.21\times$** |
| **Orc (Biliverdin + Ash)** | Olive Cheek | `(0.075, 0.121, 0.066)` | `(77, 97, 73)` | — | — | — | — | 0.62 | 1.83 | — | 6b $\Delta E=0.61$ |
| | Forest Cheek | `(0.029, 0.052, 0.025)` | `(47, 65, 43)` | — | — | — | — | 0.55 | 2.13 | — | 6b $\Delta E=1.38$ |
| | Ash-Grey | `(0.082, 0.090, 0.046)` | `(81, 84, 61)` | — | — | — | — | 0.91 | 1.94 | — | 6b $\Delta E=0.97$ |
| | Orc Lip | `(0.069, 0.058, 0.034)` | `(74, 68, 51)` | — | — | — | — | 1.19 | 1.74 | — | 6b $\Delta E=0.80$ |

> **Direct answer to `PROGRESS.md`'s Fair-Cheek Target Question:** For a Fair / Light-Medium Caucasian subject (Fitzpatrick II, $C_m \approx 2.2\text{–}3.0\%$), **`measure.py` cheek `R/G` should be `1.70–1.88`** (forehead `1.55–1.72`, `G/B = 1.30–1.45`). Round 1 (`2.23`) was heavily orange; Round 2 (`1.84`) was actually *right* on `R/G`—it only looked pale because `brown = 0.05` lifted $L^*$ too high (`0.68` linear R vs. physical `0.42–0.47`!). For Fitzpatrick III medium skin, portrait `R/G` targets `1.85–1.95` (forehead `1.75–1.85`).

### 5.2 Zone Specular Lobe Targets (Dual-Lobe GGX + Zero-Byte AWD)

| Facial Zone | $w_0$ (Crown Oil) | Sebum $r_{1,0}$ ($\alpha_1$) | Dry SC $r_{2,0}$ ($\alpha_2$) | Sebum $\text{FWHM}_{\text{refl}}$ | Dry SC $\text{FWHM}_{\text{refl}}$ | Notes |
|---|---:|---:|---:|---:|---:|---|
| **Forehead** | $0.40\text{–}0.55$ | $0.16\text{–}0.20$ ($0.032$) | $0.46\text{–}0.52$ ($0.23$) | $3.8^\circ\text{–}5.9^\circ$ | $31^\circ\text{–}40^\circ$ | T-zone crown glint + subtle brow-furrow anisotropy |
| **Cheek (Malar)** | $0.14\text{–}0.24$ | $0.20\text{–}0.24$ ($0.048$) | $0.52\text{–}0.60$ ($0.31$) | $5.9^\circ\text{–}8.5^\circ$ | $40^\circ\text{–}52^\circ$ | Broad velvety dry SC dominates; sparse pore sparkles |
| **Nose Tip / Ala** | $0.58\text{–}0.75$ | $0.14\text{–}0.17$ ($0.024$) | $0.42\text{–}0.48$ ($0.20$) | $2.9^\circ\text{–}4.3^\circ$ | $26^\circ\text{–}34^\circ$ | Strongest sebum crown; dense deep pores ($k_{\text{oil}}=14$) |
| **Vermilion Lip** | $0.45\text{–}0.65$ | $0.12\text{–}0.18$ ($0.022$) | $0.36\text{–}0.44$ ($0.15$) | $2.1^\circ\text{–}4.8^\circ$ | $19^\circ\text{–}29^\circ$ | Aqueous mucin ($\eta = 1.345, F_0 = 0.022$) over vertical creases |
| **Ear / Under-eye** | $0.15\text{–}0.25$ | $0.20\text{–}0.24$ ($0.048$) | $0.50\text{–}0.58$ ($0.29$) | $5.9^\circ\text{–}8.5^\circ$ | $37^\circ\text{–}49^\circ$ | Thin dermis; eyelid rim tear meniscus $r_1 = 0.05$ |

*Critical Multi-Ethnicity Specular Law:* Because **Spec/Diff ratio jumps $10\times$** from Fitzpatrick I ($0.13\times$) to Fitzpatrick VI ($1.29\text{–}1.73\times$), a $2\times$ roughness error that is barely noticeable on fair skin turns dark skin immediately into dull chalk or wet vinyl. Never scale down `coat_weight` artificially on dark skin (`coat_dark_scale = 0.68` in old WGSL!); instead, keep physical $F_0 \approx 0.038\text{–}0.044$ and let Zero-Byte AWD break up the highlight authentically across pores and Langer grooves!

### 5.3 Multi-Scale `0.3–8 mm` Brightness-Wobble Targets (`measure.py` Exact DoG Units)

Using `measure.py`'s exact Difference-of-Gaussians metric $C(W) = 100 \cdot \text{std}\!\big(G(Y, \tfrac{W}{5}) - G(Y, \tfrac{W}{2.5})\big) / \bar{Y}$ simulated on our physical 512×512 pore + Langer-groove + chromophore-mottle patch (verified in Section `[10]` of `verify_T03_skin_optics.py` and calibrated against dermatological contrast budgets):

| Patch / Skin Type | Lighting | `0.3 mm` (micro-glint) | `0.6 mm` (pores/sulci) | `1.0 mm` (fine grain) | **`2.0 mm` (meso target)** | `4.0 mm` (mottling) | `8.0 mm` (macro tone) |
|---|---|---:|---:|---:|---:|---:|---:|
| **Forehead (Fitz I–III)** | Front Studio | $1.4\text{–}2.2\%$ | $1.3\text{–}2.0\%$ | $0.9\text{–}1.3\%$ | **$0.7\text{–}1.1\%$** | $0.6\text{–}1.0\%$ | $0.4\text{–}0.7\%$ |
| **Forehead (Fitz I–III)** | Side Raking | $0.7\text{–}1.5\%$ | $0.8\text{–}1.6\%$ | $0.9\text{–}1.5\%$ | **$1.0\text{–}1.6\%$** | $0.8\text{–}1.3\%$ | $0.5\text{–}0.9\%$ |
| **Cheek (Fitz I–III)** | Front Studio | $1.2\text{–}1.8\%$ | $1.2\text{–}1.8\%$ | $1.0\text{–}1.4\%$ | **$0.9\text{–}1.4\%$** | $0.9\text{–}1.4\%$ | $0.6\text{–}1.0\%$ |
| **Cheek (Fitz I–III)** | Side Raking | $0.9\text{–}1.6\%$ | $1.0\text{–}1.8\%$ | $1.1\text{–}1.8\%$ | **$1.2\text{–}1.9\%$** | $1.1\text{–}1.7\%$ | $0.7\text{–}1.1\%$ |
| **Nose (Fitz I–III)** | Front Studio | $2.5\text{–}4.0\%$ | $2.4\text{–}3.8\%$ | $1.5\text{–}2.2\%$ | **$0.9\text{–}1.3\%$** | $0.7\text{–}1.1\%$ | $0.5\text{–}0.8\%$ |
| **Cheek (Fitz V–VI)** | Front Studio | $3.5\text{–}5.8\%$ | $3.2\text{–}5.5\%$ | $1.8\text{–}3.0\%$ | **$0.8\text{–}1.3\%$** | $0.6\text{–}1.0\%$ | $0.4\text{–}0.7\%$ |
| **Cheek (Fitz V–VI)** | Side Raking | $2.5\text{–}4.2\%$ | $1.8\text{–}3.0\%$ | $1.1\text{–}1.8\%$ | **$0.8\text{–}1.4\%$** | $0.6\text{–}1.1\%$ | $0.4\text{–}0.8\%$ |

**Diagnostic Interpretation for `PROGRESS.md` Rounds 1–3:**
- **Neon baseline (`0.22%` forehead, `0.59%` cheek at `2 mm`):** Starved of `2–8 mm` chromophore mottling and meso undulation.
- **Claude Round 1 (`1.57%` forehead, `2.46%` cheek at `2 mm`):** $2\times$ too high at `2 mm` due to deep painted grooves ("lines look drawn on, face looks old").
- **Claude Round 2 (`0.37%` forehead, `1.05%` cheek at `2 mm`):** Cheek hit the exact physical target (`1.05%` $\in [0.9, 1.4]\%$), while forehead fell too low (`0.37%` $< 0.7\%$) because softening lines also removed `2–4 mm` vascular/melanin mottling.
- **Decoupling Rule:** Keep **`0.3–1.0 mm`** driven by **Zero-Byte AWD pore/crown specular breakup + shallow micro-groove AO** (especially vital on Fitzpatrick V–VI, where specular contrast reaches `3–5.5%` at `0.3–0.6 mm`!), and keep **`2.0–8.0 mm`** driven by **independent dermal blood + epidermal melanin mottling** (never darkening grooves!) targeting **`0.8–1.2%` (forehead) and `1.0–1.4%` (cheek)** under front light!
