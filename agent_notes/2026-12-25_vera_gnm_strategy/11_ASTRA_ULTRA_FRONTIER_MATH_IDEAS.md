# Loft Character Engine — Eight Frontier Mathematics Bets

**Research direction — preserve the physical information that conventional character pipelines discard when they change representation.**

A hair groom becomes a collection of ribbons and loses the distribution of gaps between fibers. A volumetric lip becomes a displacement basis and loses the location of its contact forces. Compressed skin becomes a roughness coefficient and loses the distribution of its microscopic surface orientations.

Each of those losses has a mathematical remedy. Several are particularly well suited to Loft's architecture, where expensive offline calculations can produce compact operators evaluated by deterministic WGSL.

I read all eight requested references, checked the underlying experiment reports, examined the native close-ups, and investigated the partner team's newer results in `~/git/skyrim_max`.

I also ran lightweight numerical diagnostics against the rebuilt groom tables and BioSkin reference grid. **The new measurements materially change which experiments I would fund first.**

The proposals below are original research hypotheses assembled from established mathematical tools. I distinguish inherited techniques from the proposed contributions. I would consider several credible paper directions, subject to experiments and a more exhaustive novelty review.

---

# 0. Three discoveries that change the research agenda

## A. Hair has a measurable missing-information problem

The [unified hair shader](out/aaa_hero_unified/gnm_hair_solid.wgsl) evaluates physical strand coverage and promotes fragments above 0.5 to opaque geometry.

At the human portrait focal plane,

\[
p=\frac{2(168\text{ mm})}{1024}
=0.328125\text{ mm/pixel}
\]

A physical 70 µm strand therefore has maximum coverage

\[
\alpha_{\max}=\frac{0.070}{0.328125}=0.2133.
\]

Even a perfectly centered strand cannot enter the opaque pass. At 2048² its focal-plane maximum is still only 0.427.

Eight independent layers at maximum coverage would leave

\[
T_8=(1-0.2133)^8=14.67\%
\]

of the background visible. Twenty would leave approximately 0.82%.

This immediately establishes why a front-eight-fragment implementation needs a credible representation of the remaining fibers.

### New measurement — projected fiber area

I evaluated all 720,000 segments per groom using the rebuilt partner tables, whose verification records match the unified groom manifest. I retained the existing centerlines and taper, normalized roots to 70 µm and lashes to 50 µm, and measured projected ribbon area before overlap and occlusion.

| Metric | Human | Orc |
|---|---:|---:|
| Existing projected area | 1,827,430 px² | 3,561,142 px² |
| Physical-width projected area | 622,109 px² | 932,602 px² |
| Remaining area | **34.04%** | **26.19%** |
| Maximum physical-width CP coverage | 0.238 | 0.228 |
| CPs capable of reaching 0.5 | **0 / 768,000** | **0 / 768,000** |
| Equivalent fiber population preserving projected area by group | ~141,200 | ~174,400 |

The equivalent populations are optical-area estimates. They do not guarantee equivalent appearance or prescribe biological hair counts.

### New measurement — the gaps have direction

I then performed a separate geometric coverage calculation on a 176 × 80 pixel human crown crop, using 901,120 deterministic subpixel samples, projected tapered strips and opaque face depth.

| Crown diagnostic | Current widths | 70 µm |
|---|---:|---:|
| Mean number of intersecting strips | 3.951 | 1.350 |
| Actual uncovered fraction | 6.64% | **33.90%** |
| Global homogeneous Beer estimate | 1.92% | 25.91% |
| Local 8×8-pixel Beer estimate | 7.11% | **33.86%** |
| Two rays both clear, 0.25 px horizontal separation | 3.08% | **13.92%** |
| Two rays both clear, 0.25 px vertical separation | 5.51% | **27.42%** |

These are geometric rest-pose diagnostics. They exclude shading, animation, end caps and the shader's coverage floor.

The important result is that **local density predicts mean transmission surprisingly well, while entirely missing the directional structure of the gaps.**

That gives us a much better research target than simply increasing sample count.

## B. The volumetric lip problem contains mathematically impossible constraints

The newer [partner flesh report](../skyrim_max/frontier/14_LIP_FLESH.md) contains 15 completed volumetric cases across five identities.

| Gate | Partner volumetric result |
|---|---:|
| Contact within 0.15 mm | 12/15 |
| Volume within 1% | 7/15 |
| Pucker volume within 1% | 0/5 |
| No inverted tetrahedra | **0/15** |
| Converged before 250 iterations | 0/15 |

I aggregated the underlying `lips-run6` logs.

- **294** inverted tetrahedra across the 15 runs.
- **233** touched at least one held vertex.
- **14** had all four vertices held.
- **10 of 15 cases contained an inverted tetrahedron with every vertex fixed.**

No constitutive model, iteration count or convergence accelerator can repair the orientation of a tetrahedron whose four vertices are prescribed in an inverted configuration.

There is also a major discrepancy hidden inside Loft's successful live contact results. The [lane02 GPU report](out/gnm_wave2/lane02_gpu_contact_stack/REPORT.md) records the following.

| Pose | Tusk penetration after repair | Mouth fold p98 before → after |
|---|---:|---:|
| Orc snarl | 0.0000 mm | 41.82° → **61.98°** |
| Orc blink | 0.0000 mm | 17.45° → **33.04°** |
| Orc snarl-blink | 0.0000 mm | 40.93° → **62.51°** |

Zero vertex penetration is an insufficient objective. Orientation feasibility, contact forces and the preservation of flesh volume should become first-class quantities.

## C. Skin inversion can be accurate in RGB while being fundamentally ambiguous

[Lane08](out/gnm_wave2/lane08_bioskin_inversion/REPORT.md) reports excellent RGB reconstruction alongside a conditioning problem.

| Measurement | Fair | Dark |
|---|---:|---:|
| Median Jacobian condition number | 60.71 | 4,126.77 |
| RGB sensitivity to one percentage point of blood | 0.06650 | 0.00098 |
| Near/far appearance drift in the microgeometry experiment | 0.82% | **12.97%** |

I independently checked the partner's 33×17 BioSkinRGB decoder grid. At melanin \(m=0.29924\), changing the blood parameter across almost its entire available range, from 0.002 to 0.026, changes linear RGB by only

\[
\|\Delta R\|_2=0.002025.
\]

That is below the 0.004 noise scale used in lane08.

