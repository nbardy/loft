# T04 [Helium] — Dynamic Expression Wrinkles & Elastic Bilayer Skin Buckling

**Session:** 2026-12-26 Frontier Graphics Theory Session  
**Role:** Dynamic Expression Wrinkles & Bilayer Skin Buckling Theorist (Way 2 + Way 3)  
**Companion Verification:** [verify_T04_wrinkle_buckling.py](../scripts/verify_T04_wrinkle_buckling.py) (pure `numpy` `float64`, **6/6 test suites passing**)  
**Constraint:** Zero edits to `crates/`; 100% composable `.wgsl` / `.loft` / offline basis compatible with Loft's architectural red lines.

---

## Executive Summary

Current dynamic skin detail in [gnm_unified_rig.wgsl](../../../out/aaa_hero_unified/gnm_unified_rig.wgsl#L512-L544) collapses 1-ring mesh edge shortening into a **single isotropic scalar** driven solely by Google GNM blendshape displacements. That architecture fails empirically across the upper and mid face (*"brow & forehead barely move there, wrong direction in 2 of 4 places"* — `17_HANDOFF.md`, `PROGRESS.md`).

This note derives a complete, first-principles replacement combining **three exact continuum-mechanics pillars**:

1. **Elastic Bilayer Skin Buckling** (Biot 1963 / Cerda–Mahadevan 2003 / Huang–Hong–Suo 2005) with **anisotropic Langer's cleavage-line pre-tension** $\mathbf{T}_0(\mathbf{u})$, giving exact physical wrinkle spacing $\lambda_w \in [1.9, 4.8]\text{ mm}$ across age 20–65, critical buckling strain $\varepsilon_c \in [5.4\%, 1.1\%]$, supercritical pitchfork amplitude $A(\varepsilon)$, a 1-step quartic elliptic-integral correction (**24.7× lower arc-length error** at 12% strain), and a lifetime **plastic fatigue / age memory field** $p_{\text{age}}(\mathbf{u})$.
2. **A 2D Tangential Muscle-Driven Membrane Solver** on the curved rest-head surface, anchored by retaining ligaments/SMAS fascia $k_s(\mathbf{u})$ and driven by 5 anatomical muscle traction groups (`frontalis`, `corrugator`, `procerus`, `orbicularis oculi`, `zygomaticus`). Precomputing the linear Green's-function basis $\mathbf{u}_m^* = \mathcal{L}^{-1}\mathbf{b}_m$ once per identity enables **single-pass live WGSL evaluation** of the full nonlinear Green–Lagrange tensor $\mathbf{E} = \frac{1}{2}(\mathbf{F}^\top\mathbf{F} - \mathbf{I})$, producing exact crease orientations across **all 4 facial zones** (`0.0°–4.8°` angular error, nematic alignment `0.986–0.999`).
3. **Exact Covariant Micro-Pore & Wrinkle Continuum Filtering** reusing Loft's existing [`continuum_pullback(t, j)`](../../../stdlib/materials/continuum.wgsl#L102-L107) with $\mathbf{j} = \mathbf{F}^{-1}$: micro-pore slopes pull back as $\mathbf{s}' = \mathbf{F}^{-\top}\mathbf{s}$, $\mathbf{C}'_{\text{pore}} = \mathbf{F}^{-\top}\mathbf{C}_{\text{pore}}\mathbf{F}^{-1}$, reproducing **Nagano et al. (2015)** anisotropic stretch-smoothing vs. compression-roughening directly from differential geometry, and summing additively with the buckled wrinkle's exact **scale-invariant** 1-jet slope covariance $\mathbf{C}_{\text{wrinkle}} = 2\,\max(0, -\varepsilon_{\min} - \varepsilon_c)\,\hat{\mathbf{k}}\hat{\mathbf{k}}^\top$.

All 6 theoretical claims are verified quantitatively in `float64` Python with zero external dependencies beyond NumPy.

---

## 1. Exact Diagnosis: Why Mesh-Displacement-Only Wrinkles Failed on GNM

### 1.1 Inspection of the Current Live Rig Kernel

In [gnm_unified_rig.wgsl](../../../out/aaa_hero_unified/gnm_unified_rig.wgsl#L512-L544), Pass 5 (`normals_strain`) computes:

```wgsl
for (var j = start; j < end; j++) {
    let nb = vec2u(Ring[j]);
    let a = BodyIn[nb.x].xyz - p;
    ...
    let curr_len = sqrt(max(dot(a, a), 1e-12));
    let a_rest = Rest[nb.x * 3u].xyz - p_rest;
    let rest_len = sqrt(max(dot(a_rest, a_rest), 1e-12));
    comp_sum += max(0.0, (rest_len - curr_len) / max(rest_len, 1e-4));
    count += 1.0;
}
let strain = clamp((comp_sum * inv_c) * 5.2, 0.0, 0.995);
OutNormals[i] = vec4f(n, floor(clamp(ao, 0.0, 0.999) * 1024.0) + strain);
```

Downstream in [gnm_face_unified.wgsl](../../../out/aaa_hero_unified/gnm_face_unified.wgsl#L680-L768), that scalar `strain` merely scales:
- `blood_eff += 0.10 * strain` (line 680),
- `strain_boost = 1.0 + 1.45 * strain` on static Langer Gabor grain (line 743),
- `crease_dyn = clamp(meso_crease * (0.55 + 1.15 * strain), ...)` on **fixed baked** creases (line 749),
- `micro_ao -= 0.18 * strain * furrow_cav` (line 768).

### 1.2 Five Root Mathematical Failure Modes

| # | Failure Mode | Exact Geometric / Mechanical Reason | Observed Symptom |
|---|---|---|---|
| 1 | **Dead upper-face basis** | GNM's 383 expression modes under-represent independent *frontalis*, *corrugator*, and *procerus* subcutaneous gliding. Even when skin physically shears over the periosteum by `2–4 mm`, vertex displacements stay sub-critical (`< 1%` strain vs. `ε_c ≈ 5.4%` at age 20). | Forehead & brows barely crease (`verify_T04`: `0.86%` sub-critical vs `15.85%` live membrane). |
| 2 | **Isotropic scalar collapse** | Averaging $\max(0, 1 - \ell/\ell_0)$ over the 1-ring approximates $\text{tr}((-\mathbf{E})_+)$, **destroying eigenvectors $\hat{\mathbf{k}}$, shear $E_{12}$, and tensile sign** (stretch is clamped to `0`). | Cannot distinguish horizontal forehead lines from vertical glabellar `11`s; cannot smooth pores under stretch. |
| 3 | **Valence/triangulation bias** | Unweighted 1-ring edge ratios bias strain toward whichever direction has denser/shorter edges in the GNM mesh topology instead of computing the true covariant metric pullback $\mathbf{F}^\top\mathbf{F}$. | Spurious directional flicker and wrong crease angle on anisotropic brow/lid quads. |
| 4 | **Coarse-grid low-pass aliasing** | Subcutaneous muscle shear peaks at `4–10 mm` width around ligament tethers (nasolabial septum, lateral canthus, nasal root). A coarse head mesh interpolates across those sharp gradients, attenuating peak compressive strain below $\varepsilon_c$. | Missing/wrong-direction folds in 2 of 4 zones. |
| 5 | **No buckling physics or pitchfork law** | Arbitrary linear gain `* 5.2` clamped to `0.995` lacks both the critical onset threshold $\varepsilon_c$ and the incompressible square-root law $A \propto \sqrt{\Delta\varepsilon}$. Combined with `micro_ao` darkening, wrinkles read as painted lines. | Static mask look; painted-on lines that age the character prematurely (`PROGRESS.md`). |

**Note:** Loft already has the exact 2×2 Cauchy–Green eigen-decomposition pattern in [`stdlib/sdf/continuum_skin.loft`](../../../stdlib/sdf/continuum_skin.loft#L4-L17) (`skin_deformation_strain`) and exact covariant moment transport in [`stdlib/materials/continuum.wgsl`](../../../stdlib/materials/continuum.wgsl#L102-L107) (`continuum_pullback`). What was missing is connecting them to **real muscle-driven bilayer buckling physics**.

---

## 2. First-Principles Elastic Bilayer Skin Buckling Theory

### 2.1 Layered Constitutive Model

Model facial skin in a local orthonormal tangent chart $\mathbf{u} = (u_1, u_2)$ as a **thin stiff elastic epidermis** bonded to a **semi-infinite compliant elastic dermis/hypodermis** (Biot 1963; Allen 1969; Cerda–Mahadevan 2003; Huang–Hong–Suo 2005):

- Epidermis (stratum corneum + compact viable epidermis): thickness $h_e \approx 0.14\text{–}0.16\text{ mm}$ (note: $0.08\text{–}0.15\text{ mm}$ for pure superficial epidermis; composite epidermis + dense upper layer yields deep furrows), Young's modulus $E_e \approx 1.0\text{–}4.0\text{ MPa}$, Poisson's ratio $\nu_e \approx 0.48$, plane-strain modulus $\bar{E}_e = E_e / (1 - \nu_e^2)$, bending stiffness:
  $$B = \frac{E_e h_e^3}{12(1 - \nu_e^2)} = \frac{\bar{E}_e h_e^3}{12}.$$
- Dermis/hypodermis substrate: Young's modulus $E_d \approx 12\text{–}33\text{ kPa}$, Poisson's ratio $\nu_d \approx 0.495$ (nearly incompressible soft tissue), plane-strain modulus $\bar{E}_d = E_d / (1 - \nu_d^2)$.

### 2.2 Variational Energy & Exact Dispersion Relation

Consider a sinusoidal out-of-plane wrinkle deflection $w(x) = A \cos(k x)$ ($k = 2\pi / \lambda_w$) under uniform uniaxial compressive membrane resultant $N = \bar{E}_e h_e \varepsilon$ (with $\varepsilon = -\varepsilon_{\min} > 0$ denoting compressive strain magnitude).

From the Boussinesq/Navier–Cauchy Fourier solution of a semi-infinite elastic half-space, the normal restoring traction is $q(x) = K_{\text{sub}}(k)\, w(x)$ with $K_{\text{sub}}(k) = C k$, where:
- **Frictionless half-space:** $C_{\text{fric}} = \dfrac{E_d}{2(1 - \nu_d^2)} = \dfrac{\bar{E}_d}{2}$.
- **Bonded half-space** (Huang, Hong & Suo 2005, *JMPS* 53:2101):
  $$C_{\text{bonded}} = \frac{2(1 - \nu_d)}{(3 - 4\nu_d)(1 + \nu_d)}\, E_d.$$
  In the **incompressible limit** $\nu_d \to 0.5$, both converge **identically** to $C = \frac{2}{3} E_d = \frac{\bar{E}_d}{2}$ (`verify_T04` confirms `C_fric = C_bonded = 13.333333` at $E_d = 20\text{ kPa}$, $\nu_d = 0.5$).

Averaging over one wavelength yields the total quadratic potential energy density $u = u_{\text{bend}} + u_{\text{sub}} + u_{\text{mem}}$ per unit reference area:
$$u(k, A) = \underbrace{\frac{1}{2} B \langle (w_{xx})^2 \rangle}_{\frac{1}{4} B k^4 A^2} + \underbrace{\frac{1}{2} \langle q\, w \rangle}_{\frac{1}{4} C k A^2} - \underbrace{\frac{1}{2} N \langle (w_x)^2 \rangle}_{\frac{1}{4} N k^2 A^2}.$$

Neutral stability ($\partial^2 u / \partial A^2 = 0$) gives the dispersion curve:
$$N(k) = B k^2 + \frac{C}{k}.$$

Minimizing with respect to wavenumber $k$:
$$\frac{dN}{dk} = 2 B k - \frac{C}{k^2} = 0 \implies k_c = \left(\frac{C}{2 B}\right)^{1/3} = \frac{1}{h_e}\left(\frac{3 \bar{E}_d}{\bar{E}_e}\right)^{1/3}.$$

Therefore, the **exact critical wrinkle wavelength** and **exact critical buckling strain** are:
$$\boxed{\lambda_w = \frac{2\pi}{k_c} = 2\pi h_e \left(\frac{\bar{E}_e}{3 \bar{E}_d}\right)^{1/3}}, \qquad \boxed{\varepsilon_c = \frac{N(k_c)}{\bar{E}_e h_e} = \frac{3 B k_c^2}{\bar{E}_e h_e} = \frac{1}{4}\left(\frac{3 \bar{E}_d}{\bar{E}_e}\right)^{2/3}}.$$

*(Common textbook pitfall avoided: $N_c = 2\sqrt{B K}$ applies only to a Winkler spring bed $q = K w$. For a 3D elastic half-space $q = C k w$, the exact relation is $N_c = 3 B^{1/3}(C/2)^{2/3}$.)*

#### Physical Two-Band Spectrum & Natural Aging Law

As skin ages (dehydrated, cross-linked stiffer epidermis; elastotic, softer dermis), the stiffness contrast $E_e/E_d$ climbs roughly $10\times$ (from `~30` at age 20 to `~333` at age 65). The cubic/two-thirds laws **automatically** predict wider, deeper, lower-threshold wrinkles with zero artistic hacks (`verify_T04` Test 1):

| Age | $h_e$ (mm) | $E_e$ (kPa) | $E_d$ (kPa) | $E_e/E_d$ | $\lambda_w$ (mm) | $\varepsilon_c$ | Secondary Deep Mode $\lambda_{\text{deep}}$ (mm) |
|---:|---:|---:|---:|---:|---:|---:|---:|
| 20 | 0.14 | 1000 | 33.0 | 30.3 | **1.89 mm** | **5.42%** | 4.70 mm |
| 42 | 0.15 | 2167 | 21.1 | 97.9 | **2.99 mm** | **2.48%** | 7.43 mm |
| 65 | 0.16 | 4000 | 12.0 | 333.3 | **4.80 mm** | **1.10%** | 11.94 mm |

Here $\lambda_{\text{deep}}$ represents the secondary composite bilayer (epidermis + papillary dermis on soft hypodermis/subcutaneous fat, e.g. Kuwazuru et al. 2008 / Flynn & McCormack 2010), producing the familiar **2-octave hierarchy**: crisp `1.9–4.8 mm` epidermal creases nested inside broader `4.7–11.9 mm` dermal expression folds.

---

### 2.3 Anisotropic Langer's Cleavage-Line Pre-Tension Tensor $\mathbf{T}_0(\mathbf{u})$

Living facial skin is under resting anisotropic collagen tension aligned with **Langer's cleavage lines** $\mathbf{l}(\mathbf{u})$ ($\|\mathbf{l}\| = 1$):
$$\mathbf{T}_0(\mathbf{u}) = T_{\parallel}\,\mathbf{l}\mathbf{l}^\top + T_{\perp}\,\mathbf{l}_{\perp}\mathbf{l}_{\perp}^\top, \qquad T_{\parallel} > T_{\perp} \ge 0.$$

Expressing resting pre-tension as an effective pre-strain tensor $\mathbf{E}_0(\mathbf{u}) = \varepsilon_{0,\parallel}\,\mathbf{l}\mathbf{l}^\top + \varepsilon_{0,\perp}\,\mathbf{l}_{\perp}\mathbf{l}_{\perp}^\top$ (typical $\varepsilon_{0,\parallel} \approx 0.06$, $\varepsilon_{0,\perp} \approx 0.02$), the total effective membrane strain driving buckling is:
$$\mathbf{E}_{\text{eff}}(\mathbf{u}) = \mathbf{E}(\mathbf{u}) + \mathbf{E}_0(\mathbf{u}), \qquad \mathbf{E} = \frac{1}{2}\left(\mathbf{F}^\top \mathbf{F} - \mathbf{I}\right).$$

The critical wrinkle wavevector $\hat{\mathbf{k}}^*(\mathbf{u})$ solves the Rayleigh quotient minimization over unit directions:
$$\boxed{\hat{\mathbf{k}}^*(\mathbf{u}) = \arg\min_{\|\hat{\mathbf{k}}\| = 1} \hat{\mathbf{k}}^\top \mathbf{E}_{\text{eff}}(\mathbf{u})\, \hat{\mathbf{k}}}$$
— i.e., **the exact minimum eigenvector of the symmetric $2\times 2$ matrix $\mathbf{E}_{\text{eff}}(\mathbf{u})$**, with crease tangent $\hat{\mathbf{t}}_w = \mathbf{R}_{90^\circ}\hat{\mathbf{k}}^*$.

**Directional consequence (verified in Test 1):**
- Under **weak or isotropic compression**, higher tension along $\mathbf{l}$ raises the threshold $\varepsilon_{c,\parallel} = \varepsilon_c + \varepsilon_{0,\parallel} > \varepsilon_{c,\perp}$, forcing creases to form **along Langer's lines** ($\hat{\mathbf{k}}^* \perp \mathbf{l}$).
- Under **oblique muscle loading** at $\theta_k = 30^\circ$, $\hat{\mathbf{k}}^*$ tilts smoothly from the Langer perpendicular (`90°`) toward the applied muscle axis (`60.0°` mild $\to$ `39.6°` strong $\to$ `33.5°` extreme).

For orthotropic epidermal collagen bending stiffness $B(\phi) = B_{\parallel}\cos^4\phi + 2 B_{\parallel\perp}\cos^2\phi\sin^2\phi + B_{\perp}\sin^4\phi$ ($\phi = \angle(\hat{\mathbf{k}}, \mathbf{l})$), the exact directional threshold generalizes directly to $N_c(\phi) = 3 B(\phi)^{1/3}(C(\phi)/2)^{2/3}$.

---

### 2.4 Supercritical Pitchfork Amplitude & Exact Arc-Length Conservation

Beyond buckling ($\Delta\varepsilon \equiv \max(0, -\varepsilon_{\min} - \varepsilon_c) > 0$), the nearly inextensible epidermis releases excess compressive length $\Delta L$ by folding smoothly **out-of-plane** into $w(\mathbf{u}) = A \cos(\mathbf{k}\cdot\mathbf{u} + \phi)$.

The exact arc length over one wavelength $\lambda_w$ is given by the complete elliptic integral of the second kind:
$$\frac{L - \lambda_w}{\lambda_w} = \frac{1}{\lambda_w}\int_0^{\lambda_w} \sqrt{1 + (A k)^2 \sin^2(k x)}\, dx - 1 = \frac{2}{\pi}\sqrt{1 + (A k)^2}\,E\!\left(\frac{(A k)^2}{1 + (A k)^2}\right) - 1.$$

Expanding to quadratic order in slope $Ak$ (Föppl–von Kármán approximation):
$$\frac{L - \lambda_w}{\lambda_w} = \frac{1}{4}(A k)^2 - \frac{3}{64}(A k)^4 + \mathcal{O}((Ak)^6) = \frac{\pi^2 A^2}{\lambda_w^2} + \mathcal{O}\!\left(\frac{A^4}{\lambda_w^4}\right).$$

Equating this to $\Delta\varepsilon$ yields the **supercritical pitchfork amplitude** (and its 1-step quartic correction obtained by inverting $\frac{1}{4}s^2 - \frac{3}{64}s^4 = \Delta\varepsilon$):
$$\boxed{A_{\text{FvK}}(\varepsilon) = \frac{\lambda_w}{\pi}\sqrt{\max(0, -\varepsilon_{\min} - \varepsilon_c)}}, \qquad \boxed{A_{\text{corr}}(\varepsilon) = A_{\text{FvK}}(\varepsilon)\left(1 + \frac{3}{8}\Delta\varepsilon\right)}.$$

Verified via 64-point Gauss–Legendre quadrature (`verify_T04` Test 2, $\lambda_w = 3.0\text{ mm}$):

| Excess Strain $\Delta\varepsilon$ | $A_{\text{FvK}}$ (mm) | $A_{\text{exact}}$ (mm) | Strain Err (FvK) | Strain Err (Quartic Corr) | Slope Var $\langle (w')^2\rangle$ |
|---:|---:|---:|---:|---:|---:|
| 0.5% | 0.0675 | 0.0677 | 0.37% | **0.00%** | 0.010000 ($= 2\Delta\varepsilon$) |
| 2.0% | 0.1350 | 0.1361 | 1.45% | **0.01%** | 0.040000 ($= 2\Delta\varepsilon$) |
| 5.0% | 0.2135 | 0.2175 | 3.47% | **0.06%** | 0.100000 ($= 2\Delta\varepsilon$) |
| 8.0% | 0.2701 | 0.2780 | 5.32% | **0.15%** | 0.160000 ($= 2\Delta\varepsilon$) |
| 12.0% | 0.3308 | 0.3451 | 7.56% | **0.31%** (**24.7× better**) | 0.240000 ($= 2\Delta\varepsilon$) |

> [!TIP]
> **Why wrinkles look real instead of drawn on:** A `0.22 mm` fold over `3.0 mm` spacing has maximum slope $\approx 0.45$ ($\sim 24^\circ$). Shading that **true perturbed normal** under raking light naturally creates bright specular crests and soft self-shadowed valleys — zero dark-painted crease lines required.

---

### 2.5 Exact Scale-Invariant 1-Jet Slope Covariance

For a sinusoidal wrinkle $w(\mathbf{u}) = A \cos(\mathbf{k}\cdot\mathbf{u} + \phi)$ with uniformly distributed sub-pixel phase $\phi \sim \mathcal{U}[0, 2\pi)$:
$$\nabla_{\mathbf{u}} w = -A \mathbf{k} \sin(\mathbf{k}\cdot\mathbf{u} + \phi), \qquad \mathbb{E}[\nabla w] = \mathbf{0},$$
$$\mathbf{C}_{\text{wrinkle}} = \mathbb{E}\left[(\nabla w)(\nabla w)^\top\right] = \frac{1}{2} A^2 \mathbf{k}\mathbf{k}^\top.$$

Substituting $A = A_{\text{FvK}} = \frac{\lambda_w}{\pi}\sqrt{\Delta\varepsilon}$ and $\|\mathbf{k}\| = \frac{2\pi}{\lambda_w}$ yields an **exact cancellation of both $\lambda_w$ and $\pi$**:
$$\boxed{\mathbf{C}_{\text{wrinkle}} = 2\,\max(0, -\varepsilon_{\min} - \varepsilon_c)\,\hat{\mathbf{k}}\hat{\mathbf{k}}^\top}.$$

**Profound rendering consequence:** Because inextensible arc-length conservation links amplitude and wavenumber ($Ak = 2\sqrt{\Delta\varepsilon}$), the **far-field unresolved wrinkle roughness** depends *only* on excess compressive strain $\Delta\varepsilon$ and direction $\hat{\mathbf{k}}$ — it is strictly **scale-invariant** across $\lambda_w \in [1, 6]\text{ mm}$ (confirmed to `1e-15` in Test 2).

---

### 2.6 Plastic Fatigue / Lifetime Age Memory Field $p_{\text{age}}(\mathbf{u})$

Repeated expression folding gradually fatigues dermal elastin and sets permanent rest-curvature creases (UV photo-elastosis accelerates the rate):
$$w_{\text{life}}(\mathbf{u}) = \sum_{e \in \text{habits}} f_e \, T_{\text{adult}}\,\bigl(1 + \alpha_{\text{UV}}\,s_{\text{UV}}(\mathbf{u})\bigr)\,\max\!\left(0, -\varepsilon_{\min}^{(e)}(\mathbf{u}) - \varepsilon_c(\text{age})\right),$$
$$p_{\text{age}}(\mathbf{u}) = 1 - \exp\!\left(-\frac{w_{\text{life}}(\mathbf{u})}{w_0}\right) \in [0, 1).$$

Static rest depth is $A_{\text{static}}(\mathbf{u}) = \frac{\lambda_w}{\pi}\sqrt{\kappa_p\,p_{\text{age}}(\mathbf{u})}$ (with $\kappa_p \approx 0.025$), which deepens smoothly under live expression via quadrature combination $A_{\text{total}} = \sqrt{A_{\text{static}}^2 + A_{\text{dyn}}^2}$ (matching an energy-additive slope variance $\mathbf{C}_{\text{total}} = \mathbf{C}_{\text{static}} + \mathbf{C}_{\text{dyn}}$).

Two characters of identical age and bone structure now age **differently based on story/habit history** (a lifelong scowler accumulates deep vertical glabellar `11`s; a smiling character accumulates crow's feet and nasolabial folds).

---

## 3. 2D Tangential Muscle-Driven Membrane Solver (Fixing GNM's Dead Upper Face)

### 3.1 Intrinsic PDE on the Curved Rest-Head Surface

Define the intrinsic tangential skin displacement field $\mathbf{u}(\mathbf{x}) \in T_{\mathbf{x}}\mathcal{M}$ sliding smoothly over the rigid skull/periosteum surface $\mathcal{M}$ (so zero skull poke-through is guaranteed by construction):
$$\boxed{-\nabla_s \cdot \boldsymbol{\sigma}(\mathbf{u}) + k_s(\mathbf{x})\,\mathbf{u} = \sum_{m=1}^{M} a_m\,\mathbf{b}_m(\mathbf{x}) + k_g(\mathbf{x})\,\mathbf{u}_{\text{GNM}}^{\top}(\mathbf{x})}$$
where:
- $\boldsymbol{\sigma}(\mathbf{u}) = 2\mu\,\mathrm{sym}(\nabla_s \mathbf{u}) + \lambda\,\mathrm{tr}(\nabla_s \mathbf{u})\,\mathbf{I}$ (orthotropic extension along Langer lines $\mathbf{l}(\mathbf{x})$ is direct),
- $k_s(\mathbf{x}) > 0$ is the **retaining ligament / SMAS fascia spring tether** anchoring skin to bone — *soft* in forehead/cheek bellies so skin glides freely, and *stiff* at hairline, orbital rim, nasal bridge, and the **medial nasolabial septum** (physically producing sharp fold bunching along anatomical anchor lines!),
- $\mathbf{b}_m(\mathbf{x})$ are the **anatomical muscle traction vector fields** driven by FACS/action weights $a_m \in [0, 1]$:
  1. **`frontalis`**: lifts brow ridge vertically toward galea/hairline $\implies$ horizontal forehead creases (`0°`),
  2. **`corrugator supercilii`**: pinches medial brows medially/inferiorly $\implies$ vertical glabellar `11`s (`90°`),
  3. **`procerus`**: pulls glabellar bridge downward toward nasal root $\implies$ horizontal radix crease,
  4. **`orbicularis oculi`**: radial/vertical orbital-rim squeeze strongest laterally $\implies$ radial crow's feet,
  5. **`zygomaticus major` + `levator labii`**: compresses lateral cheek fat pad obliquely against the stiff medial nasolabial septum $\implies$ oblique nasolabial fold (`~124°`).
- $k_g(\mathbf{x})\,\mathbf{u}_{\text{GNM}}^{\top}(\mathbf{x})$ is an optional soft guidance coupling to GNM's tangent-projected displacement (`k_g ≈ 0` on upper face where GNM is dead; larger around jaw/lips where GNM tracks speech well).

### 3.2 Dual Real-Time GPU Execution Strategy (0 LOC in `crates/`)

Because the equilibrium operator $\mathcal{L}[\mathbf{u}] \equiv -\nabla_s\cdot\boldsymbol{\sigma}(\mathbf{u}) + k_s\mathbf{u}$ is **SPD and linear** in the muscle weights $\mathbf{a}$:

- **Path A (Standard Characters — Exact Linear Green's Basis + Nonlinear Strain, `< 0.05 ms` GPU):**  
  Once per character identity, solve $\mathcal{L}\mathbf{u}_m^* = \mathbf{b}_m$ for each of the $M \approx 5\text{–}12$ muscles (`~205` PCG iterations to residual `< 1e-11` on a $65\times 61$ grid). At runtime, fuse:
  $$\mathbf{u}(\mathbf{x}, \mathbf{a}) = \sum_{m=1}^{M} a_m\,\mathbf{u}_m^*(\mathbf{x}), \qquad \mathbf{F} = \mathbf{I} + \nabla_s \mathbf{u}, \qquad \mathbf{E} = \tfrac{1}{2}(\mathbf{F}^\top\mathbf{F} - \mathbf{I}).$$
  Because $\mathbf{E}$ is evaluated *nonlinearly* on the superposed displacement $\mathbf{u}$, cross-muscle interactions (e.g., squinting while smiling) preserve exact finite-strain rotation invariance!
- **Path B (Dynamic Scars / Burns / Stiffness Edits — Live Red-Black Gauss-Seidel / Jacobi):**  
  When a story event cuts a ligament, stiffens a scar (`E_scar = 4×`, `strain0 = -c`), or morphs an orc brow ridge, $\mathcal{L}$ changes. Run 8–16 warm-started Red-Black Gauss-Seidel sweeps on a compact `128×128` face atlas (`~0.15 ms` on Metal GPU, zero cross-workgroup races — matching [`cloth_drape.wgsl`](../../../stdlib/physics/cloth_drape.wgsl)).

### 3.3 Quantitative 4-Zone Verification Results (`verify_T04` Test 3)

Solved on a curved ellipsoidal skull heightfield (`128×120 mm`, `2 mm` grid, `tol = 1e-11`) with realistic physiological peak skin displacements (`frontalis 4.2 mm`, `corrugator 2.6 mm`, `procerus 1.6 mm`, `orbicularis 2.8 mm`, `zygomaticus 3.4 mm`):

| Facial Zone | Anatomical Target | Peak Compression | Predicted Crease Angle | Target Angle | Angular Error | Nematic Alignment $\|\hat{\mathbf{t}}_w\cdot\hat{\mathbf{t}}_{\text{ref}}\|$ |
|---|---|---:|---:|---:|---:|---:|
| **Forehead** | Horizontal (`0°`) | 15.85% | `180.0°` | `0.0°` | **0.0°** | **0.999** |
| **Glabella (`11`s)** | Vertical (`90°`) | 15.69% | `90.0°` | `90.0°` | **0.0°** | **0.997** |
| **Crow's feet** | Radial to eye | 23.39% | `1.2°` | `0.2°` | **1.1°** | **0.992** |
| **Nasolabial** | Oblique (`~124°`) | 15.30% | `119.5°` | `124.3°` | **4.8°** | **0.986** |

> [!NOTE]
> **Key anatomical discovery during verification:** Placing `zygomaticus` force purely upward on the cheek compressed skin vertically *above* the cheek, giving the wrong horizontal (`17.7°`) crease. Modeling the real **medial nasolabial retaining septum** (`k_s` stiffened along the alar-to-modiolus line) with the lateral cheek fat pad pushing perpendicularly against it immediately locked the crease to **`119.5°`** (`4.8°` error, alignment **`0.986`**).

---

## 4. Exact Strain-Driven Micro-Pore & Wrinkle Continuum Filtering

### 4.1 Reusing Loft's Existing `continuum_pullback`

In [`stdlib/materials/continuum.wgsl`](../../../stdlib/materials/continuum.wgsl#L102-L107):
```wgsl
fn continuum_pullback(t: ContinuumTexel, j: mat2x2f) -> ContinuumTexel {
    let q = mat2x2f(t.second_mask.xy, t.second_mask.yz);
    let pulled = transpose(j) * q * j;
    return ContinuumTexel(t.pigment_phase,
        vec4f(transpose(j) * t.slope_height_r4.xy, t.slope_height_r4.zw),
        vec4f(pulled[0].x, 0.5 * (pulled[0].y + pulled[1].x), pulled[1].y, t.second_mask.w));
}
```

Let $\mathbf{x} = \boldsymbol{\phi}(\mathbf{u})$ be the deformed skin map with forward surface Jacobian $\mathbf{F} = \frac{\partial\mathbf{x}}{\partial\mathbf{u}} \in GL^+(2)$, and pass $\mathbf{j} = \mathbf{F}^{-1} = \frac{\partial\mathbf{u}}{\partial\mathbf{x}}$ into `continuum_pullback`. By the chain rule on $h(\mathbf{x}) = h_0(\mathbf{u}(\mathbf{x}))$:
$$\mathbf{s}' = \nabla_{\mathbf{x}} h = \mathbf{j}^\top \mathbf{s} = \mathbf{F}^{-\top}\mathbf{s}, \qquad \mathbf{M}'_2 = \mathbf{j}^\top \mathbf{M}_2 \mathbf{j} = \mathbf{F}^{-\top}\mathbf{M}_2\mathbf{F}^{-1}, \qquad \mathbf{C}'_{\text{pore}} = \mathbf{F}^{-\top}\mathbf{C}_{\text{pore}}\mathbf{F}^{-1}.$$

### 4.2 Automatic Reproduction of Nagano et al. (2015)

Along principal stretch $\lambda_i$ (eigenvalues of $\sqrt{\mathbf{F}^\top\mathbf{F}}$):
$$\sigma_i^{\prime\,2} = \frac{\sigma_{i,0}^2}{\lambda_i^2} \implies \alpha'_i = \frac{\alpha_{i,0}}{\lambda_i}.$$

- **Stretched skin ($\lambda_1 = 1.30$):** pore slopes flatten, roughness drops from `α = 0.283` $\to$ **`α = 0.218`** (**smoother, shinier highlights**).
- **Compressed skin ($\lambda_2 = 0.80$):** pores crowd and steepen, roughness rises from `α = 0.283` $\to$ **`α = 0.354`** (**rougher, more diffuse scatter**), *plus* supercritical buckling adds $\mathbf{C}_{\text{wrinkle}}$ along $\hat{\mathbf{k}}$ (total directional roughness $\alpha_{\parallel} = \sqrt{2\,\hat{\mathbf{k}}^\top(\mathbf{C}'_{\text{pore}} + \mathbf{C}_{\text{wrinkle}})\hat{\mathbf{k}}} = \mathbf{0.864}$ at $\Delta\varepsilon = 15.5\%$!).
- **Exact PSD & Covariance Laws (verified in Test 5):**
  - Left (world-space) rotation: $\mathbf{C}(\mathbf{R}_w\mathbf{F}) = \mathbf{R}_w\,\mathbf{C}(\mathbf{F})\,\mathbf{R}_w^\top$ (exact to `1e-15`).
  - Right (material-space) rotation: $\mathbf{C}_{\mathbf{R}_m\mathbf{C}_0\mathbf{R}_m^\top}(\mathbf{F}\mathbf{R}_m^\top) = \mathbf{C}_{\mathbf{C}_0}(\mathbf{F})$ (exact to `1e-15`).
  - Monte Carlo validation (`100,000` Gaussian micro-slopes): relative error `0.0121` (pure sampling variance).

### 4.3 Energy-Conserving LOD Split (No Double Counting!)

Let $\beta(\text{lod}) \in [0, 1]$ be the Nyquist visibility factor of wrinkle spatial frequency $k_c = 2\pi / \lambda_w$ relative to the pixel footprint $\delta_{\text{px}}$ (e.g., $\beta = \mathrm{smoothstep}(2.0, 0.5, k_c\,\delta_{\text{px}} / \pi)$ or analytic Gaussian pixel-filter attenuation $e^{-\frac{1}{2}k_c^2 \sigma_{\text{px}}^2}$):
$$\mathbf{s}_{\text{total}} = \underbrace{\mathbf{s}'_{\text{pore}}}_{\text{pulled-back micro}} + \underbrace{\sqrt{\beta}\,(-A_{\text{corr}}\,k_c\sin(\theta)\,\hat{\mathbf{k}})}_{\text{resolved deterministic fold}},$$
$$\mathbf{C}_{\text{total}} = \underbrace{\mathbf{C}'_{\text{pore}}}_{\text{pulled-back micro}} + \underbrace{(1 - \beta)\,2\Delta\varepsilon\,\hat{\mathbf{k}}\hat{\mathbf{k}}^\top}_{\text{unresolved residual variance}}.$$

At every distance from extreme macro ($\beta = 1$) to wide shot ($\beta = 0$), total second moment $\mathbb{E}[\mathbf{s}_{\text{res}}\mathbf{s}_{\text{res}}^\top] + \mathbf{C}_{\text{unres}} \equiv \mathbf{C}'_{\text{pore}} + \mathbf{C}_{\text{wrinkle}}$ is **conserved identically**. Note: `continuum_reconstruct_moments` already projects rounded `f32` moments back onto the PSD cone.

### 4.4 Objective Technical Comparison vs. `US 12,367,635 B2`

> *Engineering mechanism comparison only — **not legal advice**. Consult qualified patent counsel regarding granted claims of US 12,367,635 B2 (and any continuations/foreign counterparts) prior to commercial distribution.*

Per publicly available patent bibliographic/abstract records, **US 12,367,635 B2** (*"Skin microstructure texture filtering for runtime facial animations"*, Electronic Arts, inventor Chris Lewin, granted July 22, 2025) describes a **rasterized image-space separable 1D texture-tile convolution pipeline**:
1. Pre-computing a bank of 1D-filtered tiles indexed by filter axis angle and filter parameter from a neutral skin texture tile.
2. Computing per-pixel principal and orthogonal secondary deformation directions/parameters at runtime.
3. Selecting a pre-computed 1D-filtered tile matching the secondary axis/parameter and convolving it on-the-fly with a 1D kernel along the principal axis to produce a 2D-filtered texture tile.

By contrast, the **first-principles continuum mechanics architecture in this note** uses a completely different mathematical mechanism:

| Dimension | `US 12,367,635 B2` (Public Abstract) | T04 Continuum Bilayer Architecture |
|---|---|---|
| Texture representation | Bank of pre-computed **1D-filtered texture tiles** indexed by angle & parameter | Standard **isotropic mipmapped slope moments** (LEAN mapping, Olano & Baker 2010) |
| Runtime anisotropic filtering | Select 1D-filtered tile + **runtime 1D-kernel convolution** | **Exact algebraic tensor congruence** $\mathbf{C}' = \mathbf{F}^{-\top}\mathbf{C}\mathbf{F}^{-1}$ via `continuum_pullback` (zero kernel taps, zero tile bank!) |
| Wrinkle synthesis | Filtered animated/neutral skin texture tiles | **Analytic Biot/FvK bilayer buckling** from 2D membrane PDE ($\lambda_w, \varepsilon_c, A, \mathbf{C}_{\text{wrinkle}}$) |
| Pore stretch/compression physics | Image-space kernel parameter mapping | Covariant 1-form pullback ($\mathbf{s}' = \mathbf{F}^{-\top}\mathbf{s}$) + additive rank-1 buckling variance |

---

## 5. WGSL-Ready Reference Implementation & Packing Contract

```wgsl
// Branchless f32 2x2 symmetric eigensolver (verified vs numpy.linalg.eigh across 205 cases:
// max eigenvalue err = 2.62e-08, max 1 - |k . k_ref| = 3.73e-08)
struct StrainEigen2D {
    eps_min: f32,  // most compressive effective strain (< 0 in compression)
    eps_max: f32,  // most tensile effective strain
    k_dir: vec2f,  // unit wrinkle wavevector (perpendicular to crease lines)
};

fn eigh2x2_sym(e00: f32, e01: f32, e11: f32) -> StrainEigen2D {
    let mid  = 0.5 * (e00 + e11);
    let diff = 0.5 * (e00 - e11);
    let rad  = sqrt(diff * diff + e01 * e01);
    let eps_min = mid - rad;
    let eps_max = mid + rad;
    let ang_max = 0.5 * atan2(2.0 * e01, e00 - e11);
    let ang_min = ang_max + 1.57079632679;
    let k_dir = select(vec2f(cos(ang_min), sin(ang_min)), vec2f(1.0, 0.0), rad < 1e-12);
    return StrainEigen2D(eps_min, eps_max, k_dir);
}

// Compute nonlinear Green-Lagrange strain E = 0.5 * (F^T F - I), add Langer pre-tension E0,
// pull back micro-pore ContinuumTexel, and fuse buckled wrinkle slope + residual covariance!
fn eval_wrinkled_skin_moments(
    tex_iso: ContinuumTexel,   // isotropic LEAN mipmapped pore/groove texel
    F: mat2x2f,                // forward 2x2 surface Jacobian d(x)/d(u) from muscle membrane
    E0: mat2x2f,               // Langer's cleavage-line pre-strain tensor
    lam_w_mm: f32,             // Biot wavelength 2*pi*h_e*(Ebar_e / (3*Ebar_d))^(1/3)
    eps_c: f32,                // Biot critical strain 0.25*(3*Ebar_d / Ebar_e)^(2/3)
    p_age: f32,                // lifetime plastic fatigue memory in [0, 1)
    u_mm: vec2f,               // rest-space chart coordinate in mm
    phase_bias: f32,           // anchored crease phase offset (from rest wrinkle chart)
    lod_vis: f32,              // Nyquist visibility beta in [0, 1] (1=macro resolved, 0=far field)
) -> ContinuumTexel {
    // 1. Exact inverse Jacobian j = F^{-1} for covariant slope pullback
    let det = max(F[0].x * F[1].y - F[1].x * F[0].y, 1e-5);
    let inv_F = mat2x2f(
        vec2f( F[1].y, -F[0].y) / det,
        vec2f(-F[1].x,  F[0].x) / det,
    );
    var t = continuum_pullback(tex_iso, inv_F);

    // 2. Nonlinear Green-Lagrange strain E = 0.5 * (F^T F - I) + Langer pre-tension E0
    let C = transpose(F) * F;
    let e00 = 0.5 * (C[0].x - 1.0) + E0[0].x;
    let e01 = 0.5 *  C[0].y        + E0[0].y;
    let e11 = 0.5 * (C[1].y - 1.0) + E0[1].y;
    let eig = eigh2x2_sym(e00, e01, e11);

    // 3. Supercritical pitchfork excess + plastic age memory (additive in strain variance)
    let d_eps_dyn = max(0.0, -eig.eps_min - eps_c);
    let d_eps_age = 0.025 * p_age;
    let d_eps_tot = d_eps_dyn + d_eps_age;
    if d_eps_tot > 0.0 {
        let k_mag = 6.28318530718 / max(lam_w_mm, 0.25);
        // 1-step quartic arc-length correction: +0.375 * d_eps (24.7x lower error at 12% strain!)
        let amp_mm = (lam_w_mm / 3.14159265359) * sqrt(d_eps_tot) * (1.0 + 0.375 * d_eps_tot);
        let phase = dot(eig.k_dir, u_mm) * k_mag + phase_bias;
        // Resolved normal perturbation (fades smoothly as sub-pixel)
        let grad_res = (-amp_mm * k_mag * sin(phase) * sqrt(lod_vis)) * eig.k_dir;
        let s0 = t.slope_height_r4.xy;
        t.slope_height_r4.x += grad_res.x;
        t.slope_height_r4.y += grad_res.y;
        // Unresolved residual second moment (scale-invariant: 2 * d_eps * k k^T)
        let c_unres = (1.0 - lod_vis) * 2.0 * d_eps_tot;
        t.second_mask.x += c_unres * eig.k_dir.x * eig.k_dir.x;
        t.second_mask.y += c_unres * eig.k_dir.x * eig.k_dir.y;
        t.second_mask.z += c_unres * eig.k_dir.y * eig.k_dir.y;
        // Exact raw second moment update for shifted mean (s0 + g)(s0 + g)^T - s0 s0^T
        t.second_mask.x += 2.0 * s0.x * grad_res.x + grad_res.x * grad_res.x;
        t.second_mask.y += s0.x * grad_res.y + s0.y * grad_res.x + grad_res.x * grad_res.y;
        t.second_mask.z += 2.0 * s0.y * grad_res.y + grad_res.y * grad_res.y;
    }
    return t;
}
```

### Compact Buffer Packing (Replacing Scalar `OutNormals[i].w`)

Rather than stuffing a single scalar `strain` into `fract(OutNormals[i].w)`, emit a lightweight per-vertex or `128×128` face-atlas `vec4<f16>` field (`64 KB` for a `128×128` `f16` RGBA atlas — **0.05%** of the `128 MB` WebGPU budget!):
- `.x`: `eps_min` (signed min effective principal strain),
- `.y`: `eps_max` (signed max effective principal strain),
- `.z`: `angle_k` (wavevector angle in $[-\pi/2, \pi/2]$; **or** double-angle `(cos 2θ, sin 2θ)` for bilinear-interpolation safety without branch-cut wrap artifacts!),
- `.w`: `p_age` (lifetime plastic fatigue memory in $[0, 1)$).

*(For seamless texture filtering of orientations, prefer **nematic double-angle** `vec2f(cos 2θ, sin 2θ)` — standard half-angle recovery `0.5 * atan2(s2, c2)` eliminates the ±90° interpolation flip completely!)*

---

## 6. Verification Summary (`verify_T04_wrinkle_buckling.py`)

Run command: `uv run --no-project --with numpy python3 scripts/verify_T04_wrinkle_buckling.py`

| Suite | Key Verified Quantities | Result |
|---|---|---|
| **Test 1:** Biot / Huang–Suo Dispersion & Langer Tilt | Age 20/42/65: $\lambda_w = 1.889 / 2.988 / 4.802\text{ mm}$, $\varepsilon_c = 5.42 / 2.48 / 1.10\%$; `eps rel_err = 0.00e+00`, `C_fric == C_bonded` at $\nu_d = 0.5$; Langer tilt `60.0° → 39.6° → 33.5°` | **PASS** |
| **Test 2:** Arc-Length & Slope Variance | 64-pt Gauss–Legendre exact elliptic integral vs. FvK & quartic correction (**24.7× error reduction** at 12%: `7.56% → 0.31%`); $\mathbf{C}_{\text{wrinkle}} = 2\Delta\varepsilon\,\hat{\mathbf{k}}\hat{\mathbf{k}}^\top$ scale invariance across `[1, 3, 6] mm` to `1e-15` | **PASS** |
| **Test 3:** 2D Membrane PDE (4 Zones) | Matrix-free PCG residual `< 1e-11` (`202–206` iters); forehead `0.0° err` (`0.999`), glabella `0.0° err` (`0.997`), crow's feet `1.1° err` (`0.992`), nasolabial `4.8° err` (`0.986`); dead-GNM `0.86%` vs live `15.85%` | **PASS** |
| **Test 4:** Age Memory ($20 \to 65$) | Static/active depth: age 20 (`0.021/0.195 mm`) $\to$ age 42 (`0.112/0.365 mm`) $\to$ age 65 (`0.222/0.628 mm`); **3.02×** active depth growth | **PASS** |
| **Test 5:** `continuum_pullback` & Nagano (2015) | 100k MC micro-slope rel err `0.0121`; stretch `λ=1.30` lowers $\alpha: 0.283 \to 0.218$; compress `λ=0.80` raises $\alpha: 0.283 \to 0.354$ (+ wrinkle $\to 0.864$); left/right rotation laws exact to `1e-15`; LOD energy exact | **PASS** |
| **Test 6:** Branchless WGSL `f32` Eigensolver | 205 random + degenerate matrices: max eigenvalue error `2.62e-08`, max `1 - |k·k_ref| = 3.73e-08` | **PASS** |

---

## 7. Remaining Engineering Risks & Next Steps

1. **Rotating-Wavevector Phase Anchoring (Anti-"Swim"):** In the minimal WGSL snippet above, `dot(eig.k_dir, u_mm)` shifts phase smoothly if $\hat{\mathbf{k}}$ rotates rapidly during mixed expressions. Use **rest-space material-anchored multi-origin blending** (already prototyped in `stdlib/sdf/continuum_skin.loft` lines 62–72!) or a **scalar wrinkle phase field** $\Phi(\mathbf{u})$ per muscle group (e.g., $\Phi_{\text{frontalis}}$, $\Phi_{\text{corrugator}}$, $\Phi_{\text{orbicularis}}$) modulated by the exact buckling amplitude $A(\varepsilon)$ and wavevector covariance $\mathbf{C}_{\text{wrinkle}}$.
2. **Memory Budget (`128 MB` WebGPU Ceiling):** Per `17_HANDOFF.md`, the skin atlas hit `190 MB`. Storing the $M=5\text{–}12$ muscle basis fields $\mathbf{u}_m^*$ at **`128×128` `rg16float`** takes only `12 × 64 KB = 768 KB` (**< 0.8 MB** total!) because muscle displacements are smooth low-frequency fields (`> 8 mm`), while high-frequency `2–5 mm` wrinkles are evaluated *analytically* per pixel!
3. **Self-Shadowing & Cavity Specular Occlusion:** At high compression ($\Delta\varepsilon > 10\%$), sinusoidal valleys exhibit slight geometric self-shadowing and Smith G1 masking. Apply mild micro-cavity occlusion derived analytically from valley coverage $v(\theta) = \left(\frac{1 + \cos\theta}{2}\right)^2$ *only* inside specular/indirect-diffuse terms — never multiply base albedo by black lines.
4. **Immediate Next Step (Neon + Claude):** Recompute the 5-muscle `128×128` Green's basis on Google GNM's template head (using vertex groups `forehead_region`, `eye_sockets`, `nose_region`, `left/right_cheek_region` already loaded in `bake_skin.py`), export as `768 KB` `rg16float`, wire `eval_wrinkled_skin_moments` into `gnm_face_unified.wgsl`, and verify side-by-side neutral / brow-raise / frown / squint / smile renders at age 20 and age 65.
