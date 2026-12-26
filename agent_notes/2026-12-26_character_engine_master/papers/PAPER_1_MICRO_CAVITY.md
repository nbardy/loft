# Certified Recolorable Micro-Cavity Transport in 228 Bytes

*Anonymous submission for review*

## Abstract

A dark pigment inside a narrow fissure can have little effect on light that leaves through its rim. Averaging the pigment over wall area discards the sequence of surfaces that light visits. We represent that sequence by a reciprocal exchange graph and allow an artist to change nine substrate reflectances under a fixed glossy coating. Eliminating chains of specular events leaves a grounded, symmetric diffuse problem and a direct glossy return. A Galerkin projection then admits a positive-semidefinite error identity for the entire directional transfer matrix. One white-state factorization supplies an upper bound for every groupwise edit. We extend the bound to quantized records by measuring a signed shift between small solves. Six aperture directions and nine groups require 114 binary16 coefficients, or **228 bytes per cavity**. The certificate stays offline.

Across 48 triangulated cavities and 1,536 scalar edits, the mean maximum absolute error in conditional port power was 0.5212 percentage points (pp), with a worst case of 1.3361 pp. All computed bounds were below 2.5 pp. A well-mixed control had lower mean error in three of four families. The aggregate advantage of retaining connectivity came primarily from re-entrant fissures. A separate diffuse experiment tested variation within groups. The bound held on all 800 sampled fields, although nine arithmetic-mean edits missed the accuracy target. These results concern compression of discrete transport. They exclude angular and geometric discretization error, the appearance of the final portrait, and floating-point behavior on an arbitrary device.

**CCS concepts** · Computing methodologies → Reflectance modeling, rendering, graphics processors.  
**Keywords** · multiple scattering, radiosity, reduced basis, directional reflectance, material editing

![Four prior material patches, each divided between one and nine pigment groups. The largest visible change occurs in the green hide.](patches.webp)

*Figure 1. Editing the walls of a pore, a wrinkle, a fissure and a dimple.* Each patch has one continuous field of macro relief. Its left side uses an area-averaged pigment and its right side uses a nine-group solve. The label “certified” refers to the discrete port response. This archived four-patch demonstration supplies the timing experiment in §8. The curved portraits in §9 are a separate application. [Original scene](../../astra_ultra_wave3/lane_10_cavity_3d_gpu/micro_cavity_demo.loft)

## 1. Introduction

Consider a painter darkening the floor of a cut while leaving its rim bright. Which incident directions reach the floor? After a specular glint and a diffuse bounce, which exits can they still reach? A furnace test cannot answer these questions. A material can return every photon under white illumination and put the wrong amount of power in almost every outgoing direction.

A small example isolates the missing information. Take four identical diffuse wall states of area one. Each sends fraction $e\in(0,1)$ to its own port and $1-e$ to a single partner. States 1 and 2 share the first port, states 3 and 4 the second. Pairing within each port gives zero cross-port power. Pairing 1 with 3 and 2 with 4 leaves every individual port coupling and internal degree unchanged. For constant reflectance $r>0$, put $q=r(1-e)$. A ray exits on the opposite side after an odd number of internal flights. Its conditional cross-port return is

$$
re(q+q^3+\cdots)=\frac{re\,q}{1-q^2}.
$$

Any prediction based only on the common marginals incurs at least half this separation on one of the graphs. This is an identifiability argument on abstract graphs. Its magnitude does not predict the error of a particular physical cavity.

We ask a narrower question than general microgeometry rendering. Given a fixed tessellation, directional quadrature, coating and grouping, can we bound the error of a small, editable input–output map *before* solving the edited fine system? Our answer uses the same port basis to illuminate and observe the cavity. This symmetry turns the output error into a matrix of energy inner products. A white wall supplies the least coercive operator in the edit family and therefore a reusable inverse bound.

We make three contributions.

1. We eliminate fixed glossy segments while preserving nonnegative reciprocal exchange, including paths that never touch the editable substrate. This exposes a positive-definite wall problem even when the angular reflection kernel is indefinite.
2. We specialize a reduced-basis residual bound to simultaneous aperture inputs. We derive a reusable geometry-only comparison across coatings, a signed correction for packing and a separate perturbation bound for pigments that vary within a group.
3. We give a feasible binary16 representation, an RGB evaluator and controlled comparisons that reveal where the reduction helps. A fixed budget buys the strongest improvement on fissures. On shallow bowls the simpler models can be better.

## 2. Related work

