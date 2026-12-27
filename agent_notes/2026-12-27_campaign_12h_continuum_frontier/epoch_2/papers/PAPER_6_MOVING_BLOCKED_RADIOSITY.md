# Blocked-Solid-Angle Moving Radiosity: Furnace-Invariant Articulated Multi-Bounce Transport Without Disocclusion Lag

*Anonymous submission for review · Global illumination*

## Abstract

A moving collar changes both the radiance incident from nearby surfaces and the fraction of a hemisphere that those surfaces occupy. Carrying old indirect irradiance into a new pose can therefore add light in directions already counted as sky. We instead transport the mean return conditional on hitting the scene. The current blocked fraction multiplies this conditional field before a separate point gather. Positive row closure bounds a unit furnace by one even on closed white components, where the iteration can be nonunique. Under contraction we propagate a returned-iterate residual through prolongation and observation. The resulting bound excludes spatial and quadrature bias.

In 11 articulated frames, **5,767,168 paired continuous-surface paths** measured the effect of changing a shirt from .04 to .82 reflectance. Worst jaw lift errors were 148.48% for frozen illumination, 4.99% through one return and 2.00% for recurrent transport. The recurrent mean was 0.93%. All 1,464 complete openings discarded their blocked return immediately. Stale addition reached 1.609375 on release with a turn and 1.765625 over the sequence. Worst indirect collar error was 9.04%, with a marginal reference interval permitting 10.60%. A lower-sample fresh-visibility trial exceeded the collar target. A captured-input Metal demonstration establishes neither a cost for tracing a new pose nor a real-time guarantee.

**CCS concepts** · Computing methodologies → Global illumination, rendering, animation.  
**Keywords** · radiosity, conditional expectation, visibility, temporal reuse, final gathering

![The lower row compares stale and conditional furnace responses, logarithmic jaw errors and indirect collar uncertainty at every motion sample.](p05_papers_5_6_figures.webp)

*Figure 1. Panels D–F.* D takes the largest receiver value per frame in a diffuse white furnace. E compares predicted and traced under-jaw lift in the same registered samples. F removes the direct cloth term path by path. Each blue bar maps both endpoints of a marginal 95% reference interval through the relative error function. The dashed line is 10%. Panels A–C belong to [the fiber study](PAPER_5_ORDERED_DUAL_SCATTER_HAIR.md).

## 1. Introduction

At a vertex near the head, a release and turn changed measured sky access from $4/64$ to $43/64$. Suppose the previous state was perfectly white. Its blocked return was $60/64$. Adding it to the new direct term produces $103/64$. A physically admissible history has become inadmissible in one frame.

The old return contained two quantities with different reasons to change. One is the measure of the set of blocked directions. The other is the average brightness seen in those directions. In a furnace the latter is at most one, independently of the measure. Reusing that conditional quantity with the **new** measure removes the excess. A surface exposed completely to the environment has no room for a historical bounce, even on the first iteration.

A second issue survives correct energy accounting. A finite patch and a point on it need not see the same proportion of bright cloth. Reciprocal area exchange is useful for recurrence. Observing that recurrence through a pointwise gather can be more accurate. We distinguish the aperture invariant, finite iteration error and spatial error, then measure all three. The phrase *without disocclusion lag* refers to immediate cancellation at complete openings and a tested one-frame return to the neutral state. Partial openings still depend on the estimated conditional radiance.

## 2. Related work and attribution

