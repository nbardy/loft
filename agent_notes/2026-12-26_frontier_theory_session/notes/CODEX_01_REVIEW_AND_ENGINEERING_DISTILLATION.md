# Frontier graphics session — Independent technical audit

**Verdict: reject the monograph as written. Retain roughly 20% of the proposed engineering work. Fund one narrowly scoped research paper.**

The session produced several useful derivations, identified genuine shader defects, and generated unusually good hypotheses for further investigation. It also repeatedly promoted mathematical properties of simplified models into claims about real rendering systems.

The most damaging example is T09. **The headline visibility improvements survive removing the proposed height stratification entirely.** The most dangerous engineering example is T05. **The projected hair rasterizer has no demonstrated M4 implementation behind its advertised frame time.**

I reviewed the seven synthesis documents, T15, the monograph, the requested deep notes and verification scripts, the actual Loft shaders, the retained experiment artifacts, and the newer Skyrim Max portrait work.

This was a read-only review. I performed independent numerical reconstructions and counterexamples, inspected existing profile data and rendered images, and checked relevant prior art. I did not modify the checkout, compile Loft, or generate fresh GPU benchmarks.

---

# 1. Brutal second-opinion audit

## 1.1 The master ledger needs to be rescored

| Claim | Independent assessment | Decision |
|---|---|---|
| Gaussian anisotropic Kac–Rice collapse | Strong mathematical result, subject to a serious novelty check | **Research** |
| Blind two-component inversion | Correct algebra on a restricted admissible domain. Published examples violate that domain | **Repair** |
| Volterra–Smith 24.5–41.5× improvement | Incorrect attribution of measured improvement | **Reject headline** |
| Reciprocal glint-to-GGX transition | Sound objective. Current production shader has genuine defects | **Ship corrected version** |
| Universal heavy-tail glint law | Counterexample exists within the advertised Gaussian family | **Withdraw universality** |
| Six-band BioSkin | Useful fitted approximation with overstated generalization | **Validate offline** |
| 37 MiB skin atlas | Feasible target after redesign. Proposed layout omits live data | **Ship revised layout** |
| Reciprocal vellus canopy | Interesting single-scattering model with incomplete multiple scattering | **Prototype later** |
| 3.27–5.92 ms hair engine | Unvalidated architecture estimate | **Prototype and measure** |
| Passive PKM dual scattering | Passive two-stream slab. Full shading equation remains unproved | **Defer** |
| Exact hybrid RTE–WoS interface | First-order approximation with demonstrable higher-order error | **Offline research** |
| Airy tear-film catchlights | Real optical effect. Existing shader composition already overcounts reflections | **Fix composition first** |
| Dynamic wrinkles | Practical strain-driven method exists in sibling project | **Integrate** |
| Volumetric lips | Legitimate offline investigation. Runtime handoff is unsafe | **Offline only** |
| Story PDE and identity manifold | Insufficient evidence of portrait-quality improvement | **Defer** |

The central methodological failure is the repeated use of **agreement with a model's own assumptions as evidence of physical accuracy**.

---

## 1.2 T09 — Impulse decomposition and Volterra–Smith

**Primary evidence**

- `notes/T09_impulse_glints_and_height_occlusion.md`
- `scripts/verify_T09_impulse_occlusion.py:652–674,741–837,1061–1080,1240–1308`
- `scripts/verify_T09_results.json`

All session-relative paths below resolve under `agent_notes/2026-12-26_frontier_theory_session/`.

### A. Theorem 1.1 needs an admissibility theorem

For the proposed common-covariance Gaussian scale mixture, write

\[
E[\eta]=1,\qquad M=E[\eta^2],\qquad
g=E[(1+\eta)^{-1}].
\]

The reported inversion is algebraically correct.

\[
S=\frac{g(M-1)}{2g-1},\qquad P=S-M,
\qquad \eta_{b,d}=\frac{S\mp\sqrt{S^2-4P}}2.
\]

However, positive component variances impose

\[
\boxed{M>1,\qquad \frac12<g\leq\frac{M}{1+M}}
\]

for a nondegenerate mixture.

The published examples fail this test.

| Example | Reported \(M,g\) | Maximum admissible \(g\) | Reconstructed \(P\) |
|---|---:|---:|---:|
| Hammered bronze | 2.38, 0.730 | 0.7041 | −0.190 |
| Skin pores | 4.25, 0.826 | 0.8095 | −0.133 |
| Anisotropic fBm | 0.96, 0.495 | Outside family | Invalid |

Those first two inferred zero-width crowns result from **projecting an impossible solution onto the boundary**. The script explicitly clamps the reconstruction.

That may be a useful approximation. The claim of automatic exact mirror recovery is false.

There are three additional problems.

1. **The Gaussian limit is unidentifiable.** At \(M=1,g=1/2\), component weights cannot be recovered. Negative \(2g-1\) indicates model violation or measurement error.
2. **Half precision destroys the inversion near the limit.** Equal components with scales \(1\pm0.04\) give \(g=0.50020008\), which rounds to \(0.5\) in binary16.
3. **Whitened statistics do not form a linear mip pyramid.** Two child footprints distributed as \(N(0,I)\) and \(N(0,3I)\) independently produce \((M,g)=(1,0.5)\). Their equally weighted parent produces \((1.25,8/15)\).

The same problem applies to a stored Pearson correlation and locally fitted component identities.

**Engineering correction:** retain raw phase masses, first moments and second moments when component identities are stable. Reconstruct in `f32`, explicitly classify inadmissible inputs, and use \(P/\eta_d\) for the smaller root. Measure the residual introduced by projection.

Do not ship the proposed two-scalar linear-mip inversion.

### B. The 24.5–41.5× claim is fundamentally misattributed

In `verify_T09_impulse_occlusion.py:787`, the aggregate masking estimator is

\[
G_{1,\mathrm{tot}}=\frac1{1+\Lambda_{\mathrm{mix}}}.
\]

It contains **no height stratification parameter**.

The retroreflection reference at line 1280 is explicitly assigned `g2r_tr = g1_tr`. The proposed retroreflection estimator subsequently reduces to the same aggregate masking expression through its own normalization identity.

Consequently,

\[
\frac{\partial G_{1,\mathrm{tot}}}{\partial\beta}
=
\frac{\partial G_{2,\mathrm{retro}}}{\partial\beta}=0.
\]

The retained JSON gives the following reconstruction.

| Metric | Baseline error | T09 error | Actual ratio | Survives \(\beta=0\) |
|---|---:|---:|---:|---|
| Aggregate \(G_1\) | 26.922% | 1.131% | 23.80× | Yes |
| Retro \(G_2\) | 45.614% | 1.131% | 40.32× | Yes |
| Opposing \(G_2\) | 47.20% | 11.59% | 4.07× | Requires ablation |

The baseline changes from a fitted GGX approximation to a two-component Beckmann distribution obtained by iterative EM on the tested tile. The retro baseline also lacks the proposed exact retro-correlation limit.

There is a potentially substantial **distribution-fitting win** here. Neither headline metric measures the contribution of the Volterra construction.

Similarly, the skin-pore BRDF numbers separate into

- Blind inversion improvement of \(1.09646/0.290407 = 3.78\times\).
- Baked EM improvement of \(1.09646/0.062843 = 17.45\times\).

The latter is repeatedly advertised alongside the blind method. The reference BRDF also uses local analytical scattering assumptions rather than fully traced multi-bounce geometry.

