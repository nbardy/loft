# Exact-arclength buckling and two-node filtering of anisotropic GGX

## Abstract

A sinusoidal fold has more projected area near its extreme slopes than a Gaussian of the same variance predicts. That difference matters most when the light selects a narrow range of slopes. We fit piecewise integrable rest phases to a curved mesh, convert stored length to peak slope, and integrate the effect of a pixel footprint on a GGX highlight. A two-node rule captures the first three moments. We recover the missing high-frequency response analytically by pairing the double poles of anisotropic GGX with a cubic interpolant of the masking factor. The interpolant reuses values and derivatives at the same two nodes. Across 1,728 synthetic angular profiles, linear RGB RMSE was $1.58\times10^{-5}$ against 256 projected samples, compared with $4.62\times10^{-3}$ for matched Gaussian integration. Opposed grazing illumination reveals a failure when a normal crosses a clamping threshold. We quantify that failure and evaluate a more expensive spectral control separately.

![Geometry, material matrix, zoom and precision](buckling_egsr_proof.webp)

**Figure 1.** The left maps display per-face relative vector error. Their labels use the original weighted norm over the entire mesh, including the back of the head. The table compares like exposures within each cell. The zoom plot takes the maximum running range across 48 sweeps, normalized by each sweep's full mean. Its lower plotting limit is 0.001%. The bottom-right panel separates arithmetic, reference resolution and estimator errors.

## 1. Scope and relation to prior work

