# T11 [Neon] — Unified Biophysical Story-State Field Theory: Scars, Burns, Bruising, Aging & Acute Physiology

> **Session:** 2026-12-26 Frontier Graphics Theory Session (Track T11 — Way-3 Frontier Invention)  
> **Verification Script (`f64`):** [`scripts/verify_T11_story_biophysics.py`](../scripts/verify_T11_story_biophysics.py) (pure `numpy` `float64`, **5/5 suites passing**, run via `uv run --with numpy python ...`)  
> **Cross-Track Couplings:** [T03 BioSkin 6-Band & Sebum AWD](T03_bioskin_chromophores_and_awd_sebum.md) · [T04 Bilayer Wrinkle Buckling & Membrane PDE](T04_dynamic_wrinkles_bilayer_buckling.md) · [T06 Kirchhoff–Cosserat Grooms](T06_procedural_grooms_cosserat_and_fields.md) · [T07 Oriented Vellus Fuzz & Glints](T07_vellus_fuzz_and_micro_skin_glints.md)  
> **Ground-Truth Context Audited:** [`16_TRIPLE_A_MAP.md`](/Users/nicholasbardy/git/skyrim_max/frontier/16_TRIPLE_A_MAP.md) (§4 *"Invent: nobody has it — One story change that hits all three: a burn that changes shape, skin and hair roots together"*), [`PROGRESS.md`](/Users/nicholasbardy/git/skyrim_max/frontier/PROGRESS.md) (*"Hiding triangles for a wound makes a hole, not a wound"*), [`gnm_face_unified.wgsl`](../../../out/aaa_hero_unified/gnm_face_unified.wgsl), [`gnm_shared_scene.wgsl`](../../../out/aaa_hero_unified/gnm_shared_scene.wgsl#L100-L128) (`orc_scar_eval`)  
> **Loft Architectural Contract:** **`0 LOC` in `crates/`** — 100% composable `.wgsl` compute + fragment modules and `.loft` stdlib definitions, total GPU memory footprint **`385.53 KiB` (`0.294%` of the 128 MB cross-device budget)**.

---

## 0. Executive Thesis & Audit of Current Wound/Scar Limitations

No production engine in games or film possesses a **single mathematical story-state field** $\mathcal{S}(\mathbf{u}, t_{\text{story}})$ on a character's anatomical manifold $\mathcal{M}$ where a single gameplay or narrative event—a sword slash, a thermal burn, a blunt impact bruise, years of sun exposure, or a burst of rage/exertion—**simultaneously and self-consistently updates Shape, Skin Optics, Dynamic Wrinkle Mechanics, 3D Hair Grooms, AND Vellus Peach Fuzz** from one coupled continuum PDE.

### Forensic Audit of Today's Ad-Hoc Scar (`orc_scar_eval` & `gnm_face_unified.wgsl`)

Auditing [`gnm_shared_scene.wgsl:100–128`](../../../out/aaa_hero_unified/gnm_shared_scene.wgsl#L100-L128) and [`gnm_face_unified.wgsl:631–804`](../../../out/aaa_hero_unified/gnm_face_unified.wgsl#L631-L804) alongside [`PROGRESS.md`](/Users/nicholasbardy/git/skyrim_max/frontier/PROGRESS.md) reveals why current scars/wounds read as decals or broken geometry:

| Current Mechanism | Exact Failure Mode | Unified T11 Biophysical Replacement |
|---|---|---|
| `orc_scar_eval(q_cm)` (`gnm_shared_scene.wgsl:100`) | Hardcoded 2-segment polyline SDF in rest head coords outputting only `(core, rim)` scalars in the fragment shader. Zero mechanical deformation! | Parametric `StoryEvent[16]` driving a **morphoelastic contracture eigenstrain** $\boldsymbol{\varepsilon}_g(\mathbf{u}, \tau)$ solved by T04's exact 2D SPD membrane PDE. |
| *"Hiding triangles for a wound"* (`PROGRESS.md`) | Deleting/discarding mesh faces creates an empty geometric hole with paper-thin rim edges, breaking SSS and silhouette continuity. | Continuous **recessed depth + rolled lip normal profile** $h_w(\mathbf{u}, \tau)$ + myofibroblast inward pull $\mathbf{u}_c(\mathbf{u})$ (**zero triangle deletion**). |
| Hardcoded RGB scar tints (`(0.46, 0.34, 0.30)` / `(0.60, 0.20, 0.17)`) (`gnm_face_unified.wgsl:784–788`) | Static painted color with no healing chronology, breaks on dark skin, and violates dermal radiative transfer. | Vascular/collagen/melanin healing kinetics ($\tau \in [0, \infty)$) fed straight into **T03's 6-band spectral Saunderson Kubelka–Munk** (crimson granulation $\to$ pale fibrotic ivory). |
| Isotropic roughness drop `-0.18 * scar_core` (`gnm_face_unified.wgsl:799`) | Produces uniform plastic shine instead of real scar tissue's silky directional sheen. | **Aligned Type-I collagen 2×2 Monge covariance** $\mathbf{C}_{\text{scar}}$ + pore obliteration (`C_pore -> 0`), yielding `1.98×` anisotropic specular stretch! |
| Fragment-only `brow_arch`/`beard_under` masking (`gnm_face_unified.wgsl:661–711`) | Hides painted under-tint only; **3D T06 scalp/beard/brow/lash strands and T07 vellus fuzz ignore the scar** and sprout straight through scar tissue! | **Depth-graded follicle survival mask** $m_{\text{fol}}^{(g)}(\mathbf{u})$ + **contracture Jacobian follicle tilt** coupling T06 roots AND T07 vellus $\tau_0, \mathbf{t}_f$. |

---

## 1. Unified Field Architecture: One `385.5 KiB` Story-State Tensor $\mathcal{S}(\mathbf{u}, t_{\text{story}})$

We represent the complete character narrative history on the GNM template head UV chart $\mathcal{M}$ via **two compact GPU objects** (`0 LOC in crates/`):

1. **Compact Parametric Event List `StoryEvent[16]` (`1024 B`)** + **`SweatBead[16]` (`512 B`)** + **`StoryPhysioUBO` (`32 B`)**:
   Every narrative event is authored/triggered by gameplay or an LLM as a 64-byte typed struct:
   ```wgsl
   struct StoryEvent {
       kind_flags: u32,       // 0=NONE, 1=LACERATION, 2=BURN, 3=BRUISE, 4=FROSTBITE
       seed: u32,             // deterministic organic jaggedness / follicle hash
       t_onset_days: f32,     // story timestamp when injury occurred
       severity: f32,         // [0,1] depth/hematoma load/keloid propensity
       p0_uv: vec2f,          // start UV (or burn/bruise center UV)
       p1_uv: vec2f,          // end UV (for laceration axis t_w)
       width_mm: f32,         // half-width or burn/bruise radius [mm]
       depth_mm: f32,         // peak dermal injury depth z_inj [0.3 .. 4.5 mm]
       keloid_bias: f32,      // -1 = atrophic depressed, 0 = flush, +1 = hypertrophic ridge
       pih_factor: f32,       // post-inflammatory hyperpigmentation vs hypopigmentation
       aux: vec4f,            // extra control point / curve bend / thermal gradient
   };
   ```
2. **Unified `128×128` 3-Slice `RGBA16F` Story-State Atlas (`384.0 KiB` total, `0.294%` of 128 MB budget):**
   - **Slice 0 — `StoryMech` (`128 KiB`):** `(u_cx_mm, u_cy_mm, h_wound_mm, stiff_mult)` — solved tangential contracture displacement $\mathbf{u}_c(\mathbf{u})$, continuous normal trough/ridge displacement $h_w(\mathbf{u})$, and local dermal/epidermal modulus multiplier $E_{\text{eff}}/E_0$.
   - **Slice 1 — `StoryOptic` (`128 KiB`):** `(H_extrav, V_biliv, R_bilir, dC_mel_story)` — extravasated dermal hemoglobin, biliverdin IX-$\alpha$, albumin-bound bilirubin, and story melanin shift (hypopigmentation/PIH/lentigines).
   - **Slice 2 — `StoryFollSweat` (`128 KiB`):** `(z_inj_mm, S_col_cos2a, S_col_sin2a, h_sweat_um)` — dermal injury depth (drives depth-graded T06/T07 follicle survival $m_{\text{fol}}^{(g)}$), nematic aligned-collagen order tensor $\mathbf{Q}_{\text{col}} = S_{\text{col}}(\cos 2\alpha, \sin 2\alpha)$, and local eccrine sweat film thickness $h_s(\mathbf{u}, t)$.

```mermaid
flowchart LR
    EV["StoryEvent[16] + Age/UV + Arousal"] --> CS["Loft Compute Pass (128x128)<br/>1. T04 Membrane Contracture PDE<br/>2. Randeberg 4-Species Bruise PDE<br/>3. Aging / Windkessel / Sweat Film"]
    CS --> S0["Slice 0: StoryMech<br/>(u_c, h_w, E_mult)"]
    CS --> S1["Slice 1: StoryOptic<br/>(H, V, BR, dMel)"]
    CS --> S2["Slice 2: StoryFollSweat<br/>(z_inj, Q_col, h_s)"]

    S0 --> P1["Shape + T04 Buckling<br/>Radiating Puckers + Aging lambda_w"]
    S0 --> P3["T06 Hair + T07 Vellus<br/>Edge-Follicle Tilt F_c"]
    S1 --> P2["T03 6-Band BioSkin<br/>Scars, Bruises, Flush, Pallor"]
    S2 --> P2
    S2 --> P3["T06 Hair + T07 Vellus<br/>Depth-Graded m_fol + Greying"]
```

**Zero-Event Identity Theorem (verified in Suite 5 to `0.00e+00`):** When all 16 `StoryEvent` slots are empty, `age = 20`, `phi_v = 0`, and `h_sweat = 0`, $\mathbf{u}_c \equiv \mathbf{0}$, $h_w \equiv 0$, $H = V = R \equiv 0$, $m_{\text{fol}} \equiv 1$, and $\mathbf{C}_{\text{total}} \equiv \mathbf{F}^{-\top}\mathbf{C}_{\text{pore}}\mathbf{F}^{-1} + \mathbf{C}_{\text{wrinkle}}$—reducing **identically** to the baseline T03/T04/T06/T07 pipeline.

---

## 2. Pillar 1 — Laceration / Scar & Burn Contracture Mechanics (Shape + Skin + Hair Simultaneously)

### 2.1 Morphoelastic Myofibroblast Contracture Tensor & Membrane Equilibrium

Following Rodriguez–Hoger–McCulloch (1994) and Vermolen–Javierre (2012), we decompose the 2D tangential surface deformation gradient on the skull manifold $\mathcal{M}$ multiplicatively into an elastic response $\mathbf{F}_e$ and an inelastic **myofibroblast contracture eigenstrain** $\mathbf{F}_g(\mathbf{u}, \tau_{\text{heal}})$:
$$
\mathbf{F} = \mathbf{F}_e\,\mathbf{F}_g, \qquad \mathbf{F}_g(\mathbf{u}, \tau) = \mathbf{I} - \gamma_\perp(\mathbf{u}, \tau)\,\mathbf{n}_w\mathbf{n}_w^\top - \gamma_\parallel(\mathbf{u}, \tau)\,\mathbf{t}_w\mathbf{t}_w^\top,
$$
where $\tau_{\text{heal}} = \max(0, t_{\text{story}} - t_{\text{onset}})$ is wound age, $\mathbf{t}_w(\mathbf{u})$ is the unit tangent along a laceration curve $\Gamma_w$, and $\mathbf{n}_w(\mathbf{u})$ is the across-wound unit normal. In small-to-moderate linearized eigenstrain $\boldsymbol{\varepsilon}_g = \mathbf{F}_g - \mathbf{I} = -D(\mathbf{u})\bigl(\gamma_\perp(\tau)\,\mathbf{n}_w\mathbf{n}_w^\top + \gamma_\parallel(\tau)\,\mathbf{t}_w\mathbf{t}_w^\top\bigr)$:
- **Linear slash / laceration:** myofibroblasts bridge the wound gap preferentially perpendicular to the cut ($\gamma_\perp \approx 0.36$, $\gamma_\parallel \approx 0.08$), drawing the wound lips tightly inward across $\mathbf{n}_w$.
- **Focal thermal burn:** isotropic dermal destruction ($D(\mathbf{u}) = 1 - \operatorname{smoothstep}(R_b - w_t, R_b + w_t, \|\mathbf{u} - \mathbf{u}_0\|)$) induces isotropic core shrinkage ($\gamma_\perp = \gamma_\parallel = \gamma_{\text{burn}} \approx 0.34$).

The elastic constitutive stress is $\boldsymbol{\sigma}_e = \mathbb{C}(\mathbf{u}, \tau) : \bigl(\operatorname{sym}(\nabla_s \mathbf{u}_c) - \boldsymbol{\varepsilon}_g(\mathbf{u}, \tau)\bigr)$, where mature fibrotic scar collagen stiffens the dermis by $E_{\text{scar}}(\mathbf{u}, \tau) = E_0\bigl(1 + 2.5\text{–}3.5\,D(\mathbf{u})\,f_{\text{fibro}}(\tau)\bigr)$. Minimizing total membrane + SMAS fascia tether energy
$$
\Pi[\mathbf{u}_c] = \frac{1}{2}\int_{\mathcal{M}} \bigl(\operatorname{sym}(\nabla_s \mathbf{u}_c) - \boldsymbol{\varepsilon}_g\bigr) : \mathbb{C} : \bigl(\operatorname{sym}(\nabla_s \mathbf{u}_c) - \boldsymbol{\varepsilon}_g\bigr)\,dA + \frac{1}{2}\int_{\mathcal{M}} k_s(\mathbf{u})\,\|\mathbf{u}_c\|^2\,dA
$$
yields the **exact same SPD tangential membrane PDE as T04 §3.1** (reusing T04's live Red-Black Gauss–Seidel GPU solver verbatim!):
$$
\boxed{-\nabla_s \cdot \bigl[\mathbb{C}(\mathbf{u}, \tau) : \operatorname{sym}(\nabla_s \mathbf{u}_c)\bigr] + k_s(\mathbf{u})\,\mathbf{u}_c = -\nabla_s \cdot \bigl[\mathbb{C}(\mathbf{u}, \tau) : \boldsymbol{\varepsilon}_g(\mathbf{u}, \tau)\bigr].}
$$
**Physical Sign Verification:** Because $\boldsymbol{\varepsilon}_g < 0$ inside the wound core, the right-hand side $-\nabla_s\cdot(\mathbb{C}:\boldsymbol{\varepsilon}_g)$ acts as an **inward contractile boundary dipole** concentrated along $\partial D$, pulling surrounding intact dermis radially toward the wound center—pulling eyelids, brows, or lip corners naturally without tearing a single triangle!

### 2.2 Emergent Radiating Burn Puckers via T04 Bilayer Buckling (Zero Hand-Painted Puckers!)

Consider the finite nonlinear Green–Lagrange strain $\mathbf{E}_c = \frac{1}{2}(\mathbf{F}_c^\top\mathbf{F}_c - \mathbf{I})$ ($\mathbf{F}_c = \mathbf{I} + \nabla_s\mathbf{u}_c$) induced in the intact skin annulus $r > R_b$ around a contracting burn scar. Because the burn pulls the annulus radially inward ($u_r(r) < 0$), elementary cylindrical kinematics yields:
$$
\varepsilon_{rr} = \frac{\partial u_r}{\partial r} + \frac{1}{2}\left(\frac{\partial u_r}{\partial r}\right)^2 > 0 \quad (\text{radial tension}), \qquad
\varepsilon_{\theta\theta} = \frac{u_r(r)}{r} + \frac{1}{2}\left(\frac{u_r(r)}{r}\right)^2 < 0 \quad (\text{hoop compression!}).
$$
Passing $\mathbf{E}_c$ directly into **T04's exact bilayer buckling criterion** ($\Delta\varepsilon = \max(0, -\varepsilon_{\min} - \varepsilon_c)$):
1. The minimum principal strain is strictly azimuthal ($\varepsilon_{\min} = \varepsilon_{\theta\theta} < -\varepsilon_c$, wavevector $\hat{\mathbf{k}}^* = \hat{\mathbf{e}}_\theta$).
2. Therefore the buckled wrinkle crest tangent is $\hat{\mathbf{t}}_w = \mathbf{R}_{90^\circ}\hat{\mathbf{k}}^* = \hat{\mathbf{e}}_r$—**automatically nucleating radiating star-shaped puckered tension folds around the burn scar** with exact T04 amplitude $A = \frac{\lambda_w}{\pi}\sqrt{\Delta\varepsilon}$ and exact scale-invariant covariance $\mathbf{C}_{\text{wrinkle}} = 2\Delta\varepsilon\,\hat{\mathbf{k}}^*\hat{\mathbf{k}}^{*\top}$!

**Verified `f64` Results (`verify_T11_story_biophysics.py` Suite 1A, $65\times 65$ grid, $R_b = 9\text{ mm}$, $\gamma = 0.34$, $E_{\text{scar}} = 3.5\,E_0$):**
- PCG converged in `145` iterations to relative residual **`7.14e-12`**.
- Peak inward edge pull $|u_r| = \mathbf{2.288\text{ mm}}$ (smooth, topology-preserving contraction—**zero holes**).
- Surrounding annulus ($r \in [11, 20]\text{ mm}$): peak radial tension **`+24.19%`**, peak azimuthal hoop compression **`-17.02%`** (far exceeding $\varepsilon_c = 3.6\%$, buckling `864` annulus cells).
- **Radiating pucker alignment** $\mathbb{E}[|\hat{\mathbf{t}}_w \cdot \hat{\mathbf{e}}_r|] = \mathbf{0.999882}$ (`0.88°` RMS error from exact radial spokes!).
- Diagonal $26\text{ mm}$ facial slash ($\gamma_\perp = 0.36, \gamma_\parallel = 0.08$, Suite 1B): PCG converged in `250` iterations (`9.59e-12`), asymmetric cross-wound pull **`0.621 mm`**.

### 2.3 Continuous Normal Profile $h_w(\mathbf{u}, \tau)$ — Why We Never Delete Triangles

Instead of discarding mesh triangles for an open wound, every laceration/burn drives a smooth $C^2$ normal elevation field combining an acute recessed cleft / rolled lip with mature atrophic/hypertrophic remodeling:
$$
h_w(\mathbf{u}, \tau) = \bigl[h_{\text{acute}}(\tau) + h_{\text{mature}}(\tau)\bigr]\,\psi_{\text{core}}(\mathbf{u}) + h_{\text{lip}}(\tau)\,\psi_{\text{rim}}(\mathbf{u}),
$$
where:
- Fresh wound ($\tau < 14\text{ d}$): $h_{\text{acute}} = -d_{\text{gape}} e^{-\tau/10}$ depresses the cleft smoothly along $-\mathbf{n}$ while $h_{\text{lip}} > 0$ raises the swollen edematous wound margin (shaded with deep granulation/coagulum reflectance inside the recess, zero silhouette tear!).
- Mature scar ($\tau > 60\text{ d}$): $h_{\text{mature}} = \text{keloid\_bias}\cdot h_{\max}\,(1 - e^{-(\tau-14)/90})$ continuously interpolates between an **atrophic pitted depression** (`keloid_bias < 0`), a **flush normotrophic scar** (`0`), and a **raised hypertrophic/keloid ridge** (`+1`).

### 2.4 Healing Optics Timeline & Aligned Type-I Collagen Monge Covariance

Scar healing traverses four canonical dermatological phases parameterized smoothly by wound age $\tau$ (days):
$$
f_{\text{angio}}(\tau) = \frac{\tau}{\tau_p}\exp\!\left(1 - \frac{\tau}{\tau_p}\right) \;\;(\tau_p \approx 21\text{ d}), \qquad
f_{\text{fibro}}(\tau) = 1 - \exp\!\left(-\frac{\max(0, \tau - 14)}{\tau_f}\right) \;\;(\tau_f \approx 140\text{ d}),
$$
$$
C_h(\tau) = C_{h,0}\bigl(1 + 2.6\,f_{\text{angio}} - 0.75\,f_{\text{fibro}}\bigr), \qquad
d_e(\tau) = d_{e,0}\bigl(0.48 + 0.34(1 - e^{-\tau/45})\bigr),
$$
$$
C_m(\tau) = C_{m,0}\bigl(1 - 0.72\,f_{\text{fibro}}\bigr), \qquad
\mu'_{s,\text{derm}}(\tau) = \mu'_{s,\text{derm},0}\bigl(1 + 0.55\,f_{\text{fibro}}\bigr).
$$
Simultaneously, whereas intact dermis has isotropic basket-weave collagen + polygonal pores ($\mathbf{C}_{\text{pore}}$), scar tissue obliterates pores ($\mathbf{C}_{\text{pore}} \to (1 - D)\mathbf{C}_{\text{pore}}$, $w_{\text{oil}} \to (1 - D)w_{\text{oil}}$) and deposits **parallel aligned Type-I collagen bundles** along axis $\hat{\mathbf{a}}_{\text{col}}(\mathbf{u})$ with nematic order parameter $S_{\text{col}}(\tau) = 0.85\bigl(1 - e^{-\max(0, \tau - 10)/80}\bigr)$:
$$
\boxed{\mathbf{C}_{\text{scar}}(\mathbf{u}, \tau) = \bar{\sigma}_{\text{col}}^2(\tau)\Bigl[\bigl(1 - S_{\text{col}}\bigr)\,\hat{\mathbf{a}}_{\text{col}}\hat{\mathbf{a}}_{\text{col}}^\top + \bigl(1 + S_{\text{col}}\bigr)\,\hat{\mathbf{a}}_{\text{col}}^\perp(\hat{\mathbf{a}}_{\text{col}}^\perp)^\top\Bigr],}
$$
$$
\mathbf{C}_{\text{total}} = (1 - D)\,\mathbf{F}^{-T}\mathbf{C}_{\text{pore}}\mathbf{F}^{-1} + D\,\mathbf{C}_{\text{scar}} + \mathbf{C}_{\text{wrinkle}}, \qquad \alpha_i = \sqrt{\alpha_0^2 + 1.68\,\lambda_i(\mathbf{C}_{\text{total}})}.
$$
Notice that $\mathbf{C}_{\text{total}}$ is a nonnegative sum of symmetric positive-semidefinite matrices (verified strictly SPD across 500 random finite strains in Suite 5: $\lambda_{\min} \ge 0.00704 > 0$, asymmetry $\le 3.47 \times 10^{-18}$) and feeds straight into T03's anisotropic GGX roughness (`c_GGX = 0.84 -> 1.68 * lambda_i`) and Loft's [`continuum.wgsl`](../../../stdlib/materials/continuum.wgsl)!

**Verified Healing Timeline Through T03 6-Band BioSkin (Suite 1B, Fitz II intact: `L* = 56.0`, `R/G = 1.86`):**

| Wound Age $\tau$ | Clinical Phase | $C_h$ | $d_e$ (mm) | $S_{\text{col}}$ | Aniso $\alpha_\parallel / \alpha_\perp$ | Linear $\to$ sRGB `(0–255)` | `R/G` | Visual Read |
|---:|---|---:|---:|---:|---:|---|---:|---|
| **3 d** | Inflammatory | `0.0281` | `0.043` | `0.00` | `0.260 / 0.260` | `(168, 118, 106)` | `2.14` | Acute rosy erythema |
| **21 d** | **Granulation** | **`0.0535`** | `0.052` | `0.11` | `0.260 / 0.272` | `(163, 102,  96)` | **`2.73`** | **Angry crimson-pink (`L* = 49.7`)** |
| **90 d** | Remodeling | `0.0165` | `0.066` | `0.54` | `0.256 / 0.353` | `(176, 137, 119)` | `1.74` | Softening pink + emerging sheen |
| **365 d** | Early Mature | `0.0047` | `0.070` | `0.84` | `0.232 / 0.448` | `(194, 172, 150)` | `1.30` | Pale stretched sheen |
| **730 d** | **Mature Ivory** | **`0.0038`** | `0.070` | **`0.85`** | **`0.232 / 0.458`** (`1.98×`) | **`(196, 177, 155)`** | **`1.26`** | **Avascular fibrotic ivory (`L* = 73.3`), silky anisotropic highlight!** |

### 2.5 Coupled Depth-Graded Hair & Vellus Destruction + Edge-Follicle Tilt (T06 & T07)

Because hair follicles reside at distinct dermal stem-cell bulge depths $z_{\text{bulge}}^{(g)}$ (`0.40 mm` for T07 vellus fuzz, `1.25 mm` for T06 brows/lashes, `2.80 mm` for T06 terminal scalp/beard), comparing `StoryFollSweat.x` ($z_{\text{inj}}(\mathbf{u})$) against $z_{\text{bulge}}^{(g)}$ yields a single **physically depth-graded survival mask**:
$$
\boxed{m_{\text{fol}}^{(g)}(\mathbf{u}) = 1 - \operatorname{smoothstep}\!\bigl(0.75\,z_{\text{bulge}}^{(g)},\; 1.25\,z_{\text{bulge}}^{(g)},\; z_{\text{inj}}(\mathbf{u})\bigr).}
$$
- **Superficial 2nd-degree burn ($z_{\text{inj}} = 0.90\text{ mm}$):** kills T07 vellus peach fuzz completely (`m_fol = 0.000`, removing the backlit rim halo inside the shiny burn!) while sparing deep terminal beard/scalp roots (`m_fol = 1.000`).
- **Full-thickness 3rd-degree burn or deep slash ($z_{\text{inj}} = 3.80\text{ mm}$):** zeroes **all** follicles (`m_fol = 0.000` across vellus, brow, lash, beard, and scalp—carving a permanent gap straight through a T06 eyebrow or beard!).
- **T07 Vellus Coupling:** $\tau_0'(\mathbf{u}) = m_{\text{fol}}^{\text{vellus}}(\mathbf{u})\,\tau_0(\mathbf{u})$.
- **Surviving Margin Follicle Tilt (T06 root $\mathbf{d}_2(0)$ & T07 $\mathbf{t}_f$):** Anchored dermal roots push forward under the contracture Jacobian $\mathbf{F}_c = \mathbf{I} + \nabla_s\mathbf{u}_c$ and tilt toward the contracting scar gradient:
  $$
  \tilde{\mathbf{v}} = \operatorname{normalize}\!\bigl(\mathbf{F}_c\,\mathbf{v}_0 + \beta_{\text{tilt}}\,\nabla_s D(\mathbf{u})\bigr), \qquad \mathbf{n}' = \operatorname{normalize}\!\bigl(\mathbf{n}_0 - \nabla_s h_w(\mathbf{u})\bigr), \qquad \mathbf{d}_2'(0) = \cos\theta_{\text{elev}}\,\tilde{\mathbf{v}} + \sin\theta_{\text{elev}}\,\mathbf{n}'.
  $$
  In Suite 1A, surviving follicles at the burn margin ($r = 11\text{ mm}$) automatically deflect by **`13.46°`** toward the burn center, producing realistic hair splaying around healed brow/beard scars.

---

## 3. Pillar 2 — Temporal Bruise / Ecchymosis Reaction–Diffusion–Gravity PDE ($t \in [0, 14\text{ days}]$)

### 3.1 Four-Species Biochemical Cascade & 2D Dermal Transport PDE

Following Randeberg et al. (2006) (*Phys. Med. Biol.* 51:2009–2027) and Stam et al. (2010), blunt trauma ruptures subcutaneous/dermal capillaries, creating a deep blood pool $B_{\text{sub}}(\mathbf{u}, t)$ that percolates upward into dermal extravasated hemoglobin $H(\mathbf{u}, t)$ and degrades via macrophage heme oxygenase-1 and biliverdin reductase:
$$
B_{\text{sub}} \xrightarrow{k_{\text{up}}} H\;\text{(purple-violet deoxy-Hb)} \xrightarrow{k_1(\mathbf{u})} V\;\text{(green biliverdin IX-}\alpha\text{)} \xrightarrow{k_2} R\;\text{(yellow-ochre bilirubin)} \xrightarrow{k_3} \text{Lymphatics}.
$$
On the 2D dermal manifold with tangential gravity drift $\mathbf{v}_g(\mathbf{u}) = v_g\,\Pi_{\mathcal{M}}(\hat{\mathbf{g}})$ ($v_g \approx 0.45\text{ mm/day}$, explaining why a brow impact drains downward into a black eye!):
$$
\boxed{
\begin{aligned}
\partial_t B_{\text{sub}} &= D_B \Delta_s B_{\text{sub}} - \nabla_s \cdot (\mathbf{v}_g B_{\text{sub}}) - (k_{\text{up}} + k_{\text{clr},B})\,B_{\text{sub}}, \\
\partial_t H &= D_H \Delta_s H - \nabla_s \cdot (\mathbf{v}_g H) + k_{\text{up}}\,B_{\text{sub}} - k_1(\mathbf{u})\,H, \\
\partial_t V &= D_V \Delta_s V - \nabla_s \cdot (0.6\,\mathbf{v}_g V) + k_1(\mathbf{u})\,H - k_2\,V, \\
\partial_t R &= D_R \Delta_s R - \nabla_s \cdot (0.5\,\mathbf{v}_g R) + k_2\,V - k_3\,R,
\end{aligned}}
$$
with zero-flux Neumann boundary conditions ($\mathbf{n}_{\partial}\cdot\nabla_s C_i = 0$). Three real physiological effects emerge directly from the transport coefficients:
1. **Differential Molecular Diffusivity ($D_R = 2.80 > D_V = 2.20 > D_H = 1.15\text{ mm}^2/\text{day}$):** Small tetrapyrroles biliverdin ($583\text{ Da}$) and bilirubin ($585\text{ Da}$) diffuse $2\text{–}2.5\times$ faster than tetrameric hemoglobin ($64.5\text{ kDa}$), naturally outrunning the dark core to form a **green-yellow outer halo**.
2. **Peripheral Macrophage Invasion:** $k_1(\mathbf{u}) = k_{1,0}\bigl(0.80 + 0.70\,\text{periph}(\mathbf{u})\bigr)$ converts hemoglobin faster along the intact vascular rim than in the hypoxic core, reinforcing the classic **dark purple center + green-yellow ring** (`Rim (V+R)/H = 1.43` vs `Core = 0.93` on Day 6!).
3. **Rapid Extravasated Deoxygenation:** Stagnant dermal Hb loses oxygen on timescale $\tau_{\text{deox}} \approx 0.60\text{ d}$: $S_{\text{O2,extrav}}(t) = 0.22 + 0.48\,e^{-t/0.60}$, shifting day-0 bruised crimson rapidly to day-1–3 dark indigo-violet.

### 3.2 Critical Stoichiometric Discovery: 4 Hemes per Hb Tetramer $\to$ Exact 6-Band Biliverdin & Bilirubin Spectra

> [!IMPORTANT]
> **Physical Chemistry Catch (Verified in Suite 2):** Whole blood ($c_{\text{Hb}} = 150\text{ g/L} = 2.326\text{ mM}$ **tetrameric** Hb) carries **4 heme rings per hemoglobin molecule** ($c_{\text{heme}} = 9.302\text{ mM}$). Therefore $1\text{ mol}$ of degraded Hb yields **$4\text{ mol}$ of Biliverdin IX-$\alpha \to 4\text{ mol}$ of Albumin-Bound Bilirubin**! Using Prahl/Randeberg molar extinctions ($\varepsilon_{\text{biliv}}(385) = 51{,}000$, $\varepsilon_{\text{biliv}}(665) = 15{,}000$; $\varepsilon_{\text{bilir}}(458) = 55{,}000\text{ M}^{-1}\text{cm}^{-1}$), the exact absorption coefficients per unit equivalent whole-blood volume fraction are:
> $$\mu_{a,\text{biliv}}(\lambda) = \ln(10)\,c_{\text{heme}}\,\varepsilon_{\text{biliv}}(\lambda), \qquad \mu_{a,\text{bilir}}(\lambda) = \ln(10)\,c_{\text{heme}}\,\varepsilon_{\text{bilir}}(\lambda), \qquad \ln(10)\,c_{\text{heme}} = 0.0214193\;\text{M}.$$
> Evaluated at **T03's exact 6 spectral nodes** `(442, 488, 528) & (568, 608, 662) nm`:
> - **`BILIV_LO / HI` ($\text{cm}^{-1}$):** `(268.0, 10.9, 0.34)` and `(16.7, 134.9, 323.5)` — absorbs blue + deep red, transmits emerald/olive green at `488–568 nm`!
> - **`BILIR_LO / HI` ($\text{cm}^{-1}$):** `(1152.9, 605.7, 31.3)` and `(0.24, 0.00, 0.00)` — massive blue-cyan notch (`442–488 nm`), completely transparent in green+red (`528–662 nm`) $\implies$ **exact clinical yellow-ochre**!

Adding `c_hb_extrav * bl_ext + c_biliv * BILIV + c_bilir * BILIR` to `mua_d` in T03's `bioskin_spectral6_rgb` costs **6 `fma` ops and zero extra textures**!

### 3.3 Verified 14-Day Bruise Chromaticity: Fitzpatrick II vs. Fitzpatrick V (`verify_T11` Suite 2)

Solved with flux-conservative upwind RK2 (`dt = 0.02 d`, `700` steps) on a `65×65` mm patch:
- **Exact Heme Mass Conservation** $\max_t |M_{\text{tot}}(t) + M_{\text{cleared}}(t) - M_0|/M_0 = \mathbf{7.98 \times 10^{-16}}$ (IEEE-754 machine epsilon!).
- **Gravity Centroid Drift (Day 0 $\to$ Day 13):** **`+4.63 mm` downward**.
- **Day-6 Concentric Ring Halo:** Outer rim `(V+R)/H = 1.43` vs Core `0.93` (**$1.54\times$ greener/yellower rim**).

#### Fitzpatrick II (Fair Skin — Intact `sRGB (166, 125, 106)`, `Lab (56.0, +13.2, +16.8)`)

| Day | Core $(H, V, R)$ | Core sRGB `(0–255)` | Core `L*` | Core `a*` | Core `b*` | $\Delta E_{00}$ | Rim sRGB `(0–255)` | Clinical Color Read |
|---:|---|---|---:|---:|---:|---:|---|---|
| **0** | `(0.0280, 0.0000, 0.0000)` | `(154, 104,  94)` | `49.1` | `+18.6` | `+14.0` | `8.5` | `(163, 118, 102)` | Fresh crimson-red impact |
| **1** | `(0.0763, 0.0079, 0.0017)` | `(114,  91,  83)` | `40.6` | `+8.4` | **`+8.2`** | `16.4` | `(133, 106,  91)` | Dark purple-violet (`db* = -8.62`!) |
| **3** | `(0.0810, 0.0203, 0.0127)` | `(101,  89,  77)` | **`38.5`** | `+3.0` | `+8.5` | **`19.8`** | `(118, 103,  84)` | Deep indigo-slate bruise peak |
| **6** | `(0.0468, 0.0189, 0.0245)` | `(108,  95,  74)` | `41.0` | **`+1.4`** | `+13.7` | `19.0` | `(124, 108,  80)` | **Olive-green (`da* = -11.76`!) + ochre rim** |
| **9** | `(0.0231, 0.0114, 0.0227)` | `(121, 104,  75)` | `44.9` | `+2.2` | `+18.6` | `15.9` | `(135, 114,  81)` | **Yellow-ochre (`db* = +1.79` vs intact)** |
| **13** | `(0.0084, 0.0047, 0.0136)` | `(139, 114,  81)` | `49.7` | `+5.2` | **`+21.9`** | `11.0` | `(150, 120,  88)` | **Fading golden-amber (`db* = +5.07`, `+13.69` vs Day 1!)** |

#### Fitzpatrick V (Dark Skin — Intact `sRGB (76, 45, 32)`, `Lab (22.0, +12.7, +14.4)`) — Same Exact PDE!

| Day | Core sRGB `(0–255)` | Core `L*` | Core `a*` | Core `b*` | $\Delta E_{00}$ | Rim sRGB `(0–255)` | Physical Read (Why Dark Skin Looks Real!) |
|---:|---|---:|---:|---:|---:|---|---|
| **0** | `(73, 42, 32)` | `20.6` | `+13.3` | `+12.1` | `2.2` | `(75, 44, 32)` | Subtle warm darkening |
| **1** | `(61, 40, 32)` | `18.3` | `+8.7` | `+9.1` | `4.9` | `(67, 42, 32)` | Deep plum-umber contusion |
| **3** | **`(56, 40, 31)`** | **`17.6`** | `+6.3` | `+8.5` | **`6.8`** | `(62, 42, 31)` | **Deep charcoal-plum (`dL* = -4.36`, max chroma `C* = 18.0`)** |
| **6** | `(58, 41, 31)` | `18.2` | `+6.3` | `+9.6` | `6.4` | `(63, 43, 31)` | Muted dark bronze-olive |
| **9** | `(62, 42, 31)` | `19.2` | `+7.5` | `+11.2` | `5.0` | `(67, 44, 31)` | Warm dark umber-ochre |
| **13** | `(68, 44, 31)` | `20.4` | `+9.4` | `+12.9` | `3.0` | `(71, 44, 31)` | Clean natural resolution |

> [!TIP]
> **Why dark-skin bruising automatically looks photorealistic instead of cartoon paint:** Because $H, V, R$ reside in the **dermis** beneath the melanin-rich Fitzpatrick V **epidermis** ($C_m = 20\%$), epidermal melanin absorbs blue/violet twice (inward + outward) before dermal chromophores modulate the surviving red/green flux. The exact same PDE produces $\Delta E_{00} = 19.8$ vibrant purple/green/yellow on Fitz II and $\Delta E_{00} = 6.8$ subtle deep plum-umber $\to$ dark bronze-olive (`C* <= 18.0`) on Fitz V—with **zero skin-tone special cases**!

---

## 4. Pillar 3 — Photoaging & Chronological Aging Field ($t_{\text{age}} \in [18, 85\text{ yrs}]$)

Define cumulative UV photoaging dose $U(\mathbf{u}, t_{\text{age}}) = D_{\text{UV}}\,s_{\text{UV}}(\mathbf{u})\,\frac{\max(0, t_{\text{age}} - 15)}{60}$, where $s_{\text{UV}}(\mathbf{u})$ is already stored in GNM UDIM 1001 Slice 0 `.z` (peaking at `0.92` on nose bridge, forehead, malar cheekbones, and ear helices; shielded at `0.12` under brow ridge, upper eyelid hollow, and submental chin).

### 4.1 Elastin Loss $\to$ Automatic T04 Bilayer Wrinkle Shift (`1.96 → 5.77 mm`)

Chronological aging ($\Delta t = \max(0, t_{\text{age}} - 20)$) plus UV solar elastosis softens the dermal elastin bed $E_d$ while cross-linking/dehydrating the epidermis ($E_e \uparrow, h_e \uparrow$):
$$
E_d(\mathbf{u}, t) = E_{d,0}\,e^{-0.0155\,\Delta t - 0.38\,U}, \qquad
E_e(\mathbf{u}, t) = E_{e,0}\bigl(1 + 0.048\,\Delta t + 1.05\,U\bigr), \qquad
h_e(\mathbf{u}, t) = h_{e,0}\bigl(1 + 0.0024\,\Delta t + 0.06\,U\bigr).
$$
Substituting straight into **T04 §2.2's exact dispersion relations** $\lambda_w = 2\pi h_e (\bar{E}_e / 3\bar{E}_d)^{1/3}$ and $\varepsilon_c = \frac{1}{4}(3\bar{E}_d / \bar{E}_e)^{2/3}$, together with T04 §2.6's plastic fatigue $p_{\text{age}}(\mathbf{u}) = 1 - \exp(-w_{\text{life}}/w_0)$, sebum decline $w_{\text{oil}} \propto \max(0.28, 1 - 0.011\max(0, t_{\text{age}}-30))$, and solar lentigines melanin variance $\sigma_m^2 \propto 1 + 2.2\,U^{1.8}$ produces (**Suite 3**):

| Age | Sun-Exposed ($s_{\text{UV}}=0.92$) $\lambda_w$ | Sun-Exp $\varepsilon_c$ | Plastic Fatigue $p_{\text{age}}$ | Shielded ($s_{\text{UV}}=0.12$) $\lambda_w$ | Shielded $\varepsilon_c$ | Sebum Mult | Melanin Var |
|---:|---:|---:|---:|---:|---:|---:|---:|
| **20** | **`1.96 mm`** | **`5.10%`** | `0.000` | `1.90 mm` | `5.38%` | `1.00×` | `1.02×` |
| **35** | `2.79 mm` | `2.74%` | `0.514` | `2.57 mm` | `3.16%` | `0.95×` | `1.20×` |
| **50** | `3.67 mm` | `1.73%` | `0.821` | `3.25 mm` | `2.12%` | `0.78×` | `1.54×` |
| **65** | **`4.65 mm`** | **`1.18%`** | `0.940` | `3.97 mm` | `1.52%` | `0.61×` | `2.02×` |
| **80** | **`5.77 mm`** | **`0.83%`** | `0.980` | `4.77 mm` | `1.13%` | `0.45×` | `2.63×` |

Notice how a single outdoor-weathered 65-year-old automatically develops **wider, deeper crow's feet and forehead furrows (`4.65 mm`, $\varepsilon_c = 1.18\%$)** on sun-exposed cheekbones/forehead while retaining finer `3.97 mm` texture in UV-shielded zones!

### 4.2 Stochastic Follicle Melanocyte Depletion (T06 Salt-and-Pepper Hair Greying)

Real hair never fades uniformly to dishwater grey; individual follicle bulbs undergo stochastic binary melanocyte stem-cell exhaustion (Nishimura et al. 2005) with anatomical progression $t_{50}(\text{temples})=42 < t_{50}(\text{beard})=46 < t_{50}(\text{crown})=54 < t_{50}(\text{brows})=64\text{ yrs}$:
$$
p_{\text{grey}}(\mathbf{u}, t_{\text{age}}) = \frac{1}{1 + \exp\!\bigl(-k_g\,[t_{\text{age}} - t_{50}(\mathbf{u})]\bigr)}, \qquad \text{strand } i \text{ turns silver-white iff } u_{\text{hash}}(i) < p_{\text{grey}}(\mathbf{u}_i, t_{\text{age}}).
$$
Verified over `10,000` T06 strands/zone (Suite 3): at age `55`, **temples are `86.3%` silver**, **beard `78.4%`**, **crown `53.6%` (classic salt-and-pepper)**, while **eyebrows remain mostly dark (`21.9%` grey)**—with **zero extra texture bytes**!

---

## 5. Pillar 4 — Acute Emotion / Exertion Dynamics (Sympathetic Flush, Pallor & Capillary Sweat Beads)

### 5.1 Windkessel Autonomic Hemodynamics (Flush vs. Pallor vs. Cold Cyanosis)

Regional vasomotor state $\phi_v(t) \in [-1, +1]$ evolves via an asymmetric Windkessel relaxation ODE ($\tau_{\text{rise}} \approx 3\text{ s}$ sympathetic surge, $\tau_{\text{decay}} \approx 25\text{ s}$ parasympathetic recovery):
$$
\frac{d\phi_v}{dt} = \frac{a_{\text{target}}(t) - \phi_v}{\tau_{\text{vaso}}(\operatorname{sign}(a_{\text{target}}-\phi_v))}, \qquad
C_h(\mathbf{u}, t) = C_{h,0}(\mathbf{u})\,\exp\!\bigl(\kappa_h\,w_{\text{flush}}(\mathbf{u})\,\phi_v(t)\bigr),
$$
coupled with arterial-to-venous oxygenation $S_{\text{O2}}(\mathbf{u}, t)$ (`0.90` arterial flush vs `0.58` fear pallor vs `0.35` cold/frostbite acrocyanosis). Evaluated through **T03's 6-band spectral BioSkin** (Suite 4):

| Physiological State | $C_h$ | $S_{\text{O2}}$ | Fitz II sRGB | Fitz II `R/G` | Fitz II `B/R` | Fitz II `Lab` | $\Delta E_{00}$ (F-II / F-V) |
|---|---:|---:|---|---:|---:|---|---:|
| **Baseline Calm** | `0.0150` | `0.78` | `(166, 125, 106)` | `1.86` | `0.37` | `(56.0, +13.2, +16.8)` | `0.0 / 0.0` |
| **Anger / Exertion Flush** | `0.0298` | `0.90` | `(164, 112,  99)` | **`2.30`** | `0.34` | `(52.2, +19.1, +15.1)` | **`6.2 / 1.9`** |
| **Fear / Shock Pallor** | `0.0082` | `0.58` | `(168, 136, 110)` | **`1.60`** | `0.40` | `(58.9,  +8.6, +18.6)` | **`5.5 / 1.5`** |
| **Cold / Frostbite Cyanosis** | `0.0298` | `0.35` | `(150, 112,  96)` | `1.86` | **`0.39`** | `(50.7, +12.5, +14.7)` | **`5.3 / 1.8`** |

Notice the exact spectral separation at **identical** blood volume (`C_h = 0.0298`): oxygenated anger flush surges to vivid crimson (`a* = +19.1, R/G = 2.30`), whereas deoxygenated cold cyanosis drops `a*` by `-6.6` (`+12.5`) and lifts `B/R` (`0.34 -> 0.39`, **`+14.7%`** cooler violet-blue shift)!

### 5.2 Eccrine Sweat Film $\to$ Spherical-Cap Micro-Droplets & Furmidge Sliding Physics

On sebum-coated stratum corneum, eccrine sweat ($\eta_w = 1.333$, $F_{0,w} = \left(\frac{1.333-1}{1.333+1}\right)^2 = \mathbf{0.02037}$, $\gamma_w = 0.0728\text{ N/m}$) exhibits partial hydrophobicity with equilibrium contact angle $\theta_c \in [65^\circ, 80^\circ]$ and contact-angle hysteresis $\Delta\theta = \theta_A - \theta_R \approx 18^\circ$:
1. **Thin Glistening Film ($h_s < h_{\text{crit}} \approx 15\,\mu\text{m}$):** Smoothly fills skin micro-sulci, lowering roughness ($r_{\text{eff}} \to 0.08\text{–}0.16$) and darkening subsurface albedo slightly via internal Fresnel trapping inside the water layer ($\boldsymbol{\rho}_{\text{sub}} \to \boldsymbol{\rho}_{\text{sub}} \cdot (1 - 0.14\,w_{\text{wet}})$).
2. **Discrete Beading & Furmidge (1962) Gravity Sliding Threshold ($h_s \ge h_{\text{crit}}$):**
   A spherical-cap droplet of base radius $a$ and volume $V(a, \theta_c) = \frac{\pi}{3}a^3\Phi(\theta_c)$ ($\Phi(\theta_c) = \frac{2 - 3\cos\theta_c + \cos^3\theta_c}{\sin^3\theta_c}$) on a facial surface inclined at angle $\alpha_s$ from horizontal ($\sin\alpha_s = \|\Pi_{\mathcal{M}}(\hat{\mathbf{g}})\|$) remains pinned until gravity overcomes contact-line pinning ($k_f = \pi/4$, Dussan V 1985):
   $$
   \rho_w g V \sin\alpha_s = 2 k_f a\,\gamma_w\,(\cos\theta_R - \cos\theta_A)
   \implies \boxed{a_{\text{crit}} = \sqrt{\frac{6 k_f \gamma_w (\cos\theta_R - \cos\theta_A)}{\pi \rho_w g \sin\alpha_s\,\Phi(\theta_c)}}, \qquad h_{\text{cap}} = a_{\text{crit}}\tan\!\frac{\theta_c}{2}.}
   $$
   **Verified Detachment Radii (Suite 4, $\Delta\theta = 18^\circ$):**
   - **Vertical Cheek ($\alpha_s = 80^\circ, \theta_c = 72^\circ$):** $a_{\text{crit}} = \mathbf{1.62\text{ mm}}$ ($h_{\text{cap}} = 1.18\text{ mm}$) — beads detach first and run down the cheek!
   - **Sloped Forehead ($\alpha_s = 55^\circ, \theta_c = 72^\circ$):** $a_{\text{crit}} = \mathbf{1.78\text{ mm}}$ ($h_{\text{cap}} = 1.29\text{ mm}$).
   - **Nose Bridge ($\alpha_s = 35^\circ, \theta_c = 78^\circ$):** $a_{\text{crit}} = \mathbf{2.00\text{ mm}}$ ($h_{\text{cap}} = 1.62\text{ mm}$) — stays beaded longer before running!

   Once $a > a_{\text{crit}}$, the bead is promoted into `SweatBead[16]`, slides along $\Pi_{\mathcal{M}}(\hat{\mathbf{g}})$ at viscous terminal speed $v_d \propto \frac{\rho_w g a^2 \sin\alpha_s}{\mu_w}$, perturbs the local shading normal with its exact spherical-cap dome gradient $\nabla h_{\text{cap}}$ ($\eta_w = 1.333, r_w = 0.02$), and deposits a narrow wet specular wake into `StoryFollSweat.w`!

---

## 6. Loft GPU Architecture (`0 LOC in crates/`, `< 0.25 ms` Frame Budget)

All four pillars compile cleanly as pure `.wgsl` compute + fragment modules in `stdlib/biophysics/story_state.wgsl` orchestrated by Loft scenes:

| Pass | Dispatch / Cost | Inputs $\to$ Outputs | Frequency |
|---|---|---|---|
| **Pass S1 (`story_event_raster`)** | `16×16` workgroups (`128×128`), `~0.02 ms` | `StoryEvent[16]` + `age/UV` $\to$ eigenstrain $\boldsymbol{\varepsilon}_g$, $h_w$, $E_{\text{eff}}$, $z_{\text{inj}}$, $\mathbf{Q}_{\text{col}}$ | Only when an event is added or $\tau_{\text{heal}}$ jumps! |
| **Pass S2 (`story_contracture_rbgs`)** | 12 Red-Black GS sweeps on `128×128`, `~0.12 ms` | Reuses **T04's exact membrane kernel** $\to$ `StoryMech.xy` ($\mathbf{u}_c$) | On event creation / slow healing step (warm-started) |
| **Pass S3 (`story_bruise_sweat_step`)** | 1 RK2 step on `128×128`, `~0.03 ms` | Randeberg 4-species bruise PDE + sweat film + `SweatBead[16]` advection $\to$ `StoryOptic` + `StoryFollSweat.w` | Every frame (sweat) / coarse story-clock tick (bruise) |
| **Pass S4 (Downstream Hooks)** | 3 texture fetches + 14 `fma` ops, `< 0.04 ms` | Vertex/Rig: displaces $\mathbf{p}' = \mathbf{p} + \mathbf{u}_c + h_w\mathbf{n}$, feeds $\mathbf{E}_c$ into T04 buckling.<br/>Fragment: feeds `StoryOptic` into T03 6-band + $\mathbf{C}_{\text{scar}}$ into `continuum.wgsl` + sweat beads.<br/>Groom/Fuzz: gates T06/T07 roots by $m_{\text{fol}}^{(g)}$ & tilts by $\mathbf{F}_c$, greys by $p_{\text{grey}}$. | Live per-frame |

### Drop-In WGSL Fragment & Follicle Coupling Snippet (`0 LOC in crates/`)

```wgsl
// Sample unified 3-slice 128x128 Story-State Atlas -> couples T03 + T04 + T06 + T07
fn story_follicle_survival(z_inj_mm: f32, z_bulge_mm: f32) -> f32 {
    return 1.0 - smoothstep(0.75 * z_bulge_mm, 1.25 * z_bulge_mm, z_inj_mm);
}

fn story_dermal_mua_delta(
    optic: vec4f,          // (H_extrav, V_biliv, R_bilir, s_o2_extrav)
    hb_lo: vec3f, hb_hi: vec3f, hbo2_lo: vec3f, hbo2_hi: vec3f
) -> array<vec3f, 2> {
    // 4-heme-per-Hb stoichiometric spectra [cm^-1] at T03 nodes (442,488,528) & (568,608,662) nm
    const BILIV_LO = vec3f(268.0,  10.9,  0.34);  const BILIV_HI = vec3f(16.7, 134.9, 323.5);
    const BILIR_LO = vec3f(1152.9, 605.7, 31.3);  const BILIR_HI = vec3f(0.24,   0.0,   0.0);
    let bl_ext_lo = mix(hb_lo, hbo2_lo, optic.w);
    let bl_ext_hi = mix(hb_hi, hbo2_hi, optic.w);
    let d_lo = optic.x * bl_ext_lo + optic.y * BILIV_LO + optic.z * BILIR_LO;
    let d_hi = optic.x * bl_ext_hi + optic.y * BILIV_HI + optic.z * BILIR_HI;
    return array<vec3f, 2>(d_lo, d_hi);
}
```

---

## 7. Verification Summary (`verify_T11_story_biophysics.py`)

All 5 independent `f64` suites pass cleanly (`uv run --with numpy python agent_notes/2026-12-26_frontier_theory_session/scripts/verify_T11_story_biophysics.py`):

| Suite | Physical System Verified | Key Quantitative Result | Status |
|---|---|---|---|
| **1** | 2D Morphoelastic Burn & Slash PDE + Puckered Buckling + Collagen Anisotropy + Follicle Kill/Tilt | PCG `7.14e-12`; inward pull `2.288 mm` (zero holes); radial pucker alignment **`0.999882`**; 21d crimson `R/G=2.73` $\to$ 730d ivory `R/G=1.26` (`1.98×` aniso); 2nd-deg kills vellus (`0.0`) & spares beard (`1.0`); margin tilt `13.46°` | **PASS** |
| **2** | 14-Day Randeberg 4-Species Bruise PDE + T03 6-Band (Fitz II vs. Fitz V) | Heme mass conservation **`7.98e-16`**; gravity drift **`+4.63 mm`**; Day-6 rim/core ratio `1.43 vs 0.93`; Fitz II Day-1 `db*=-8.62` $\to$ Day-6 `da*=-11.76` $\to$ Day-13 `db*=+5.07`; Fitz V subtle deep plum/bronze (`dL*=-4.36`, max `C*=18.0`, no neon paint!) | **PASS** |
| **3** | Photoaging & Chronological Aging (`18–85 yrs`) $\to$ T04 + T03 + T06 | Sun-exposed $\lambda_w$: **`1.96 → 4.65 → 5.77 mm`**, $\varepsilon_c$: **`5.10% → 1.18% → 0.83%`**; Age-55 T06 binary greying: Temples `86.3%`, Beard `78.4%`, Crown `53.6%`, Brows `21.9%` | **PASS** |
| **4** | Windkessel Hemodynamics (Flush/Pallor/Cyanosis) + Furmidge Sweat Beads | Flush `R/G=2.30` vs Calm `1.86` vs Pallor `1.60`; Cyanosis `da*=-6.6`, `B/R +14.7%`; $\eta_w=1.333$ (`F0=0.02037`); Furmidge $a_{\text{crit}}$: Cheek `1.62 mm`, Forehead `1.78 mm`, Nose `2.00 mm` | **PASS** |
| **5** | Unified Budget, SPD Monge Covariance & Zero-Event Identity | Total footprint **`385.53 KiB` (`0.294%` of 128 MB)**; 500-trial $\mathbf{C}_{\text{total}}$ strictly SPD ($\lambda_{\min}=0.00704$, asym `3.47e-18`); zero-event error **`0.00e+00`** | **PASS** |