[Hanrahan, Salzman and Aupperle (1991)](https://graphics.stanford.edu/papers/rad/) use a hierarchical form-factor representation and progressive refinement. [Chen (1990)](https://doi.org/10.1145/97880.97894) studies incremental updates under geometric and material changes. [Bekaert, Dutré and Willems (1996)](https://graphics.cs.kuleuven.be/publications/FRGSUAMCTWOIS/index.html) study Monte Carlo final gathering. [Majercik et al. (2019)](https://jcgt.org/published/0008/02/01/) combine dynamic diffuse illumination with ray-traced irradiance fields. We inherit the separation of transport and observation and the use of temporal coherence. We make no claim to have introduced either.

[A01](../../epoch_1/A01_albedo_multibounce_lighting/REPORT.md) separates balanced patch exchange from point observation. [A02](../../epoch_1/A02_roster_multibounce_light_rig/REPORT.md) tests fixed poses and a revised emitter rig. [A03](../../epoch_1/A03_dynamic_moving_radiosity/REPORT.md) introduces the moving conditional field, its furnace argument and a residual in coarse irradiance. The [design memorandum](../../consults/H03_MID_EPOCH2_CONSULT.md) asks for a test directly in the conditional variable. We derive the corresponding observation certificate, isolate prolongation and coarse error with a fine-only control, and replicate the trajectory with an independent implementation of the iteration. The reference tracer is independent of solved illumination. Its geometry, intersection kernel and seeds are shared with the A03 reference for exact replication.

## 3. Discrete formulation

### 3.1. Variables and dimensions

Work in one spectral channel. Apply the following arguments independently in linear RGB. At a surface point with normal $n$ define the probability measure
$\mathrm d\nu_n(\omega)=(n\cdot\omega)_+\,\mathrm d\omega/\pi$.
Its mass is $2\int_0^{\pi/2}\cos\theta\sin\theta\,\mathrm d\theta=1$. “Blocked solid angle” means this **cosine-weighted** fraction. For $m$ fine and $n_c$ coarse sites let $\mathbf1$ denote a compatible vector of ones.

| Symbol | Size | Meaning |
|---|---|---|
| $D,V,E_{\rm obs}$ | $m$ | Direct irradiance divided by $\pi$, escape probability and observed irradiance divided by $\pi$ |
| $b=\mathbf1-V,\ B=\operatorname{diag}(b)$ | $m,\ m\times m$ | Current fine blockage |
| $D_c,V_c,E_c,b_c,B_c$ | coarse analogues | Same convention on finite patches |
| $R,R_c$ | square diagonal | Diffuse reflectance in $[0,1]$ |
| $F_c$ | $n_c\times n_c$ | Nonnegative power exchange divided by receiver area, $F_c\mathbf1=b_c$ |
| $K=B_c^\dagger F_c$ | $n_c\times n_c$ | Conditional transition, zero on open rows |
| $P$ | $m\times n_c$ | Nonnegative prolongation with $P\mathbf1=\mathbf1$ |
| $G$ | $m\times m$ | Current nonnegative first-hit gather with $G\mathbf1=b$ |

For a nonnegative diagonal $B_c$, $B_c^\dagger$ has reciprocal entries on positive rows and zero elsewhere. Since $F_c\ge0$, a row with $b_{c,i}=0$ has no positive entry. Consequently $B_cK=F_c$ and $K\mathbf1=\chi$, where $\chi_i$ is one on blocked rows and zero elsewhere. For actual lamps $D$ can exceed one. A unit diffuse furnace replaces all sources by unit exterior radiance and sets $D=V$, $D_c=V_c$.

### 3.2. Conditional return and receiver

Each incident direction escapes or hits another surface. Conditioning on the latter event gives a mass $b_{c,i}$ multiplying a conditional mean. The coarse equation and the definition of the state are

$$
E_c=D_c+F_cR_cE_c,\qquad
u_i=\begin{cases}(E_{c,i}-D_{c,i})/b_{c,i}& b_{c,i}>0,\\
0& b_{c,i}=0.\end{cases}
$$

On open rows $E_c=D_c$. Thus $E_c=D_c+B_cu$. Premultiplying the return by $B_c^\dagger$ gives

$$
\Phi(u)=KR_c(D_c+B_cu),\qquad u=\Phi(u).\tag{1}
$$

Conversely, if (1) holds then $B_cu=F_cR_c(D_c+B_cu)$, and adding $D_c$ recovers the coarse equation. This direct form avoids subtracting nearly equal irradiances and dividing the resulting numerical error by tiny blocked fractions.

The intermediate outgoing fine field is $R(D+BPu)$. Make one current first-hit observation:

$$
\mathcal O(u)=E_{\rm obs}=D+GR(D+BPu)
             =D+GRD+GRBPu .\tag{2}
$$

The three terms count zero, one and at least two diffuse returns. The current first hit is not fed back into (1). At a camera sample, interpolate $E_{\rm obs}$ and multiply by that sample's reflectance once. A collar pixel is itself cloth, so its direct outgoing radiance changes when shirt reflectance changes. A skin pixel has unchanged direct radiance.

### 3.3. Building rows from a moving carrier

The dense experiment uses 63,031 carrier vertices and 1,681 floor vertices, 115,481 opaque subject triangles and 3,200 floor triangles. The transparent cap and groom are outside the diffuse experiment. Rebuild the posed BVH, normals and lumped areas, assigning one third of each triangle's area to each corner. The [pose model](../../epoch_1/A03_dynamic_moving_radiosity/a03_pose.py) combines jaw motion up to 35°, 14 mm of slide and up to −18° of nod, neck twist and a 30 mm front pull with 10.5 mm rise. These are stress motions without an anatomical collision claim. Identical poses share deterministic visibility rows after rebuilding the intersection scene for the random paths.

At every fine site cast 64 rotated cosine directions. For a hit split the weight $1/64$ among triangle corners. Round two barycentric coordinates down to multiples of $2^{-46}$ and take their complement for the third. Rounding down cannot make the sum exceed one. Each resulting vote is a nonnegative multiple of $2^{-52}$, and each partial row sum is at most one. It is therefore exactly representable in binary64. Count every miss toward $V$. Each vote spends exactly its mass on one side of $V+G\mathbf1=\mathbf1$. The affine sky $L_0+\omega_y L_1$ contributes $V L_0+M_yL_1$, where $M_y$ is the sum of escaping vertical direction components divided by 64.

For a tangent disc with axis $k$, slope $s$, tangent frame $x,y$ and unit-disc coordinates $a,b'$, set $d=k+s(ax+b'y)$. With radiance $P_\ell |d|^4/s^2$, the solid-angle Jacobian $s^2/|d|^3$ and cosine $(n\cdot d)_+/|d|$ leave $P_\ell(n\cdot d)_+$ under uniform disc probability. The deterministic arm integrates on 24 spokes with edge refinement. Between detected horizon or blocker boundaries the radial primitive of $(a_0+a_1 r)r$ is $a_0r^2/2+a_1r^3/3$. Thin occluders between probes can escape detection. The reference samples continuous disc points and tests visibility separately.

Fix 512 material-compatible patches in rest space, including 232 skin, 184 shirt, 32 internal and ocular, and 64 floor patches. Per patch pair 64 stratified vertex-area samples with 64 cosine directions. Escapes determine $V_c$ and the coarse sky moment. The direct disc term and material are restricted by current lumped area. The coarse histogram $H$ receives barycentric hits. The four nearest current centers in the same chart, measured in position and 32 mm times normal, receive normalized inverse-square weights. Rounding three weights down at $2^{-48}$ and assigning the complement to the largest enforces convexity. The [construction](../../epoch_1/A03_dynamic_moving_radiosity/a03_moving_radiosity.py) specifies the deterministic strata, phase rotations and partition.