**Statistical microsurfaces.** [Heitz et al. (2016)](https://doi.org/10.1145/2897824.2925943) model Smith microsurface scattering with a stochastic walk that tracks height and direction. [Zhang et al. (2026)](https://www.image.media.kyoto-u.ac.jp/en/publication/conf-intl/202607-siggraph_tp/) retain dependence between the heights of most successive bounces and integrate over heights successively. Their objective is efficient evaluation of a statistical Smith BRDF. Here the transition between two *specific* wall elements matters because their pigment labels can differ. We integrate flights on a fixed mesh. The direction-conditioned control in §6 intentionally forgets the receiving position. It implements neither published Smith algorithm. We draw no relative accuracy or speed conclusion about those algorithms.

**Energy compensation.** [Kulla and Conty (2017)](https://fpsunflower.github.io/ckulla/data/s2017_pbs_imageworks_slides_v2.pdf) use the directional energy missing after single scattering to form a reciprocal separable lobe. [Turquin (2019)](https://blog.selfshadow.com/publications/turquin/ms_comp_final.pdf) derives practical compensation by scaling a single-scattering response. A scale depending on only one endpoint generally breaks reciprocity. We compare to a graph analogue of the former. Directional albedo constrains the row sum of a transfer matrix. It leaves the case of two equal row sums with different off-diagonal transport unresolved.

**Editable microgeometry.** [Heidrich et al. (2000)](https://www.cs.ubc.ca/~heidrich/Projects/HFVisibility/) reuse precomputed visibility for scattering on microgeometry. [Sun et al. (2007)](https://www.microsoft.com/en-us/research/publication/interactive-relighting-dynamic-brdfs/) factor transport for interactive changes of illumination and material. [Wu et al. (2011)](https://doi.org/10.1145/2024156.2024179) separate visibility-weighted normal distributions and local materials in interactive bi-scale design. [Raymond et al. (2016)](https://doi.org/10.1145/2897824.2925945) tabulate multibounce responses of scratch profiles. These works establish precedents for geometry reuse, directional tabulation and editing. We retain a small linear system so multiple spatially distinct pigments can change together. The response is a rational function of the edit, and we bound its difference from the fixed discrete reference.

**Radiosity and model reduction.** [Zatz (1993)](https://www.graphics.cornell.edu/pubs/1993/Zat93.pdf#page=1) applies Galerkin methods to radiosity. [Lischinski et al. (1994)](https://cris.huji.ac.il/en/publications/bounds-and-error-estimates-for-radiosity/) bound local and aggregate errors propagated by interreflection. Offline residual inner products and online error estimates for affine coercive problems are standard in reduced-basis methods [Prud’homme et al. (2002)](https://doi.org/10.1051/m2an:2002035). We inherit Galerkin orthogonality and the residual norm argument. The useful specialization here is the physical choice of a common inverse, the simultaneous matrix bound on port power after glossy elimination, and the treatment of feasible half storage and unequal port weights.

## 3. From a faceted cavity to a reciprocal graph

### 3.1 Measures, flights and directions

Let a planar aperture of area one close a triangulated cavity. Use outward directions at each endpoint, reversing the propagation direction for incoming light. The projected measure is $d\mu=\cos\theta\,d\omega/\pi$. Six disjoint aperture bins have weights $w_i=\int_{\Omega_i}d\mu$, with $W=\operatorname{diag}(w)$. Denote all-ones vectors of the required size by $\mathbf1$. Write $S_{ij}$ for raw power transferred between bins under unit incident radiance in one bin, in these normalized units. For a symmetric $S$, the conditional fractions are $D=W^{-1}S$ and $w_iD_{ij}=w_jD_{ji}$. The piecewise-constant BRDF multiplied by $\pi$ is $W^{-1}SW^{-1}$. These three matrices have different units. We test positive-semidefinite order on **raw power**.

For diffuse surface elements the symmetric exchange is

$$
G^0_{ij}=\frac1\pi\int_{A_i}\int_{A_j}
V(x,y)\frac{(n_x\cdot d)_+(-n_y\cdot d)_+}{\|y-x\|^2}
\,dA_y\,dA_x,\qquad d=\frac{y-x}{\|y-x\|}.
\tag{1}
$$

Changing receiving area to solid angle leaves the projected area of visible emitting points. For each ordinate project the closed mesh onto a plane normal to that direction. Split at projected vertices and proper edge crossings. Inside each resulting vertical slab edge order is fixed. Each interval between adjacent projected edges has affine height. For a watertight non-self-intersecting mesh the ordered hits through its interior cannot swap depth without a surface crossing. Pair consecutive hits to integrate every interior chord, including disjoint chords through re-entrant geometry. A midpoint integrates affine strip height exactly. The spatial construction is exact per ordinate in exact arithmetic, apart from measure-zero ties. The directional integral remains a quadrature.

We use 24 midpoint azimuths and Gauss–Legendre rules with 4 and 8 nodes in the two intervals of $\cos\theta$ separated by $\sqrt{5/8}$. Each of the 288 ordinates contributes both senses of travel. On the projected aperture disk the radial boundary is $\sin^2\theta=3/8$ and the sector boundaries are $-45^\circ,45^\circ,180^\circ,315^\circ$. Thus

$$
w=(6,9,9,10,15,15)^T/64.
$$

The quadrature integrates these weights because its cuts coincide with the boundaries and cap projection is linear in $\cos\theta$. On each wall triangle use six local azimuth sectors and two equal projected-area bands. A channel direction is the normalized first moment of its weighted rays. For $n$ facets, let $J=J^T\geq0$ be internal flight power on $12n$ channels and $U\geq0$ the channel-to-port coupling. Inequalities without a curved symbol are entrywise. Reversal adds equal weights. With no aperture-to-aperture free flight,

$$
h=J\mathbf1+U\mathbf1,\qquad U^T\mathbf1=w.
$$

The discrete areas in $h$ come from the flight rule. We do not substitute exact geometric areas into a discretely balanced graph.

### 3.2 Splitting a fixed coating from an editable substrate

Let $R$ be block diagonal, symmetric and entrywise nonnegative. It maps incoming channel power to outgoing radiance. On one facet of quadrature area $h_f=\sum_{\ell\in f} h_\ell$, let $u_i,u_j$ be representative directions, $\mu_i=n_f\cdot u_i$, $v=\sqrt{(1+u_i\cdot u_j)/2}$ and $\nu=(\mu_i+\mu_j)/(2v)$. The implemented GGX lobe uses Schlick Fresnel and separable Smith masking,

$$
g(\mu)=[\mu+\sqrt{\alpha^2+(1-\alpha^2)\mu^2}]^{-1},
\qquad
R_{ij}=\frac{\alpha^2 [F_0+(1-F_0)(1-v)^5]g(\mu_i)g(\mu_j)}
{h_f[1+(\alpha^2-1)\nu^2]^2}.
\tag{2}
$$

Uniformly scale a whole block if necessary to enforce $\max_i(Rh)_i\le0.95$. A one-sided clamp would destroy symmetry. Define $e=\mathbf1-Rh$ and $E_{\ell f}=e_\ell$ for channels on facet $f$, zero elsewhere. The editable area is $a=E^Th$. For a facet reflectance vector $0<\rho\le1$, set

$$
K_\rho=R+E\operatorname{diag}(\rho/a)E^T.
\tag{3}
$$

The remaining-energy factor appears on both sides of the diffuse event. The law is reciprocal and $K_\rho h=Rh+E\rho\le\mathbf1$, with equality at white. This is a particular coated substrate model. The proof permits an indefinite $R$.

### 3.3 Eliminating glossy paths

**Proposition 1.** The following matrix is a nonnegative symmetric exchange graph with row sums $(a^T,w^T)^T$.

$$
V=(I-JR)^{-1}[JE,\ U],\qquad
\begin{bmatrix}G&B\\ B^T&T\end{bmatrix}
=\begin{bmatrix}E^TV\\ U^TRV+[U^TE,\ 0]\end{bmatrix}.
\tag{4}
$$

*Proof.* Since $\mathbf1^TJR\le h^TR=(Rh)^T$, the induced column norm is below one. The Neumann series converges entrywise to sums of nonnegative paths. The factors $(I-JR)^{-1}J=J(I-RJ)^{-1}$ and $R(I-JR)^{-1}=(I-RJ)^{-1}R$ are symmetric. The lower-left block is $U^T(I-RJ)^{-1}E$, the transpose of the upper-right. Finally $JE\mathbf1+U\mathbf1=h-JRh$ implies $V\mathbf1=h$. Multiplication by the two block rows gives $G\mathbf1+B\mathbf1=a$ and $B^T\mathbf1+T\mathbf1=w$. $\square$

The $T$ block includes every return that never visits the editable substrate. It can be nonzero even though the aperture is planar. For incident port radiances $b$ and diffuse amplitudes $x$, the incident channel powers $y$ satisfy $y=J(Ry+Ex)+Ub$. Hence $E^Ty=Gx+Bb$ and $x=\operatorname{diag}(\rho/a)(Gx+Bb)$. Substituting in $U^T(Ry+Ex)$ gives

$$
H_\rho=\operatorname{diag}(a/\rho)-G,\qquad
S_\rho=T+B^TH_\rho^{-1}B.
\tag{5}
$$

All divisions of vectors in this paper are componentwise.

**Proposition 2 (Helmholtz reciprocity and the white furnace).** Assume every connected component of the positive wall graph reaches a port. Then $H_\rho$ is symmetric positive definite, $S_\rho=S_\rho^T\ge0$ entrywise, $S_\rho\mathbf1\le w$ and $S_1\mathbf1=w$.

*Proof.* At white, for any real $z$,

$$
z^TH_1z=\sum_{i<j}G_{ij}(z_i-z_j)^2+
\sum_i(B\mathbf1)_i z_i^2.
\tag{6}
$$

A zero-energy vector must be constant on each component and zero at every exit. Absorption adds $\operatorname{diag}(a(1/\rho-1))\succeq0$. The inverse is nonnegative. Indeed a negative minimum in a solution with nonnegative right-hand side would have to propagate to all neighbors, contradicting the row at a grounded vertex. Symmetry now follows from (5). Since $H_1\mathbf1=B\mathbf1$ and $H_\rho\mathbf1\ge B\mathbf1$, the interior response to uniform illumination lies between zero and one. Apply the port balance from (4). $\square$

The argument applies to a doubly curved wall through its triangulated flights. It requires no height-field parameterization. A zero-reflectance state can be removed as an absorbing boundary by taking a limit. The evaluator uses strictly positive pigments.

## 4. Certified reduction and storage

### 4.1 A matrix bound for every groupwise edit

Let $P\in\{0,1\}^{n\times k}$ assign each facet to exactly one nonempty group. Set $A=P^Ta$, $Q=P^TGP$, $Z=P^TB$ and $\rho=Pr$. For $k=9$ and $p=6$ ports the reduced unknown $Y$ has only 54 entries per wavelength,

$$
H_c=P^TH_\rho P=\operatorname{diag}(A/r)-Q,\qquad
Y=H_c^{-1}Z,\qquad S_c=T+Z^TY.
\tag{7}
$$

Projection preserves row balance because $P\mathbf1=\mathbf1$. It preserves positive definiteness by full column rank and preserves nonnegative exchange by nonnegative aggregation. Proposition 2 applies to the reduced graph.

**Theorem 1 (white-state certificate).** For fixed $G,B,a,P$ satisfying Proposition 2, define

$$
\begin{aligned}
D_*&=[B,\ H_1P,\ \operatorname{diag}(a)P],\\
C&=\begin{bmatrix} I_p\\ -Y\\ -\operatorname{diag}(1/r-1)Y\end{bmatrix},
&\mathcal K&=D_*^TH_1^{-1}D_*.
\end{aligned}
$$

Then for every $0<r\le1$,

$$
\boxed{0\preceq S_\rho-S_c=F^TH_\rho^{-1}F
\preceq C^T\mathcal K C=:L},\qquad F=B-H_\rho PY.
\tag{8}
$$

*Proof.* Put $X=H_\rho^{-1}B$. The normal equations give $P^TF=0$. The fine output above $T$ is $X^TH_\rho X$ and the coarse output is $(PY)^TH_\rho(PY)$. The cross terms vanish since $(PY)^TH_\rho(X-PY)=Y^TP^TF=0$. Their difference is the energy Gram of $X-PY=H_\rho^{-1}F$. Next $H_\rho\succeq H_1\succ0$, so inverse order reverses. Finally the one-hot structure gives $\operatorname{diag}(a(1/\rho-1))P=\operatorname{diag}(a)P\operatorname{diag}(1/r-1)$. Thus $F=D_*C$ exactly. $\square$

For any port vector $b$ the error quadratic form lies in $[0,b^TLb]$. The matrix inequality does **not** give an entrywise lower bound off the diagonal. The $2\times2$ principal minors of the PSD error instead imply $|[S_\rho-S_c]_{ij}|\le\sqrt{L_{ii}L_{jj}}$. At white the error annihilates $\mathbf1$ yet may redistribute directional power.

### 4.2 What is geometry-only?

For diffuse walls the exchange and $\mathcal K$ are determined by geometry, the discretization and $P$. For glossy walls the same small Gram also depends on the **fixed coating** through (4). It is independent of every pigment edit. The dense $(p+2k)^2=24^2$ binary64 Gram costs 4,608 bytes in the authoring tool, in addition to the high-precision reduced data. The runtime evaluator needs neither the Gram nor the fine matrix.

A different comparison can reuse a genuinely geometry-only inverse when changing the coating. Collapse the bare flights into facet exchange $G^0$ and aperture coupling $B^0$. Let $H_0=\operatorname{diag}(G^0\mathbf1+B^0\mathbf1)-G^0$ be grounded and let $m=\min_\ell e_\ell>0$. In (4) the zero-intervening-specular terms alone contribute at least $m^2G^0_{ij}$ to every internal edge and $mB^0_{ib}$ to every exit. Other paths add nonnegative power. Comparing the squared differences and ground terms in (6), using $m\ge m^2$, proves

$$
H_1\succeq m^2H_0,\qquad
S_\rho-S_c\preceq m^{-2} C^T(D_*^TH_0^{-1}D_*)C.
\tag{9}
$$

The inverse in (9) is shared across coatings. Changing the lobe still changes $D_*$, $m$, the coarse problem and typically the partition. A single glossy payload cannot vary roughness or Fresnel freely.

### 4.3 Nonnegative self-exchange on the half lattice

Store each unordered pair once. Reconstruct self-exchange from the row budget. The byte accounting excludes material IDs, pigmentation, packing alignment outside the record, the cache and certification data.

| Field | Half indices, inclusive | Values | Bytes |
|---|---:|---:|---:|
| Strict upper triangle of $Q$ | 0–35 | 36 | 72 |
| $Z$ in row order | 36–89 | 54 | 108 |
| Group areas $A$ | 90–98 | 9 | 18 |
| Strict upper triangle of $T$ | 99–113 | 15 | 30 |
| **Total** | **0–113** | **114** | **228** |

Each record is 57 little-endian 32-bit words, low half first. Directly rounding several summands and their sum independently can create a negative reconstructed diagonal. Clamping that diagonal to zero would create energy. We enforce the inequalities before decoding. Write $\operatorname{RN}_{16}$, $\lfloor\cdot\rfloor_{16}$ and $\lceil\cdot\rceil_{16}$ for nearest, downward and upward rounding on the finite nonnegative binary16 lattice.

1. Round all stored fields to nearest. Reject a nonfinite or negative input or an overflow. Let $s_j=\sum_i\widehat Z_{ij}+\sum_{b\ne j}\widehat T_{jb}$. For each overdrawn port set $\delta=s_j-w_j$ and choose a largest coupling $\widehat Z_{ij}$. Reject if it is smaller than $\delta$. Replace it by $\lfloor\widehat Z_{ij}-\delta\rfloor_{16}$.
2. Recompute $d_i=\sum_{j\ne i}\widehat Q_{ij}+\sum_b\widehat Z_{ib}$. Set $\widehat A_i=\max(\operatorname{RN}_{16}(A_i),\lceil d_i\rceil_{16})$.
3. Decode $\widehat Q_{ii}=\widehat A_i-d_i$ and $\widehat T_{jj}=w_j-s_j$ using the **updated** sums. Reject nonpositive or nonfinite areas, erased port couplings and any ungrounded component. A Cholesky factorization at white tests the last condition.

**Proposition 3.** Every accepted record represents symmetric nonnegative exchange with exact decoded budgets in real arithmetic.

*Proof.* The first repair decreases exactly one column sum by at least its overdraft. It cannot increase a wall degree or alter another port. Its new coupling is nonnegative. The second repair selects the nearest feasible area for fixed rounded edges, up to a nearest-rounding tie. Both remainders are nonnegative by construction. Adding them to their degrees gives the prescribed budgets. All half values are multiples of $2^{-24}$, as are the six aperture weights. Even 15 maximum finite half values summed in these integer units require fewer than 53 bits, so binary64 can evaluate the small budget sums exactly. The projection is a feasible construction, without a global minimum-distortion guarantee. $\square$

For the earlier diffuse four-port representation $T=0$ and the decoded port weights are $\widehat Z^T\mathbf1$. Only the area repair is required. This distinction matters when a furnace test uses the original port weights (§7).

### 4.4 Quantization and arithmetic

Let $S_q$ be the high-precision solve on decoded coefficients and $D_q=S_q-S_c$. Both use reduced systems. If $\epsilon=\|D_q\|_2$, subtracting this signed perturbation gives

$$
-\epsilon I\preceq S_\rho-S_q\preceq L+\epsilon I.
\tag{10}
$$

For a tighter entry test let $\widetilde S$ denote either $S_q$ or a particular computed output, and put $D_s=\widetilde S-S_c$. A certified absolute envelope is

$$
\mathcal U_{ij}=
\begin{cases}
\sqrt{L_{ii}L_{jj}}+|(D_s)_{ij}|,&i\ne j,\\
\max\big(|(D_s)_{ii}|,\ |L_{ii}-(D_s)_{ii}|\big),&i=j.
\end{cases}
\tag{11}
$$

The diagonal formula maximizes distance to the two endpoints of $[0,L_{ii}]$. A useful check on the signed shift follows by expanding the two reduced equations. With primes denoting decoded quantities and $\delta$ their differences from ideal reduced quantities,

$$
S_q-S_c=\delta T+\delta Z^TY'+Y^T\delta Z-Y^T\delta H_cY'.
$$

The signed terms can cancel. A one-sided PSD assertion about the quantized result would omit this shift. The real-arithmetic inequalities give a certificate for a *specified* approximation when its shift is known. Numerical tests of (11) use measured CPU arithmetic. They give no directed-rounding enclosure for future device code.

### 4.5 Evaluation cost

Build the diagonal as $d_i+\widehat A_i(1-r_i)/r_i$ and the off-diagonal as $-\widehat Q_{ij}$. Self-exchange cancels analytically, avoiding a subtraction of two nearly equal rounded quantities. Compute $H'_c=L_cL_c^T$ by Cholesky, solve $L_cV=\widehat Z$ and form $\widehat T+V^TV$. Only the forward solve is needed. The cost per wavelength is $O(k^3+k^2p+kp^2)$. The symmetric output has 21 independent entries. RGB channels use vector arithmetic and share the geometric coefficients. The authoring path separately factors the white fine matrix and solves for the columns of $D_*$. Dense storage of the fine inverse is unnecessary for (8).

## 5. Pigments varying inside groups

An edit sampled from a continuous spatial field gives facet values $t_i$, which generally cannot be expressed as $Pr$. Let $s=Pr$ be a chosen group repaint. Exact Galerkin restriction of $H_t$ gives the area-harmonic reflectance $r_g=A_g/\sum_{i\in g}a_i/t_i$. Area-arithmetic repainting uses $r_g=\sum_{i\in g}a_it_i/A_g$. The latter changes the operator. We bound that change explicitly.

For each $u\in\{s,t\}$ initialize $X_u$ with $PY_s$ from the repaint solve. Apply six sweeps of $X_u\leftarrow\operatorname{diag}(u/a)(B+GX_u)$. The iteration count affects tightness only. Define $R_u=B-H_uX_u$ and

$$
L_u=T+B^TX_u+X_u^TR_u,\qquad
S_u-L_u=R_u^TH_u^{-1}R_u.
\tag{12}
$$

Expanding the right-hand side proves the identity for **any** trial matrix. For column $j$ put $z=(R_u)_{:j}$ and $\ell=H_u\mathbf1$. The diagonal error is bounded by

$$
d_{uj}=\min\left(z^TH_1^{-1}z,\ \sum_i z_i^2/\ell_i\right).
$$

Omit the second candidate unless every $\ell_i>0$. It follows because $H_u-\operatorname{diag}(\ell)$ is an ungrounded graph Laplacian. The first follows from inverse order. Form a center $c_u=L_u+\frac12\operatorname{diag}(d_u)$ and entry radii $(b_u)_{ii}=d_{ui}/2$, $(b_u)_{ij}=\sqrt{d_{ui}d_{uj}}$ for $i\ne j$. Equation (12) and PSD principal minors give $|S_u-c_u|\le b_u$.

**Theorem 2 (within-group perturbation).** Put $D_v=\operatorname{diag}(a(1/s-1/t))=H_s-H_t$ and $E_u=|H_1^{-1}|\,|R_u|$. With componentwise absolute values and minima,

$$
\begin{aligned}
V_1&=|c_t-c_s|+b_t+b_s,\\
V_2&=|X_s^TD_vX_t|
+E_s^T|D_v|(|X_t|+E_t)+|X_s|^T|D_v|E_t,\\
|S_t-S_s|&\le\Delta_{\rm intra}:=\min(V_1,V_2).
\end{aligned}
\tag{13}
$$

*Proof.* The two enclosures give $V_1$. Let $X_u^*=H_u^{-1}B$. By inverse positivity and the resolvent identity, $H_1^{-1}-H_u^{-1}=H_1^{-1}(H_u-H_1)H_u^{-1}\ge0$ entrywise. Hence $|X_u^*-X_u|\le E_u$. A second resolvent identity gives $S_t-S_s=(X_s^*)^TD_vX_t^*$. Expanding in both solution errors and preserving the sign of the computed central term gives $V_2$ by the triangle inequality. This candidate vanishes when $s=t$. $\square$

Let $M_{ij}=\sqrt{L_{ii}L_{jj}}$ use (8) at $s$. The continuous-field audit used

$$
|S_t-\widetilde S|\le
\min\left(\Delta_{\rm intra}+M+|\widetilde S-S_c(s)|,\ |c_t-\widetilde S|+b_t\right).
\tag{14}
$$

The first term separates repainting, compression and arithmetic. The second often gives a sharper test. This computation uses fine geometry, residual sweeps and the white inverse. It does not require the edited fine solve. It bounds the discretely sampled field and says nothing about variation between samples. The measurements of (13)–(14) come exclusively from the diffuse study.

## 6. Experimental design

### 6.1 Directional glossy benchmark

The benchmark has 12 geometries in each of four families. The pores are perturbed curved bowls including a faceted hemisphere. The wrinkles are branching V or U profiles bent along their length. The fissures have overhanging slits above flared chambers. The bronze examples are shallow asymmetric dimples. Each radial example uses 112 wall triangles and each wrinkle 160. The mesh generator separately closes the cap, checks two incident faces per edge and Euler characteristic two, normalizes aperture area, and rotates the geometry about its normal. Across 5,952 wall triangles, 17 have no direct aperture exchange.

The fixed slope parameter cycles over $(0.32,0.43,0.56,0.68)$. The three $F_0$ values in each family are respectively $(0.025,0.043,0.070)$, $(0.030,0.055,0.090)$, $(0.035,0.065,0.120)$ and $(0.28,0.46,0.63)$. The largest sampled specular fraction was 0.7594, so the cap in §3.2 was inactive. The family names describe shapes and appearance targets. These are synthetic wall laws.

**Partition.** Form feature columns $B/a$ (rowwise division) and $H_\lambda^{-1}B$ for uniform $\lambda=0.53,0.87,1$, each whitened on the right by $W^{-1/2}$. Merge by area-weighted Ward cost $m_im_j\|x_i-x_j\|^2/(m_i+m_j)$ until nine clusters remain. Try up to 12 best single-facet moves, preserving nonempty groups. Minimize the sum over probes of the mean and maximum of the port-normalized diagonal losses. A move of facet $i$ with change $d$ in its indicator row contributes a quadratic term $G_{ii}dd^T$ to $Q$ in addition to the two linear terms. Glossy return to the same facet makes that term necessary. Sort groups by increasing escape fraction $(Z\mathbf1)_g/A_g$. A low rank signifies poor access to the opening. This ordering can differ from physical depth.

**Edits.** After partitioning, use eight uniform values $(1,.99,.94,.82,.60,.35,.12,.02)$, three demonstration RGB channels, two opposite linear ramps, six reversed threshold edits at ranks 2, 4 and 7, ten scaled beta draws and three shuffled binary masks. Each channel is one edit. The two beta laws have equal shape parameters 0.4 and 2 respectively, with five samples each mapped to $[.02,.99]$. The seed is 10261227. The uniform white condition is also a partition probe. The 32 edits of each geometry are repeated measurements on one graph. The partition changes the spatial footprint of an edit across shapes.

**Reference and score.** The oracle is (5) at full facet resolution in binary64. In a separate verification, iterate $X\leftarrow K_\rho(JX+U)$ from zero on the green demonstration channel of each geometry and compare $U^TX$ to the eliminated solution. For each edit we report the largest error among all 36 conditional fractions,

$$
\mathcal E(\widetilde S)=100\max_{ij}\frac{|(S_\rho-\widetilde S)_{ij}|}{w_i}
\quad\text{pp},\qquad
\mathcal B=100\max_{ij}\frac{\mathcal U_{ij}}{w_i}\quad\text{pp}.
\tag{15}
$$

Here $\mathcal U_{ij}$ in the bound denotes the envelope in (11). A threshold pass requires $\mathcal E\le2.5$ pp. A certified pass requires $\mathcal B\le2.5$ pp without using $S_\rho$. We flag an eigenvalue below $-10^{-10}$ in raw power or entry excess above $10^{-9}$ pp. Statistics pool per-edit maxima, using linearly interpolated empirical p95 for errors. Ratios divide summary statistics. The [prospective protocol](../../astra_ultra_wave3/lane_10_cavity_3d_gpu/PLAN.md) specifies the sample counts, oracle checks and a 1.5 pp pooled mean target.

### 6.2 Controls

Define $b=B\mathbf1$, $f=\mathbf1-b/a$, $z=B^T\mathbf1$, $e_0=\sum b/\sum a$, $\bar\rho=a^T\rho/\sum a$, $q=B^Tf$, $d=B^T(\rho f)$ and $S^{(1)}=T+B^T\operatorname{diag}(\rho/a)B$. Superscript $(1)$ counts one substrate visit in addition to all glossy-only paths. Each comparator uses unquantized data in the benchmark.

* **Single albedo** merges all wall states. It keeps $T$ and the six exit marginals. Its transfer is $T+zz^T/[\sum b+(\sum a)(1/\bar\rho-1)]$.
* **Separable compensation** adds to $S^{(1)}$ the rank-one return $qq^T\,\bar\rho^2e_0/[(\sum q)(1-\bar\rho(1-e_0))]$. This is our adaptation of the Kulla–Conty missing-energy construction.
* **Well mixed** replaces $G$ by $(af)(af)^T/\sum(af)$, where juxtaposition of two vectors inside parentheses denotes componentwise products. It preserves the exact degree of every wall state. A rank-one inverse update yields $S^{(1)}+dd^T/\sum_i a_if_i(1-\rho_if_i)$.
* **Direction shuffle** retains the local angular law, the aperture coupling and channel marginals for each internal world direction bin. It draws the receiving endpoint independently conditional on eight azimuths, two inclinations and two travel senses. Equivalently, if $u_j,v_j$ are the paired endpoint mass vectors of one unoriented bin of mass $m_j>0$, replace its flight block by $(u_jv_j^T+v_ju_j^T)/m_j$. A Schur solve on up to 32 directed states sums all orders. This is the height-independent proxy named “heitz” in the archive.
* **Best of four** selects the preceding control with least error on each edit using the oracle. It is an optimistic envelope, unavailable at deployment. **Diffuse facets** instead remove $R$ from the full model and use the bare flights at the same pigments. This ablation changes the wall law.

### 6.3 Separate diffuse and continuous-field benchmark

The [diffuse protocol](../../../agent_notes/2026-12-26_frontier_theory_session/notes/COOK_01_CAVITY_OPERATOR.md) uses 25 profiles per family in grooves, bowls, necks and connected chambers. Each family includes six finite extrusions. The remaining profiles are planar. Four equal spatial ports replace directional bins. Eight groups require $28+32+8=68$ halves, or 136 B. The groupwise test uses 64 edits per geometry. Its best blind baseline chooses the better of the separable and well-mixed controls per edit. The planar integrator partitions ray space at vertex events. For finite extrusions it integrates axial bands over the projected chords and handles the end plates separately. The clustering features are $B/a$, $H_{0.7}^{-1}B$ and $H_1^{-1}B$ weighted by $W^{-1/2}$. Up to 16 moves refine the eight clusters on uniform probes 0.52, 0.86 and 1. Scores reported here use the repaired shader replay.

For each of the same 100 profiles use eight continuous fields $t=.505+.485\cos(2\pi u+\phi)$ sampled at facet centroids, where $u\in\{y,x,x+2y+z,3x-y+2z\}$ and $\phi\in\{0,\pi/2\}$. Depth $y$ is normalized by its maximum and $z=0$ for planar cases. Arithmetic and harmonic repaints are paired on these **same 800 fields**. The 3D glossy benchmark has no corresponding within-group experiment.

## 7. Results

### 7.1 Where connectivity matters

**Table 1. Mean maximum port error, in pp.** Each family has 384 edits. Wins count edits with lower packed error than the per-edit best of all four controls. Diffuse facets are a separate ablation.

| Family | Packed | Single | Separable | Shuffle | Mixed | Diffuse | Best four | Wins |
| :--- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Pore | 0.7473 | 8.3593 | 0.9116 | 0.8797 | 0.3168 | 0.4775 | 0.3069 | 11 |
| Wrinkle | 0.5010 | 4.7910 | 0.6001 | 0.3682 | 0.3951 | 0.8758 | 0.3042 | 35 |
| Hide | 0.5601 | 9.9626 | 2.0637 | 2.0351 | 1.8662 | 0.5528 | 1.7747 | 313 |
| Bronze | 0.2763 | 4.8634 | 0.1833 | 0.3756 | 0.0937 | 5.6872 | 0.0914 | 2 |
| All | 0.5212 | 6.9941 | 0.9397 | 0.9147 | 0.6680 | 1.8983 | 0.6193 | 361 |

**Table 2. Per-family tails and certificate size, in pp.** Drift compares the half-decoded solve to the ideal nine-group solve.

| Family | Error p95 | Worst | Bound mean | Bound p95 | Bound max | Drift max |
| :--- | ---: | ---: | ---: | ---: | ---: | ---: |
| Pore | 1.24835 | 1.33610 | 1.60668 | 1.73599 | 1.83297 | 0.02085 |
| Wrinkle | 0.88748 | 1.16487 | 1.23522 | 1.82704 | 2.29642 | 0.02241 |
| Hide | 0.97445 | 1.32068 | 1.24182 | 1.63767 | 2.06559 | 0.02685 |
| Bronze | 0.60927 | 0.82485 | 0.59436 | 1.02040 | 1.07613 | 0.01363 |
| All | 1.09470 | 1.33610 | 1.16952 | 1.72782 | 2.29642 | 0.02685 |

**Table 3. Pooled results on 1,536 edits.** A ratio above one favors the packed method. Wins are strict paired comparisons against the row method. The primary packed column uses a binary64 solve on decoded halves. The f32 rows use the CPU arithmetic model verified against the lowered shader. Drift rows compare adjacent representations, and the bound rows summarize (11).

| Method or quantity | Mean pp | p95 pp | Max pp | Mean ratio | p95 ratio | Packed wins |
| :--- | ---: | ---: | ---: | ---: | ---: | ---: |
| Packed | 0.521168 | 1.094704 | 1.336105 | — | — | — |
| Ideal coarse | 0.519166 | 1.089891 | 1.339776 | — | — | — |
| Single albedo | 6.994083 | 14.790125 | 24.311709 | 13.420 | 13.511 | 1536 |
| Separable | 0.939677 | 3.189781 | 10.121631 | 1.803 | 2.914 | 747 |
| Direction shuffle | 0.914658 | 2.880612 | 9.548076 | 1.755 | 2.631 | 926 |
| Well mixed | 0.667953 | 2.765166 | 9.641048 | 1.282 | 2.526 | 424 |
| Best of four | 0.619283 | 2.507674 | 9.548076 | 1.188 | 2.291 | 361 |
| Diffuse facets | 1.898323 | 8.808174 | 17.661154 | — | — | — |
| Packing drift | 0.011804 | 0.020325 | 0.026845 | — | — | — |
| f32 drift | 0.000002178 | 0.000004865 | 0.000011371 | — | — | — |
| f32 total | 0.521168 | 1.094704 | 1.336104 | — | — | — |
| Packed bound | 1.169519 | 1.727822 | 2.296419 | — | — | — |
| f32 bound | 1.169519 | 1.727822 | 2.296419 | — | — | — |

The single-albedo comparison alone overstates the benefit. The nine-group model wins every edit against that control, yet wins only 424 against well mixed and 361 against the per-edit best of four. Of the latter wins, 313 occur on hide. The well-mixed control often makes very small errors but reaches 9.6410 pp at its worst. The packed method limits such errors. Its pooled mean is 21.98% below well mixed and 15.84% below the hindsight envelope. The direction shuffle wins 315 of 384 wrinkle edits. On bronze, removing gloss raises mean error to 5.6872 pp, yet a well-mixed glossy control achieves 0.0937 pp. Retaining gloss and retaining connectivity address different errors.

![Packed and well-mixed win counts and the mean error under different weights of the fissure family.](family_mix.svg)

*Figure 2. Sensitivity to corpus composition.* Left, strict packed wins against well mixed, with all other edits assigned to the second bar segment. Right, assign total mass $x$ to hide and split $1-x$ equally among the other three families. From the unrounded family means, packed error is $0.508187(1-x)+0.560114x$ and well-mixed error is $0.268548(1-x)+1.866170x$. They cross at $x\approx0.155$. This reweighting of existing observations illustrates dependence on the chosen mixture. It is not an estimate of the prevalence of fissures in an application.

### 7.2 Physical and numerical checks

**Table 4. Directional audit.** Residuals are maximum absolute values unless listed as relative or as minimum eigenvalues. “Full” refers to (5). The measured symmetry defect takes the maximum over full, decoded and f32 transfers.

| Diagnostic | Value |
|:---|---:|
| Projected footprint defect / port measure defect | $1.65\times10^{-14}$ / $3.89\times10^{-16}$ |
| Angular iteration vs. elimination, one edit per geometry | $3.19\times10^{-15}$ |
| Graph asymmetry before averaging / graph row defect | $1.28\times10^{-15}$ / $9.50\times10^{-14}$ |
| Helmholtz reciprocity, raw transfer asymmetry | $4.16\times10^{-17}$ |
| Relative furnace residual, full / decoded / CPU f32 | $5.39\times10^{-12}$ / $4.44\times10^{-16}$ / $4.73\times10^{-7}$ |
| Identity (8) defect / minimum lower eigenvalue | $4.54\times10^{-16}$ / $-1.33\times10^{-15}$ |
| Minimum upper slack eigenvalue, fixed coating / bare inverse | $-1.77\times10^{-15}$ / $-1.59\times10^{-15}$ |
| Minimum shifted slack eigenvalue (10) / largest $\epsilon$ | $-5.76\times10^{-17}$ / $6.01\times10^{-5}$ |
| Maximum signed entry excess, decoded / CPU f32 | $2.58\times10^{-13}$ / $2.58\times10^{-13}$ pp |
| PSD / decoded entry / f32 entry violations | 0 / 0 / 0 |
| Measured passes / certified passes / false accepts | 1,536 / 1,536 / 0 |

The furnace residual is $\max_i |(S\mathbf1)_i/w_i-1|$ at unit reflectance. The worst individual transfer error, 1.336105 pp, occurred on the white faceted hemisphere (pore 0, edit 0). Its bound was 1.636580 pp. A small furnace residual can coexist with substantial angular redistribution. These near-roundoff defects check the implementation of the discrete equations. They do not measure fidelity to the continuous rendering equation.

At 1,152 ordinates, keeping the partitions and 12 local channels fixed, the maximum change over 32 edits on case 5 was 0.06231 pp for pores, 0.02489 for wrinkles, 0.06466 for fissures and 0.07205 for bronze. The coarser rule's maximum relative facet area discrepancy was 0.2172%. For the convex faceted hemisphere alone, an independent diffuse contour integral gave maximum discrepancies of $1.02\times10^{-4}$ in internal power and $4.21\times10^{-5}$ in direction-summed aperture power. The maximum individual **facet view-factor** discrepancy was 0.48953 pp. Changing the regular contour quadrature from 24 to 48 points changed that reference by $2.54\times10^{-17}$ in power. Facet discrepancies and port errors are distinct observables. The four refinements do not bound angular error for the whole corpus.

**Table 5. Feasibility of the stored graph.** The 128 synthetic graphs start with zero diagonal slack in both blocks. They exercise the repairs and do not enter the transport error statistics.

| Test | Diagonals | Negative before | Negative after | Port decreases | Area increases | Decoded row defect |
|:---|---:|---:|---:|---:|---:|---:|
| 136 B diffuse | 800 | 212 | 0 | — | 212 | 0 |
| 228 B glossy | 720 | 0 | 0 | 0 | 0 | 0 |
| 228 B synthetic stress | 1,920 | 931 | 0 | 373 | 498 | 0 |

The most negative original diffuse diagonal was $-0.0003509521484375$. The glossy corpus had $48(9+6)=720$ reconstructed diagonals with enough slack already. These cases establish feasibility of this particular bake. The synthetic stress establishes that both repairs executed on harder inputs.

### 7.3 The 136-byte study and spatial variation

**Table 6. Repaired diffuse shader against the full diffuse reference.** Each family contributes 1,600 groupwise edits. Ratios compare with the better blind closure per edit. Certification uses the shift including shader arithmetic.

| Family | Pass | Certified | Mean pp | p95 pp | Max pp | Mean ratio | p95 ratio |
| :--- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Grooves | 1600 | 1571 | 0.3123 | 0.8283 | 1.5310 | 2.7414 | 3.2736 |
| Bowls | 1600 | 1600 | 0.1455 | 0.3672 | 0.6598 | 3.6750 | 4.4102 |
| Necks | 1600 | 1600 | 0.0774 | 0.2821 | 1.1182 | 16.3360 | 19.2008 |
| Connected | 1600 | 1568 | 0.3660 | 1.0865 | 2.2610 | 3.1491 | 4.2255 |
| All | 6400 | 6339 | 0.2253 | 0.7598 | 2.2610 | 4.2253 | 5.0387 |

All 6,400 replays were within 0.05 pp of the ideal coarse solve. Maximum drift was 0.015618 pp. The screen left 61 edits unresolved, with zero false accepts. The maximum absolute furnace discrepancy for the replay was $1.04\times10^{-7}$ against decoded weights and $8.38\times10^{-5}$ against the originals. The decoded high-precision discrepancy against decoded weights was $1.11\times10^{-16}$. This is why we report both the decoded budget and the reference used to normalize errors.

**Table 7. Variation inside groups.** Each row uses 800 fields. The first pair of columns measures the repaint alone and its bound (13). Total errors include projection, half storage and CPU shader arithmetic. The last two columns count certificates at 2.5 pp from the first branch of (14) and from the full minimum.

| Repaint | Repaint p95 | Intra bound p95 | Mean pp | p95 pp | Max pp | Pass | Additive | Combined |
| :--- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Arithmetic | 1.2473 | 1.2476 | 0.4842 | 1.4853 | 3.6943 | 791 | 755 | 791 |
| Harmonic | 6.3854 | 6.3854 | 1.9278 | 6.4844 | 16.4673 | 584 | 525 | 584 |

For each repaint, both the intra-group and combined certificates had **0/800 violations** at the stated tolerance. Arithmetic repainting missed the accuracy screen on nine fields, harmonic repainting on 216. The arithmetic mean is empirically preferable here even though the harmonic mean gives the exact restricted matrix. The restriction optimizes wall-state approximation in an energy metric for a fixed trial space. A different effective pigment can better reproduce the measured boundary response. This observation is not a universal ordering of the two means.

## 8. Implementation and performance

**Numerical replay.** A CPU harness lowered the four-patch WGSL with Naga 30.0.1 to Metal Shading Language and compiled the arithmetic as C++20 with Apple Clang 17 and floating-point contraction disabled. Substituting each record and edit at the solve input gave 1,536 bitwise matches to the f32 operation-order model and identical repeats. The largest drift from the decoded high-precision solve was $1.1371\times10^{-5}$ pp. The original four demonstration records, with the shader's pigment function, differed from the corresponding high-precision edits by at most $2.31\times10^{-6}$ pp. This experiment checks the arithmetic path on CPU. The Metal profile contains timings without a readback comparison.

**Table 8. Apple M4, Metal, four-patch scene, milliseconds.** The [archived 1024-square trace](../../astra_ultra_wave3/lane_10_cavity_3d_gpu/renders/profile_micro_cavity_1024.json) reports half precision, 60 measured frames and **contention**. Order statistics below use one-based ranks. The third timing column is the upper-median convention used for the quoted p50. The nearest-rank p50 and midpoint median are also shown.

| Scope | Min | Rank 30 | Rank 31 | Midpoint | p95, rank 57 | Max |
| :--- | ---: | ---: | ---: | ---: | ---: | ---: |
| Recolor | 0.177875 | 0.239375 | 0.242958 | 0.2411665 | 0.330417 | 0.367041 |
| Draw patches | 2.401416 | 6.085708 | 6.388084 | 6.2368960 | 9.557709 | 10.184333 |
| Whole frame | 2.678916 | 6.322292 | 6.679583 | 6.5009375 | 9.819042 | 10.470875 |

The **recolor** pass took **0.178 ms minimum and 0.243 ms upper-median p50** after rounding. Its midpoint median was 0.2411665 ms. This pass solves the display responses for four RGB records and fills a shared cache. A separate pass shades the patches. Neither the minimum nor the difference between pass medians measures incremental cost relative to an optimized baseline. The load controls had medians of 2.682291 and 3.003042 ms before and after measurement. Contention precludes a clean throughput comparison or a latency guarantee. The filename and associated still identify the resolution. The trace does not encode the exact launch overrides or warmup count. It cannot establish the performance of the portrait.

## 9. Application to a curved head

The accompanying [Loft scene](cavity_hero_ab.loft) and [WGSL](cavity_hero_ab.wgsl) apply three of the directional records to the GNM Orc and human meshes. Both actors use the same camera convention and the same indexed topology. Each has a separate rest shape, expression and style. The key direction drives the shadow projection, host shading, corneal reflections and cavity response. Changing a preset or pigment requires no reconstruction of the cavity geometry. Earthy Moss and Ash-Charred share the Orc shape. Fair Pored Skin selects the human mesh.

At each skin fragment we build an orthogonal local basis from the live surface normal and the projected anatomical direction. For each light $\ell$ with incident irradiance $I_\ell$, visibility $v_\ell$ and direction $\omega_\ell$, let $p(\omega)$ denote port weights. The raw mode assigns one measured bin. The display mode normalizes positive kernels proportional to $w_i(1+6\|u-u_i\|^2)^{-3}$ at projected disk position $u$ and representative locations $u_i$. The local return per color is

$$
p(\omega_o)^T W^{-1}S W^{-1}
\left[\sum_\ell p(\omega_\ell)\,I_\ell v_\ell(n\cdot\omega_\ell)_+ + wI_{\rm sky}\right].
\tag{16}
$$

Using the same footprint on both endpoints preserves exchange symmetry. The smoothed footprints have no separate proof that their integrated measure equals $w$. The sky term uses the discrete port weights directly.

The wrinkle coverage follows the rest-space nasolabial arc and the anatomical fold field. Settled material along fissures selects the hide response on the Orc. Follicle openings, rims and oil select the pore response. Each layer takes a fraction of the remaining coverage. The local radiance replaces that fraction of the host contribution after screen-space diffusion, so a blur cannot carry the opposite transport method across the split. Lips, sockets and hair features reduce coverage. This is an authored appearance model. Neither the aperture geometry nor the pigment spectra were estimated from these heads.

The live comparison decodes the same half record on both sides. It evaluates the one-state closure on the left and the nine-state closure on the right. For a matched comparison one can switch the entire image between the two methods or show six times their absolute local radiance difference. The latter measures disagreement between approximations. A reference error image would require a third, full-facet evaluation. A center wipe alone compares different locations on a face.

The three runtime records total 684 B. The two methods cache $3\times2\times21$ four-float rows (2,016 B), plus 22 rows (352 B) of frame data. Geometry, the facial atlas, shadow maps and display buffers are separate. A single aperture record occupies 228 B regardless of how many pixels reuse it. This amortization is appropriate for repeated features. A unique graph per pixel would have a different storage and compute cost.

## 10. Limitations and failure cases

* **Reference quality.** Compression is certified relative to the chosen finite graph. Neither a continuous-angle glossy path-traced reference nor a convergence study in the number of local wall channels is available. Coarse angular channels may miss a narrow lobe. A mesh can miss geometry even when every projected footprint test passes.
* **Edit space.** The cheap Gram covers groupwise constant positive substrate reflectances and a fixed coating. It does not cover changing visibility, lobe width, Fresnel parameters, refraction, wavelength coupling or an ungrounded cavity. The within-group bound requires fine data and was tested only on diffuse profiles. The nine arithmetic failures show why a valid bound and a successful approximation are different outcomes.
* **Choice of baseline.** The single-albedo control is deliberately weak. The better controls retain fine first events or directional marginals and have different storage requirements. We have no equal-memory or equal-time comparison, and no matched Heitz, Turquin or Zhang implementation. No search establishes that nine groups or six ports are optimal at this byte budget.
* **Sampling.** The 48 synthetic geometries are clustered by family. Shape and coating vary together. Ratios from the pooled corpus cannot be interpreted as independent population estimates, or as a causal effect of Fresnel. The preselected white probe also occurs in evaluation. A corpus without re-entrant fissures reverses the mean comparison to well mixed.
* **What a certificate can reject.** Every glossy edit was below threshold. Thus zero false accepts on that set provides no estimate of power to reject a bad approximation. The diffuse test leaves some successful edits uncertified. Numerical violations are counted with tolerances. Production rejection near a threshold would require controlled rounding or a separately justified safety margin.
* **Device and image.** The only device evidence here is a contended timing trace of the patch demonstration. Shared shadows, directional filtering, mixing, diffusion, tone mapping and local-frame rotation over a curved face lie outside (8). A macro deformation can change real microgeometry visibility. The demo transports fixed records with the surface. No portrait pixel error, perceptual benefit or clean device latency is inferred.

## 11. Conclusion

Aperture transport allows a useful split between the wall physics that must remain fixed and the reflectance that can be repainted. Eliminating the fixed glossy paths leaves a wall operator whose white state bounds every groupwise edit. The port residual then supplies a small matrix certificate, and the difference of two reduced solves accounts for the signed effect of packing. The strongest evidence for retaining connectivity is the re-entrant fissure. In the other three families a well-mixed model had lower mean error. The practical decision is therefore whether the target material contains paths for which losing connectivity is expensive, and whether an explicit error screen is worth the authoring data.

## Reproducibility and data provenance

The [companion tables](tables_paper1.tex) use the same unrounded records as the text. The following paths are relative to this manuscript. The [verification script](verify.py) checks source hashes, recomputes pooled and per-family statistics from the archived arrays, checks the scene and separately audits the new portrait presets. Those extra preset evaluations are excluded from Tables 1–8. [Execution details and commands](REPORT.md) accompany the scene.

| Evidence | Archive | Fields or algorithm |
|:---|:---|:---|
| Tables 1–3 and Figure 2 | [Directional results](../../astra_ultra_wave3/lane_10_cavity_3d_gpu/metrics_lane_10.json) | by_family and pooled, pp and gain. The source keys error, blind, kc, heitz, well_mixed, no_gloss and best_four correspond to the seven methods in Table 1. |
| Tables 4–5, §8 replay | [Directional results](../../astra_ultra_wave3/lane_10_cavity_3d_gpu/metrics_lane_10.json) | maxima, totals, diagonals_checked, pooled.minima, pooled.maxima, refined_drift_pp, continuous_hemisphere, synthetic_zero_slack_stress, cpu_replay and worst |
| Tables 5–7 | [Diffuse results](../../astra_ultra_cook_6/lane_7_bioskin_pt_and_cavity/metrics_lane_7.json) | cavity.projection, cavity.groupwise, cavity.families and cavity.continuous, including shader_vs_fine, Delta_intra, additive_count and certified_count |
| Table 8 | [Metal profile](../../astra_ultra_wave3/lane_10_cavity_3d_gpu/renders/profile_micro_cavity_1024.json) | Match passes to columns of gpu_pass_ms. Sort each column and gpu_frame_ms independently. Preserve contended and the load controls. |
| Equations (1)–(11) and (15) | [Projected integration](../../astra_ultra_wave3/lane_10_cavity_3d_gpu/footprints.cpp) and [directional solver](../../astra_ultra_wave3/lane_10_cavity_3d_gpu/cavity_3d_glossy.py) | flights, ggx, eliminate, cluster, pack, evaluate and summary |
| Equations (12)–(14) | [Diffuse solver](../../astra_ultra_cook_6/lane_7_bioskin_pt_and_cavity/cavity_136b_fix_and_wgsl.py) | enclosure, variation and stress |

## References

- W. Heidrich, K. Daubert, J. Kautz, and H.-P. Seidel. 2000. [Illuminating Micro Geometry Based on Precomputed Visibility](https://www.cs.ubc.ca/~heidrich/Projects/HFVisibility/). *SIGGRAPH*.
- E. Heitz, J. Hanika, E. d’Eon, and C. Dachsbacher. 2016. [Multiple-Scattering Microfacet BSDFs with the Smith Model](https://doi.org/10.1145/2897824.2925943). *ACM Transactions on Graphics* 35(4).
- C. Kulla and A. Conty. 2017. [Revisiting Physically Based Shading at Imageworks](https://fpsunflower.github.io/ckulla/data/s2017_pbs_imageworks_slides_v2.pdf). *SIGGRAPH Course on Physically Based Shading in Theory and Practice*.
- D. Lischinski, B. Smits, and D. P. Greenberg. 1994. [Bounds and Error Estimates for Radiosity](https://cris.huji.ac.il/en/publications/bounds-and-error-estimates-for-radiosity/). *SIGGRAPH*, 67–74.
- C. Prud’homme, D. V. Rovas, K. Veroy, and A. T. Patera. 2002. [A Mathematical and Computational Framework for Reliable Real-Time Solution of Parametrized Partial Differential Equations](https://doi.org/10.1051/m2an:2002035). *ESAIM: Mathematical Modelling and Numerical Analysis* 36(5), 747–771.
- B. Raymond, G. Guennebaud, and P. Barla. 2016. [Multi-Scale Rendering of Scratched Materials Using a Structured SV-BRDF Model](https://doi.org/10.1145/2897824.2925945). *ACM Transactions on Graphics* 35(4).
- X. Sun, K. Zhou, Y. Chen, S. Lin, J. Shi, and B. Guo. 2007. [Interactive Relighting with Dynamic BRDFs](https://doi.org/10.1145/1239451.1239478). *ACM Transactions on Graphics* 26(3), Article 27.
- E. Turquin. 2019. [Practical Multiple Scattering Compensation for Microfacet Models](https://blog.selfshadow.com/publications/turquin/ms_comp_final.pdf). Industrial Light & Magic, technical note.
- H. Wu, J. Dorsey, and H. Rushmeier. 2011. [Physically-Based Interactive Bi-Scale Material Design](https://doi.org/10.1145/2024156.2024179). *ACM Transactions on Graphics* 30(6), Article 145.
- H. R. Zatz. 1993. [Galerkin Radiosity: A Higher Order Solution Method for Global Illumination](https://www.graphics.cornell.edu/pubs/1993/Zat93.pdf#page=1). *SIGGRAPH*, 213–220.
- S. Zhang, T. Funatomi, Y. Fujimura, K. Kitano, Y. Mukaigawa, and H. Kubo. 2026. [Successive Height Preintegration for a Height-Interdependent Path Formulation of Multiple Bounces in Smith Microfacet BRDFs](https://doi.org/10.1145/3799902.3811194). *SIGGRAPH Technical Papers*.
