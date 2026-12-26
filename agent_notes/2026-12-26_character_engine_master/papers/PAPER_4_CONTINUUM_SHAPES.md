# Multi-Scale Continuum Shapes: Diffeomorphic Macro-Warps, Pinned Adaptive Subdivision, Conservative Silhouette Shells, and Curvature-Coupled Appearance

*Anonymous submission for review*

## Abstract

A blink can close in projection while the lids separate in depth. A displacement shader can recover every sampled normal and still miss the silhouette. We move large features with an ambient diffeomorphism and represent fine relief as a bounded graph inside a known tube. A pinned mesh carries material points. An expanded projection admits newly covered rays. We evaluate expressions at their finite endpoints, seat rigid parts and enforce local separation. Signed curvature and inward relief select reciprocal cavity responses.

Of 496,400 skin triangle cases on contact-conditioned inputs, direct displacement reverses 17,654 and guarded displacement reverses 0, at substantial cost in amplitude. On a mean-head shear challenge, worst per-case p95 right-outline error rounds upward to 0.000328 px on CPU. In a sealed control, linearization leaves 24.89 mm of depth separation where finite evaluation gives 0.00 mm. In the posed test, peak paired separation is 0.1213 mm after contact. Exterior checks pass on prescribed paths, yet 811 front-visible eye–socket segments remain. Independent material tests give a peak sampled white-furnace return of 0.6928. Perceptual quality and integrated performance remain open.

**CCS concepts** · Computing methodologies → Shape modeling, animation, visibility, reflectance modeling.  
**Keywords** · facial deformation, signed distance, reach, subdivision, silhouette, contact, microgeometry

![A fitted clay head, a sheared contour, a roaring face and a chalk deposit. Beneath them are wavelength, sampling, contact and relief diagnostics.](paper4_teaser_continuum_shapes.webp)

*Figure 1. Shape to appearance.* (a) CPU Cave Troll fit and normalized band heights, longest first. (b) Metal shear challenge above doubled incident edge length and focal radius. (c) Metal Uruk roar above stress Troll lip margins seen frontally and in profile. Orange denotes addition, cyan the corrected endpoint. (d) Metal chalk swatch above mean curvature, inward residual and grime. The strips are separate diagnostic experiments. [Source crops](teaser_sources.json)

## 1. Introduction

A sculptor advances the brow while preserving a blink. The lids now traverse a steep depth field. Evaluating its derivative at the open eye extrapolates one slope over the entire excursion. Looking down the displacement axis hides exactly this error.

Two related ambiguities motivate our representation. Inside a rasterized triangle, better interpolation cannot shade a ray outside the original projection. At a pore, inward and outward relief can share a slope distribution yet expose different surfaces to light and dirt.

We distinguish the map moving a point, the mesh carrying it, the set of candidate rays and the optical response. Each admits a separate falsification test.

**Contributions**

* **Shape.** We separate 10–100 mm ambient edits from 0.3–10 mm relief and derive an embedding condition and physical Hessian for a normal graph over a warped surface. We measure amplitude lost when the graph carries all four bands.
* **Sampling.** We pin an adaptive Loop stencil and expand coverage before testing residuals at 2–100 mm. On the raw mean, new disjoint-parent pairs fall from 68 to 0 at 43,580 vertices. Clipping the shell isolates support error.
* **Motion.** We evaluate $F(p+d)$, register target hinges in $SE(3)$ and test 49,453,600 face intervals. The stress roar goes from 63 new lip pairs under addition to 0 after finite transfer and constraints.
* **Appearance.** We use curvature, area change and signed residual height to select 228 B cavity responses and couple relief to a clamped two-node Hermite fold model.

The Apple M4 Metal minima are 0.031 ms for gather and 0.021 ms for endpoint transport in separate profiles. The static roster and motion rig share a fitted input but evolve separately. Their timings cannot be combined into an animated result.

## 2. Related work