**Balancing lemma.** Let $A_i>0$ be patch areas, $t_i=A_i b_{c,i}$ and

$$
C_{ij}=\frac{A_iA_j(H_{ij}+H_{ji})}{A_i+A_j}
       +\mathbf1_{i=j}\,0.0005\,t_i .
$$

$C$ is symmetric and nonnegative. If $A_iH_{ij}=A_jH_{ji}$, its off-diagonal seed is $A_iH_{ij}$ by substitution. Take $x_i=1$ for $t_i>0$ and zero elsewhere. Perform 16 simultaneous updates $x_i\gets x_i\sqrt{t_i/[x_i(Cx)_i]}$ on positive targets. The diagonal seed makes the denominator positive. The iteration count affects redistribution. The following cap proves feasibility independently of convergence. Let $p_i=x_i(Cx)_i$ and $s_i=\min(1,t_i/p_i)$ where $p_i>0$, zero otherwise. The capped matrix $W_{ij}=s_ix_i C_{ij}x_js_j$ is symmetric and

$$
0\le\sum_j W_{ij}=s_ix_i\sum_j C_{ij}x_js_j
\le s_ix_i\sum_j C_{ij}x_j=s_ip_i\le t_i .
$$

Add $t_i-\sum_j W_{ij}\ge0$ to the diagonal, then divide row $i$ by $A_i$. The ideal $F_c$ has row sums $b_c$ and $\operatorname{diag}(A)F_c$ is symmetric. In the finite implementation round off-diagonal transfers down to multiples of $2^{-52}$ and close the diagonal by subtraction. This preserves row mass and nonnegativity. The measured maximum absolute reciprocity defect was $2.077\times10^{-11}$ mm². The proofs below require positivity and row closure. Power reciprocity alone cannot replace either.

## 4. Two certificates

**Theorem 1 (conditional furnace invariance).** At every pose assume the rows of §3.1 are current. For a unit furnace, initialize a conditional history $0\le u^0\le\mathbf1$ and set its open rows to zero. For any number of Jacobi updates (1), including none, and every $0\le R,R_c\le I$ diagonal,

$$
0\le u^j\le\mathbf1,\qquad V_c\le D_c+B_cu^j\le\mathbf1,\qquad
V\le\mathcal O(u^j)\le\mathbf1 .
$$

At a fully opened fine receiver $i$, $\mathcal O_i(u)=D_i$ immediately for any finite history, even outside a furnace. The invariant requires no strict contraction.

**Proof.** Suppose $0\le u^j\le\mathbf1$. Since $B_c$ is nonnegative diagonal,

$$
0\le V_c\le V_c+B_cu^j\le V_c+B_c\mathbf1=V_c+b_c=\mathbf1.
$$

Diagonal reflectance cannot increase any nonnegative entry. Multiplying by the positive operator $K$ gives
$0\le K R_c(V_c+B_cu^j)\le K\mathbf1=\chi\le\mathbf1$.
The left-hand expression inside the inequalities is $u^{j+1}$ and it vanishes on open rows. This proves induction. Prolongation is convex, so
$0\le Pu^j\le P\mathbf1=\mathbf1$.
Hence $0\le V\le V+BPu^j\le V+B\mathbf1=\mathbf1$. Using the reflectance bound again yields

$$
0\le GR(V+BPu^j)\le G\mathbf1=b,\qquad
V\le V+GR(V+BPu^j)\le V+b=\mathbf1 .
$$

When $b_i=0$, every entry of row $i$ of $G$ is zero since their nonnegative sum is zero. Row $i$ of $B$ is zero too. Both the inner and observed fields there equal $D_i$. Changing pose alters none of these implications. Carrying a conditional history through a convex remap preserves its range by the same row argument. A switch from HDR illumination to the furnace must initialize an admissible history. $\square$

**What happens at $q=1$.** The map is monotone. From zero, $u^1\ge u^0$ and induction gives a nondecreasing sequence bounded by one. Each component converges and continuity gives a passive fixed point. This proves existence even at the boundary. It does not imply uniqueness or convergence from an arbitrary admissible start. For a closed two-patch white component take $B_c=R_c=I$, $D_c=0$ and $K=\left(\begin{smallmatrix}0&1\\1&0\end{smallmatrix}\right)$. Then $q=1$, every constant is fixed and $(.25,.75)$ alternates forever with $(.75,.25)$. All these histories satisfy the theorem. Equality to one everywhere can also fail if $P$ gives weight to open coarse rows carrying zero. The invariant is a ceiling.

**Stale additive counterexample.** A previously white receiver has additive return $1-V_{\rm old}$. Retaining it gives
$E_{\rm stale}=V_{\rm new}+1-V_{\rm old}=1+(V_{\rm new}-V_{\rm old})$.
For vertex 44,161 on frame 10, $V_{\rm old}=.0625$ and $V_{\rm new}=.671875$. Hence $E_{\rm stale}=1.609375$. Frame 01 has a larger witness $0\to49/64$ and peak $113/64=1.765625$. Both are dyadic and exact in binary64. These witnesses compare with a previously saturated white system. The physical-lamp stale arm in §6 instead reuses the actual previous return for each shirt.

