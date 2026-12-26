# T06 — Procedural Hairstyles as Short Programs & Kirchhoff–Cosserat Fiber Mechanics

**Session:** Frontier Graphics Theory Session (2026-12-26)  
**Author:** T06 [Helium]  
**Scope:** License-clean, mathematically grounded procedural hairstyles, beards, mustaches, eyebrows, and eyelashes — unified via scalp tangent-field topology, exact Kirchhoff–Cosserat $SO(3)$ elastic rod equilibrium (aligned with `stdlib/motion/cosserat.loft`), electrostatic lock clumping, log-normal micro-geometry, and eyelid-margin frame placement.  
**License Guarantee:** 100% clean-room analytical physics and differential geometry. **NO** USC-HairSalon, **NO** Hair20k, **NO** DiffLocks, **NO** CT2Hair, **NO** Unreal/MetaHuman/RTXCR/Unity code or assets. Every hairstyle is a **short typed program** ($\sim$10 scalar/curve parameters + seed) settled by gravity and unilateral SDF collision.

---

## 0. Forensic Audit of Current Grooms (`build_grooms_v2.py` & `groom_v2_manifest.json`)

Before deriving the replacement theory, we audited the exact shipped human/orc generator [build_grooms_v2.py](file:///Users/nicholasbardy/git/loft/out/aaa_hero_unified/build_grooms_v2.py) and its measured outputs [groom_v2_manifest.json](file:///Users/nicholasbardy/git/loft/out/aaa_hero_unified/groom_v2_manifest.json), cross-referenced against [16_TRIPLE_A_MAP.md](file:///Users/nicholasbardy/git/skyrim_max/frontier/16_TRIPLE_A_MAP.md) and [17_HANDOFF.md](file:///Users/nicholasbardy/git/skyrim_max/frontier/17_HANDOFF.md).

### Measured Defects vs. Real Human Hair

| Metric / Group | Current `Groom_human_v2.bin` (Measured) | Real Human Target | Root Cause in `build_grooms_v2.py` |
|---|---:|---:|---|
| **Scalp root diameter** | `0.2049 mm` (`0.0205 cm`, ~3× too thick) | `0.065–0.075 mm` median (`0.045–0.11 mm` range) | Hardcoded `root_cm=0.0205` (lines 934, 963) to fake coverage without sorted hair OIT |
| **Width spread (CV)** | `~4.6%` (`jitter=0.08` uniform $\Rightarrow \sigma/\mu = 0.08/\sqrt{3}$) | `~22%` CV ($\operatorname{LogNormal}(\ln 0.07, 0.22^2)$) | `rng.uniform(1 - jitter, 1 + jitter)` (line 693) instead of log-normal |
| **Beard straightness** | `0.97` (`bend_p50 = 3.26°`) | `0.78–0.90` (coarse oval waves/curls) | `own_b = [..., -beard_len * t**0.96, ...]` with `0.05` sin wobble (lines 982–990) |
| **Eyebrow straightness** | `0.99` (`bend_p50 = 0.30°`) | `0.85–0.94` (gentle supraorbital arch) | Literally a straight ray `grain * b_len * t` with `-0.04 * t**1.8` z-droop (lines 1043–1044) |
| **Scalp bend spikes** | `bend_p95 = 15.87°`, **`bend_max = 167.99°`** | Smooth continuous curvature ($< 25^\circ$/seg) | Discrete KD-tree midpoint pushout + `enforce_min_seg_length` kinks (beard hits `179.07°`!) |
| **Orc braid twist** | `bend_max = 102.73°` (`4π` over 15 segs) | Smooth helical plait | `19.46 cm` braid crammed into only 15 segments (`13 mm`/seg) |
| **Eyelashes buried (seg0 mid)** | **`96.818%`** (`gt50 = 96.818%`, `pts = 54.409%`) | **`0.000%`** across all blink poses | `build_eyelash_strands` skips `collider.enforce_collision`, overrides `out_dir` with hardcoded `fwd`, and `verify_groom` skips `grp == 5`! |
| **Eyelash emergence angle** | **`-43.33°` median** (`97.727%` negative!) | Strictly `> +15°` outward | Root placed on orbital crease tris with `fwd = [..., 0.17, 1.0]` pointing *into* lid normal |
| **Eyelash root depth** | **`-0.33 mm` median** (`95.682%` $> 0.5\text{ mm}$ deep!) | `≥ +0.35 mm` outside tarsal SDF | No outward normal offset along anterior tarsal border |
| **Edge harshness (beard/brow)** | Hard cutoff at zone threshold | Soft `2 mm` follicle alpha/roughness ramp | Pure binary root spawn without follicle emergence attenuation or tapering vellus fringe |
| **Control-point allocation** | Uniform `16 CP` on *all* 48,000 strands | Adaptive: `16–24 CP` scalp, `4–6 CP` facial | `5.38 mm` mustache gets 15 segs (`0.36 mm`/seg) while `196 mm` braid starves |

**Key structural takeaway:** All three visual failures reported in [16_TRIPLE_A_MAP.md](file:///Users/nicholasbardy/git/skyrim_max/frontier/16_TRIPLE_A_MAP.md) — ruler-stiff curves, wig-like uniform thickness/edges, and 97% buried eyelashes — are **geometry-authoring bugs**, not just renderer bugs. Fixing rendering alone (8-layer PPLL + tail merge + dual scattering) will draw stiff ruler-tubes more accurately. Replacing the ad-hoc displacement formulas with a unified geometric-mechanics program fixes the root cause permanently.

---

## 1. Scalp Flow as a Geodesic Tangent Vector Field with Topological Singularities

### 1.1 Manifold Formulation & The Poincaré–Hopf Constraint

Let $\mathcal{M}_{\text{scalp}} \subset \mathbb{R}^3$ be the smooth 2-manifold of hair-bearing scalp skin (bounded by the closed hairline curve $\partial \mathcal{M}_{\text{scalp}}$, with outward unit normal $\mathbf{n}(\mathbf{x})$ and tangent plane $T_{\mathbf{x}}\mathcal{M}_{\text{scalp}}$).

A groom's **initial root-flow direction field** is a smooth unit tangent vector field $\mathbf{v} : \mathcal{M}_{\text{scalp}} \to T\mathcal{M}_{\text{scalp}}$, $\|\mathbf{v}(\mathbf{x})\| = 1$. By the **Poincaré–Hopf theorem** on a manifold with boundary (topological disk, Euler characteristic $\chi(\mathcal{M}_{\text{scalp}}) = 1$):

$$\sum_{p \in \mathcal{S}} \operatorname{ind}_p(\mathbf{v}) + \operatorname{turn}_{\partial \mathcal{M}_{\text{scalp}}}(\mathbf{v}) = \chi(\mathcal{M}_{\text{scalp}}) = 1.$$

For natural human hair growing **outward** across the closed hairline boundary (wait: outward flow around the boundary yields boundary index contribution $+1$ for a radial source, or if you close the scalp with the rest of the head sphere $\chi(S^2) = 2$, the neck/face forms an index $+1$ sink or boundary, leaving the scalp interior with **total singularity index $+1$**):
- **Crown whorl (cowlick):** isolated singularity of index **$\operatorname{ind} = +1$** (spiral source in local geodesic normal coordinates).
- **Double crown:** two index $+1$ whorls separated by an index **$-1$** saddle (so $+1 + 1 - 1 = +1$!).
- **Parting line $\Gamma_{\text{part}}$:** a 1D codimension-1 source seam whose signed distance $d_{\text{part}}(\mathbf{x})$ drives opposing tangent directions $\mathbf{v} \to \pm \nabla_{\mathcal{M}} d_{\text{part}}(\mathbf{x})$ across $\Gamma_{\text{part}}$ (smoothly bridged by $\tanh(d_{\text{part}} / w_{\text{part}})$ so there is no $C^0$ discontinuity for the root frames).
- **Hairline / fringe boundary:** Neumann/Robin boundary constraint biasing $\mathbf{v}$ along the desired sweep (swept back, forehead bangs, or side-parted cascade).

### 1.2 Local Singular Basis Functions (Geodesic Polar Coordinates)

Around any point singularity $\mathbf{x}_i \in \mathcal{M}_{\text{scalp}}$ with geodesic distance $r_i(\mathbf{x}) = d_{\mathcal{M}}(\mathbf{x}, \mathbf{x}_i)$ and local tangent vector $\mathbf{u}_i(\mathbf{x}) = \operatorname{Log}_{\mathbf{x}_i}(\mathbf{x}) / r_i(\mathbf{x}) \in T_{\mathbf{x}}\mathcal{M}_{\text{scalp}}$ (computed via parallel transport of the unit radial geodesic direction):

1. **Index $+1$ Spiral Whorl / Cowlick** (with swirl angle $\phi_i \in [-\frac{\pi}{2}, \frac{\pi}{2}]$ and falloff radius $\sigma_i$):
   $$\mathbf{v}_{\text{whorl}, i}(\mathbf{x}) = \exp\!\left(-\frac{r_i^2}{2\sigma_i^2}\right) R_{\mathbf{n}(\mathbf{x})}(\phi_i)\,\nabla_{\mathcal{M}} \log(r_i + \varepsilon),$$
   where $R_{\mathbf{n}}(\phi)$ rotates by $\phi$ in the tangent plane $T_{\mathbf{x}}\mathcal{M}_{\text{scalp}}$ around $\mathbf{n}(\mathbf{x})$:
   $$R_{\mathbf{n}}(\phi)\mathbf{w} = \cos\phi\,\mathbf{w} + \sin\phi\,(\mathbf{n} \times \mathbf{w}).$$
   - $\phi_i = 0$: pure radial cowlick source ($\nabla_{\mathcal{M}} \log r_i$).
   - $\phi_i = \pm \frac{\pi}{2}$: pure vortex (still index $+1$!).
   - $\phi_i \in (0.35, 0.95)$ rad: realistic clockwise/counter-clockwise human crown whorl.

2. **Index $-1$ Saddle** (required automatically when placing two whorls to preserve $\sum \operatorname{ind} = +1$):
   In local geodesic polar angle $\theta_i$ relative to a reference tangent $\mathbf{e}_1$:
   $$\mathbf{v}_{\text{saddle}, i}(\mathbf{x}) = w_i(r_i)\,\bigl(\cos(\theta_i - 2\psi_i)\,\mathbf{e}_r - \sin(\theta_i - 2\psi_i)\,\mathbf{e}_\theta\bigr),$$
   which maps $\theta \mapsto -\theta + 2\psi_i$, having winding number **$-1$** and principal parting orientation $\psi_i$.

3. **Parting Line Ridge Source $\Gamma_{\text{part}}$** (a smooth curve on $\mathcal{M}_{\text{scalp}}$ from forehead hairline toward crown whorl):
   Let $d_{\text{part}}(\mathbf{x}) \in \mathbb{R}$ be the oriented geodesic signed distance from $\Gamma_{\text{part}}$, and $s_{\text{part}}(\mathbf{x}) \in [0, 1]$ the parameter along the part. With parting half-width $w_{\text{part}} \in [3, 18]\text{ mm}$ and forward-vs-back rake angle $\beta_{\text{part}}$:
   $$\mathbf{v}_{\text{part}}(\mathbf{x}) = \exp\!\left(-\frac{d_{\text{part}}^2}{2\sigma_{\text{part}}^2}\right)\!\Bigl[\tanh\!\left(\frac{d_{\text{part}}}{w_{\text{part}}}\right)\nabla_{\mathcal{M}} d_{\text{part}} + \tan\beta_{\text{part}}\,\mathbf{t}_{\text{part}}\Bigr],$$
   where $\mathbf{t}_{\text{part}}$ is the unit tangent of $\Gamma_{\text{part}}$ transported to $\mathbf{x}$. Notice $\tanh(d_{\text{part}} / w_{\text{part}}) \in [-1, 1]$ smoothly flips orientation across the part line without vanishing poorly outside it, while the Gaussian envelope $\exp(-d_{\text{part}}^2 / (2\sigma_{\text{part}}^2))$ lets it blend seamlessly into the crown whorl and nape gravity field!

### 1.3 Harmonic / RBF Tangent-Field Blending on $\mathcal{M}_{\text{scalp}}$

Combine all prescribed constraints via **vector-field Dirichlet energy minimization** (or fast closed-form radial-basis blending for real-time authoring):

**Closed-form RBF blend (zero linear solve, $O(|\mathcal{S}|)$ per root):**
$$\tilde{\mathbf{v}}(\mathbf{x}) = \alpha_g\,\Pi_{\mathcal{M}}\!\left(\hat{\mathbf{g}}\right) + \sum_{i} w_i(\mathbf{x})\,\mathbf{v}_{\text{whorl},i}(\mathbf{x}) + w_{\text{part}}(\mathbf{x})\,\mathbf{v}_{\text{part}}(\mathbf{x}) + w_{\text{front}}(\mathbf{x})\,\mathbf{v}_{\text{front}}(\mathbf{x}),$$
where $\Pi_{\mathcal{M}}(\mathbf{w}) = \mathbf{w} - (\mathbf{w}\cdot\mathbf{n})\mathbf{n}$ projects onto $T_{\mathbf{x}}\mathcal{M}_{\text{scalp}}$, and the final root emergence tangent tilts out of the scalp by an anatomical **follicle elevation angle** $\theta_{\text{elev}}(\mathbf{x}) \in [12^\circ, 65^\circ]$ (low $12^\circ–25^\circ$ at nape/temples, higher $35^\circ–65^\circ$ at crown/part for natural root lift/volume):
$$\mathbf{d}_2(0) = \cos\theta_{\text{elev}}\,\frac{\tilde{\mathbf{v}}(\mathbf{x})}{\|\tilde{\mathbf{v}}(\mathbf{x})\|} + \sin\theta_{\text{elev}}\,\mathbf{n}(\mathbf{x}).$$

**Optional harmonic smoothing (for exact mesh-geodesic consistency):**
Minimize the discrete Dirichlet energy $\sum_{(i,j)\in E} w_{ij} \|\mathbf{v}_i - R_{ji}\mathbf{v}_j\|^2$ using the Levi-Civita parallel-transport rotation $R_{ji}$ across each mesh edge, subject to soft constraints at whorls/part/hairline (a single sparse SPD linear solve in $\mathbb{C}$ over 1D tangent angles — trivial offline on the 17.8k-vertex GNM template!).

### 1.4 The 10-Parameter Analytic Hairstyle Program

Every core human hairstyle (buzz, slick-back, side part, middle part, wavy curtain, curly bob, afro/coils, warrior topknot) is represented as a **10-parameter short program** $\Theta \in \mathbb{R}^{10}$:

| # | Symbol | Physical Meaning | Range | Default (Side-Part Wavy) |
|---:|---|---|---|---|
| 1 | $(u_w, v_w)$ | Crown whorl position on scalp UV (2-tuple counts as 1 locus) | $\mathcal{M}_{\text{scalp}}$ | $(0.0, +0.18)$ rear crown |
| 2 | $\phi_w$ | Whorl swirl angle ($\text{rad}$; CW vs CCW) | $[-\pi/2, +\pi/2]$ | $+0.55\text{ rad}$ |
| 3 | $x_{\text{part}}$ | Parting line lateral offset (`0` = center, `±1` = deep side) | $[-1, +1]$ | $-0.38$ ($\approx -2.8\text{ cm}$) |
| 4 | $w_{\text{part}}$ | Part sharpness / transition width | $[3, 25]\text{ mm}$ | $8.0\text{ mm}$ |
| 5 | $\alpha_{\text{sweep}}$ | Front-hairline sweep bias (bangs `-` vs slicked back `+`) | $[-1, +1]$ | $+0.45$ |
| 6 | $\theta_{\text{elev}}$ | Base follicle emergence angle / root lift | $[12^\circ, 70^\circ]$ | $42^\circ$ crown, $20^\circ$ nape |
| 7 | $L_{\text{base}}$ | Mean strand arc length (modulated by zone map) | $[0.006, 0.35]\text{ m}$ | $0.14\text{ m}$ |
| 8 | $e = a/b$ | Cross-section ellipticity (circular `1.0` → flat ribbon `2.0`) | $[1.0, 2.1]$ | $1.25$ |
| 9 | $(\kappa_0, \tau_0)$ | Intrinsic rest Darboux curvature & twist (magnitude + helical pitch) | $\kappa_0 \in [0, 300]\text{ m}^{-1}$ | $(38, 32)\text{ m}^{-1}$ |
| 10 | $c_{\text{clump}}$ | Electrostatic clumping strength (loose halo `0` → defined locks `1`) | $[0, 1]$ | $0.68$ |

> **Why this kills ad-hoc curve scripts:** Parameter changes are *interpretable by both humans and LLMs* ("deepen the side part 1 cm, shorten nape, raise curl from Type 2B to 3B"), differentiable through the equilibrium solver, and **zero-training / 100% license-free**.

---

## 2. Exact Kirchhoff–Cosserat $SO(3)$ Equilibrium for the Full Biological Curl Spectrum

We align **1-to-1** with Loft's existing Lie-group rod module [cosserat.loft](file:///Users/nicholasbardy/git/loft/stdlib/motion/cosserat.loft) and [lie.loft](file:///Users/nicholasbardy/git/loft/stdlib/motion/lie.loft):
- Material tangent is **$\mathbf{d}_2 = R\mathbf{e}_y$** (Loft's `+Y` rod axis).
- Principal cross-section axes are **$\mathbf{d}_1 = R\mathbf{e}_x$** (major semi-axis $a$) and **$\mathbf{d}_3 = R\mathbf{e}_z$** (minor semi-axis $b$).
- Material-frame Darboux vector is **$\boldsymbol{\Omega}(s) = (\kappa_1(s), \tau(s), \kappa_3(s))^\top$** (`x/z` = bends, `y` = twist, in $\text{rad/m}$).

### 2.1 Exact Continuous Static Equilibrium Equations (Bertails et al. 2006 *Super-Helices*)

For an inextensible, unshearable elastic rod of length $L$ parameterized by arc length $s \in [0, L]$:

**Kinematics:**
$$\frac{d\mathbf{r}}{ds} = \mathbf{d}_2(s), \qquad \frac{dR}{ds} = R(s)\,[\boldsymbol{\Omega}(s)]_\times, \qquad \frac{dq}{ds} = \frac{1}{2}\,q(s)\otimes\bigl(0,\,\boldsymbol{\Omega}(s)\bigr).$$

**Force & Moment Balance (spatial frame, with distributed body + contact force $\mathbf{f}(s) = \rho A\mathbf{g} + \mathbf{f}_{\text{col}}(s)$):**
$$\frac{d\mathbf{n}}{ds} + \mathbf{f}(s) = \mathbf{0}, \qquad \frac{d\mathbf{m}}{ds} + \mathbf{r}'(s)\times\mathbf{n}(s) = \mathbf{0},$$
with free-tip boundary conditions $\mathbf{n}(L) = \mathbf{0}$, $\mathbf{m}(L) = \mathbf{0}$, giving exact closed-form integrals:
$$\mathbf{n}(s) = \rho A(L-s)\mathbf{g} + \int_s^L \mathbf{f}_{\text{col}}(\sigma)\,d\sigma, \qquad \mathbf{m}(s) = \int_s^L \mathbf{d}_2(\sigma)\times\mathbf{n}(\sigma)\,d\sigma.$$

In the **material frame**, with $\mathbf{N} = R^\top\mathbf{n}$ and $\mathbf{M} = R^\top\mathbf{m}$:
$$\frac{d\mathbf{M}}{ds} + \boldsymbol{\Omega}(s)\times\mathbf{M}(s) + \mathbf{e}_y\times\mathbf{N}(s) = \mathbf{0}.$$

### 2.2 Anisotropic Elliptical Constitutive Law

Real human hair exhibits a continuous biological link between **cross-section ellipticity** $e = a/b$ and **curl class** (Asian straight $e \approx 1.0–1.2$, Caucasian wavy/curly $e \approx 1.25–1.55$, African coily $e \approx 1.65–2.1$). For an ellipse with semi-axes $a$ along $\mathbf{d}_1$ and $b$ along $\mathbf{d}_3$:

$$A = \pi a b, \qquad I_1 = \frac{\pi}{4} a b^3, \qquad I_3 = \frac{\pi}{4} a^3 b, \qquad J = \frac{\pi a^3 b^3}{a^2 + b^2},$$
$$\mathbf{B} = \operatorname{diag}(E I_1,\; G J,\; E I_3), \qquad G = \frac{E}{2(1+\nu)},$$
$$\mathbf{M}(s) = \mathbf{B}\bigl(\boldsymbol{\Omega}(s) - \boldsymbol{\Omega}_0(s)\bigr) \iff \boldsymbol{\Omega}(s) = \boldsymbol{\Omega}_0(s) + \mathbf{B}^{-1} R(s)^\top \mathbf{m}(s).$$

Notice the physical beauty when $a > b$:
- $I_1 / I_3 = (b/a)^2 = e^{-2} < 1$.
- For $e = 1.85$ (Type 4A coily), the fiber is **$3.42\times$ easier to bend around its wide axis $\mathbf{d}_1$** than around $\mathbf{d}_3$! It naturally buckles out-of-plane into preferential ribbon coils instead of symmetric wire helices.
- Typical keratin fiber constants: $E \approx 3.5\text{ GPa}$, $\nu \approx 0.37$, $G \approx 1.28\text{ GPa}$, $\rho \approx 1320\text{ kg/m}^3$.

### 2.3 The Elastogravity Length $L_g$ Explains Root-Stretching vs. Tip-Curling!

Form the dimensionless **gravito-elastic number** $\Gamma$ and characteristic **elastogravity length** $L_g$:
$$L_g = \left(\frac{E I_{\min}}{\rho g A}\right)^{1/3}, \qquad \Gamma = \left(\frac{L}{L_g}\right)^3.$$

For a median $d = 70\,\mu\text{m}$ circular keratin hair ($a = b = 35\,\mu\text{m}$):
$$A = 3.848\times 10^{-9}\text{ m}^2, \quad \rho g A = 4.984\times 10^{-5}\text{ N/m}, \quad EI = 4.129\times 10^{-9}\text{ N}\cdot\text{m}^2,$$
$$\boxed{L_g \approx 4.36\text{ cm}.}$$

This single number explains **every** regime of human hair without a single hack:

1. **Facial hair (lashes `9 mm`, brows `10 mm`, mustache `6 mm`):** $L \ll L_g \implies \Gamma \approx 0.003\text{–}0.012 \ll 1$. **Stiffness-dominated.** Gravity is negligible; intrinsic rest curvature $\boldsymbol{\Omega}_0$ holds rigidly.
2. **Medium/long scalp hair (`12–25 cm`):** $L > L_g \implies \Gamma \approx 20\text{–}190$. **Gravity-unwound root, curl-dominated tip!**
   - Near the root ($s = 0$), the gravitational moment scale is $M_g(0) \sim \rho g A \frac{L^2}{2}$, which exceeds the elastic coil moment $E I_1 \kappa_0$, **unwinding the curl** toward straight vertical hang.
   - Near the free tip ($s \to L$), the remaining overhanging length satisfies $L - s < L_g$, so $M_g(s) \propto (L - s)^2 \to 0$ and $\boldsymbol{\Omega}(s) \to \boldsymbol{\Omega}_0(s)$ — **exact tighter curls at the free tip**, naturally reproducing what every uniform sine-wave script gets completely wrong!
3. **Why naive sine waves fail:** A naive sine wave $y(s) = A\sin(\omega s)$ has constant wavelength, zero torsion, zero cross-section anisotropy, zero inextensibility, and equal curvature at root and tip. A constant-$\boldsymbol{\Omega}_0$ Cosserat rod automatically generates the full Type 1 $\to$ 2B $\to$ 3B $\to$ 4A spectrum **with exact helical torsion, root-to-tip stretch, and physical length contraction under curl**.

### 2.4 Exact Discrete Variational Formulation (Aligned with `cosserat.loft`)

Using `cosserat.loft`'s exact **geodesic midpoint rule** with uniform segment length $h = L / N$:
$$q_{k+\frac{1}{2}} = \operatorname{q\_norm}\!\bigl(q_k \otimes \operatorname{q\_exp}(\tfrac{h}{2}\boldsymbol{\Omega}_k)\bigr), \qquad \mathbf{r}_{k+1} = \mathbf{r}_k + h\,R(q_{k+\frac{1}{2}})\mathbf{e}_y, \qquad q_{k+1} = \operatorname{q\_norm}\!\bigl(q_k \otimes \operatorname{q\_exp}(h\boldsymbol{\Omega}_k)\bigr).$$

Define the total potential energy over $\{\boldsymbol{\Omega}_k\}_{k=0}^{N-1}$:
$$\mathcal{E}(\boldsymbol{\Omega}) = \frac{h}{2}\sum_{k=0}^{N-1}(\boldsymbol{\Omega}_k - \boldsymbol{\Omega}_{0,k})^\top\mathbf{B}(\boldsymbol{\Omega}_k - \boldsymbol{\Omega}_{0,k}) - \sum_{i=1}^{N} m_i\,\mathbf{g}^\top\mathbf{r}_i + \sum_{i=1}^{N} \frac{k_c}{2}\bigl[\max(0, \delta_i - \phi(\mathbf{r}_i))\bigr]^2 + \text{midpoints}.$$

Stationarity $\frac{\partial \mathcal{E}}{\partial \boldsymbol{\Omega}_k} = \mathbf{0}$ is solved exactly via **reverse-mode adjoint sweep** (which equals the discrete Kirchhoff moment balance!) using the right-trivialized differential of $\exp : \mathfrak{so}(3) \to SO(3)$:
$$\operatorname{dexp}_{\mathbf{v}} = \mathbf{I} - \frac{1-\cos\|\mathbf{v}\|}{\|\mathbf{v}\|^2}[\mathbf{v}]_\times + \frac{\|\mathbf{v}\|-\sin\|\mathbf{v}\|}{\|\mathbf{v}\|^3}[\mathbf{v}]_\times^2,$$
$$\frac{\partial\mathcal{E}}{\partial\boldsymbol{\Omega}_k} = h\Bigl[\mathbf{B}(\boldsymbol{\Omega}_k - \boldsymbol{\Omega}_{0,k}) - \operatorname{dexp}_{h\boldsymbol{\Omega}_k}^\top R_{k+1}^\top \mathbf{m}_{k+1} - \tfrac{1}{2}\operatorname{dexp}_{\frac{h}{2}\boldsymbol{\Omega}_k}^\top R_{k+\frac{1}{2}}^\top (\mathbf{e}_k \times \mathbf{n}_{k+1})\Bigr].$$

**Properties guaranteed by construction:**
- **Zero extensibility drift:** $\|\mathbf{r}_{k+1} - \mathbf{r}_k\| \equiv h$ to machine precision ($\sim 10^{-16}\text{ m}$).
- **Zero energy blow-up at high $\Gamma$:** Continuation over $(\lambda_g, k_c)$ converges monotonically with L-BFGS-B instead of Picard oscillation.
- **Unilateral head-SDF contact:** Adding midpoint penalty terms eliminates both node and chord penetration (**`0.000 mm` penetration**) without the post-hoc pushout kinks that caused `167.99°–179.07°` bends in `build_grooms_v2.py`!
- **Direct Loft runtime bridge:** Because `cosserat.loft` already exposes `cosserat_step_frame` and `cosserat_edge` using the exact same quaternion midpoint rule, offline rest-state solutions feed straight into dynamic wind/head-turn simulation in `cosserat_relax` with zero frame conversion!

---

## 3. Hierarchical Clumping via Attractor Potential Fields & Flyaway Statistics

Realistic hairstyles are not 100,000 independent threads — they are organized by **capillary bridges, static charge, and sebum** into a **3-tier hierarchy**:

1. **Tier 1 — Guide Locks ($M_1 \approx 120\text{–}220$ strands):** Full Kirchhoff–Cosserat equilibrium solve with head-SDF unilateral collision. Selected by farthest-point sampling (respecting the parting-line discontinuity so locks never cross $\Gamma_{\text{part}}$!).
2. **Tier 2 — Sub-Clumps ($M_2 \approx 4\text{–}8$ per guide lock):** Slight Darboux perturbation $\delta\boldsymbol{\Omega}_0 \sim \mathcal{N}(\mathbf{0}, \Sigma_{\text{sub}})$ plus coherent twist phase $\psi_m(s) = \psi_m(0) + \tau_{\text{lock}} s$ around the parent lock's moving material frame $(\mathbf{d}_1, \mathbf{d}_3)$.
3. **Tier 3 — Individual Strands ($N \approx 80,000\text{–}120,000$):** Drawn toward their parent sub-clump centerline $\mathbf{r}_c(s)$ by a **screened electrostatic / capillary attractor potential**:
   $$U_{\text{clump}}(\mathbf{r}; s) = -\frac{\gamma_c\,c(s)}{\sqrt{\|\mathbf{r} - \mathbf{r}_c(s)\|^2 + \epsilon_c^2}}, \qquad c(s) = c_0 + (c_1 - c_0)\,\operatorname{smoothstep}(0, 1, s/L)^p,$$
   with $c_0 \approx 0.15$ (airy root emergence), $c_1 \approx 0.85$ (tapered cohesive lock tips), and softening radius $\epsilon_c \approx 1.2\text{ mm}$ preventing interpenetration collapse into a zero-width rope.

### 3.1 Log-Normal Strand Radius Distribution (Fixing Constant `4%` Width)

Sample each strand's base root diameter independently from a biological log-normal distribution (matching human scalp morphometry):
$$w_{\text{root}} \sim \operatorname{LogNormal}\!\bigl(\mu = \ln 0.070\text{ mm},\;\sigma = 0.22\bigr),$$
giving median `0.070 mm`, mean `0.0717 mm`, CV `22.3%`, and natural `5%–95%` span `0.049–0.101 mm` (vs. `build_grooms_v2.py`'s `0.205 mm ± 4.6%`). Apply physiological root-to-tip taper:
$$w(s) = w_{\text{root}}\bigl[1 - (1 - \eta_{\text{tip}})\,(s/L)^{1.45}\bigr], \qquad \eta_{\text{tip}} \in [0.22, 0.35].$$
For elliptical rods, the visible ribbon width uses semi-axis $a$ and thickness $b$ (with mean diameter $2\sqrt{ab} = w_{\text{root}}$), giving authentic ribbon glint modulation along helical curls!

### 3.2 Soft 2 mm Root-Emergence Ramp (Fixing Harsh Beard/Brow Edges)

To eliminate the harsh "glued-on mask" hairline, beard cheek-line, and eyebrow border flagged in [17_HANDOFF.md](file:///Users/nicholasbardy/git/skyrim_max/frontier/17_HANDOFF.md):
1. **Density-zone vellus fringe:** Multiply follicle spawn probability by a continuous zone SDF ramp over a `4–8 mm` transition band; in the outer band, smoothly reduce both strand length ($L \propto p_{\text{zone}}^{0.7}$) and diameter ($w_{\text{root}} \propto 0.55 + 0.45\,p_{\text{zone}}$) so boundary hairs fade into shorter, finer vellus/transitional hairs!
2. **2 mm follicle-emergence alpha & roughness ramp** (shader-side at evaluation arc length $s$):
   $$\alpha_{\text{root}}(s) = \operatorname{smoothstep}(0.0\text{ mm},\,2.0\text{ mm},\,s), \qquad r_{\text{root}}(s) = \operatorname{mix}\bigl(r_{\text{skin}}(\mathbf{x}_0),\,r_{\text{hair}},\;\operatorname{smoothstep}(0.0\text{ mm},\,2.5\text{ mm},\,s)\bigr),$$
   optionally paired with a subtle ambient root-occlusion term $\text{AO}_{\text{root}}(s) = \operatorname{mix}(0.55, 1.0, \operatorname{smoothstep}(0, 4\text{ mm}, s))$. This eliminates jagged sub-pixel roots at the skin interface across close-ups.

### 3.3 Stochastic Flyaway Statistics (3–8% Silhouette Softening)

Real hair silhouettes never form a helmet edge. Tag a Bernoulli fraction $p_{\text{fly}} \in [0.03, 0.08]$ (typically `5–6%` scalp, `4–6%` beard, `6–7%` brows) as **flyaways**:
- Attenuate their clump attractor weight: $c_{\text{fly}}(s) = \xi\,c(s)$ with $\xi \sim \mathcal{U}(0.15, 0.45)$.
- Perturb their intrinsic curvature by $\delta\boldsymbol{\Omega}_0 \sim \mathcal{N}(\mathbf{0}, \sigma_{\text{fly}}^2 \mathbf{I})$ (with higher $\sigma_{\text{fly}}$ on humid/frizzy presets) and allow slightly shorter/broken lengths ($L_{\text{fly}} \sim \mathcal{U}(0.45, 1.05)\,L$).
- Flyaways catch grazing rim light cleanly and dissolve the "synthetic CG helmet" contour instantly.

---

## 4. Exact Eyelash & Eyebrow Construction (`0.000%` Buried Roots By Construction)

### 4.1 Why `build_grooms_v2.py` Buried `96.818%` of Eyelashes

In [build_grooms_v2.py](file:///Users/nicholasbardy/git/loft/out/aaa_hero_unified/build_grooms_v2.py), eyelash placement fails in **three** compounding ways:
1. It samples random triangles from `find_eyelid_rim_tris` (which straddle the *interior* palpebral mucosa crease where `skin_exterior` flips to `!skin_exterior`).
2. It discards the local lid-margin normal and forces `fwd = unit([sign_x*(0.22 + 0.30*lat_n), ±0.17, 1.0]) + 0.28*out_dir`, pointing *backward/sideways into* the lid surface (`-43.33°` median emergence!).
3. It never runs collision checks on lashes (`non_lash = grp != 5` skips them in `verify_groom`).

### 4.2 Anterior Tarsal Border Frame Placement (Exact `0%` Buried Theorem)

Parameterize the upper (and analogously lower) **anterior tarsal border curve** $\mathbf{p}_{\text{tarsal}}(u; \alpha_{\text{blink}})$ for $u \in [0, 1]$ from medial canthus ($u = 0$) to lateral canthus ($u = 1$), wrapped over the eyeball sphere of radius $R_{\text{eye}} = 12.0\text{ mm}$ plus eyelid thickness $T_{\text{lid}} = 2.2\text{ mm}$ ($R_{\text{lid}} = R_{\text{eye}} + T_{\text{lid}}$).

At every lash parameter $u$, construct the **exact orthonormal eyelid-margin frame** $(\mathbf{t}_{\text{lid}}, \mathbf{n}_{\text{lid}}, \mathbf{b}_{\text{lid}})$:
- $\mathbf{n}_{\text{lid}}(u)$: outward unit normal of the anterior tarsal border ($\nabla \phi_{\text{lid}}(\mathbf{p}_{\text{tarsal}})$).
- $\mathbf{t}_{\text{lid}}(u) = \frac{\partial_u \mathbf{p}_{\text{tarsal}}}{\|\partial_u \mathbf{p}_{\text{tarsal}}\|}$: unit tangent along the lid margin (medial $\to$ lateral).
- $\mathbf{b}_{\text{lid}}(u) = \mathbf{n}_{\text{lid}}(u) \times \mathbf{t}_{\text{lid}}(u)$: binormal pointing strictly upward away from the palpebral fissure (negated for lower lid).

Place every eyelash root with an explicit **`+0.35 mm` outward normal offset**:
$$\mathbf{r}_0(u) = \mathbf{p}_{\text{tarsal}}(u) + \delta_{\text{out}}\,\mathbf{n}_{\text{lid}}(u), \qquad \delta_{\text{out}} = +0.35\text{ mm}.$$

Construct the **progressive length & emergence-angle envelope** (upper lid):
$$L(u) = 6.5 + 4.7\,u^{0.85}\bigl(0.85 + 0.15\sin(\pi u)\bigr)\;\text{mm},$$
$$\mathbf{d}_{\text{emerg}}(u) = \operatorname{unit}\!\Bigl(\cos\theta_0(u)\,\mathbf{n}_{\text{lid}} + \sin\theta_0(u)\,\mathbf{b}_{\text{lid}} + (0.10 + 0.24\,u)\,\mathbf{t}_{\text{lid}}\Bigr),$$
where $\theta_0(u) = 18^\circ + 14^\circ\sin^{0.72}(\pi u)$ when the eye is open/squinting (smoothly interpolating to $-16^\circ + 8^\circ u$ at full blink so closed lashes sweep forward-downward instead of stabbing the cheek or eyeball!).

Sweep the lash along an **upward J-curl Kirchhoff arc** ($\Gamma \approx 0.009 \implies$ gravity-invariant!) with progressive curvature increasing distally (straighter root base, crisp upward tip curl):
$$\kappa_{\text{lash}}(s) = \frac{\Theta_{\text{curl}}(u)}{L(u)}\bigl(0.35 + 1.30\,s/L(u)\bigr), \qquad \Theta_{\text{curl}}(u) = 52^\circ + 26^\circ(0.4 + 0.6\,u),$$
rotating $\mathbf{d}(s)$ around $\mathbf{a}_{\text{curl}} = \mathbf{n}_{\text{lid}} \times \mathbf{b}_{\text{lid}}$ (so $\mathbf{a}_{\text{curl}} \times \mathbf{n}_{\text{lid}} = +\mathbf{b}_{\text{lid}}$ always curls cleanly away from the lid surface!).

**Convexity-clearance proof:** On any convex eyelid shell ($\phi_{\text{lid}}(\mathbf{p}) = \|\mathbf{p}\| - R_{\text{lid}}$):
1. $\phi_{\text{lid}}(\mathbf{r}_0) = \delta_{\text{out}} = +0.35\text{ mm} > 0$.
2. $\mathbf{d}_{\text{emerg}}\cdot\mathbf{n}_{\text{lid}} = \frac{\cos\theta_0}{\sqrt{1 + (0.10 + 0.24 u)^2}} > 0$ (strictly positive radial outward derivative at $s = 0$!).
3. Along the entire J-curl, the radial distance $\|\mathbf{r}(s)\|$ is strictly increasing because $\mathbf{d}(s)\cdot\mathbf{n}_{\text{lid}} > 0$ and the curve bends solely in the $(\mathbf{n}_{\text{lid}}, \mathbf{b}_{\text{lid}})$ outward half-plane tangent to the lid margin.
4. Therefore **$\phi_{\text{lid}}(\mathbf{r}(s)) \ge +0.35\text{ mm} > 0$ for ALL $s \in [0, L]$ and ALL blink/squint poses** — guaranteeing **`0.000%` buried roots and `0.000%` buried segments** by construction!

*(In runtime deformation, transport $(\mathbf{p}_{\text{tarsal}}, \mathbf{t}_{\text{lid}}, \mathbf{n}_{\text{lid}}, \mathbf{b}_{\text{lid}})$ using the rigged eyelid vertex triangle frame `basis(a,b,c)` from [curve.wgsl](file:///Users/nicholasbardy/git/loft/stdlib/groom/curve.wgsl) so blink/squint morphs preserve the exact `+0.35 mm` offset and `0.000%` burial!)*

### 4.3 Eyebrow Exact Supraorbital Arch & Flow

Replace the ruler-straight eyebrow rays (`bend_p50 = 0.30°`) with a short stiffness-dominated Cosserat rod ($\Gamma \approx 0.012$) driven by:
- Medial-to-lateral orientation rotation: $+62^\circ$ upward at medial head $\to$ $+22^\circ$ sweeping along arch $\to$ $-18^\circ$ downward at lateral tail, converging gently toward the central brow ridge spine.
- Rest curvature $\kappa_0 \approx 62\text{ m}^{-1}$ (gentle outward-and-downward hug following the supraorbital bone curvature).
- `6 CP` per brow hair (`5 segs`, `2.0 mm`/seg), `0.055–0.085 mm` log-normal root diameter with `2 mm` follicle alpha/roughness ramp at the brow perimeter.

---

## 5. Exact `f64` Numerical Verification (`verify_T06_cosserat_curl.py`)

Verification script: [verify_T06_cosserat_curl.py](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-26_frontier_theory_session/scripts/verify_T06_cosserat_curl.py) (uses Loft's exact material `+Y` quaternion geodesic midpoint kinematics, L-BFGS-B equilibrium solve with penalty continuation, head SDF unilateral contact on nodes + midpoints, Catmull-Rom adaptive CP error measurement, log-normal width sampling, and 5-pose eyelid blink verification).

**Solver sanity gates (all `f64`):**
- Adjoint-vs-central-FD gradient relative error: **`8.13 × 10⁻⁸`** (passes `< 10⁻⁷`).
- Max inextensibility drift $\|\|\mathbf{r}_{k+1}-\mathbf{r}_k\| - h\|_\infty$: **`5.10 × 10⁻¹⁵ – 1.21 × 10⁻¹⁴ mm`** (exact machine precision).
- Head-SDF penetration on all colliding rods (nodes + midpoints): **`0.00000 mm`**.

### 5.1 Cosserat Equilibrium Across Curl Spectrum & Facial Hair

| Strand Class | $L$ (mm) | Cross-section $(2a \times 2b,\;\mu\text{m})$ | $e = a/b$ | $L_g$ (mm) | $\Gamma$ | Straightness | $\kappa_0$ ($\text{m}^{-1}$) | $\kappa_{\text{root}}$ / $\kappa_{\text{tip}}$ ($\text{m}^{-1}$) | Min SDF (mm) | Pen. (mm) |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| **Type 1 Straight** | `140.0` | `70 × 70` | `1.00` | `43.58` | `33.15` | **`0.9014`** | `4.0` | `39.00` / `3.53` | `+0.486` | **`0.000`** |
| **Type 2B Wavy** | `140.0` | `78 × 62` | `1.26` | `40.19` | `42.26` | **`0.7136`** | `38.0` | `51.16` / `36.33` | `+0.497` | **`0.000`** |
| **Type 3B Curly** (draped) | `140.0` | `86 × 57` | `1.51` | `38.00` | `50.00` | **`0.6319`** | `115.0` | `116.26` / `113.73` | `+0.511` | **`0.000`** |
| **Type 3B Curly** (free hang) | `140.0` | `86 × 57` | `1.51` | `38.00` | `50.00` | **`0.6617`** | `115.0` | **`104.44` / `114.12`** | — | — |
| **Type 4A Coily** | `140.0` | `92 × 50` | `1.84` | `34.82` | `64.97` | **`0.5538`** | `210.0` | `210.05` / `209.35` | `+0.526` | **`0.000`** |
| **Beard (Jawline)** | `25.0` | `110 × 80` | `1.38` | `47.64` | `0.145` | **`0.9134`** | `59.2` | `62.77` / `59.19` | `+0.120` | **`0.000`** |
| **Eyebrow** | `10.0` | `84 × 64` | `1.31` | `41.05` | `0.014` | **`0.9826`** | `64.6` | `64.99` / `64.57` | `+0.128` | **`0.000`** |

**Physical interpretation of the measured ratios:**
- **Type 3B Free Hang** cleanly isolates Bertails gravity-unwinding: `tip / root curl ratio = 1.093×` (`104.44` unwound at root vs. `114.12 m⁻¹` recovered near rest `115.0 m⁻¹` at the free tip).
- **Type 1 & 2B draped over cranium** show `κ_root > κ_tip` because the root segment bends smoothly over the convex temple shoulder (`+0.49 mm` SDF clearance) before straightening downward under gravity — zero kink spikes!
- **Type 4A Coily** (`e = 1.84`, `κ_0 = 210 m⁻¹`) achieves `straightness = 0.5538` with elastic bending dominating gravity (`tip / root = 0.997`).
- **Beard & Eyebrow** operate in the stiffness-dominated regime ($\Gamma = 0.145$ and $0.014 \ll 1$), holding continuous physical arches (`beard straightness = 0.9134` vs. ruler `0.97` in `Groom_human_v2.bin`; eyebrow continuous `65 m⁻¹` curve vs. `bend_p50 = 0.30°` ray).

### 5.2 Log-Normal Strand Width Distribution ($N = 100,000$)

| Statistic | `Groom_human_v2.bin` | $\operatorname{LogNormal}(\ln 0.070, 0.22^2)$ |
|---|---:|---:|
| Median diameter | `0.2049 mm` | **`0.0701 mm`** |
| Mean ± std | `0.2049 ± 0.0094 mm` | **`0.0718 ± 0.0159 mm`** |
| CV | `~4.6%` | **`22.2%`** |
| `p05 – p95` (`p01 – p99`) | `~0.190 – 0.220 mm` | **`0.0488 – 0.1006 mm`** (`0.0419 – 0.1168 mm`) |

### 5.3 Adaptive Control-Point Compression Error (Uniform Catmull-Rom, mm)

| Strand Class | `4 CP` max / rms | `6 CP` max / rms | `8 CP` max / rms | `12 CP` max / rms | `16 CP` max / rms | `24 CP` max / rms | `32 CP` max / rms |
|---|---:|---:|---:|---:|---:|---:|---:|
| **Type 1 Straight** (`140 mm`) | — | — | `1.706 / 0.559` | `0.756 / 0.355` | **`0.402 / 0.071`** | `0.579 / 0.308`* | `0.604 / 0.319`* |
| **Type 2B Wavy** (`140 mm`) | — | — | `1.813 / 0.705` | `0.677 / 0.362` | **`0.325 / 0.075`** | `0.576 / 0.307`* | `0.606 / 0.319`* |
| **Type 3B Curly** (`140 mm`) | — | — | `5.152 / 3.243` | `2.076 / 1.004` | `0.970 / 0.363` | **`0.555 / 0.317`** | `0.616 / 0.320`* |
| **Type 4A Coily** (`140 mm`) | — | — | `6.449 / 4.404` | `3.750 / 2.463` | `1.991 / 1.118` | `0.718 / 0.424` | **`0.644 / 0.334`** |
| **Beard** (`25 mm`) | `0.315 / 0.170` | **`0.216 / 0.135`** | `0.243 / 0.141`* | — | `0.220 / 0.134`* | — | — |
| **Eyebrow** (`10 mm`) | **`0.110 / 0.080`** | `0.125 / 0.072` | `0.132 / 0.072`* | — | `0.158 / 0.084`* | — | — |
| **Eyelash** (`9 mm` median) | `0.132 / 0.081` | **`0.122 / 0.077`** | `0.125 / 0.068`* | — | `0.153 / 0.081`* | — | — |

> *\*Measurement note (integer-index aliasing):* `verify_T06_cosserat_curl.py` subsamples the fine rod via `idx = round(linspace(0, N, K))` and evaluates a *uniform-parameter* Catmull-Rom spline. When `(K - 1)` divides `N = 120` exactly (`K = 16`, stride `8.0`), aliasing error is `0.000 mm` — which is why `16 CP` beats non-dividing `24/32 CP` on smooth Type 1/2B strands (where `±0.5` seg rounding induces `~0.58 mm` tangential phase shift; similarly `~0.13 mm` on brow/lash). A production baker avoids this by using **arc-length/centripetal parameterization** or **chord-length resampling**. The geometric conclusion is unambiguous: **`16 CP` nails Type 1–2B (`0.07 mm` RMS)**, **Type 3B–4A coils require `24–32 CP` (or direct GPU `cosserat_step_frame` rollout)**, and **beard/brow/lash achieve `0.07–0.14 mm` RMS with just `4–6 CP`**.

### 5.4 Upper Eyelash Blink-Envelope Proof (`150` Lashes per Pose, `6 CP`)

| Pose | Lid Elev. | Buried Roots | Buried `seg0` mid | Buried `seg0` >50% | Buried Any Pt | Neg. Emergence | Min Emergence | Min Lid SDF |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| *Baseline (`Groom_human_v2`)* | neutral | — | **`96.818%`** | **`96.818%`** | `54.409%` pts | **`97.727%`** | **`-43.33°`** med | **`-0.330 mm`** med |
| **`wide_open`** | `+42°` | **`0.000%`** | **`0.000%`** | **`0.000%`** | **`0.000%`** | **`0.000%`** | **`+52.55°`** | **`+0.3500 mm`** |
| **`neutral`** | `+32°` | **`0.000%`** | **`0.000%`** | **`0.000%`** | **`0.000%`** | **`0.000%`** | **`+52.55°`** | **`+0.3500 mm`** |
| **`half_blink`** | `+14°` | **`0.000%`** | **`0.000%`** | **`0.000%`** | **`0.000%`** | **`0.000%`** | **`+52.55°`** | **`+0.3500 mm`** |
| **`squint`** | `+6°` | **`0.000%`** | **`0.000%`** | **`0.000%`** | **`0.000%`** | **`0.000%`** | **`+52.55°`** | **`+0.3500 mm`** |
| **`full_blink`** | `-10°` | **`0.000%`** | **`0.000%`** | **`0.000%`** | **`0.000%`** | **`0.000%`** | **`+70.78°`** | **`+0.3500 mm`** |

---

## 6. Compact Implementation Architecture for Loft (Zero Rust Changes!)

| Module Path (New / Existing) | Role | Runtime Cost |
|---|---|---|
| `stdlib/motion/cosserat.loft` *(existing)* | Exact `cosserat_step_frame`, `cosserat_edge`, `cosserat_relax` (material `+Y` tangent, Darboux `x/z` bends, `y` twist) | Already in stdlib |
| `stdlib/groom/curve.wgsl` *(existing)* | Triangle frame `basis(a,b,c)`, optical-depth `layer`/`over` | Already in stdlib |
| `stdlib/groom/fields.loft` *(proposed)* | 10-parameter scalp program: whorls ($\operatorname{ind}=\pm 1$), parting line SDF + $\tanh$ flip, RBF blend, follicle elevation | Build-time only |
| `stdlib/groom/cosserat_groom.py` *(offline baker)* | Variational Cosserat equilibrium solver (120–220 guide locks) + 3-tier electrostatic clumping + log-normal widths + flyaways | Offline / ~2 s per groom |
| `stdlib/groom/adaptive_pack.loft` *(proposed)* | Mixed-CP strand buffer: `16 CP` scalp (`24–32 CP` Type 4 coils or GPU super-helix eval), **`4–6 CP` beard/mustache/brow/lash** | **2.5×–4× VRAM savings** on facial hair |
| `stdlib/groom/eyelash_margin.loft` *(proposed)* | Anterior tarsal frame + `+0.35 mm` offset + J-curl across blink/squint morphs | `0.000%` buried by construction |

### Recommended Adaptive Control-Point Budget (Replacing Uniform `16 CP`)

Instead of wasting 15 segments on a `5.4 mm` mustache while starving a `196 mm` braid, pack strands by group with explicit `(cp_offset, cp_count)`:
- **Long scalp / Type 1–2B:** `16 CP` (15 segments)
- **Curly / Coily scalp (Type 3B–4A):** `24–32 CP` (or store 4–8 *Cosserat Darboux knots* and roll out `cosserat_step_frame` on GPU!)
- **Beard (`15–30 mm`):** `6 CP` (5 segments)
- **Mustache (`5–8 mm`), Eyebrows (`9–12 mm`), Eyelashes (`6–11 mm`):** `4–6 CP` (3–5 segments)

### References (Clean-Room Papers Only — Zero Restricted Datasets/Code)

1. Bertails, F., Audoly, B., Cani, M.-P., Querleux, B., Leroy, F., & Lévêque, J.-L. (2006). *Super-Helices for Predicting the Dynamics of Natural Hair.* ACM TOG (SIGGRAPH).
2. Bergou, M., Wardetzky, M., Robinson, S., Audoly, B., & Grinspun, E. (2008). *Discrete Elastic Rods.* ACM TOG (SIGGRAPH).
3. Crane, K., Desbrun, M., & Schröder, P. (2010). *Trivial Connections on Discrete Surfaces.* Computer Graphics Forum (SGP) — parallel-transported tangent fields & Poincaré–Hopf singularities.
4. Chiang, M. J.-Y., Bitterli, B., Tappan, C., & Burley, B. (2016). *A Practical and Controllable Hair and Fur Model for Production Path Tracing.* EGSR.
5. Zinke, A., Yuksel, C., Weber, A., & Keyser, J. (2008). *Dual Scattering Approximation for Fast Multiple Scattering in Hair.* ACM TOG (SIGGRAPH).
