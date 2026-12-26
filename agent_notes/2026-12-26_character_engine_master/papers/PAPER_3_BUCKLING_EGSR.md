# Exact-Arclength Micro-Buckling with Two-Node Hermite GGX Quadrature

## Abstract

A compressed sinusoidal surface spends more projected area near its extreme slopes than a variance-matched Gaussian predicts. These slopes can carry a highlight or place it below the light horizon. We invert the exact arclength of a sinusoid, retain its projected slope distribution, and integrate an anisotropic GGX response using two signed slope nodes per light direction. We interpolate the smooth normalization of the frame before applying visibility clamps. The resulting rational response admits a closed interval integral for complete periods and a short cosine expansion for opposed grazing. In an opposed ±75° zoom experiment, the largest change in mean luminance fell from 5.72858% to 0.00231%. For these material and orientation settings, a Fourier bound limits drift to 0.02147% for any footprint width. The largest bias against direct phase integration was 0.00552%. Across six analytic HDR environments and four materials, full-period linear RGB RMSE was $6.39\times10^{-8}$ against 256 projected samples, compared with $3.34\times10^{-3}$ for matched Gaussian integration. These comparisons isolate slope filtering at fixed incident directions. An animated implementation uses two storage buffers. A separate, earlier Metal capture establishes a 0.935 ms minimum for the previous implementation under contention. The revised shader has static validation only.

![Paired drift curves, six-by-four error comparison, and the historic 60-frame timing series](buckling_v2_grazing_hdr_proof.webp)

**Figure 1.** The left plot follows the original worst pair of curves with fixed normalization over each sweep. Values below 0.001% share the plotting floor. The right table gives reductions in linear RGB RMSE for complete periods. The lower strip shows every frame of the earlier Apple M4 capture in acquisition order. Only three of the 60 frames fell below 1 ms.

## 1. Introduction

The position of a highlight on a fine fold depends on how often the surface reaches each slope. A Gaussian and a sinusoid can have the same mean and variance while assigning very different probabilities to the two extrema. An additional failure appears when a normal crosses the horizon inside a pixel. A differentiable interpolant then attempts to approximate a function with a change of derivative. Increasing the accuracy of the smooth highlight alone cannot remove this error.

The key observation is that every clamped cosine in a one-band fold has an affine numerator and the same square-root denominator. The two symmetric quadrature nodes coincide in squared slope. A single tangent in that coordinate matches the normalization and its derivative at both signed nodes. We retain the affine numerators, locate the visibility boundaries, and integrate a separate numerator on each interval. This order of operations preserves the zero-light interval and the original nonzero view floor.

Our contributions are a two-node rational Hermite construction, a fixed-cost specialization for moving rectangular footprints at opposed grazing, and a comparison against direct projected microprofiles under six physically parameterized illumination fields. We distinguish a general complete-period integral from the cheaper approximation used in the opposed GPU example. The two share interpolation conditions and a response model. Their arithmetic costs differ.

### Related work