**Theorem 2 (conditional residual at the fine receiver).** Write $M=KR_cB_c$, $C=GRBP$, $q=\|M\|_\infty<1$. For any returned $u$, compute $r_u=\Phi(u)-u$ on that iterate. Then (1) has one solution $u^*$ and

$$
\|\mathcal O(u^*)-\mathcal O(u)\|_\infty
\le\|GRBP\|_\infty\,\frac{\|r_u\|_\infty}{1-q} .\tag{3}
$$

**Proof.** For any matrix $A$ and vector $x$,
$|(Ax)_i|\le\sum_j|A_{ij}||x_j|\le\sum_j|A_{ij}|\|x\|_\infty$.
For nonnegative $A$, $x=\mathbf1$ attains the largest row sum, so $\|A\|_\infty=\max_i(A\mathbf1)_i$. Applying the vector bound twice gives $\|AB\|_\infty\le\|A\|_\infty\|B\|_\infty$. Thus $\|M^j\|_\infty\le q^j$. The tail of $\sum_{j=0}^\infty M^j$ from index $k$ has norm at most $\sum_{j=k}^\infty q^j=q^k/(1-q)$, tending to zero. Multiplication of the partial sum through $j=N$ on either side by $I-M$ gives $I-M^{N+1}$, tending to $I$. The inverse exists, is nonnegative and has norm at most $1/(1-q)$. Hence $u^*=(I-M)^{-1}KR_cD_c$ is unique. Subtraction gives

$$
(I-M)(u^*-u)=KR_cD_c-(I-M)u=r_u,\quad
\mathcal O(u^*)-\mathcal O(u)=C(I-M)^{-1}r_u .
$$

Taking the norm, then applying the two bounds in order gives (3). The bound is attained in one dimension when $C>0$ and $M=q$. In general it is an inequality. The exact operator norms need only two reductions, since $P\mathbf1=\mathbf1$ implies
$q=\max_i(KR_cb_c)_i$ and $\|C\|_\infty=\max_i(GRb)_i$.
$\square$

Compute each channel's own $q$, gain and residual. Reject a noncontractive physical solve or a bound above $10^{-4}$. The norm on coarse irradiance $F_cR_c$ differs from the conditional norm. Using the former to certify the latter without accounting for $B_c^\dagger$ can amplify a small residual on an almost open row. A camera's convex interpolation and reflectance in $[0,1]$ cannot increase (3). A difference of two shirt arms is bounded by the sum of their absolute bounds by the triangle inequality.

## 5. Spatial errors that the residual cannot see

### 5.1. Exact comparison on a fixed sample

Hold the fine ray record fixed. For this diagnostic alone feed it back as $E_f=D+GR E_f$. This is a fine sampled fixed point, with no reciprocal power repair. It is uniquely defined in the experiment because $\|GR\|_\infty\le .820000000000001$. Let $w=B^\dagger GR E_f$. The same zero-row argument as before gives $Bw=GR E_f=E_f-D$. Define a restriction $Q_b$ by

$$
(Q_bw)_a=\frac{\sum_{i\in a} A_i b_i w_i}{\sum_{i\in a} A_i b_i}
$$

using current fine areas $A_i$ and zero where the denominator vanishes. This choice minimizes $\sum_{i\in a}A_i b_i(w_i-z)^2$ when the sum of weights is positive, since its derivative vanishes at the displayed mean and its second derivative is twice that sum.

For any iterate $u$,
$E_f=D+GR(D+Bw)$ because $E_f=D+Bw$ inside the gather. Subtract this form from (2). Adding and subtracting $Pu^*$ and $PQ_bw$ gives the **signed** identity

$$
\begin{aligned}
\mathcal O(u)-E_f
&=GRB(Pu-w)\\
&=\underbrace{GRBP(u-u^*)}_{\text{iteration}}
 +\underbrace{GRBP(u^*-Q_bw)}_{\text{coarse transfer}}
 +\underbrace{GRB(PQ_bw-w)}_{\text{restriction and prolongation}} .
\end{aligned}\tag{4}
$$

The split depends on $Q_b$. Taking norms term by term gives an upper bound on their sum, with possible cancellation. Neither the second nor the third term contains the solver residual. For continuous-surface truth $E_{\rm path}$ on matching receivers one must add $E_f-E_{\rm path}$, which contains sampling, geometric and representation errors. The pointwise path target need not live on the mesh. In that case perform the subtraction after applying the same camera and region functional. Do so separately in each shirt arm before differencing.

### 5.2. A balanced patch is a different observer

Consider two unit-area patches with

$$
F=\begin{pmatrix}.25&.25\\.25&.25\end{pmatrix},
\quad G=\begin{pmatrix}.125&.375\\.125&.375\end{pmatrix},
\quad D=(.5,.5)^T,\qquad R=\operatorname{diag}(.5,\rho).
$$

$F$ is reciprocal, both matrices are positive and each row closes to .5. The finite-patch solution of $E=D+FRE$ is constant with
$e=.5/[1-.25(.5+\rho)]$, since both right-hand sides coincide. With observer $H=F$ or $G$, the first patch's outgoing signal is
$.5[.5+(.5H_{11}+\rho H_{12})e]$.
Subtracting $\rho=.04$ from $.82$ gives .0841169873 with $F$ versus .1156608576 with $G$, **27.27%** relative error. Both pass the furnace bound. The construction demonstrates non-equivalence. Choosing the more accurate observer on geometry requires independent evidence.