**I found no evidence of concealed numerical optimization of the visibility constants. I found substantial baseline confounding, same-tile estimation, heuristic closure, and incorrect causal attribution.**

### C. Volterra normalization is valid. Physical visibility remains unresolved.

The identity

\[
\frac{d}{du}(uP_1)=(1+\Lambda(u))P_1
\]

is useful and correct for the assumed hazard process.

Physical masking on a real surface depends on the conditional distribution of the entire forward horizon,

\[
\sup_{t>0}
\frac{h(x+t\omega)-h(x)}{t}.
\]

A one-point joint height/slope distribution cannot determine this quantity.

Rearrange identical nonoverlapping smooth bumps into rows, clusters, or staggered patterns. Their local height-and-slope statistics remain identical while their grazing visibility changes.

The proposed opposing-direction multiplier also admits a stronger counterexample.

Take the single-phase limit with \(\beta=0\), \(\alpha_{\mathrm{BW}}=1\), opposing azimuths and \(\Lambda_v=\Lambda_l=0.1\).

The model gives

\[
G_{1,v}=G_{1,l}=0.90909,
\quad
G_2=\frac1{1+2(0.1)(1.6954)}
=0.7468.
\]

For visibility events with those conditional marginals, the Fréchet bound requires

\[
G_2\ge G_{1,v}+G_{1,l}-1=0.81818.
\]

The result violates the lower bound. Alternatively, if the multiplier changes the conditional marginals, those marginals need to be explicitly defined and independently validated.

The proposed joint law therefore has a real probability-consistency problem. This is stronger than T15's general complaint about missing real-world validation.

