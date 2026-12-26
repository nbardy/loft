# Cook 03 · Anisotropic Kac–Rice and the separable tail

**Verdict.** The [Paper 1](CODEX_01_REVIEW_AND_ENGINEERING_DISTILLATION.md#paper-1--anisotropic-kacrice-glint-statistics) first moment holds, including both sharp endpoints. The [session ledger, item 3](../01_ACADEMIC_WINS_LEDGER.md) attributes the inverse-cube claim to Math-1. Its coefficient $4/3$ is correct for **isotropic, unit-Palm-mean intensity**. For the requested $Y=1/|D|$ the isotropic coefficient is $3/H_4$. In the separable example no constant rescaling removes the logarithm.

## Reduction to one shape parameter

Assume a real stationary Gaussian field with finite fourth spectral moments, nonsingular slope covariance and sufficient path regularity for first-order Kac–Rice at the target slope $s$. Write $m_{ij}=\int k_x^i k_y^j\,dS(k)$ in angular frequencies and $(a,b,c,d,e)=(m_{40},m_{31},m_{22},m_{13},m_{04})$. Evenness of the spectrum kills every third moment. Thus the gradient and Hessian are independent by joint Gaussianity. For $v=(h_{xx},h_{xy},h_{yy})^T$,

$$
\Sigma_H=\begin{pmatrix}a&b&c\\b&c&d\\c&d&e\end{pmatrix},\qquad
Q=\begin{pmatrix}0&0&1/2\\0&-1&0\\1/2&0&0\end{pmatrix},\qquad
D=v^T Qv.
$$

The repeated $c$ gives $\operatorname{tr}(\Sigma_H Q)=c/2-c+c/2=0$. Let $A=\Sigma_H^{1/2}Q\Sigma_H^{1/2}$. Then

$$
H_4=2\operatorname{tr}A^2=ae-4bd+3c^2=E D^2,\qquad
\Delta_4=4\det A=\det\Sigma_H=ace+2bcd-ad^2-b^2e-c^3.
$$

Here $H_4>0$ because nonsingular slope covariance requires two nonparallel spectral directions. Their rank-one curvature matrices span a subspace containing an invertible sum. Diagonalizing $A$ gives $D\overset{d}=\sum_j\lambda_j Z_j^2$ for independent standard normals. The Gaussian integrals and the trace-free cubic give

$$
\phi_D(t)=\prod_j(1-2it\lambda_j)^{-1/2}
=\det(I-2it\Sigma_H Q)^{-1/2}
=(1+H_4t^2+2i\Delta_4t^3)^{-1/2}.
$$

Use the branch continuous from 1. The polynomial has positive real part. The real symmetric $A$ has characteristic polynomial $x^3-H_4x/4-\Delta_4/4$, so its discriminant $(H_4^3-27\Delta_4^2)/16$ is nonnegative. Thus $\eta=27\Delta_4^2/H_4^3\in[0,1]$. Zero means singular Hessian covariance, attained by two spectral lines through the origin. One means a repeated eigenvalue, attained by isotropy and its invertible linear stretches. Indeed a spatial linear map $B$ multiplies $D$ by $(\det B)^2$, preserving $\eta$.

Integrating $|x|=(2/\pi)\int_0^\infty(1-\cos tx)t^{-2}dt$ and substituting $u=t\sqrt{H_4}$ yields the expected count per unit area

$$
\rho(s)=p_{\nabla h}(s)\,E|D|=p_{\nabla h}(s)\sqrt{H_4}\,c(\eta),\qquad
c(\eta)=\frac2\pi\int_0^\infty\frac{1-\Re z^{-1/2}}{u^2}\,du,
\quad z=1+u^2+2i\sqrt{\eta/27}\,u^3.
$$

For $0<\eta<1$ put $\theta=\arg z\in(0,\pi/2)$ for $u>0$. Then

$$
c'(\eta)=\frac{1}{\pi\sqrt{27\eta}}\int_0^\infty
\frac{u\sin(3\theta/2)}{|z|^{3/2}}\,du>0.
$$

On compact interior parameter intervals a constant times $u/(1+u^2)^{3/2}$ dominates the derivative. For continuity through both endpoints the original integrand is uniformly bounded at zero and $O(u^{-2})$ at infinity. The two laws below therefore give the sharp bounds $2/\pi\le c\le 2/3$.

## Which tail does a glint see?

At a typical slope hit the determinant law is tilted by $|D|/M$, where $M=E|D|$. Folding both signs and changing variables gives

$$
R(y):=y^3 f_Y(y)=\frac{f_D(1/y)+f_D(-1/y)}{M},\qquad E_{\rm Palm}Y=1/M.
$$

**Separable.** For $h=X(x)+Y_0(y)$ take independent stationary Gaussian processes with unit second-derivative variances. Then $D=UV$ for independent standard normals, $H_4=1$, $\Delta_4=0$, and $M=(E|U|)^2=2/\pi$. General derivative standard deviations multiply $D$ and $M$ by their product $\sqrt{H_4}$. For unit variances, substituting $x=\sqrt{|d|}e^t$ gives

$$
f_D(d)=\frac1\pi\int_0^\infty e^{-(x^2+d^2/x^2)/2}\frac{dx}{x}
=\frac1\pi\int_{-\infty}^{\infty} e^{-|d|\cosh(2t)}dt
=\frac{K_0(|d|)}{\pi}.
$$

By the [Bessel integral](https://dlmf.nist.gov/10.32.E9) and [small-argument series](https://dlmf.nist.gov/10.31.E2), the density diverges as $(\log(2/|d|)-\gamma)/\pi$. Hence

$$
f_Y(y)=\frac{K_0(1/y)}{y^3}
=\frac{\log(2y)-\gamma+O(y^{-2}\log y)}{y^3},\qquad
\int_0^\infty f_Y(y)dy=\int_0^\infty x K_0(x)dx
=\int_0^\infty\operatorname{sech}^2 t\,dt=1.
$$

**Isotropic.** Let $q=m_{22}>0$, so $(a,b,c,d,e)=q(3,0,1,0,3)$, $H_4=12q^2$, $\Delta_4=8q^3$ and $\eta=1$. The half-trace, half-difference and mixed derivative are independent with variances $2q,q,q$. Thus $D=q(2Z^2-V)$ for independent $Z\sim N(0,1)$ and $V\sim\chi^2_2$. Since $ED=0$, conditioning on $Z$ gives $M=2E[(-D)_+]=4qE[e^{-Z^2}]=4q/\sqrt3=(2/3)\sqrt{H_4}$. Integrating the exponential density of $V$ over $2Z^2\ge d/q$ gives

$$
f_D(d)=\frac{e^{d/(2q)}}{2q\sqrt3}
\operatorname{erfc}\!\left(\sqrt{\frac{3\max(d,0)}{4q}}\right),\qquad
R(\infty)=\frac{2f_D(0)}M=\frac1{4q^2}=\frac3{H_4}.
$$

In particular $f_D(0)=1$ when $H_4=1$. For unit-mean $W=MY$, $w^3 f_W(w)=M^2R(w/M)$ tends to $4/3$ in the isotropic case. In the unit-variance separable case it grows as $(4/\pi^2)[\log(\pi w)-\gamma]$. A fitted power exponent close to $-3$ cannot distinguish these laws.

## Numerical verification

[Script](../scripts/cook_03_kac_rice_check.py) · [All tables, parameters, errors and seeds](../scripts/cook_03_results.json). Run from the session's `scripts/` directory.

```sh
OPENBLAS_NUM_THREADS=1 OMP_NUM_THREADS=1 VECLIB_MAXIMUM_THREADS=1 \
  ~/.local/bin/agent-build --light --cpu-cores 1 \
  uv run --with numpy --with scipy python cook_03_kac_rice_check.py
```

- Each random spectrum is a positive mixture of three Gaussian pairs $[N(\mu,C)+N(-\mu,C)]/2$ with random weights, centers, rotations and positive principal variances. The JSON records each component as $[\text{mass}, C, \mu]$. Moments are analytic. Only the separable and near-separable designs use line measures. The latter adds a small isotropic spectrum.
- The determinant and independent eigenvalue product are compared with the cubic at nine values of $t\sqrt{H_4}$. Separately, two million Gaussian Hessians per spectrum give $|h_{xx}h_{yy}-h_{xy}^2|/\sqrt{H_4}$ directly.
- Adaptive double-precision quadrature uses $(1-z^{-1/2})/u^2=(1+2i\sqrt{\eta/27}\,u)/(\sqrt z(1+\sqrt z))$ to avoid cancellation. A five-point centered difference checks the integrated derivative. The endpoint values come from the same quadrature.
- Five million draws per law estimate $R(y)$ pointwise. For the product law, importance sample $t\sim N(0,(1+\log(y)/4)^2)$ in the product-density integral and divide by its proposal density. For isotropy, draw $Z$ and integrate out $V$ at both signs of $1/y$. Both estimators include the Palm tilt and reciprocal Jacobian analytically, use the exact $M$, and reuse draws across $y$. Errors are pointwise. The pass threshold is five estimated standard errors against the exact finite-$y$ law.

### Run results · PASS

All 31 spectra (24 random) had exactly zero computed trace. Maximum relative determinant error was $3.93\times10^{-13}$ or less and maximum absolute characteristic-function error was below $2.44\times10^{-14}$. Across 105 quadrature nodes both endpoint errors were $1.11\times10^{-16}$. At the 103 interior nodes both derivative estimates exceeded 0.01851 and agreed within $5.17\times10^{-10}$. Both Palm mass integrals returned 1.000000000000000.

| Spectrum | $\eta$ | $c$ quadrature | Direct MC | Signed error in SE |
|---|---:|---:|---:|---:|
| Separable | 0 | 0.636620 | 0.637181 | 1.03 |
| Near-separable | 0.00002684 | 0.636625 | 0.637860 | 2.25 |
| Bimodal | 0.605551 | 0.658503 | 0.658613 | 0.21 |
| Strongly anisotropic | 0.607873 | 0.658558 | 0.658370 | −0.35 |
| Same, rotated 0.61 rad | 0.607873 | 0.658558 | 0.659228 | 1.26 |
| Stretched isotropic | 1 | 0.666667 | 0.666177 | −0.93 |
| Isotropic | 1 | 0.666667 | 0.666352 | −0.60 |

With $H_4=1$, each further decade adds approximately $\log 10$ to the separable ratio while the isotropic ratio approaches 3.

| $y$ | Separable $R$ MC | $\log(2y)-\gamma$ | Isotropic $R$ MC | Isotropic $R$ exact |
|---:|---:|---:|---:|---:|
| 10 | 2.42751 | 2.41852 | 2.10098 | 2.10156 |
| 100 | 4.72220 | 4.72110 | 2.72426 | 2.72525 |
| 1,000 | 7.02511 | 7.02369 | 2.91326 | 2.91366 |
| 10,000 | 9.32783 | 9.32627 | 2.97225 | 2.97272 |
| 100,000 | 11.63014 | 11.62886 | 2.99086 | 2.99137 |
| 1,000,000 | 13.93214 | 13.93144 | 2.99678 | 2.99727 |

The largest absolute errors were 3.112 SE across 31 direct estimates and 1.395 SE or less across 16 tail estimates. At $10^6$ the respective tail SEs were 0.00270 and 0.00078. The isotropic finite-$y$ correction is of order $y^{-1/2}$ from the positive branch of the density, so the relevant comparison there is 2.99727. This experiment concerns single-point statistics only.