The invisible ambiguity becomes important when a subsequent story edit changes the optical conditions. Idea 8 turns that limitation into a useful mathematical guarantee.

---

## Engineering assumptions for all eight bets

I recomputed the medians from the 60 timed frames in [profile_gpu_v2.json](out/aaa_hero_unified/profile_gpu_v2.json).

| Existing pass | M4 Metal p50 |
|---|---:|
| Comb | 3.70 ms |
| Hair shadow | 6.68 ms |
| Hair solid | 13.39 ms |
| Hair fringe | 9.18 ms |
| Actor | 5.81 ms |
| Expose | 0.81 ms |
| **Whole frame** | **37.56 ms** |

Whole-frame nearest-rank p95 was 44.32 ms. This run was **contended**. Individual pass spans can overlap.

All proposed timings below are engineering estimates for a 1024² hero, derived from work counts and assumed effective throughput. They are unmeasured. The prototype gates require new matched, exclusive M4 measurements.

Every design uses authored WGSL, Loft schedules and offline tables, with **zero changes to `crates/`** and at most eight storage buffers per pass.

---

# 1. Analytic projected visibility of entire hair locks

**Highest immediate visual and performance upside.**

### The bottleneck

A groom contains enormous geometric redundancy. The human scalp already has 26,000 strands organized around 160 macro-guides.

The renderer destroys most of that redundancy by expanding every strand into fifteen segments and submitting 4.32 million vertices in each of three passes.

Simply reducing short hair to four control points leaves 456,000 human segments, a maximum geometric reduction of only 1.58×.

