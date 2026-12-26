# Loft Frontier Research II — Eight mathematical bets worth cooking

I read the [philosophy](docs/PHILOSOPHY.md), [session index](agent_notes/2026-12-26_frontier_theory_session/00_INDEX.md), [academic ledger](agent_notes/2026-12-26_frontier_theory_session/01_ACADEMIC_WINS_LEDGER.md), [paper portfolio](agent_notes/2026-12-26_frontier_theory_session/02_POTENTIAL_PAPERS_PORTFOLIO.md), and [Vera GNM / Skyrim Max bridge](agent_notes/2026-12-26_frontier_theory_session/06_HANDOFF_BRIDGE_WAY1_WAY2_WAY3.md). I also inspected the underlying specialist notes, relevant WGSL, and recent publications.

My strongest conclusion is that the previous wave has already attacked most of the obvious **local appearance laws**. The next opportunities lie in information that local constitutive models discard.

- **Connectivity** determines where trapped light escapes.
- **History** determines where blood, skin and liquid move.
- **Conditional probability** determines what surrounds a visible strand.
- **Topology** determines when an invisible feature becomes visible.
- **Symmetry** can remove Monte Carlo variance without differentiating an approximate solution.

Those are unusually good problems for Loft because geometry, materials, motion, analysis and numerical solvers can operate on the same authored mathematical representation.

## Executive research map

| # | Proposed contribution | Killer prediction | Primary venue |
|---|---|---|---|
| 1 | Certified visibility events for inverse rendering | Recover a completely closed silhouette gap despite zero image gradient | SIGGRAPH / TOG |
| 2 | Error-bounded, recolorable micro-cavity transport | Identical local surface statistics can conceal a 26.9-point directional reflectance difference | SIGGRAPH / EGSR |
| 3 | Rotational control variates for PDE transport | A biased, piecewise-linear cache can remove two orders of magnitude of variance without a Laplacian | SIGGRAPH / TOG |
| 4 | Pressure-driven vascular transport and geometric pumping | Identical local compression histories can produce opposite net blood transport | SIGGRAPH / SCA |
| 5 | Material transport through self-contacting folds | Identical eyelid poses can expose different skin material | SIGGRAPH / SCA |
| 6 | Conditional stochastic geometry of fiber aggregates | Resolving individual strands need never change expected illumination | SIGGRAPH / EGSR |
| 7 | Blink-induced optical caustic bifurcations | A submicron tear ridge can split a catchlight for approximately 20 ms | EGSR / SIGGRAPH |
| 8 | Passive acoustic transport through changing subvoxel apertures | Two visually identical lip openings can have 15.62× different acoustic leakage | SIGGRAPH / TOG |

**Evidence status.** These are proposed research contributions. I checked the closest prior art I could identify through 2026 and ran several small, in-memory `f64` experiments. I distinguish those results from the larger proposed kill-tests below. None of these has undergone full production validation or an exhaustive novelty review.

All eight target **zero new Rust core LOC**.

---

# 1. Certified visibility events for inverse rendering

### 1. The phenomenon

Consider fitting an Orc's mouth, a blinking eyelid, or the negative space between two fingers from photographs.

The optimizer starts with the mouth completely closed. The target has a small opening.

Even an **exact differentiable renderer** can give a perfectly correct zero derivative. No ray currently sees through the opening. There is no existing visible boundary corresponding to the missing feature.

This is a fundamental limitation of infinitesimal optimization.

**The bet is to give the optimizer the distance to the next visibility event, together with the law governing how much image evidence appears after crossing it.**

### 2. Core mathematical formulation

Let an implicit surface in camera coordinates be

\[
F(x,y,z;\theta)=0.
\]

Its regular orthographic apparent contour satisfies

\[
F=0,\qquad F_z=0.
\]

At a regular silhouette,

\[
\det\begin{pmatrix}
F_y & F_z\\
F_{zy} & F_{zz}
\end{pmatrix}
=F_yF_{zz}\ne0.
\]

Locally solve for the contour branches \(y_+(x,\theta)\) and \(y_-(x,\theta)\). Define the signed projected opening

\[
g(x,\theta)=y_+(x,\theta)-y_-(x,\theta),
\qquad
d(\theta)=\max_x g(x,\theta).
\]

The first opening occurs at

\[
g(x_*,\theta_*)=0,\qquad
g_x(x_*,\theta_*)=0,\qquad
g_{xx}(x_*,\theta_*)<0.
\]

Near this event,

\[
g(x,\theta)
=
d(\theta)-\frac{\kappa}{2}(x-x_*)^2
+O(|x-x_*|^3),
\qquad
\kappa=-g_{xx}(x_*,\theta).
\]

Integrating the positive opening yields

\[
\boxed{
A(\theta)
=
\frac43\sqrt{\frac2\kappa}
[d(\theta)]_+^{3/2}
+o(d_+^{3/2})
}
\]

and therefore

\[
\frac{\partial A}{\partial\theta}
\sim
2\sqrt{\frac{2d}{\kappa}}
\frac{\partial d}{\partial\theta}.
\]

The derivative vanishes at birth. The second derivative generally diverges.

That immediately suggests a better optimization coordinate.

\[
\boxed{
z(A,\kappa)=
\left(
\frac34\sqrt{\frac{\kappa}{2}}A
\right)^{2/3}
}
\]

On the visible side, \(z\approx d\). On the invisible side, the implicit geometry still supplies the signed \(d\).

For multiple views, solve the local inverse problem

\[
\min_{\Delta\theta}
\sum_{v\in\mathcal V_+}
w_v
\left(
d_v+\nabla_\theta d_v^\top\Delta\theta
-z_v^{\mathrm{target}}
\right)^2
+
\lambda\|\Delta\theta\|^2,
\]

where \(\mathcal V_+\) contains views with an observed opening.

For observations without an opening, enforce the inequality \(d_v\le0\), with measurement tolerances.

#### The certification opportunity

Suppose interval evaluation establishes throughout a candidate patch

\[
0<m\le-g_{xx}\le M.
\]

For an interior maximum with the opening contained in the patch,

\[
\boxed{
\frac43\sqrt{\frac2M}d_+^{3/2}
\le A\le
\frac43\sqrt{\frac2m}d_+^{3/2}
}
\]

This is an actual enclosing interval.

An interval Newton solve can isolate the contour and contact event. Loft's Lipschitz bounds can discard irrelevant spatial cells. Visible depth ordering and the absence of a third occluder must also be certified.

If curvature degenerates, the event needs another classification. A quartic contact,

\[
g=d-cx^4,
\]

instead gives

\[
A=\frac85 c^{-1/4}d_+^{5/4}.
\]

A blanket \(3/2\) law would be unsound.

### 3. Why this could be genuinely new

The competition is serious.

