# Certified Single-Pass Ordered Volumetric Dual-Scattering for Real-Time Heterogeneous Fiber Aggregates

*Anonymous submission for review · Rendering*

## Abstract

Changing which of two fiber beds faces a light changes reflected radiance even when the total optical depth, tangent and pigments are fixed. We stream root events in certified depth order, retain an angular solution for short columns and accumulate longer sequences with a passive two-port recurrence. A projective representation collapses repeated homogeneous chunks, including two distinct sources. We bound the error of returning only the front source, both over an opaque receiver and when the final composite depends on correlated subray masks. The certificate applies to truncating a specified discrete recurrence. It does not bound the reduction from three-dimensional fibers to that recurrence.

For silver over dark fibers versus the reverse order, 2,097,152 paired random walks per order gave a linear luminance difference of **+0.0390601** with marginal 95% interval **[0.0389543, 0.0391659]**. The half-stored response was +0.0389825. Averaging the optical kernel gave zero. On 11,056 occupied columns, blocking reduced 144,395 scalar updates to 67,809 calls with at most $3.34\times10^{-16}$ absolute change in RGB. A pre-storage tolerance of $10^{-4}$ failed after half storage in a separate stress test. A monotone enclosure of an explicit binary32 computation recovered the tolerance after storage. Short Metal traces support further investigation of real-time use. Matched exclusive timing remains open.

**CCS concepts** · Computing methodologies → Rendering, reflectance modeling, graphics processors.  
**Keywords** · hair, radiative transfer, multiple scattering, ordered transparency, error bounds

![The top row shows two estimates of the same reversal, finite-precision error versus block length and decreasing upper bounds for truncation. The bottom row accompanies the radiosity study.](p05_papers_5_6_figures.webp)

*Figure 1. Panels A–C.* A shows marginal sampling intervals on the same pairs. The two diamonds are the stored response and the earlier B01 reference. B takes maxima over channels, components and prefixes, separately for transport and source state. C takes the largest RGB bound per column, then the median over columns at each prefix. The dashed line is $10^{-4}$. Each individual stop uses its own three bounds. Panels D–F belong to [the companion study](PAPER_6_MOVING_BLOCKED_RADIOSITY.md).

## 1. Introduction

A weakly absorbing tuft above a dark tuft can scatter light back to the camera many times before absorption. Reverse the tufts and the light entering the same scattering region first has to survive the dark one. For two symmetric scalar slabs with reflectances $r_i$ and transmissions $t_i$, summation of internal returns gives

$$
A_{12}-A_{21}
 = r_1-r_2+\frac{t_1^2r_2-t_2^2r_1}{1-r_1r_2},
\qquad T_{12}=T_{21}=\frac{t_1t_2}{1-r_1r_2}.
$$

Thus a transmission check alone can miss an ordering defect. A second difficulty arises at a silhouette. The product of mean transparencies need not equal the mean of their products. A third concerns precision. A small positive error can straddle a rounding boundary.

We address these failures with one visit per packet, an exact block update for the scalar model and a sufficient test for omitting a suffix. We evaluate three separate questions. Does a finite angular solve recover the signed intervention? Does the implementation preserve the discrete ordered response? What can be certified about the final stored color? Only the first question uses the paired slab experiment.

## 2. Related work and attribution