Recent work has already demonstrated aggregated hair scattering and cluster-based strand LOD. [Huang et al., EGSR 2025](https://kuiwuchn.github.io/hairlod.html) is especially relevant.

**My proposed contribution is to represent a lock by the directional geometry of its visible holes, with an analytic pixel integral.**

### Mathematical formulation

Represent a short section of a lock by a centerline \(c(s)\), a parallel-transported orthonormal frame \(E(s)\in\mathbb R^{3\times2}\), and microscopic fiber offsets \(q_j(s)\).

\[
x_j(s)=c(s)+E(s)q_j(s)
\]

For viewing direction \(v\) and lock tangent \(t\), define the transverse image axis

\[
b=\frac{v\times t}{\|v\times t\|}.
\]

For a locally parallel bundle, fiber \(j\) covers the interval

\[
I_j(\theta)=[b^\top E q_j-r_j,\ b^\top E q_j+r_j].
\]

The exact geometric opacity function is

\[
M_\theta(u)=\mathbf1_{\cup_j I_j(\theta)}(u).
\]

This retains every microscopic hole, including overlaps and correlated fibers.

Now store its **second antiderivative**

\[
H_\theta(u)=\int_{-\infty}^{u}(u-z)M_\theta(z)\,dz.
\]

For a merged set of disjoint occupied intervals \([l_j,r_j]\),

\[
H_\theta(u)=\frac12\sum_j
\left[(u-l_j)_+^2-(u-r_j)_+^2\right].
\]

The local coordinate over any pixel is approximately affine,

\[
u(x,y)=u_0+ax+by,\qquad (x,y)\in[-1/2,1/2]^2.
\]

Its integrated opacity is exactly

\[
\boxed{
\alpha=
\frac{
H(u_{++})-H(u_{+-})-H(u_{-+})+H(u_{--})
}{ab}
}
\]

where \(u_{\pm\pm}=u_0\pm a/2\pm b/2\).

When one derivative vanishes, use the corresponding first-antiderivative limit. When both vanish, evaluate the local mask.

**The cost of integrating a 64-fiber cross-section is four function evaluations, independent of fiber count.**

The local approximation assumes straight, nearly parallel sections with slow longitudinal variation. Split sections when projected tangent or taper variation exceeds tolerance.

### Preserving correlations between locks

Ordinary alpha compositing assumes independent subpixel coverage. Instead, compute the same integral over four pixel quadrants.

For quadrant \(k\),

\[
T_k=\prod_{\ell}(1-\alpha_{\ell k}),
\qquad
T=\frac14\sum_{k=1}^{4}T_k.
\]

These four accumulators retain coarse coverage correlations between locks. Within each lock, its measured interval union retains the fine correlations exactly before table approximation.

Use the nine shared quadrant corners to evaluate the second differences efficiently.

### Loft GPU implementation

- Offline cluster the groom into approximately 4,096 locally coherent locks.
- Create a codebook of 256 normalized cross-sections.
- Store 32 viewing azimuths × 128 transverse samples of the primitives.
- Use a common scale, orientation and longitudinal coordinate for each section.
- Keep lashes, exceptional flyaways and highly divergent sections explicit.
- Bin sections into 8×8 tiles using deterministic prefix scans, then resolve in stable depth order.
- Use the same geometric representation in the light projection.

A two-channel f32 primitive table occupies **8 MiB**.

| Pass | Storage buffers |
|---|---:|
| Deform lock guides | 6 |
| Project and bin | 4–5 |
| Resolve lock visibility | 6–7 |
| Explicit fiber exceptions | ≤7 |

**Estimated M4 cost:** 3.5–6.5 ms for guide deformation, geometric visibility and shadows, assuming roughly 2–3 million accepted tile-pixel section evaluations. Inter-lock depth crossings are the principal performance risk.

### 48-hour falsifier

Build only the human crown, eyebrow and beard regions first.

Compare against deterministic supersampled physical-width microgeometry using the same expanded fiber population. Sweep portrait to hairline close-up and translate the camera by 1/32 pixel per frame.

**Kill if any occur**

- Mean absolute coverage error exceeds 0.025.
- Directional two-ray gap error exceeds 0.025 at separations 0.125, 0.25, 0.5 and 1 pixel.
- Motion-compensated temporal luminance error exceeds 1.5% of reference mean luminance.
- More than 15% of full microgeometry must remain explicit.
- Geometric visibility and shadows exceed 6.5 ms p50.

**Paper opportunity:** analytic antialiasing of correlated fiber aggregates using directional integrated visibility.

---

# 2. Inverse grooming from correlated empty space

**Cross-domain bridge — stochastic geometry and poroelastic material characterization.**

### The bottleneck

The partner team already tested four thinner, independently wavy fibers per source strand. Their visual assessment changed little.

That is consistent with our new measurement. A groom can reproduce average opacity while maintaining completely artificial root arrangements, straight beard boundaries and correlated channels between fibers.

The actual thing an artist wants to control is frequently **where light and background can penetrate the hair**.

### Mathematical formulation

Choose a library of candidate microscopic bundle shapes \(k\), including clumped, splayed, curled, gravity-draped, tapered and sparse boundary fibers.

For a projected ray \(r\), let

\[
p_k(r)=P(\text{one bundle of family }k\text{ intersects }r).
\]

Let \(p_k(r,s)\) be the probability that the same bundle intersects both rays.

Model the number of bundles of each family as independent Poisson populations with intensity \(\lambda_k\). The Boolean-model void probability gives

\[
-\log T(r)=\sum_k\lambda_k p_k(r).
\]

For two rays,

\[
-\log T(r,s)
=\sum_k\lambda_k
[p_k(r)+p_k(s)-p_k(r,s)].
\]

Subtracting yields the important identity

\[
\boxed{
\log\frac{T(r,s)}{T(r)T(s)}
=\sum_k\lambda_k p_k(r,s)
}
\]

The right side is linear in the unknown population.

Consequently, an apparently difficult inverse-rendering problem becomes a nonnegative least-squares problem.

\[
\min_{\lambda\ge0}
\|W(A\lambda-y)\|_2^2+
\beta\|L\lambda\|_2^2+
\eta\sum_k\lambda_k
\]

Here:

- \(y\) contains desired log-transmission and two-ray log-correlations.
- \(A\) contains precomputed single-bundle intersection probabilities.
- \(L\) regularizes neighboring scalp patches.
- The final term prices geometry and discourages unnecessary density.

Constrain candidate roots to valid follicles and prohibit them in the analytic scar core.

The inherited ingredient is the capacity functional of random closed sets, described in [stochastic geometry](https://ir.cwi.nl/pub/10617/10617D.pdf). The proposed application is to **invert directional void correlations into an editable optical groom**.

### Why it works

Mean transmission sets how much background survives. The second statistic controls the apparent fineness, clumping, preferred direction and size of the gaps.

Two grooms with identical mean opacity can have dramatically different silhouettes and movement. They become distinguishable under this objective.

A scar can remove follicles while letting the remaining bundles bend or part around the wound. A beard can preserve its interior density while transitioning to individual hairs across a soft boundary.

### Loft implementation

Perform the optimization offline. Use deterministic quadrature over candidate offsets and orientations to populate \(A\).

Convert the optimized counts into fixed strand configurations using stratified placement and deterministic local swaps that reduce the final measured visibility error.

Runtime data consists of lock family, cross-section scale, orientation, population, curl parameters and ordinary triangle-bound roots.

**Storage:** 4–6 buffers.  
**M4 cost:** approximately 0.03–0.12 ms incremental guide evaluation, with visibility handled by Idea 1.

### 48-hour falsifier

Use three independently authored high-density reference patches with distinct clumping. Fit on three views and hold out five additional views.

Compare:

1. Density-only fitting.
2. Density plus directional pair statistics.
3. Equal-cost explicit procedural copies.

**Kill if**

- Pair-statistic fitting fails to reduce held-out directional gap error by at least 40% relative to density-only fitting.
- Mean opacity error exceeds two percentage points.
- The optimized boundary introduces new hard strips, visible density discontinuities or scar-root violations.
- Required bundle count exceeds the first method's geometry budget.

The strongest test is whether the solver recovers a convincing sparse hairline without any manually authored hairline opacity fade.

---

# 3. Non-exponential multiple scattering from measured fiber free paths

**Cross-domain bridge — neutron transport and renewal theory.**

### The bottleneck

The existing hair shader has a strong single-fiber scattering implementation. Its aggregate shadow model remains much simpler.

\[
T_{\rm current}
=\exp[-92\,\Delta z(1-\sqrt C)].
\]

A single nearest hair depth supplies \(\Delta z\). The model cannot distinguish an empty gap behind the first fiber from another twenty dense layers.

More importantly, a photon arriving from outside a clump sees a different distribution of available travel distances from a photon that has just scattered off a fiber.

### Mathematical formulation

Let \(X_c(s,\omega)\) denote the survival probability of the free path starting immediately after a collision.

Let \(X_u(s,\omega)\) denote the corresponding survival function from an uncorrelated position in the void.

For a stationary renewal process along the ray,

\[
X_u(s)=
\frac{\int_s^\infty X_c(t)\,dt}
{\int_0^\infty X_c(t)\,dt}.
\]

Therefore,

\[
\boxed{X_c(s)=\frac{X_u'(s)}{X_u'(0)}}
\]

This is the reciprocal non-exponential transport relation developed by [d'Eon](https://arxiv.org/abs/1803.03259). Related foundations are in [Bitterli et al.](https://studios.disneyresearch.com/2018/11/27/a-radiative-transfer-framework-for-non-exponential-media/).

Approximate the measured uncorrelated survival by a positive two-scale mixture,

\[
X_u(s)=w e^{-\mu_1s}+(1-w)e^{-\mu_2s}.
\]

Then the collision-conditioned survival becomes

\[
X_c(s)=
\frac{w\mu_1e^{-\mu_1s}+
(1-w)\mu_2e^{-\mu_2s}}
{w\mu_1+(1-w)\mu_2}.
\]

A numerical example demonstrates the size of the effect. For \(w=0.5\), \(\mu_1=0.2\), \(\mu_2=2\) and \(s=1\),

| Model | Survival |
|---|---:|
| External ray | 0.4770 |
| Previously scattered ray | 0.1975 |
| Single exponential using mean rate | 0.3329 |

One exponential cannot reproduce both populations.

### Construct the lock scattering operator

Discretize each lock into four optical-depth zones and eight angular flux bins.

Using the existing [hair_marschner.wgsl](stdlib/materials/hair_marschner.wgsl), integrate the single-fiber kernel into a nonnegative scattering matrix \(S_\lambda\) for each wavelength band.

Define:

- \(B\), mapping external incident light to first collisions using \(X_u\).
- \(G\), mapping scattered flux to subsequent collisions using \(X_c\).
- \(E\), mapping scattered flux to escaping directions.
- \(D\), direct unscattered transmission.

The complete finite-state transport solution is

\[
\boxed{
R_\lambda=D+
E S_\lambda(I-GS_\lambda)^{-1}B
}
\]

because

\[
(I-GS)^{-1}=I+GS+(GS)^2+\cdots.
\]

The inverse sums arbitrarily many scattering events. Bake it offline.

Use projected-flux weights, enforce nonnegative transition probabilities, and require every input column to partition into absorption, escape and further scattering. Reject tables with spectral radius \(\rho(GS)\ge1\).

The proposed contribution is the coupling of **measured lock-gap statistics, collision-conditioned propagation and an energy-audited aggregate fiber scattering operator**.

### Loft implementation

Bake a compressed six-band response indexed by optical thickness, packing heterogeneity, pigment and projected incident/view angles.

Perform the expensive angular quadrature and matrix inversions offline. Reconstruct RGB after spectral illumination integration.

Use only the aggregate scattered component for lock shading. The geometric visibility calculation owns unscattered camera transmission, preventing double attenuation.

**Storage:** 5–7 buffers per pass, including the response table.  
**M4 estimate:** 0.6–1.5 ms at 100–250k visible lock shading evaluations.

### 48-hour falsifier

Use chestnut, espresso, gray and pale-blond synthetic locks. Test front, raking and transmitted illumination at five optical thicknesses.

Generate an offline micro-cylinder reference using the same single-fiber model.

**Kill if**

- The two-scale model fails to reduce held-out RGB radiance RMSE by 30% against a calibrated single-exponential closure.
- Backlit integrated flux error exceeds 8%.
- White-furnace energy discrepancy exceeds 2%.
- The tables require more than 32 MiB or exceed 1.5 ms.

The most valuable positive result would be improved translucent edges and internal blonde scattering without sacrificing dense black hair.

---

# 4. Moving, incompressible contact response kernels

**My strongest immediate non-human mechanics bet.**

### The bottleneck

Wave 1's [exp04](out/gnm_frontier_12/exp04_distill/REPORT.md) contains a particularly revealing result.

| Predictor | Unseen \(R^2\) | Penetration reduction |
|---|---:|---:|
| Bilinear ridge | 0.6851 | 48.91% |
| Product RBF | 0.7498 | 42.91% |
| Rank-16 projection oracle | 0.9033 | 73.80% |
| Full repair | 1.0000 | 97.28% |

The measurements support a moving-contact representation problem, although they do not establish a formal Kolmogorov-width lower bound.

A translating localized response is an exceptionally expensive thing to encode in a fixed linear basis. [Shifted POD](https://arxiv.org/abs/1512.01985) addresses this phenomenon in transport-dominated systems, and [recent contact reduction work](https://arxiv.org/abs/2406.11461) identifies a related difficulty with moving contact pressures.

### Mathematical formulation

Retain the existing rank-16 predictor for broad motion and carry the high-frequency part with the actual contact.

For canonical volumetric coordinates \(X\), define a matrix-valued kernel

\[
K_0(X,Y)=
\left(\nabla\nabla^\top-I\Delta\right)
\phi(\|X-Y\|).
\]

For a Gaussian potential with scale \(\ell\), one convenient normalized form is

\[
\boxed{
K_0(X,Y)=
\frac12e^{-\|q\|^2/2}
\left[(2-\|q\|^2)I+qq^\top\right],
\quad q=\frac{X-Y}{\ell}
}
\]

Its columns are divergence-free because

\[
\nabla\cdot K_0
=\nabla\Delta\phi-\nabla\Delta\phi=0.
\]

Thus a force applied at the tusk generates displacement around the contact with compensating lateral motion.

### Transport it through arbitrary creature morphology

Let \(\chi\) be an orientation-preserving volumetric warp from canonical flesh to the creature's current configuration.

\[
F=D\chi,\qquad J=\det F,\qquad A=\frac{F}{J}.
\]

Use the contravariant Piola transformation,

\[
\boxed{
K_\chi(x,y)=A(X)K_0(X,Y)A(Y)^\top
}
\]

with \(x=\chi(X)\), \(y=\chi(Y)\).

The Piola identity preserves divergence in the transformed coordinates. The transpose on the force side preserves the corresponding work pairing.

This borrows an important structure from [mixed finite-element methods](https://jschoeberl.github.io/iFEM/secondorder/finiteelements.html). Its use here would let a single canonical response move through elongated Orc jaws, thick Troll lips and stretched snouts.

A positive-Jacobian volumetric map is required. The existing surface tangent frame alone is insufficient.

### Solve for forces, not the residual displacement

Let \(g_a\) be the signed gap at candidate contact \(a\), with outward unit normal \(n_a\).

Construct the contact compliance matrix

\[
W_{ab}=n_a^\top K_\chi(x_a,x_b)n_b.
\]

Solve

\[
\lambda^\star=
\arg\min_{\lambda\ge0}
\left(
\frac12\lambda^\top(W+\epsilon I)\lambda+
g^\top\lambda
\right).
\]

Then

\[
u(x)=\sum_a K_\chi(x,x_a)n_a\lambda_a^\star.
\]

For lip-on-lip constraints, use opposite signed loads on the paired surfaces. For multiple teeth, fangs and tusks, place all constraints into the same system.

This automatically couples neighboring contacts. A pair of closely spaced fangs will generate interacting bulges instead of independent spikes.

The kernel preserves infinitesimal incompressibility. Finite deformation requires small updates and determinant monitoring or Idea 5.

### Loft implementation

1. Find candidate contacts in deterministic vertex/triangle order.
2. Select up to 16 spatially separated deepest witnesses.
3. Assemble a 16×16 matrix within a workgroup.
4. Run 8–16 fixed projected iterations.
5. Gather the resulting pressure response over approximately 1,807 active vertices.
6. Recheck contact, retaining the existing analytic safety guard.

The main gather contains only \(1807\times16=28,912\) kernel evaluations.

**Storage:** 5–7 buffers per pass.  
**M4 estimate:** 0.12–0.35 ms incremental.

### 48-hour falsifier

Reuse exactly `orc_15` through `orc_19`, all six expressions, including the difficult 24.6 mm, 20.8°-splay Orc.

Compare against the existing RBF, a contact-weighted fixed-basis solve and the moving kernel. This isolates the representation advantage from a better loss function.

**Kill if**

- Pre-guard penetration-sum reduction is below 90%.
- Post-guard sampled triangle-interior penetration exceeds 0.05 mm.
- Matched-mesh mouth fold p98 worsens by more than 3° relative to transferred motion.
- Any new contact-collar inversion appears.
- Time exceeds 0.35 ms.

A particularly good result would be making the final clamp almost inactive while matching lane09's smoothness on its refined geometry.

---

# 5. Finite-strain volume preservation through directional determinant constraints

**The deepest mechanics opportunity. Potentially an independent numerical-methods paper.**

### The bottleneck

The partner's 64k-tetrahedron solver spends 250 iterations per case, misses every pucker volume target and produces inverted tetrahedra in every case.

There is a special algebraic property of tetrahedral elasticity that we can exploit.

Although the determinant is cubic in the complete deformation gradient, **it is affine in an entire displacement update when that update is restricted to one common spatial direction.**

### Mathematical formulation

For tetrahedron \(e\),

\[
F_e=D_sD_m^{-1}.
\]

Choose a world-space unit direction \(d\). Permit every free node to move by its own scalar amount \(q_i\) along that common direction,

\[
x_i'=x_i+dq_i.
\]

For the tetrahedron,

\[
F'_e=F_e+d(\nabla_Xq_e)^\top.
\]

The determinant lemma gives the exact finite-step identity

\[
\boxed{
J'_e=J_e+
d^\top\operatorname{cof}(F_e)\nabla_Xq_e
}
\]

with no discarded quadratic or cubic terms.

Define row \(B_e(d)\) so that

\[
J'_e=J_e+B_e(d)q.
\]

Then every tetrahedron orientation constraint is linear:

\[
B_e(d)q\ge J_{\min}-J_e.
\]

For any material patch \(P\), its exact volume constraint is also linear:

\[
\sum_{e\in P}V_e^0B_e(d)q
=
V_P^\star-\sum_{e\in P}V_e^0J_e.
\]

A feasible update preserves patch volume exactly and keeps every constrained tetrahedron positively oriented.

### Add the orbicularis muscle

Let \(a_e\) be the material circumferential direction and \(s_e\) its desired active shortening.

Define an isochoric active-strain tensor

\[
A_e=
s_ea_ea_e^\top+
s_e^{-1/2}(I-a_ea_e^\top).
\]

Its determinant is exactly one.

Use an elastic energy

\[
E_e=
\frac{\mu_e}{2}
\left(\|F_eA_e^{-1}\|_F^2-3\right)
-\mu_e\log J_e+
\frac{\kappa_e}{2}(J_e-1)^2.
\]

For each directional update, this is convex over \(J_e>0\). The quadratic term is convex, and the logarithmic barrier is applied to an affine function.

Each subproblem is therefore a constrained convex minimization with contact half-spaces and material volume constraints.

Alternate directions drawn from the anatomical jaw frame and the principal contact normal. Recompute normals and deformation gradients between updates.

### Eliminate impossible boundary conditions first

Create the set of inverted or near-inverted all-held cells,

\[
\mathcal B=\{e:J_e<J_{\min},\ e\subseteq H\}.
\]

Let \(z_i\in\{0,1\}\) indicate release of an approximate flesh attachment. Solve the small weighted covering problem

\[
\min_z\sum_i c_i z_i,
\qquad
\sum_{i\in e}z_i\ge1,\quad e\in\mathcal B.
\]

True rigid structure remains prescribed. Release only approximate anchor constraints and replace them with compliant attachments. Any completely rigid, inconsistent cell requires correction of the embedding itself.

This addresses a measured failure that increased stiffness cannot fix.

### Why this is promising

Conventional volume penalties can reduce total error while permitting catastrophic local orientation failures.

Directional updates create an explicit feasible region for each finite step. They also avoid the need to differentiate through an elaborate learned solver.

The inherited ingredients include determinant identities, active-strain mechanics and [locally injective deformation](https://igl.ethz.ch/projects/LIM/LIM-2013-schueller.pdf). The proposed numerical method combines common-direction updates, exact patchwise volume constraints and prospective anchor-feasibility analysis.

It may suffer directional locking. That is the principal falsifier.

### Loft implementation

First implement as an offline physics teacher.

- Precompute rest gradients, patch membership and attachment masks.
- Assemble directional Hessian and determinant constraints in parallel.
- Use deterministic gather operations over vertex–tetrahedron incidence.
- Start from the feasible rest configuration and advance pose targets through continuation.
- Export surface residuals and contact responses to the live system.

Use independent material patches for upper lip, lower lip, left/right commissures and cheek transition. Avoid imposing one equality per tetrahedron on linear elements, which risks volumetric locking.

**Storage:** 6–8 buffers per pass.  
**M4 estimate:** 8–30 ms for a reduced 4k–8k-tet interactive prototype with fixed solver iterations. Production offline solves may take substantially longer. A baked surface residual would cost approximately 0.05–0.12 ms to evaluate.

The current `DrapeBasis.bin` path targets exterior skin and is gated on tusks. Supporting inner lips and human faces requires new metadata and a separate pass.

### 48-hour falsifier

Use the partner's existing `lip_flesh.npz`, `lip_pairs.npz` and 15-case evaluation.

Test four variants:

- Existing solver.
- Existing solver with anchor feasibility repair.
- Directional solver with volume constraints.
- Directional solver with active ring and contact.

**Kill the approach if**

- Any all-held inverted cell survives the feasibility preprocessing.
- Any final tetrahedron has \(J\le0\).
- More than one case exceeds 1% patch volume error.
- Contact exceeds 0.15 mm in more than one case.
- Mouth opening misses by over 1 mm.
- Directional locking prevents convergence in 30 directional sweeps.

One important correction to the earlier strategy is that 20% thickness compression implies a 25% increase in **lateral area**. Equal lateral expansion would produce approximately 11.8% extension in each direction. The direction of bulging must emerge from anatomy and boundary conditions.

---

# 6. Wrinkles as unresolved optical distributions with exact arclength

**The skin idea I would prototype immediately.**

### The bottleneck

The unified rig reduces expression geometry to a scalar compression signal,

\[
s=5.2\,\operatorname{mean}_j
\left[\frac{l_j^0-l_j}{l_j^0}\right]_+.
\]

The face shader then boosts Gabor relief and adds \(0.10s\) to blood.

The partner's newer work has already introduced directional compression and proposed conserving spare wrinkle length through slope variance. Loft's Continuum system already transports first and second slope moments.

Those are valuable foundations. The next missing quantity is the **non-Gaussian distribution of wrinkle slopes inside the pixel**.

A sinusoidal wrinkle has many slopes near its extrema. A Gaussian roughness lobe with the same variance produces materially different highlights.

### Step 1 — Recover the true surface metric

For rest and deformed geometry parameterized by UDIM coordinates,

\[
G_0=(D_uX)^\top D_uX,\qquad
G=(D_ux)^\top D_ux.
\]

Use the full metric rather than the scalar atlas scale.

Construct an integrable anatomical phase field \(\phi\) offline,

\[
\min_\phi
\int_{\mathcal S}
\left\|
\nabla_{\mathcal S}\phi-
\frac{2\pi}{\lambda_0}n_L
\right\|^2dA,
\]

where \(n_L\) is the oriented direction across the Langer creases. Treat line-field singularities using separate patches and faded boundaries.

A scalar phase field prevents the texture-coordinate swimming introduced by applying a spatially changing rotation directly to UV positions.

### Step 2 — Solve the exact wrinkle amplitude

In a local physical coordinate \(s\),

\[
h(s)=A\sin(ks+\phi_0).
\]

Let \(q=Ak\). The exact arclength ratio is

\[
\Lambda(q)=
\frac1{2\pi}\int_0^{2\pi}
\sqrt{1+q^2\cos^2\theta}\,d\theta.
\]

Set

\[
\Lambda(q)=1+\epsilon_{\rm stored}.
\]

Use a scalar precomputed inverse table. The stored excess arclength is determined by directional compression beyond a buckling threshold and an authored fraction of strain allocated to relief.

Define

\[
k=\sqrt{\nabla_u\phi^\top G^{-1}\nabla_u\phi},
\qquad
A=q/k.
\]

I evaluated the arclength integral numerically.

| Stored excess length | Peak slope \(q\) | Amplitude at 2 mm wavelength |
|---|---:|---:|
| 2% | 0.285 | 90.7 µm |
| 5% | 0.455 | 145.0 µm |
| 10% | 0.655 | 208.6 µm |
| 25% | 1.087 | 346.0 µm |

This makes wrinkle amplitude a physical output of deformation.

### Step 3 — Integrate the actual highlight distribution

For an unresolved sinusoidal wrinkle, the slope \(\xi=q\cos\theta\) follows the arcsine distribution

\[
p(\xi)=\frac{1}{\pi\sqrt{q^2-\xi^2}}.
\]

The effective BRDF is

\[
\boxed{
\bar f=
\frac1{2\pi}
\int_0^{2\pi}
f_{\rm skin}\left(
\operatorname{normalize}(N-q\cos\theta\,b)
\right)d\theta
}
\]

where \(b\) is the physical direction across the wrinkle.

This can be evaluated with a small quadrature. Even more interestingly, the same expression extends continuously to partially resolved wrinkles.

For a pixel with affine phase

\[
\theta(x,y)=\theta_0+ax+by,
\]

its harmonic moments are

\[
M_n=
e^{in\theta_0}
\operatorname{sinc}(na/2)
\operatorname{sinc}(nb/2).
\]

The first three slope moments follow exactly,

\[
m_1=q\Re M_1,
\]

\[
m_2=\frac{q^2}{2}(1+\Re M_2),
\]

\[
m_3=\frac{q^3}{4}(3\Re M_1+\Re M_3).
\]

Construct a two-node Gaussian quadrature from the eigenvalues and first-component weights of

\[
J=
\begin{pmatrix}
m_1 & \sqrt{v}\\
\sqrt{v}&
\frac{m_3-2m_1m_2+m_1^3}{v}
\end{pmatrix},
\qquad v=m_2-m_1^2.
\]

At negligible variance, use the resolved slope directly.

The quadrature integrates every cubic function of slope exactly. It approximates the actual nonlinear specular response, which must be tested against supersampling.

This extends [frequency-domain normal filtering](https://www.cs.columbia.edu/cg/normalmap/) and [measured skin microstructure deformation](https://vgl.ict.usc.edu/Research/SkinStretch/) with finite-strain arclength and continuous, phase-aware optical integration.

### Loft implementation

- Compute \(G_0,G\) using existing interpolated rest position, live position and UV derivatives.
- Bake the anatomical phase into atlas or vertex data.
- Evaluate a 256-entry arclength inversion LUT.
- Evaluate two displaced specular responses per active wrinkle band.
- Keep the existing irradiance-only SSS path.
- Remove the corresponding heuristic lost-variance contribution to prevent double counting.

The actor pass already has eight storage bindings. Pack phase data into the existing atlas and retain that count.

**Estimated M4 cost:** +0.35–0.90 ms for one active wrinkle band, with optional three-node quadrature in close-ups.

### 48-hour falsifier

Test forehead, crow's feet, cheek, philtrum and scar margin under uniform stretch, compression, shear and smile. Compare fair and dark skin under the three current light rigs.

Use 64-phase integrated shading and explicit displaced geometry as references.

**Kill if**

- Arclength error exceeds 0.5%.
- Smooth camera zoom produces over 3% mean-luminance drift on dark skin.
- Highlight-profile RMSE fails to improve by 25% against matched slope-variance roughness.
- Pure rigid head rotations activate wrinkles.
- Incremental cost exceeds 1 ms.

**The signature visual prediction is a moving, splitting highlight on compressed skin that survives zooming without becoming painted noise or wax.**

---

# 7. Conserved dermal blood redistribution driven by contact forces

**Cross-domain bridge — nonequilibrium thermodynamics and resistor networks.**

### The bottleneck

The existing shader immediately increases blood with compression. The same sign is applied whether the character smiles, presses their lips together or pushes tissue against a tusk.

The partner notes already propose local pressure-dependent blanching. [PressureBlush, SIGGRAPH 2026](https://woonjungkim.github.io/pressureblush/) independently demonstrates pressure-driven blanching and peripheral redness from deformation signals.

The opportunity beyond those approaches is to calculate **where the displaced blood goes**, including redistribution around scars and obstructed tissue.

### Mathematical formulation

Represent the canonical dermal surface by a finite-volume graph.

At each node:

- \(m_i\) is contained blood amount.
- \(C_i\) is resting vascular capacity.
- \(p_i\) is external tissue pressure.
- \(g_{ij}\ge0\) is vascular conductance.

Use contact multipliers from Idea 4, divided by effective contact area, together with a membrane pressure proxy,

\[
p_i=
\left[
N_i:K_i+
\frac{\lambda_i}{A_i}
\right]_+.
\]

Here \(N_i\) is membrane stress resultant and \(K_i\) curvature. Solver multipliers require physical stiffness calibration before interpreting pressure units.

Define pressure-dependent available capacity

\[
w_i=C_i\exp(-p_i/p_*).
\]

The dimensionless filling potential is

\[
\psi_i=m_i/w_i.
\]

Drive network flux by potential differences,

\[
\boxed{
\dot m_i=
\sum_{j}g_{ij}(\psi_j-\psi_i)
+g_{iR}(1-\psi_i)
}
\]

where the last term represents exchange with a vascular reservoir.

For a closed patch,

\[
\frac{d}{dt}\sum_i m_i=0.
\]

At fixed pressure, the quadratic free energy

\[
\mathcal F=
\frac12\sum_i\frac{m_i^2}{w_i}
\]

obeys

\[
\frac{d\mathcal F}{dt}
=-\sum_{\{i,j\}}g_{ij}(\psi_i-\psi_j)^2
\le0.
\]

This supplies a useful stability invariant.

### Exact deterministic edge update

For two connected nodes, let \(M=m_i+m_j\). The equilibrium split is

\[
m_i^\star=M\frac{w_i}{w_i+w_j}.
\]

The exact isolated-edge solution for timestep \(\Delta t\) is

\[
m_i'=
m_i^\star+
(m_i-m_i^\star)
e^{-g_{ij}(1/w_i+1/w_j)\Delta t},
\]

\[
m_j'=M-m_i'.
\]

Every edge update conserves amount and preserves nonnegativity.

A numerical example illustrates the appearance effect. Two equally filled cells start with unit mass. Compress the first until its capacity falls to one-quarter. Their closed-system equilibrium becomes 0.4 and 1.6. The compressed center pales and its neighbor reddens automatically.

A scar reduces directional conductance,

\[
g_{ij}=g_0
\frac{A_{ij}}{d_{ij}}
\exp(-\beta s_{ij})
\left[\eta+(1-\eta)(a_{ij}\cdot e_{ij})^2\right].
\]

This lets vascular response travel preferentially along tissue structure.

### Loft implementation

Use approximately 4,096–8,192 dermal nodes, independent of the 1024² atlas. Bake connections across legitimate UV seams and prohibit transport through air gaps between lips.

Precolor graph edges offline. Execute colors in fixed order, reversing the order in the second half-step to reduce splitting bias.

Store state in a deterministic fixed-timestep schedule, with checkpoints for arbitrary frame seeking. Convert the resulting blood amount to the appropriate area-dependent optical parameter and feed BioSkin.

**Storage:** 4–6 buffers per simulation pass.  
**M4 estimate:** 0.12–0.40 ms at the simulation update frequency.

### 48-hour falsifier

Run a moving pressure disk, sustained lip compression, a tusk sliding over a lip and an artificial scar crossing the pressure region.

Compare against a high-resolution implicit diffusion solve and a local exponential blanching model.

**Kill if**

- Closed-system blood drift exceeds \(10^{-4}\) over 600 steps.
- Any node becomes negative.
- Spatial redistribution error exceeds 5% against the reference solve.
- Scar-direction effects disappear under twofold graph refinement.
- Press and release fail to produce distinguishable spatial and temporal responses from the local baseline.

The biological parameters remain modeling hypotheses. This experiment establishes numerical and visual feasibility. Physiological validation would require independent observations.

---

# 8. Metamer-aware BioSkin with guarantees for future story edits

**The most unexpected mathematical opportunity in the skin pipeline.**

### The bottleneck

Loft wants a character's biological parameters to remain editable after inversion. A character can later become pale, cursed, scarred, flushed or illuminated by a narrow-band magical light.

An excellent neutral RGB fit does not necessarily determine what those edits should look like.

There is an additional implementation issue. Lane08 and the unified face shader use different oxygen-dependent absorption coefficients, thickness functions and Orc pigment mappings. A same-model round trip cannot validate transfer between them.

### A concrete impossibility result from Loft's reference grid

Consider two entries in the partner's [BioSkinRGB grid](../skyrim_max/tools/skin_palette.json), at the same melanin value \(m=0.29924\).

| Blood parameter | Linear RGB |
|---|---|
| 0.002 | (0.05925, 0.02517, 0.01379) |
| 0.026 | (0.05821, 0.02374, 0.01478) |

Their RGB separation is 0.002025.

Now apply a hypothetical story edit that removes most of the pigment, setting melanin to 0.03308 while retaining each underlying blood value.

| Blood parameter | Edited linear RGB |
|---|---|
| 0.002 | (0.55818, 0.30416, 0.16837) |
| 0.026 | (0.48195, 0.21123, 0.14193) |

The separation becomes **0.12307**.

The future edit magnifies the hidden ambiguity by approximately **60.8×**.

If the observed input is the midpoint of the two original colors, both biological states are consistent with the noise model. By the triangle inequality, every single deterministic prediction of the edited color has worst-case linear RGB error at least

\[
\boxed{\frac{0.12307}{2}=0.06154.}
\]

This is an actual information bound for that decoder-grid example.

No larger neural network can recover information absent from the observation without introducing assumptions.

### Mathematical formulation

Let \(b\) be the latent tissue parameters, \(R(b)\) the baseline spectral-to-RGB decoder, and \(y\) the observed albedo.

Construct the feasible tissue set

\[
\mathcal B(y)=
\left\{
b:
\|\Sigma^{-1/2}(R(b)-y)\|_2\le\tau,
\quad b\in\mathcal P
\right\}.
\]

Here \(\mathcal P\) contains anatomical and spatial priors.

For a story edit \(E_k\), define the resulting appearance set

\[
\mathcal C_k(y)=
\{R(E_k(b)):b\in\mathcal B(y)\}.
\]

The uncertainty that matters is its radius,

\[
\boxed{
\rho_k=
\min_z\max_{c\in\mathcal C_k(y)}
\|W_k(z-c)\|_2.
}
\]

The optimizing \(z\) is the minimax edited appearance under the chosen metric.

### Efficient local approximation

Around an estimated tissue state \(\hat b\), construct the posterior precision

\[
H=J_0^\top\Sigma^{-1}J_0+\Lambda_{\rm prior}.
\]

For the edited decoder Jacobian \(J_k\), its first-order appearance covariance is

\[
C_k=J_kH^{-1}J_k^\top.
\]

The worst-case direction of ambiguity is given by

\[
\rho_k^{\rm local}
=\tau\sqrt{\lambda_{\max}(W_kC_kW_k^\top)}.
\]

This tells Loft which story operations are reliable at each skin location.

Use an explicit candidate set or nonlinear constrained optimization to verify large edits, where local linearization can be badly misleading.

### Why this creates a new capability

Existing spectral skin inversion and [BioSkin](https://github.com/facebookresearch/BioSkin) provide the generative tissue manifold. [Metamer-aware spectral uplifting](https://markvanderuit.nl/publications/2023-07-23-paper-metameric) provides related control over spectral ambiguity.

The proposed advance is **measuring identifiability through the user's intended downstream edit**.

For example, freckles may be predictable, while removing melanin exposes a poorly constrained vascular pattern. In that case, Loft can supply a coherent anatomical prior for the missing pattern and preserve its identity across all future edits.

Use the same mechanism to propagate uncertainty through narrow-band spectral illumination, Orc pigment removal and curse effects.

### Loft implementation

Offline:

1. Use the available `BioSkin.pt` spectral decoder as the higher-dimensional reference.
2. Evaluate plausible biological candidates and story perturbations.
3. Bake a low-dimensional basis for the ambiguous tissue directions.
4. Store posterior mean, dominant uncertainty coefficients and anatomical prior selection.

Runtime:

- Evaluate the ordinary biological material.
- For story changes, reconstruct a fixed set of representative latent states.
- Bake the chosen robust appearance or retain a consistent latent draw selected by the character seed.
- Keep uncertainty visualization available as a diagnostic AOV.

**Storage:** 5–7 buffers per edit pass.  
**M4 estimate:** 0.3–1.2 ms per 512² edit-map refresh, near-zero incremental steady-frame cost after baking.

### 48-hour falsifier

Use the existing 33×17 grid with alternating rows and columns held out. Add deterministic noise at \(\sigma=0.004\).

Test blood changes, pigment depletion, oxygen changes and a six-band illumination shift using independent decoder outputs where available.

Compare ordinary residual-gated inversion with posterior-mean and minimax edit prediction.

**Kill if**

- Worst-decile edited RGB error improves by less than 30%.
- Neutral reconstruction loses more than 0.002 linear RGB RMSE.
- A nominal 95% uncertainty envelope covers fewer than 90% of held-out edited outcomes.
- The method incorrectly declares the demonstrated high-ambiguity pigment-removal example well constrained.

This could become an important differentiator for procedural characters whose appearance changes substantially throughout a story.

---

# How the eight ideas fit together

The most valuable property of this portfolio is that several experiments share intermediate quantities.

\[
\boxed{
\text{GNM expression}
\rightarrow
\text{deformed material geometry}
\rightarrow
\begin{cases}
\text{contact pressure}\\
\text{surface metric}\\
\text{follicle frames}
\end{cases}
}
\]

| Shared quantity | Produced by | Consumed by |
|---|---|---|
| Directional gap distributions | 1, 2 | 1, 3 |
| Physical lock cross-sections | 2 | 1, 3 |
| Contact location and reaction | 4, 5 | 4, 7 |
| Volumetric deformation gradient | 5 | 4, 6 |
| Surface metric and principal stretches | Existing GNM deformation | 6, 7 |
| Biological parameter uncertainty | 8 | 7, material editing |
| Existing single-fiber scattering | Loft stdlib | 3 |
| Existing Continuum moments | Loft stdlib | 6 |

The goal is a system where one physical expression or story event causes geometry, pressure, skin appearance and follicle motion to agree.

A tusk pressing the lip can simultaneously displace flesh, redistribute blood, change wrinkle orientations and move facial hair. A scar can modify stiffness, vascular conductance and follicle population using a common material-space definition.

## Shared experimental protocol

For these sprints I would require:

- Identical 1024² cameras and lighting across candidate and baseline.
- Independent lossless geometric and radiometric references.
- Static images plus subpixel camera motion, expression sweeps and backlighting.
- Fixed-order reductions and repeatable frame hashes on the same adapter.
- Thirty warmup frames and 120 measured frames under exclusive GPU contention controls.
- GPU readback of determinant, contact, energy and coverage invariants.
- Blind clay, zebra and beauty comparisons where geometry is involved.

The most important benchmark addition is a **two-ray transmission AOV**. A single alpha image cannot reveal whether Loft successfully preserved the fine optical structure of the groom.

One operational finding also matters. The unified Loft `tables/` directory is currently empty. I verified the partner checkout has rebuilt matching groom tables, along with the new volumetric evidence. The numerical diagnostics above used those available copies. I made no repository changes or GPU builds. The workspace is read-only, so this research brief is delivered here rather than saved into the empty `11_ASTRA_ULTRA_FRONTIER_MATH_IDEAS.md` placeholder.

# Ranked portfolio

The ranking weighs current visual impact, mathematical differentiation, reusable infrastructure, experimental cost and the likelihood of obtaining a decisive result within 48 hours.

| Rank | Research bet | Category | Estimated M4 cost | Decisive target | Decision |
|---:|---|---|---:|---|---|
| **1** | **Analytic projected lock visibility** | Hair representation | 3.5–6.5 ms total geometry and shadows | <0.025 coverage and directional gap error | **COOK NOW** |
| **2** | **Moving incompressible contact kernels** | Non-human mechanics | +0.12–0.35 ms | >90% pre-guard clearance with smooth folds | **COOK NOW** |
| **3** | **Exact wrinkle arclength and optical distributions** | Skin microgeometry | +0.35–0.90 ms | Dark-skin scale drift <3% | **COOK NOW** |
| 4 | Inverse grooming from correlated empty space | Stochastic geometry | +0.03–0.12 ms | 40% lower directional gap error | Next hair sprint |
| 5 | Directional determinant-constrained flesh | Volumetric mechanics | 0.05–0.12 ms baked | 15/15 orientation-safe cases | High-value research |
| 6 | Non-exponential lock transport | Fiber optics | +0.6–1.5 ms | 30% lower radiance RMSE | Optical moonshot |
| 7 | Conserved dermal blood redistribution | Biological animation | +0.12–0.40 ms | Conservative, spatially correct response | Cross-domain moonshot |
| 8 | Metamer-aware biological story editing | Inverse graphics | 0.3–1.2 ms per edit | 30% lower worst-decile edit error | Strategic moonshot |

**My recommendation is to start three independent lanes with Ideas 1, 4 and 6.** They attack the most visible hair failure, the most consequential non-human deformation failure and the most promising remaining skin-quality problem.

The highest potential scientific contribution is Idea 5. The strongest immediate engine opportunity is Idea 1. If its geometric visibility formulation survives the directional-gap test, Loft gains a credible path toward rendering the optical population of 140,000–175,000 fine fibers while explicitly processing only a few thousand coherent locks.