The verifier also recomputes the following errors from the full-precision [A01](../../epoch_1/A01_albedo_multibounce_lighting/metrics_a01.json) and [A02](../../epoch_1/A02_roster_multibounce_light_rig/metrics_a02.json) Elba records. Here $F$ is the actual equilibrated fine exchange used to solve the fixed scene. Only the last receiver is changed. These earlier path runs were rescored, outside the new 11-frame count.

| Fixed scene | Pairs per region | Path lift | $F$ lift | Error | $G$ lift | Error |
|---|---:|---:|---:|---:|---:|---:|
| A01 | 393,216 | .020489059 | .023056901 | 12.533% | .020534444 | .222% |
| A02 | 131,072 | .028043673 | .031684862 | 12.984% | .028195110 | .540% |

The lighting and seating differ between these scenes. The comparisons are within rows. Reciprocal power balance can redistribute which parts of the scene are seen, even when the mass of the hemisphere remains unchanged.

## 6. Experimental design

### 6.1. Estimand, motion and controls

Use a 1024² camera with 370 mm gate, 8° yaw and −2° pitch. Evaluate rest-material masks at the current frontmost opaque surface before grooming. For the jaw require skin, $|x|<53$, $170<y<210$, $z>85$ mm and $n_y<-.50$. For the collar require cloth, $|x|<75$, $y>130$, $z>55$ mm. The [registration code](../../epoch_1/A03_dynamic_moving_radiosity/verify_a03_moving.py) uses the inherited rasterizer for correspondence, then promotes barycentrics to binary64, projects negatives to zero and renormalizes. All arms use the same camera hits. No region enters the lighting equation.

For pixel $p$ let $I_p$ interpolate vertex irradiance and $\rho_p$ be the interpolated receiver reflectance. The signal is outgoing linear $Y=(.2126,.7152,.0722)\cdot(\rho_p I_p E_{\rm obs})$. Lift is the mean signal for $\rho_{\rm shirt}=.82$ minus that for $.04$. Geometry, camera and emitters stay fixed within a pair. We use the unexposed A01/A03 diffuse rig throughout these 11 frames. There are seven distinct poses. Repeated frames count separately, with independent random seeds and the actual previous history.

* **Frozen** uses A01's five packed polynomial coefficients on corresponding vertices. Only the camera sample and reflectance evaluation change with pose.
* **Direct** uses $D$. **First** uses $D+GRD$ on the current scene.
* **Stale** uses $D_t+[\mathcal O_{t-1}-D_{t-1}]$ on corresponding vertices, keeping each shirt's old return separately. Frame 00 is initialized with the current solution.
* **Full** recomputes fine and coarse visibility for each distinct pose and performs 24 updates of (1). Both interventions begin at the same previous live state. The initial field is zero. The history passed on is white on even frames and black on odd frames. Open coarse rows are set to zero before iteration.
* **Captured** decodes the four unsolved pose records of the A03 demo. Verify positions against the current vertices, decode the gather and symmetric seed, rebalance, renormalize rounded $P$ weights and perform the same conditional solve in binary64. The capture is matched to its own geometry. There is no interpolation between recorded poses.
* **Fine** and **projected fine** evaluate $E_f$ and $E_f+GRB(PQ_bw-w)$ from (4). Both are diagnostics for this discrete visibility sample.

### 6.2. Paired path reference

For each of 11 frames and two regions trace $N=262,144$ paired histories. In the [continuous triangle kernel](../../epoch_1/A03_dynamic_moving_radiosity/a03_paths.cpp) start at a uniformly chosen eligible pixel and use its interpolated point and unit normal. The shared random walk draws one area sample per disc, tests blocker visibility and traces one cosine continuation from an offset of .008 mm. On escape add the affine sky in that direction. Every cloth hit changes both throughput vectors using the two albedos. Other reflectances are barycentrically interpolated. The continuation after depth 3, counting the camera surface as depth 0, survives with probability .67. A surviving weight is divided by .67. Its conditional expectation equals the previous weight times reflectance, since $.67/.67=1$.

The estimator sees neither transport matrix, prolongation, analytic source integral nor solved lighting. For the cosine continuation, the PDF cancels $(n\cdot\omega)_+/\pi$, and the disc argument of §3.3 gives the direct estimator. At each depth the product of the sampled reflectances and compensated survival factors therefore integrates the corresponding path order. The shirt has the largest reflectance, .82. After roulette begins the second moment of the throughput contracts by at most $.82^2/.67$ per step **before** accounting for escape. This crude ratio exceeds one, so it cannot by itself prove finite variance. The reported intervals are empirical normal approximations based on observed second moments, without a finite-sample coverage claim.

Use MT19937-64 seed $730310+10t+j$ for frame $t$ and region $j=0$ (jaw) or $1$ (collar). With $X_i$ the per-walk white-minus-black luminance, $\widehat\Delta=\sum_i X_i/N$ and
$\mathrm{SE}^2=\sum_i(X_i-\widehat\Delta)^2/[N(N-1)]$.
For indirect collar lift define a second variable on each walk $X_i^{\rm ind}=X_i-X_i^{(0)}$ and recompute its variance. Subtracting independent marginal variances would discard covariance. Use $\widehat\Delta\pm1.96\,\mathrm{SE}$ for each marginal reference interval. These intervals address path sampling only. They have no joint 11-frame coverage guarantee.

The relative error of estimate $a$ is $|a/\widehat\Delta-1|$ for positive lift. For positive interval endpoints $\ell,h$ its maximum over the interval is $\max(|a/\ell-1|,|a/h-1|)$ because $a/x$ decreases for $a\ge0$ and $x>0$. Frame means are unweighted arithmetic means of absolute relative errors. Reusing the original seeds tests replication. It does not create a second independent dataset.