The appropriate theoretical baseline remains [Heitz's derivation of masking and shadowing](https://jcgt.org/published/0003/02/03/paper.pdf).

### D. Multi-bounce energy remains an open problem

The symmetric completion

\[
f_{\mathrm{ms}}=
\frac{(1-E_i)(1-E_o)}
{\pi(1-\bar E)}
\]

restores unit directional albedo for a lossless scattering model when \(E\) is the actual single-scattering directional albedo of that same model.

That qualification matters.

- A GGX DFG lookup cannot automatically compensate two Beckmann components with a modified height-dependent joint hazard.
- Anisotropic, phase-dependent visibility generally requires more parameters than a two-dimensional lookup.
- An absorbing conductor or pigmented cavity must retain its absorption.
- Stochastic glint energy conservation in expectation gives no per-realization furnace guarantee.
- The denominator requires a continuous limiting treatment as \(\bar E\rightarrow1\).
- A sharp component changed to GGX while retaining Beckmann masking breaks the assumptions behind the normalization argument.

A physical \(R_{\mathrm{multi}}\) for oily crowns over absorbing pores requires phase-to-phase transport, escape probabilities and wavelength-dependent absorption. Compare directly against a traced microsurface, following the physics of [multiple-scattering microfacet transport](https://jo.dreggn.org/home/2016_microfacets.pdf).

**Decision:** retain T09 as a research ablation. Exclude its inversion and visibility closure from both production sprints.

---

## 1.3 T05 — Hair is the largest opportunity and largest execution risk

**Primary evidence**

- `notes/T05_hair_kbuffer_tail_and_dual_scattering.md`
- `scripts/verify_T05_hair_tail_closure.py:59–110,208–288,364–394`
- `stdlib/groom/curve.wgsl`
- `stdlib/materials/hair_marschner.wgsl`
- `out/aaa_hero_unified/gnm_hair_solid.wgsl`

### A. The validation distribution flatters both tail estimators

The testbed gives the algorithms sorted, scalar, independently sampled depth layers with synthetic lighting. Actual hair contains compact bundles, spatially correlated coverage, specular ribbons and abrupt depth-dependent visibility changes.

I independently evaluated the script's formulas on this deliberately adversarial but plausible pixel.

\[
\begin{aligned}
N&=40,\quad K=8,\quad \alpha_i=0.18633,\\
z_i&=0.624+(i-22.5)\,0.00007\ \mathrm m,\\
c_i&=0.04\ (i\le22),\quad 1.8\ (i>22),\\
c_{\mathrm{bg}}&=0.05,\quad [z_n,z_f]=[0.58,0.66]\ \mathrm m.
\end{aligned}
\]

| Method | Linear output | Absolute sRGB error |
|---|---:|---:|
| Exact sorted over | 0.058395 | 0 |
| Three-rate Laplace | 0.209365 | **57.86 codes** |
| Forced four-power MBOIT | 0.078726 | **10.92 codes** |

The tail's depth standard deviation is approximately **0.646 mm**. The proposed adaptive condition requiring more than 5 mm of depth spread would reject the expensive pass precisely here.

The Laplace bank saturates at 220 m⁻¹. This thin bundle requires a substantially steeper effective extinction rate. The MBOIT bias of \(2\times10^{-4}\) dominates the tightly clustered normalized moments.

This counterexample establishes a failure mode, not its frequency in actual portraits.

Additional issues:

- \(e^{-220(0.08)}=2.27\times10^{-8}\) rounds to zero in binary16.
- Shift invariance of normalized exponentials holds algebraically. Floating-point underflow breaks it.
- The determinant and root thresholds in the Python moment reconstruction assume double precision.
- Exact alpha-over itself assumes an appropriate coverage model. Correlated subpixel strands violate naive independent-opacity ground truth.
- The script's `shortcut` comparator is an alpha-weighted tail average. It does not reproduce the complete [AMD ShortCut algorithm](https://gpuopen.com/news/tressfx-3-1/).

**Required fix:** use local metric depth, centered `f32` accumulators, explicit degenerate-distribution handling, and a second-pass selector sensitive to optical depth **and depth-conditioned radiance variation**.

### B. The proposed M4 budget is much too optimistic

T05's 100k estimate assumes

\[
1{,}400\text{ tiles}\times520\text{ references}\times256
=186.4\text{ million candidate tests}.
\]

Executing those in 2.15 ms requires **86.7 billion candidate tests/s** before charging sorted insertion, interpolation, exponential tails, workgroup synchronization and final resolve.

The bin count is also questionable.

Under the note's own long-scalp-strand dimensions, twelve segments over a 69 mm strand at 0.33 mm/pixel give a projected segment length of approximately 17.4 pixels.

For uniformly distributed segment orientations and tile phase, including the stated coverage support, the expected bounding-box footprint is approximately **3.32 tiles per segment**.

390k visible scalp segments alone then generate approximately **1.30 million tile references and 331 million candidate pixel tests**. This is a stress estimate, but it already exceeds the proposed whole-head work model.

| Architecture trap | Consequence |
|---|---|
| 450k active-segment allocation | Insufficient guarantee for a 905k-segment source |
| 2,097,152 reference allocation | Can overflow under close-ups and wide projected bounds |
| 4,096 tiles × proposed 2,048 local maximum | 8,388,608 possible references |
| Dynamic private K arrays | Compiler may spill into thread-private memory |
| Divergent insertion sort | Dense lanes serialize substantially more work |
| Bright compact bundles | Expensive tail replay can become common |
| Atomic scatter order | Nondeterministic ties and floating-point accumulation |
| Four-corner depth rejection | Can incorrectly reject hair across a depth discontinuity |
| Three 48-byte segment batches plus extra temporaries | Lower residency despite fitting threadgroup memory |

The specified 128-entry workgroup cache itself is reasonable at 6,144 bytes. The unresolved risk is register pressure and occupancy.

The portable planning constraints are eight storage buffers per shader stage and 16 KiB of workgroup storage. Native Apple-family hardware offers additional capacity, subject to the device and requested limits. See [WebGPU limits](https://www.w3.org/TR/webgpu/#limits) and [Apple's Metal feature tables](https://developer.apple.com/metal/Metal-Feature-Set-Tables.pdf).

There is also an immediate ABI error. T05's proposed `hair_comb_shade` lists seven storage reads and two storage writes. It additionally omits the existing `OpaqueDraw` root-triangle dependency. Packing the counter fixes only one of those problems.

The existing `actor` stage already accesses eight storage tables. A ninth `HairVox` storage table cannot simply be added.

### C. PKM-DS proves less than claimed

For \(f+b\le1\), the finite-slab two-stream ODE has an excellent analytical solution. Its passive transport is worth retaining.

The verification traces photons through that same one-dimensional process. Agreement with its ODE is expected.

The proposed complete shading equation introduces another term,

\[
T(n)R(\tau_b)G_{\mathrm{back}},
\]

without demonstrating that the corresponding energy was removed from the other angular channels.

At \(n=0\), a lossless full single-fiber response already integrates to one. Adding positive backscatter from \(\tau_b>0\) violates that budget unless escape and angular redistribution are explicitly accounted for.

Directional lighting creates a separate failure.

The proposed voxel extinction uses \(\pi/4\), the isotropic projected-length average. Actual extinction depends on

\[
\sigma_t(\omega)\propto
\sum_s l_sd_s\,\lVert t_s\times\omega\rVert.
\]

For aligned hair viewed along the fibers, projected extinction approaches zero. Across the fibers it approaches its maximum. A signed mean tangent can additionally cancel perfectly antiparallel strands.

Expect incorrect band brightness, missing transmission gaps, misplaced silver-hair highlights and excess side-lit fill.

**First production approximation:** use a directional light-space optical-depth representation. If a volume becomes necessary, accumulate an unoriented second-moment tensor or directional projected-area bins. Validate against actual curved 3D fiber bundles.

The compute-rasterization direction itself is credible and extensively anticipated by [Lipp et al., 2026](https://arxiv.org/abs/2607.04230). The proposed timing and scattering closure remain Loft-specific research questions.

---

## 1.4 T01 — Hybrid RTE–WoS shell transport

**Decision: keep this out of the real-time portrait renderer.**

The screened spherical mean

\[
W(R)=\frac{\kappa R}{\sinh(\kappa R)}
\]

is exact for its homogeneous screened diffusion equation.

The coupling to angular transport is approximate.

### A. An independent counterexample beyond T15's curved-core finding

Consider conservative HG transport with \(0<g<1\), transport length \(\ell\), and

\[
Q(x)=x_1^2-x_2^2.
\]

An exact local adjoint solution is

\[
L(x,u)=C+Q(x)
+2\ell(x_1u_1-x_2u_2)
+\frac{2\ell^2}{1+g}Q(u).
\]

This follows from HG's first and second angular eigenvalues \(g\) and \(g^2\).

At the origin, the exact post-collision expectation is

\[
C+\frac{2g^2\ell^2}{1+g}Q(u).
\]

T01's shifted scalar diffusion evaluation produces

\[
C+g^2\ell^2Q(u).
\]

For \(g=0.8\), it underestimates the quadrupole contribution by **10%**, even with zero absorption and \(\kappa=0\).

Consequently, the claimed error characterization in terms of \((\kappa g\ell)^2\) alone cannot be universal. Spatial Hessian terms survive independently.

The \(2\ell/3\) re-entry offset is a first-moment correction under an assumed angular distribution. The stronger exact-interface claim should be withdrawn.

### B. The speedup denominator is misleading

The retained HG sphere experiment reports

| Method | All-path steps | Back-transmission steps | Pole error |
|---|---:|---:|---:|
| Full RTE | 298.2 | 1,441.8 | Reference |
| Hybrid \(\beta=2\) | 128.6 | 306.2 | −8.44% |
| Hybrid \(\beta=4\) | 181.6 | 549.5 | −17.30% |

The all-path improvement at \(\beta=2\) is **2.32×**. The much larger 4.71× figure concerns a selected path population.

A simplified break-even calculation already exposes the risk. At that operating point, the average hybrid event can cost only 2.32× an ordinary random-walk event before the all-path step advantage disappears. Variance, interface bias, divergence and acceleration-structure costs tighten the requirement further.

The script uses analytic slab and sphere geometry. A production head needs an interior distance query, conservative shell distance, material boundaries and robust handling of lips, nostrils, ears and closely opposed surfaces.

The existing `bake_unified_tables.py::compute_true_thickness_mm` is an approximate vertex-based thickness heuristic with anatomical caps. It supplies neither a conservative SDF nor a volumetric traversal accelerator.

### C. Thin-zone transport has its own serious trap

Similarity scaling is especially suspect where the original interaction count is low.

For the session's cartilage-scale example, a 1 mm unscattered path changes from approximately

\[
e^{-2.515}=0.081
\quad\text{to}\quad
e^{-0.515}=0.598.
\]

That is a large change in ballistic transport.

The zero-error thin-shell experiment merely exercises the branch that never enters the diffusion core while retaining microscopic transport. It cannot validate similarity-scaled ears.

At 6% screen coverage, 1024² resolution, 2–4 spp and 16–37 interactions, the proposed pass requires **2.0–9.3 million events**, plus denoising, inside its suggested sub-0.3 ms envelope.

There is no evidence for that budget.

One more precision trap: a scattering survival factor of \(4.995/4.996\) rounds to 1 in binary16. After 2,314 interactions, the correct surviving weight is approximately 0.629.

**Research gate:** compare against [Dwivedi-guided random walks](https://cgg.mff.cuni.cz/~jaroslav/papers/2014-zerovar/) on the same accelerated geometry, with equal wall-clock time, equal target RMS error, separate bias estimates and actual backlit angular images. Distinguish transport length from the diffusion-length regime studied by [Alpay and Başaran](https://arxiv.org/abs/2606.29387).

Until that experiment exists, the hybrid method has no demonstrated GPU-performance advantage.

---

## 1.5 T02 + T03 + T07 + T08 + T13 — The composition problem

The portrait shader already contains most of the proposed phenomena in approximate form. Adding the papers together would create multiple competing explanations for the same photons.

| Effect | Existing behavior | Required ownership |
|---|---|---|
| Pore slopes | Procedural relief, atlas slopes, micro-grain and lost variance | One resolved slope field and one unresolved covariance |
| Pigmentation | `bioskin_reflectance`, donor color, freckle layers, sibling refit | One chromophore-to-albedo mapping |
| Sebum | Base GGX, coat, softbox response, roughness variation | One normalized surface mixture |
| Grazing fuzz | `rim_glow`, `fuzz_lobe`, coat | Replace current artistic fuzz if canopy wins |
| Corneal reflections | Opaque eye specular, opaque coat and `CorneaLayer` | One exterior Fresnel interface |
| Ear transmission | Burley diffusion and `thin_glow` | Separate reflected and transmitted contributions |
| Lip wetness | Oil coat, pigment blending, existing tear controls | One moisture-dependent interface |

### BioSkin

`verify_T03_skin_optics.py` fits and evaluates on the same 249-state synthetic family.

The complete distribution reports mean **ΔE00 1.074** and p95 **2.594**. The repeatedly quoted 0.21–0.61 range describes selected examples.

There is no convincing independent evidence of sub-JND accuracy for Fitzpatrick I–VI, lips and fantasy pigments under diverse illumination.

The implementation also requires nonlinear spectral operations, coefficient transformations and conversion back to RGB. Counting vector expressions as 18 ALU operations substantially understates GPU cost.

Use the six-band solver offline to construct a compact appearance model. Hold out extreme pigmentation, oxygenation, lip states, warm LEDs, daylight and directional incidence. Validate against the measured-color sibling implementation first.

### AWD

The zero-byte closure assumes a particular conditional relationship between shading and slope. A fixed kurtosis parameter cannot recover missing pigment/slope correlation.

Two surfaces with identical marginal statistics can assign oil to opposite slope populations.

AWD should remain an optional measured material model. Do not introduce it as an automatic physical correction.

### Vellus

The projected-area derivation is useful. The subsequent proof pulls fiber attenuation factors through an angular integral despite their dependence on the outgoing direction and scattering order.

The validation uses a small angular grid and a restricted straight-fiber canopy. The reported furnace range of approximately 0.976–1.004 already contradicts exact conservation.

The multiple-interaction interpretation also needs path tagging. Subtracting a one-interaction result from a two-interaction result does not isolate the TT transport family.

A successful vellus implementation should replace `fuzz_lobe`, attenuate the underlying skin, and agree with directional fiber references. Adding a Babinet halo on top is unjustified.

### Eyes and teeth

The most important optical defects are already visible in `gnm_face_unified.wgsl`.

- Lines 918–922 give the submerged eye a strong exterior-like coat and Fresnel specular.
- `fs_cornea_aaa` adds another reflective layer.
- The tear branch includes an illumination-independent bright contribution.
- `gnm_unified_post.wgsl:122` attenuates the underlying image by only 20% of the reported corneal alpha.

Airy amplification applied to this stack will exaggerate the existing error.

The T13 calculation yields approximately 5.63% reflectance at 80 nm in the tabulated example, about 2.25× the bare value. The larger quoted number is a peak. The perceptual demonstration assumes a fixed starting luminance.

A realistic film requires thickness variation, incidence, source angular extent and spectral integration.

**Fix the exterior interface and lid occlusion first.** Likewise, apply warm oral-cavity transport to indirect illumination. Multiplying direct enamel response by a cavity tint will corrupt directional lighting.

### Register pressure

The present `fs_opaque_aaa` already spans hundreds of lines with substantial procedural work. Adding six-band scattering, two-component G₂, fiber scattering, Airy evaluation, chromophore logic and more procedural relief to the same path risks register spills and instruction-cache pressure.

Use material-specific functions with early classification, precomputed tables, and measured specialization. Keep intermediate optical calculations in `f32`. Restrict half precision to bounded storage and validated intermediates.

---

## 1.6 T04 + T10 + T11 + T12 — Which mechanics matter?

### T04 — Keep the strain field

The practical result is a rest-frame deformation tensor driving authored fold directions and amplitudes.

That machinery already exists in:

`../skyrim_max/output/human-plan/experiments/skin/patch_shader.py`

It stores the symmetric deformation measure \(F^TF-I\) in a second `Normals` block and uses authored fold fields.

The full bilayer buckling model adds weakly identifiable tissue parameters. Its predicted millimeter wavelengths can guide authoring, but establishing realistic amplitudes requires calibration.

The proposed WGSL also modifies amplitude by \(1+0.375\delta\) without consistently squaring that factor in lost slope variance. At \(\delta=0.12\), the missing variance scaling is approximately 9.2%.

Retain the rest-frame direction, transport it consistently, fade the resolved slope and transfer the rejected squared amplitude into covariance. Avoid unstable principal directions near isotropic compression.

### T10 — A dangerous runtime handoff

The toy volumetric lip simulation reports \(J\) ranging approximately from 0.51 to 1.41 despite small total volume change. Global volume conservation hides substantial local distortion.

The final round-trip demonstration uses double-precision local residuals. It does not validate the shipping rank-16 compressed representation.

More importantly, **do not remove `has_tusks` from `gnm_unified_rig.wgsl::drape_tusk`.**

I traced the existing basis to:

`out/gnm_wave2/lane02_gpu_contact_stack/pack_contact_stack.py:541–543`

It was trained on orc poses.

The rebuilt human smile and blink pose files enable the drape flag and scale while carrying zero residual coefficients. The basis still applies its mean displacement.

I inspected `DrapeBasis.bin` directly.

| Property | Measured |
|---|---:|
| Active drape vertices | 1,807 |
| Rows per vertex | 17 vec4 |
| File size | 491,504 bytes |
| Mean-residual RMS magnitude | 0.188 mm |
| Maximum mean-residual magnitude | **1.912 mm** |

Removing the guard would therefore apply an orc-trained deformation to humans even with all sixteen weights zero.

Use separate compatible basis assets, validate vertex correspondence, and preserve tusk collision as its own capability.

The sibling project's `frontier/e22.py` remains a useful offline starting point. Its element-local projections do not guarantee global feasibility under interpolation. Require feasible initialization, inversion-safe steps, and continuous contact checks.

### T11 — Story PDE

The conservation checks apply to a flat synthetic grid. A real surface atlas needs area-weighted transport, seam handling, anatomical barriers and appropriate boundary fluxes.

The extra state is cheap. Establishing physically meaningful coefficients and authoring controls is expensive.

Defer it until an actual gameplay requirement exists.

### T12 — Identity

The proposed diversity parameter is hand-selected and the expression transport experiment uses a synthetic transformed reference.

A rigidly rotated source displacement is an essential baseline for that experiment. A real identity method must beat it on unmatched anatomy, dental contact, eyelid constraints and held-out expressions.

The immediate portrait bottleneck remains actual identity geometry and expression quality.

---

# 2. Honest paper triage

## Paper 1 — Anisotropic Kac–Rice glint statistics

**Verdict: the only paper I would currently fund. EGSR first, SIGGRAPH contingent on rendering results and novelty.**

### Single-sentence theorem

> For a stationary sufficiently regular two-dimensional Gaussian heightfield with nonsingular gradient covariance, the expected density of points attaining any regular target slope \(s\) is \(p_{\nabla h}(s)\sqrt{H_4}\,c(27\Delta_4^2/H_4^3)\), where the sharp universal bounds are \(2/\pi\leq c\leq2/3\).

This is a compact, useful reduction.

I independently checked the underlying route through the Hessian determinant \(D\). Its characteristic function reduces to

\[
\phi_D(t)=
(1+H_4t^2+2i\Delta_4t^3)^{-1/2}.
\]

The absolute-moment identity

\[
E|D|=\frac2\pi\int_0^\infty
\frac{1-\Re\phi_D(t)}{t^2}\,dt
\]

gives a direct route to monotonicity and the two sharp endpoints.

**Single likeliest fatal rejection:** insufficient novelty over existing Gaussian specular-point statistics, compounded by a weak connection between expected point count and rendered finite-footprint intensity.

The novelty review must start with [Rice formulae and Gaussian waves](https://arxiv.org/pdf/1102.0389) and the older random-surface literature. Rendering comparisons must include [Deliot and Belcour's distributed binomial method](https://doi.org/10.1111/cgf.14866).

Remove the following claims from this paper.

- Universal Poisson glint counts.
- Universal \(4y^{-3}/3\) intensity density.
- Exact stochastic GGX energy for every realization.
- Blind two-component linear-mip reconstruction.
- The Volterra visibility headline.

The heavy-tail claim has a particularly clean counterexample. For a separable Gaussian field \(h=X(x)+Y(y)\), the determinant is a product of independent Gaussian second derivatives. Its density diverges logarithmically at zero. The corresponding Palm-weighted inverse-determinant intensity acquires a \(\log y/y^3\) factor.

The first-moment theorem survives. Its advertised universal intensity law does not.

## Paper 2 — Oriented vellus canopy transport

**Verdict: reserve candidate only. No submission yet.**

### Single-sentence theorem

> For a homogeneous aligned fiber slab with reciprocal differential scattering kernel \(K\), projected factors \(c_j=\lVert\omega_j\times t\rVert\), and transmittances \(T_j=\exp(-\tau_0c_j/\mu_j)\), its depth-integrated single-scattering reflection is the reciprocal kernel \(K(1-T_iT_o)/(\mu_oc_i+\mu_ic_o)\).

**Single likeliest fatal rejection:** the surviving theorem is largely inherited slab transport, and the additional closure has not demonstrated a sufficiently novel, accurate improvement over existing layered scattering approaches such as [SpongeCake](https://sites.cs.ucsb.edu/~lingqi/publications/paper_spongecake.pdf).

It needs a genuinely new treatment of correlated fiber geometry, orientation distribution or substrate coupling, followed by independent 3D validation.

### Everything else

| Track | Committee decision today |
|---|---|
| Composite T09 paper | Reject for conflated experiments and unsupported generality |
| T05 HPG paper | Reject without real GPU implementation, counters and competitor measurements |
| T01 transport paper | Reject exactness claim and missing equal-time guided comparison |
| BioSkin/Airy collection | Reject as a collection of fitted approximations |
| Wrinkle/lips/story/identity collection | Reject for excessive scope and weak real-data validation |

One additional monograph correction matters. The unary 1-jet proof attributes a lower variance bound to Gaussian Poincaré. The lower bound follows from Stein's identity and Cauchy–Schwarz. Poincaré gives the upper bound. Local Sobolev regularity alone also fails to guarantee finite Gaussian moments.

**There are zero submission-ready papers today.**

---

# 3. Distilled engineering execution plan

## 3.1 Establish the actual baseline

Three different baselines have been collapsed into the same headline.

| Artifact | Actual state |
|---|---|
| `out/aaa_hero_unified/gnm_hero_unified.loft` | Original 84 MiB face atlas |
| Earlier Skyrim Max skin experiment | 190.25 MiB atlas |
| Current sibling `skin.json` and atlas | **212.83 MiB**, including fold and direction fields |
| `out/aaa_hero_unified/profile_gpu_v2.json` | Apple M4 Metal, half precision, 1024², 60 measured frames, **contended** |

I recomputed the frame statistics from the retained profile.

| Pass | Median reported GPU time |
|---|---:|
| `comb` | 3.70 ms |
| `hair_shadow` | 6.68 ms |
| `hair_solid` | 13.39 ms |
| `hair_fringe` | 9.18 ms |
| `actor` | 5.81 ms |
| `expose` | 0.81 ms |
| **Whole frame** | **37.56 ms** |
| **Whole frame p95** | **44.32 ms** |

The median per-frame sum of pass timings is approximately 40.77 ms. The timestamp accounting does not support simply subtracting individual pass medians from whole-frame time.

The published portrait stills also include 2048² downsampling. They cannot establish native 1024² image quality.

The actual original scene declares approximately **83 MiB of render targets alone** before the face atlas, expression basis, groom and fiber storage. `Fibers` adds 35.16 MiB, `Groom` adds 11.72 MiB, and `ExprBasis` adds approximately 22.8 MiB.

**The <45 MiB objective is feasible for the skin atlas. The same target for total hero memory is incompatible with this schedule.** The 128 MiB limit concerns an individual storage binding.

---

# Sprint 1 — Repair the reusable material library

**Scope:** one cohesive material revision. Zero Rust changes. Preserve exported `.loft` signatures and existing consumer scenes.

## 1A. Fix biased glint counts and the energy transition

**Files**

- `stdlib/materials/glint_ggx.wgsl`
- `stdlib/materials/glint_ggx.loft`
- `stdlib/materials/dfg_lut.wgsl`

### `glint_count`

The existing positive-count approximation is biased.

For \(n=2,p=0.5\), the probability of a hit is 0.75. The conditional count approximation has expectation 1.5 by symmetry.

\[
E[\hat N]=0.75(1.5)=1.125,\qquad E[N]=1.
\]

This is a direct **12.5% bias** in a trivial case.

Implement the exact hit probability with its stable small-probability series. Given a hit, enforce conditional expectation

\[
E[N\mid N>0]=\frac{np}{1-(1-p)^n}.
\]

Start with the deterministic conditional mean, then introduce a bounded mean-preserving conditional distribution if variance matching warrants it. Do not apply a final asymmetric count clamp.

Audit the finite random-number resolution for rare events. Preserve a common surface seed under view/light reversal.

### `glint_distribution` and `eval_glint_ggx`

- Retain the existing spatial interpolation initially.
- Fade stochastic variation while preserving the expected distribution.
- Remove view-only compensation multiplied by the fade factor.
- Replace the runtime 64-sample `glint_directional_albedo` integration.
- Use a symmetric, independently validated directional-albedo completion.
- Keep the white-conductor and absorbing-conductor cases distinct.

The current public evaluator does not receive a LUT. Preserve that ABI with an internal fitted approximation or a separately exposed LUT-aware evaluator.

**Gate:** Monte Carlo count bias below 1% above the numerical rare-event floor, no energy discontinuity exceeding 1% through the existing 12–64 transition, and no observable reciprocity discrepancy beyond `f32` tolerance under fixed footprints and seeds.

## 1B. Repair Continuum energy and moment use

**Files**

- `stdlib/materials/continuum.wgsl`
- `stdlib/materials/continuum_granite.wgsl`
- `stdlib/materials/continuum_bronze.wgsl`

### `continuum.wgsl`

The existing implementation already has valuable machinery.

- `continuum_pullback` transports raw moments.
- `continuum_reconstruct_moments` reconstructs and projects covariance into the PSD cone.
- `continuum_fold_residual_variance` handles extra unresolved detail.

Preserve these contracts.

For anisotropic consumers, retain the full covariance, transport through the appropriate surface Jacobian, and use a calibrated mapping to GGX axes. A reasonable initial approximation is

\[
\alpha_j^2 = E[r^4]+\lambda_j(C)+C_{\mathrm{lost},j}.
\]

This preserves the existing trace convention in the isotropic case.

The session's proposed universal factor of two has no general justification for GGX. Its unrestricted slope distribution has divergent second moments. Calibrate against explicitly band-limited distributions and integrated appearance.

Never first fold the covariance into `r_eff` and subsequently add the same eigenvalues.

Repair `continuum_fast_far_brdf` using actual directional specular energy. Couple diffuse transmission on both incident and outgoing directions.

### `continuum_bronze.wgsl`

At lines 371–373 and 427, the double attenuation is worse than the ledger suggests.

For cuprite fraction \(c\), the stored diffuse term already contains \(0.62c^2\). The BRDF multiplies by \(0.62c\) again.

Use a directly weighted diffuse population

\[
\rho_d=(1-v)0.62c\,\rho_\text{cup}+v\rho_\text{verd},
\]

where \(v\) is verdigris coverage. Apply Fresnel transmission once.

Also:

- Replace the view-only powder term with a reciprocal budgeted contribution.
- Derive brush and grit rejected variance from their actual procedural expressions.
- Use approximately 0.0874 and 0.3818 as initial noise-variance coefficients, verified against the implemented noise.
- Preserve the chosen geometric-mean roughness under directional brushing.

### `continuum_granite.wgsl`

- Repair runoff and vein filtering around `granite_joint_set` and `continuum_granite_macro`.
- Integrate the original fixed-width profile over the footprint.
- Preserve mean flake area when detail becomes unresolved.
- Keep a separate continuous flake contribution if its reflectance differs from the host.
- Correct `continuum_granite_direct` through a consistent projected-area measure.

The note's simple width ratios are approximations. Its suggested symmetric minimum-cosine blend also requires an energy and measure derivation before adoption.

**Memory gate:** retain the existing 20-byte Continuum record. At 174,762 records this occupies approximately 3.33 MiB. Adding the proposed 16 bytes per record produces approximately 6 MiB and violates the advertised 5 MiB ceiling.

## 1C. OpenPBR — Fix the expensive path carefully

**Files**

- `stdlib/materials/openpbr.wgsl`
- `stdlib/materials/dfg_lut.wgsl`
- `scenes/smoke_openpbr.loft`
- `scenes/smoke_openpbr_sota.loft`

`openpbr_prepare` performs 128-sample anisotropic integration whenever the two roughness axes differ. `op_coat_albedo` retains another 48-sample integration.

Those are genuine optimization targets.

The proposed fast anisotropic lookup, however, fails a simple near-normal test.

I independently reconstructed the VNDF integration and the proposed effective-roughness mapping with \((\alpha_x,\alpha_y)=(0.64,0.16)\).

| View | Reference directional albedo | Proposed fast lookup |
|---|---:|---:|
| Exact normal | ≈0.7223 | ≈0.8603 |
| \(v_{xy}=(0.0002,0)\) | ≈0.7223 | ≈0.7076 |
| \(v_{xy}=(0,0.0002)\) | ≈0.7223 | ≈0.9227 |

The underlying physical response is continuous. The proposed azimuth-dependent approximation changes by approximately 0.215 across an almost imperceptible view rotation.

This independently reproduces a blocking defect in the fast approach.

The retained `eng1_aniso/metrics.json` is promising for cost reduction. Its 800×500 hero medians are approximately 9.39 ms baseline, 19.93 ms with the expensive path, and 9.88 ms with the lookup approximation. Its reported 31.9% relative image difference measures change, without establishing improved accuracy.

**Implementation order**

1. Preserve `op_aniso_dfg` as the numerical reference.
2. Remove unnecessary evaluation of the isotropic lookup before the anisotropic branch.
3. Fit a continuous function of geometric-mean roughness, aspect, view cosine and a vanishing-at-normal azimuthal term.
4. Restrict the fast approximation to its validated parameter domain.
5. Keep sampler mixture probabilities and `openpbr_pdf` synchronized.
6. Optimize the coat separately after measuring its contribution.

`dfg_lookup` currently performs four manual `textureLoad` operations. Account for those actual accesses.

### Sprint 1 acceptance gates

| Gate | Required result |
|---|---|
| Raw moment rotation, projection, bilinear and trilinear filtering | Existing verification passes, including opposite-mean child footprints |
| PSD covariance | No negative eigenvalue below −\(10^{-6}\) in `f32` |
| White lossless furnace | Directional energy within 1% across validated domain |
| Absorbing materials | No energy gain over physical reference |
| Reciprocity | Relative discrepancy below \(10^{-4}\) outside numerical floor |
| Anisotropic DFG | p95 absolute directional-albedo error <0.005, maximum <0.015 |
| Normal-incidence continuity | Difference <0.001 around the test above |
| Zoom | Mean integrated luminance drift <2% against supersampled reference |
| ABI | Existing consumer signatures and table strides unchanged |
| Performance | No new per-hit stochastic integration loops |

Use the existing:

- `scenes/continuum_moment_verify/run_verify.py`
- `tools/tests/test_continuum_materials_compile.py`
- `tools/loft-verify/optics/furnace.loft`
- `scenes/smoke_openpbr{,_sota}.loft`

Update the old far-BRDF analytical expectation in `run_verify.py:134` only after establishing the corrected independent reference. Confirm that compilation tests actually execute.

Run `tools/check.sh static` and the combined `tools/check.sh full` once after integration.

**Explicitly skip:** Volterra visibility, blind inversion, universal Kac–Rice replacement, automatic AWD and additional Continuum storage channels.

---

# Sprint 2 — Vera GNM and Skyrim Max portrait

## 2A. Recover one reproducible portrait configuration

Use these roots.

```text
H = out/aaa_hero_unified/
P = ../skyrim_max/output/human-plan/experiments/skin/
```

The original `H/tables/` is missing the required populated asset set in this checkout. The sibling project retains rebuilt inputs under `P/loft_out/aaa_hero_unified/tables/`.

Reconcile `H/bake_unified_tables.py`, `H/build_grooms_v2.py`, `P/rebuild_tables.sh`, and the corresponding asset manifests. Verify topology, counts, table lengths and hashes before comparing images.

Freeze two baselines independently.

1. Original Loft portrait with its original shading and 48k groom.
2. Current Skyrim Max portrait with the measured-color refit and expression folds.

`P/patch_shader.py` already implements several of the claimed future wins. Port the resulting authored shader logic once. Eliminate the dependency on repeated source-string surgery in the production workflow.

The current visible problems are clear in `H/renders/human_fair_groomed.webp` and the sibling round-six sheets.

- Uniform wire-like hair and a ruler-straight hairline.
- Abrupt beard boundaries and wedge-shaped eyebrows.
- Overbright eye whites and weak lid integration.
- Gray posterior teeth.
- Excessively parallel under-eye creases in some directional views.
- Insufficient geometric identity differentiation.

These dominate the next quality increment.

## 2B. Ship a 42.58 MiB complete atlas

**Files**

- `H/bake_unified_tables.py`
- `P/bake_skin.py`
- `P/bake_folds.py`
- `H/gnm_face_unified.wgsl`
- `H/gnm_hero_unified.loft`

The current sibling `skin.json` specifies 13,947,904 `vec4f` rows, or 223,166,464 bytes.

T02's smaller layouts drop the fourth original slice containing scalp follicles, beard follicles, mesoscopic creases and roughness variation. Those are live inputs, including additional crease-gradient samples.

Preserve them.

### Proposed exact binary contract

One existing `FaceAtlas` storage binding at `@group(1) @binding(8)`, changed to `array<u32>`. Use a single-word Loft table row.

```loft
struct Word { value: u }

table(FaceAtlas, row: Word, capacity: 11162640,
      from: "tables/FaceAtlas_packed.bin")
```

| Region | Start word | Dimensions and levels | Encoding | MiB |
|---|---:|---|---|---:|
| Header | 0 | 16 words | Version, dimensions, offsets, crop and scale contract | 0.00006 |
| N | 16 | Four 1024² slices, three levels | Four bytes per texel | 21.000 |
| S | 5,505,040 | 1024² through 128² | Eight-byte anisotropic moments | 10.625 |
| T | 8,290,320 | 1024² through 128² | Four-byte pigment/roughness deltas | 5.3125 |
| W | 9,682,960 | 1024² through 128² | Four-byte fold slopes/depth | 5.3125 |
| D | 11,075,600 | 256² through 32² | Four-byte direction/mix/mask | 0.3320 |
| **Total** | **11,162,640 words** | | **44,650,560 bytes** | **42.5821** |

This leaves approximately 2.42 MiB below the requested ceiling.

**Packing requirements**

- N retains all original fields. Encode signed double-angle directions explicitly and remap non-unit thickness and metric ranges.
- S uses signed-square-root slope means, cavity, signed correlation and `pack2x16float` diagonal central variances.
- T uses signed-square-root blood, brown and roughness deltas plus mask.
- W retains fold gradients and depth, with the fourth channel initially reserved.
- D retains the two direction coordinates, mixing parameter and validity mask.
- N uses full atlas coordinates. The remaining layers use the exact `skin.json` crop and derivative scaling.

Generate S from the original 2048² slopes. Accumulate raw moments in high precision during baking.

For **every decoded tap**, reconstruct

\[
Q=C+\mu\mu^T.
\]

Interpolate \(\mu\) and \(Q\), then reconstruct

\[
C_{\mathrm{filtered}}=\overline Q-\bar\mu\bar\mu^T.
\]

Direct interpolation of the encoded square-root means, correlations or central variances loses the between-texel variance.

The current atlas is a storage buffer, so all such filtering is explicit shader work. Compressed byte count alone cannot establish an actor-time improvement.

**Acceptance:** no unexpected saturation, no seam leakage, no sign flips in folded directions, and an A/B against the 2048² slope reference before accepting the resolution reduction.

## 2C. Integrate the known skin and expression wins

**Files**

- `H/gnm_unified_rig.wgsl::normals_strain`
- `H/gnm_face_unified.wgsl::build_frag`
- `H/gnm_face_unified.wgsl::fs_opaque_aaa`
- `H/gnm_hero_unified.loft`
- `P/fit_color.py`
- `P/measure.py`

Preserve the sibling's working ABI.

| Resource | Contract |
|---|---|
| `Normals` | 35,642 `vec4f` rows |
| First 17,821 rows | Existing normal, AO and strain encoding |
| Second 17,821 rows | Symmetric \(F^TF-I\) components and reserved scalar |
| `Frag.m3` | Interpolated rest-frame deformation measure |
| `Lens[2].z` | 0 original, 1 measured skin, 2 measured skin plus folds |
| `PoseParams` | Existing 24 `vec4f` rows |
| `DrapeBasis` | Existing seventeen-row per-active-vertex contract |
| `PoseParams[19..22]` | Sixteen compatible deformation coefficients |

Integrate in this order.

1. Measured dermis and melanin refit.
2. Correct dark-skin lip pigmentation.
3. The measured single-lobe skin response and calibrated softbox shape.
4. Packed S/T fields with one variance accounting path.
5. Authored directional folds and rest-frame compression.
6. Reduce excessive under-eye repetition through authored field changes.

Audit every use of `sk_on` versus the species-aware `sk_w`. The sibling patch currently uses both. Human skin relief must not accidentally leak into the orc branch.

**Skip the six-band runtime model until it independently beats this baseline.**

## 2D. Fix existing eye, SSS and teeth defects

These are unusually high-return corrections.

### GGX denominator

`H/gnm_face_unified.wgsl:295–305`

For the 0.028 tear roughness, the shader clamps \(\alpha\) to 0.0025. At the peak, the existing denominator floor suppresses the analytical NDF by approximately **25,600×**.

Use a numerically stable `f32` evaluation of

\[
d=(1-n_h^2)+\alpha^2n_h^2.
\]

Regularize the finite light source and pixel footprint. Simply removing the floor would create severe point-light fireflies.

### Cornea

`H/gnm_face_unified.wgsl:918–922,1087–1130`

`H/gnm_unified_post.wgsl:119–123`

- Remove exterior wet-coat reflection from the submerged eye.
- Evaluate the corneal reflection and tear meniscus once.
- Replace the painted white tear contribution.
- Apply matched light-entry and view-exit transmittance.
- Derive lid occlusion from actual eye and lid pose.
- Keep iris enhancement directional and energy-bounded.

### Burley SSS

`H/gnm_unified_post.wgsl:85–115`

`stdlib/materials/dermis.wgsl`

The first radial sample is 0.0775 mm. For sufficiently small blue-channel diffusion lengths, the profile's \(16d\) cutoff can occur before that first sample.

The current normalization then resolves the affected channel toward zero.

Integrate a central radial bin explicitly and use per-channel center fallback when valid profile weight vanishes. Test a constant irradiance plate across the full pigmentation and radius range.

### Ear transmission

`H/gnm_face_unified.wgsl:1048–1051`

`back_rim` already includes `rim_vis`, after which the complete expression is multiplied by `rim_vis` again. That same final factor incorrectly gates the key contribution.

Apply independent visibility once to each light.

### Teeth

Correct the posterior tooth indirect component using calibrated warm interreflection and aperture visibility. Preserve direct enamel illumination and the existing corner attenuation.

**Defer:** Airy film, spectral iris, explicit caustic tracing and random-walk ears.

---

## 2E. Replace the hair bottleneck in measured stages

### Stage 1 — Separate groom quality from rendering quality

Use the same root positions and deterministic parent locks to build a high-quality thin-strand reference.

`P/patch_hair.py` already provides a useful comparison, although its copied strands retain original shadow geometry.

Verify physical units carefully. A 0.07 mm diameter is **0.007 cm**.

Make the hairline uneven, vary parent-lock spacing, taper the beard boundary, break up eyebrow silhouettes and preserve single lashes.

The existing 48k-strand layout should be reclassified into actual populations. An initial straight-groom budget is

\[
26{,}000(12)+19{,}160(4)+2{,}840(3)
=397{,}160\text{ segments}.
\]

That implies 445,160 control points. Confirm actual per-group counts, especially lashes, before allocation.

Use projected curvature and chord error to subdivide curls. Twelve segments are insufficient for every groom.

### Stage 2 — Prototype compute coverage without PKM

**Proposed files**

```text
stdlib/groom/curve.wgsl
stdlib/groom/tile.wgsl
stdlib/groom/tile.loft
out/aaa_hero_unified/gnm_hair_solid.wgsl
out/aaa_hero_unified/gnm_hero_unified.loft
out/aaa_hero_unified/gnm_unified_post.wgsl
```

Implement one deterministic count → scan → scatter → resolve pipeline.

| Resource | Initial contract |
|---|---|
| `TileSeg` | 48 bytes, three aligned 16-byte records |
| Stable segment identity | Source strand and segment index |
| `TileCounts` | 4,096 u32 |
| `TileOffsets` | 4,097 u32, including total |
| `TileSegIds` | Initially 2,097,152 u32, with overflow reporting |
| Workgroup cache | 128 × 48 bytes |
| K front fragments | Eight depth/identity/payload records per lane |
| Optical depth and moments | `f32` |
| `HairResolved` | Premultiplied `rgba16f` |
| Depth | Linear metric camera depth for moments, consistent projected depth for opaque rejection |

Remove the fixed 450k visibility assumption. Allocate by proven input bound or process bounded chunks. For overflowing reference regions, use a deterministic slower rerasterization path. Never silently discard strands.

Preserve exact front-fragment ordering using `(depth, stable_id)`. Deterministic accumulation requires deterministic bin ordering or an equivalent reproducible reduction.

Start with an exact slow reference and three measured variants.

1. K=8 with exact tail opacity and simple weighted color.
2. K=8 with centered Laplace weights.
3. K=8 with a selectively replayed depth-conditioned tail.

Promote the simplest method meeting the image gates.

### Stage 3 — Cheap directional shadows

Keep a distinct light-space projection before `actor`.

Use a compact light-space opacity representation, optionally depth-sliced, consumed as a sampled texture. This preserves the existing actor storage-buffer budget.

Camera-space hair resolve runs after opaque Z is available.

Remove `HairSolid`, `HairFringe`, `HairZ` and the corresponding duplicate camera draws only after reference parity. Keep the existing raster implementation available for diagnostic comparison.

### Stage 4 — Optimize shading

The present `comb` path evaluates expensive multi-light hair shading across the original 768k control points.

`hair_marschner.wgsl::hair_mp` contains substantial Bessel evaluation work. The hero's `eval_hair_12pt_3lights` amplifies this cost.

Hoist material-dependent terms, tabulate validated longitudinal responses, and evaluate shading at adaptive control points. Share the same projected-scattering convention between `hair_scattering` and `hair_eval`; accidentally applying their cosine conversion twice is a serious risk.

Implement PKM only after obtaining a directional 3D reference proving that it improves this simpler solution.

---

## 3.2 Realistic Apple M4 budget

These are **engineering planning estimates**, based on workload and existing artifacts. They are not measured exclusive timings.

| Component | Initial optimized 48k estimate | Stretch allocation |
|---|---:|---:|
| Rig, geometry and face shadows | 0.9–1.6 ms | 1.1 ms |
| Face, eye and teeth shading | 4.8–6.8 ms | 5.0 ms |
| SSS, composite and display | 0.8–1.4 ms | 1.0 ms |
| Hair deformation and shading | 1.5–2.6 ms | 1.4 ms |
| Hair projection and binning | 0.6–1.3 ms | 0.7 ms |
| Directional hair opacity | 0.6–1.2 ms | 0.7 ms |
| Hair K-buffer and resolve | 3.3–5.5 ms | 2.7 ms |
| **Planning sum** | **12.5–20.4 ms** | **12.6 ms** |

My expectation for the first functioning 48k compute version is **approximately 15–19 ms**. Reaching below 14 ms is plausible with successful shading reuse, conservative rejection and controlled tail replay.

For 100k strands, budget **10–18 ms for hair alone** until counter measurements demonstrate better scaling. Dense curled hair may exceed this.

The single most important performance decision is to make **48k the shipping optimization target and 100k the stress test**.

### Kill criteria

- Hair-only p95 exceeds 8 ms at 48k after shading reuse and binning optimization.
- More than 0.1% of portrait tiles enter overflow fallback during normal views.
- The replay method costs more than 1.5 ms while producing negligible visible improvement.
- Replacing the atlas increases `actor` time by more than 0.5 ms without an identifiable visual gain.

If compute coverage misses the first criterion, retain the improved groom and shading work, then evaluate hardware rasterization with reduced geometry and a simpler transparency approximation.

---

## 3.3 Exact final verification gates

### Numerical and GPU gates

| Test | Acceptance |
|---|---|
| Skin atlas bytes | **44,650,560 or fewer** |
| Storage-buffer budget | ≤8 per stage |
| Portable workgroup memory | ≤16 KiB |
| Hair reference loss | Exactly zero silently dropped references |
| Invalid floating-point outputs | Zero |
| Determinism | Identical fixed-input frame hashes across repeated executions in the same configuration |
| Hair coverage | <2% integrated opacity variation under continuous strand rotation |
| Hair reference | Mean absolute display error <2 codes, p95 <6 codes on hair pixels |
| Adversarial compact bundle | <6 codes against sorted reference |
| SSS constant plate | <0.5% channel error |
| Pose transitions | Zero inverted elements in offline deformation reference, no visible lip/tooth penetration |
| Frame time | **Exclusive whole-frame p95 <14 ms**, native 1024² |
| Core Rust | **0 LOC changed** |

Use the existing Loft offline checks and shared scheduling tools. For the final performance gate, run the GPU through `agent-build --zero-contention` and `tools/gpu_lock.sh`, using the same release executable, adapter, precision, scene, resolution and overrides for both sides.

Collect at least 300 measured frames after warmup. Record median, p95, worst frame, pass counters, active segments, references, maximum tile occupancy, overflow counts and replay fraction.

Do not compare that exclusive run directly with the original contended profile.

### Visual gates

Freeze exposure, camera, lighting and tone mapping. Produce randomized blind A/B pairs for each individual change.

| Shot | Defect being isolated |
|---|---|
| Fair portrait, studio | Waxiness, periodic pores and highlight response |
| Dark portrait, studio | Vinyl forehead, lost color variation and orange lips |
| Both skin tones, hard lateral key | Directional roughness and fold amplitude |
| Extreme eye close-up, gaze sweep | Double highlights, lid shadow and white eye band |
| Open smile, profile and three-quarter views | Posterior teeth, lip contact and drape |
| Hairline and beard close-ups | Wire geometry, abrupt boundaries and skin leakage |
| Dark hair against bright skin | Tail truncation and ghost skull |
| Blond and silver hair, rotating side light | Directional scattering and energy gain |
| Orc snarl and blink | Species-gating regressions and tusk contact |
| Native-resolution moving portrait | Shimmer, temporal reordering, mip transitions and silhouette stability |

Score native-resolution output separately from supersampled output. Use lossless inputs for numerical differences and WebP q95 for review sheets.

The newer sibling review already puts fair skin around 7, dark skin and expressions around 6, and hair around 5. Moving the combined portrait to **8.5/10** requires improved hair authoring, eye integration, expression quality and identity geometry in addition to optical accuracy.

I would require a blinded owner assessment of at least 8.5 overall, with no major category below 8, before calling that objective achieved.

---

# 4. What I would authorize tomorrow

| Priority | Work | Expected value |
|---:|---|---|
| 1 | Repair glint conditional expectation, far-BRDF energy, and bronze attenuation | High-confidence correctness |
| 2 | Restore a reproducible combined portrait baseline | Essential |
| 3 | Implement complete 42.58 MiB atlas | High-confidence memory reduction |
| 4 | Integrate existing measured skin and directional folds | Demonstrated visual improvement |
| 5 | Fix cornea, tear, SSS and ear visibility defects | High visual return |
| 6 | Author a physically thinner, less uniform reference groom | Largest appearance opportunity |
| 7 | Prototype deterministic compute hair and directional opacity | Largest performance opportunity |
| 8 | Optimize anisotropic OpenPBR behind numerical gates | Useful reusable optimization |
| 9 | Develop the narrow Kac–Rice paper independently | Genuine research potential |

**Freeze everything else for these two sprints.**

The strongest contribution of this session is the identification of where Loft loses statistical information, energy consistency and rendering time. Its weakest contribution is the attempt to turn every promising approximation into a theorem and every operation count into an M4 benchmark.

The immediate path to a substantially better portrait is clear enough to execute without additional frontier mathematics. The `<45 MiB` atlas target is defensible. The `<14 ms` frame target is aggressive but credible at 48k strands. The `8.5/10` visual target remains an artistic and geometric validation problem as much as a shader problem.