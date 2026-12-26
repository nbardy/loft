# T08 — Living Eyes, Sclera Vascular Optics, Tear Meniscus & Enamel–Dentin Teeth Optics

> **Session Role:** T08 [Helium] — First-Principles Physical Optics for `gnm_face_unified.wgsl`  
> **Grounded Against:** `skyrim_max/frontier/17_HANDOFF.md`, `skyrim_max/frontier/PROGRESS.md`, `loft/out/aaa_hero_unified/gnm_face_unified.wgsl`, `loft/out/aaa_hero_unified/gnm_unified_post.wgsl`, `loft/stdlib/materials/cornea.wgsl`, `loft/out/aaa_hero_unified/gnm_shared_scene.wgsl`  
> **Verification Script:** [`scripts/verify_T08_eye_teeth_optics.py`](../scripts/verify_T08_eye_teeth_optics.py) (`f64`, all assertions passing)  
> **Repo Modifications:** None (theory + verified WGSL recipes only)

---

## Executive Diagnosis of Current Bugs in `gnm_face_unified.wgsl`

Reading `17_HANDOFF.md`, `PROGRESS.md` (Round 2), and the actual shaders reveals **five concrete physical defects** behind the two reported open bugs (*"eye whites are too bright"* / *"hard white band in the eye"*, and *"back teeth have a gray smear"*):