[Marschner et al. (2003)](https://graphics.ucsd.edu/~henrik/papers/hair/) resolve distinct paths through a fiber. The [PBRT hair model](https://pbr-book.org/4ed/Reflection_Models/Scattering_from_Hair) describes practical integration of absorbed internal paths. [Moon and Marschner (2006)](https://www.cs.cornell.edu/~srm/publications/SG06-hair.html) trace and cache light in an aggregate. [Zinke et al. (2008)](https://www.cemyuksel.com/research/dualscattering/dualscattering.pdf) separate forward and backward transport for efficiency. [Hu et al. (2026)](https://njucg.github.io/efficient-fur-hair-ms-vol-approx-webpage/) also study a volumetric approximation for fur and hair. We make no priority claim for volumetric modeling or this decomposition.

[Redheffer (1962)](https://doi.org/10.1002/sapm19624111) supplies the scattering composition law. The matrix exponential, doubling, Cayley–Hamilton identity and conditional Monte Carlo estimator are standard tools. Within the study series, [B01](../../epoch_1/B01_volumetric_fiber_scattering/TRANSPORT.md) supplies the reciprocal angular measure and table, [B02](../../epoch_1/B02_live_groom_dual_scatter/REPORT.md) the scalar lighting closure and [B03](../B03_ordered_groom/REPORT.md) the depth stream and interior criterion. The [design memorandum](../../consults/H03_MID_EPOCH2_CONSULT.md) proposes the block and exterior formulas. We derive their hypotheses and limiting cases, test the separation of errors and extend the stop to an explicitly rounded output graph.

## 3. Discrete experiment and streaming representation

### 3.1. Measures and ports

All radiometric operations are linear and componentwise before $Y=(0.2126,0.7152,0.0722)\cdot RGB$. Each $4$ mm stratum of parallel cylinders has a specified normal optical depth $d$. The tangent lies in the face plane. Let $s=\sin\theta$, $c=\sqrt{1-s^2}$, and let azimuth $\phi=0$ face the camera. The projected collision cross section is proportional to $c$ and the normal speed is $c|\cos\phi|$. A flight moving a normal optical distance $x$ therefore survives with probability $\exp(-x/|\cos\phi|)$. We use midpoint cells in $s$ and equally spaced azimuths starting at zero. An azimuth count $4m+2$ avoids grazing singularities.

For reproducibility the material tuple is (eumelanin, pheomelanin, longitudinal roughness, azimuthal roughness, tilt in degrees). Silver is $(.002,.001,.30,.32,2.5)$ at depth 2, dark is $(.92,.055,.34,.36,2.5)$ at depth 1. For signed impact $v\in[-1,1]$ uniform, half-difference $u=(\theta_i-\theta_j)/2$ and index $\eta=1.55$, use

$$
\sigma=6.4 e(.419,.697,1.37)+3.2p(.187,.400,1.05),\quad
\gamma_t=\arcsin\frac{v\cos u}{\sqrt{\eta^2-\sin^2 u}},\quad
X=\exp\left(-\sigma\frac{2\cos\gamma_t}{\sqrt{1-\sin^2u/\eta^2}}\right).
$$

With unpolarized Fresnel reflectance $a$ at incident cosine $\cos u\sqrt{1-v^2}$, the four weights are $a$, $w=(1-a)^2X$, $waX$, and $w(aX)^2/(1-aX)$. Their sum is $a+w/(1-aX)\le1$ because $(1-a)X\le1-aX$ for $0\le X\le1$. At $a=X=1$ take the limiting surface event. Internal reflections within one cylinder still count as one volume collision.

For completeness, set $\beta_M,\beta_N$ to the two roughnesses, convert tilt $\alpha$ to radians, and let $v_0=(.726\beta_M+.812\beta_M^2+3.7\beta_M^{20})^2$. In order R, TT, TRT, residual, choose $v_q/v_0=(1,1/4,4,4)$ and tilt offsets $(-2,1,4,0)\alpha$. With $a_i$ the input elevation plus its offset, the longitudinal factor is

$$
M_q(i,j)=\frac{I_0(|\cos a_i|\cos\theta_j/v_q)
\exp[-(1+\sin a_i\sin\theta_j)/v_q]}
{v_q(1-\exp(-2/v_q))}.
$$

For $q=0,1,2$ let $\delta$ be the angular difference from $2q\gamma_t-2\arcsin v+q\pi$ wrapped to $[-\pi,\pi)$. Set $s_N=.626657069(.265\beta_N+1.194\beta_N^2+5.372\beta_N^{22})$ and $z=\exp(-|\delta|/s_N)$. Normalize $z/(1+z)^2$ by its sum over azimuth samples **at each impact**. The residual lobe uses a uniform azimuth. Writing $A_q$ for the four chord weights above and $N_q$ for those normalized masses, use
$J_{ij}=\Delta s\sqrt{c_i c_j}\sum_q\sqrt{M_q(i,j)M_q(j,i)}\,\mathbb E_v[A_qN_q]$
with direction indices including azimuth. The average is Gauss–Legendre integration with weights divided by two. Under exchange the half-difference changes sign and replacing $v$ by $-v$ negates the lobe center modulo $2\pi$. The attenuation is unchanged, hence the joint measure is reciprocal. See the [kernel specification](../../epoch_1/B01_volumetric_fiber_scattering/TRANSPORT.md#collision-kernel) and [independent constructor](../../epoch_1/B01_volumetric_fiber_scattering/independent_oracle.py).

For the clear aggregate $J^0$, set $\ell_i=\min(1,c_i/\sum_j J^0_{ij})$, $L_{ij}=\min(\ell_i,\ell_j)$ and $m_i=c_i-\sum_jL_{ij}J^0_{ij}$. Since $L_{ij}\le\ell_i$, $m_i\ge0$. Solve $d_i\sum_jJ^0_{ij}d_j=m_i$ on positive residual support, zero elsewhere. For positive diagonal entries the objective
$\frac12\sum_{ij}J^0_{ij}\exp(x_i+x_j)-m^Tx$
has positive definite Hessian there, since its quadratic form contains the strictly positive diagonal terms $2J^0_{ii}e^{2x_i}y_i^2$ whenever $y_i\ne0$. It dominates the sum of the coercive functions $\frac12 J^0_{ii}e^{2x_i}-m_ix_i$. Thus it attains a unique minimum and $d_i=e^{x_i}$ solves the equations. This construction uses only clear weights. Each pigmented path decreases or preserves its weight. Consequently

$$
0\le P_{ij}=(L_{ij}+d_id_j)J_{ij}/c_i,\qquad
\sum_j P_{ij}\le (c_i-m_i+m_i)/c_i=1 .
$$

The missing probability is absorption. The normal-view solve folds paired azimuths, retaining signed elevation. With propagation labels reversed on a crossing, let $A=\Lambda(P_{\rm along}-I)$, $C=\Lambda P_{\rm back}$, $\Lambda_{ii}=1/|\cos\phi_i|$. Multiplication of a row of forward and backward flux by
$\mathcal E=\exp(d\left[\begin{smallmatrix}A&-C\\C&-A\end{smallmatrix}\right])$
advances it across a homogeneous interval. This follows by allocating $\Lambda_{ii}\,\mathrm dx$ of row $i$ to a collision to first order and reversing the derivative on the backward stream. Set the incoming far flux to zero. Solving the second block gives $R=-\mathcal E_{12}\mathcal E_{22}^{-1}$. For incidence from the other side with zero near input the same block gives $U=\mathcal E_{22}^{-1}$, also the forward transmission by mirror symmetry. Use thin layers and double by adding. For the panel $\exp((\omega\cdot\ell-1)/.105)$ with front normal $\ell$, remove the no-event atom $\exp(-\sum d)$ before radiance evaluation.

### 3.2. One packet traversal

A packet bounds the depth of every possible hit of one root in a pixel. Union the masks of its contributing knots, retain the largest optical depth and nearest hit and break depth ties by root ID. Sort packets by lower bound. Maintain a frontier of accepted, unemitted roots. Emit the least key only when its depth is **strictly smaller** than the next unread bound, or on exhaustion. Every unread actual depth is at least this bound. No unread event can precede the emitted event, and equality waits for secondary keys. Induction proves agreement with full sorting, including an arbitrary number of ties.

If the sweep coordinate is the next unread bound, every waiting event has started and its actual depth, hence its upper bound, is at least this coordinate after draining. At insertion count the arriving interval and all ties before closing intervals. Maximum closed-interval overlap $w$ thus suffices for the frontier, with one register and $w-1$ spill entries. Insertion in a sorted slice costs up to $w$ moves. For $m$ packets, $s$ span tests and $c$ scalar chunks the replay work is $O(mw+s+c)$ excluding subray work. At fixed 128 samples per pixel, explicit partial mask reduction is linear in the number of masks. Single pass refers to reading the directory once. Binding, lighting and coverage can occupy distinct dispatches.

Merge adjacent equal optical codes only. One run or a supported ordered pair with each depth at most four uses the angular table and the first span's frame. An unsupported sequence transfers both pending runs once into scalar adding. A long run reuses its own first prelit frame. Divide it into four-unit chunks and a final remainder. Protected surface fibers disable truncation. These choices fix the reference for the following theorems.

## 4. Composition and passivity

Use row transport. A stack $a$ has front reflection $A$, rear reflection $Q$ and transmissions $T,\bar T$ from the respective sides. For a new homogeneous slab $b$ write $R,U$ for its symmetric face operators. A stack is passive when all entries are nonnegative and both output row totals are at most one. A lossless stack has equality. The terms “front” and “back” below refer to the two source accumulators in the replay, even when incident illumination is directional.

**Theorem 1 (passivity and energy conservation).** Finite ordered composition of passive ports preserves passivity. If every layer is lossless, illumination of both faces by one gives one in every incident channel. For the scalar recurrence the two inequalities are $A+T\le1$ and $Q+T\le1$. In particular $0\le Q\le1$. For absorbing layers the furnace statement is an upper bound.

**Proof for angular ports.** Write $\mathbf1$ for the compatible column of ones. Each encounter partitions unit mass into absorption and outgoing events. For a finite nongrazing grid and finite depth, from any collision there is an escape probability conditional on scattering of at least $\epsilon=\exp(-d\max_i\Lambda_{ii})>0$. The probability of at least $n$ further collisions is at most $(1-\epsilon)^n$, tending to zero. Therefore accounting for exits and absorption exhausts incident mass. Every incident port has strictly positive ballistic transmission, so $\|R\|_\infty<1$ and $\|Q\|_\infty\le1$. As $\|RQ\|_\infty\le\|R\|_\infty\|Q\|_\infty<1$, the inverse $S=(I-RQ)^{-1}=\sum_{j\ge0}(RQ)^j$ exists and is nonnegative. A ray reaching the interface can make $j$ round trips, then transmit through $b$ or reflect at $b$ and transmit back through $a$. Thus

$$
A'=A+TSR\bar T,\qquad T'=TSU .
$$

The vector inside the gather obeys

$$
R\bar T\mathbf1+U\mathbf1
\le R(\mathbf1-Q\mathbf1)+U\mathbf1
=(R+U)\mathbf1-RQ\mathbf1
\le(I-RQ)\mathbf1 .
$$

Multiplication by $TS\ge0$ gives $(A'+T')\mathbf1\le A\mathbf1+T\mathbf1\le\mathbf1$. In reverse use $\bar S=(I-QR)^{-1}\ge0$ and get $Q'=R+U\bar S Q U$, $\bar T'=U\bar S\bar T$. Indeed,

$$
QU\mathbf1+\bar T\mathbf1
\le Q(\mathbf1-R\mathbf1)+\bar T\mathbf1
\le(I-QR)\mathbf1 ,
\quad (Q'+\bar T')\mathbf1\le (R+U)\mathbf1\le\mathbf1 .
$$

All inequalities become equalities for lossless inputs. Further joins retain a positive no-return path through both slabs. This proves the induction and identifies each row deficit as absorbed mass. Abstract perfectly reflecting interfaces with singular feedback must be treated by their path limit. The replay below explicitly requires $R<1$. $\square$

### 4.1. Scalar lighting closure

For one band assume $0\le H=e^{-d}\le U$, $0\le R$, $R+U\le1$, $R<1$, and nonnegative directional sources $F,B$. In the scalar case $T=\bar T$ initially and after each join. Set $(A,Q,T,h,f,b)=(0,0,1,1,0,0)$ on entry. With $D=1-QR$, all right-hand sides use the old prefix.

$$
\begin{aligned}
 A'&=A+T^2R/D,& Q'&=R+U^2Q/D,& T'&=TU/D,\\
 h'&=hH,& f'&=f+T^2F/D,& b'&=(bU+h(B+HQF))/D .
\end{aligned}\tag{1}
$$

The first line is the scalar star product. The second defines the B02 lighting approximation. The factor $T^2$ transports into and back out of the prefix. The source $B$ is driven by incident ballistic weight $h$. The return $QF$ crosses the new layer ballistically with weight $H$. A geometric series in $QR$ gives the same interface denominator. Arbitrary angular sources need not reduce to (1). In particular the scalar ports lose the distribution of angles at the interface.

**Scalar proof and source normalization.** Since $Q\le1$,
$0<1-R\le D$, $0\le U\le1-R\le D$ and $0\le T'\le T$. Also $D\le1$, so $T'\ge TU\ge hH=h'$ whenever $T\ge h$. Nonnegativity follows term by term. For the front face, $TR+U\le(1-Q)R+1-R=1-QR=D$. Hence
$A'+T'=A+T(TR+U)/D\le A+T\le1$.
For the reverse face,
$QU+T\le Q(1-R)+1-Q=D$ and
$Q'+T'=R+U(QU+T)/D\le R+U\le1$.
In particular a newly composed slab satisfies the same constraints in either orientation, with each face's own reflectance.

For unit illumination set $F=R$, $B=U-H$, and background $L=1$. Then $f=A$ is invariant. If $b=T-h$, its updated numerator equals

$$
(T-h)U+h(U-H+HQR)=TU-hH(1-QR)=TU-hHD .
$$

Thus $b'=T'-h'$. The interior color is $f+b+h=A+T\le1$. For exterior mean transparency $\eta$ and $h<1$, the color is $(1-\eta)(A+T-h)/(1-h)+\eta\le1$, because $0\le A+T-h\le1-h$. An empty volume returns the background. Lossless layers force equality throughout the two row inequalities by induction. Directional HDR lamps do not satisfy the unit-source hypothesis.

## 5. Exact homogeneous blocks

**Theorem 2 (block composition).** Fix $R,U,H,F,B$ for all $k$ steps. In particular the light frame, lamp visibility and spectral band must remain fixed. Define

$$
M=\begin{pmatrix}U^2-R^2&R\\-R&1\end{pmatrix},\quad
z=\binom{Q}{1},\quad \binom{x_j}{y_j}=M^j z,\quad
W_k=\sum_{j=0}^{k-1}U^{k-1-j}(HM)^j .
$$

Let $\sigma_M=1+U^2-R^2$, $a_0=0$, $c_0=1$, $a_1=1$,
$a_{j+1}=\sigma_M a_j-U^2a_{j-1}$ for $j\ge1$, $c_{j+1}=-U^2a_j$. Then $M^k=a_k M+c_k I$ and

$$
Q_k=x_k/y_k,\quad T_k=TU^k/y_k,\quad h_k=hH^k,\quad
f_k=f+T^2F\,a_k/y_k,\qquad
b_k=\frac{U^k b+h\,(HF,\ B)\,W_k z}{y_k} .\tag{2}
$$

**Proof.** Direct expansion gives $\det M=U^2-R^2+R^2=U^2$. Cayley–Hamilton gives $M^2=\sigma_M M-U^2 I$. Multiplying $a_j M+c_j I$ by $M$ gives $(\sigma_M a_j+c_j)M-U^2a_j I$, proving the claimed reduction from $M^0=I$. Now $x_0=Q$, $y_0=1$ and, if $Q_j=x_j/y_j$,

$$
y_{j+1}=y_j-Rx_j=y_j(1-RQ_j)=y_jD_j,\qquad
x_{j+1}/y_{j+1}=\frac{R+(U^2-R^2)Q_j}{D_j}
=R+\frac{U^2Q_j}{D_j}.
$$

Theorem 1 gives $D_j\ge1-R>0$, hence $y_j\ge(1-R)^j>0$. Multiplication of the $T,h$ updates gives (2). Both $a_j$ and $y_j$ obey the same second-order recurrence. For $C_j=a_{j+1}y_j-a_jy_{j+1}$ we have $C_0=1$ and

$$
C_j=(\sigma_M a_j-U^2a_{j-1})y_j-a_j(\sigma_M y_j-U^2y_{j-1})
=U^2C_{j-1}=U^{2j}.
$$

Consequently
$T_j^2/D_j=T^2U^{2j}/(y_j y_{j+1})
=T^2(a_{j+1}/y_{j+1}-a_j/y_j)$.
Summing this identity times $F$ telescopes to $f_k-f$. Finally,

$$
b_{j+1}y_{j+1}
=U b_jy_j+h H^j(B y_j+HF x_j)
=U b_jy_j+h(HF,\ B)(HM)^j z .
$$

Iterating the inhomogeneous recurrence multiplies term $j$ by $U^{k-1-j}$ and the initial term by $U^k$. Division by $y_k$ proves (2). $\square$

**Closed form and cost.** The discriminant is $((1-U)^2-R^2)((1+U)^2-R^2)\ge0$ by passivity. Let $\lambda_\pm$ be the roots. For a scalar polynomial $p$, reduction modulo the characteristic polynomial yields $p(M)=\beta M+\gamma I$. Matching values at the two roots gives
$\beta=(p(\lambda_+)-p(\lambda_-))/(\lambda_+-\lambda_-)$ and $\gamma=p(\lambda_-)-\lambda_-\beta$. At a repeated root $\lambda$, divisibility by $(x-\lambda)^2$ gives $\beta=p'(\lambda)$ and $\gamma=p(\lambda)-\lambda\beta$. Use $p(x)=x^k$ for $M^k$ and $p(x)=(U^k-(Hx)^k)/(U-Hx)$ for $W_k$. The latter is a polynomial by cancellation. At $Hx=U$ its value is $kU^{k-1}$ and its derivative for $k\ge2$ is $Hk(k-1)U^{k-2}/2$, by differentiating the finite sum. For $k=1$ the derivative is zero. This avoids a singular matrix inverse.

In practice tabulate $W_j=s_jM+w_jI$ by
$(s_{j+1},w_{j+1})=U(s_j,w_j)+H^j(a_j,c_j)$ from $(0,0)$. Keep $(a,c,s,w,U^k,H^k)$ per count, material and channel. Ten materials, eight counts and three channels need 1,440 scalars or 5,760 bytes in binary32. One lookup and (2) cost $O(1)$ per block. The verifier generates the coefficients in a loop to check the table algebra. An arbitrarily long run uses $\lceil k/8\rceil$ capped blocks plus at most one remainder. We do not claim a constant bit cost for unbounded integer powers. Split at any source change. If a computed interval for $y_k$ touches zero, replay the scalar chunks. The smallest sampled denominator was $1.92\times10^{-9}$.

## 6. Stopping on the final observable

**Theorem 3 (interior and exterior truncation).** Work in one channel. Assume the hypotheses of (1), $L\ge0$, and a certified suffix envelope
$R_i\le r<1$, $\sum_iF_i\le S_f$, $\sum_iB_i\le S_b$. Include unread packets, queued hits, pending runs, unused block chunks and any arriving event. Let

$$
E_0=b+\frac{(T^2+h)S_f+hS_b}{1-r},\qquad
E=b+\frac{(2T^2+h)S_f+hS_b}{1-r}.
$$

Denote the completed state by subscript $*$. For the exterior let $\eta\in[0,g]$ be the completed mean subray transparency. Returning opaque $f$ has errors bounded by

$$
e_{\rm in}=E+hL,\qquad e_{\rm out}=\frac{E+hf}{1-h}+g|L-f|\quad(h<1).\tag{3}
$$

**Proof.** For each remaining index $i$, Theorem 1 and $0\le H_i\le1$ give
$D_i\ge1-r$, $U_i/D_i\le1$, $T_i\le T$, $h_i\le h$, $H_iQ_i\le1$. Therefore

$$
0\le f_{i+1}-f_i=T_i^2F_i/D_i\le T^2F_i/(1-r),\qquad
0\le b_{i+1}\le b_i+h(B_i+F_i)/(1-r).
$$

Summing the first and iterating the second gives
$0\le\delta=f_*-f+b_*\le T^2S_f/(1-r)+b+h(S_b+S_f)/(1-r)=E_0\le E$.
Hence $0\le f_*+b_*+h_*L-f=\delta+h_*L\le E+hL$.

For each subray multiply all its covered-root transparencies. Every full mask seen so far contributes the same factor to every ray and every other factor lies in $[0,1]$. Thus the product $g$ over these full masks bounds every final product and their average. The marginal $h$ has a different role. With $\eta$ held as the actual mean, the exact exterior discrepancy is

$$
C_*-f=(1-\eta)\frac{\delta+h_* f}{1-h_*}+\eta(L-f).
$$

Indeed, subtract $(1-\eta)f+\eta f$ from $(1-\eta)(f_*+b_*)/(1-h_*)+\eta L$. The first numerator is nonnegative, $1-\eta\le1$, $h_*\le h$ and $1-h_*\ge1-h>0$. Taking absolute values yields
$|C_*-f|\le(\delta+h_*f)/(1-h_*)+\eta|L-f|\le(E+hf)/(1-h)+g|L-f|$. $\square$

The replay requires $h<10^{-4}$ and, outside, $g<10^{-4}$. In every channel it also requires $1.001e+10^{-7}<10^{-4}$. For nonnegative $e$ this implies $e<(10^{-4}-10^{-7})/1.001<10^{-4}$. Only passive multiple-scattering columns without protected fibers qualify. Any unknown bound prevents exit. A conservative packet bound for $S_f,S_b$ multiplies an upper count by the appropriate absolute source maxima. For packet depths $d_i$, $\lceil\sum_i d_i/4\rceil\le\sum_i\lceil d_i/4\rceil$, since the right side is an integer at least $\sum_i d_i/4$. Include a partially consumed run separately. The count must track unemitted events, since a packet read into the frontier can still affect the result.

The 216 stored ports satisfy $R+U\le1$. Over 55 homogeneous records, seven tilt rows, 32 azimuths and the panel, the following maxima bound all convex stencils with visibility in $[0,1]$ and tints at most one. Linear interpolation in $\exp(-d)$ uses weights in $[0,1]$ and reproduces the ballistic atom in real arithmetic. The shader's direct-only path has its own recurrence and always finishes.

| Measured component maxima | Red | Green | Blue |
|---|---:|---:|---:|
| Reflection | .3603911 | .3412640 | .2998539 |
| Direct front | .307339 | .267170 | .199769 |
| Direct back | .602891 | .792176 | 1.088196 |
| Complete front | 1.656003 | 1.396657 | .973206 |
| Complete back | 1.198502 | 1.555100 | 2.073945 |
| $r$ used | .361 | .342 | .300 |
| Per-chunk $S_f$ allowance | 1.657 | 1.397 | .974 |
| Per-chunk $S_b$ allowance | 1.199 | 1.556 | 2.075 |

### 6.1. Two opacity failures

Four identical chunks with $R=.1$, $U=.9$, $H=e^{-4}$, $F=.1$, $B=L=0$ give $h_3=e^{-12}=0.0000061442$, $f_3=1/4$, $f_4=4/13$ by (1). The omitted light is $3/52=0.0576923$. The ballistic test alone misses multiply reflected light. For a second failure, let fourteen coincident masks cover the same half of the subrays with covered transmission $H$. Then $h=((1+H)/2)^{14}=0.000078693$ while $\eta=(1+H^{14})/2\ge1/2$ and $g=1$. With zero scattering and $L=1$ the opacity-only exterior stop misses at least half the background.

### 6.2. A rounded certificate

The factor two in $E$ allows extra room for positive additions. If $f$ is representable, nearest rounding of $f+x$, $x\ge0$, is at most distance $x$ from $f+x$ because $f$ itself is a candidate. Thus the increment is at most $2x$. This fact and the scalar guard alone do **not** enclose an arbitrary device evaluation. In particular, $1+2^{-11}\pm10^{-6}$ differ by $2\times10^{-6}$ but round to adjacent binary16 numbers separated by $2^{-10}$.

We therefore give a second, conservative verification algorithm. It compares a cut with the matching **unmerged** computation starting at the identical binary32 prefix. Inputs are decoded coefficients rounded once, including $H,L$ and the coverage summaries. All arithmetic in this paragraph is round-to-nearest binary32 after each operation, without fusion. Use the operation order in [`storage_audit`](verify_paper5_hair.py), clamp $Q'$ from above at one and $T'$ at $T$. Require nonnegative finite inputs within the stated represented envelopes, $\eta\le g\le1$ and no overflow. Since rounding is monotone, $0\le Q_i\le1$, $T_i\le T$, $h_i\le h$, and $D_i\ge d_0=\mathrm{fl}(1-r)>0$. Start $\bar f=f,\bar b=b$. For each of $n$ possible remaining chunks repeat

$$
\bar f\gets\bar f+T T\,s_f/d_0,\qquad
\bar b\gets(\bar b+h(s_b+s_f))/d_0,
$$

where $s_f,s_b$ are the per-chunk caps. All products, sums and positive divisions are monotone in their numerators. Substituting the caps, $U_i\le1$ and $H_iQ_i\le1$ into the exact same rounded graph proves by induction $f\le f_*\le\bar f$, $0\le b_*\le\bar b$. The upper iterates cannot decrease because $d_0\le1$. The final graph lies between the following rounded endpoints.

| Composition | Lower | Upper |
|---|---|---|
| Interior | $f$ | $(\bar f+\bar b)+hL$ |
| Exterior | $(1-g)f$ | $(\bar f+\bar b)/(1-h)+gL$ |

For the exterior use $(1-\eta)((f_*+b_*)/(1-h_*))+\eta L$ with the displayed grouping. The quotient is at least $f$ because its denominator is at most one. Replacing $1-\eta$ by one for the upper bound and by $1-g$ for the lower bound proves the row. Compare $f$ with both endpoints and repeat after nearest binary16 conversion of all three values. A monotone conversion maps an interval inside the converted endpoints. To see the comparison margin explicitly, endpoint and center magnitudes are below 65,504. Their binary64 difference has rounding error below $2^{-36}$. For the nonnegative maximum distance $e$ the rounded product and sum in $1.001e+10^{-7}$ incur less than $4\cdot 2^{-36}$ additional absolute error, including rounding the constants, since each result is below $2^{17}$. Rounding $10^{-4}$ changes it by less than $2^{-66}$. The sum of these allowances is below $10^{-7}$, so the strict guarded comparison implies an exact distance below $10^{-4}$. This audit costs $O(n)$ per checkpoint, uses no suffix values and rejects uncertain cases. It certifies this graph only. In particular a device that rounds conditional hair color **before** coverage reduction needs a matching intermediate interval.

## 7. Experiments

### 7.1. Paired random flights

The [verifier](verify_paper5_hair.py) uses the independent B01 collision constructor at $19\times46$ directions with 48 Gauss–Legendre impacts. It marginalizes the four orders exactly before sampling direction. No solved port, exit histogram or production table enters the walk. The first collision is drawn from $z=-\log(1-u(1-e^{-3}))$ with initial throughput $1-e^{-3}$. Its density is $e^{-z}/(1-e^{-3})$ on $(0,3)$, so the product restores the unconditioned collision density. At a collision, choose the material by $z$ and order. Normalize the red row to obtain proposal $p_j$. Red dominates every band for these pigments, as checked over all entries. Multiply the incoming spectral weight $w_c$ by $P_{ij,c}/p_j$. A flight with unit exponential variate $X$ moves to $z-\cos(\phi_j)X$. On another collision reverse the ray label, including elevation. Continue surviving inside paths with probability $\min(1,\max_c w_c/10^{-3})$ after the update and divide survivors by that probability. A zero-weight path ends. There is no bounce cap.

We score two estimates. The terminal score weights the panel at escape, taking zero on roulette. The primary score accumulates the conditional expected escaping contribution at every visited collision. If $\ell_j$ is the panel and $d_j=z$ for $\cos\phi_j>0$ or $3-z$ otherwise, this contribution is

$$
w_c\sum_j P_{ij,c}\,\ell_j\,e^{-d_j/|\cos\phi_j|}.
$$

Indeed, the sampled score for immediate exit has expectation
$\sum_j p_j w_c(P_{ij,c}/p_j)\ell_j\Pr(X\ge d_j/|\cos\phi_j|)$,
which equals the expression above. Each terminal path escapes at a unique order. Linearity for finite partial sums and monotone convergence for nonnegative scores prove equality of the two expectations. The finite grid gives a uniform positive chance of escape and bounded weights, so the collision count has a geometric tail and both scores have finite second moments.

Use PCG64 seed 2026122705 in batches of 16,384 pairs. The two orders share the first depth and the direction, flight and roulette variates per original pair and collision index. Compaction preserves pairing after either walk exits. For $N=2^{21}$ independent pairs and per-pair difference $d_i=Y_i^{SD}-Y_i^{DS}$, use
$\bar d=N^{-1}\sum_i d_i$,
$\mathrm{SE}^2=(\sum_i d_i^2-N\bar d^2)/(N(N-1))$
and the marginal normal interval $\bar d\pm1.96\,\mathrm{SE}$. The [record](metrics_p05.json) contains both first and second sums. A common random stream across RGB and orders makes an independent-channel SE inappropriate.

| Score | Silver first | Dark first | Difference | SE | 95% interval |
|---|---:|---:|---:|---:|---:|
| Local escape | .04838153 | .00932141 | .03906012 | .00005398 | [.03895433, .03916592] |
| Terminal flight | .04830111 | .00935835 | .03894277 | .00010014 | [.03874649, .03913904] |

The orders consumed 10,238,089 and 7,649,261 collision events. Escapes plus roulette terminations were 1,867,140 + 230,012 and 1,802,044 + 295,108. The longest history had 53 events. The difference of the two estimators was .00011736 with paired SE .00009687. These estimates are correlated. The new local interval excludes the earlier rounded reference +.038673. The earlier [B01 interval](../../epoch_1/B01_volumetric_fiber_scattering/REPORT.md) [.038256, .039090] overlaps it. The stipulated tolerance measures relative proximity to that noisy older estimate.

For each local endpoint $x$ the anchor comparison is $|x/.038673-1|$. For a candidate $a$ the interval comparison is $|a/x-1|$. Against the anchor the two local endpoints differ by **0.7274% and 1.2746%**. Even the terminal endpoints are within 1.21%. The table uses the endpoint as denominator for candidate comparisons.

| Candidate | $\Delta Y$ | Error at lower endpoint | Error at upper endpoint |
|---|---:|---:|---:|
| Depth-averaged kernel | .00000000 | 100% | 100% |
| One event, packed | .00850631 | 78.16% | 78.28% |
| Angular production | .03898903 | .0891% | .4517% |
| Packed panel LUT | .03897837 | .0617% | .4789% |
| After RGB half store | .03898250 | .0723% | .4683% |

The null averages the **collision kernels** at fixed total depth. Both orders become $(2P_S+P_D)/3$ in a slab of depth 3. Full transport then returns .0212154314 in both arms, identically zero difference. Any summary invariant to permutation of this entire tail fails the same intervention. This does not assign a 100% error to all rays containing a mixed subregion.

### 7.2. Separating errors

The deterministic reference uses 128 thin subdivisions obtained by doubling, with the independent event constructor. The following signed differences are changes between adjacent rows on the reversal fixture. They measure sensitivity to the grid and arithmetic. The continuum error remains unknown.

| Operation | $\Delta Y$ | Increment |
|---|---:|---:|
| $19\times46$, 48 impacts | .0389876720 | reference |
| $15\times34$, 48 impacts | .0389872265 | $-4.455\times10^{-7}$ |
| Production solver, 40 impacts | .0389890271 | $+1.801\times10^{-6}$ |
| Transmission interpolation at knots | .0389890271 | 0 |
| Store split panel lobes downward in half | .0389783745 | $-1.0653\times10^{-5}$ |
| Round each final RGB to nearest half | .0389824997 | $+4.1252\times10^{-6}$ |

The first row differs from local MC by 1.34 SE. The impact step also changes the normalization implementation and thin-step solver. Truncation is absent on this path. Holding the angular solver fixed and moving to depths $(.78,1.35)$ gives an interpolation shift $(635.16,603.13,527.67)\times10^{-6}$ in front RGB, followed by a table storage shift $(-9.45,-4.47,-8.24)\times10^{-6}$. Even a zero interpolation error at the benchmark cannot certify another operating point.

### 7.3. Block and truncation stress

In 8,192 random RGB prefixes of length 32, half lossless, the largest furnace identity defect was $1.56\times10^{-15}$ or less. The maximum row or furnace sum was 1.0000000000000016. For counts one through eight the maximum absolute deviation in $(Q,T,h,f,b)$ was $3.553\times10^{-15}$ over 65,536 block comparisons, including $R=0,U=1$ and $R=0,U=H$. Tests use binary64 arithmetic. The real equality follows from Theorem 2.

A second experiment folds 4,096 sequences of 32 chunks drawn from the decoded B03 bank. Optical chord depths are uniform on $[.05,4]$, backgrounds on $[.05,8]$ per channel. Masks cover a randomly shifted contiguous half of 128 positions or all positions. Every eighth column forbids full masks. In the others each mask is full with probability .45. For a partial mask the effective $H$ is $(1+e^{-d})/2$. At every one of 131,072 prefixes per compositor the observed channel error was below (3) plus $2\times10^{-14}$ comparison tolerance. Stop counts include a qualifying final prefix. The skipped count debits only actual remaining chunks.

| Test | Stops | Skipped | Peak before storage | Peak after half |
|---|---:|---:|---:|---:|
| Interior, (3) in f64 | 4,077 | 69,045 | .0000958102 | **.0001220703** |
| Exterior, (3) in f64 | 3,577 | 62,221 | .0000038993 | .0000610352 |
| Interior, rounded enclosure | 4,071 | 47,390 | .0000957996 | .0000915527 |
| Exterior, rounded enclosure | 3,576 | 45,688 | .0000038994 | .0000038147 |

A guard that sees only continuous radiance failed after quantization. The additional storage test preserved the bound on both outputs at a cost in useful stops. It was evaluated separately from the real-arithmetic criterion and from B03's existing interior-only shader.

### 7.4. Six controls on identical guides

[Matched replay](matched_guides.py) draws 512 columns without replacement at time zero from each combination of four grooms, two receiver classes and three packet ranges. Exclude possible protected fibers before sampling. Geometry, first-span lighting, tint, decoded banks, opaque receiver and 128 exterior positions are shared. Of 12,288 sampled columns, 11,056 had hits, totaling 186,546 root events. Metrics pool occupied columns with equal weight. This stratified sample is not a whole-image average.

The mixed arm uses the same optical-depth-weighted mixture of root responses $(R,U,F,B)$ at each common chunk thickness. This is a different null from mixing angular kernels in §7.1. Direct keeps first collisions. The B02 routing control forces whole-column replay above 16 hits, retaining B03's assets and lights. Uncut follows B03 routing. Cut retains the full initial packet allowance for a conservative interior test. Merged uses up to eight complete chunks at a time without cuts. These two savings cannot be added. The comparator is uncut scalar/table transport, without a ground-truth groom radiance claim.

| Arm | Linear RGB RMSE | Maximum absolute component |
|---|---:|---:|
| Mixed | .0524468 | 1.04389 |
| Direct | .114892 | 1.26446 |
| B02 routing | $8.30\times10^{-18}$ | $3.33\times10^{-16}$ |
| Uncut B03 | 0 | 0 |
| Cut | $1.4321\times10^{-6}$ | $8.41354\times10^{-5}$ |
| Merged | $1.034\times10^{-17}$ | $3.33\times10^{-16}$ |

| Receiver and packets | Occupied | Uncut updates | Cut updates | Block or remainder calls |
|---|---:|---:|---:|---:|
| Interior 1–8 | 1,529 | 1,182 | 1,139 | 957 |
| Interior 9–32 | 2,021 | 17,918 | 9,533 | 9,842 |
| Interior 33+ | 2,048 | 45,642 | 11,750 | 21,710 |
| Exterior 1–8 | 1,381 | 1,821 | 1,821 | 531 |
| Exterior 9–32 | 2,029 | 10,878 | 10,878 | 4,475 |
| Exterior 33+ | 2,048 | 66,954 | 66,954 | 30,294 |
| **Total** | **11,056** | **144,395** | **102,075** | **67,809** |

Short lookups contribute zero scalar updates. B02 required 6,982 extra windows and forced three otherwise supported columns into replay. Across the separate [B03 full verification](../B03_ordered_groom/metrics_b03.json), the packet stream retained 573,172 source links, missed zero of 25,805,833 visibility checks and had zero holes in 437,616 dense samples. Moving exterior opacity MAE against 2,048 positions was .1243% pooled and .2383% worst at times 0, .41 and 1.09 seconds. Those are inherited coverage checks, independent of our color comparison.

## 8. Performance and limitations

[Archived B02 profiles](../../epoch_1/B02_live_groom_dual_scatter/metal/) and [B03 profiles](../B03_ordered_groom/metal/) are Apple M4 Metal, half precision, standalone 1024² grooms, 40 time-zero frames each. We validated all elapsed durations from maximum end minus minimum start. Median averages ranks 20 and 21. The empirical p95 is rank 38. The final column is the recorded contention flag.

| Groom | Revision | Minimum ms | Median ms | p95 ms | Contended |
|---|---|---:|---:|---:|---|
| Elba | B02 | 56.377 | 59.964 | 67.122 | yes |
| Elba | B03 | 6.896 | 7.133 | 7.909 | yes |
| Fair | B02 | 53.830 | 59.671 | 64.333 | no |
| Fair | B03 | 5.032 | 5.508 | 5.981 | no |
| Heroine | B03 | 11.717 | 11.938 | 12.784 | yes |
| Uruk | B03 | 10.058 | 10.318 | 10.810 | no |

The preliminary median ratios are **59.96 → 7.13 ms (8.41×)** and **59.67 → 5.51 ms (10.83×)**. They compare whole revisions. The guides and schedules changed. Neither pair isolates block composition or exterior stopping. A false contention flag alone cannot establish the exclusive protocol. **Exclusive matched ablation and the 3.80 ms target remain OPEN.** The protocol discards 30 warmups, measures 300 moving elapsed spans per uncontended block, and reports the median of three rank-285 values per arm. Charge binning, coverage, displaced work and finish. No new GPU measurements enter this paper.

## 9. Conclusion and reproducibility

Depth order is identifiable in front reflection. A depth average destroys that information. The block identity preserves the scalar model exactly, whereas early termination requires a bound on the chosen observable, including the coverage model and storage point. Limits remain in the assumed parallel beds, fixed panel, normal view, finite quadrature, first-frame lighting of a run, scalar long-stack reduction and fixed-camera guide sample. Neither the 1.5% intervention test nor a furnace proof guarantees predictive accuracy for arbitrary curved grooms.

The [reproduction instructions](REPORT.md#reproduction) describe the one-core commands and dependencies. [Numerical record](metrics_p05.json) keys `paper5`, `matched_guides`, `prior_b03` and `metal` separate new measurements from archived evidence. All trials retain fixed seeds. The proof extends to passive materials beyond those sampled. Empirical error statistics do not.