[Han et al. (2007)](https://www.cs.columbia.edu/cg/normalmap/) formulate normal filtering as a convolution with the BRDF. [Yan et al. (2014)](https://rgl.epfl.ch/publications/Yan2014Rendering) work with the distribution of normals in a pixel to resolve glints. Here the normal distribution comes from a single analytic height band. This restriction permits interval integration and excludes arbitrary high-resolution normal maps.

[Olano and Baker (2010)](https://userpages.cs.umbc.edu/olano/papers/lean/) store slope statistics in a common frame. [Toksvig (2005)](https://www.tandfonline.com/doi/abs/10.1080/2151237X.2005.10129203) uses shortening of the mean normal. We compare local GGX adaptations of those statistics and specify the adaptations below. We use an anisotropic form of the GGX distribution of [Walter et al. (2007)](https://www.graphics.cornell.edu/~bjw/microfacetbsdf.pdf) and a prescribed separable visibility approximation.

## 2. Geometry and projected measure

Let $x$ embed a material chart and $g$ denote the rest phase covector. The physical frequency is $k_p=\sqrt{g^\top[(Dx)^\top Dx]^{-1}g}$. In a projected coordinate $u$, height and slope are

$$
h(u)=\frac{q}{k_p}\sin(k_pu+\phi), \qquad s=q\cos(k_pu+\phi).
$$

For stored excess $\epsilon$, the exact arclength constraint is

$$
1+\epsilon=\frac{1}{2\pi}\int_0^{2\pi}\sqrt{1+q^2\cos^2 t}\,dt
           =\frac{2}{\pi}E(-q^2).
$$

Here $E$ takes the elliptic parameter. The derivative of the integral with respect to $q$ is positive for $q>0$, giving one nonnegative inverse. The shader interpolates 256 float32 values at $\epsilon_j=(j/255)^2/4$ in the coordinate $2\sqrt{\epsilon}$. Exactness refers to the continuous law. The largest measured relative length error of the table was $3.29\times10^{-5}$ percent on 200,001 queries. Storage follows the authored law $\epsilon=\eta\max(k_{\rm live}/k_{\rm rest}-1.01,0)$ with $\eta=0.13$ in the animated patches. A rigid transform preserves the metric. Earlier tests found zero activations over 794,240 rigid trials.

A scalar phase per chart enforces integrability. Whereas [Knöppel et al. (2015)](https://www.cs.cmu.edu/~kmcrane/Projects/StripePatterns/) allow singularities in a global stripe pattern, the geometry fixture explicitly prices seams. On each connected chart, minimize $E_c=\sum_{f\in c}w_f\|G_f\phi-d_f\|^2/k_0^2$ with one pinned vertex, barycentric gradients $G_f$, fixed weights $w_f$ and target magnitude $k_0=\pi$ rad/mm. A binary spatial hierarchy chooses between $E_c$ and the sum of child costs plus $\lambda$ times newly cut length. This is optimal within the hierarchy at a fixed price. The earlier 24,820-triangle head experiment reduced weighted RMS vector discrepancy from 63.12% to 13.40% using 470 charts and 9.55% of the interior edge length in cuts. Both orbital regions remained above 17%. The optical experiments below are independent of this mesh. The [geometry and lookup results](../../astra_ultra_wave3/lane_12_buckling_egsr_paper/metrics_lane_12.json) are retained from the earlier study.

For a rectangular pixel, write $\theta=\phi+aU+bV$ for independent uniform $U,V$ on $[-1/2,1/2]$. We integrate over **projected length**. The density over a full period is $1/(\pi\sqrt{q^2-s^2})$. Its two-node Gaussian rule uses $s_\pm=\pm q/\sqrt2$ with weights $1/2$, matching moments through degree three. The full-period nodes also serve as interpolation sites on a partial pixel. We integrate the interpolant over the actual phase support of that pixel.

## 3. A rational Hermite rule

### 3.1 Response and the old failure

Use the frame $(T,B,N)$ with $T$ across the crests. Write $r=\sqrt{1+s^2}$, $N_s=(N-sT)/r$ and $T_s=(T+sN)/r$. For the unit half-vector $(x,y,z)$ and widths $\alpha_x,\alpha_y$, let

$$
D(s)=(z-xs)^2+\frac{(x+zs)^2}{\alpha_x^2}+\frac{y^2(1+s^2)}{\alpha_y^2}.
$$

For direction $j$, write $\lambda_j=j_N-sj_T$. Set $c_l=\max(\lambda_l/r,0)$, $c_v=\max(\lambda_v/r,f)$, $f=0.001$, $k=(1+(\alpha_x\alpha_y)^{1/4})^2/8$, $\beta=1-k$, and $F=0.035+0.965(1-V\cdot H)^5$. Our scalar response to one unit of incident energy is

$$
I(s)=\mathbf1_{z-xs>0}\frac{F}{4\pi\alpha_x\alpha_y}
       \frac{(1+s^2)^2}{D(s)^2}
       \frac{c_l}{(k+\beta c_l)(k+\beta c_v)}.
$$

The macro diffuse term is fixed across methods. The optical model allows a nonzero contribution where the unclamped view cosine is negative. Removing these slopes would silently change the comparison.

The [previous study](../../astra_ultra_wave3/lane_12_buckling_egsr_paper/PAPER.md) fitted a cubic Hermite polynomial to the mask at two moment-matched nodes. It integrated the GGX double poles using harmonics 4–24, falling back to a secant near crossings. The standard 1,728 angular profiles, including partial pixels, gave 99.66% lower RMSE than a matched Gaussian and 0.0171% worst dark-skin drift in four standard rigs. In the opposed geometry, $q=0.338637>\cot 75^\circ=0.267949$. The kink lies between a node and the support edge. The secant crosses it, giving 5.72858% drift. A prior order-96 convolution control reduced that to 0.0188%.

### 3.2 Interpolate before clamping

Let $w=s^2$, $w_0=q^2/2$, $h_0=\sqrt{1+w_0}$ and $\delta=w-w_0$. We use either of two lifts,

$$
R_T=h_0+\frac{\delta}{2h_0}, \qquad
R_P=h_0\frac{4h_0^2+3\delta}{4h_0^2+\delta}.
$$

The tangent $R_T$ is the unique cubic-or-lower Hermite interpolant of the even function $r(s)$ at the two signed nodes. Symmetry removes odd powers. The rational $R_P$ additionally matches the second derivative in $w$. Indeed,

$$
R_T-r=\frac{(r-h_0)^2}{2h_0}\le\frac{q^4}{32},\qquad
R_P-r=-\frac{(r-h_0)^3}{r^2+3h_0^2}.
$$

The second identity follows by multiplying through by $r^2+3h_0^2$. Thus the value and first derivative in $s$ agree at both nodes. The unclamped lighting numerators follow from $r(s_\pm)c_j^{\rm raw}(s_\pm)$. Their average gives $j_N$ and their difference gives $2s_+j_T$ in minus-to-plus order. We can equivalently read these components directly from the light frame. Substitution preserves the entire response and its first derivative at each node on a smooth branch. At a clamp the statement applies to the corresponding one-sided formulas.

This is a **model-based quadrature**. Two signed lighting samples suffice because the denominator and its poles are known. There is no claim that two evaluations of an arbitrary black-box BRDF determine the integral. The analytic implementations factor out common work and need no additional BRDF calls at interval edges or integration knots.

### 3.3 Complete periods under arbitrary illumination

The HDR experiment uses $R_P=P/Q$ and $D_j=kP+\beta\lambda_jQ$. Intersect $[-q,q]$ with the positive half-lines of $\lambda_l$ and $z-xs$. Split the result at $\lambda_v=f r$, solving in the normal angle $\arctan s$. For positive light, the mask on the two branches is

$$
M_{\rm live}=\frac{\lambda_l P Q}{D_lD_v},\qquad
M_{\rm floor}=\frac{\lambda_l Q}{(k+\beta f)D_l}.
$$

The exact geometric split avoids dropping the floor interval. The two surrogate expressions can differ at this exact split by the small normalization error. The general integral uses the double poles of $D(s)^{-2}$ and the simple roots of at most two cubics. For $s\in[s_a,s_b]$ put $\theta_a=\arccos(s_b/q)$ and $\theta_b=\arccos(s_a/q)$. With $z_p=\sqrt{(-q-p)/(q-p)}$, the primitives for simple and double poles are

$$
J_1(p)=\frac{2}{\pi(q-p)z_p}
  \left[\arctan\!\left(z_p\tan\frac{\theta}{2}\right)\right]_{\theta_a}^{\theta_b},
\qquad
J_2(p)=\frac{pJ_1(p)+\pi^{-1}\left[q\sin\theta/(q\cos\theta-p)\right]_{\theta_a}^{\theta_b}}{q^2-p^2}.
$$

The first expression uses the tangent half-angle substitution. The second follows by differentiating $\sin\theta/(q\cos\theta-p)$ with respect to $\theta$. Take continuous branches along the integration interval. Pair complex conjugates and add the constant quotient times $(\theta_b-\theta_a)/\pi$ when degrees agree. The reference implementation handles the distinct-pole configurations of the test. Coincident mask poles require a confluent limit for general deployment. This CPU path uses root solves and complex arithmetic. Its sample count alone does not predict shader latency.


## 4. Opposed grazing in constant work

For half-vector $H=N$, set $c=\cos\gamma$, $d=\sin\gamma\cos\psi$, where the two directions make angles $\pm\gamma$ to the normal and $\psi$ is the fold roll. Choose the sign of the across axis so $d\ge0$. Then $\lambda_l=c-ds$ and $\lambda_v=c+ds$. The following construction assumes $c>f$ and the tested width and slope range. Write $R_T=a_0+b_0s^2$, $s=qX$, $X=\cos\theta$, $t=dq$, $m=b_0q^2$.

On $[0,\pi]$ the slope decreases. The two boundaries in cosine coordinates are

$$
X_l=\frac{c}{t},\qquad
X_v=\frac{-2(c-fa_0)}{t+\sqrt{t^2+4fm(c-fa_0)}}.
$$

Take $\arccos$ after clipping to $[-1,1]$, using zero light-cut angle for $t=0$. Denote the angles by $l,v$. The first root is exact. The second is the cancellation-resistant root of the tangent model's view-floor equation. The ordering is $0\le l\le v\le\pi$. The angular response vanishes up to $l$. After factoring out $F/(4\pi\alpha_x\alpha_y)$, the two remaining intervals share

$$
G(s)=\frac{(1+s^2)^2}{(1+s^2/\alpha_x^2)^2\,D_o(s)},\qquad
D_o=(k R_T+\beta c)^2-(\beta d s)^2.
$$

Multiply $G$ by the appropriate cubic in $X$,

$$
P_c=(c-tX)(a_0+mX^2),\quad l\le\theta\le v,
\qquad
P_f=\frac{(c-tX)[k(a_0+mX^2)+\beta(c+tX)]}{k+\beta f},
\quad v<\theta\le\pi .
$$

The first polynomial vanishes at $l$ when that cut is interior. At $v$, $c+tX=fR_T$, so both polynomials agree. **The approximation remains continuous even if the shared smooth factor is truncated.** Expanding a discontinuous indicator itself would lose this property at finite order.

### 4.1 A short smooth expansion

Set $x_g=1+s^2/\alpha_x^2=A_g+B_g\cos(2\theta)$, with $B_g=q^2/(2\alpha_x^2)$ and $A_g=1+B_g$. The denominator $D_o$ is quadratic in $x_g$. Equating coefficients gives

$$
G=\frac{E_2}{x_g^2}+\frac{E_1}{x_g}+\frac{H_0+H_1x_g}{D_o}.
$$

The first two terms contain the sharp highlight. Let $\Delta=\sqrt{A_g^2-B_g^2}$ and $\rho=-B_g/(A_g+\Delta)$. The coefficient of $\cos(2n\theta)$ in these terms is

$$
(2-\mathbf1_{n=0})\frac{\rho^n}{\Delta}
\left[E_1+E_2\left(\frac{A_g}{\Delta^2}+\frac n\Delta\right)\right].
$$

This follows by expanding the reciprocal and taking its negative derivative in $A_g$ at fixed $B_g$. Retain $0\le n\le10$. Expand the last smooth quotient through fourth degree in $Z=\cos(2\theta)$ by polynomial division about zero. For numerator $h_0'+h_1'Z$ and denominator $d_0+d_1Z+d_2Z^2$, its coefficients satisfy $d_0r_i=h_i'-d_1r_{i-1}-d_2r_{i-2}$, with absent terms zero. Multiplication by each cubic then uses $2T_iT_j=T_{i+j}+T_{|i-j|}$. The largest resulting mode is 23. Only the smooth factor has been expanded. Neither horizon uses a truncated step function.

### 4.2 Rectangular footprints

Let $S(\theta)$ denote the resulting piecewise cosine series including the specular scale. Its first and second primitives on each interval follow from $\sin(n\theta)/n$ and $-\cos(n\theta)/n^2$ with the usual linear and quadratic terms at $n=0$. Match constants at both cuts, then reflect and extend periodically, accounting for the mean. Write these continuous primitives as $A'=S$, $B'=A$. With $\Delta_a F(t)=F(t+a/2)-F(t-a/2)$,

$$
\widehat I(\phi,a,b)=
\begin{cases}
\Delta_a\Delta_b B(\phi)/(ab),&ab\ne0,\\
\Delta_a A(\phi)/a,&a\ne0,\ b=0,\\
S(\phi),&a=b=0.
\end{cases}
$$

Exchange axes for the remaining one-axis limit. Evaluation uses at most four primitive queries, irrespective of the number of periods covered. The two original lighting samples set the coefficients for the entire footprint. Small differences of primitives lose precision in floating point. The live demonstration uses the one-axis case and a minimum width of 0.10 rad.

### 4.3 A bound on drift for any footprint width

The repeated-phase experiment estimates a mean with $M=128$ equally spaced centers. Only Fourier indices divisible by $M$ survive this average. Any rectangular footprint multiplies a Fourier coefficient by two sinc factors of magnitude at most one. A common phase translation changes only its argument.

Write $J_1^\ast$ for the sum of absolute jumps of $S'$ over one period and $V_2$ for the total variation of the regular piecewise $S''$, including its jumps. Continuity and integration by parts on each smooth piece give, for $n\ne0$,

$$
|\widehat S_n|\le\frac{J_1^\ast+V_2/|n|}{2\pi n^2}.
$$

The first boundary terms cancel by continuity. The second give the jumps of $S'$. The remaining integral of $S''$ is bounded by $V_2/|n|$ by one more integration by parts. On each interval of length $L$, we upper-bound $\int|S'''|$ by $\sqrt{L\int(S''')^2}$. Products of sines reduce to cosine differences, so this last integral is elementary. The bound needs no additional lighting evaluations.

If $w_Y$ is the incident luminance and $\mu$ includes the fixed diffuse term, summing both signs of the alias series bounds the absolute deviation of every phase average by

$$
e=\frac{w_Y\pi}{6M^2}(J_1^\ast+V_2/M),\qquad
100\,\frac{\operatorname{range}Y}{\operatorname{mean}Y}
\le\frac{200e}{\mu-e}\quad(\mu>e).
$$

Across all twelve 75° tests the largest upper bound, rounded up, is **0.02147%**. It covers arbitrary widths and common translations at the twelve tested slope and roll pairs in real arithmetic. This bound is for drift of the filtered estimator. We measure its bias separately to guard against a constant but inaccurate output.

## 5. Validation

### 5.1 Opposed light and view

The [protocol](PROTOCOL.md) fixes a 2 mm wavelength, 1,024 pixels across the field, 101 logarithmic widths from 0.2 mm to 20 m, and 128 material phases. For field width $W$ in millimeters, put $d_p=2\pi W/2048$, $(a,b)=d_p(\cos\psi,\sin\psi)$ and $\phi_i=2\pi(i+1/2)/128+0.33d_p$. The four peak slopes are 0.094948, 0.157333, 0.246320 and 0.338637. Rolls are 0°, 45° and 80°. The incident RGB energy is $(3.35,2.95,2.64)$. We include the dark-skin diffuse term, use luminance weights $(0.2126,0.7152,0.0722)$, and compute $100(\max Y-\min Y)/\bar Y$ per sweep before taking the maximum. Re-evaluating the old filter reproduced all 1,212 archived mean luminances within $10^{-11}$.

| Opposed angle | Worst drift | Largest bias against 65,536 phases | Peak-normalized pointwise error |
|---|---:|---:|---:|
| ±70° | <0.000001% | 0.00252% | 0.00396% |
| ±75° | **0.00231%** | **0.00552%** | 0.00822% |
| ±80° | 0.00149% | 0.00977% | 0.01520% |

The strongest 75° crossing occurs at $q=0.338637$, $\psi=0^\circ$. The two cuts are 0.65793 and 2.47850 rad. Using the unclipped central expression over the whole period biases mean luminance by +0.7011%. Applying the cuts reduces the maximum bias to 0.00552%. The order-96 control and the present rule both use the original view floor. Only the latter uses the fixed smooth expansion and analytic interval boundaries.

For an independent pixel check we integrated the trapezoidal phase density directly, splitting it at its corners and the true cosine thresholds. Across 2,052 partial pixels at 75°, 24-point Gauss integration per smooth segment gave a maximum absolute difference of $2.98\times10^{-5}$ in unit-light specular response. The 65,536-phase check in the table measures the pointwise limit as well as the full-period mean.

### 5.2 Natural illumination and area emitters

We replace the earlier eight-lobe proxy with six analytic angular radiance fields. World $+Y$ is up and $+Z$ points to the viewer. Directions integrate solid angle before applying a receiver cosine. A single scalar exposure per field sets integrated incident luminance to four for every estimator. The [generator](environments.py) specifies all RGB ratios, dimensions, positions and quadrature orders. The radiometric parameters are authored.

| Environment | Physical parameters before exposure | Directions |
|---|---|---:|
| Clear sky and sun | 52° elevation, 95 klx direct normal, 16 klx diffuse horizontal | 96 |
| Golden hour | 6° elevation, 16 klx direct normal, 4.7 klx diffuse horizontal | 96 |
| Overcast | 10.5 klx diffuse horizontal, radiance proportional to $1+2\sin(\text{elevation})$ | 108 |
| Three softboxes | Key, fill and rim at 7,200, 1,900 and 5,700 cd/m² | 89 |
| Warm window and cool fill | 1.70 × 1.95 m window at 2,700 cd/m², fill at 430 cd/m² | 94 |
| Rim-lit arena | Two strips at 35,000 and 17,000 cd/m², 340 cd/m² overhead panel | 77 |

Each solar cap has angular radius 0.2666° and constant luminance $E_{\rm direct}/(\pi\sin^2 r_{\rm sun})$. A $1+(L\cdot S)^2$ sky term and an exponential horizon term are independently cosine-normalized. The lower hemisphere uses 18% Lambertian ground reflectance. Indoor fields add constant room radiance to rectangular emitters integrated with the solid-angle Jacobian $d\,dA/\|p\|^3$ at perpendicular distance $d$. Each method sees exactly the same finite light directions, with no additional half-vector broadening.

| Material | Diffuse linear RGB | GGX widths |
|---|---|---|
| Dark skin | 0.081, 0.038, 0.024 | 0.25, 0.25 |
| Fair skin | 0.53, 0.29, 0.20 | 0.2304, 0.2304 |
| Woven silk | 0.065, 0.26, 0.31 | 0.15, 0.32, alternating warp and weft |
| Pebbled leather | 0.154, 0.052, 0.022 | 0.32, 0.19 |

The main HDR experiment covers complete periods. For each material and environment we sweep 81 tilts from −0.66 to +0.66 rad about the key half-vector at all four slopes and three rolls. This gives 23,328 RGB predictions and 2,177,280 direction–profile configurations. The reference rotates the frame directly at 256 uniform projected midpoints per configuration, for 557,383,680 evaluations. It uses none of the estimator's pole or interpolation code. This finite numerical reference is exact for the specified discrete sum. We check convergence separately.

The Gaussian baseline integrates $\mathcal N(0,q^2/2)$ by 32-point Gauss–Hermite quadrature. The local LEAN adaptation adds twice the slope variance to $\alpha_x^2$. The Toksvig adaptation adds $2(1-\ell)/\ell$ to each squared width, using the mean normal length $\ell$ from the same reference slopes. All methods include the same macro diffuse contribution, which cancels in linear RGB errors. We first sum light contributions, then pool squared errors across channels and configurations and take one square root.

| Method | Pooled linear RGB RMSE | Reduction using rational Hermite |
|---|---:|---:|
| Matched Gaussian | $3.34046\times10^{-3}$ | 99.9981% |
| LEAN adaptation | $5.72440\times10^{-3}$ | 99.9989% |
| Toksvig adaptation | $1.08112\times10^{-2}$ | 99.9994% |
| Rational Hermite | $6.38988\times10^{-8}$ | — |

Every one of the 24 cells exceeded 98% reduction against each baseline. The smallest reduction was 99.9700% for dark skin under the overcast sky relative to the matched Gaussian. Figure 1 reports every Gaussian comparison. The [numerical supplement](metrics_lane_20.json) contains all three comparisons per cell and unrounded errors.

**Reference sensitivity.** On the largest slope, all rolls and every eighth tilt, we quadrupled angular samples to 2,240 and compared 256 with 1,024 projected samples. The phase refinement changed RGB by $3.19\times10^{-8}$ RMSE. Against the denser reference, the rational rule had $1.29\times10^{-8}$ RMSE and reduced matched Gaussian error by 99.9997%. The angular refinement itself changed the direct 256-point reference by $4.00\times10^{-3}$ RMSE. Thus the very small conditional errors quantify the microprofile integral at shared directions. Absolute accuracy for continuous environment lighting remains subject to that angular error. More angular samples matter most under the broad sky.


## 6. Implementation and performance evidence

The [Loft schedule](buckling_egsr_demo_v2.loft) and [WGSL source](buckling_egsr_demo_v2.wgsl) animate a press and release every 240 submitted frames. Three panels show dark skin, silk and leather under a moving key. They evaluate the smooth full-period GGX pole residual with cubic visibility interpolation, guarded near clamps. The fourth panel isolates the 75° crossing, sweeping phase horizontally and footprint width vertically as peak slope varies from 0.09495 to 0.33864. It replaces the previous 16-evaluation Gaussian diagnostic.

One 256-thread workgroup prepares the opposed panel. One thread builds two vectors of 24 cosine coefficients from the two signed lighting samples. After a barrier, threads integrate those coefficients at 257 knots on $[0,\pi]$. Each knot stores a primitive and its derivative. The zero endpoint needs its own derivative when the light cap is empty. Cubic interpolation and periodic extension give the two endpoint queries per pixel. The knots cache integrals of the interpolant and add no lighting samples. Reuse across the panel depends on its shared material, lighting and peak slope. A general scene with a different light frame at every pixel cannot assume this sharing.

The CPU float32 simulation of the cached one-axis path gave a maximum drift of **0.02283%** across the four zero-roll sweeps. For widths at least 0.10 rad, the largest absolute deviation from the float64 primitive was $2.92\times10^{-6}$. These figures exclude GPU arithmetic and framebuffer conversion. The [WGSL check](wgsl_check.json) forbids unresolved holes. [Offline validation](loft_check.json) reports two deterministic passes, 200 bytes of workgroup memory and one compute-stage and two render-stage storage buffers. The pose table contains 260 four-float rows and the slope table contains 256 floats. The six-field CPU root solver is outside the live demo.

| Apple M4 Metal evidence | Original demo | Revised demo |
|---|---:|---:|
| GPU frames | 60 | 0 |
| Minimum | 0.935292 ms | Unmeasured |
| Median | 3.837875 ms | Unmeasured |
| 95th percentile | 8.885371 ms | Unmeasured |
| Below 1 ms | 3 of 60 | Unmeasured |

The [archived 1024 profile](../../astra_ultra_wave3/lane_12_buckling_egsr_paper/renders/profile_buckling_egsr_1024.json) identifies Apple M4 (Metal), half precision and contention. At serial 78 the two timestamped passes took 0.012334 and 0.922958 ms. Their sum is the minimum above. Percentiles use linear interpolation on the 60 GPU frame durations, excluding the instrument's separate control timings. This establishes an observed sub-millisecond frame for the original shader. Sustained throughput and revised GPU timing remain open.

## 7. Limitations and conclusion

The arclength constraint describes one locally sinusoidal band. Its storage fraction is prescribed. The method omits transport between folds, parallax, self-shadowing, subsurface scattering and multiscale mechanical coupling. The view floor preserves comparability with the original response even when the perturbed view is backfacing. A true visible-area calculation could give different results. The modeled radiance fields exercise finite angular sources and broad backgrounds. They cannot establish accuracy on captured HDR panoramas or measured material BRDFs.

For the specified model, factoring the common normalization before clamping gives a continuous piecewise visibility response with two signed lighting samples. Its opposed specialization resolves the original horizon failure at fixed work per footprint. Its full-period form improves on each of three slope-statistic baselines in all 24 measured cells. The most important remaining numerical uncertainty under these lighting rigs is angular sampling.

### Reproducibility

The [report](REPORT.md) describes the executable entry points, numerical archives and inherited inputs. The [grazing evaluator](grazing_hermite_fix.py) reproduces the old sweep, measures new curves and bounds phase aliasing. The [environment evaluator](natural_hdr_eval.py) computes the complete-period reference and all baselines. The [proof figure](proof_plate.py) reads the archived measurements directly.