## 7. Results

### 7.1. Motion and reflectance

[The new run](paper6.json) reproduced every A03 reference mean and standard error at binary64 precision. Frozen and first predictions also matched. Switching from the coarse irradiance solve to 24 conditional updates changed any full regional lift by at most $9.76\times10^{-15}$. Below the left group gives linear jaw lift. The last two columns give relative errors for the full prediction.

| Frame | Pose | Frozen | First | Full | Paired jaw ± 1 SE | Jaw | Indirect collar |
|---|---|---:|---:|---:|---:|---:|---:|
| 00 | Neutral | .020534 | .019796 | .020437 | .020525 ± .000074 | .43% | 4.91% |
| 01 | Jaw 17.5° | .021426 | .020542 | .021191 | .021298 ± .000076 | .50% | 6.68% |
| 02 | Jaw 35° | .022593 | .018393 | .018977 | .019093 ± .000073 | .61% | 4.29% |
| 03 | Yaw −35° | .014671 | .012890 | .013278 | .013457 ± .000065 | 1.33% | 5.07% |
| 04 | Yaw 0° | .020534 | .019796 | .020437 | .020602 ± .000075 | .80% | 5.35% |
| 05 | Yaw +35° | .024514 | .009445 | .009810 | .009866 ± .000051 | .57% | 4.81% |
| 06 | Reset | .020534 | .019796 | .020437 | .020609 ± .000075 | .83% | 6.08% |
| 07 | Pull 30 mm | .020534 | .011564 | .012345 | .012104 ± .000058 | **2.00%** | 7.23% |
| 08 | Release | .020534 | .019796 | .020437 | .020661 ± .000075 | 1.08% | 5.52% |
| 09 | Pull 30 mm | .020534 | .011564 | .012345 | .012171 ± .000058 | 1.43% | **9.04%** |
| 10 | Release, yaw −25° | .015316 | .015058 | .015525 | .015629 ± .000068 | .66% | 4.66% |

| Method | Frames | Jaw mean / worst | Jaw worst endpoint | Total collar mean / worst |
|---|---:|---:|---:|---:|
| Direct | 11 | 100 / 100% | 100% | 3.85 / 4.15% |
| Frozen | 11 | 28.92 / **148.48%** | 151.03% | 2.28 / 5.49% |
| Stale additive | 11 | 45.10 / 147.64% | 150.19% | .52 / 1.07% |
| First | 11 | 4.04 / **4.99%** | 5.86% | .79 / .94% |
| Full, fresh dense | 11 | **.93 / 2.00%** | **2.96%** | .51 / .64% |
| Captured, decoded | 4 | 1.01 / 1.43% | 2.38% | .49 / .55% |
| Fine fixed point | 11 | .28 / .89% | 1.93% | .35 / .48% |
| Projected fine | 11 | .49 / 1.29% | 2.24% | .48 / .61% |

The one-return prediction underestimates jaw lift in every frame. Full recurrence reduces mean jaw error by 76.9% and improves every frame. At yaw +35° the frozen prediction is .02451373, while the path estimate is .00986565. Their relative difference is 148.48%. The large percentage follows from a smaller denominator as well as excess predicted light. Through first and full give .00944501 and .00980954.

**Release.** Frame 07 predicts .01234518. On frame 08 the full value equals neutral .02043707 exactly in the recorded run. Stale addition retains .01234518, a 40.25% error. On frame 10 stale gives .00931944 versus full .01552515 and traced .01562889. The largest difference from the independently solved current receiver field at any newly visible vertex was $6.97\times10^{-16}$ or less. Across the trajectory no vertex exceeded $10^{-9}$ difference after 24 iterations. The furnace peaked at **1.000000000000**. This lag diagnostic is relative to a fresh solution of the same discrete model.

**Collar.** Direct radiance dominates the outgoing cloth signal. On frame 09 total predicted and traced lifts were 1.465302 and 1.473139. Indirect lift was .04150490 versus .04562979 with SE .00040710. The interval [.04483187, .04642771] permits a **10.60%** discrepancy at its upper endpoint, though the point error **9.04%** passes the 10% criterion. The mean-reference test and the more demanding endpoint test have different verdicts. The direct term must be removed separately for each method.

**Captured geometry.** Frames 02, 03, 09 and 10 share the demo's four pose records. Their maximum absolute captured-versus-fresh differences were $8.13\times10^{-9}$ in jaw lift and $3.83\times10^{-8}$ in total collar lift. This is a binary64 test of the decoded input representation. It omits the shader's binary32 reserve and reduction order and makes no prediction for a pose absent from the capture.

### 7.2. Iteration and spatial decomposition

For verification solve $(I-F_cR_c)E_c=D_c$ by dense linear algebra for each channel and set $u_{\rm ref}=KR_cE_c$. Its fixed-point residual gives its own certificate by (3). We compare $|GRBP(u-u_{\rm ref})|$ to the sum of both certificates plus $5\times10^{-14}$ for verification roundoff. Over 22 solves the maximum conditional $q$ was .8196783272 and the maximum gain was .8200000000000003.

