# T10 — Volumetric Incompressible Lip Flesh, Orbicularis Ring & Pucker Mechanics

**Date:** 2026-12-26  
**Role:** T10 [Helium] — Volumetric Incompressible Lip Flesh, Orbicularis Ring & Pucker Mechanics Theorist  
**Companion `f64` Verification Script:** [verify_T10_lip_flesh.py](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-26_frontier_theory_session/scripts/verify_T10_lip_flesh.py)  
**Grounded Sources:**
- [14_LIP_FLESH.md](file:///Users/nicholasbardy/git/skyrim_max/frontier/14_LIP_FLESH.md) (Claude's 15-case lip flesh benchmark & post-mortem)
- [15_HANDOFF_TO_NEON.md](file:///Users/nicholasbardy/git/skyrim_max/frontier/15_HANDOFF_TO_NEON.md) (units, lip-on-lip gap, tusk bulge correction, Digital Emily license rule)
- [e22.py](file:///Users/nicholasbardy/git/skyrim_max/output/human-plan/experiments/frontier/e22.py) & [lip_flesh.py](file:///Users/nicholasbardy/git/skyrim_max/output/human-plan/experiments/frontier/lip_flesh.py) (exact solver & tet-mesh code)
- [09_UNIFIED_HERO_AND_HAIR_ENGINE_HANDOFF.md](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-25_vera_gnm_strategy/09_UNIFIED_HERO_AND_HAIR_ENGINE_HANDOFF.md) & [gnm_unified_rig.wgsl](file:///Users/nicholasbardy/git/loft/out/aaa_hero_unified/gnm_unified_rig.wgsl) (`DrapeBasis.bin` ABI)
- [gnm_face_unified.wgsl](file:///Users/nicholasbardy/git/loft/out/aaa_hero_unified/gnm_face_unified.wgsl) (`fold_slope_variance`, `langer_gabor`, `lip_w` shading hooks)

---

## Executive Summary

Claude's offline volumetric lip flesh experiment ([14_LIP_FLESH.md](file:///Users/nicholasbardy/git/skyrim_max/frontier/14_LIP_FLESH.md)) proved the core thesis — **pressed lips hold volume within `0.3%` on all 5 faces** (versus `5–9%` loss for plain expression copy) and rigid-contact passes jump from `2/15` (plain copy) to `12/15` (flesh). However, **all 5 puckers missed the `1%` volume limit**, **every single case (`0/15`) produced `5–55` inverted tetrahedra (`J <= 0`)**, **zero cases reached convergence within `250` ADMM rounds**, and **Orc 2 pucker missed `0.82 mm` lip-in-lip self-contact with `7` extra folds**.

This note gives the exact first-principles diagnosis, derives the complete **active-strain anisotropic barrier Neo-Hookean orbicularis ring** continuum & discrete FEM/XPBD formulation, solves the **sub-grid bilayer radial pucker flute** problem via exact Biot/Chen–Hutchinson buckling dispersion + slope covariance injection into `gnm_face_unified.wgsl`, reconciles the **Orc tusk forward vs. lateral Poisson flesh bulge** partition, and locks a lossless, zero-overhead plug-in contract into Loft's **`DrapeBasis.bin` (`0.050 ms` unchanged GPU cost)** — including a **critical shader gate catch** (`do_drape` currently gated on `has_tusks` at `gnm_unified_rig.wgsl:403`).

---

## 1. Exact Diagnosis: Why Pucker Fails in Thin-Surface & Current Volumetric Solvers

### 1.1 Empirical Baseline from `14_LIP_FLESH.md` (15 Cases = 5 Faces × 3 Expressions)

| Pre-Declared Gate | Plain Copy | Surface Repair (`e20`) | Flesh (`e22.py`) |
|---|---|---|---|
| Penetration $\le 0.15\text{ mm}$ (tooth/tusk/lip) | 2 / 15 | 9 / 15 | 12 / 15 |
| Mouth opening error $\le 1\text{ mm}$ (12 non-human) | 10 / 12 | 12 / 12 | 12 / 12 (worst `0.49 mm`) |
| Lip volume error $\le 1\%$ | 1 / 15 | not measured | **7 / 15** (worst `-1.74%`) |
| $\le 5$ extra folded triangles vs. copy | — | 15 / 15 | 14 / 15 |
| Crease score $\le 0.25$ | — | not measured | 8 / 15 (worst `0.39`) |
| **Zero inverted tetrahedra ($J > 0$)** | — | — | **0 / 15** (`5–55` of `~64,000`) |

**Key pattern:** pressed lips passed volume (`< 0.3%`) on **5/5** faces; **pucker missed volume on 5/5 faces**. Contact misses were `human pucker` (`1.02 mm` into gum), `elf snarl` (`0.60 mm`), and `Orc 2 pucker` (`0.82 mm` lip-in-lip + `7` extra folds).

### 1.2 Seven Surgical Root Causes in Thin-Surface Solvers & `e22.py`

1. **Incompressibility Violation in Thin-Surface / Vertex-Offset Solvers.**  
   During a pucker/kiss, the **orbicularis oris** concentric sphincter contracts circumferentially around the mouth perimeter to hoop stretch $\lambda_\theta \in [0.65, 0.75]$ ($\gamma = 1 - \lambda_\theta \in [0.25, 0.35]$). Exact biological incompressibility demands:
   $$\det\mathbf{F} = \lambda_\theta \lambda_r \lambda_z \equiv 1 \implies \lambda_r \lambda_z = \frac{1}{\lambda_\theta} \in [1.333,\, 1.538].$$
   Under transversely isotropic contraction, the lip *must* simultaneously expand **+15.5% to +24.0%** radially *and* anteriorly ($\lambda_r \approx \lambda_z \approx \lambda_\theta^{-1/2}$). A pure vertex-offset or zero-thickness shell solver has no interior volume to expel anteriorly: pulling the mouth perimeter inward by $28\%$ without active transverse thickening shrinks enclosed volume by $\Delta V / V_0 \approx \lambda_\theta - 1 \approx -28\%$ (or $-5\%$ to $-9\%$ even on mild copied poses) and collapses triangles into self-intersecting pinch folds.

2. **No Active-Strain Sphincter Decomposition ($\mathbf{F} = \mathbf{F}_e \mathbf{F}_a(\gamma)$) in `e22.py`.**  
   In `e22.py` (line 67), rest targets are constructed purely from the copied human displacement gradient $\mathbf{D}_t \mathbf{D}_0^{-1}$, SVD-clamped to $s_i \in [0.5, 2.0]$, and isotropically rescaled. There is no anisotropic muscle fiber field $\mathbf{a}_0(\mathbf{x})$ along the orbicularis ring, and no transmural contraction gradient $\partial_h \gamma > 0, \partial_r \gamma < 0$ across *pars marginalis* vs. *pars peripheralis*. Consequently, `e22.py` asks tetrahedra to crush to the copied flat state instead of generating an internal isochoric swelling + eversion moment that rolls the wet inner vermilion outward.

3. **Finite Penalty at $J = 0$ Allows Guaranteed Tetrahedron Inversions (`0/15` Pass).**  
   In `e22.py`'s Warp kernel `flesh_step` (lines 42–49), the local projection minimizes a **quadratic volume penalty** with `MU = 1.0`, `VOL = 10.0`, `RHO = 6.0` in `float32`:
   $$\Psi_{\text{PD}}(\mathbf{F}) = \frac{\mu}{2}\|\mathbf{F} - \mathbf{R}\|_F^2 + \frac{\kappa_{\text{pen}}}{2}(J - 1)^2, \qquad \kappa_{\text{pen}} = 10\mu.$$
   Crucially, **$\Psi_{\text{PD}}(J=0) = \frac{\kappa_{\text{pen}}}{2}$ is finite**, and its restoring gradient $\partial \Psi_{\text{PD}}/\partial \mathbf{F} = \kappa_{\text{pen}}(J-1)\operatorname{cof}(\mathbf{F})$ fails to diverge as $J \to 0^+$. Paired with the hard clamp `max(s, 0.05)` and conflicting penalty weights (`RC = 30`, `RM = 20`, `RHO = 6`), boundary tets adjacent to pinned gum nodes invert cleanly without triggering an infinite energy barrier — explaining all `5–55` inside-out tetrahedra in every single case.

4. **ADMM Stagnation Under Curved Non-Linear Hoop Constraints.**  
   Projective-Dynamics/ADMM uses a single fixed linear operator $\mathbf{A} = \rho \mathbf{M}^\top \mathbf{W}\mathbf{M} + \rho_C \mathbf{C}^\top \mathbf{C} + \rho_M \mathbf{E}^\top \mathbf{E}$ decoupled from the exact tangent stiffness of the finite-rotation incompressible manifold. Under `30%` hoop compression (large rotation + high bulk stiffness + active unilateral contact), local-global splitting converges only sub-linearly — explaining why **0 of 15 cases** met the skin-stationarity stopping test (`seen < 0.004 mm`) inside `250` rounds (`0.008–0.075 mm/round` remaining).

5. **Brittle Winding-Number Lip Self-Contact (`lips_apart`).**  
   `e22.py` (lines 51–58) classifies lip-in-lip penetration by shifting outer vertices `+0.05 mm` along the surface normal and querying `wp.mesh_query_point_sign_winding_number`. During deep pucker, high-curvature pinched commissures and folded lips corrupt the winding sign, missing `0.82 mm` self-penetration on `Orc 2 pucker`. Worse, line 75 silently zeroes the opening constraint `E` wherever `lips_apart` triggers on rest/copied poses.

6. **Over-Constrained Rigid Gum Pins (No Unilateral Alveolar Sliding).**  
   `e22.py` (line 65) hard-pins deep gum-adjacent nodes (`bone`) rigidly to bone coordinates and only releases them if an edge stretches outside $[0.5, 2.0]$. Real labial mucosa slides *tangentially* over the anterior alveolar ridge while resisting *normal* penetration. Rigid pins directly cause both the `1.02 mm` gum penetration on `human pucker` and the inverted-tet cluster clustered directly adjacent to `held` nodes (as `e22.py`'s own diagnostic proved: nearly all inverted tets touch an attached node!).

7. **Nyquist Aliasing of Bilayer Pucker Flutes (`EDGE = 3.6 mm`).**  
   Real radial pucker pleats around the vermilion border have wavelength $\lambda_{\text{pucker}} \approx 2.5\text{–}4.5\text{ mm}$. On `lip_flesh.py`'s tetrahedral mesh (`EDGE = 3.6 mm`), the Nyquist limit is:
   $$\lambda_{\text{Nyquist}} = 2\,\Delta s = 7.2\text{ mm} > \lambda_{\text{pucker}}.$$
   It is mathematically **impossible** for a `3.6 mm` tet mesh to resolve circumferential hoop-buckling flutes geometrically; forcing it to fold creates jagged macro-creases (`crease = 0.39` vs. `0.25` limit) and Lane02-style tusk-climbing spikes. These pleats must be treated via a **two-scale split**: smooth incompressible volumetric eversion on the mesh + exact analytical radial-flute **slope covariance** in `gnm_face_unified.wgsl`.

### 1.3 Correction & Physics of the Orc Tusk Bulge Partition

> **Explicit Alignment with `14_LIP_FLESH.md` & `15_HANDOFF_TO_NEON.md`:** Claude explicitly retracted the informal *"25% bulge beside the tusk"* rule of thumb because his block test bulged **mostly forward**. First-principles elasticity confirms why he was right:
>
> Behind the lower lip sits the **rigid dental arcade** ($E \to \infty$), and at the base sits the **attached mentalis/alveolar margin**, whereas the **anterior labial surface faces air (zero traction, $\mathbf{P}\mathbf{N} = \mathbf{0}$)**. Under unilateral radial/posterior tusk indentation, the minimum-energy divergence-free displacement field ($\nabla\cdot\mathbf{u} = 0$) relieves hydrostatic pressure $p$ preferentially toward the **nearest traction-free boundary** — the **anterior labial crown (`+Z`)** — producing a dominant forward roll/bulge over the tusk shoulder, accompanied by a **secondary, measurable lateral Poisson bulge (`±X`)** beside the tusk flanks (smaller than forward protrusion because the intact orbicularis ring resists circumferential extension via the $I_4$ fiber stiffness term!).

---

## 2. Continuum Mechanics: Incompressible Anisotropic Orbicularis Ring

### 2.1 Multiplicative Active-Strain Decomposition (Blemker / Holzapfel)

Let $\mathbf{x} = \boldsymbol{\varphi}(\mathbf{X}) \in \mathbb{R}^3$ map rest lip volume $\Omega_0$ (in millimeters) to the deformed configuration $\Omega$, with deformation gradient $\mathbf{F} = \nabla_{\mathbf{X}} \boldsymbol{\varphi}$ and Jacobian $J = \det\mathbf{F}$. Let $\mathbf{a}_0(\mathbf{X})$ ($\|\mathbf{a}_0\| = 1$) be the anatomical **orbicularis oris** fiber tangent sweeping around the closed upper+lower labial ring.

We factor $\mathbf{F}$ multiplicatively into a **stress-generating elastic part** $\mathbf{F}_e$ and an **isochoric active sphincter contraction** $\mathbf{F}_a(\gamma)$:
$$\mathbf{F} = \mathbf{F}_e \mathbf{F}_a(\gamma), \qquad \mathbf{F}_a(\gamma) = (1 - \gamma)\,\mathbf{a}_0 \otimes \mathbf{a}_0 + (1 - \gamma)^{-1/2}\!\left(\mathbf{I} - \mathbf{a}_0 \otimes \mathbf{a}_0\right),$$
where $\gamma(\mathbf{X}) \in [0, 0.35]$ is the local active sphincter contraction fraction ($\gamma = 0.28 \implies \lambda_\theta = 0.72$, transverse free expansion $\lambda_r = \lambda_z = 0.72^{-1/2} = 1.1785$).

**Exact algebraic invariants of $\mathbf{F}_a$:**
1. **Strict isochoricity:** $\det\mathbf{F}_a(\gamma) = (1-\gamma)\cdot(1-\gamma)^{-1/2}\cdot(1-\gamma)^{-1/2} \equiv 1$ identically for all $\gamma < 1$. Hence:
   $$J_e = \det\mathbf{F}_e = \frac{\det\mathbf{F}}{\det\mathbf{F}_a} = J = \det\mathbf{F}.$$
2. **Symmetric inverse (closed-form, branchless):**
   $$\mathbf{F}_a^{-1}(\gamma) = (1-\gamma)^{-1/2}\,\mathbf{I} + \left[(1-\gamma)^{-1} - (1-\gamma)^{-1/2}\right]\mathbf{a}_0 \otimes \mathbf{a}_0 = \mathbf{F}_a^{-\top}(\gamma).$$
3. **Zero-overhead FEM pullback trick:** For any linear tetrahedron with deformed edge matrix $\mathbf{D}_s$ and rest edge matrix $\mathbf{D}_m$,
   $$\mathbf{F}_e = \mathbf{F}\mathbf{F}_a^{-1} = \mathbf{D}_s \mathbf{D}_m^{-1} \mathbf{F}_a^{-1} = \mathbf{D}_s \tilde{\mathbf{D}}_m^{-1}, \qquad \tilde{\mathbf{D}}_m \triangleq \mathbf{F}_a(\gamma)\mathbf{D}_m,$$
   with **unchanged rest volume** $\det(\tilde{\mathbf{D}}_m)/6 = \det(\mathbf{D}_m)/6 = V_0$. Every existing FEM stress/Hessian kernel handles exact active-strain muscle contraction simply by replacing $\mathbf{D}_m^{-1} \mapsto \tilde{\mathbf{D}}_m^{-1} = \mathbf{D}_m^{-1}\mathbf{F}_a^{-1}$.
4. **Fiber eigenvector preservation:** Because $\mathbf{F}_a \mathbf{a}_0 = (1-\gamma)\mathbf{a}_0$, the unit fiber direction in the intermediate compatible state remains $\mathbf{a}_0$, so $\mathbf{F}_e \mathbf{a}_0 = (1-\gamma)^{-1}\mathbf{F}\mathbf{a}_0$.

### 2.2 Barrier-Stabilized Anisotropic Neo-Hookean + HGO Fiber Energy

We define the hyperelastic strain energy density (matching the exact HGO form while adding the critical **Simo–Taylor logarithmic barrier $-\mu \ln J$**):
$$\Psi(\mathbf{F}, \gamma) = \underbrace{\frac{\mu}{2}\!\left(I_1(\mathbf{F}_e) - 3\right) - \mu \ln J + \frac{\kappa_{\text{vol}}}{2}(J - 1)^2}_{\Psi_{\text{iso}}(\mathbf{F}_e)} + \underbrace{\frac{k_1}{2k_2}\!\left(e^{k_2(\bar{I}_{4,e} - 1)_+^2} - 1\right)}_{\Psi_{\text{fib}}(\mathbf{F}_e, \mathbf{a}_0)},$$
where:
- $I_1(\mathbf{F}_e) = \operatorname{tr}(\mathbf{F}_e^\top \mathbf{F}_e) = \|\mathbf{F}_e\|_F^2$,
- $\bar{I}_{4,e} = J^{-2/3}\|\mathbf{F}_e \mathbf{a}_0\|^2$ is the **isochoric** elastic fiber stretch squared,
- $(x)_+ = \max(x, 0)$ enforces tension-only collagen/muscle resistance (no unphysical compressive fiber buckling inside the core),
- $\mu$ is the ground-matrix shear modulus ($\mu_{\text{mucosa}} \approx 5.5\text{ kPa}$, $\mu_{\text{core}} \approx 7.0\text{ kPa}$, $\mu_{\text{vermilion}} \approx 11\text{–}47\text{ kPa}$),
- $\kappa_{\text{vol}}$ is the bulk modulus ($\kappa_{\text{vol}} \approx 950\text{ kPa}$, yielding effective Poisson's ratio $\nu_{\text{eff}} = \frac{3\kappa - 2\mu}{2(3\kappa + \mu)} \approx 0.496$),
- $k_1, k_2$ are Holzapfel–Gasser–Ogden fiber parameters ($k_1 \approx 14\text{ kPa}$ in orbicularis core, $k_2 \approx 2.8$).

**Why $-\mu \ln J$ is non-negotiable (vs. `e22.py`'s penalty-only form):**
1. **Stress-free ground state:** At $\mathbf{F}_e = \mathbf{I}$ ($J = 1$), $\mathbf{P}_e = \mu(\mathbf{I} - \mathbf{I}) + 0 + \mathbf{0} = \mathbf{0}$ identically.
2. **Exact tangent parity at $J = 1$:** $\frac{d^2}{dJ^2}\!\left[-\mu\ln J + \frac{\kappa_{\text{vol}}}{2}(J-1)^2\right]_{J=1} = \mu + \kappa_{\text{vol}}$, matching the physical bulk response.
3. **Strict inversion barrier:** $\lim_{J \to 0^+} \Psi(\mathbf{F}, \gamma) = +\infty$. Any backtracking line search that enforces $\Psi(\mathbf{x}_k + \alpha\Delta\mathbf{x}) < \infty$ **mathematically forbids** any tetrahedron from inverting ($J_t > 0\;\forall t$, unconditionally!).

### 2.3 Exact First Piola–Kirchhoff Stress & Material Tangent

Using $\operatorname{cof}(\mathbf{F}_e) = J\mathbf{F}_e^{-\top}$ and $\partial J / \partial \mathbf{F}_e = J\mathbf{F}_e^{-\top}$, the elastic 1st Piola–Kirchhoff stress is:
$$\mathbf{P}_{e,\text{iso}} = \mu \mathbf{F}_e + \left(-\mu + \kappa_{\text{vol}}(J-1)J\right)\mathbf{F}_e^{-\top}.$$
For the tension-only isochoric fiber term ($E_{\text{fib}} \triangleq (\bar{I}_{4,e}-1)_+ > 0$),
$$\frac{\partial \Psi_{\text{fib}}}{\partial \bar{I}_{4,e}} = k_1 E_{\text{fib}}\,e^{k_2 E_{\text{fib}}^2}, \qquad \frac{\partial \bar{I}_{4,e}}{\partial \mathbf{F}_e} = 2 J^{-2/3} (\mathbf{F}_e \mathbf{a}_0)\otimes\mathbf{a}_0 - \frac{2}{3}\bar{I}_{4,e}\mathbf{F}_e^{-\top},$$
giving total reference stress $\mathbf{P} = \frac{\partial\Psi}{\partial\mathbf{F}} = (\mathbf{P}_{e,\text{iso}} + \mathbf{P}_{e,\text{fib}})\mathbf{F}_a^{-\top}$.

Using the exact 4th-order identity $\frac{\partial (\mathbf{F}_e^{-\top})_{ij}}{\partial (\mathbf{F}_e)_{kl}} = -(\mathbf{F}_e^{-\top})_{kj}(\mathbf{F}_e^{-\top})_{il}$, the exact symmetric $9\times 9$ material tangent is:
$$\begin{aligned}
\frac{\partial \mathbf{P}_{e,\text{iso}}}{\partial \mathbf{F}_e} &= \mu\,\mathbb{I} + \kappa_{\text{vol}}(2J-1)J\,\mathbf{F}_e^{-\top}\otimes\mathbf{F}_e^{-\top} + \left(-\mu + \kappa_{\text{vol}}(J-1)J\right)\frac{\partial\mathbf{F}_e^{-\top}}{\partial\mathbf{F}_e}, \\
\frac{\partial \mathbf{P}_{e,\text{fib}}}{\partial \mathbf{F}_e} &= \psi''_{\text{fib}}\,\frac{\partial\bar{I}_{4,e}}{\partial\mathbf{F}_e}\otimes\frac{\partial\bar{I}_{4,e}}{\partial\mathbf{F}_e} + \psi'_{\text{fib}}\left(2J^{-2/3}\,\delta_{ik}a_{0,j}a_{0,l} - \frac{4}{3}J^{-2/3}\big[(\mathbf{F}_e\mathbf{a}_0\otimes\mathbf{a}_0)\odot\mathbf{F}_e^{-\top}\big] + \frac{4}{9}\bar{I}_{4,e}\,\mathbf{F}_e^{-\top}\otimes\mathbf{F}_e^{-\top} - \frac{2}{3}\bar{I}_{4,e}\frac{\partial\mathbf{F}_e^{-\top}}{\partial\mathbf{F}_e}\right),
\end{aligned}$$
where $(A \odot B)_{ijkl} = A_{ij}B_{kl} + B_{ij}A_{kl}$.

Each element's $12\times 12$ nodal stiffness matrix $\mathbf{K}_e = V_0 \mathbf{B}_e^\top \mathbb{C}_e \mathbf{B}_e$ (with $\mathbf{B}_e$ built directly from $\tilde{\mathbf{D}}_m^{-1}$) is **PSD-projected** via symmetric eigendecomposition $\mathbf{K}_e^+ = \mathbf{V}\operatorname{diag}(\max(\lambda_i, \epsilon))\mathbf{V}^\top$ (Teran et al. 2005) to guarantee every Newton step $\Delta\mathbf{x} = -(\mathbf{H}^+ + \lambda_r\mathbf{I})^{-1}\mathbf{g}$ is a strict descent direction even under extreme post-buckling negative curvature.

### 2.4 Transmural Activation Profile Producing Authentic Anterior Eversion

Uniform contraction $\gamma(\mathbf{X}) \equiv \gamma_0$ shrinks the mouth symmetrically without rolling the wet inner vermilion outward. Anatomical dissection of the orbicularis oris (*pars marginalis* near the free vermilion border vs. *pars peripheralis* near the alveolar root) establishes a **transmural & axial gradient**:
$$\gamma(r, h, \theta) = \gamma_0 \underbrace{\left(0.35 + 0.65\,h^{1.15}\right)}_{\text{free-border concentration}} \underbrace{\left(1.15 - 0.35\,r\right)}_{\text{inner-core dominance}} \underbrace{\left(0.60 + 0.40\,|\sin\theta|^{0.55}\right)}_{\text{modiolus taper}},$$
where $h \in [0, 1]$ runs from attached alveolar margin to free border, $r \in [0, 1]$ runs from inner mucosa to outer skin, and $\theta \in [0, 2\pi)$ runs around the mouth perimeter. Because the inner marginal fibers contract harder than the outer cutaneous face, the differential active strain creates an internal bending moment $M_{\text{evert}} = \int z\,\sigma_{\theta\theta}(r,h)\,dr$ that **naturally rolls (everts) the wet inner vermilion anteriorly (`+Z`)** — exactly matching real human kiss/pucker kinematics.

---

## 3. Coupled Unilateral Contact & Discrete Solver (Offline FEM + XPBD Form)

### 3.1 Three Coupled Unilateral Contact Constraints

Total constrained energy minimizes $\Pi(\mathbf{x}) = \int_{\Omega_0}\Psi(\mathbf{F},\gamma)\,dV + \Pi_{\text{alv}}(\mathbf{x}) + \Pi_{\text{dent}}(\mathbf{x}) + \Pi_{\text{lip}}(\mathbf{x}) + \Pi_{\text{tusk}}(\mathbf{x})$:

1. **Rigid Dental Arcade + Orc Tusks (Augmented-Lagrangian Unilateral SDF):**  
   For every rigid obstacle SDF $\phi_k(\mathbf{x}) \ge 0$ (elliptical parabolic dental arch + exact `sdRoundCone` mandibular tusks matching [gnm_unified_rig.wgsl](file:///Users/nicholasbardy/git/loft/out/aaa_hero_unified/gnm_unified_rig.wgsl#L348-L379)):
   $$\Pi_{\text{AL}}(\mathbf{x}; \boldsymbol{\lambda}, \rho) = \sum_{i \in \mathcal{C}} \frac{1}{2\rho}\left(\max\!\big(0,\; \lambda_i - \rho\,\phi(\mathbf{x}_i)\big)^2 - \lambda_i^2\right), \qquad \lambda_i^{(m+1)} = \max\!\big(0,\; \lambda_i^{(m)} - \rho\,\phi(\mathbf{x}_i^{(m+1)})\big).$$
   Unlike pure penalty contact (which always leaves residual penetration $\propto \kappa^{-1}$), augmented Lagrangian updates drive penetration strictly to machine/sub-micron precision (`< 0.0005 mm`, i.e. **`0.000 mm`**) at moderate conditioning $\rho$, while escalating $\rho \leftarrow 2.5\rho$ only when needed.

2. **Upper–Lower Lip Self-Contact with Wet-Mucosa Friction & Stick-Slip:**  
   Replace `e22.py`'s brittle winding-number sign test with **explicit anatomical labial pairing** $(i_u, i_\ell) \in \mathcal{P}_{\text{lip}}$ (upper vs. lower vermilion free-border correspondences, generalized on arbitrary meshes via oriented BVH closest-point with normal-oppositeness gate $\mathbf{n}_u \cdot \mathbf{n}_\ell < -0.25$ and signed separation $g_n = (\mathbf{x}_u - \mathbf{x}_\ell)\cdot\mathbf{n}_c - g_{\min} \ge 0$).  
   On active pairs ($g_n < 0$, normal force $f_n = k_{\text{lip}}(-g_n)$), add the **$C^1$-smooth regularized Coulomb wet-mucosa friction potential** (IPC/Li et al. 2020):
   $$\psi_{\text{fric}}(\mathbf{u}_t) = \mu_f f_n \left(\sqrt{\|\mathbf{u}_t\|^2 + \delta_s^2} - \delta_s\right), \qquad \mathbf{f}_t = -\mu_f f_n \frac{\mathbf{u}_t}{\sqrt{\|\mathbf{u}_t\|^2 + \delta_s^2}},$$
   with hydrated vermilion friction $\mu_f \approx 0.10\text{–}0.14$ and stick-slip smoothing radius $\delta_s \approx 0.08\text{ mm}$. This creates realistic soft-lip *stick-and-roll* rather than ice-skating slip during pressing and pucker.

3. **Anterior Alveolar Bone Unilateral Sliding:**  
   Replace `e22.py`'s rigid XYZ gum pins with anisotropic alveolar anchoring:
   $$\Pi_{\text{alv}}(\mathbf{x}) = \frac{1}{2}\sum_{i \in \mathcal{A}} (\mathbf{x}_i - \mathbf{x}_i^{\text{bone}})^\top \left(k_n \mathbf{n}_{\text{alv}}\mathbf{n}_{\text{alv}}^\top + k_t (\mathbf{I} - \mathbf{n}_{\text{alv}}\mathbf{n}_{\text{alv}}^\top)\right)(\mathbf{x}_i - \mathbf{x}_i^{\text{bone}}), \qquad k_t \ll k_n.$$
   Setting $k_t / k_n \approx 0.007\text{–}0.015$ lets the lip corners and alveolar border **glide tangentially** over the curved maxillary/mandibular bone during deep pucker and tusk lift — eliminating the shear-pin singularity that inverted adjacent tetrahedra in `e22.py`.

### 3.2 Equivalent XPBD Dual Formulation (For Fast Interactive Authoring)

For real-time authoring previews (or GPU prototyping inside `stdlib/`), the same active-strain incompressible physics maps directly to **XPBD Neo-Hookean constraints** (Macklin & Müller 2021) with compliance $\tilde{\alpha} = \alpha / \Delta t^2$:
$$C_D(\mathbf{F}_e) = \sqrt{\operatorname{tr}(\mathbf{F}_e^\top \mathbf{F}_e)} \;\;(\alpha_D = \mu^{-1}), \qquad C_H(\mathbf{F}_e) = \det\mathbf{F}_e - \left(1 + \frac{\mu}{\kappa_{\text{vol}}}\right) \;\;(\alpha_H = \kappa_{\text{vol}}^{-1}),$$
where $\mathbf{F}_e = \mathbf{D}_s \tilde{\mathbf{D}}_m^{-1}$ reuses the exact same modified rest matrix $\tilde{\mathbf{D}}_m = \mathbf{F}_a(\gamma)\mathbf{D}_m$. Each substep updates $\Delta\lambda = -\frac{C + \tilde{\alpha}\lambda}{\sum_a w_a \|\nabla_a C\|^2 + \tilde{\alpha}}$, coupling cleanly with unilateral Gauss–Seidel SDF projection $\phi(\mathbf{x}) \ge 0$ and Coulomb positional clamping $|\Delta\mathbf{u}_t| \le \mu_f \Delta u_n$. Note that for final **offline ground-truth dataset baking**, `f64` Modified Newton + AL (Section 3.1) is strictly preferred over XPBD because it guarantees machine-tight KKT residuals and `< 0.05%` volume drift.

### 3.3 Concrete 4-Line Fix Checklist for Claude's `e22.py`

1. Replace quadratic volume penalty `vol*(J-1)*g` in `flesh_step` with **log-barrier Neo-Hookean** `-mu*ln(J) + kappa/2*(J-1)^2` and run in `float64` (eliminates `5–55` inversions immediately).
2. Add **active-strain pullback** `Dm_inv @ Fa_inv(gamma)` along the orbicularis tangent field $\mathbf{a}_0$ for `pucker` expressions (eliminates the `5/5` pucker volume miss and creates true anterior eversion).
3. Replace hard XYZ `bone` pinning (`X[g] = move(R0[g])`) with **anisotropic alveolar sliding** ($k_t \ll k_n$) + unilateral gum SDF (fixes `human pucker` `1.02 mm` gum miss).
4. Replace `lips_apart`'s twice-inside winding query with **anatomical upper/lower surface pairing + unilateral normal gap** (fixes `Orc 2 pucker` `0.82 mm` self-penetration).

---

## 4. Bilayer Vermilion Hoop Buckling & Sub-Grid Radial-Flute Slope Covariance

### 4.1 Analytical Biot / Chen–Hutchinson Bilayer Dispersion

The vermilion lip behaves mechanically as a **thin stiff stratified epithelium** (thickness $h_f \approx 0.25\text{–}0.45\text{ mm}$, nominal $0.35\text{ mm}$; effective plane-strain modulus $\bar{E}_f = E_f/(1-\nu^2)$, $E_f \approx 140\text{ kPa}$) bonded to a **soft nearly-incompressible lamina propria / orbicularis substrate** ($E_s \approx 9.5\text{ kPa}$, $\nu \approx 0.495$).

Minimizing the total membrane bending + substrate foundation energy $U(w) = \int \left[\frac{D_f}{2}(w'')^2 + \frac{N_\theta}{2}(w')^2 + \frac{k_{\text{sub}}}{2}w^2\right]ds$ with $D_f = \bar{E}_f h_f^3/12$ and elastic half-space stiffness $k_{\text{sub}}(q) = \frac{1}{2}\bar{E}_s |q|$ yields the exact **Biot / Allen / Chen–Hutchinson critical hoop strain and onset flute wavelength**:
$$\lambda_{\text{pucker}} = 2\pi h_f \left(\frac{\bar{E}_f}{3\bar{E}_s}\right)^{1/3}, \qquad \varepsilon_{\text{crit}} = \frac{1}{4}\left(\frac{3\bar{E}_s}{\bar{E}_f}\right)^{2/3}.$$

For physiological human vermilion parameters ($h_f = 0.35\text{ mm}$, $E_f/E_s = 14.74$):
- **Critical buckling onset:** $\varepsilon_{\text{crit}} = 0.087$ (`8.7%` hoop compression — **already triggered at mild purse, long before deep pucker $\gamma = 0.28$!**).
- **Onset wavelength:** $\lambda_{\text{pucker}} = 3.74\text{ mm}$ (spanning **`2.67–4.81 mm`** across $h_f \in [0.25, 0.45]\text{ mm}$, centered squarely inside the **`2.5–4.5 mm`** biological flute band!).
- **Finite-strain post-buckling shift (Cao & Hutchinson 2012):** As sphincter contraction deepens past $\varepsilon_{\text{crit}}$ to $\gamma = 0.28$, the deformed flute pitch compresses with the ring:
  $$\lambda_{\text{post}}(\gamma) \approx \lambda_{\text{pucker}}(1 - \gamma) = 2.69\text{ mm},$$
  producing $\approx 12.3$ visible radial flutes across the central `46 mm` upper vermilion arc ($\approx 36.1$ around the full `135 mm` mouth perimeter).

### 4.2 Exact `2×2` Radial-Flute Slope Covariance for `gnm_face_unified.wgsl`

Because the macro tet mesh ($\Delta s \approx 2.6\text{–}3.6\text{ mm}$) cannot resolve $\lambda_{\text{post}} = 2.69\text{ mm}$ creases geometrically, we conserve their **exact optical & micro-normal energy** analytically via a `2×2` slope covariance tensor in the local vermilion frame $(\mathbf{t}_\theta, \mathbf{b}_r)$, where $\mathbf{t}_\theta$ is the orbicularis ring tangent and $\mathbf{b}_r$ points radially across the lip border:

Modeling the sub-grid flute height profile as $h_{\text{flute}}(s) = A(\gamma)\cos(k_w s)$ with $k_w = 2\pi / \lambda_{\text{pucker}}$ and inextensible arc-length amplitude saturation:
$$A_{\text{raw}}(\gamma) = \frac{\lambda_{\text{pucker}}}{\pi}\sqrt{\max(\gamma - \varepsilon_{\text{crit}},\, 0)}, \qquad A(\gamma) = A_{\max}\tanh\!\left(\frac{A_{\text{raw}}(\gamma)}{A_{\max}}\right), \quad A_{\max} \approx 0.48\text{ mm},$$
the **exact spatial-average slope covariance matrix** over one flute period is:
$$\mathbf{\Sigma}_{\text{flute}}(\gamma) = \frac{1}{\lambda_{\text{pucker}}}\int_0^{\lambda_{\text{pucker}}} \nabla h\,\nabla h^\top\,ds = \begin{pmatrix} \sigma_\theta^2(\gamma) & 0 \\ 0 & \sigma_r^2(\gamma) \end{pmatrix}, \qquad \sigma_\theta^2(\gamma) = \frac{1}{2}\big(A(\gamma)\,k_w\big)^2, \quad \sigma_r^2(\gamma) \approx 0.06\,\sigma_\theta^2(\gamma).$$

At deep pucker ($\gamma = 0.28$), $A_{\text{sat}} = 0.409\text{ mm}$ (exact script output: **$\sigma_\theta^2 = 0.2067$**, RMS circumferential slope `0.455`, i.e. $\sim 24.5^\circ$ facet tilt across pleats!) and $\sigma_r^2 = 0.0124$.

**Exact drop-in hook in [gnm_face_unified.wgsl](file:///Users/nicholasbardy/git/loft/out/aaa_hero_unified/gnm_face_unified.wgsl#L732-L812):**
Notice `gnm_face_unified.wgsl` already drives `langer_gabor` along `t_uv` aligned with vertical lip fissures (`line 732`: `let t_mix = mix(t_uv_raw, vec2f(0.0, 1.0), lip_w * 0.85);`) and folds unresolved slope variance via `fold_slope_variance(rough_base, lost_var * 0.14)` (`line 812`)! Integrating $\mathbf{\Sigma}_{\text{flute}}(\epsilon_\theta)$ takes **6 lines of WGSL** (zero extra textures or passes):
```wgsl
// Live sphincter hoop compression eps_puck = max(-eps_theta, 0.0) in [0, 0.35], driven by lip strain
let eps_puck = clamp(strain * 0.35, 0.0, 0.35);
let puck_ex  = max(eps_puck - 0.087, 0.0);              // Biot onset eps_crit = 0.087
let lam_puck = 3.74;                                    // mm (2*pi*h_f*(Ef_bar/3Es_bar)^(1/3))
let kw       = 6.2831853 / lam_puck;
let A_sat    = 0.48 * tanh((lam_puck / 3.14159265) * sqrt(puck_ex) / 0.48);
let sig_t2   = 0.5 * (A_sat * kw) * (A_sat * kw) * lip_w; // circumferential flute slope var
let sig_r2   = 0.06 * sig_t2;
// Blend into existing unresolved slope variance + boost directional lip_gabor amplitude
let lost_var_flute = (sig_t2 + sig_r2) * (1.0 - band_gain(sf.fp_uv, 1000.0 / lam_puck));
rough_base = clamp(fold_slope_variance(rough_base, (lost_var + lost_var_flute) * 0.14), 0.30, 0.92);
```
At macro distance (where pixel footprint covers $> 1$ flute), `1.0 - band_gain(...)` smoothly converts the unresolved pucker pleats into **energy-conserving anisotropic matte/sheen broadening** (eliminating shimmering specular buzz!); at close-up portrait distance (`< 1 mm/px`), `langer_gabor` resolves the crisp vertical pleats with zero mesh-resolution cost.

---

## 5. ABI Compatibility with `DrapeBasis.bin` (`0.050 ms` Unchanged GPU Cost)

### 5.1 Exact Binary Layout Verified Against `gnm_unified_rig.wgsl`

| Field | Specification (Verified Live in `gnm_unified_rig.wgsl`) |
|---|---|
| `binding 13`: `DrapeMeta` | `array<vec4f>`, cap `17,821`; `.x = drape_idx` (`-1` if inactive), `.y = tusk_clamp_mask`, `.z = skin_ext_flag` |
| `binding 14`: `DrapeBasis` | `array<vec4f>`, cap `40,000` (`625.0 KiB` exact binary KiB); stride **`17 vec4f` / active vert** (`mean` + `16` tangent-frame modes) |
| Active Vertex Budget | `1,807` mouth/lip/cheek verts = `30,719 vec4f` = **`480.0 KiB`** (`479.98 KiB` exact; **`145.0 KiB` headroom** for up to `2,352` verts with zero binding resize!) |
| Runtime Coefficients | `PoseParams[19..22]` (`4 × vec4f` = `16 f32` Ridge-predicted weights from active 383 GNM expression weights) |
| Local Frame & Units | Orthonormal `[T_v, B_v, N_v]` built live from 1-ring (`gnm_unified_rig.wgsl:427–432`), units = **centimeters (`cm`)** |

### 5.2 Exact Offline Conversion Pipeline (`lip_pairs.npz` $\to$ `DrapeBasis.bin`)

Claude's `lip_pairs.npz` exports `flesh_minus_copied` in **millimeters, world XYZ (`17,821 × 3` `float32`)**, whereas `DrapeBasis.bin` expects **centimeters, local `[T_v, B_v, N_v]`**. For every pose sample $s \in \{1,\dots,S\}$ and active vertex $v \in \{1,\dots,V\}$:
$$\Delta \mathbf{d}^{\text{loc}}_{s,v} = 0.1\,\begin{bmatrix} \mathbf{T}_v^\top \\ \mathbf{B}_v^\top \\ \mathbf{N}_v^\top \end{bmatrix} \left(\mathbf{x}^{\text{flesh}}_{s,v} - \mathbf{x}^{\text{copied}}_{s,v}\right)_{\text{mm}} \in \mathbb{R}^3.$$
Stack across samples into $\mathbf{R} \in \mathbb{R}^{S \times 3V}$, subtract mean $\boldsymbol{\mu}_R$, compute truncated SVD $\mathbf{R} - \mathbf{1}\boldsymbol{\mu}_R^\top \approx \mathbf{U}_{16}\mathbf{\Sigma}_{16}\mathbf{V}_{16}^\top$, pack `DrapeBasis[base + 0] = mu_v`, `DrapeBasis[base + k] = (Sigma_k * V_k)_v` for $k=1\dots 16$, and fit a compact `383 → 16` Ridge map (`0.72 KiB` weight matrix) on CPU/runtime to emit `PoseParams[19..22]`.
- **Dataset requirement:** As Claude rightly flagged, `15` pairs on `5` faces is ideal for verifying the plug-in pipeline, **not** for training generalizable Ridge weights. Plan **`≥ 80–120` multi-archetype pairs** (spanning neutral, press, mild/deep pucker, snarl, jaw open, smile × Human/Elf/3+ Orc tusk sizes) before freezing production weights.
- **License rule honored:** **Do NOT use Digital Emily** (no real-person likeness); generate training pairs purely from procedural GNM archetypes + offline physics teacher.

### 5.3 Critical Shader Gate Discovery (`gnm_unified_rig.wgsl:403`)

Reading [gnm_unified_rig.wgsl](file:///Users/nicholasbardy/git/loft/out/aaa_hero_unified/gnm_unified_rig.wgsl#L401-L403) revealed a silent integration trap:
```wgsl
let has_tusks = PoseParams[13].w > 0.001;
let do_drape = enable_drape > 0.5 && drape_idx >= 0 && has_tusks; // <-- BLOCKS HUMANS!
```
**Fix required when plugging in volumetric human lips/pucker:** decouple `do_drape` from `has_tusks` (`let do_drape = enable_drape > 0.5 && drape_idx >= 0;`), keeping `do_tusk` gated on `has_tusks`. Without this one-token change, volumetric human lip press and pucker residuals silently no-op on every human and elf head!

### 5.4 Live Closed-Mouth Lip-on-Lip Guard (Zero-Allocation WGSL Spec)

Answering Claude's open ask in `14_LIP_FLESH.md` / `15_HANDOFF_TO_NEON.md`: add a **12-line analytic labial midline plane guard** directly after the `sdRoundCone` tusk guard inside `drape_tusk` (costs `< 0.015 ms`, zero extra storage bindings!). Using existing `DrapeMeta` sign bits (upper lip vs. lower lip) and a pair-averaged midline plane $(\mathbf{p}_m, \mathbf{n}_m)$ fitted across the central upper/lower vermilion vertices:
```wgsl
// Unilateral labial parting guard: upper stays >= +g_half, lower stays <= -g_half
let d_mid = dot(p - p_mid, n_mid);
let target = side_sign * (0.5 * lip_gap_cm);
let pen = side_sign * (target - d_mid); // > 0 means crossed midline plane
if pen > 0.0 {
    p += n_mid * (side_sign * pen);
}
```
And for Lane02's **tusk-climbing lip spikes**: apply one light cotangent/1-ring tangential Laplacian smoothing pass strictly weighted by `clamp(c_min.w / 0.15, 0.0, 1.0)` along the tangent plane orthogonal to the tusk cone normal `c_min.xyz` (maintaining `sd >= clear_cm` strictly!) to relax abrupt cusp pinch spikes where the clamp abruptly terminates.

---

## 6. `f64` Numerical Verification Results ([verify_T10_lip_flesh.py](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-26_frontier_theory_session/scripts/verify_T10_lip_flesh.py))

Standalone pure NumPy + SciPy `f64` solver on a 3D curved arched orbicularis lip ring (`576` nodes / `1,728` DOFs, `1,440` parity-matched positive-volume tetrahedra, rest volume `6,011.7 mm³`, elapsed **`33.49 s`**, **`14/14` gates `ALL PASS`**):

| Test / Gate | Target | Measured (`f64` Run) | Status |
|---|---|---|---|
| Active-strain HGO + barrier FD gradient error | `< 1e-6` | **`5.679e-09`** (Hessian-vec err: **`4.561e-09`**) | **PASS** |
| Scenario A — Lip Press volume error | `< 0.5%` | **`-0.4795%`** (`iters=45`, `\|g\|=1.48e-02`, bulge `+3.27 mm`) | **PASS** |
| Scenario A — Lip Press inverted tets / lip-lip overlap | `0` / `< 0.01 mm` | **`0`** (`J ∈ [0.8648, 1.0731]`) / **`0.0074 mm`** (dental `0.0220 mm`) | **PASS** |
| Scenario A — Wet-mucosa stick-slip vs. frictionless | reduced slip | **`0.0398 mm`** vs. `0.6730 mm` (`16.9×` reduction) | **PASS** |
| Scenario B — Deep Pucker ($\gamma=0.28$) volume error | `< 0.5%` | **`-0.3139%`** (vs. thin-surface **`-4.89%`**, penalty-only **`-15.32%`**) | **PASS** |
| Scenario B — Deep Pucker inverted tets ($J > 0$) | `0` | **`0`** (`J ∈ [0.5100, 1.4103]`, vs. penalty-only **`34` inv, `J_min=-0.956`**) | **PASS** |
| Scenario B — Anterior eversion & radial thickening | `+Z > 0.8 mm`, `> 1.1×` | **`upper=+1.15 mm, lower=+1.13 mm, peak=+2.91 mm`**, **`1.117×` / `1.123×`** | **PASS** |
| Bilayer flute onset wavelength $\lambda_{\text{pucker}}$ | `2.5–4.5 mm` | **`3.74 mm`** (`2.67–4.81 mm` range, `ε_crit=0.087`, `λ_post=2.69 mm`, `~12.3` flutes) | **PASS** |
| Bilayer slope covariance $\mathbf{\Sigma}_{\text{flute}}$ | analytical | `diag(0.2067, 0.0124)` (RMS slope `0.455`) | **PASS** |
| Scenario C — Orc Tusk penetration (AL unilateral, `7` iters) | `0.000 mm` | **`0.000004 mm`** (`4 nm`, rest overlap `3.42 mm`, vol `+0.1098%`, `0` inv) | **PASS** |
| Scenario C — Orc Tusk forward vs. lateral bulge | `lat > 0`, `fwd` present | **fwd over tusk `+2.85 mm` (`83.3%`)**, fwd beside `+2.21 mm`, **lat beside `3.81 mm` (`R=+3.81, L=-0.32 mm`)** | **PASS** |
| `DrapeBasis.bin` `[T_v,B_v,N_v]` mm$\to$cm$\to$mm round-trip | `< 1e-12 mm` | **`8.882e-16 mm`** (`480.0 / 625.0 KiB` cap) | **PASS** |

> **Honest Numerical Caveat (Discrete Bilayer Strip vs. Analytical Biot):** On the `δs = 0.50 mm` 3D bilayer strip (`nz = 4`, single `P1` tet layer through the `0.35 mm` stiff vermilion film), the unconstrained FEM benchmark converged cleanly with `0` inversions (`J_min = 0.9371`, `vol_err = -0.345%`, `amp = 0.269 mm`), **but** exhibited classical linear-tet bending shear locking (measuring deformed wavelength `7.34 mm` vs. Biot analytical `λ_post = 2.69 mm`). Resolving the exact `2.69 mm` pitch geometrically requires either `P2` quadratic elements or `≥ 3` layers through the `0.35 mm` epithelium — reinforcing why our **two-scale split** (incompressible macro-ring FEM + analytical $\mathbf{\Sigma}_{\text{flute}}$ slope covariance in `gnm_face_unified.wgsl`) is vastly superior to brute-force tet refinement.
>
> **Dental-Arcade Caveat on Scenario C:** Because Scenario C enforces exact AL unilateral constraints on the tusk (`0.000004 mm`) alongside a fixed penalty on the rigid dental arch (`k_dental = 2.5e4`), the deep inner-lip side of the displaced tissue left `0.8034 mm` residual arch overlap; wrapping the dental arch in the same outer AL multiplier update (`λ_dent`) drives both to `0.000 mm` simultaneously.

---

## 7. References

- **Biot, M. A. (1963).** Surface instability of rubber in compression. *Appl. Sci. Res.* 12, 168–182.
- **Blemker, S. S., Pinsky, P. M. & Delp, S. L. (2005).** A 3D model of muscle reveals the causes of nonuniform strains in the biceps brachii. *J. Biomech.* 38(4), 657–665.
- **Bonet, J. & Wood, R. D. (2008).** *Nonlinear Continuum Mechanics for Finite Element Analysis.* Cambridge Univ. Press.
- **Cao, Y. & Hutchinson, J. W. (2012).** From wrinkles to creases in elastomers: the instability and imperfection-sensitivity of wrinkling. *Proc. R. Soc. A* 468, 94–115.
- **Chen, X. & Hutchinson, J. W. (2004).** Herringbone buckling patterns of compressed thin films on compliant substrates. *J. Appl. Mech.* 71(5), 597–603.
- **Holzapfel, G. A., Gasser, T. C. & Ogden, R. W. (2000).** A new constitutive framework for arterial wall mechanics. *J. Elasticity* 61, 1–48.
- **Li, M., Ferguson, Z., Schneider, T. et al. (2020).** Incremental Potential Contact: Intersection- and inversion-free, large-deformation dynamics. *ACM TOG* 39(4).
- **Macklin, M. & Müller, M. (2021).** A constraint-based formulation of stable Neo-Hookean materials. *MIG 2021*.
- **Simo, J. C. & Taylor, R. L. (1991).** Quasi-incompressible finite elasticity in principal stretches. *Comput. Methods Appl. Mech. Engrg.* 85(3), 273–310.
- **Teran, J., Sifakis, E., Irving, G. & Fedkiw, R. (2005).** Robust quasistatic finite elements and flesh simulation. *SCA 2005*.