- [Zhou et al., SIGGRAPH 2024](https://projects.shuangz.com/psdr-sdf-sg24/) extend differential path integrals to implicit surfaces.
- [Wang et al., SIGGRAPH Asia 2024](https://rgl.epfl.ch/publications/Wang24Simple) relax visibility boundaries into narrow bands.
- [Wu et al., SIGGRAPH 2025](https://research.nvidia.com/labs/prl/publication/wu2025diffvisibility/) compute unbiased differential visibility.
- [Mehta et al., ICCV 2023](https://ishit.github.io/td/) develop topological derivatives for inverse rendering.

The proposed contribution is narrower and potentially stronger.

**Compile a geometric prediction of the next visibility event in authored parameter space, classify its singularity, and bound the finite change in image coverage before taking an optimizer step.**

The renderer retains hard visibility. The optimizer receives additional geometric information.

This directly addresses a particularly difficult failure mode of fitting parametric graphics programs to images.

### 4. Loft leverage

- `@Space` separates object-space geometry, camera-space contours and pixel-space coverage.
- Forward AD supplies parameter derivatives.
- Existing interval and Lipschitz infrastructure prunes empty candidate regions.
- A `tools/loft-verify/` CPU implementation can perform outward-rounded derivative enclosures and interval Newton solves.
- A `stdlib/` compute pass can maintain candidate contact patches between frames.

Higher derivative enclosures and certified contour isolation would need implementation. Existing Lipschitz checks alone cannot establish the theorem.

### 5. One-day `f64` kill-test

Use two equal circular contours of radius \(R\), with signed overlap parameter \(d\).

The exact opening area is

\[
A_{\mathrm{GT}}
=
2R^2\cos^{-1}\left(1-\frac{d}{2R}\right)
-
\left(R-\frac d2\right)\sqrt{4Rd-d^2}.
\]

Its asymptotic expansion is

\[
A_{\mathrm{GT}}
=
\frac43\sqrt R\,d^{3/2}
\left(1-\frac{3d}{40R}
+O((d/R)^2)\right).
\]

**Pilot result, actually computed**

| \(d/R\) | Leading-law relative error | With first correction |
|---:|---:|---:|
| 0.01 | 0.0751% | 0.000034% |
| 0.05 | 0.3773% | 0.000844% |
| 0.10 | 0.7591% | 0.00341% |
| 0.20 | 1.5369% | 0.01387% |

**Full gate**

Construct 256 synthetic three-camera problems involving circles, ellipses, quartic contacts and intervening occluders. Initialize with a fully closed gap.

- Zero incorrect certificates.
- At least 95% of regular cases certified.
- Opening recovery error below \(10^{-4}R\) in eight accepted steps.
- At least 90% success from configurations where vanilla image-gradient optimization has zero usable gradient.
- Every ambiguous third-surface event must either be correctly isolated or returned as unknown.

**Kill it** if the interval machinery cannot isolate contacts cheaply or if the optimization advantage disappears against good continuation and multiscale image-loss baselines.

---

# 2. Micro-cavity transport as a compressed, certified boundary operator

### 1. The phenomenon

The previous Continuum work addressed which microfacets can see the light and camera.

A deeper question remains.

When light strikes an oily pore wall, where does the next bounce go? A neighboring dark recess? Another bright wall? Directly back through the aperture?

Two surfaces can share their complete one-point height, slope and pigmentation distributions while having radically different interreflection.

The missing information is **which surfaces exchange energy with one another**.

### 2. Core mathematical formulation

Discretize a cavity into \(n\) Lambertian internal facets and \(p\) external aperture bins.

Let

\[
G_{ij}=a_i F_{ij}=a_j F_{ji}
\]

be the symmetric internal exchange matrix, and let \(B_{i\alpha}\) denote exchange with external bin \(\alpha\).

Conservation requires

\[
G\mathbf1+B\mathbf1=a.
\]

For spectral reflectances \(0<\rho_i\le1\), define

\[
H_\rho
=
\operatorname{diag}\left(\frac{a_i}{\rho_i}\right)-G.
\]

The complete multiple-bounce boundary response is

\[
\boxed{
S_\rho=B^\top H_\rho^{-1}B
}
\]

with single-bounce and multiple-bounce terms

\[
S_1=B^\top
\operatorname{diag}\left(\frac{\rho_i}{a_i}\right)B,
\qquad
S_{\mathrm{multi}}=S_\rho-S_1.
\]

This sums infinitely many diffuse interreflections.

For a cavity whose connected components all communicate with the exterior, the operator is reciprocal, positive and passive. At \(\rho=1\),

\[
S_{\mathrm{white}}\mathbf1=B^\top\mathbf1.
\]

#### Compress the geometry while retaining editable pigments

Let \(P\in\{0,1\}^{n\times k}\) assign each internal facet to one of \(k\) groups.

\[
X=P(P^\top H_\rho P)^{-1}P^\top B,
\qquad
S_c=B^\top X.
\]

Set the unresolved residual

\[
R=B-H_\rho X.
\]

Galerkin orthogonality gives the exact identity

\[
\boxed{
S_\rho-S_c=R^\top H_\rho^{-1}R\succeq0.
}
\]

Now use the fact that every physically absorbing recoloring satisfies

\[
H_\rho\succeq H_{\mathrm{white}}.
\]

Consequently,

\[
\boxed{
0\preceq S_\rho-S_c
\preceq
R^\top H_{\mathrm{white}}^{-1}R
}
\]

The expensive white-cavity inverse is computed once.

Moreover, if reflectance is constant within each group,

\[
H_\rho P
=
H_{\mathrm{white}}P+
\operatorname{diag}(a)P
\operatorname{diag}(\rho_g^{-1}-1).
\]

Therefore every possible residual lives in the small column space of

\[
D=
\left[
B,\ H_{\mathrm{white}}P,\ \operatorname{diag}(a)P
\right].
\]

Precompute

\[
K=D^\top H_{\mathrm{white}}^{-1}D.
\]

For \(R=DC\), the entire recoloring error certificate reduces to

\[
S_\rho-S_c\preceq C^\top KC.
\]

This is the exciting part. **A fixed geometry can carry a small certificate valid across arbitrary groupwise pigment edits.**

The matrix ordering is in the positive-semidefinite sense. Individual off-diagonal errors are bounded using Cauchy–Schwarz.

### 3. Why this could be genuinely new

Multiple scattering itself is established territory. The strongest recent competition includes [Zhang et al., SIGGRAPH 2026](https://www.image.media.kyoto-u.ac.jp/en/publication/conf-intl/202607-siggraph_tp/) on height-interdependent Smith scattering and [position-free micrograin multiple scattering](https://www.sciencedirect.com/science/article/pii/S1524070325000359).

Classical radiosity already has [a posteriori error estimates](https://pages.cs.huji.ac.il/danix-lab/cglab/research/raderr/).

The potential contribution is the combination of:

1. A compressed aperture response retaining microscopic exchange connectivity.
2. Runtime-editable pigment groups.
3. A geometry-only error certificate covering all admissible recolorings.
4. Adaptive selection of the smallest sufficient operator per procedural material.

That is a considerably more defensible paper than another scalar multiple-scattering compensation term.

### 4. Loft leverage

Extend the bake side of `stdlib/materials/continuum_reduce.wgsl` with optional cavity templates.

An eight-group, four-port diffuse operator requires:

- 28 off-diagonal group exchanges.
- 32 aperture exchanges.
- 8 group areas.

That is **68 scalars or 136 bytes in `f16` per shared template**, before indexing and alignment. Keep the certificate on the bake side.

Recompute the tiny response when material composition changes. Sample the resulting aperture operator during shading.

Do not stored-blend arbitrary matrix inverses across mips. Mixtures of independent cavity responses can be area-averaged at the response level.

### 5. One-day `f64` kill-test

#### First adversary — identical statistics, different transport

Take four unit-area patches. Each has escape probability \(0.2\), internal exchange \(0.8\) and reflectance \(0.9\).

Two patches see the left aperture. Two see the right.

Rewire the internal exchanges from same-side pairs to opposite-side pairs while preserving every local statistic.

The normalized left-to-right power changes from zero to

\[
\frac{0.2(0.9)(0.72)}{1-0.72^2}
=
\boxed{0.269103}.
\]

A purely local moment closure cannot distinguish these examples.

#### Second adversary — physical V-grooves

I evaluated 128-facet, infinite-extrusion V-grooves using exact 2D crossed-string exchanges, four aperture bins and a dense `f64` radiosity solve. The upper and lower halves have reflectances \(0.85\) and \(0.25\).

| Depth / width | Eight uniform groups | Eight aperture-biased groups | Certified upper bound |
|---:|---:|---:|---:|
| 0.5 | 1.30 pp | 1.03 pp | 1.33 pp |
| 1 | 2.55 pp | 1.17 pp | 1.64 pp |
| 2 | 4.64 pp | 1.25 pp | 2.44 pp |
| 4 | 6.17 pp | **1.59 pp** | **3.17 pp** |

Errors are maximum absolute normalized transfer errors in percentage points. These are discrete reference calculations, with spatial aperture bins.

**Full gate**

- 100 held-out asymmetric grooves, rounded pits, narrow-neck cracks and interconnected cavities.
- At least 64 distinct recolorings per geometry.
- At most eight groups and eight external bins.
- Maximum normalized transfer error below 2.5 percentage points on 95% of cases.
- Zero certificate violations above \(10^{-10}\).
- White-furnace residual below \(10^{-11}\).
- At least 3× error reduction over the best connectivity-blind closure.

**Kill it** if the certificate becomes uselessly loose outside simple grooves, or if most geometries require a large operator.

**Current verdict — strongest immediate Continuum bet.**

---

# 3. Rotational control variates for PDE transport

### 1. The phenomenon

The earlier `online_nrc` experiment uncovered a serious problem with using ReLU and hash-grid approximations inside differential residual estimators.

A continuous piecewise-linear field can be excellent at approximating a solution while having a distributional Laplacian concentrated on cell boundaries.

There is a cleaner route.

**Use the symmetry of the stochastic transition itself to center any approximate field exactly.**

The approximation may be biased, nondifferentiable, quantized or even artist-authored.

### 2. Core mathematical formulation

Consider harmonic transport,

\[
\Delta u=0\quad\text{in }\Omega,
\qquad
u|_{\partial\Omega}=g.
\]

At \(x\), choose a valid sphere radius \(r\).

\[
u(x)=\mathbb E_{\omega\sim S^2}[u(x+r\omega)].
\]

Let \(v\) be any inexpensive approximation to \(u\). Take a fixed spherical point set

\[
Q=\{q_1,\dots,q_m\}\subset S^2.
\]

Draw a Haar-uniform rotation \(R\in SO(3)\) and an independent uniform index \(J\).

Define

\[
Y_j=x+rRq_j.
\]

Continue **one** expensive walk at \(Y_J\).

Use the estimator

\[
\boxed{
\widehat u(x)
=
\widehat u(Y_J)
-v(Y_J)
+\frac1m\sum_{j=1}^m v(Y_j).
}
\]

Conditional on the rotation,

\[
\mathbb E_J
\left[
v(Y_J)-\frac1m\sum_jv(Y_j)
\right]=0.
\]

The control is exactly centered for every cache.

No spatial derivatives. No approximation to a Laplacian. No integral of the cache is required.

#### The spectral result

Expand the true boundary solution and cache error \(e=u-v\) into spherical harmonics. Define their normalized degree energies \(E_\ell(u)\) and \(E_\ell(e)\).

Define the geometry-dependent spectral coefficient

\[
A_\ell(Q)=
\frac1{m^2}
\sum_{i,j}
P_\ell(q_i\cdot q_j).
\]

With exact continuation values, conditioning and the spherical addition theorem give

\[
\boxed{
\operatorname{Var}(\widehat u)
=
\sum_{\ell\ge1}
\left[
A_\ell E_\ell(u)
+
(1-A_\ell)E_\ell(u-v)
\right].
}
\]

For stochastic continuation, add its expected conditional variance.

This tells us exactly what each point set buys.

| Rotational orbit | Cache evaluations | Exactly canceled degrees when \(v=u\) |
|---|---:|---|
| Antipodal pair | 2 | All odd degrees |
| Tetrahedron | 4 | 1–2 |
| Octahedron | 6 | 1–3 |
| Icosahedron | 12 | 1–5 |

For the icosahedron,

\[
A_\ell=
\begin{cases}
0,&\ell\text{ odd},\\[2mm]
\dfrac{1+5P_\ell(1/\sqrt5)}6,&\ell\text{ even}.
\end{cases}
\]

The resulting walk estimator is

\[
\widehat u(x_0)
=
g(X_N)
-
\sum_{n=0}^{N-1}
\left[
v(X_{n+1})-\overline v_n
\right].
\]

The cache must remain fixed or be predictable before the current random rotation is drawn. Ordinary terminal-boundary approximation errors still apply.

### 3. Why this could be genuinely new

The relevant competition includes [Neural Control Variates with Automatic Integration, SIGGRAPH 2024](https://www.cs.cornell.edu/~xideng/pub/Li24AutoInt.pdf), [Harmonic Caching, 2025](https://research.nvidia.com/labs/prl/publication/zhou2025harmonic/), [Walk on Decomposed Subdomains, 2026](https://clementjambon.github.io/wods/) and [Probe-based Walk on Spheres, 2026](https://t7imal.github.io/projects/2026wop/).

Randomized quadrature and [spectral variance analysis](https://perso.liris.cnrs.fr/david.coeurjolly/publication/pilleboue-15-variance/) are inherited mathematics.

The prospective contribution is **one continuing stochastic path plus a cheap rotational orbit of arbitrary cached predictions, with an exact degree-wise variance decomposition**.

An especially interesting extension would choose the orbit adaptively from a previously estimated local error spectrum.

### 4. Loft leverage

- Bake a coarse \(17^3\) or \(33^3\) scalar field using plain compute passes.
- Implement orbit sampling in `stdlib/` WGSL.
- Use ordinary trilinear texture reads for \(v\).
- Reuse the same mechanism for harmonic deformation coordinates, diffusion transport, steady thermal fields and other isotropic mean-value problems.
- Extend to screened harmonic jumps by incorporating their known radial survival weight.

A \(17^3\) scalar cache occupies under 10 KiB in `f16`.

The previous `online_nrc` implementation could eventually provide \(v\), but there is no training requirement.

### 5. One-day `f64` kill-test

**I ran two preliminary experiments.**

The domain was the cube \([-1,1]^3\). The cache was an independently solved \(17^3\) seven-point finite-difference grid with trilinear interpolation.

The analytic test functions were

\[
u_1(x,y,z)=
\frac1{\sqrt{x^2+y^2+(z-1.25)^2}}
\]

and a much sharper near-boundary field

\[
u_2(x,y,z)=
\frac12+\frac1\pi
\tan^{-1}
\frac{(x+y)/\sqrt2-0.085}{1.025-z}.
\]

I used 8,192 paths, eight transitions per path and exact analytic continuation at the final position to isolate transition variance.

| Estimator | Point-source variance | Sharp-boundary variance |
|---|---:|---:|
| Ordinary walk | 0.322446 | 0.099281 |
| Exact first-gradient control | 0.060558 | 0.017769 |
| Antipodal cache | 0.046839 | 0.013333 |
| Octahedral cache | 0.001985 | 0.001542 |
| Icosahedral cache | **0.000290** | **0.000809** |
| Reduction vs exact gradient | **209×** | **21.96×** |

An earlier manufactured-grid control reached 327×. The finite-difference cache result is the more meaningful measurement.

These are variance ratios, **not runtime speedups**.

**Full gate**

- 32 analytic harmonic fields plus irregular SDF domains.
- \(2^{16}\) paths per case using independent seeds.
- Compare against gradient control, harmonic caching and an equally expensive randomized quadrature baseline.
- Bias within four standard errors.
- Geometric-mean variance reduction above 10× versus gradient control.
- At least 3× lower time-weighted MSE after charging cache construction and every cache lookup.

**Kill it** if interpolation errors dominate in discontinuous-lighting cases or its apparent advantage disappears against equal-cost antithetic and harmonic controls.

**Current verdict — highest intellectual ceiling of the eight.**

---

# 4. Mechanically driven vascular transport and geometric pumping

### 1. The phenomenon

When a finger slides across a cheek, blood can be displaced through a connected vascular bed. A contracting muscle can temporarily restrict one drainage route while another remains open.

The strongest visual prediction is that **the color at a point can depend on the order in which neighboring tissue was compressed**, even when that point's own deformation history is unchanged.

T11 already contains regional autonomic flushing. This proposal introduces spatial transport and directional vascular pumping.

### 2. Core mathematical formulation

Represent a vascular patch as a deforming graph. Each node contains blood volume \(V_i\), oxygenated fraction \(s_i\) and pressure \(p_i\).

Use a compliant storage law

\[
V_i=V_i^*(F_i,p_i^{\mathrm{ext}})+C_i p_i,
\]

where a deliberately simple initial constitutive model is

\[
V_i^*
=
V_{i0}
\exp\left(
-\chi_i p_i^{\mathrm{ext}}
+\eta_i\log J_i
\right).
\]

Contact pressure comes from the mechanical solver. \(J_i\) measures local deformation.

For an oriented edge \(e=(i,j)\),

\[
q_{ij}=G_{ij}(p_i-p_j),
\qquad
G_{ij}=\frac{\pi r_{ij}^4}{8\mu\ell_{ij}}.
\]

A collapsible-vessel approximation can use

\[
r_e=r_{e0}
\left[
\epsilon+
(1-\epsilon)
\sigma\left(
\frac{\bar p_e-p_e^{\mathrm{ext}}-p_c}{K_e}
\right)
\right].
\]

The graph equations become

\[
\dot V_i=-\sum_j q_{ij},
\]

\[
\frac{d(V_i s_i)}{dt}
=
-\sum_j
\left(
q_{ij}^{+}s_i+q_{ij}^{-}s_j
\right)-k_iV_is_i,
\]

with \(q^+=\max(q,0)\) and \(q^-=\min(q,0)\).

Pressure and incoming oxygen concentration are prescribed at arterial and venous reservoir nodes. Closed boundaries have zero flux.

For frozen conductances, the pressure update is an SPD solve:

\[
\left(\frac C{\Delta t}+L_G\right)p^{n+1}
=
\frac C{\Delta t}p^n
-
\frac{V_*^{n+1}-V_*^n}{\Delta t}
+b.
\]

The optical output is a transported chromophore density,

\[
\Delta\tau_\lambda
=
\frac{V_i}{A_i}
\left[
\epsilon_{\mathrm{HbO_2}}(\lambda)s_i
+
\epsilon_{\mathrm{Hb}}(\lambda)(1-s_i)
\right].
\]

This feeds the existing spectral appearance machinery.

#### The surprising mathematical prediction

Take one compliant chamber between two equal-pressure reservoirs. Let

\[
V_*(t)=V_0-a\cos\omega t,
\]

\[
w(t)=\frac{G_R}{G_L+G_R}
=\frac12+b\sin\omega t,
\qquad
\tau=\frac C{G_L+G_R}.
\]

The total conductance is constant.

Then

\[
\tau\dot V+V=V_*,
\qquad
Q_R=-w\dot V.
\]

Integrating over a cycle gives

\[
\boxed{
\Delta V_R
=
-\oint w\,dV
=
-\frac{\pi ab}{1+(\omega\tau)^2}.
}
\]

Reverse the phase of the conductance changes. The pumped volume reverses sign while the chamber's volume trajectory remains identical.

This is geometric pumping expressed directly in an appearance model.

### 3. Why this could be genuinely new

A generic blanching paper has already been partially scooped.

[PressureBlush, SIGGRAPH 2026 poster](https://woonjungkim.github.io/pressureblush/) models central blanching, peripheral hyperemia and residual redness from deformation signals. [Hierarchical skin poromechanics, 2025](https://pubmed.ncbi.nlm.nih.gov/40650462/) already models the impact of loading on microcirculation. [Valveless pumping theory](https://journals.aps.org/prapplied/abstract/10.1103/PhysRevApplied.19.024017) establishes the underlying phase-driven fluid transport.

The research opening is a reduced, conservative vascular operator for animated characters that predicts **direction-sensitive, nonlocal, oxygen-dependent appearance under moving contact**.

The symmetry-reversal experiment makes the claim falsifiable.

### 4. Loft leverage

- Drive pressure from `drape_tusk`, facial deformation and other contact passes.
- Bake an anisotropic vascular graph in rest coordinates.
- Store \(V\), \(Vs\) and pressure in ping-pong GPU buffers.
- Update circulation at 30–60 Hz.
- Supply the existing dermal shader with spatially varying blood concentration and oxygenation.

At \(128^2\) nodes, two `f32` states and one pressure field cost approximately 192 KiB per state set, excluding connectivity.

The same physical code serves humans, Elves and hypothetical creature vascular anatomies.

### 5. One-day `f64` kill-test

**Pilot result, actually computed**

Use normalized parameters

\[
V_0=1,\quad a=0.25,\quad b=0.35,\quad
\tau=0.1,\quad\omega=2\pi.
\]

The analytic transported volume is

\[
|\Delta V_R|=0.197083794.
\]

With incoming oxygen fractions \(0.95\) and \(0.55\), and a synthetic extraction coefficient \(k=0.12\), I integrated 65 cycles with RK4.

| Measurement | Forward phase | Reverse phase |
|---|---:|---:|
| Net transported volume | −0.197084 | +0.197084 |
| Final chamber volume | 0.820761 | 0.820761 |
| Final oxygenated fraction | **0.501749** | **0.642999** |

That is a 14.1-percentage-point oxygenation difference at identical local volume in this manufactured system.

**Full gate**

Use a resolved \(64\times64\) vascular network with spatially moving Gaussian compression, alternating supply restrictions and two reservoir configurations. Compare the reduced solver against a refined implicit pressure solve with conservative upwind transport.

- Blood-volume conservation error below \(10^{-10}\), including reservoir fluxes.
- No negative volume or saturation outside \([0,1]\).
- Pumping direction correct in all phase-reversal cases.
- Transported-volume error below 3%.
- Recovery-time error below 5%.
- At least \(2\,\Delta E_{00}\) difference between directional cases under a plausible optical parameter sweep.

**Kill it** if realistic deformation and optical ranges erase the effect or a local relaxation model reproduces the held-out sequences equally well.

The physiological coefficients above are synthetic test assumptions. Actual facial calibration would require measurements.

---

# 5. Material transport through self-contacting skin folds

### 1. The phenomenon

A double eyelid folds over itself. When it reopens, a patch of skin that was hidden rolls back into view.

A fixed crease texture makes a characteristic CGI mistake. It attaches the visible fold permanently to one material coordinate.

Real folded skin can slide, stick, release and exchange which material lies on the exposed surface.

The goal is to simulate **what material emerges through a fold**, including motion of freckles, pores and makeup.

### 2. Core mathematical formulation

Consider two contacting skin lamellae joined by a tight curved fold.

For an ideal inextensible hairpin of contour length \(L\), tip coordinate \(a\), bend radius \(r\), and endpoint positions \(X_1,X_2\),

\[
L=2a-X_1-X_2+\pi r.
\]

The material coordinate at the fold nose is

\[
\boxed{
s_*=\frac{L+X_2-X_1}{2}.
}
\]

The geometric fold and material passing through it are distinct variables.

Now introduce friction and elasticity. Let \(u(s)\) denote relative tangential slip over the contacting portion, \(s\in[0,L_c]\).

Define each quasistatic update by

\[
u^{n+1}
=
\arg\min_{u(0)=d^{n+1}}
\left[
\frac K2\int_0^{L_c}|u_s|^2\,ds+
\int_0^{L_c}
\mu p(s,t)|u-u^n|\,ds
\right].
\]

The free end satisfies

\[
u_s(L_c)=0.
\]

The resulting inclusion is

\[
-Ku_{ss}+
\mu p\,\partial|u-u^n|
\ni0.
\]

The fold turnover coordinate is approximated by

\[
s_*^{n+1}=s_{*,0}+\frac12u^{n+1}(L_c).
\]

For initially unstressed contact and constant \(f=\mu p\), the virgin loading solution is

\[
u(s)=\frac f{2K}[\ell-s]_+^2,
\qquad
\ell=\sqrt{\frac{2Kd}{f}},
\]

until the slip front reaches the far end.

The critical displacement is

\[
\boxed{
d_*=\frac{fL_c^2}{2K}.
}
\]

Beyond that threshold,

\[
u(L_c)=d-d_*.
\]

A visually stationary fold can first absorb motion elastically, then suddenly begin transporting visible material.

#### Why a single hysteresis variable is insufficient

Take the two-node discretization

\[
E=
\frac12(u_1-d)^2+
\frac12(u_2-u_1)^2+
f_1|u_1-u_1^n|+
f_2|u_2-u_2^n|.
\]

Set \(f_1=f_2=1\).

- History A loads directly to \(d=1\).
- History B loads to \(d=2\), then returns to \(d=1\).

The states are respectively

\[
(u_1,u_2)_A=(0,0),
\qquad
(u_1,u_2)_B=(0.5,0).
\]

Both have identical drive and exposed endpoint slip.

Now reduce \(f_2\) to \(0.1\), holding \(d=1\).

\[
u_{2,A}=0,\qquad u_{2,B}=0.4.
\]

Hidden tangential stress has become visible material motion.

### 3. Why this could be genuinely new

The broad mechanics are already well explored. [Mechanical analysis of eyelid morphology](https://pubmed.ncbi.nlm.nih.gov/23597858/) includes sliding and double-fold formation. [C-IPC, SIGGRAPH 2021](https://ipc-sim.github.io/C-IPC/) handles frictional finite-thickness contact. [Contact-Induced Facial Wrinkling, 2026](https://arxiv.org/abs/2607.04768) develops high-order facial shell simulation. [Robust Eulerian-on-Lagrangian Rods](https://mslab.es/projects/RobustEOLRods/) establishes moving material contact coordinates.

The distinctive research target is a small, history-preserving contact model that transports the character's actual surface appearance through an already formed fold.

The evaluation metric becomes material correspondence under repeated loading and unloading.

### 4. Loft leverage

The current GNM `eyelid_cornea` pass already tracks a sliding eyelid against the corneal surface.

Add:

- A handful of contact strips along the upper lid.
- Eight to sixteen tangential states per strip.
- A corresponding material-coordinate remap for the existing skin atlas.
- A short constrained cap reconstruction for the exposed fold.

The same model could drive neck folds, compressed cheeks, an Orc's heavy brow and loose creature skin.

### 5. One-day `f64` kill-test

Use \(L_c=4\) mm and synthetic \(f/K=0.05\ \mathrm{mm}^{-1}\), predicting \(d_*=0.4\) mm.

Construct a 512-element reference solution of the convex incremental problem. Compare with eight- and sixteen-state reductions over 64 cyclic trajectories, moving pressure peaks and changing contact intervals.

Include painted markers at 0.1 mm material spacing.

- Constant-pressure threshold error below 1%.
- Exposed marker position error below 0.03 mm RMS.
- Hysteresis-loop area error below 5%.
- Correct outcome on the hidden-stress release adversary.
- Nonnegative dissipated energy to \(10^{-11}\).
- At least 5× better material correspondence than a pose-only lookup.

**Kill it** if an ordinary pose-dependent UV remap matches the reduced model, or if changing contact topology destroys its accuracy.

---

# 6. Conditional stochastic geometry of fiber aggregates

### 1. The phenomenon

Seeing one strand of an eyebrow changes your knowledge of its surroundings.

It may belong to a tightly packed clump. The probability of encountering neighboring strands is then much higher than the unconditional density suggests.

This matters when transitioning between:

- Individually resolved hairs.
- Aggregated locks.
- Brow and eyelash clusters.
- Fur and vellus layers.
- Ply and woven yarn.

The central question is whether a renderer can reveal strands progressively **without changing the expected radiance**.

### 2. Core mathematical formulation

Let parent clump centers form a Poisson process of intensity \(\lambda\). Each parent generates \(m\) daughter fibers with independent offsets from kernel \(k\).

For a set \(A\) of blocking fiber positions, define

\[
p_A(c)=\int_A k(x-c)\,dx.
\]

The probability that no daughter of a parent centered at \(c\) blocks the path is

\[
(1-p_A(c))^m.
\]

The background void probability is therefore

\[
\boxed{
V(A)
=
\exp\left[
-\lambda\int
\left(
1-(1-p_A(c))^m
\right)dc
\right].
}
\]

For the joint light and view segment,

\[
A=A_l\cup A_v.
\]

This automatically counts a shared blocker once.

Now condition on the existence of an explicitly resolved daughter fiber at \(x\).

The reduced Palm void probability becomes

\[
\boxed{
V_x^!(A)
=
V(A)\int
k(x-c)(1-p_A(c))^{m-1}\,dc.
}
\]

It retains the statistical contribution of the other fibers in the observed clump.

#### Progressive refinement as a martingale

Suppose \(j\) daughters of a tagged clump have been revealed through random, view-independent selection.

The posterior parent distribution is

\[
\pi_j(c)=
\frac{\pi_0(c)\prod_{i=1}^j k(x_i-c)}
{\int\pi_0(c')\prod_{i=1}^j k(x_i-c')\,dc'}.
\]

The unresolved sibling transmission is

\[
T_j(A)=
\int \pi_j(c)(1-p_A(c))^{m-j}\,dc.
\]

By conditional expectation,

\[
\boxed{
T_j(A)=
\mathbb E\left[
\mathbf1_{\{X_{j+1}\notin A\}}
T_{j+1}(A)
\mid X_{1:j}
\right].
}
\]

Thus resolving one more fiber leaves expected visibility unchanged.

For partially transmitting fibers replace the binary indicator with a per-fiber transmission mark \(t(x)\in[0,1]\), and replace \(1-p_A(c)\) with

\[
\int t(x)k(x-c)\,dx.
\]

The orientation and scattering marks can then enter a conditional single-scattering operator,

\[
\mathcal S[L](v)=
\int
f_{\mathrm{fiber}}(l,v;\xi)
L(l)
V_\xi^!(A_l\cup A_v)
\,d\mu(\xi)\,d\omega_l.
\]

For temporal behavior, pull the blocker sets of two frames into the same rest-coordinate marked process. Their union supplies the joint survival probability and hence the covariance of visibility.

### 3. Why this could be genuinely new

[Seyb et al., SIGGRAPH 2024](https://darioseyb.com/publication/seyb-2024-unified/) already unify stochastic geometry across microfacets and participating media. [Real-time Level-of-detail Strand-based Rendering, EGSR 2025](https://sites.cs.ucsb.edu/~lingqi/publications/paper_egsr25_hairlod.pdf) addresses aggregate strands. [Hu et al., SIGGRAPH 2026](https://njucg.github.io/efficient-fur-hair-ms-vol-approx-webpage/) develop efficient volumetric multiple scattering for fur and hair.

Palm conditioning is established [point-process mathematics](https://arxiv.org/abs/1512.05871).

The paper opportunity is the conditional refinement law connecting explicit and unresolved fibers, including shared light/view blockers and temporal correlation.

It provides a quantitative falsification criterion for hair LOD beyond average image similarity.

### 4. Loft leverage

- Use the existing procedural clump guide in `continuum_fibre.wgsl` as the parent geometry.
- Store conditional daughter distributions in the groom's rest frame.
- Evaluate the joint blocker union in a local transverse coordinate system.
- Feed resolved strands through the existing hair shading function.
- Reduce the remaining conditional population as explicit geometry is introduced.

When the parent is already known, the posterior collapses to a point and the sibling factor becomes a single power.

The model is exact under its specified stochastic process. Authored strand separation, braiding and view-selected sampling require additional conditioning.

### 5. One-day `f64` kill-test

Choose a uniform transverse daughter distribution on \([-R,R]\).

For a union of blocker intervals,

\[
p_A(c)=
\frac{|[c-R,c+R]\cap A|}{2R}.
\]

This function is piecewise linear. On a span of length \(h\), let the endpoint survival probabilities be \(a,b\).

Then

\[
\int_{\mathrm{span}}
(1-p_A(c))^qdc
=
\frac{h}{q+1}
\sum_{j=0}^{q}a^jb^{q-j}.
\]

This gives an exact deterministic oracle.

For \(m=8\), one observed daughter at zero and \(A=[-0.2R,0.2R]\), the exact conditional sibling survival is

\[
T_1=0.2334459225.
\]

Ignoring the tagged clump would omit over 76% of its conditional blocking probability.

**Full gate**

- \(m\in\{4,8,16,32\}\).
- Light/view angular separation from \(0^\circ\) to \(90^\circ\).
- Explicit fractions from zero to one.
- Include moving-clump sequences and two-dimensional uniform rectangular kernels.
- Exact refinement identity error below \(10^{-11}\).
- Compressed joint transmission error below 0.01 absolute.
- Temporal covariance error below 5%.
- Less than 1% expected-radiance drift across the full LOD transition.
- At least 4× lower error than independent-view Beer attenuation.

**Kill it** if the conditional advantage disappears on realistic curved grooms or if the required clump statistics cannot be stored economically.

This is an excellent candidate for a standalone fiber-appearance paper.

---

# 7. Blink-induced optical caustic bifurcations

### 1. The phenomenon

After a blink, the corneal reflection can briefly wobble, stretch, split and settle.

The previous eye work treated the optical stack and equilibrium meniscus. The new phenomenon is the transient surface curvature of the deposited aqueous film.

A liquid height variation of less than one micron sounds visually irrelevant.

Its **second derivative** can nevertheless exceed the curvature of the entire cornea.

### 2. Core mathematical formulation

Model a small corneal patch using a lubrication film with an effectively tangentially immobilized upper interface,

\[
\frac{\partial h}{\partial t}
=
-\nabla_s\cdot
\left[
\frac{\gamma h^3}{12\mu}
\nabla_s\Delta_s h
\right].
\]

Use periodic boundary conditions for the initial local ridge experiment. A complete eye model would supply deposition and drainage conditions at the moving lid margins.

Let

\[
h(x,0)=h_0-A\cos kx.
\]

Linearization gives

\[
h(x,t)=h_0-Ae^{-\Gamma t}\cos kx,
\]

\[
\Gamma=\frac{\gamma h_0^3k^4}{12\mu}.
\]

Under a paraxial reflection model, the reflected angular coordinate is

\[
\beta(x,t)
=
2\left[
\frac{x}{R}-h_x(x,t)
\right].
\]

A reflection fold appears when

\[
\frac{\partial\beta}{\partial x}
=
2\left(\frac1R-h_{xx}\right)
=0.
\]

Define the dimensionless initial curvature ratio

\[
\mathcal K=RAk^2.
\]

If \(\mathcal K>1\), the reflection map folds. The critical lifetime is

\[
\boxed{
t_c=\frac{\log\mathcal K}{\Gamma}.
}
\]

The separation of the two fold points is

\[
\Delta x(t)=
\frac2k\cos^{-1}
\left(
\frac{e^{\Gamma t}}{\mathcal K}
\right).
\]

#### A two-mode nonlinear approximation

Retain the first nonlinear correction generated by the \(h^3\) mobility.

Set \(\epsilon=A/h_0\) and \(\tau=\Gamma t\). Then

\[
\frac h{h_0}
=
1-\epsilon e^{-\tau}\cos kx
-\frac{3\epsilon^2}{14}
\left(
e^{-2\tau}-e^{-16\tau}
\right)\cos2kx
+O(\epsilon^3).
\]

The optical perturbation can therefore be evaluated using two evolving amplitudes.

The camera measurement must include the finite shutter and pixel footprint:

\[
I_p=
\frac1{T|P|}
\int_{t_0}^{t_0+T}
\int_P
L_{\mathrm{env}}(\beta(x,t))
\,dx\,dt.
\]

This is essential. A spectacular instantaneous bifurcation can disappear in a real exposure.

### 3. Why this could be genuinely new

[Tear-film lubrication models](https://www.cambridge.org/core/journals/journal-of-fluid-mechanics/article/abs/model-problems-for-the-tear-film-in-a-blink-cycle-singleequation-models/6C15F568337F6A48B531AA8EBA99A4DD) and [moving-lid thin-film simulations](https://arxiv.org/abs/1704.01618) exist outside graphics. [EyeNeRF, TOG 2022](https://research.google/pubs/eyenerf-a-hybrid-representation-for-photorealistic-synthesis-animation-and-relighting-of-human-eyes/) addresses high-quality eye synthesis and relighting.

The proposed contribution is to derive a low-dimensional renderer for **the creation, motion and annihilation of post-blink reflection folds**, including the conditions under which a camera resolves them.

The relevant visual effect emerges through curvature. It is independent of the previous thin-film interference work.

### 4. Loft leverage

- The existing `eyelid_cornea` pass provides blink timing and lid motion.
- At reopening, deposit a small set of ridge modes in corneal coordinates.
- Evolve their amplitudes analytically.
- Perturb the optical surface normal in `gnm_face_unified.wgsl::fs_cornea_aaa`.
- Integrate the reflection over the actual shutter.

The first version requires only a few coefficients per eye.

### 5. One-day `f64` kill-test

Use the synthetic parameters

\[
\begin{aligned}
R&=7.8\,\mathrm{mm},&
h_0&=3\,\mu\mathrm m,\\
A&=0.4\,\mu\mathrm m,&
\lambda&=250\,\mu\mathrm m,\\
\gamma&=0.042\,\mathrm{N/m},&
\mu&=0.001\,\mathrm{Pa\,s}.
\end{aligned}
\]

The prediction is

\[
\mathcal K=1.97076,\qquad
\Gamma=37.7043\,\mathrm{s}^{-1}.
\]

**I solved the nonlinear one-dimensional PDE in memory using Fourier modes and exponential time differencing.**

| Model | Predicted fold lifetime |
|---|---:|
| Linear theory | 17.993 ms |
| Two-mode nonlinear approximation | **19.412 ms** |
| Eight-mode numerical reference | 19.70014 ms |
| Sixteen-mode numerical reference | 19.70012 ms |

The two-mode approximation misses the nonlinear lifetime by only 0.288 ms in this case.

For a centered \(0.25^\circ\) strip light, 40 µm box pixels and unit incoming radiance:

| Shutter | Central pixel | Adjacent pixel | Second adjacent pixel |
|---|---:|---:|---:|
| 1/120 s | 0.5532 | 0.0925 | **0.2584** |
| 1/60 s | 0.7697 | 0.4441 | 0.1414 |

The secondary peak survives the shorter shutter and disappears in the longer exposure.

**Full gate**

- Sweep \(A=0.1\)–\(0.7\,\mu\mathrm m\), wavelengths 150–500 µm and multiple source widths.
- Refined nonlinear Fourier reference with spatial and temporal convergence checks.
- Fold lifetime error below 5%.
- Exposure-integrated radiance RMSE below 0.02.
- Visible contrast above 0.05 after lens blur and sensor integration in at least 20% of a preregistered plausible lighting sweep.

**Kill it** if ordinary portrait framing and realistic lighting eliminate the effect. It may deserve a macro-eye mode instead of a universal character shader.

---

# 8. Passive acoustic transport through changing subvoxel apertures

### 1. The phenomenon

An Orc's tusk partially divides a lip opening. A creature almost seals its mouth. A human forms a bilabial consonant.

The visible opening can be far smaller than an acoustic FDTD cell.

Opening area alone is insufficient to describe acoustic transmission. The cross-sectional shape, wall boundary layers and connectivity can change the sound substantially.

The extraordinary opportunity is to derive **both optical coverage and a passive acoustic boundary operator from exactly the same subvoxel geometry**.

### 2. Core mathematical formulation

Consider a short throat of length \(L\), cross-section \(\Omega\), and incremental axial velocity \(u\).

Under the small-signal, fully developed viscous approximation,

\[
\partial_tu-\nu\Delta_\perp u
=
\frac{\Delta p}{\rho L},
\qquad u|_{\partial\Omega}=0.
\]

The observable volume flow is

\[
Q=\int_\Omega u\,dA.
\]

Let the orthonormal Dirichlet modes satisfy

\[
-\Delta_\perp\phi_n=\lambda_n\phi_n.
\]

Define

\[
b_n=
\frac1{\sqrt{\rho L}}
\int_\Omega\phi_n\,dA.
\]

The resulting state-space operator is

\[
\dot x=-\nu\Lambda x+b\Delta p,
\qquad
Q=b^\top x.
\]

Its admittance is

\[
\boxed{
Y(s)=\sum_n\frac{b_n^2}{s+\nu\lambda_n}.
}
\]

Every residue is nonnegative.

The stored kinetic energy satisfies

\[
E=\frac12x^\top x,
\qquad
\dot E=\Delta pQ-\nu x^\top\Lambda x.
\]

This gives a passive connection to Loft's acoustic solver.

#### The shared optical–acoustic exponent

Return to the opening geometry of Idea 1,

\[
h(x)=\left[d-\frac{\kappa x^2}{2}\right]_+.
\]

Its optical area scales as

\[
A_{\mathrm{opt}}
=
\frac43\sqrt{\frac2\kappa}d^{3/2}.
\]

In the slender-slit, steady viscous limit,

\[
Y(0)=
\frac1{12\mu L}\int h^3(x)\,dx.
\]

Integrating gives

\[
\boxed{
Y(0)
=
\frac{2}{35\mu L}
A_{\mathrm{opt}}d^2
\propto d^{7/2}.
}
\]

Reduce the opening height by a factor of ten.

- Optical area falls by \(31.62\times\).
- Steady acoustic conductance falls by \(3162\times\).

The same geometric contact has two dramatically different observable singularities.

#### Topology-changing passive state transfer

Reduce the acoustic modes to a small orthonormal rational Krylov basis.

When the throat changes geometry, transfer modal states through the physical intersection of the old and new domains:

\[
T_{ij}=
\int_{\Omega_{\mathrm{new}}\cap\Omega_{\mathrm{old}}}
\psi_i^{\mathrm{new}}\psi_j^{\mathrm{old}}\,dA.
\]

Then

\[
x_{\mathrm{new}}=Tx_{\mathrm{old}},
\qquad
\|T\|_2\le1.
\]

The inequality follows because restriction, zero extension and orthogonal projection are contractions.

A sealed aperture annihilates stored through-flow. Reopening cannot spontaneously create acoustic energy.

Moving-wall pumping requires a separate work term. The model above covers incremental leakage.

### 3. Why this could be genuinely new

[WaveBlender, SIGGRAPH Asia 2024](https://research.nvidia.com/labs/prl/xue2024waveblender/waveblender.pdf) addresses moving acoustic domains. [Power-balanced vocal apparatus simulation, 2025](https://www.frontiersin.org/journals/signal-processing/articles/10.3389/frsip.2025.1525198/full) develops passive voice synthesis. [diffTLM, NeurIPS 2026](https://echen01.github.io/vocal-tract/) reconstructs vocal-tract motion using differentiable acoustic simulation.

Viscous [slit impedance](https://www.mdpi.com/2624-599X/3/4/42) is also established.

The distinctive contribution would be a small, passive, **topology-changing subgrid acoustic operator driven by the renderer's resolved contact geometry**, including a provable connection between optical openings and acoustic leakage.

### 4. Loft leverage

`stdlib/audio/core/fdtd3d.wgsl` already exposes pressure midpoints, port weights and multiport flow injection.

The implementation can:

1. Extract the throat cross-section from the same lip/tusk geometry used for rendering.
2. Select or interpolate a reduced passive aperture model.
3. Read the pressure difference across the seal.
4. Update the acoustic states.
5. Inject equal and opposite volume flows into the two neighboring acoustic regions.

The corresponding ordinary voxel face must be disabled to avoid double-counting flow.

Six scalar states per aperture are inexpensive. The expensive part is bake-time model reduction and accurate geometry classification.

### 5. One-day `f64` kill-test

Use a rectangular throat of width \(w\) and height \(h\).

The exact modal admittance under the stated model is

\[
Y(s)=
\frac{64wh}{\pi^4\rho L}
\sum_{\substack{m,n>0\\m,n\ \mathrm{odd}}}
\frac{1}{
m^2n^2
\left[
s+\nu\pi^2
\left(
\frac{m^2}{w^2}+
\frac{n^2}{h^2}
\right)
\right]
}.
\]

**The adversarial geometry**

Start with a \(4\times0.2\) mm slit.

Insert three ideal zero-thickness, no-slip septa dividing it into four \(4\times0.05\) mm slits.

The frontal binary image is unchanged almost everywhere.

The steady rectangular-duct solution gives

\[
\boxed{
\frac{Y_{\mathrm{original}}(0)}
{4Y_{\mathrm{thin}}(0)}
=15.61885.
}
\]

I evaluated this ratio using the converged rectangular-duct series.

**Full gate**

- Fit at most six states per connected throat.
- Compare with the modal oracle over 80–4,000 Hz.
- Maximum magnitude error below 0.5 dB.
- Maximum phase error below \(3^\circ\).
- Split a steady throat, retain the divided configuration for 1 ms, then reunite it.
- Transient flow relative \(L_2\) error below 5% against full modal projection.
- Zero unforced energy gain above \(10^{-11}\) over 1,000 seal/reopening events.

**Kill it** if passive state transfer is excessively dissipative, or if the reduced model cannot represent narrow-throat frequency dependence economically.

This test deliberately excludes turbulent jets, nonlinear plosives and full moving-wall acoustics.

---

# Ruthless ranking — Top 3 ideas to cook next

Scores are my research judgments on a five-point scale. The product weights academic ceiling, Loft's visual payoff and near-term tractability equally.

| Rank | Direction | SIGGRAPH ceiling | Visual payoff | Tractability | Product |
|---:|---|---:|---:|---:|---:|
| **1** | **Certified micro-cavity transport** | 5 | 5 | 4 | **100** |
| **2** | **Pressure-driven vascular pumping** | 4 | 5 | 4 | **80** |
| **3** | **Rotational PDE control variates** | 5 | 3 | 5 | **75** |
| 4 | Certified visibility events | 5 | 4 | 3 | 60 |
| 5 | Conditional fiber geometry | 4 | 5 | 3 | 60 |
| 6 | Material transport through folds | 4 | 4 | 3 | 48 |
| 7 | Blink-induced reflection bifurcations | 4 | 2 | 5 | 40 |
| 8 | Passive acoustic apertures | 5 | 2 | 3 | 30 |

## #1 — Cook the cavity operator first

**Proposed paper title**

*Recolorable Microgeometry Transport with Certified Boundary-Operator Compression*

This directly attacks the missing \(R_{\mathrm{multi}}\) identified in T09. It applies to human pores, scars, deep folds, woven cloth, hammered bronze and fractured granite.

The pilot already demonstrates that a carefully allocated eight-state model can represent a deep diffuse groove within 1.59 percentage points.

The next decisive experiment is extending the certificate to three-dimensional cavities with directional aperture bins and spatially heterogeneous reflectance.

If that succeeds, Continuum gains a new physical capability with a clean mathematical guarantee.

## #2 — Cook vascular transport for the Vera hero

**Proposed paper title**

*Appearance from Transported Blood — Conservative Mechano-Optical Simulation of Animated Skin*

This is the strongest immediate character demonstration.

Render a single controlled sequence:

1. An Orc tusk presses against a cheek.
2. The jaw slides laterally.
3. The cheek compresses and blanches.
4. Pressure shifts toward one drainage route.
5. The jaw releases.
6. Color recovers through a spatially asymmetric wave.

Repeat with reversed jaw motion.

The geometry returns to the same position. The appearance retains the physical history of the action.

The decisive scientific contribution would be establishing that this directional history survives plausible physiological parameter ranges and photographic observation.

## #3 — Cook rotational control variates as a fundamental solver

**Proposed paper title**

*One Walk, Twelve Predictions — Symmetry-Centered Control Variates for Monte Carlo PDEs*

This is the idea I would give the strongest mathematical researcher.

It has:

- A short unbiasedness argument.
- An exact spectral variance decomposition.
- No differentiability requirement on the cache.
- No training requirement.
- A direct response to the earlier `online_nrc` failure.
- Preliminary variance reductions of approximately **22×–209×** against exact gradient control.

The next challenge is extending the theory to coefficient jumps, nonuniform exit distributions, coupled boundary conditions and realistic equal-time comparisons.

If the advantage survives, this could become a reusable numerical primitive throughout Loft.

---

## Final recommendation

Run those three investigations as independent one-day `f64` research sprints. Keep the remaining five as reserve papers with their adversarial fixtures already specified.

The deepest architectural opportunity is that all three use the same Loft philosophy:

**Preserve exactly the information needed to predict the next physical event, and make the error of everything discarded measurable.**

The cavity operator preserves exchange connectivity. The vascular model preserves transported state. The rotational estimator preserves stochastic symmetry.

These are capabilities that a small, programmable meta-engine can exploit exceptionally well.

Everything above was performed read-only. The numerical pilots were in-memory double-precision calculations. No repository files were changed, no GPU timings were inferred, and no production-rendering victories are claimed.