| Updates | Largest $\|r_u\|_\infty$ | Largest bound (3) | Largest measured receiver error |
|---:|---:|---:|---:|
| 0 | 1.38219 | 6.22472 | .203968 |
| 6 | $1.4444\times10^{-4}$ | $6.5571\times10^{-4}$ | $3.7263\times10^{-5}$ |
| 12 | $3.8458\times10^{-8}$ | $1.7458\times10^{-7}$ | $1.2026\times10^{-8}$ |
| 24 | $7.3171\times10^{-15}$ | $3.3217\times10^{-14}$ | $2.8472\times10^{-15}$ |

At six updates the observed error happened to be small, but the worst certificate would have rejected the result. The maximum certificate on the dense reference itself was $5.03\times10^{-15}$. In the separate fine fixed point the residual bound was at most $9.38\times10^{-12}$. The signed decomposition (4) closed to $6.12\times10^{-12}$ over all vertices. In the same irradiance units the largest restriction/prolongation term was **.15935**, the largest coarse term **.18444**, and the largest combined spatial discrepancy **.20525**. These maxima need not occur at the same site and cannot be added as measured bias.

For example, neutral jaw lift was .020609705 with the fine fixed point, .020512418 after projecting its conditional field, and .020437070 with full coarse transport. The signed changes were $-9.7288\times10^{-5}$ and $-7.5347\times10^{-5}$. At the first pull they reversed sign, becoming $+1.6606\times10^{-4}$ and $+8.5666\times10^{-5}$. The solver bound alone could not have predicted either direction.

## 8. Exposed-eye flux and a lower-sample trial

### 8.1. An optical test outside the diffuse theorem

A refractive cap is outside Theorem 1. We test integrated iris flux separately. On the eleven orientations use the A02 finite discs with the [A04 exposed-cap sampler](../A04_live_visibility/iris.py), 256 launches per eye and lamp. Rotate by yaw about $Y$ followed in intrinsic coordinates by $-18^\circ$ times jaw angle divided by $35^\circ$ about $X$, then apply the gaze basis. Collar-only frames repeat the same orientation. The cap has radius $R_s=.535$ in globe radii, axial cutoff $H=.315/.535$, relative index $n=1.376$ and iris plane $z=H$ in cap coordinates. The sampler conditions the admissible azimuth intervals on hitting the iris annulus. It deposits transmitted flux into 24 angular sectors and eight equal-area annuli with a periodic, radially reflected cubic spline.

For an independent reference sample the **projected** cap uniformly, without conditioning on any lamp or pupil hit. If $N$ is the unit surface normal, the cap's surface area element is its projected area element divided by $N_z$. For a lamp beam $d$ from §3, set $v=d/|d|$, $\mu=N\cdot v>0$, $t=-(v-\mu N)/n$, $c=\sqrt{1-|t|^2}$. The unit transmitted ray is $t-cN$ because $t\cdot N=0$ and $|t|^2+c^2=1$. Intersect the plane at positive distance and reject hits outside the pupil-to-limbus interval. For the remaining hits use the unpolarized power transmittance

$$
\mathcal T=2n\mu c\left[(\mu+nc)^{-2}+(n\mu+c)^{-2}\right].
$$

This follows by subtracting each squared Fresnel amplitude from one, using $(a+b)^2-(a-b)^2=4ab$ and averaging the two polarizations. With globe radius $r_g$ in mm, the per-draw reference weight for integrated irradiance divided by $\pi$ is
$\pi(r_gR_s)^2(1-H^2)(N\cdot d)_+\mathcal T/N_z$
times the annulus indicator and RGB lamp power. The factor in front is projected area. Each lamp uses 262,144 independent draws per eye and frame. Lamp samples are independent, so channel variances add after multiplication by squared lamp powers. RGB components within a lamp share a draw. Use squared luminance of that lamp's power to combine its variance for $Y$.

The [optics verifier](verify_iris.py) drew 11,534,336 reference samples. Integrated RGB error, maximized over channels and eyes **after summing lamps**, peaked at **.8494%** on frame 05, eye index 1. Predicted RGB was $(116.8641,103.3419,80.5814)$ versus $(115.8957,102.4814,79.9027)$ in integrated units. The worst marginal interval endpoint over the sequence was 1.3344%, within 5%. The largest footprint mass defect was $1.34\times10^{-15}$ or less. Unit-sum deposition preserves input power because $\sum_i\sum_j w_{ij}f_j=\sum_jf_j\sum_iw_{ij}=\sum_j f_j$ when each footprint sums to one. It cannot repair an inaccurate ray sample.

This experiment excludes eyelids. A separate static control uses the A02 Elba mesh, 113,993 opaque triangles excluding globes, a different idealized $N_z\ge.87$ globe cap and a planar annulus. It tests 256 projected Sobol launches per eye and lamp against 1,048,576 independent uniform-surface reference draws overall. Total linear luminance flux was 497.576 versus $482.885\pm1.239$ SE in $Y\,\mathrm{mm}^2$, a 3.04% difference. This control integrates irradiance itself, uses different geometry, and cannot be pooled with the exposed-cap test. Neither estimator recorded a rim hit here. We do not assign a relative error to zero divided by zero. Moving eyelid visibility is open.

### 8.2. What a reduced visibility budget changes

The dense comparison uses $64{,}712\times64=4{,}141{,}568$ fine cosine rays plus $512\times64=32{,}768$ coarse rays before disc visibility. The proposed fresh visibility budget is much smaller.

| Work | Maximum segments |
|---|---:|
| 4,096 fine sites × 8 directions | 32,768 |
| 512 patches × 64 directions | 32,768 |
| 512 changing sites × 16 extra | 8,192 |
| 4,096 sites × 2 discs × 2 | 16,384 |
| 2 eyes × 2 discs × 256 launches × 2 segments | 2,048 |
| **Total** | **92,160** |