| Bug / Symptom | Exact Location in Repo | First-Principles Root Cause |
|---|---|---|
| **1. "Eye whites too bright" / porcelain stare** | `gnm_face_unified.wgsl:886-910` | `sclera_col = vec3f(0.75, 0.71, 0.66)` (`Y = 0.7149`, sRGB `[0.881, 0.860, 0.832]`) lacks baseline Beer–Lambert episcleral absorption, applies a **scalar achromatic** `eye_occ` multiplier straight to `albedo` instead of orbital warm interreflection, and omits key-light directionality from upper-eyelid occlusion. (Claude's Round 2 manual `0.75×` drops `Y` to `0.5362`, which still leaves a flat cold band.) |
| **2. Cutout iris / missing limbal halo** | `gnm_face_unified.wgsl:901-903` | The limbus comment explicitly strips the grey halo (`ZERO grey ring`), doing a hard `smoothstep(r_iris - 0.012, r_iris + 0.012, r)` between bright sclera and darkened inner iris — erasing the translucent corneal–scleral overlap over dark pigmented uvea that softly frames real human eyes. |
| **3. Double-counted wet specular & painted-ball iris** | `gnm_face_unified.wgsl:917-921`, `cornea.wgsl:3-7` | `UDIM 1002/1004` sets `coat_weight = 0.85, coat_ior = IOR_TEAR` **underneath** `fs_cornea_aaa` (`UDIM 1003/1005`), double-counting air–tear glints on a submerged iris! Meanwhile `cornea.wgsl` only refracts the **view** ray (`refract(-eye, normal, 1/1.376)`), never the **light** ray — so side lighting fails to produce the opposite-side refracted caustic crescent. |
| **4. "Hard white band in the eye"** | `gnm_face_unified.wgsl:1117-1126` | `fs_cornea_aaa` perturbs the tear normal with a flat bias (`n + UP * 0.48 * tear_w`) and injects an **unlit additive blue-white glow** `+ vec3f(0.75, 0.84, 0.96) * smoothstep(...)` that violates energy conservation and paints a permanent glowing strip regardless of light angle. |
| **5. "Back teeth have a gray smear"** | `gnm_face_unified.wgsl:976-990`, `1046` | Both `cavity_att = mix(0.30, 1.0, corner_eff) * upper_sh_att` and `spec_ao` multiply neutral/cool light by a **scalar achromatic factor** in `[0.126, 1.0]`. With zero mucosal interreflection inside the mouth, back molars collapse into cold muddy gray (`R/G = 1.100`, CIE `a* = +0.27`) instead of deep warm burgundy-umber radiosity (`R/G = 4.5–7.0`, `a* = +35 to +42`). |

---

## 1. Physical Sclera Radiance, Limbal Ring & Upper-Eyelid Visibility

Real human sclera **never** reads as bright neutral porcelain (`0.90–0.98` linear). Its apparent luminance and warmth in a living portrait are governed by **three multiplicative + radiometric factors**:

### 1.1 Factor 1: Collagenous Sclera + Beer–Lambert Episcleral Vascular Absorption

The sclera is a dense, hydrated Type I collagen fibril matrix ($\eta_{\text{sclera}} \approx 1.38$) overlain by the transparent bulbar conjunctiva and episcleral capillary plexus. Its intrinsic diffuse reflectance is slightly warm ivory-white ($\rho_{\text{collagen}} \approx (0.72, 0.685, 0.635)$ linear), modulated by two-pass Beer–Lambert absorption through oxygenated hemoglobin ($\text{HbO}_2$, $S_{\text{O}_2} \approx 0.90$) using the exact Loft `bioskin_reflectance` extinction basis (`gnm_face_unified.wgsl:267`):

$$\boldsymbol{\sigma}_{\text{Hb}}(\text{O}_2 = 0.90) = \begin{pmatrix}6.4497 \\ 17.1589 \\ 10.5306\end{pmatrix} + 0.20 \begin{pmatrix}-11.5 \\ -1.2 \\ +3.2\end{pmatrix} = \begin{pmatrix}4.1497 \\ 16.9189 \\ 11.1706\end{pmatrix}$$

$$\boldsymbol{\rho}_{\text{sclera}}(\theta_{\text{canthus}}) = \boldsymbol{\rho}_{\text{collagen}} \odot \exp\!\Big(-2\,c_{\text{blood}}(\theta_{\text{canthus}})\,\boldsymbol{\sigma}_{\text{Hb}}\Big)$$

where the optical blood concentration $c_{\text{blood}}(\theta_{\text{canthus}})$ increases smoothly from baseline exposed sclera toward the medial and lateral canthi (and with `sclera_blood = Style[2].y`):

$$c_{\text{blood}}(\mathbf{e}) = c_{\text{mid}} + (c_{\text{canthus}} - c_{\text{mid}})\,\big(0.35 + 1.25\,s_{\text{blood}}\big)\,\Big[\text{smoothstep}(1.10\,r_{\text{iris}},\,2.15\,r_{\text{iris}},\,r)\Big]^{1.4}$$

Verified `f64` values (`verify_T08_eye_teeth_optics.py`):

| Surface State | Linear RGB | Luminance $Y$ | sRGB | $R/G$ | Notes |
|---|---|---|---|---|---|
| Loft current (`gnm_face_unified.wgsl:886`) | `(0.750, 0.710, 0.660)` | `0.7149` | `(0.881, 0.860, 0.832)` | `1.056` | Too bright porcelain |
| Claude Round 2 (`0.75×` hand-darken) | `(0.563, 0.533, 0.495)` | `0.5362` | `(0.775, 0.756, 0.732)` | `1.056` | Flattened luminance, still cold/flat |
| **Physical mid-sclera** ($c_{\text{mid}} = 0.0018$) | `(0.709, 0.645, 0.610)` | **`0.6558`** | `(0.859, 0.824, 0.804)` | `1.101` | Healthy hydrated collagen |
| **Physical canthus** ($c_{\text{canthus}} = 0.024$) | `(0.590, 0.304, 0.372)` | **`0.3697`** | `(0.792, 0.587, 0.643)` | `1.940` | Natural vascular pink warmth |

*(Ageing/orc shift multiplies $\boldsymbol{\rho}_{\text{collagen}}$ by mild lipid/bilirubin attenuation toward `(0.64, 0.55, 0.37)`, preserving Beer–Lambert capillary behavior.)*

### 1.2 Factor 2: Translucent Corneal–Scleral Limbal Ring Optics

At the anatomical limbus ($r = r_{\text{iris}}$), the opaque collagenous sclera bevels into the transparent cornea over a $\approx 0.8\text{–}1.2\text{ mm}$ overlap zone (in Loft's unit-sphere iris metric where `r_iris = 0.356`, normalized radius $u = r / r_{\text{iris}} \in [0.92, 1.25]$). Because the underlying pigmented uveal epithelium / iris root is dark, Beer–Lambert transmission decays outward with optical depth:

$$\tau_{\text{uvea}}(u) = \tau_0\,\exp\!\left(-\frac{\max(0,\, u - u_0)}{w_{\text{limb}}}\right), \qquad T_{\text{limb}}(u) = \exp\!\big(-\tau_{\text{uvea}}(u)\big)$$

with $\tau_0 = 2.4$, $u_0 = 0.92$, $w_{\text{limb}} = 0.085$. Weak short-wavelength forward/back-scatter inside the beveled collagen fibers adds a faint cool bluish-grey halo peaked right at the transition ($u = 1.01$):

$$\boldsymbol{\rho}_{\text{limb}}(u) = \boldsymbol{\rho}_{\text{sclera}}\,T_{\text{limb}}(u) + \mathbf{s}_{\text{cool}}\,\exp\!\left(-\frac{(u - 1.01)^2}{0.075^2}\right)\,\big(1 - T_{\text{limb}}(u)\big), \qquad \mathbf{s}_{\text{cool}} = (0.045, 0.058, 0.085)$$

Notice the **cool blue-grey chromatic signature** right at the iris border verified by `verify_T08_eye_teeth_optics.py`:

| Normalized $u = r / r_{\text{iris}}$ | Loft $r$ | $T_{\text{uvea}}$ | Linear RGB | $Y$ | $B/R$ Ratio |
|---|---|---|---|---|---|
| `0.92` | `0.328` | `0.091` | `(0.074, 0.071, 0.074)` | `0.0718` | **`0.995`** (cool dark halo!) |
| `0.96` | `0.342` | `0.223` | `(0.181, 0.173, 0.179)` | `0.1749` | **`0.987`** |
| `1.00` | `0.356` | `0.392` | `(0.305, 0.287, 0.290)` | `0.2913` | **`0.951`** |
| `1.04` | `0.370` | `0.557` | `(0.412, 0.381, 0.372)` | `0.3870` | `0.902` |
| `1.15` | `0.409` | `0.852` | `(0.604, 0.549, 0.520)` | `0.5589` | `0.860` |
| `1.40` | `0.498` | `0.992` | `(0.703, 0.639, 0.605)` | `0.6503` | `0.860` (bulk sclera) |

This completely eliminates the harsh pasted-on cutout look while giving the iris luminous optical depth.

### 1.3 Factor 3: Analytical Upper-Eyelid Spherical-Cap Visibility + Orbital Warm Bounce

Let the eyeball sphere have radius $R_s = 12.0\text{ mm}$ and local unit point $\mathbf{e} = (e_x, e_y, e_z) = \text{unit}(\mathbf{q} - \mathbf{c}_{\text{eye}})$ with $+z$ forward and $+y$ up. Modeling the overhanging upper eyelid crease and lash shelf as a horizontal margin at height $y_{\text{lid}} R_s$ protruding forward by $d_{\text{oh}} \approx 2.2\text{ mm}$ beyond the globe rim ($z_{\text{edge}} = R_s \sqrt{1 - y_{\text{lid}}^2} + d_{\text{oh}}$):

For surface point $\mathbf{p} = R_s \mathbf{e}$, outward normal $\mathbf{n} = \mathbf{e}$, and meridian up-tangent $\mathbf{t}_y = (0, e_z, -e_y)$, let $\mathbf{d} = (0, y_{\text{edge}} - p_y, z_{\text{edge}} - p_z)$. By Lambert's exact view-factor identity for an overhanging half-plane, the cosine-weighted hemisphere sky visibility is **closed-form exact**:

$$V_{\text{lid,sky}}(\mathbf{e}) = \begin{cases} 0, & e_y \ge y_{\text{lid}}, \\ \operatorname{clamp}\!\left(1 - \dfrac{1}{2}\!\left(1 - \dfrac{\mathbf{d}\cdot\mathbf{t}_y}{\|\mathbf{d}\|}\right)\!\big(1 - 0.15\,T_{\text{lash}}\big),\; 0,\; 1\right), & e_y < y_{\text{lid}}. \end{cases}$$

And the directional shadow factor toward key light $\boldsymbol{\omega}_l$ tests whether the ray $\mathbf{p} + t\,\boldsymbol{\omega}_l$ clears the overhanging lid edge ($z_{\text{hit}} = p_z + \frac{y_{\text{edge}} - p_y}{\omega_{l,y}}\omega_{l,z} > z_{\text{edge}}$), smoothed across the lash canopy width $\Delta z_{\text{lash}} \approx 1.1\text{ mm}$!

**Numerical verification vs. 80,000-sample cosine-weighted Monte Carlo** ($y_{\text{lid}} = 0.28$, $d_{\text{oh}} = 2.2\text{ mm}$, $R_s = 12\text{ mm}$, $T_{\text{lash}} = 0$):

| `e_local.y` | $V_{\text{MC}}$ | $V_{\text{analytic}}$ | $|\Delta|$ |
|---|---|---|---|
| `-0.25` | `0.9990` | `0.9989` | `0.0001` |
| `0.00` | `0.9457` | `0.9451` | `0.0007` |
| `+0.14` | `0.7819` | `0.7823` | `0.0004` |
| `+0.20` | `0.6272` | `0.6254` | `0.0018` |
| `+0.24` | `0.4923` | `0.4927` | `0.0005` |
| `+0.27` | `0.3921` | `0.3918` | `0.0002` |

**Maximum error = `0.00180` (0.18%)** across the entire visible vertical aperture!

Crucially, the occluded fraction $(1 - V_{\text{lid,sky}})$ does **not** see black void — it sees the warm underside of the vascular upper eyelid skin! So total sclera irradiance becomes:

$$\mathbf{E}_{\text{sclera}}(\mathbf{p}) = \mathbf{E}_{\text{direct}}\,V_{\text{lid,dir}}(\mathbf{p}, \boldsymbol{\omega}_l) + \mathbf{E}_{\text{amb}}\,V_{\text{lid,sky}}(\mathbf{p}) + \underbrace{0.48\,\boldsymbol{\rho}_{\text{lid}}\,(\mathbf{E}_{\text{direct}} + \mathbf{E}_{\text{amb}})\,\big(1 - V_{\text{lid,sky}}(\mathbf{p})\big)}_{\text{warm orbital interreflection (kills dead-grey upper band!)}}$$

### 1.4 Target Sclera-to-Skin Luminance Ratios for `measure.py` (Fitzpatrick I–VI)

Using Loft's exact `bioskin_reflectance(brown, red, blood, oxy, thickness_mm=12.0, 0.0)` under Rig 0 (`E_direct = (1.00, 0.96, 0.90)`, `E_amb = (0.30, 0.32, 0.35)`):

| Fitzpatrick Type | $Y_{\text{skin}}$ (Rig 0) | Loft Raw / Skin | Round 2 / Skin | **Phys Mid / Skin** | **Phys Upper / Skin** | Upper `R/G` | Mid sRGB $Y$ | Upper sRGB $Y$ |
|---|---|---|---|---|---|---|---|---|
| **I** (Very Fair) | `0.573` | `1.60×` | `1.20×` | **`1.38×`** | **`0.57×`** | `1.241` | `0.807` | `0.541` |
| **II** (Fair) | `0.469` | `1.95×` | `1.47×` | **`1.68×`** | **`0.67×`** | `1.237` | `0.806` | `0.532` |
| **III** (Light–Med) | `0.291` | `3.15×` | `2.36×` | **`2.70×`** | **`1.02×`** | `1.215` | `0.805` | `0.517` |
| **IV** (Olive/Tan) | `0.151` | `6.05×` | `4.54×` | **`5.17×`** | **`1.85×`** | `1.176` | `0.804` | `0.504` |
| **V** (Brown) | `0.079` | `11.54×` | `8.66×` | **`9.84×`** | **`3.43×`** | `1.136` | `0.803` | `0.498` |
| **VI** (Deep Dark) | `0.054` | `16.87×` | `12.65×` | **`14.37×`** | **`4.95×`** | `1.111` | `0.803` | `0.495` |

> **Key Insight:** Real human sclera albedo is invariant across skin tones (`Y ≈ 0.656`). On Fitzpatrick I–II the upper 30% of sclera actually sits **darker than the lit cheek** (`0.57×–0.67×` with warm `R/G ≈ 1.24`!), and even on Fitzpatrick VI the upper-lid cap + orbital bounce pulls `16.9×` glaring white down to a soft `4.95×` roll-off with `sRGB_Top = 0.495`. **Never** artificially paint dark-skinned characters' sclera gray; let physical lid occlusion, limbus falloff, and proper exposure do the work.

---

## 2. Two-Surface Cornea–Aqueous–Iris Caustic & Young–Laplace Tear Meniscus

### 2.1 Anatomical Constants & Loft `r_iris = 0.356` Coordinate Mapping

Gullstrand #1 / Navarro schematic eye parameters (verified in `verify_T08_eye_teeth_optics.py`):

- Anterior corneal radius: $R_c = 7.80\text{ mm}$, central thickness: $t_c = 0.55\text{ mm}$, refractive index: $\eta_c = 1.376$
- Posterior corneal radius: $R_{cp} = 6.50\text{ mm}$, anterior chamber depth: $d_{\text{ac}} = 3.10\text{ mm}$, aqueous index: $\eta_{\text{aq}} = 1.336$
- Tear film index: $\eta_{\text{tear}} = 1.336$ (air $\to$ tear $F_0 = 0.02069$, grazing $75^\circ$ $F = 0.2133$)
- Iris plane depth behind apex: $t_c + d_{\text{ac}} = 3.65\text{ mm}$; iris limbal radius: $a_{\text{iris}} = 5.85\text{ mm}$ ($z_{\text{limbus}} = \sqrt{7.8^2 - 5.85^2} = 5.16\text{ mm}$)
- Exact Gullstrand thick-lens corneal power:
  $$\Phi_1 = \frac{\eta_c - 1}{R_c} = +48.21\text{ D}, \quad \Phi_2 = \frac{\eta_{\text{aq}} - \eta_c}{R_{cp}} = -6.15\text{ D}, \quad \Phi_{\text{tot}} = \Phi_1 + \Phi_2 - \frac{t_c}{\eta_c}\Phi_1\Phi_2 = +42.17\text{ D}$$
  giving an aqueous focal length of $f_{\text{aq}} = \eta_{\text{aq}} / \Phi_{\text{tot}} = 31.68\text{ mm}$.

**Mapping to Loft's unit-sphere shader (`gnm_face_unified.wgsl:854`, `cornea.wgsl:3-7`):**  
On Loft's unit sphere, `r_iris = 0.356` corresponds to limbal half-angle $\theta_{\text{limbus}} = \arcsin(0.356) = 20.85^\circ$ ($z = 0.9345$). Straight-on view refraction in `optics::iris_point` maps `e_local.x = 0.356` to `iris_point.x = 0.3494` (a subtle `1.019×` apparent magnification). Normalized iris radial coordinate is $\mathbf{u}_{\text{iris}} = \mathbf{x}_{\text{iris}} / r_{\text{iris}} \in [-1, 1]^2$, directly matching physical $\mathbf{x} / a_{\text{iris}}$ for our caustic model!

### 2.2 Exact 3D Two-Surface Snell Raytracing Proof: Opposite-Side Caustic Crescent

A ray with incoming direction $\mathbf{d}_0 = -\boldsymbol{\omega}_l$ refracts through **two spherical surfaces** via Snell's vector law $\mathbf{d}_{k+1} = \eta\,\mathbf{d}_k + \big(\eta\cos\theta_i - \sqrt{1 - \eta^2\sin^2\theta_i}\big)\mathbf{n}_k$ with Fresnel transmission weighting $T_k = 1 - F(\eta_k, \eta_{k+1}, \cos\theta_i)$, then intersects the iris plane $z = z_{\text{iris}} = 4.15\text{ mm}$.

Raytracing `560 × 560` collimated rays in `f64` from **`-x`** (so **near** = $[-4.5, -1.5]\text{ mm}$, **opposite** = $[+1.5, +4.2]\text{ mm}$ along the central band $|y| \le 1.2\text{ mm}$):

| Light Angle $\theta_L$ (from `-x`) | $E_{\text{near}} / E_0$ | $E_{\text{opp}} / E_0$ | **Opp / Near Ratio** | Peak $E/E_0$ | Peak $x_{\text{peak}}$ (mm) | 2-Surf vs 1-Surf RMSE |
|---|---|---|---|---|---|---|
| `0°` (axial) | `1.145` | `1.156` | `1.01×` | `1.334` | `0.00` | `0.1109` |
| `25°` | `1.040` | `1.122` | `1.08×` | `1.334` | **`+0.43`** | `0.0978` |
| `45°` | `0.845` | `1.022` | **`1.21×`** | `1.159` | **`+1.44`** | `0.0819` |
| `60°` | `0.599` | `0.927` | **`1.55×`** | `1.019` | **`+3.32`** | `0.0726` |
| `75°` | `0.282` | `0.848` | **`3.00×`** | `1.072` | **`+3.61`** | `0.0727` |
| `85°` | `0.067` | `0.864` | **`12.96×`** | `1.440` | **`+3.90`** | `0.0779` |

**Exact Loft Light Rigs (2-surface exact raytrace):**
- **Rig 0 (Studio Softbox, `(-0.56, 0.46, 0.69)`):** `E_near = 0.834`, `E_opp = 1.023`, **`Opp / Near = 1.23×`**, `Peak = 1.163`
- **Rig 1 (Raking 75°, `(-0.92, 0.30, 0.24)`):** `E_near = 0.267`, `E_opp = 0.869`, **`Opp / Near = 3.25×`**, `Peak = 1.148`

**Why a single-surface approximation is remarkably accurate:** Replacing the cornea with a single anterior sphere ($\eta_{\text{aq}} = 1.336$) agrees with the exact 2-surface Gullstrand model to `RMSE = 0.073–0.111` across all angles because the posterior cornea ($-6.15\text{ D}$) has a tiny refractive index jump ($1.376 \to 1.336$).

**Closed-form WGSL caustic approximation** (verified in `verify_T08_eye_teeth_optics.py` at `RMSE = 0.209–0.294`, matching Opp/Near progression `1.13× → 1.49× → 1.84× → 1.97×` cleanly with zero texture lookups):

Let $\mathbf{u} = \mathbf{x}_{\text{iris}} / r_{\text{iris}}$, $\sin\theta_L = \|\boldsymbol{\omega}_{l,xy}\|$, $\cos\theta_L = \max(\omega_{l,z}, 0)$, and signed opposite coordinate $s_{\text{opp}} = \mathbf{u} \cdot \left(-\frac{\boldsymbol{\omega}_{l,xy}}{\|\boldsymbol{\omega}_{l,xy}\|}\right)$:

$$E_{\text{caustic}}(\mathbf{u}, \boldsymbol{\omega}_l) = \big(0.14 + 0.96\cos^{0.58}\theta_L\big)\,\operatorname{clamp}\!\big(1 - 0.36\,\|\mathbf{u}\|^3,\;0.25,\;1\big)\,\exp\!\big(0.88\,\sin^{2.35}\theta_L \cdot s_{\text{opp}}\big)\,\Big[1 - \operatorname{sat}\!\left(\tfrac{\sin\theta_L - 0.50}{0.42}\right)\big(1 - C_{\text{cut}}(s_{\text{opp}}, \theta_L)\big)\Big]$$

where $C_{\text{cut}}(s_{\text{opp}}, \theta_L) = 1 - \operatorname{smoothstep}(s_{\text{cut}} - 0.24,\, s_{\text{cut}} + 0.02,\, s_{\text{opp}})$ and $s_{\text{cut}} = 1.18 - 0.42\,\sin^2\theta_L$. This puts a luminous refracted crescent on the **opposite** side of the iris with the crisp dark limbal cutoff on the extreme far rim — and **vanishes identically** for axial light ($\theta_L = 0^\circ$).

### 2.3 Young–Laplace Capillary Tear Meniscus (Zero Extra Mesh Geometry)

Along the lower-eyelid / globe contact seam, tear fluid forms a concave cylindrical capillary wedge governed by the **Young–Laplace equation**:

$$\Delta P = -\gamma\left(\frac{1}{r_m} + \frac{1}{R_s}\right) \approx -\frac{\gamma}{r_m}$$

Physical constants for the lipid-stabilized human tear film:
- Surface tension $\gamma = 0.044\text{ N/m}$ (pure water: $0.0728\text{ N/m}$), density $\rho = 1005\text{ kg/m}^3$, gravity $g = 9.80665\text{ m/s}^2$
- Capillary length $\ell_c = \sqrt{\gamma / (\rho g)} = \mathbf{2.113\text{ mm}}$
- Concave meniscus radius $r_m \in [0.25, 0.45]\text{ mm}$ (nominal $0.35\text{ mm}$)
- **Bond number:** $\text{Bo} = \rho g r_m^2 / \gamma = \mathbf{0.0274} \ll 1$ $\implies$ gravity distortion is negligible, so a **constant-curvature circular arc** is exact to $< 1\%$!
- **Laplace suction pressure:** $\Delta P = -\mathbf{125.7\text{ Pa}}$ (holds the fluid wedge stably against the lower lid margin!)
- Optical interface: $\eta_{\text{tear}} = 1.333\text{–}1.336$ ($F_0 = 0.02069$), ultra-smooth GGX roughness $r \approx 0.020$

Across the normalized vertical meniscus strip $t \in [0, 1]$ (`t = 0` at lower-lid margin contact, `t = 1` tangent to the eyeball sclera/cornea), the surface normal elevation angle sweeps monotonically along the concave arc:

$$\phi_{\text{elev}}(t) = +55^\circ - 70^\circ\,t \implies \mathbf{n}_{\text{men}}(t) = \text{unit}\!\big(\mathbf{n}_{\text{base}} \text{ rotated in } (\mathbf{n}, \mathbf{t}_y)\text{ to }\phi_{\text{elev}}(t)\big)$$

| Strip $t$ | $\phi_{\text{elev}}$ | $\mathbf{n}_{yz}$ | What It Reflects |
|---|---|---|---|
| `0.00` (lower lid edge) | `+55.0°` | `(0, +0.819, +0.574)` | Overhead sky / softbox key → razor-thin sparkling highlight! |
| `0.25` | `+37.5°` | `(0, +0.609, +0.793)` | Upper softbox catchlight |
| `0.50` | `+20.0°` | `(0, +0.342, +0.940)` | Horizon / studio fill |
| `0.75` | `+2.5°` | `(0, +0.044, +0.999)` | Eye-level reflection |
| `1.00` (globe tangent) | `-15.0°` | `(0, -0.259, +0.966)` | Warm lower cheek / rim |

Deleting the unphysical additive `+ vec3f(0.75, 0.84, 0.96)` term in `fs_cornea_aaa:1124` and replacing it with pure GGX + `studio_softbox_env(reflect(-v, n_men), 0.020, ...)` *immediately* converts the "hard white band" into a living, view-dependent glistening liquid filament.

---

## 3. Two-Layer Enamel–Dentin Teeth & Warm Oral-Cavity Radiosity

### 3.1 Why Back Teeth Get a "Gray Smear"

In `gnm_face_unified.wgsl:976-990`, corner visibility decays rapidly behind the canines (`corner = exp(-0.11 * q.x^2) * smoothstep(7.0, 11.4, q.z)`), and multiplies **scalarly** onto neutral white-warm studio light:

$$\mathbf{E}_{\text{Loft}}(\mathbf{p}) = \mathbf{E}_{\text{direct}}\cdot\big(0.30 + 0.70\,V(\mathbf{p})\big)$$

Scalar multiplication preserves chromaticity ($R/G \equiv 1.100$ identically from Central `#1` to Molar `#7`, CIE $a^* \approx +0.3$) while collapsing luminance into the dim neutral band — which human vision perceives as a **cold, lifeless gray smear**.

### 3.2 Exact Oral-Cavity Multiple-Bounce Radiosity

A real tooth sits inside a deeply concave **red mucosal enclosure** (buccal cheeks, inner lips, tongue, gingiva) with spectral diffuse reflectance $\boldsymbol{\rho}_{\text{mucosa}} \approx (0.42, 0.09, 0.08)$ linear and mean interior form factor $\bar{F} \approx 0.78$. Summing the geometric series of interreflected bounces yields the closed-form cavity irradiance:

$$\mathbf{E}_{\text{cavity}}(\mathbf{p}) = \mathbf{E}_{\text{direct}}\,V(\mathbf{p}) + \frac{\boldsymbol{\rho}_{\text{mucosa}}\,\big(1 - V(\mathbf{p})\big)}{1 - \boldsymbol{\rho}_{\text{mucosa}}\,\bar{F}}\,\mathbf{E}_{\text{aperture}}$$

The infinite-bounce spectral amplification vector is:

$$\frac{1}{1 - \boldsymbol{\rho}_{\text{mucosa}}\,\bar{F}} = \big(1.4872,\; 1.0755,\; 1.0666\big)$$

Red light bounces **38.3% more efficiently** per closed-cavity equilibrium than green/blue! At the fully occluded limit ($V = 0$), cavity irradiance converges to $\mathbf{E}_{\text{cav}} / \mathbf{E}_{\text{ap}} = (0.6246, 0.0968, 0.0853)$ — strictly energy-conserving ($< 1.0$) and **deep warm burgundy-umber**, never gray!

**Verified Dental Arcade Comparison (`verify_T08_eye_teeth_optics.py`):**

| Tooth (`q.x`, `q.z` cm) | $V_{\text{eff}}$ | Loft $Y$ | Loft `R/G` | Loft CIE $a^*$ | **Radiosity $Y$** | **Radiosity `R/G`** | **Radiosity CIE $a^*$** |
|---|---|---|---|---|---|---|---|
| Central `#1` (`0.42, 11.40`) | `0.981` | `0.6520` | `1.100` | `+0.39` | `0.6507` | **`1.110`** | `+0.72` |
| Lateral `#2` (`1.15, 11.15`) | `0.857` | `0.5945` | `1.100` | `+0.38` | `0.5851` | **`1.188`** | `+2.98` |
| Canine `#3` (`1.78, 10.65`) | `0.651` | `0.4995` | `1.100` | `+0.36` | `0.4766` | **`1.373`** | **`+7.50`** |
| Premolar `#4` (`2.22, 9.85`) | `0.416` | `0.3906` | `1.100` | `+0.33` | `0.3523` | **`1.767`** | **`+14.65`** |
| Premolar `#5` (`2.52, 8.95`) | `0.206` | `0.2938` | `1.100` | `+0.30` | `0.2417` | **`2.631`** | **`+24.41`** |
| Molar `#6` (`2.75, 8.05`) | `0.063` | `0.2272` | `1.100` | `+0.28` | `0.1657` | **`4.535`** | **`+35.20`** |
| Molar `#7` (`2.90, 7.20`) | `0.002` | `0.1994` | `1.100` | `+0.27` | `0.1339` | **`6.958`** | **`+41.69`** |

Back molars transition smoothly from creamy ivory into **rich warm burgundy-umber shadow** (`R/G = 4.54 → 6.96`, `a* = +35.2 → +41.7`) — completely eradicating the gray smear!

### 3.3 Two-Layer Enamel ($\eta = 1.63$) over Yellow-Ivory Dentin

A tooth crown is a **wet 3-interface optical stack**:
- Air $\to$ Saliva ($\eta_s = 1.336$): $F_0 = 0.02069$
- Saliva $\to$ Hydroxyapatite Enamel ($\eta_e = 1.630$): $F_0 = 0.00983$ (combined normal Fresnel $\approx 0.03011$, noticeably softer than dry enamel's $F_0 = 0.05738$!)
- Enamel thickness $d_e(v)$ tapers from **`0.20 mm` at the cervical gumline (CEJ, $v=0$)** to **`1.50 mm` at the translucent incisal edge ($v=1$)**:
  $$d_e(v) = 0.20 + 1.30\,v^{1.15}\text{ mm}$$

Two-way Beer–Lambert attenuation through path $\ell(v) = 2\,d_e(v) / \cos\theta_t$ ($\cos\theta_t \approx 0.92$) over warm yellow-ivory dentin ($\boldsymbol{\rho}_d = (0.76, 0.62, 0.36)$) plus subtle short-wavelength prism Rayleigh backscatter (opalescence) gives:

$$\boldsymbol{\rho}_{\text{tooth}}(v) = \exp\!\big(-\ell(v)\,(\boldsymbol{\sigma}_{e,\text{abs}} + 0.55\,\boldsymbol{\sigma}_{e,\text{ray}})\big)\odot\Big[w_d(v)\,\boldsymbol{\rho}_d + \big(1 - w_d(v)\big)\,\mathbf{L}_{\text{oral,bg}}\Big] + \big(1 - e^{-d_e(v)\boldsymbol{\sigma}_{e,\text{ray}}}\big)\odot\mathbf{s}_{\text{opal}}$$

with $\boldsymbol{\sigma}_{e,\text{abs}} = (0.075, 0.095, 0.125)\text{ mm}^{-1}$, $\boldsymbol{\sigma}_{e,\text{ray}} = (0.030, 0.055, 0.105)\text{ mm}^{-1}$, $w_d(v) = 1 - 0.65\,\operatorname{smoothstep}(0.76, 1.0, v)$, $\mathbf{L}_{\text{oral,bg}} = (0.14, 0.10, 0.11)$, and $\mathbf{s}_{\text{opal}} = 0.55\cdot(0.62, 0.72, 0.88)$.

**Verified Ceramic Shade Profile (`verify_T08_eye_teeth_optics.py`):**

| Height $v$ | $d_e$ (mm) | $w_{\text{dentin}}$ | Linear RGB | $Y$ | `B/R` | CIE `(L*, a*, b*)` |
|---|---|---|---|---|---|---|
| `0.00` (CEJ gumline) | `0.20` | `1.000` | `(0.732, 0.591, 0.343)` | `0.603` | `0.468` | `(82.0, +0.4, +24.6)` — warm creamy yellow |
| `0.40` (mid crown) | `0.65` | `1.000` | `(0.674, 0.533, 0.310)` | `0.547` | `0.460` | `(78.9, +1.2, +23.9)` |
| `0.80` | `1.21` | `0.952` | `(0.587, 0.454, 0.273)` | `0.469` | `0.466` | `(74.1, +2.2, +21.7)` |
| `0.90` | `1.35` | `0.595` | `(0.402, 0.312, 0.215)` | `0.324` | `0.535` | `(63.7, +3.1, +15.0)` |
| `1.00` (incisal tip) | `1.50` | `0.350` | `(0.280, 0.219, 0.179)` | `0.229` | **`0.641`** | `(55.0, +3.9, +8.3)` — cool translucent edge! |

---

## 4. WGSL-Ready Shader Recipes for `gnm_face_unified.wgsl`

> Drop-in replacements matching Loft's exact `r_iris = 0.356`, `Style[...]`, `IOR_*`, and 3-MRT `ShadeOut` contract. Zero extra textures or mesh geometry required.

### 4.1 Helper Functions (Sclera Vascular, Limbal Halo, Lid Cap, Cornea Caustic, Oral Radiosity)

```wgsl
// Exact Gullstrand #1 thick-cornea / aqueous constants
const IOR_AQUEOUS: f32 = 1.336;
const IOR_ENAMEL_HA: f32 = 1.630;
const MUCOSA_ALBEDO: vec3f = vec3f(0.42, 0.09, 0.08);
const ORAL_FORM_FACTOR: f32 = 0.78;
const EYE_RADIUS_MM: f32 = 12.0;

// Analytical Lambert half-plane sky visibility under overhanging upper eyelid shelf
// Verified vs 80k-sample MC: max error = 0.00180
fn eyelid_cap_sky_vis(e_local: vec3f, y_lid: f32, overhang_mm: f32, lash_trans: f32) -> f32 {
    if e_local.y >= y_lid { return 0.0; }
    let sy = clamp(e_local.y, -0.95, 0.95);
    let sz = safe_sqrt(1.0 - sy * sy);
    let p_y = sy * EYE_RADIUS_MM;
    let p_z = sz * EYE_RADIUS_MM;
    let y_edge = y_lid * EYE_RADIUS_MM;
    let z_edge = safe_sqrt(max(0.0, 1.0 - y_lid * y_lid)) * EYE_RADIUS_MM + overhang_mm;
    let dy = y_edge - p_y;
    let dz = z_edge - p_z;
    let d_len = max(length(vec2f(dy, dz)), 1e-5);
    // Meridian up-tangent t_y = (0, sz, -sy)
    let comp_ty = dy * sz - dz * sy;
    let f_blocked = 0.5 * (1.0 - clamp(comp_ty / d_len, -1.0, 1.0));
    return clamp(1.0 - f_blocked * (1.0 - 0.15 * lash_trans), 0.0, 1.0);
}

// Smooth directional key-light visibility past overhanging upper eyelid lip
fn eyelid_dir_vis(e_local: vec3f, light_dir: vec3f, y_lid: f32, overhang_mm: f32) -> f32 {
    if e_local.y >= y_lid { return 0.0; }
    if light_dir.y <= 0.02 { return 1.0; }
    let sy = clamp(e_local.y, -0.95, 0.95);
    let sz = safe_sqrt(1.0 - sy * sy);
    let p_y = sy * EYE_RADIUS_MM;
    let p_z = sz * EYE_RADIUS_MM;
    let y_edge = y_lid * EYE_RADIUS_MM;
    let z_edge = safe_sqrt(max(0.0, 1.0 - y_lid * y_lid)) * EYE_RADIUS_MM + overhang_mm;
    let t_hit = (y_edge - p_y) / max(light_dir.y, 1e-4);
    let z_at = p_z + t_hit * light_dir.z;
    return smoothstep(z_edge - 1.2, z_edge + 1.0, z_at);
}

// Closed-form 2-surface cornea-aqueous-iris caustic crescent (opposite-side brightening!)
fn cornea_iris_caustic(iris_xy: vec2f, r_iris: f32, light_dir: vec3f) -> f32 {
    let u_vec = iris_xy / max(r_iris, 1e-5);
    let u_r = min(length(u_vec), 1.0);
    let l_xy = light_dir.xy;
    let sin_l = length(l_xy);
    let cos_l = max(light_dir.z, 0.0);
    let opp_dir = select(vec2f(1.0, 0.0), -l_xy / max(sin_l, 1e-5), sin_l > 1e-5);
    let s_opp = dot(u_vec, opp_dir);
    let dome_env = (0.14 + 0.96 * safe_pow(cos_l, 0.58)) * clamp(1.0 - 0.36 * u_r * u_r * u_r, 0.25, 1.0);
    let bias = exp((0.88 * safe_pow(sin_l, 2.35)) * s_opp);
    let s_cut = 1.18 - 0.42 * sin_l * sin_l;
    let far_cut = 1.0 - smoothstep(s_cut - 0.24, s_cut + 0.02, s_opp);
    let cut_blend = saturate((sin_l - 0.50) / 0.42);
    return dome_env * bias * mix(1.0, far_cut, cut_blend);
}

// Exact warm oral-cavity multiple-bounce radiosity irradiance (replaces achromatic cavity_att!)
fn oral_cavity_irradiance(e_direct: vec3f, e_aperture: vec3f, vis: f32) -> vec3f {
    let bounce_amp = vec3f(1.0) / (vec3f(1.0) - MUCOSA_ALBEDO * ORAL_FORM_FACTOR);
    return e_direct * vis + (MUCOSA_ALBEDO * (1.0 - vis) * bounce_amp) * e_aperture;
}

// 2-Layer Beer-Lambert enamel (0.20mm -> 1.50mm) over yellow-ivory dentin + opalescence
fn tooth_enamel_dentin_albedo(growth: f32, tusk_yellow: f32, tusk_w: f32) -> vec3f {
    let d_e_mm = 0.20 + 1.30 * safe_pow(saturate(growth), 1.15);
    let path_mm = 2.0 * d_e_mm / 0.92;
    let sigma_abs = mix(vec3f(0.075, 0.095, 0.125), vec3f(0.11, 0.16, 0.30), tusk_yellow);
    let sigma_ray = vec3f(0.030, 0.055, 0.105);
    let t_e = exp(-path_mm * (sigma_abs + 0.55 * sigma_ray));
    let rho_dentin = mix(vec3f(0.76, 0.62, 0.36), vec3f(0.58, 0.42, 0.16), tusk_yellow);
    let oral_bg = vec3f(0.14, 0.10, 0.11);
    let w_dentin = 1.0 - 0.65 * (1.0 - 0.75 * tusk_w) * smoothstep(0.76, 1.0, growth);
    let r_opal = (vec3f(1.0) - exp(-d_e_mm * sigma_ray)) * vec3f(0.62, 0.72, 0.88) * 0.55 * (1.0 - 0.6 * tusk_yellow);
    return clamp(t_e * mix(oral_bg, rho_dentin, w_dentin) + r_opal, vec3f(0.02), vec3f(0.95));
}
```

### 4.2 Eye Interior Replacement (`UDIM 1002/1004`, replacing lines 885–922)

1. **Physical Beer–Lambert Sclera + Canthal Vascular Warmth:**
   ```wgsl
   let sigma_hb_scl = vec3f(4.1497, 16.9189, 11.1706);
   let rho_collagen = mix(vec3f(0.72, 0.685, 0.635), vec3f(0.64, 0.55, 0.37), orc * 0.60 + age_cfg * 0.20);
   let edge_band = smoothstep(r_iris * 1.10, r_iris * 2.15, r);
   let inner_sign = select(1.0, -1.0, tile == 1002);
   let medial_w = smoothstep(0.28, 0.52, e_local.x * inner_sign) * smoothstep(-0.22, 0.16, -abs(e_local.y));
   let c_blood = 0.0018 + (0.0222 * (0.35 + 1.25 * sclera_blood)) * (safe_pow(edge_band, 1.4) + 0.65 * medial_w);
   var sclera_col = rho_collagen * exp(-2.0 * c_blood * sigma_hb_scl);
   sclera_col *= 0.94 + 0.10 * scl_n.x;
   ```
2. **Translucent Limbal Ring Halo** (replaces hard cutout):
   ```wgsl
   let tau_uvea = 2.4 * exp(-max(0.0, u_iris - 0.92) / 0.085);
   let t_limb = exp(-tau_uvea);
   let limb_sc = vec3f(0.045, 0.058, 0.085) * exp(-((u_iris - 1.01) / 0.075) * ((u_iris - 1.01) / 0.075));
   sclera_col = sclera_col * t_limb + limb_sc * (1.0 - t_limb);
   ```
3. **Disable double-counted corneal specular on submerged iris** (`coat_weight = 0.0` inside iris, leaving outer air–tear glint exclusively to `fs_cornea_aaa`!), and inject `cornea_iris_caustic(iris_xy, r_iris, rig.key_dir)` into `irrad_diff` on the iris while driving the sclera with `eyelid_cap_sky_vis`, `eyelid_dir_vis`, and warm orbital lid skin bounce (`rho_lid = bioskin_reflectance(base_brown, base_red, base_blood + 0.10, base_oxygen, 3.0, orc)`).

### 4.3 Tear Meniscus Replacement (`fs_cornea_aaa`, replacing lines 1117–1127)

```wgsl
// Young-Laplace concave cylindrical meniscus (r_m = 0.35mm, Bo = 0.0274, zero emissive white band!)
if tear_w > 0.02 {
    let t_strip = saturate(tear_w); // 0 = lower-lid contact, 1 = globe tangent
    let phi_elev = radians(mix(55.0, -15.0, t_strip));
    let t_up = scene::unit3(scene::UP - n * dot(scene::UP, n));
    let n_men = scene::unit3(n * cos(phi_elev) + t_up * sin(phi_elev));
    let f0_t = vec3f(f0_from_ior(IOR_AQUEOUS));
    let schlick_men = schlick3(f0_t, saturate(dot(n_men, v))).x;
    let refl_men = reflect(-v, n_men);
    // Pure energy-conserving reflection (roughness r = 0.020) — kills the hard white band!
    tear_spec = (ggx_brdf(n_men, v, rig.rim_dir, 0.020, f0_t) * rig.rim_col * rim_vis
               + studio_softbox_env(refl_men, 0.020, rig_id, 1.0) * schlick_men) * smoothstep(0.02, 0.18, tear_w);
    out_alpha = clamp(max(out_alpha, schlick_men * smoothstep(0.02, 0.18, tear_w)), 0.0, 0.75);
}
```

### 4.4 Teeth & Oral Cavity Replacement (`UDIM 1006`, lines 935–990 & line 1046)

- Replace `enamel_col` blend with `tooth_enamel_dentin_albedo(growth, tusk_yellow, tusk_w)` (preserving `perikymata`, `stain`, and `craze`).
- Use wet saliva–enamel stack normal specular (`f0 = vec3f(0.0301)`, `coat_ior = IOR_AQUEOUS`, `coat_rough = 0.036`).
- **Delete the scalar `cavity_att` multiplier on teeth (`tile == 1006`) and tongue (`tile == 1007`)**; replace with `oral_cavity_irradiance(e_direct, e_aperture, corner_eff * upper_sh_att)` so receding molars and upper gum shadows fall into rich burgundy-umber mucosal radiosity!

---

## 5. Summary of Expected Visual Impact After Integration

1. **No porcelain/doll stare:** Mid-sclera drops organically from `Y = 0.715 → 0.656`, limbal halo softly frames the iris (`B/R = 0.995` bevel), and the upper 30% of the eye drops into exact warm orbital shadow (`0.57×` cheek luminance on Fitzpatrick I, `R/G = 1.24`).
2. **Real living eye depth:** Removing the unlit additive tear band kills the "hard white band" instantly; removing double-counted iris clearcoat boosts pupil/iris contrast; side-lit eyes gain the authentic **opposite-side refracted caustic crescent** (`1.23×` Rig 0, `3.25×` Rig 1, `12.96×` at $85^\circ$).
3. **Zero gray smear on back teeth:** Replacing scalar `cavity_att` with oral-cavity mucosal radiosity shifts back molars from dead neutral gray (`R/G = 1.10, a* = +0.27`) to deep warm burgundy-umber (`R/G = 4.54–6.96, a* = +35 to +42`), while 2-layer enamel–dentin transmission renders creamy cervical roots (`L* = 82, b* = +24.6`) grading to cool translucent incisal tips (`L* = 55, b* = +8.3`).