**Editing and motion.** [Sumner and Popović (2004)](https://homes.cs.washington.edu/~jovan/papers/sumner-2004-dtt.pdf) transfer per-triangle transformations through correspondences and reconstruct consistent target positions. Here a shared material registration supplies a pointwise map, so an expression has an endpoint even before we triangulate. Mean value coordinates [Ju et al. (2005)](https://www.cs.rice.edu/~jwarren/papers/meanvalue.pdf) let an artist move an enclosing cage. Linear blend skinning averages transforms, while [Kavan et al. (2008)](https://users.cs.utah.edu/~ladislav/kavan08geometric/kavan08geometric.html) blend dual quaternions to improve rotational behavior. A good rotational interpolant alone leaves the location of a target hinge undetermined. The additive coupling layers of [Dinh et al. (2014)](https://arxiv.org/abs/1410.8516) already supply the triangular Jacobian and subtraction inverse used by our transverse shears.

**Head models.** FLAME [Li et al. (2017)](https://flame.is.tue.mpg.de/) combines identity, articulation and corrective shapes. [GNM Head](https://github.com/google/GNM/blob/main/gnm/shape/README_HEAD.md) supplies our indexed mesh, expressions, regions, eyes and oral anatomy. We retain its indexing and test whether localized fields predict held-out anatomy.

**Subdivision, shells and distance.** [Loop (1987)](https://www.microsoft.com/en-us/research/publication/smooth-subdivision-surfaces-based-on-triangles/) gives the triangular refinement masks. [Lee et al. (2000)](https://hhoppe.com/proj/dss/) separate a smooth subdivision domain from a scalar displacement field. [Porumbescu et al. (2005)](https://doi.org/10.1145/1073204.1073239) map detail through corresponding volumetric shells. Our shell is a conservative set of projected candidates with a field-specific intersection test. It needs neither a volumetric parameterization of the entire head nor a smooth limit surface at a pinned seam. We use reach in the sense of [Federer (1959)](https://doi.org/10.2307/1993504). It accounts for competing nearest points as well as local curvature.

**Contact.** [Li et al. (2020)](https://ipc-sim.github.io/) couple nonpenetration to variational time stepping in Incremental Potential Contact. We prescribe poses without a force law and test the chords of the corrected mesh independently.

**Appearance.** [Walter et al. (2007)](https://www.cs.cornell.edu/~srm/publications/EGSR07-btdf.html) give the GGX distribution, and [Heitz (2014)](https://jcgt.org/published/0003/02/03/) relates masking to projected visible area. Statistical microsurface walks [Heitz et al. (2016)](https://doi.org/10.1145/2897824.2925943) and explicit precomputed microgeometry visibility [Heidrich et al. (2000)](https://www.cs.ubc.ca/~heidrich/Projects/HFVisibility/) retain different information. We inherit the reciprocal graph of *Certified Recolorable Micro-Cavity Transport in 228 Bytes* and the signed fold construction of the companion buckling study. The continuum interface below specifies how macroscopic geometry selects an optical response and which measured properties survive that selection.

## 3. Shape as an ambient map followed by a graph

### 3.1 Domains, signs and scale

Coordinates are millimetres with $Y$ up and $Z$ toward the viewer. On the warped base $M$ let $N$ point outward and $S=D_M N$ have eigenvalues $\kappa_i$ (positive on a sphere). Signed distance $d$ increases inward. In a regular tube
$$
E(p,d)=p-dN(p),\qquad \pi(E(p,d))=p,\qquad
\Phi(x)=d(x)-h(\pi(x)).
$$
A positive $h$ cuts inward. The signed distance field (SDF) belongs to the base. The defining function $\Phi$ generally lacks unit gradient.

Nominal periods are 30–100 mm (macro), 10–30 mm (meso), 2–10 mm (fine) and 0.3–2 mm (micro). We assign the long pair to ambient shape, the short pair to tubular relief where clearance allows. Windows and curved phase broaden the spectrum. These are authoring scales, with each boundary feature assigned once.

### 3.2 An invertible carrier

**Proposition 1.** Let $F$ be the composition of an affine map with positive determinant and finitely many updates $U(u,r)=(u+g(u,r),r)$ in possibly permuted coordinates. Suppose $g$ is $C^1$, bounded as a function of $u$ on each fixed line, and $1+g_u\ge m>0$. Then $F$ is a global orientation-preserving diffeomorphism and $\det DF\ge\det A\prod_j m_j$, with $A$ the affine linear part.

*Proof.* The scalar mean value theorem bounds output separation on a line below by $m$ times input separation. Bounded displacement gives limits of opposite sign at the two ends of the line. Thus each target on that line has exactly one source. The implicit function theorem makes these inverses jointly differentiable. The last rows of $DU$ are coordinate rows, so its determinant is $1+g_u$. Conjugating by a coordinate permutation preserves the determinant. Reverse the stages to invert the composition and apply the chain rule. $\square$

Replacing $g$ by $tg$ for $0\le t\le1$ gives slope at least $\min(1,m)$ and velocity $g(U_t^{-1}(x))$ in the moving coordinate. A shear can preserve volume while its minimum singular value approaches zero.

A Gaussian $a\exp(-\|x-c\|^2/(2r^2))$ has derivative magnitude at most $|a|\exp(-1/2)/r$. Sum bounds on overlapping strokes including envelope derivatives to obtain $L$. The static roster splits a stroke into $n>L$ successive updates. Their product bound is $(1-L/n)^n$. Reevaluation changes the sculpt. The static Cave Troll lower bound of 0.0002287 illustrates how weak a positive bound can be.

For fitted motion subjects, regress an affine on exterior vertices, then fit 12 transverse Gaussians per axis by ridge regression with farthest-sampled centres. Each addition leaves its kernel inputs invariant. Its inverse subtracts the same value. Store $x_i=F^{-1}(V_i)$ for fitted positions $V_i$. This preserves all unseated points without requiring the shears alone to fit the detail.

The stress controls use mean vertices. A saturated cubic smoothstep of span $w$ has slope at most $3/(2|w|)$. Lateral widening has nonnegative displacement derivative. Vertical stretch of gain $s$ has disjoint ramps with maximum pivot distance $D_j$ over width $w_j$. Only the recess of depth $a$ and width $w_z$ subtracts in depth. Thus
$$
m_x=1,\quad m_y=1-\tfrac32s\max_j(D_j/w_j),\quad m_z=1-3a/(2w_z).
$$
The [control fields](../../wave_b/lane_28_diffeo_expr_transport/b2_flow.py) give 0.67857 without vertical stretch and 0.39357 with it, the lowest motion bound. Independent rigid charts lie outside this proof.

### 3.3 Reach and a bounded residual

**Proposition 2.** Suppose $M$ is a closed embedded oriented $C^3$ surface with certified reach at least $R>0$. Equivalently for this construction we may supply an injective regular normal tube of radius $R$ with $|\kappa_i|\le R^{-1}$. Let $h\in C^2(M)$, $|h|\le\eta R$ and $\|\nabla_M h\|\le s$ with $0<\eta<1$. The graph $G(p)=E(p,h(p))$ is embedded. In $|d|\le\eta R$ the defining function satisfies
$$
1\le\|\nabla\Phi\|\le \sqrt{1+s^2/(1-\eta)^2},\qquad
\det(I-dS)\ge(1-\eta)^2.
$$

*Proof.* The tube projection is a continuous left inverse of $G$. In a principal frame write $a_i=1-d\kappa_i$ and $A_d=I-dS$. The columns of $DE$ are $a_i e_i$ and $-N$. The tangential projection of $DG$ is $A_h$, with both factors at least $1-\eta$. Thus the graph is an immersion and the left inverse makes it an embedding. Differentiating $\Phi\circ E=d-h$ gives
$$
g=-A_d^{-1}\nabla_M h,\qquad \nabla\Phi=g-N.
$$
Orthogonality and the spectral bound give the inequalities. The same argument applies to each graph $th$ for $0\le t\le1$. $\square$

For each prefix of a sum of heights with absolute amplitude bound $B$ and slope bound $D$, a common chart gain
$$
\gamma=\min\{1,\eta R/B,s/D\},\qquad \eta=1/5,\quad s=2/5
$$
suffices for joint prefix bounds, omitting zero denominators. The inner tube then has factors at least $4/5$, determinant at least $16/25$ and gradient norm at most $\sqrt{5/4}$. At fixed footpoint Newton returns $h$ in one step. A general ray can have multiple roots, and a step based on this gradient bound must stay inside the tube.

Parallel sheets can coincide with determinant 1. Moving a sphere through its centre leaves two negative factors and product 1 in the test. Endpoint determinant alone misses both failures.

### 3.4 Differentiating the entire composition

At the chart origin take geodesic coordinates with principal axes. Subscripts on $h$ denote covariant derivatives and $H_\Phi$ is the ambient Hessian. Twice differentiating the pullback yields
$$
\begin{aligned}
a_i a_j (H_\Phi)_{ij}
  &=-h_{ij}-a_i\kappa_i\delta_{ij}
      +d\langle g,(\nabla_{e_i}S)e_j\rangle,\\
(H_\Phi)_{iN}&=-\kappa_i g_i/a_i,\qquad (H_\Phi)_{NN}=0 .
\end{aligned}
$$
Indeed $E_{ij}$ has normal component $-a_i\kappa_i\delta_{ij}$ and tangential component $-d(\nabla_{e_i}S)e_j$ at the origin. Subtract $\nabla\Phi\cdot E_{ij}$ from $-h_{ij}$ and divide by the two scale factors. The mixed derivative follows from $E_{id}=-\kappa_i e_i$. Dropping the derivative of $S$ is exact at the origin of an osculating quadratic Monge patch in its tangent frame. It is generally wrong on a spatially varying smooth base.

Let $Q$ have orthonormal columns spanning $\nabla\Phi^\perp$ at $d=h$. The outward normal, shape operator, mean and Gaussian curvatures and area ratio are
$$
n=-\nabla\Phi/\|\nabla\Phi\|,\quad
S_h=-Q^T H_\Phi Q/\|\nabla\Phi\|,\quad
H=\tfrac12\operatorname{tr}S_h,\quad K=\det S_h,\quad
J_A=\det A_h\,\|\nabla\Phi\|.
$$
For the last identity use $DG^TDG=A_h^2+\nabla h\nabla h^T$ and the matrix determinant lemma. This area ratio is relative to the base on which the graph was evaluated. A total material strain also needs the tangential area of the preceding deformation relative to rest.

The phase carrier uses $u=2|\theta-\lfloor\theta+1/2\rfloor|$ and $b=1-6u^2+4u^3$. Periodic joins are $C^2$. Its largest absolute phase derivative is $6$, so a sum of constant-amplitude waves with phase gradients bounded by $1/\lambda_j$ admits $D=\sum_j6|b_j^{\rm amp}|/\lambda_j$. A varying amplitude adds its own gradient term. For scalar composition $\psi(f)$ the Hessian is $\psi' H_f+\psi''\nabla f\nabla f^T$. In particular the compact blend
$$
m(a,b)=\min(a,b)-w\,t^3/6,\quad t=(1-|a-b|/w)_+,\quad w>0
$$
has gradient $\alpha\nabla a+(1-\alpha)\nabla b$, with $\alpha=t^2/2$ for $a\ge b$ and $1-t^2/2$ otherwise. Its Hessian has the same weighted base terms and the additional term $-(t/w)\nabla(a-b)\nabla(a-b)^T$. The latter survives at equality. A geodesic crossfade $(1-v)a+vb$ similarly needs $(b-a)H_v$ and both mixed outer products of $\nabla v$ with $\nabla(b-a)$. A constant joint gain can follow these operations. Spatially interpolating local gains requires differentiating the gain itself and certifying the joined field again.

### 3.5 What the mesh actually supports

A crease may have zero reach. A1 fits neighboring normal differences against tangent offsets by inverse-squared-edge weighted least squares in area-weighted normal frames. Symmetrize and diagonalize. Limit each radius by half the nearest vertex distance and reciprocal peak absolute curvature. This separates sampled fibres by the triangle inequality, leaving facet interiors untested. Freeze phase covectors and envelopes on independent quadratic charts.

For the discrete orientation check let $e,f$ be source triangle edges, $\dot e,\dot f$ their changes and $n_0=e\times f$. We minimize
$$
P(t)=\frac{n_0\cdot[(e+t\dot e)\times(f+t\dot f)]}{\|n_0\|^2}
=1+bt+ct^2
$$
at endpoints and at $-b/(2c)$ if interior and $c>0$. Rotation alone can reverse this projection. Positive values cannot exclude intersections. One control ends at 1 after reaching -0.125. We backtrack gain on failure and check disjoint contacts separately.

**Experiment A1.** For 5 archetypes in 4 poses, both arms start after rest, blink and orientation corrections and use the same ambient rebase. Direct displacement applies the full requested height. Guarded displacement applies the budget and chord checks. We score endpoint orientation against the input pose and test chords from the rebased surface and from neutral. Each pose has 24,820 skin triangles.

**Table 1. Neutral normal offsets and endpoint reversals. Heights are vertex RMS in mm.**

| Neutral | Request (mm) | Guarded (mm) | Median gain | Direct flips | Guarded flips |
| :--- | ---: | ---: | ---: | ---: | ---: |
| Lean Chiseled Human | 1.731 | 0.174 | 0.0949 | 152 | 0 |
| Fine-Boned Human | 1.162 | 0.159 | 0.1299 | 70 | 0 |
| Mordor Orc | 3.546 | 0.170 | 0.0447 | 640 | 0 |
| Uruk-hai | 5.001 | 0.192 | 0.0370 | 1,124 | 0 |
| Cave Troll | 7.805 | 0.193 | 0.0236 | 2,010 | 0 |

Across poses the direct arm has 8,211 focal-factor failures and 8,081 nonpositive determinants. The guarded arm has 0 factor failures, minimum factor 0.80436, minimum tubular determinant 0.7942 and minimum projected chord ratio 0.6040. The corrected inputs and outputs have 0 and 0 disjoint skin intersections respectively. The raw source requires separate conditioning. This comparison cannot attribute the entire improvement to a height clamp applied to untouched GNM poses.

Across 249,320 charts, prefix $\|\nabla\Phi\|$ spans 1.000–1.0054 and the inner boundary reaches 1.005399. Independent one-sided value stencils on each cubic branch give the tangent cross product and principal curvatures via generalized eigenvalues of the fundamental forms. Outward-rounded maximum discrepancies are 3.60e-16 for normals and 1.07e-14 per mm for principal curvature. Both use the same local base.

**Amplitude loss.** The neutral Troll retains 0.193 of 7.805 mm RMS. A fold with little clearance limits even a broad change of width if every band shares one normal gain. An ambient edit can move both sides together.

## 4. How much identity can a projected fit support?

### 4.1 Fitting with a moving ruler

GNM supplies 170 head, 3 eye and 80 tooth modes. The hybrid adds 26 capsule SDF fields. Segment distance minus radius weights translation and diagonal strain about a pivot, with a cubic fade outside and smooth lateral sign change for mirrored edits. This vector basis has no ambient injectivity guarantee.

For coefficient vector $c$, let the reference ruler project to $d_0(1+r^Tc)$, with $d_0>0$. Let the vector of projected numerators divided by $d_0$ be $\mu+Bc$. All are affine for the fixed projection and linear landmark operators. Dividing by the moving ruler gives the exact substitution
$$
u=\frac{c}{1+r^Tc},\qquad c=\frac{u}{1-r^Tu},\qquad
y(c)=\mu+(B-\mu r^T)u .
$$
We stay on the positive branch with denominator bounded away from zero. For $A=B-\mu r^T$, annotation vector $y_*$ and diagonal uncertainty matrix $\Sigma$, minimize
$$
\|\Sigma^{-1}(\mu+Au-y_*)\|^2+\|r^Tu/\sigma_r\|^2+\lambda\|u\|^2.
$$
The recorded ridge is 0.36 and scale prior 0.115. The penalty is quadratic in transformed coordinates. It would be a different estimator to put the same Gaussian prior on $c$.

For each exterior face let $D_j$ be the projected displacement gradient of basis direction $j$ in an orthonormal reference tangent frame. We require the smallest eigenvalue of $\operatorname{sym}(I+\sum c_jD_j)$ to be at least $\tau$. For every unit tangent $v$ this implies the linear cut
$$
\sum_j[(1-\tau)r_j-v^TD_jv]u_j\le 1-\tau .
$$
The Rayleigh principle gives the converse. Add violated eigenvector cuts and resolve the dual. Cauchy–Schwarz converts this bound into minimum local stretch. The solver targets 0.26 and attains a minimum of 0.259826, a small numerical shortfall.

### 4.2 Fit, capacity and held-out anatomy

For residuals $e$ and mean-model residuals $e_0$ the reported capture fraction is
$$
C=1-\frac{\|\Sigma^{-1} e\|^2}{\|\Sigma^{-1} e_0\|^2}.
$$
Unweighted RMS is $\|e\|/\sqrt{n}$ times 63 mm reference interpupillary distance. Pupil measurements, a single-eye prior for the freckled crop and socket proxies for creatures give equivalent scale only.

**Table 2. Projected fit. Capture is in percent of weighted squared error removed. RMS is in equivalent mm.**

| Reference | Lengths | PCA % | Hybrid % | Mean RMS | PCA RMS | Hybrid RMS |
| :--- | ---: | ---: | ---: | ---: | ---: | ---: |
| Idris Elba | 22 | 82.01 | 97.12 | 8.83 | 3.10 | 1.20 |
| Chris Hemsworth | 20 | 73.51 | 96.98 | 3.92 | 1.81 | 0.60 |
| Freckled portrait | 9 | 71.62 | 88.80 | 6.24 | 3.05 | 1.40 |
| Mordor Orc | 21 | 86.97 | 98.21 | 11.88 | 3.70 | 1.39 |
| Uruk-hai | 17 | 82.05 | 95.27 | 17.34 | 7.49 | 4.09 |
| Cave Troll | 15 | 93.95 | 99.64 | 24.37 | 5.88 | 1.34 |

For Elba the change from 8.83 to 1.20 mm starts at the mean. PCA already reaches 3.10 mm. Even the strong Cave Troll fit retains human jaw topology.

Append the scale row to the whitened design $X$. Sum the observation diagonal of $XX^T(XX^T+\lambda I)^{-1}$ and increase hybrid ridge until this pre-constraint trace matches PCA. Separately refit after removing each anatomical family in turn. Compute $C$ on pooled withheld residuals from the same portrait.

**Table 3. Capacity and prediction. Matched is training capture at PCA trace. Out denotes held-out capture.**

| Reference | PCA df | Hybrid df | Matched % | Out PCA % | Out hybrid % | Gain (pp) |
| :--- | ---: | ---: | ---: | ---: | ---: | ---: |
| Idris Elba | 11.54 | 18.52 | 88.89 | 33.31 | 39.12 | +5.80 |
| Chris Hemsworth | 10.94 | 16.99 | 84.34 | 11.93 | -1.38 | -13.30 |
| Freckled portrait | 2.86 | 6.25 | 73.23 | 38.29 | 48.83 | +10.54 |
| Mordor Orc | 8.60 | 15.91 | 88.82 | 29.39 | 28.25 | -1.15 |
| Uruk-hai | 5.93 | 11.63 | 84.66 | 43.20 | 32.80 | -10.40 |
| Cave Troll | 5.67 | 10.64 | 98.39 | 80.24 | 93.10 | +12.86 |

Matched capacity retains a training advantage. Held-out capture improves on 3 of 6 targets and falls below the mean baseline for Hemsworth. A single projection leaves profile depth, occlusion, pose and expression ambiguous. We use the fit only as a starting carrier.

## 5. Sampling the carrier and the silhouette separately

### 5.1 A conforming pinned step

Keep expression coefficients on the source mesh. Split every edge of a face incident on the selected facial and ear region, sharing flags and child indices across neighbors. Retain unmarked faces. For one split join the child to the opposite corner. For two, cut off their common corner and choose the shorter remaining diagonal. For three, connect the children. Store parent and corner coordinates.

A free even vertex with a complete split star and interior valence $n$ receives neighbor weight
$$
\beta_n=\frac{1}{n}\left[\frac58-
\left(\frac38+\frac14\cos\frac{2\pi}{n}\right)^2\right]
$$
and self-weight $1-n\beta_n$. A complete boundary star gives each boundary neighbor $1/8$. Other even rows are identity rows, including the 450 lip and lid pins. An interior split edge whose endpoints are both free and complete gives $3/8$ to each endpoint and $1/8$ to each opposite vertex. Other odd rows are chord midpoints. This last change matters. Fixing the endpoints while pulling a midpoint across a tight seam still changes the seam.

Nonnegative rows summing to unity make $P'=WP$ affine-equivariant. Pinning both endpoints and taking the midpoint preserves a seam edge as a set. Local hulls may overlap. We claim no smooth subdivision limit at transitions.

A4 screens the longest edge $h$. A sinusoid aligned with it has midpoint amplitude factor $\cos(\pi h/\lambda)$ on the first lobe. Requiring $4/5$ gives $\lambda\ge\pi h/\arccos(4/5)$ or 4.8820 times $h$. This proxy misses general within-face peaks. Count intersecting child pairs once per distinct disjoint parent pair absent before subdivision.

**Table 4. Mean-head refinement. New pairs and obtuse children are counts. Eligibility is on face and ears.**

| Carrier | Vertices | Faces | New pairs | Obtuse | Eligible % at 2 mm | At 10 mm | p95 at 2 mm (px) |
| :--- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Raw | 17,821 | 35,324 | 0 | n/a | 0.33 | 14.10 | 1.752061 |
| Ordinary adaptive Loop | 43,580 | 86,842 | 68 | 2 | 2.83 | 66.54 | 1.783668 |
| Uniform Loop | 70,956 | 141,296 | 68 | 100 | 2.83 | 66.54 | 1.783668 |
| Pinned adaptive | 43,580 | 86,842 | 0 | 0 | 2.82 | 66.19 | 1.783668 |
| Pinned + shell | 43,580 | 86,842 | 0 | 0 | 2.82 | 66.19 | 0.000327 |

Obtuse counts compare each child normal to its parent. The last row reuses pinned geometry. The stencil has 164,483 nonzeros, 194 transition parents and 0 ownership errors. The pinned mean retains 339 exterior child pairs mapping to 161 parent pairs, including 8 additions with a shared parent vertex. Pinning prevents new disjoint pairs here while retaining inherited intersections.

### 5.2 Conservative candidates

The adversarial test is orthographic. In a camera frame define
$$
X'=X+A\sin(k(X\sin d+Y\cos d)+\phi),\quad Y'=Y,\quad Z'=Z,\quad k=2\pi/\lambda .
$$
Here $d$ is a direction angle. The observer at yaw offset $\delta$ sees horizontal coordinate $X'\cos\delta+Z\sin\delta$. Camera and lights observe the same deformation.

**Proposition 3.** The projection of every displaced point of a triangle lies in its undisplaced projected axis-aligned rectangle expanded horizontally by $|A\cos\delta|$. A separate normal graph bounded in magnitude by $H_*$ requires an expansion of at most $H_*$ on both axes.

*Proof.* Before displacement, each projected coordinate is affine in barycentric coordinates and lies between its vertex extrema. The wave changes the horizontal coordinate by a scalar in $[-|A\cos\delta|,|A\cos\delta|]$. A unit normal projects with each component at most unity in magnitude. Taking Minkowski sums of these intervals gives the bounds. $\square$

Rasterize padded rectangles and test each candidate for a deformed preimage. This admits pixels outside the old projection and discards vacated pixels. Real-arithmetic containment alone cannot guarantee hardware raster coverage or nearest depth.

At a fixed ordinate cut the original triangle into a segment with parameter $t\in[0,1]$. A screen sample reduces to
$$
f(t)=b+mt+a\sin(\theta+\omega t)=0,\qquad
|f'(t)|\le |m|+|a\omega| .
$$
When $a\omega=0$ solve the affine case, retaining boundary hits. Otherwise isolate the sequences $\theta+\omega t=\pm\arccos(-m/(a\omega))+2\pi j$ when real. Sort the internal cuts with the endpoints. Between cuts $f$ is monotone. Include tangencies at the cuts and bisect sign changes. Evaluate view depth at every candidate and retain the largest forward coordinate. A ray can have several preimages even though its projected sample is unique. The stationary sequences limit the work to a constant plus a term linear in phase span. Degenerate horizontal sections and exact ties require explicit numerical conventions. This is a specialized trigonometric solver.

For right support, stationary values on each sequence form an affine progression. Test the first and last plus segment endpoints. Depth needs all roots.

### 5.3 Outline challenge and reference sensitivity

The camera amplitude magnitude is 0.328125 mm, one nominal pixel. We exercise both signs, 8 phases and the recorded yaw set of 0°, 55° and 90°. Waves run vertically and on opposing diagonals. Camera, key and rim projections give 3,024 cases per arm, each with 6,600 horizontal sections at 0.025 mm pitch. The reference is a separate forward subdivision of each arm's own continuous displacement on its own mesh. This isolates sampling error on a fixed base.

For each row take the absolute difference of the two rightmost projected positions in pixels. Compute p95 over rows, then take the maximum across cases at that wavelength. The normal-only control retains raw coverage. The optimistic unexpanded control clips the computed right support to the old pinned boundary. Its behavior on the opposite side of the silhouette is outside this metric.

**Table 5. Worst within-case p95 of absolute right-support error in pixels. Rows use their own continuous base.**

| Arm / wavelength (mm) | 2 | 5 | 10 | 20 | 30 | 60 | 100 |
| :--- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Raw | 1.752061 | 1.679248 | 1.193281 | 0.430437 | 0.206508 | 0.052696 | 0.022198 |
| Normal only | 0.997450 | 0.998014 | 0.998414 | 0.998561 | 0.998437 | 0.998871 | 0.999254 |
| Ordinary adaptive | 1.783668 | 1.216889 | 1.098100 | 0.371210 | 0.190816 | 0.043283 | 0.017506 |
| Uniform | 1.783668 | 1.178613 | 0.396661 | 0.100830 | 0.046779 | 0.012315 | 0.004390 |
| Pinned | 1.783668 | 1.216889 | 1.098100 | 0.371210 | 0.190816 | 0.043283 | 0.017506 |
| Unexpanded | 0.993068 | 0.991652 | 0.993405 | 0.995827 | 0.997251 | 0.997361 | 0.998915 |
| Pinned + shell | 0.000327 | 0.000278 | 0.000185 | 0.000096 | 0.000040 | 0.000039 | 0.000038 |

All 19,958,400 shell samples were valid. Worst p95 is 0.0003273972 px (0.000328 px upward) and maximum 0.001063 px at 2 mm. The pinned interpolant alone fares worse than raw at the shortest wavelength. Sampling changes which phase controls a contour.

**Reference sensitivity.** The f32 stationary maximum is compared with forward f64 chords. At spacing $\Delta$ in phase, the interpolation remainder is bounded by $|\cos\delta|\Delta^2/8$ px. Maximization is nonexpansive in sup norm. Worst p99 reference change on refinement is 0.001448 px, larger than the p95 discrepancy. These different statistics preclude a claim about the last digits of true support.

The sparse fragment mirror tests 948,224 rays. Among 144,344 covered pixels, 613 are beyond original coverage. There are 507 disocclusions and 1,039 multiple-root sections. Holes, extra hits and late nearer hits number 0, 0 and 0. There is 1 unpaired tolerance hit on a particular triangle whose pixel is covered by another triangle. The component test loses 0 of 20,038,368 foreground intervals. None of these CPU comparisons measures raster accuracy on Metal.

### 5.4 Local disks and the static roster

For the static heads a separate narrow-support path puts a disk at an eligible triangle's incenter. Let $r$ be no larger than the inradius and a conservative distance to every other facet, after a numerical reserve. To obtain a distance lower bound, combine the perpendicular plane distance and largest positive violation of a normalized in-plane edge half-space in quadrature. Each bounds one orthogonal part of the vector to any point of the triangle. Reject missing clearance and exclude contact and attachment regions. With $\rho=7r/10$, $R=r/4$, write
$$
h(u)=h_0(1-\|u\|^2/\rho^2)_+^3,\qquad |h_0|\le R/5 .
$$
The height and its first two derivatives vanish at the support edge. At the centre its Hessian is $-6h_0 I/\rho^2$. The peak gradient occurs at radius $\rho/\sqrt5$ and equals $96|h_0|/(25\sqrt5\,\rho)$. The larger of two safe radii gives a base clearance of at least $3\max(r_i,r_j)/10$ from its disk to the other facet. The two offsets use at most $\max(r_i,r_j)/10$ in total. This argument requires the distances for the actual pose. It does not certify the unchanged triangles elsewhere.

The disk coefficient sums fine and micro samples evaluated at the incenter under a common gain. This represents a localized bump, with no assertion that the full through-going sinusoid from the challenge fits into a disk. Across 337,321 active disks, maximum height-to-tube ratio is 0.199800, maximum slope bound 0.122592 and minimum projected determinant 1. On the dark portrait 50,327 mm² of 271,901 mm² uses smooth disks. The remainder illustrates the price of verified local support.

The 6 hybrid fits undergo masked expression, sculpting, seating and pinned gather. Baked exterior tests find 0 conflicts. Lean–Rugged separation on 4,592 vertices is 11.83 mm mean and 18.31 mm p95, including differing lip openings. At each model's own jaw-anchor height the ear-excluded section narrows from 141.98 to 124.91 mm, a reduction of 17.06 mm for Dark.

## 6. Finite expression transport

### 6.1 What linearization loses

Let $x$ be a registered rest point, $d$ an expression displacement and $F$ the soft identity map. Addition predicts $F(x)+d$. Freezing the identity Jacobian predicts $F(x)+DF(x)d$. The target is $F(x+d)$. Applying the fundamental theorem of calculus along the material segment gives
$$
F(x+d)-F(x)=\int_0^1 DF(x+td)d\,dt .
$$
If the Jacobian along the segment is absolutely continuous, the frozen error is
$$
R=\int_0^1(1-t)D^2F(x+td)[d,d]\,dt,\qquad
\|R\|\le\tfrac12 L\|d\|^2
$$
where $L$ bounds the directional second derivative on unit vectors along the segment. This follows by integrating the change in $DF$ and interchanging the order of integration. The two margins incur different remainders. The difference can be large even when their endpoints nearly coincide.

For example take $F(x,y,z)=(x,y,z+g(y))$. Its determinant is identically one. Move two points from heights $a,b$ to the same height $c$ with equal initial depth. Finite transfer adds $g(c)$ to both. The frozen depth difference is
$$
g(a)+(c-a)g'(a)-g(b)-(c-b)g'(b).
$$
A smooth shelf can have vanishing derivative at both initial points and different plateaus there. Scaling the shelf then gives unbounded error with exactly matching frontal heights. The integral identity explains the mechanism.

**Sealed control.** Set paired source margins symmetrically about their midpoint at equal depth, leaving a 0.100 mm vertical gap. The stress map advances the brow by 35 mm and the chin by 25 mm and stretches the orbital region. Measure the largest vertical opening of each pair of frontal polylines and the maximum absolute depth difference of index mates.

**Table 6. Stress Troll, sealed margin samples only. All columns are maxima in mm.**

| Sealed input | Left opening | Right opening | Left depth | Right depth |
| :--- | ---: | ---: | ---: | ---: |
| Additive | 1.982 | 1.985 | 5.505 | 5.650 |
| Frozen Jacobian | 0.120 | 0.120 | 24.416 | 24.893 |
| Finite | 0.120 | 0.120 | 0.000 | 0.000 |

The frozen opening and the finite opening agree. The frozen depth error is 24.42 mm on the left and 24.89 mm on the right. This algebraic control says nothing about the skin between the margins and the globe. In the nominal raw blink the 12.03 mm right-eye deficit is measured *to the front of the eye shell* from submerged samples. It is a different distance.

### 6.2 Target hinges and active constraints

For each arch, fit the proper rigid map minimizing $\sum_i\|Rp_i+t-q_i\|^2$ to the source expression. Subtract centroids, take the singular value decomposition of the source-to-target cross covariance $U\Sigma V^T$, and choose $R=V\operatorname{diag}(1,1,\det(VU^T))U^T$. This maximizes the centered trace subject to $R\in SO(3)$, correcting a possible reflection on the least singular axis. Set $t=\bar q-R\bar p$. Translating the neutral arch by $c$ conjugates the motion by $T_c$,
$$
T_c(R,t)T_c^{-1}=(R,t+c-Rc)\in SE(3).
$$
Keeping the old hinge incurs $(R-I)c$, a common translation error on every crown. The measured maximum fixed-hinge discrepancy is 4.688 mm. The target hinge is implied by registration, without a scan of the jaw joint.

The contact charts standardize tissue near the eyes and mouth. A small opening seats the neutral lips. To seat a rigid component posteriorly, choose candidate separating normals with $n_z=1$. The shortfall $\max_{p\in B}n\cdot p+\epsilon-\min_{q\in T}n\cdot q$ against skin triangle $T$ is the required posterior shift along $Z$ for that direction. Minimize over the finite fan and take the maximum positive requirement across triangles and poses. This deliberately conservative fit retracts the stress Troll lower arch by 14.54 mm. Peak rest skin correction reaches 27.94 mm inside the mask.

For a threatening soft pair carry forward a separating axis $n$ from the previous valid state. Solve for local corrections $u$ under
$$
n\cdot[(p_i+u_i)-(q_j+u_j)]\ge\epsilon\quad\text{for every vertex pair }i,j .
$$
Barycentric convexity extends these inequalities to both entire triangles on this axis. A sparse dual update releases constraints with negative multipliers. Bounded steps and graph smoothing spread a stalled correction, then we detect active pairs again. The blink chart compresses vertical and depth coordinates of a common annulus including canthi and first returns. This avoids welding and sacrifices local volume. A separate swept check accepts or rejects the result.

**Table 7. Posed stress Troll. Depth is paired blink separation in mm. Remaining columns count triangle pairs.**

| Posed input | Left depth | Right depth | Blink eye | Roar lip | Roar dental |
| :--- | ---: | ---: | ---: | ---: | ---: |
| Additive | 7.238 | 7.335 | 290 | 63 | 148 |
| Frozen Jacobian | 16.097 | 16.510 | 354 | 0 | 0 |
| Finite | 1.847 | 1.842 | 246 | 0 | 95 |
| Finite + rigid seats | 1.847 | 1.842 | 106 | 0 | 0 |
| Finite + seats + contact | 0.121 | 0.120 | 0 | 0 | 0 |

Here the input is the original blink or roar. Rigid seats include eyes and arches. Eye and dental counts include exterior and first-return tissue. Lip counts are new versus the native roar. Finite transfer alone removes the new lip crossings but leaves 95 external dental pairs. After seating and active contact the right paired split is 0.120 mm and the left 0.121 mm. Subtracting either from a sealed-control value would mix initial conditions.

For the same-abscissa seal, merge upper and lower knot sets in horizontal position and linearly interpolate each curve. Between consecutive knots their difference is affine, hence its norm is convex and attains a maximum at an endpoint. Insert signed gap zeros to integrate positive opening exactly. Across 100 closed-eye tests the largest equal-abscissa depth split is 0.120585 mm and the largest Euclidean separation 0.141814 mm. This comparison removes tangential mismatch between index mates. Numerical integration of the transported derivative differs from direct evaluation by at most 0.001000 mm over the tested tracks.

### 6.3 Continuous collision detection on the playback path

We evaluate 10 identities on blink, smile, roar, and blink paired with smile or roar at full and half partner strength. Reverse playback retraces the same knots. Between adjacent knots the consumer interpolates *evaluated positions*. The following continuous collision detection (CCD) argument applies to these chords. Independent interpolation of field coefficients could trace a different curve.

* **Orientation.** For endpoint area vectors $n,m$ the moving area vector is $(1-t)n+tm-t(1-t)(\dot e\times\dot f)$. Minimize its projection onto each endpoint normal as in §3.5, normalizing by the squared reference area. This permits accumulated rotation across intervals. The minimum recorded ratio is 0.0084172.
* **Disjoint faces.** A refitted box hierarchy encloses all knots. On a chord, strict separation in the same direction and order at both ends certifies the interval, since each projected vertex-pair difference is affine. Midpoints suggest new axes. They never replace the endpoint inequalities. Bisect inconclusive intervals and retain unresolved leaves as failures. For blocks of chords, inflate projection bounds by the largest vertex deviations from the block chord.
* **Incident faces.** For faces meeting at a vertex, overlap away from that vertex reaches an opposite edge along a shared ray. Test those exits. A shared edge can fold over only at coplanarity with opposing normals. The quadratic Bernstein control vectors of the two area polynomials in a common open hemisphere exclude this event by convexity. Alternatively a common strict sign for the cubic signed-volume coefficients excludes coplanarity. Otherwise subdivide or isolate the event.

**Table 8. Swept checks of the original topology. Each forward interval is counted once.**

| Trajectory | Tracks | Segments | Face intervals | Box pairs | Splits | Reversed | Unresolved |
| :--- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Authored | 70 | 1,400 | 49,453,600 | 4,149,451 | 111,584 | 0 | 0 |
| Packed replay | 42 | 840 | 29,672,160 | 2,539,469 | 69,781 | 0 | 0 |

Multiply 35,324 faces by 1,400 segments for orientation tests. Peak lip, lid, mixed skin, external eye, dental and inter-arch counts are 0, 0, 0, 0, 0 and 0. Jaw–tongue and hidden inner-globe pairs are excluded. The 89 extra oral faces have 0 separately tested swept conflicts. All tests use finite tolerances.

Rigid registration holds at knots. For a linearly moving centroid and shortest rotation at constant angular speed, a point at radius $r$ rotating through $\Delta\theta$ departs from its chord by at most $r(\Delta\theta)^2/8$ by the interpolation remainder, plus registration error. The largest reported bound is 0.001335 mm. Packed f32 CPU replay covers the production subset with maximum position error 0.000104215 mm. The independent signed basis screen holds rigid parts fixed. It finds 952 reversals before correction and 0 across 7,660 probes afterward. It tests orientation alone.

**Retained failure.** Internal contact is tabulated independently. At 70 full-activation endpoints the audit records 57,791 liner-only pairs. Clipping each intersection segment against opaque triangles leaves 811 front-visible eye–socket segments, up to 29 in one frame. Neither profile exposes a segment. The eye shell and underlying socket lining remain distinct intersecting surfaces because the exterior constraints do not enforce separation throughout the interior. These counts measure line of sight before shading. Refraction and intermediate visibility are open.

## 7. From signed geometry to reflected power

### 7.1 Curvature and inward residual

Evaluate the graph at successive band prefixes in one metric chart. Write $H_c$ for coarse mean curvature and $H,K$ for the full result. The short-scale residual $r=h_{\rm full}-h_{\rm coarse}$ is positive in recesses. Unlike absolute position along a camera ray it survives a common rigid change of frame. Use a common footpoint and normal convention. Subtracting unrelated signed distance samples after remeshing would have no such interpretation.

The reference recipe saturates positive residual for depth, negative mean curvature for cup strength and the product of positive $H-H_c$ with outward relief for exposed ridges. Depth and cup strength increase grime. Area stretch changes pore scale through $\sqrt{J_A}$ and the constant-volume thickness proxy through $1/J_A$. Saddle response uses the negative part of $K$. Compute coverage successively as $f$, $(1-f)w$, $(1-f)(1-w)p$, leaving $(1-f)(1-w)(1-p)$ for the host. Bounded controls give a convex mixture. These dependencies encode artistic choices. Curvature is exact for the specified graph. A pigment law inferred from curvature alone would be nonidentifiable.

The gallery instead prepares analytic site data on curved patches, including a signed curvature proxy, strain, exposure and surface history. It uses normalized nonnegative aperture weights and transfers unresolved slope power to the roughness fourth moment once. A text scan for the recorded species and character pattern finds 0 matches in the shader and schedule. Reversing the record order gives maximum linear RGB difference 0 after undoing the permutation. This tests a data-driven interface. No human biological property is inferred from a preset.

### 7.2 Exchange and passivity

Let $Q,T$ be symmetric nonnegative wall and port exchange, $Z$ escape coupling, $a$ wall areas and $w$ port masses. The decoded record satisfies $Q\mathbf1+Z\mathbf1=a$ and $T\mathbf1+Z^T\mathbf1=w$. For $0<\rho\le1$ componentwise set
$$
M=\operatorname{diag}(a/\rho)-Q,\qquad S=T+Z^TM^{-1}Z .
$$
The quadratic form is a sum of weighted squared wall differences, grounding by escape and nonnegative absorption. If every connected component has a path to ground, $M$ is positive definite. A negative minimum of a solution with nonnegative right side would propagate to a grounded row and contradict its equation. Thus $M^{-1}\ge0$ entrywise. Since $M\mathbf1\ge Z\mathbf1$, $S\mathbf1\le w$, with equality for unit lining. Symmetry of $S$ gives reciprocity in power units.

The inherited layout stores off-diagonal exchanges and recovers diagonals by balance. For $g$ wall groups and $k$ ports its half-precision coefficient count is $\binom g2+gk+g+\binom k2$. With $g=9,k=6$ the archived payload occupies 228 bytes per geometry. Its error certificate concerns compression of the fixed discrete transport. For fine operator $M_f$, escape $Z_f$ and projected solution $PY$, orthogonality $P^T R=0$ for $R=Z_f-M_fPY$ gives $S_f-S_c=R^TM_f^{-1}R$. White lining minimizes $M_f$ in positive-semidefinite order. Its inverse therefore bounds the error Gram. Bounding off-diagonals by geometric means of diagonal bounds and adding the signed packing correction yields a conditional-port error screen. It cannot certify a change of cavity geometry.

A1 replays 96/96 scalar edits under that screen. Maximum error is 1.30400 percentage points (pp) and maximum bound 1.95052 pp. The largest numerical excess is 6.28e-14 pp. The recipe reuses these stored cavity edits across charts. In A3, 243 of 243 channel solves pass. The maximum fine-reference error is 0.83669 pp versus 0.00000307 pp for arithmetic parity against the decoded system.

To extend discrete power to directions let $p(\omega)$ be a nonnegative partition of unity of integrated mass $w$ under $d\nu=\cos\theta\,d\omega/\pi$. For $W=\operatorname{diag}(w)$ define
$$
f_c(v,l)=p(v)^TW^{-1}SW^{-1}p(l)/\pi .
$$
Integrating against incident projected solid angle gives $p(v)^TW^{-1}S\mathbf1\le1$. In the gallery the squared projected radius is uniform under $\nu$. A symmetric radial smoothstep centred at $3/8$ allocates inner mass $3/8$. The affine azimuth weights have means $(1/4,3/8,3/8)$ because their odd terms vanish on every ring. Multiplication gives $w=(6,9,9,10,15,15)^T/64$. Pointwise normalization alone would not ensure this matching of measures.

### 7.3 Clamped two-node Hermite buckling

Compression supplies excess length $e$. For a sinusoidal fold slope $s=q\cos\theta$, the mean arclength ratio is $\langle\sqrt{1+q^2\cos^2\theta}\rangle=1+q^2/4-3q^4/64+O(q^6)$. Reversion begins with $q=2\sqrt e(1+3e/8+O(e^2))$. The shader uses bounded higher-order reversion and filters a phase interval in the rest metric.

Both signed nodes $s_\pm=\pm q/\sqrt2$ share squared slope $w_0=q^2/2$. For $w=s^2$, put $\delta=(w-w_0)/(1+w_0)$. Multiply the tangent of $(1+w)^{-1}$ at $w_0$ by $1+\delta^2$ to obtain
$$
\frac{(1-\delta)(1+\delta^2)}{1+w_0}=\frac{1-\delta^4}{1+w}.
$$
This matches the value and slope derivative at each signed node. For $0\le w\le q^2$, $|\delta|\le w_0/(1+w_0)<1$, hence the correction is nonnegative and cannot increase the exact factor. The nodes specify interpolation conditions before visibility clipping.

For each ray $j$ with $\mu_j=j_z>0$ use $c_j=(\mu_j-sj_x)_+/\sqrt{1+s^2}$, $U_j=\mu_j+q|j_x|$. Clip the phase intervals to the intersection of positive projected cosines. With $g(x)=k+(1-k)x$ and $k$ between half the larger GGX width and unity, use $c_j/[U_jg(\min(1,U_j))]$ symmetrically. Since $U_j\ge\max(c_j,\mu_j)$, this is at most $\min(1,c_j/\mu_j)/g(c_j)$. The incident factor therefore converts projected measure to at most the tilted measure. The outgoing factor is bounded by the local masking term. Indeed the convex function $\sqrt{\alpha^2+(1-\alpha^2)x^2}$ for $0<\alpha\le1$ lies below its endpoint chord, so $g$ dominates the separable Smith denominator. Each positive term is bounded by the corresponding single-scatter local response in the prepared frame.

The rational GGX denominator is a squared quadratic in $s$. Its off-axis complex pole gives geometric Fourier decay. Differentiation for the double pole adds at most a linear factor in harmonic index. For $0\le r<1$ the omitted majorant sums explicitly,
$$
\sum_{n=N}^\infty (n+C)r^n=\frac{r^N}{1-r}\left(N+C+\frac{r}{1-r}\right).
$$
Subtract the absolute tail bound times the nonnegative numerator mass before flooring at zero. This conservative real-arithmetic construction still requires finite-precision tests. Apertures replace a share of the substrate and wet film replaces a share of that mixture. Ray-independent convex weights preserve reciprocity and the white bound under a common frame and incident cosine.

**Table 9. Local white-furnace tests. Peaks are per-channel maxima. Grid change is absolute.**

| Recipe | Sites | Peak return | Grid change | Swap error | Peak slope |
| :--- | ---: | ---: | ---: | ---: | ---: |
| Velvet skin | 10 | 0.125132 | 0.002193 | 0 | 0.1429 |
| Fair freckles | 10 | 0.507317 | 0.003286 | 0 | 0.1077 |
| Bruised ash | 9 | 0.599500 | 0.000465 | 0 | 0.3400 |
| Crimson chalk | 9 | 0.692763 | 0.002215 | 0 | 0.3400 |
| Damp slate | 7 | 0.284597 | 0.009819 | 0 | 0.3400 |
| Iron and leather | 9 | 0.492914 | 0.014702 | 0 | 0.3400 |
| Aged skin | 9 | 0.378304 | 0.000602 | 0 | 0.3400 |
| Worn bronze | 9 | 0.691587 | 0.014926 | 0 | 0.0014 |
| Stone | 8 | 0.489508 | 0.000643 | 0 | 0.0000 |

The CPU replay integrates the shader at 80 selected sites and 9 views with 3,200 directions per view. The control uses 800 directions and differs by up to 0.01493. Maximum absolute swap error is 0 over 68,160 pairs. The fold sweep uses 101 widths and 128 translations. Maximum mixed drift is 0.006738%. In 16 full-period unit-Fresnel cases the phase approximation has RMSE 2.787e-06 versus 0.15292 for a variance-matched Gaussian slope quadrature. This narrow control tests phase information. It does not establish the best material model for arbitrary illumination.

## 8. Device measurements

The archived traces use Apple M4 Metal and report half precision. Each contains 45 frames. For each named pass and for the independently recorded frame time we sort samples and use rank $\lceil pn\rceil$ for quantile $p$. We retain the recorded contention flags. The traces do not establish identical launch overrides, thermal conditions or background load. We make no throughput comparison across contention states.

**Table 10. Apple M4 Metal, silhouette challenge and static clay roster. All times in ms.**

| Scene | Pass | Contended | Min | p50 | p95 | Max |
| :--- | ---: | ---: | ---: | ---: | ---: | ---: |
| Shell | morph | False | 0.421625 | 0.610375 | 0.775916 | 1.016875 |
| Shell | rigid_se3 | False | 0.007792 | 0.011958 | 0.575583 | 0.841459 |
| Shell | eyelid_cornea | False | 0.011458 | 0.017292 | 0.235875 | 0.575292 |
| Shell | drape_tusk | False | 0.008334 | 0.012000 | 0.209333 | 0.759459 |
| Shell | tusk_edges_first | False | 0.006625 | 0.055292 | 0.191208 | 0.888458 |
| Shell | tusk_edges_second | False | 0.006583 | 0.035875 | 0.067250 | 0.138208 |
| Shell | tusk_edges | False | 0.006792 | 0.024833 | 0.043500 | 0.044458 |
| Shell | gather | False | 0.031458 | 0.050125 | 0.104833 | 0.787292 |
| Shell | normals | False | 0.087417 | 0.189042 | 0.325333 | 1.138083 |
| Shell | key_shadow | False | 3.815250 | 4.487500 | 7.253833 | 7.518708 |
| Shell | rim_shadow | False | 3.530750 | 4.446750 | 8.991000 | 9.349292 |
| Shell | actor | False | 4.211042 | 5.484417 | 10.184792 | 10.525583 |
| Shell | present | False | 0.073500 | 0.163625 | 1.885584 | 3.949000 |
| Shell | frame | False | 12.925792 | 17.095833 | 24.708916 | 28.031458 |
| Clay | six | True | 1.615459 | 1.942042 | 3.968792 | 4.410416 |
| Clay | present | True | 0.076666 | 0.095416 | 0.205792 | 2.509334 |
| Clay | frame | True | 1.713125 | 2.054917 | 4.477375 | 5.329792 |

The challenge gather costs 0.031 ms minimum. This is a weighted position gather. Camera and shadow passes perform the shell work. The minimum whole frame is 12.926 ms with contended=False. The static roster draws 521,052 triangles from baked carriers and records 1.713 ms minimum with contended=True. Neither trace isolates the incremental cost of conservative coverage.

**Table 11. Apple M4 Metal, expression endpoints, continuous playback and surface gallery. All times in ms.**

| Scene | Pass | Contended | Min | p50 | p95 | Max |
| :--- | ---: | ---: | ---: | ---: | ---: | ---: |
| Showcase | transport | False | 0.020833 | 0.025959 | 0.277458 | 1.160333 |
| Showcase | rebuild | False | 0.021875 | 0.034917 | 0.762625 | 0.912250 |
| Showcase | enamel | False | 0.010333 | 0.016583 | 0.197042 | 0.761709 |
| Showcase | key_depth | False | 0.067208 | 0.174292 | 0.409750 | 14.486500 |
| Showcase | actor | False | 0.429458 | 0.512167 | 1.487500 | 2.315750 |
| Showcase | frame | False | 0.729459 | 0.929500 | 2.811083 | 15.116917 |
| Playback | scrub | False | 0.034042 | 0.072334 | 0.760708 | 0.829833 |
| Playback | rebuild | False | 0.021833 | 0.089625 | 0.832500 | 0.868458 |
| Playback | enamel | False | 0.010041 | 0.132375 | 0.670375 | 0.822458 |
| Playback | key_depth | False | 0.000000 | 0.128167 | 0.366375 | 0.981958 |
| Playback | actor | False | 0.327792 | 0.570125 | 1.690208 | 2.179500 |
| Playback | frame | False | 0.620041 | 1.410917 | 2.904750 | 3.028500 |
| Gallery | recolor | True | 0.134333 | 0.166667 | 0.198833 | 0.278042 |
| Gallery | gallery | True | 29.787917 | 35.694042 | 45.355250 | 46.762458 |
| Gallery | frame | True | 29.924792 | 35.862125 | 45.526542 | 46.918500 |

The showcase evaluates a finite field with stored corrections and rigid transforms. Its transport minimum is 0.021 ms and frame minimum 0.729 ms. Playback instead evaluates neighboring knots and interpolates positions. Its frame minimum is 0.620 ms. The recorded minimum of 0.000000 ms for playback key depth is retained as an unresolved timing sample. The trace does not explain it. Neither program solves active constraints or runs CCD on the device.

The gallery recolors 27 RGB material–cavity combinations with a minimum of 0.134 ms and p50 of 0.167 ms under contention. Pixel shading is separate. Adding independently attained pass minima would describe no measured frame. The later traces document execution of individual schedules, without readback comparisons to the CPU or evidence for a joint latency target. The original motion ledger records 60/60 measured checks passing and 4 unscored qualifications. We leave its promotion status unchanged.

## 9. Limitations and next experiments

**Where the composition stops.** The ambient certificate ends before independent seats and active constraints. Smooth reach is a supplied hypothesis. A local fit, a finite contact ledger and a conservative projection answer different questions. The shell challenge uses a prescribed shear, a right outline and orthographic cameras. Perspective, arbitrary vector displacement, filtering in time, and animated cast-shadow coverage need their own enclosure and reference. A useful next test would compare device coverage and winning depth against independently intersected rays under subpixel camera motion.

**Motion and identity.** The strongest contact corrections change local identity. Arbitrary expression mixtures can leave the audited rays. A production evaluation should recompute the fine chart radii and contact pairs after refinement along every trajectory, include the tongue and hidden shell, and measure the residual visible segments through a refractive eye. Multiview scans with fixed physical scale would separate a projection fit from genuine recovery of the profile.

**Optics and perception.** The gallery uses fixed cavity graphs and a prepared local shading frame. Macro deformation can change wall visibility. The present power argument does not cover an additional shading-normal correction, spatial subsurface diffusion or a tone-mapped image. No human observer study measures likeness or realism. A blinded study should randomize matched views and motion clips with fixed illumination, separate identity judgments from artifact detection, and analyze repeated judgments by subject and observer.

## 10. Conclusion

A narrow fold suppresses broad normal displacement. A clipped projection loses outward coverage even with the right height. A frozen derivative loses depth even at the right frontal gap. These failures argue for an ambient sculpt, a pinned carrier, independent coverage and finite transfer. The remaining liner intersections show where the contact model still needs work.

## Reproducibility

The [audit](paper4_verification.json) records source fields, operations and precision for the text and [LaTeX tables](tables_paper4.tex). See the [replay instructions](REPORT.md) and [input digests](sources.sha256). Primary citations appear in §2.

* A1 supplies [tube algebra and material weights](../../wave_a/lane_23_sdf_surface_math/sdf_continuum_math.py) and [conditioned trials](../../wave_a/lane_23_sdf_surface_math/metrics_a1.json). A2 supplies [fit and holdouts](../../wave_a/lane_24_inverse_ref_shape_fit/metrics_a2.json).
* A4 supplies [parent pairs and sealed controls](../../wave_a/lane_26_adversarial_critic_redteam/metrics_a4.json). B1 supplies [support curves and chart gates](../../wave_b/lane_27_subdiv_sdf_silhouette/metrics_b1.json) and [the fragment solver](../../wave_b/lane_27_subdiv_sdf_silhouette/b1_silhouette_shell.wgsl).
* B2 supplies [motion fields, endpoints and sweeps](../../wave_b/lane_28_diffeo_expr_transport/metrics_b2.json) and [the interval protocol](../../wave_b/lane_28_diffeo_expr_transport/ccd.md). A3 supplies [the surface tests](../../wave_a/lane_25_general_continuum_skin/metrics_a3.json) and [the reciprocal shader](../../wave_a/lane_25_general_continuum_skin/continuum_surface_general.wgsl).
* The companion manuscripts derive the [transport bound](../../../../agent_notes/2026-12-26_character_engine_master/papers/PAPER_1_MICRO_CAVITY.md) and [signed-node quadrature](../../../../agent_notes/2026-12-26_character_engine_master/papers/PAPER_3_BUCKLING_EGSR.md).

## References

* L. Dinh, D. Krueger and Y. Bengio. 2014. NICE. Non-linear Independent Components Estimation. *Preprint*.
* H. Federer. 1959. Curvature Measures. *Transactions of the American Mathematical Society*.
* W. Heidrich et al. 2000. Illuminating Micro Geometry Based on Precomputed Visibility. *SIGGRAPH*.
* E. Heitz. 2014. Understanding the Masking-Shadowing Function in Microfacet-Based BRDFs. *JCGT*.
* E. Heitz et al. 2016. Multiple-Scattering Microfacet BSDFs with the Smith Model. *ACM TOG*.
* T. Ju, S. Schaefer and J. Warren. 2005. Mean Value Coordinates for Closed Triangular Meshes. *ACM TOG*.
* L. Kavan et al. 2008. Geometric Skinning with Approximate Dual Quaternion Blending. *ACM TOG*.
* A. Lee, H. Moreton and H. Hoppe. 2000. Displaced Subdivision Surfaces. *SIGGRAPH*.
* M. Li et al. 2020. Incremental Potential Contact. Intersection- and Inversion-free, Large-Deformation Dynamics. *ACM TOG*.
* T. Li et al. 2017. Learning a Model of Facial Shape and Expression from 4D Scans. *ACM TOG*.
* C. Loop. 1987. Smooth Subdivision Surfaces Based on Triangles. *Master’s thesis, University of Utah*.
* S. Ploumpis et al. 2026. [GNM Head. A Generative aNthropometric Model of the Human Head](https://arxiv.org/abs/2607.23687). *Technical report*.
* S. D. Porumbescu, B. Budge, L. Feng and K. I. Joy. 2005. Shell Maps. *ACM TOG*.
* R. W. Sumner and J. Popović. 2004. Deformation Transfer for Triangle Meshes. *ACM TOG*.
* B. Walter et al. 2007. Microfacet Models for Refraction through Rough Surfaces. *EGSR*.