A 2.20 ms allocation at the full count requires $92{,}160/.0022=41.89$ million segments per second before any cost for refitting, balancing, solving, reconstruction or diffusion. This division is a requirement. **A04 fresh-visibility Metal timing is OPEN.**

We preserve a [separate A04 CPU snapshot](a04_snapshot.json) with source digest beginning `8518cf07`. It tests ten different speech and roar samples with the revised lamps, 32 iteration steps and a much smaller set of spatial sites. Each region again uses 262,144 paired paths. Its worst jaw error was 2.0721%, and the worst reported solver bound was $1.065\times10^{-6}$. At its frame 08 the indirect collar response was .03903773 versus .04987737 with SE .00045376, an error of **21.73%**. The snapshot failed its collar gate. Its floating-point furnace peak was 1.0000001192, inside its own $2\times10^{-6}$ allowance and above the strict unit ceiling. We do not transfer either the dense binary64 result or its exact row arithmetic to that implementation. This snapshot is a counterexample to inferring accuracy of a sparse visibility scheme from its solver certificate. The separate exposed-cap experiment in §8.1 uses the 11 orientations from §7.

A [second CPU snapshot](a04_repeat.json), digest `47561abe`, used 12 steps and revised spatial sampling at the same segment budget. At the identical pulled frame the prediction rose to .04299168 against .04987737, still **13.81%** low. Its worst jaw discrepancy was 2.6340%, its maximum receiver certificate $1.371\times10^{-6}$ or less and its peak furnace response 1.0000001192. Both snapshots are frozen observations of a concurrent experiment. Their changes cannot be attributed to the iteration count alone. They share the same path reference and do not add to our independent trial count.

## 9. Device evidence and cost

The [A03 demonstration](../../epoch_1/A03_dynamic_moving_radiosity/a03_moving_demo.loft) reads one of four captured, unsolved visibility inputs. It balances the seed, performs 24 Jacobi steps, checks rows, prolongs, gathers and draws. With $s$ seed nonzeros, $g$ fine gather entries and four prolongation weights per site, coarse sweeps require $O((16+24)s)$ work plus row operations. Fine prolongation and gather cost $O(4m+g)$ per channel. The recorded 10,462–12,973 seed entries imply 251,088–311,352 RGB edge multiply-accumulates in the 24 sweeps. These counts exclude fresh rays and acceleration updates.

We recomputed frame times as the last timestamp end minus the earliest start from the [A01](../../epoch_1/A01_albedo_multibounce_lighting/renders/profile_jaw_return.json), [A02](../../epoch_1/A02_roster_multibounce_light_rig/metal/) and [A03](../../epoch_1/A03_dynamic_moving_radiosity/renders/profile_a03_moving_demo.json) records. All are Apple M4 Metal, half precision and flagged **contended**. No elapsed speed ratio between unlike workloads is meaningful.

| Archived workload | Frames | Minimum ms | Median ms | Rank p95 ms |
|---|---:|---:|---:|---:|
| A01 fixed jaw, full frame | 45 | 5.503 | 9.193 | 17.172 |
| A02 Elba, full frame | 40 | 14.828 | 16.045 | 18.175 |
| A02 Troll, full frame | 40 | 19.917 | 23.143 | 27.570 |
| A02 Elba with B02 groom | 40 | 55.304 | 59.654 | 63.881 |
| A03 live solve and draw, captured visibility | 45 | **4.272** | 4.302 | 4.416 |
| A04 device refit and fresh visibility | — | OPEN | OPEN | OPEN |

A01's **1.938750 ms** minimum is the actor query alone. A03's **4.271875 ms** minimum covers elapsed device work, including the draw and excluding new visibility. The profile records 47 commands grouped into 11 timestamp intervals per frame. We never assign loop times by indexing a longer list of source passes. The captured shader uses binary32 reductions and a transport reserve. The [archived A03 CPU shader replay](../../epoch_1/A03_dynamic_moving_radiosity/REPORT.md) reported a maximum $7.06\times10^{-5}$ discrepancy in observed irradiance. This differs from our decoded binary64 comparison. The exclusive gate requires three uncontended blocks, 30 discarded warmups and 300 elapsed frames each, using the median rank-285 duration. None of the traces above satisfies that protocol.

## 10. Limitations, conclusion and reproducibility

A positive current gather and a bounded conditional history prevent super-unit diffuse output in the furnace. A fully open row forgets its bounce by algebra. A partially blocked point can remain too dark or too bright in ordinary lighting, especially with coarse interpolation, unobserved blockers or a change in the light rig. History must be reinitialized when its scale or admissibility changes. Frozen topology, a single carrier and two masks limit generalization. No theorem here covers arbitrary specular paths, skin appearance, grooming, perception or driver-dependent arithmetic.

The strongest empirical distinction is between solving the selected operator and choosing an accurate operator. Twelve iterations suffice for the dense residual gate on this sequence. Even an exactly solved reduced system can miss the collar. Observing the wrong finite patch can cost more than omitting later returns entirely.

Run the [one-core reproduction](REPORT.md#reproduction) with the [radiosity verifier](verify_paper6_radiosity.py) and [optics verifier](verify_iris.py). [Machine-readable evidence](metrics_p05.json) separates `paper6`, `static_iris`, `moving_iris`, `a04_cpu_trials` and `metal`. All empirical claims refer to the named poses, measurements and stored source digests.