We study the projected response of one band of sinusoidal relief. Its phase is affine within a triangle and its amplitude is locally constant. Microfacets use the GGX distribution of [Walter et al.](https://www.graphics.cornell.edu/~bjw/microfacetbsdf.pdf) and a separable Schlick-style visibility approximation. The question is how well a compact filter reproduces this particular response under minification.

[Knöppel et al.](https://www.cs.cmu.edu/~kmcrane/Projects/StripePatterns/) introduce branch points in a global stripe parameterization. Our seam-based alternative retains a real scalar per connected chart and prices the added cut length. [LEAN mapping](https://userpages.cs.umbc.edu/olano/papers/lean/) filters moments in a common tangent frame. [Toksvig](https://www.tandfonline.com/doi/abs/10.1080/2151237X.2005.10129203) uses mean normal shortening. The comparison implements local GGX adaptations of both statistics following [Loft's edge filter](../../../stdlib/materials/edge_optics.wgsl). The original shading models differ from these adaptations.

[Lane C](../../astra_frontier_sprint/lane_c_wrinkle_optics/skin_wrinkle_hemo.wgsl) supplies the scalar phase objective, the elliptic inverse, the first three footprint moments, and the linear visibility correction through harmonic 12. Our additions are the seam-cost optimization, anisotropic double-pole derivation, derivative-based visibility interpolation, and the closed full-period sum. The horizon experiment is a separate follow-up. These are contributions relative to the local baseline. A literature priority claim would require a broader review.

## 2. Fitting an integrable field on a curved mesh

Let $G_f$ be the three-column matrix of physical barycentric gradients on triangle $f$. The anatomical heuristic supplies an unoriented tangent axis. Orient corner representatives consistently before averaging, rotate by a right angle in the face plane, normalize and propagate signs along a maximum-agreement forest. Denote the resulting target by $d_f$ with length $k_0=\pi$ rad/mm. The wavelength is 2 mm. The legacy forest starts with 26 components.

Freeze Lane C's weights $w_f$ before adding any cut. They combine triangle area, coherence and a factor of 0.08 on originally weak faces. For chart $c$, solve

$$
E_c = \min_{\phi_c}\sum_{f\in c}w_f
  \frac{\|G_f\phi_{c,f}-d_f\|^2}{k_0^2},
\qquad
D = 100\sqrt{\frac{\sum_c E_c}{\sum_f w_f}}.
$$

Corners at the same vertex within one chart share a degree of freedom. Pin one vertex per chart. The normal equations give $G^\top W(G\phi-d)=0$. Thus the fitted component is an exact discrete gradient and the residual is orthogonal to such gradients in the weighted inner product. This is the exact-form projection of a Hodge decomposition. The residual can include both rotational and topology-dependent components.

Recursively split centroids on the median of their longest principal axis, then identify connected components across permitted dual edges. For each node $c$ in this hierarchy let $\ell_c$ be the length of edges newly separated by the split. The best supported pruning at seam price $\lambda$ obeys

$$J_c=\min\left(E_c,\ \lambda\ell_c+\sum_{b\in\operatorname{children}(c)}J_b\right).$$

A node containing a forbidden internal adjacency must split. Each newly cut edge is charged once. An induction on tree height proves optimality within this hierarchy for fixed price. The selected price of 0.86273 mm is the largest found by bisection that keeps the weighted RMS at or below the 13.5% design budget. The cut family is discrete. This procedure provides no unrestricted minimum-seam guarantee.

Gauge synchronization subsequently minimizes a phase mismatch using 256 normalized updates. An edge with end differences $\Delta_0,\Delta_1$ has complex mean $\exp(i(\Delta_0+\Delta_1)/2)\operatorname{sinc}((\Delta_1-\Delta_0)/2)$. Reversed directions use $\pi-\phi$ to preserve the sine height. Constant shifts leave all gradients unchanged. Residual offset mismatch survives. An optional smooth window over barycentric subtriangles brings amplitude to zero on cuts. Its mean attenuation is 5.03%. Neither the window nor the new cut labels enter $w_f$.

On 24,820 GNM skin triangles, $D$ fell from 63.1182% to 13.4014%. The weighted axial RMS angle fell from 26.76° to 5.89°. The fit uses 470 connected charts and cuts 9.55% of interior edge length. The two orbital regions remain above 17%. These are errors against an authored field on one head. The mesh test and optical tests are independent.

## 3. Stored length and rigid invariance

For a material chart with embedding $x$ and phase covector $g$, set $G=(Dx)^\top Dx$ and $k=\sqrt{g^\top G^{-1}g}$. The graph in a local projected coordinate $u$ is $h(u)=(q/k)\sin(ku+\phi)$. At amplitude $a=q/k$, the arclength per unit projected length is

$$
L(a)=\Lambda(ak)=\frac{1}{2\pi}\int_0^{2\pi}\sqrt{1+q^2\cos^2 t}\,dt
      =\frac{2}{\pi}E(-q^2)=1+\epsilon .
$$

$E$ uses the parameter convention. The derivative is strictly positive for $q>0$, so nonnegative stored excess has a unique nonnegative slope. Tabulate the inverse at $\epsilon_j=(j/255)^2/4$ and linearly interpolate in $2\sqrt{\epsilon}$. This removes the leading square-root singularity. The 256 float32 entries cover $0\le\epsilon\le0.25$. The continuous law is exact and lookup is approximate.

The response $\epsilon=\eta\max(k_\text{live}/k_\text{rest}-1.01,0)$ has a 1% deadband. A rigid transform replaces $Dx$ by $R Dx$, leaving $G$ unchanged. The measured maximum unthresholded float32 ratio error is $4.41\times10^{-4}$. All 794,240 trials give zero slope after the deadband. The face fixture uses $\eta=0.08$ and the animated patches use 0.13. Both are prescribed storage fractions. A mechanics calculation would be needed to infer them from a material.

## 4. Two nodes on an affine pixel

Let $s=q\cos(\phi+aU+bV)$ for independent uniform $U,V$ on $[-1/2,1/2]$. Here $a,b$ are phase differences across the pixel. On a full period the density is $1/(\pi\sqrt{q^2-s^2})$. With $\operatorname{sinc}(x)=\sin(x)/x$ write

$$
c_n = \cos(n\phi)\operatorname{sinc}(na/2)\operatorname{sinc}(nb/2),\quad
m_1=qc_1,\quad m_2=q^2(1+c_2)/2,\quad m_3=q^3(3c_1+c_3)/4 .
$$

Let $v=m_2-m_1^2$. For positive variance, the two eigenvalues of

$$
\begin{pmatrix}
m_1 & \sqrt v\\
\sqrt v & (m_3-2m_1m_2+m_1^3)/v
\end{pmatrix}
$$

are the nodes $s_i$, with weights $w_i$ given by squared first eigenvector components. The first coordinate of its $j$th power against itself equals $m_j$ through degree three. Hence the residual $\mathcal R=\mathbb E-Q_2$ annihilates cubics. For $v\le10^{-7}$ the implementation collapses to the mean, blending to the exact rule by $2\times10^{-6}$. Cubic exactness applies to the unblended rule.

## 5. A rational control for anisotropic GGX

In the across, along, normal frame $(T,B,N)$ write the unit half-vector as $(x,y,z)$. The perturbed normal and tangent are $(N-sT)/\sqrt{1+s^2}$ and $(T+sN)/\sqrt{1+s^2}$. For effective GGX widths $\alpha_x,\alpha_y$ and a positive perturbed half-vector cosine,

$$
D(s)=\frac{(1+s^2)^2}{\pi\alpha_x\alpha_y(As^2+2Bs+C)^2},
$$
$$
A=x^2+z^2/\alpha_x^2+y^2/\alpha_y^2,\quad
B=xz(\alpha_x^{-2}-1),\quad
C=z^2+x^2/\alpha_x^2+y^2/\alpha_y^2 .
$$

Use $p=-B/A+it$, $t=\sqrt{C/A-(B/A)^2}$. Then the reflected specular response is $K\,g(s)M(s)$ where $K=F/(4\pi\alpha_x\alpha_y A^2)$ and $g(s)=(1+s^2)^2/|s-p|^4$. The Schlick factor $F$ depends on the fixed half-vector. With $c_v=\max(N_s\cdot V,0.001)$, $c_l=\max(N_s\cdot L,0)$ and $b_j=k_s+(1-k_s)c_j$, the mask used here is $M=c_l/(b_l b_v)$. The unbroadened widths set $k_s=(1+(\alpha_{x,0}\alpha_{y,0})^{1/4})^2/8$.

At each existing node compute the mask and its slope derivative. Before clamping, $c'_j=-(j_T+s j_N)/(1+s^2)^{3/2}$. A clamped branch has zero derivative. For $d=s_1-s_0$, $m=(M_1-M_0)/d$ and $r=s-s_0$, the cubic Hermite interpolant is

$$H=M_0+mr+r(r-d)\left[\frac{m-M'_0}{d}+r\frac{M'_1+M'_0-2m}{d^2}\right].$$

Both values and derivatives are exact at the two nodes. Close nodes use a smooth transition from the secant over gaps 0.015–0.045. Potential visibility clamp crossings use the secant. The correction retains Lane C's gain taper on $z$, $z-q|x|$, $q$ and $d$. These guards matter at silhouettes and in the resolved limit.

Let $J(s)=(1+s^2)^2H(s)$. The rational function $gH$ has a polynomial quotient of degree at most three plus conjugate double poles. The upper coefficients are $D_2=-J(p)/(4t^2)$ and $D_1=-J'(p)/(4t^2)+iD_2/t$. The polynomial cancels exactly under $\mathcal R$. Choose $\delta=\sqrt{p^2-q^2}$ with positive imaginary part and $\rho=q/(p+\delta)$. Factoring the cosine generating function gives

$$
(s-p)^{-1}=-\delta^{-1}\left(1+2\sum_{n\ge1}\rho^n T_n(s/q)\right).
$$

Set $e_n=c_n-\sum_i w_i T_n(s_i/q)$ and $P=\sum_{n\ge4} e_n\rho^n$. Differentiate the preceding identity using $\rho'=-\rho/\delta$. The required two residuals are

$$
S_1=-2P/\delta,\qquad
S_2=2(\rho P'+pP/\delta)/\delta^2,\qquad
\widehat I=Q_2[K g M]+2K\,\Re(D_1 S_1+D_2 S_2).
$$

Here $P'$ differentiates with respect to $\rho$. Under full-period coverage the nodes are $\pm q/\sqrt2$ with equal weights. Only $e_{4j}=(-1)^{j+1}$ remains. Therefore **$P=\rho^4/(1+\rho^4)$ and $\rho P'=4\rho^4/(1+\rho^4)^2$**. This sums the entire rational residual for the chosen mask interpolant. The live shader uses this specialization with a secant mask. Partial pixels in the primary CPU experiment use harmonics 4–24 with Hermite interpolation.

### Smooth-branch error bound

Assume an unblended rule, unit correction gain and a positive half-vector cosine throughout. Put $r=|\rho|<1$, $m=N+1$ for cutoff $N$, $U=2r^m/(1-r)$ and $V=U[m+r/(1-r)]$. Since $|e_n|\le2$, the omitted terms in $P$ and $\rho P'$ have magnitudes bounded by $U,V$. A scalar per-light absolute error bound is

$$
K\|g\|_\infty\|M-H\|_\infty+
4K\left(
\frac{|D_1|U}{|\delta|}+
\frac{|D_2| (V+|p/\delta|U)}{|\delta|^2}
\right).
$$

The first term uses $Q_2[g(M-H)]=0$. On a smooth branch, the Hermite remainder is bounded by $\|M^{(4)}\|_\infty\max_{[-q,q]}[(s-s_0)(s-s_1)]^2/24$. This derivative estimate cannot cross a clamp. For a full cycle and $N$ a multiple of four, use $m=N+4$, $U=r^m/(1-r^4)$ and $V=U[m+4r^4/(1-r^4)]$.

At the highlight center $t=\sqrt{\alpha_{x,0}^2+\sigma_H^2}$ and $r=q/(t+\sqrt{t^2+q^2})$. Source broadening thus accelerates convergence in this configuration. [The bound test](ablation.py) checks 45 combinations of slope, width and source spread on the normalized constant-mask term at three truncations. The worst errors were 0.0295 at order 12, 0.0103 at order 24 and $5.56\times10^{-16}$ with the full sum. This is a bound on the modeled control. It excludes visibility discontinuities, guard transitions, quantization and physical transport omitted by the model.

## 6. Experimental results

The [pre-run predictions](PROTOCOL.md) and [reproduction report](REPORT.md) specify the rigs, baselines, metrics and failure cases. The same two nodes serve every corrected variant. A factorial comparison separates the contribution of higher harmonics from the visibility interpolant.

| Mask interpolant | Through 12 | Through 24 |
|---|---:|---:|
| Secant | 0.00011394 | 0.00010092 |
| Cubic Hermite with guards | 0.00005463 | **0.00001576** |

The last entry has 99.66% lower pooled RMSE than the matched Gaussian. Increasing the Gaussian quadrature from 32 to 256 points changed its pooled error by −0.0051%. On the four centered zoom rigs the original method reached 0.695% drift and the extended method reached 0.0171%. Their common two-sample budget omits the different arithmetic costs.

![Six optical profile comparisons at fixed registration](profile_plate.webp)

**Figure 2.** A single pixel stays centered on a crest while field width varies by five decades. Normal tilt runs horizontally. The bare silk estimate splits the highlight into two bright bands at large widths. The reference integrates projected lengths of 4,096 displaced chords per wavelength. Doubling this count changes RGB by $6.63\times10^{-8}$ RMSE. These sections hold the response frame fixed and omit parallax, interactions between folds and self-shadowing.

### A failure at grazing incidence

At opposed 75° and peak slope 0.339, a normal can cross the light horizon since $q>\tan(15^\circ)$. The primary estimator reached 5.73% drift. For a diagnostic, [grazing_control.py](grazing_control.py) expands each clamped cosine in Chebyshev coefficients. For a positive interval $\theta\in[0,\theta_0]$ the indicator coefficients are $\theta_0/\pi$ and $2\sin(n\theta_0)/(n\pi)$. Multiply by the smooth unclamped excess above the floor, add the floor, and form the product and reciprocal series by truncated coefficient convolution. Reciprocal updates use $u\gets u(2-Pu)$. Add the analytic pixel expectation of this control to the two-node residual of the physical response minus the control.

The order-96 study reduced drift to 0.0188% at 75° and 0.0834% at 80°. It uses expensive coefficient products and assumes a positive half-vector and front-facing macro frame. It is a post hoc CPU diagnostic. The clamped model itself can assign response to backfacing slopes. Correct visible-area weighting on explicit 3D geometry remains an open validation problem.

