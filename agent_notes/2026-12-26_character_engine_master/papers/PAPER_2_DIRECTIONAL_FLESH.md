# Directional Determinant-Constrained Finite-Strain Soft Tissue with Active-Set Triangle-Witness Contact

*Anonymous submission for review · Computer animation and simulation*

## Abstract

A repaired volume mesh can have positive tetrahedra, correct regional volumes and a skin that still cuts through teeth. We study position repair for an affinely embedded surface when the input may already be inverted and intersecting. A common spatial direction makes every cell determinant affine in the nodal step at finite amplitude. We exploit this structure to eliminate regional constraints, bound each cell's loss of orientation and exchange barycentric contact witnesses over moving triangles. We give a necessary attachment-release test and a sufficient local test for whether directional moves span the equality tangent. On 15 lip poses, a sampled barrier Newton control clears all 499,680 extra probes yet leaves 155 crossing tooth–skin pairs. Witness projection, its two-step Newton hybrid and a whole-surface Newton control clear the tested faces. The projection variants also preserve five volumes to roundoff. On a separate 15-pose archive, the combined repair removes 294 inverted cells and clears the fixed lip patch while preserving mean opening within 0.5 mm. Whole-sheet tests still find 8,262 dental crossings after projection, including 2,100 that are immovable under the final mask. A compressed pad and a pre-bent beam expose substantial elastic costs of geometric feasibility. We establish endpoint results under stated tests, with no guarantee of force balance, visual fidelity or collision-free motion.

**Keywords** · finite strain, regional volume, embedded contact, geometric constraints, facial animation

## 1. Introduction

Consider a smile viewed from outside and then in sagittal section. The front view can conceal a tooth passing through the inner lip. The sign of a material tetrahedron cannot detect that intersection. Even a signed-distance test at every skin vertex and triangle center can miss it. Finally, the artist's prescribed opening can require a pair of lips to cross. Treating all three failures as a lack of solver iterations obscures which changes can help.

We separate three questions. Can the pinned volume admit a positive configuration? Once a positive state is available, can we correct regional volume without linearization drift or a new inversion? Which contact tests can still reject the drawn skin? Our algorithm spends one degree of freedom per mobile node in each substep. This restriction converts the nonlinear determinant constraint into a linear equation or inequality that is valid along the entire substep. After three directions we search the deformed surface again. A contact is represented by a point on a triangle, a normal and a signed gap. No new surface degree of freedom is needed.

The contribution is a way to combine finite directional volume correction, simultaneous element bounds and changing contact witnesses on an embedded surface. Two certificates delimit this construction. One identifies immovable violations and bounds the cost of covering them. The other characterizes a sufficient rank condition for spanning the local equality tangent. Neither certifies the full nonlinear problem. We test this distinction with a measured counterexample to dense sampling, a comparison including a whole-surface solver, and a transfer to a partner solver archive covering a larger domain of the same anatomical carrier.

![Three controlled poses, shown as shaded heads and sagittal sections before and after contact repair](r1_control_visual_proof.webp)

**Figure 1.** Human smile, Elf pucker and Orc 17 snarl in the controlled study. Columns show the penalty iterate, point projection and triangle-witness projection. Section planes are fixed within a row. Depth reports the maximum over the entire extra grid, which can occur away from the slice. Inversions count material cells. The dental count excludes tusks. Only 754 head vertices are driven by this volume. Surrounding posed geometry supplies context and joins the patch at a visible transition. The Orc's folds remain visible after measured overlap on the patch falls from 4.513 mm with F to zero. The thin gray curve still enters the gold tusk outside the tested patch. Red marks portions of tested section lines inside the displayed rigid meshes. The Elf row shows how little an exterior view may reveal about an inverted interior.

## 2. Related work

**Volume and tissue.** [Irving, Schroeder and Fedkiw (2007)](https://physbam.stanford.edu/papers/stanford2007-01.pdf) constrain one-ring volume and couple contact to the incompressibility solve. [Sheen, Larionov and Pai (2021)](https://doi.org/10.1145/3480143) combine zonal volume constraints with cell-scale resistance to compression and model the skin separately. We inherit the regional distinction. Our five regions are coarser than nodal one-rings and permit large local changes. [Rohmer, Hahmann and Cani (2009)](https://imagecomputing.net/old_storage/old_website2/publications/2009_sca_skinning/index.html) already exploit trilinear volume to make successive exact coordinate corrections for skinning. The algebraic observation has that direct precedent. Here the same direction controls all tetrahedral Jacobians simultaneously, including their lower bounds, with overlapping integrals and contact inequalities.

**Finite strain and facial actuation.** [Irving, Teran and Fedkiw (2004)](https://www.math.ucdavis.edu/~jteran/papers/ITF04.pdf) extend constitutive evaluation to inverted elements. We first untangle the input and restrict the logarithmic energy to positive determinants. [Sifakis, Neverov and Fedkiw (2005)](https://pages.cs.wisc.edu/~sifakis/papers/activations_siggraph_2005.pdf) estimate muscle activations in a detailed anatomical model. Our controlled ring field is a prescribed anisotropy. It supplies a reproducible load without identifying a subject's muscles.

**Projection and contact.** [Bouaziz et al. (2014)](https://www.projectivedynamics.org/projectivedynamics.pdf) organize implicit integration around local projections and a global step. [Macklin, Müller and Chentanez (2016)](https://mmacklin.com/xpbd.pdf) derive compliant constraints and accumulated multipliers for time integration. Our regularization conditions a static projection and carries no calibrated compliance or time step. [Li et al. (2020)](https://ipc-sim.github.io/) formulate barrier contact for variational time stepping with collision-aware trajectories. We use two rigid-obstacle barrier controls to isolate spatial discretization. The recovery method accepts initially intersecting inputs, so its geometric assertion concerns the final pose. Comparing the sampled and primitive controls also tests whether the advantage of witnesses persists when the competitor sees whole triangles.

## 3. Discrete problem and certificates

### 3.1. State, energy and constraints

Let $X_a,x_a\in\mathbb R^3$ denote reference and current nodes in millimetres. For an oriented tetrahedron $e$, let $D_m$ and $D_s$ collect the three reference and current edges from its first node as columns. We require $V_e=\det D_m/6>0$. With linear shape gradients $g_{ea}$,

$$
 F_e=D_sD_m^{-1}=\sum_{a\in e}x_ag_{ea}^{T},\qquad J_e=\det F_e,\qquad
 v_P(x)=\sum_e C_{Pe}V_eJ_e. \tag{1}
$$

$C$ is a fixed membership matrix whose rows can overlap. We set $v^0_P=\sum_e C_{Pe}V_e$. Volume error is $100\max_P|v_P/v_P^0-1|$. Because opposite signed volumes can cancel, we always score $\min_e J_e$ separately. The skin positions are $s=Tx+b$ with a sparse, fixed affine embedding. The offset $b$ carries the difference between the authored skin and its interpolant. Dropping it changes both opening and clearance, even at zero displacement. The seam difference operator $D$ extracts upper minus lower positions. Write $S=DT$.

The common comparison functional on positive states is

$$
 E(x)=\sum_e V_e\left[\tfrac12(\|F_eM_e^{1/2}\|_F^2-3)
                 -\log J_e+\tfrac52(J_e-1)^2\right]
       +\tfrac12\sum_a w_a\|x_a-p_a\|^2 . \tag{2}
$$

Here $p_a$ is the pose tether and $M_e$ is symmetric positive definite with determinant one. In the lip study, a unit fiber $f$ follows the ellipse tangent $(-y/144,x/676,0)$ at the centered open-mesh cell centroid, transported by the open-to-reference gradient and normalized. Set $\rho^2=(x/26)^2+(y/12)^2$, $s_f=1-\eta\exp[-(\rho-0.8)^2/0.48]$, and $M=s_f I+(s_f^{-2}-s_f)ff^T$. The three powers are 0.23 for pucker, 0.06 for snarl and 0.09 for smile. Two transverse eigenvalues $s_f$ balance the axial eigenvalue $s_f^{-2}$. The tether weight is $0.85m_a+3\,\mathbf 1_{\rm originally\ held}+10^{-6}$ for lumped rest volume $m_a=\sum_{e\ni a}V_e/4$. The pad, beam and archive refinement use $M=I$.

We seek a nearby position satisfying regional equality, positive elements, the declared attachment policy, an opening tolerance and obstacle clearance. Equation (2) guides prediction and ranks outcomes. Geometry correction can increase it. If a cell had $J=1$ and a homogeneous fiber stretch $\lambda$ with equal transverse stretches, their common value would be $\lambda^{-1/2}$. Regional equality alone implies no such transverse stretch for an individual lip cell. We measure lateral motion separately.

### 3.2. Weighted set-cover anchor feasibility theorem

Fix pinned positions and a floor $\tau$. Define the universe $\mathcal U$ of cells with all four corners pinned and $J_e<\tau$ at those positions. For each releasable pin $a$ let $A_a$ be its incident cells in $\mathcal U$, with cost $c_a>0$.

**Theorem 1 (immutable violations).** A release set $R$ removes every immutable violation of $J_e\ge\tau$ if and only if $\bigcup_{a\in R} A_a=\mathcal U$. Consequently a cover is necessary for a globally feasible state at this floor. If a cover exists and $\Delta=\max_a |A_a|>0$, greedy maximum newly covered count per cost, followed by reverse deletion of redundant pins, costs at most $H_\Delta=\sum_{i=1}^\Delta 1/i$ times the minimum static cover cost.

**Proof.** An uncovered cell retains four fixed coordinates and thus the same violating determinant. A covered cell loses at least one fixed coordinate. Releasing pins cannot create another fully fixed cell. This proves the equivalence for the immutable subset. For the cost bound charge each newly covered cell its iteration's cost divided by its gain. While $k$ cells of any available star remain, the next such charge is at most $c_a/k$ by the greedy comparison to that star. Summing in removal order bounds all charges on the star by $c_aH_{|A_a|}$. Sum over an optimal cover, which counts every charge at least once, and note that reverse deletion only reduces cost. This is [Chvátal's weighted-cover argument (1979)](https://doi.org/10.1287/moor.4.3.233). An empty universe costs zero. $\square$

A mobile vertex can face incompatible constraints from several cells. For example, two fixed base triangles can require its height to be both above one plane and below a lower parallel plane. Covering both cells does not resolve that conflict. For strict positivity, the analogous necessary screen uses $J_e\le0$. The larger $\tau=0.025$ used for controlled initialization demands more slack. We set $c_a=1+\min(1,m_a/25)+3\,\mathbf1_{\rm gum}$. Following the cover, the initializer targets 0.045 in local star projections, expands unresolved one-rings and, where needed, starts from the positive reference and advances nodes toward their pins with cellwise caps. The harmonic bound excludes all subsequent releases. The archive has its own untangler (§6).

### 3.3. Exact finite-step determinant identity

**Proposition 2.** For any common unit vector $d$ and scalar step $q$ on mobile nodes, extend $q$ by zero on fixed nodes. Updating $x'_a=x_a+dq_a$ gives

$$
 F'_e=F_e+d\left(\sum_a q_a g_{ea}\right)^T,\qquad
 \boxed{J'=J+B(d)q},\qquad
 B_{ea}(d)=d^T\operatorname{cof}(F_e)g_{ea}. \tag{3}
$$

**Proof.** Expand the determinant by multilinearity in the columns. Every term containing two changed columns has two multiples of $d$ and vanishes. The remaining first-order terms equal the Frobenius product of the cofactor and the rank-one increment. This polynomial identity also holds at a singular $F_e$. It does not require a step-size assumption or an inverse of $F_e$. $\square$

Consequently $L=C\,\mathrm{diag}(V)B(d)$ is the exact volume map. Solve $Lq=v^0-v$. For any chosen guards $0<\gamma_e<J_e$ and $\delta=Bq$, take

$$
 \alpha=\min\!\left(1,\min_{\delta_e<0}\frac{J_e-\gamma_e}{-\delta_e}\right). \tag{4}
$$

Every $J_e(x+tdq)$ is at least $\gamma_e$ on $0\le t\le\alpha$, interpreting the inner minimum as infinity for an empty set. The new regional residual is $(1-\alpha)(v^0-v)$ in exact arithmetic. A shortened step preserves an already closed volume and can leave debt on a new one. We recompute it. Simultaneous unrelated directions at different nodes generally introduce higher-order terms. We rebuild $B$ after each accepted direction.

### 3.4. A directional locking certificate

When every scalar move must individually preserve volume, three coordinate axes can eliminate admissible motions whose volume changes cancel across axes. A mixed direction can restore those motions.

**Proposition 3 (sufficient local span).** At one configuration, restrict the scalar unknowns to mobile nodes and $V=\ker S$. For an orthonormal frame $(d_1,d_2,d_3)$ let $L_i$ denote the $p$ patch differentials along $d_i$ on $V$. Suppose $q\mapsto(L_1q,L_2q,L_3q)$ maps $V$ onto $\mathbb R^{3p}$. Add one direction $d_*=\sum_i c_i d_i$ with every $c_i\ne0$. Individually seam- and volume-preserving moves along these four directions span the full equality tangent.

**Proof.** Write a tangent motion as three scalar fields $u_i\in V$ with $\sum_i L_i u_i=0$. By surjectivity choose $q\in V$ with $L_iq=L_iu_i/c_i$ simultaneously. The mixed motion preserves the volumes because $\sum_i c_iL_iq=0$. The remaining fields satisfy $L_i(u_i-c_iq)=0$ separately. Their three axial moves plus $d_*q$ give the original motion. The reverse inclusion follows from linearity. $\square$

For each historical F endpoint we remove the seam row space by SVD (relative cutoff $10^{-11}$), row-normalize the stacked maps to form $M_*$ and test rank at $10^{-10}$ relative. We check $M_*Z\approx I$ and $SZ\approx0$ for $Z=M_*^T(M_*M_*^T)^{-1}$. Applying $(2\mathbf1\mathbf1^T/3-I)$ to the last frame supplies a fresh mixed frame. Each direction has nonzero components in the original frame. This is a local diagnostic for the equality subspace. Active unilateral inequalities can still block either sign, and finite compositions change the tangent. Rank deficiency would make this certificate inconclusive.

## 4. Active-set triangle-witness projection

### 4.1. From a triangle to a scalar row

For skin face $f=(i,j,k)$ and barycentric coordinates $\beta\ge0$ summing to one, set $H=\beta^TT_f$ and $s_\beta=Hx+\beta^Tb_f$. Let $p_*$ lie on the rigid obstacle and $n$ be a unit normal pointing to the chosen exterior side. At the current configuration the plane gap is $g=n^T(s_\beta-p_*)$. Holding the plane and barycentrics fixed, the margin $m$ is met after the directional step exactly when

$$
 (n^Td)Hq\ \ge\ m-g . \tag{5}
$$

Indeed $s'_\beta-s_\beta=d(Hq)$, so the left side is the entire change in signed plane distance. A tangent supporting a convex obstacle separates the witness from that obstacle. It does not separate every point of the face. On a nonconvex arch the plane may also fail to support distant features. We therefore update the frozen gaps after each scalar step and recompute geometry after each triad.

The lip exchange uses the following searches.

1. **Probes.** Query vertices, centroids and the 24 extra positions per triangle in §5.1. Keep near vertices and centers and the smallest extra gap per face and obstacle family below 0.09 mm. For teeth the deeper arch wins at a point. The controlled benchmark signs distances by positive-$z$ ray parity. For a deep opposing exit in the first 12 sweeps ($g<-0.06$ mm, anterior normal component below 0.18), an anterior ray can choose a coherent outward plane. Accept a forward exit with normal component above 0.08. This uses an anatomical front axis.
2. **Dental intersections.** Intersect the three edges of each skin triangle against the arch triangles and vice versa, with bounding-box pruning. A tooth edge can puncture the interior of a face whose own edges miss the tooth. At a proper hit recover the skin barycentrics and use a zero-gap plane. Exchange one hit per face per arch per sweep. The independent endpoint test counts all distinct proper pairs. In the controlled solver this search begins when the coarse dental gap exceeds $-0.2$ mm.
3. **Tapered tusks.** A segment of the exposed axis has centers $a+tv$ and radii $r_0+t\Delta r$, $0\le t\le1$. Minimize
$$
 h_f(t)=\operatorname{dist}(a+tv,\triangle_f)-r_0-t\Delta r. \tag{6}
$$
Distance to a convex set is convex by interpolating two closest points and applying the triangle inequality. Subtracting an affine radius preserves convexity. With $\delta$ the center minus its closest triangle point, the derivative away from zero distance is $\delta^Tv/\|\delta\|-\Delta r$. Monotone derivative bisection includes endpoint optima. A zero distance already implies overlap for a positive radius. The closest triangle point gives the new row. Negative minima identify overlap, with magnitude a radial deficit. This magnitude need not be a minimum translation distance. The controlled fine search starts above $-0.6$ mm coarse gap. Independent scoring uses a separate closest-point implementation and 40 bisections.

A small signed-distance residual can hide an intersection. Conversely a zero count of proper crossings alone can miss containment. We report both tests. A collision at an unobserved time, tangent contact and coplanar coincidence require different predicates.

### 4.2. Weighted subproblem

Let $q=Wy$ with $W$ diagonal, zero on fixed nodes and otherwise $(\max(0.01,w_a+K_{aa}))^{-1/2}$, where $K$ assembles $V_e G_e M_e G_e^T$ and $G_e$ stacks shape-gradient rows. Stack the volume rows $LW$ and seam rows $SW$, and normalize each row and its right side to obtain $E_c y=b_c$. The seam right side is the current target discrepancy dotted with $d$. For a scaled predictor $\hat y$ define

$$
 U=E_c^T(E_cE_c^T+\Gamma)^{-1},\quad
 P=I-UE_c,\quad y_0=P\hat y+Ub_c . \tag{7}
$$

When the normalized hard rows are independent, zero rows of the diagonal regularizer $\Gamma$ make the corresponding equations exact. Multiplying (7) by $E_c$ proves this directly. With positive seam compliance $P$ is symmetric with $0\preceq P\preceq I$ and generally not idempotent. We use zero volume compliance and controlled seam values 0.003 on the first predictor triad and 0.0008 thereafter. Section 6 replaces the seam rows with a hard independent basis.

The controlled first triad predicts a directional Newton step for (2). Its Hessian is $K+\mathrm{diag}(w)+B^T\mathrm{diag}(V_e(5+J_e^{-2}))B$, since (3) eliminates second derivatives of $J$ along the direction. Later triads set the predictor to zero unless performing wedge recovery. We seek the minimum metric correction to this predictor. The working set collects violated rows of (5) with $m=0.045$ mm and of $Bq\ge\min(0.035,0.5J+0.012)-J$ componentwise. A violated plane with $|n^Td|<0.575$ can wait for another axis, since $\max_i|n^Td_i|\ge1/\sqrt3$. Already satisfied planes are guarded on nongrazing motion, down to $10^{-8}$ in absolute dot product. A zero-support row cannot change the current step. The implementation can skip that row, so a fresh geometric test must reject any surviving violation.

For the scaled, unit-length working rows $Ry\ge h$, solve

$$
 \min_{\lambda\ge0}\ 
 \tfrac12\lambda^T(RPR^T+\mathrm{diag}(\epsilon))\lambda
       -\lambda^T(h-Ry_0),\qquad
 y=y_0+PR^T\lambda . \tag{8}
$$

This follows by eliminating $y$ in the weighted least-squares projection with linear hard equations, squared compliant residuals and quadratic slack costs. In particular, a positive multiplier at an exact dual solution permits $h_i-R_i y=\epsilon_i\lambda_i$. We use $10^{-8}$ for element rows and $0.015+0.0003/\ell_i^2$ for contact, where $\ell_i$ is the scaled row norm before normalization. The orientation guarantee comes from (4) with $\gamma_e=\min(0.008,0.3J_e)$, independently of dual accuracy. We compare every accepted determinant with a fresh oriented six-volume. A recorded step discrepancy above $2\times10^{-8}$ or a nonpositive determinant terminates the solve.

**Algorithm 1.** Recovery from a positive seed.

```text
Find near probes, actual intersections and closest tapered-segment witnesses.
For each allowed route, starting with the same seed and attachment mask
    Repeat for at most 30 triads
        Release any permitted blocked support and choose an orthonormal frame.
        For each direction in the frame
            Reassemble cell and region rows and compute the scaled predictor.
            Form the equality solution (7).
            Add violated inequalities and solve (8) up to 14 working-set rounds.
            Apply the capped scalar step (4) and verify (3).
            Advance all frozen plane gaps by their exact signed increments.
        Re-query the deformed triangles and measure motion, volumes and opening.
        Stop when the declared motion and geometric tolerances hold.
    Return a strict result or record the attempt and try the next allowed route.
Re-evaluate the saved endpoint independently, including budget-limited cases.
```

In the controlled lip study we start with vertical, lateral and anterior axes, refreshing witnesses before the first anterior step. Subsequent frames aim at the deepest violating normal or rotate independently when nearly clear. The stopping tests are maximum node motion below 0.003 mm, patch error below $10^{-7}$ percent, maximum clamped pair error below 0.08 mm, minimum detected gap above 0.006 mm, seam height above 0.005 mm and zero detected dental crossings. The strict-start test for a barrier is separate from the motion test.

The controlled restart order is anterior, posterior and nearest tusk exits. A failed route restores the initial mask and seed. When two opposed normals nearly cancel and clearance remains between $-0.5$ and 0 mm, a coupled correction can precede a restart. Its rows $[n_xH,n_yH,n_zH]$ target 0.016 mm with $10^{-5}$ dual regularization and a 1.2 mm nodal cap. We decompose this guide along a rotating frame and reimpose the determinant and equality rows one direction at a time. The full guide is never taken as a rank-one step. These policies were developed on the reported controlled poses.

**Cost.** Let $n$ denote nodes, $t$ tetrahedra, $f$ faces, $r$ equality rows and $a$ working inequalities. Cell assembly is $O(t)$ and the fixed probe stencil has $24f$ extra rows. Tree traversal depends on spatial overlap. A dense equality solve costs $O(nr^2+r^3)$ including formation. Up to 400 active rows, the dual stores an $a\times a$ matrix and can spend $O(a^3)$ per principal factorization. We try 24 principal pivots, then bounded L-BFGS on cycles. Above 400 rows, bounded L-BFGS applies the Schur product implicitly. Sparse predictor and full Newton factorization costs depend on fill. The experiments do not establish asymptotic scaling.

### 4.3. Competing solvers and interpretation

Let $u^*$ be the zero-clamped seam target of §5.1. For the controlled comparison, both iterative families add $500(\sum_P (v_P-v_P^0)^2/v_P^0+\|Ds-u^*\|_F^2)$ to (2). PD also adds $500\sum_i\min(g_i,0)^2$. For $A=FM^{1/2}=U_s\Sigma V_s^T$, the rotation $R_s=U_sV_s^T$ and lagged weight $W_s=V_s(I+\Sigma^{-1})V_s^T$ satisfy $(A-R_s)W_s=A-A^{-T}$. Projection onto the affine linearization $\operatorname{cof}(A):(Y-A)=1-J$ of $\det Y=1$ about $A$ with squared-distance weight $5\|\operatorname{cof}A\|_F^2$ reproduces $5(J-1)\operatorname{cof}A$ at that iterate. The nonlinear PD control thus matches the elastic gradient locally and reassembles its global system. The maximum recorded raw-start lip discrepancy was below $2.2\times10^{-9}$ relative.

Newton uses $-1000(g-0.08)^2\log(g/0.08)$ on $0<g<0.08$ mm and zero above. It clips the material Hessian spectrum at zero in the SVD basis, uses Gauss–Newton constraint curvature and eliminates the five dense patch corrections through a Schur solve. PD and Newton impose Armijo decrease and check the determinant cubic along general vector steps, including an interior minimum. Sampled Newton caps paths by point–arch sweeps, cone supports, seam heights or cylinder roots. Surface Newton uses six vertex–face and nine edge–edge candidates per triangle pair and one closest witness per near primitive pair. If a rigid convex primitive has support $h(n)$, each corner with slack $s_i=n^Tx_i-h(n)>0$ and closing velocity $n^T\Delta x_i<0$ contributes a bound $s_i/(-n^T\Delta x_i)$. With a 0.99 safety factor on limiting ratios, all three corners and hence their convex hull stay on the safe side during a step from separation. This conservative test can shorten useful steps.

For force diagnostics we remove the current patch and seam row spaces from the free gradient. A constrained equilibrium would instead require multipliers satisfying stationarity, unilateral signs and complementarity for all active contacts. The projected residual retains unknown unilateral reactions. Neither this norm nor small positional updates establish equilibrium.


## 5. Controlled experiments

### 5.1. What the contact test measures

We evaluated pucker, snarl and smile on five anatomies (Human, Elf, Orc 15, Orc 17 and Orc 19). Each case contains 1,439 material nodes, 5,338 tetrahedra, five volume regions, 754 embedded skin vertices, 1,388 skin triangles and 51 upper–lower lip pairs. The 15 cases share topology. The mapped reference initially has one to four nonpositive cells per anatomy. Before defining $V_e$, the common initializer projects these nodes toward a determinant ratio of 0.06 relative to the open template, with a backtrack toward that positive template if a star remains trapped. Thus all comparisons use the same corrected reference per case. They are repeated geometric tests on a development set, with no claim of population-level inference.

For each case we require $\min_e J_e>0$, maximum absolute regional volume error below 1%, maximum sampled penetration below 0.15 mm and mean Euclidean opening-vector error at most 1 mm. The original contact test uses skin vertices, triangle centroids and vertical lip-pair order. The expanded test adds 21 strictly interior barycentric eighth-grid points and three edge midpoints per triangle, giving 33,312 further evaluations per case or 499,680 per lip method. Shared edges are counted per face. The solver sees these samples. The independent **face test** counts proper skin–dental triangle crossings and any negative minimum gap between a skin triangle and a tapered tusk. It checks spatial gaps at the endpoint. Neither coplanar contact nor a collision between frames is excluded by this test.

We report both authored and noncrossing opening targets. For target vector $t_i$ and measured vector $u_i$, the order tolerance requires $u_{iy}>-0.15$ mm. Hence

$$
\frac{1}{51}\sum_i\lVert u_i-t_i\rVert_2
\;\ge\;\frac{1}{51}\sum_i\max(0,-0.15-t_{iy}).
$$

The right side is 7.52, 6.53 and 7.57 mm on the three Orc puckers in identifier order. Even an exact optimizer can therefore pass at most 12 of 15 cases jointly with the authored targets. For the second score we replace only $t_{iy}$ by $\max(t_{iy},0)$ before solving. This is the closest ordered target in the pair model. The witness solver aims for at least 0.035 mm of height to initialize a strict barrier. We still score against the zero clamp.

### 5.2. Six-way ablation

**Table 1.** Original contact test. Inversions are totals over 80,070 cell instances per row. Other columns count cases out of 15. Joint requires all four criteria with the indicated opening target.

| Method | Inversions | Volume | Contact | Authored opening | Clamped opening | Joint authored | Joint clamped |
|---|---:|---:|---:|---:|---:|---:|---:|
| A · Penalty | 1,514 | 0 | 1 | 12 | 9 | 0 | 0 |
| B · Penalty with relaxed anchors | 391 | 0 | 1 | 12 | 9 | 0 | 0 |
| C · Directional volume | 0 | 15 | 2 | 10 | 8 | 2 | 2 |
| D · C with contact | 0 | 15 | 12 | 5 | 6 | 5 | 6 |
| E · C with ring activation | 0 | 15 | 2 | 10 | 8 | 2 | 2 |
| F · Accelerated active projection | 0 | 15 | 15 | 12 | 15 | 12 | 15 |

A and B start from the pins, using 24 coordinate sweeps with a 0.34 diagonal step factor, the same tethers and cell energy $V_e[\|F_e-I\|_F^2/2+3(J_e-1)^2]$. B includes releases from both the anchor cover and subsequent untangling. C–E switch to the positive-domain energy (2), share a positive start obtained from B or the continuation seed, and use 12 directional sweeps. The comparison to B changes both the energy and initialization. Adding contact to C improved contact passes from 2 to 12 while reducing authored opening passes from 10 to 5. Ring activation alone left both counts unchanged. F changes the predictor, projection and treatment of opening together. F uses vertices and centroids, the zero-clamped target, safe overrelaxation up to 1.65 once the patch debt has closed numerically, and a fresh mixed-frame motion check. It reached the authored joint ceiling in 3–8 sweeps, with worst final motion 0.00194 mm or less. All 15 F endpoints passed the local equality-tangent span test. The normalized stacked patch map had rank 15, minimum singular value at least 0.427 and maximum absolute right-inverse residual $2.00\times10^{-15}$ or less. This certificate concerns directions at those endpoints. The expanded contact test still failed on 12 cases.

### 5.3. Seven lip methods under a common evaluator

The comparison contains $7\times15=105$ lip endpoints and $5\times2=10$ non-lip endpoints. F reuses the 15 states from Table 1. We joined the primary and supplementary surface-Newton records by case and start archive hash, verified the corresponding state archive hashes, and recomputed the tables from per-case scores. The 115 endpoints do not constitute 115 independent trials.

The matched lip arms share the elastic law, pose tethers, final free mask and endpoint evaluator. Weighted local/global projective dynamics (PD) uses a reassembled system, squared contact penalties and 20 iterations. Seeded PD receives the final release mask without paying for its discovery. Warm PD, both 10-step barrier Newton arms and the hybrid begin from the same strict witness pose. The hybrid takes two sampled-barrier Newton steps and reprojects. The surface Newton control replaces sample barriers with primitive-pair barriers and conservative supporting-plane path bounds. This also changes the effective weighting of contact. Both Newton controls implement IPC-style rigid-obstacle barriers. The numbers do not measure an external IPC library.

**Table 2.** Lip feasibility. All seven methods had zero inverted endpoint cells. $J$ is the minimum, patch is the worst absolute percentage error, and depth is the worst extra-probe penetration in mm. Dense counts passes on the extra probes alone. Joint uses all samples and clamped opening. Full adds the face test to Joint. Dental counts crossing triangle pairs, and tusk is the worst whole-triangle overlap in mm.

| Method | Min $J$ | Patch (%) | Depth | Dense | Authored opening | Joint | Full | Dental | Tusk |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| F | 0.02797 | 5.88e−13 | 3.640 | 3 | 12 | 3 | 3 | 836 | 4.513 |
| PD | 3.01e−5 | 10.638 | 4.484 | 4 | 12 | 3 | 2 | 782 | 4.576 |
| Warm PD | 1.18e−4 | 0.524 | 0.564 | 9 | 12 | 9 | 3 | 436 | 0.752 |
| Sampled Newton | 1.07e−4 | 0.825 | 0 | 15 | 11 | 15 | 3 | 155 | 1.052 |
| Surface Newton | 8.22e−4 | 0.289 | 0 | 15 | 11 | 15 | 15 | 0 | 0 |
| Witness | 0.02400 | 5.55e−13 | 0 | 15 | 11 | 15 | 15 | 0 | 0 |
| Hybrid | 0.02397 | 5.00e−13 | 0 | 15 | 11 | 15 | 15 | 0 | 0 |

The most informative counterexample is sampled Newton. Every probe passed, yet the face test exposed 155 crossing dental pairs and a maximum tusk overlap of 1.052 mm. Surface Newton, witness projection and the hybrid passed both tests on all 15 cases. Witness projection's worst clamped mean opening error was 0.035001 mm or less. The fourth authored miss was Orc 17 smile, where F measured 0.980 mm and the witness solver measured 1.011 mm.

**Table 3.** Lip trade-offs. Energy $E$ includes pose tethers and excludes solver penalties. $g_f$ is the free elastic gradient and $P_T$ removes linearized region and seam reactions. These benchmark-unit norms still contain unilateral contact reactions. RMS is the skin position error from the posed target in mm. Reversals total triangles whose oriented area vector has negative dot product with that target's vector. All other entries are medians over 15 cases.

| Method | $E$ | $\lVert g_f\rVert_2$ | $\lVert P_Tg_f\rVert_2$ | RMS | Reversals | Elapsed (s) |
|---|---:|---:|---:|---:|---:|---:|
| F | 51,932 | 2,466 | 2,127 | 1.559 | 519 | 0.525 |
| PD | 36,431 | 3,426 | 2,939 | 1.192 | 200 | 1.772 |
| Warm PD | 42,800 | 2,559 | 2,462 | 1.992 | 613 | 2.838 |
| Sampled Newton | 38,369 | 1,288 | 1,225 | 1.603 | 466 | 3.615 |
| Surface Newton | 48,881 | 2,149 | 1,930 | 1.931 | 633 | 3.080 |
| Witness | 56,431 | 2,723 | 2,501 | 2.119 | 730 | 1.100 |
| Hybrid | 45,279 | 2,087 | 1,878 | 1.965 | 672 | 1.968 |

![Joint and face tests and paired energy reductions on all 15 poses](r1_matched_tradeoffs.webp)

**Figure 2.** Each mark represents one method on one pose. A diamond means the method met all sampled and volumetric criteria but failed on a whole triangle. Sampled and Surface denote the two Newton controls. The bars show $100(1-E_{\mathrm{first}}/E_{\mathrm{second}})$ by pose, with different scales for the two comparisons. Negative bars indicate that surface Newton cost more elastic energy than the hybrid on that pose.

**Paired comparisons.** The hybrid reduced energy and both gradient norms relative to its starting projection in every case. The median paired energy reduction was 7.61%. Relative to the hybrid, surface Newton had lower energy in 13 cases, lower free-gradient norm in 13 and both in 12. The median of $100(1-E_{\mathrm{surface}}/E_{\mathrm{hybrid}})$ was 5.65%. Ratios of the separate medians in Table 3 would reverse the apparent energy ordering.

**Pareto analysis.** For each pose we retained the methods passing Full and minimized two quantities, elastic energy and maximum absolute patch error. We treated errors below $10^{-9}$ percent as tied at zero. A method is nondominated if no retained alternative is at least as good in both quantities and strictly better in one. The hybrid was nondominated in 15 cases, surface Newton in 12 and sampled Newton in three. No other method was nondominated. These counts were unchanged for numerical tie thresholds from $10^{-10}$ to $10^{-6}$ percent. This post hoc comparison excludes runtime, surface appearance and force. It rewards regional accuracy even within the 1% gate.

**Cost and failure modes.** One shared arm64 Mac CPU core supplied the elapsed observations. The matched solver clocks exclude setup, external scoring and serialization. The four warm arms include the measured strict initialization cost once each. F's historical clock includes case construction, in-loop diagnostics and the fresh direction check, excluding mesh loading and control generation. All lip PD and Newton controls reached their budgets. The witness solver used 4–83 triads including retries (median 13), taking 0.107–9.108 s. The posterior restart and coupled predictor were developed on Orc 15 and Orc 17 smiles, respectively. The initial cold penalty hybrid pilot timed out and was excluded. Final motion exceeded 0.003 mm on Orc 19 pucker for projection (0.00761 mm) and Orc 17 smile for the hybrid (0.203 mm). Endpoint feasibility therefore survived two incomplete motion tests. These budgets and clocks support neither equal-time ranking nor a general convergence rate.

The original masks contained 6,150 held node instances. The cover released 137, untangling released another 1,319 and the contact stage released two more. All 1,458 moved relative to the stored seed in witness projection, with a maximum held displacement of 11.826 mm. The remaining fixed nodes were unchanged. Reversed normals increased from 519 to 730 relative to F, then fell to 672 with the hybrid. This angular diagnostic is sensitive to large rotations even when every volumetric cell remains positive.

### 5.4. Transfer to a compressed pad and a pre-bent beam

All five methods start from the same strictly clear seed per fixture. The hybrid here takes its two Newton steps from that seed. Both meshes use isotropic material, five regions, rest tethers and a fixed cylindrical obstacle. For the pad and beam respectively, $w_a=0.01m_a$ and $0.001m_a$. The cylinder axes parallel $z$, with $(x,y,r)=(0,11,5.8)$ and $(24,0,7)$ in mm. The solver uses the 24 extra samples per triangle. An independent check projects each triangle into the plane normal to the cylinder axis and minimizes distance to the axis over its interior and edges.

**Table 4.** All ten endpoints preserved fixed nodes and had positive cells. Gap is the signed minimum over the entire surface in mm. Negative values indicate overlap. The columns for energy, norms and elapsed seconds follow Table 3.

| Fixture | Method | Min $J$ | Patch (%) | Gap (mm) | $E$ | $\lVert g_f\rVert_2$ | $\lVert P_Tg_f\rVert_2$ | s |
|---|---|---:|---:|---:|---:|---:|---:|---:|
| Pad | PD | 0.658 | 0.0593 | −0.00226 | 159 | 20.6 | 20.5 | 0.735 |
| Pad | Sampled Newton | 0.760 | 0.0516 | 0.06997 | 165 | 20.6 | 20.6 | 0.874 |
| Pad | Surface Newton | 0.716 | 6.483 | 0.01062 | 149 | 22.2 | 20.0 | 0.718 |
| Pad | Witness | 0.02781 | 3.89e−13 | 0.04159 | 1,085 | 331 | 330 | 0.145 |
| Pad | Hybrid | 0.278 | 4.44e−13 | 0.04178 | 1,145 | 156 | 134 | 0.356 |
| Beam | PD | 0.935 | 0.00563 | −0.00177 | 128 | 3.85 | 3.76 | 0.726 |
| Beam | Sampled Newton | 0.911 | 0.875 | 0.07336 | 111 | 8.78 | 8.39 | 1.395 |
| Beam | Surface Newton | 0.913 | 0.832 | 0.05943 | 109 | 8.33 | 7.95 | 0.903 |
| Beam | Witness | 0.02459 | 2.70e−12 | 0.03642 | 2,638 | 616 | 612 | 0.353 |
| Beam | Hybrid | 0.870 | 2.68e−12 | 0.09416 | 160 | 22.3 | 21.8 | 0.339 |

The base-clamped 8 mm finger pad contains 4,200 tetrahedra and 23,040 extra samples. Its seed prescribes vertical compression only. Projection indented the center 2.86 mm and increased width 5.56 mm, compared with 1.20 mm of widening for PD. The large width change accompanies high energy. The pad hybrid had higher energy than direct projection, and surface Newton missed the 1% regional target.

The 36 mm cantilever contains 4,320 tetrahedra and 28,224 extra samples. The root is fixed and the seed already turns through approximately 89.7°. Projection moved a node by up to 7.18 mm from that branch, giving a mean tip drop of 18.22 mm and a 77.7° end rotation relative to rest. Its energy was about 24 times the surface Newton value. Both fixtures show how exact regional volume can coexist with severe local compression. Only PD produced nonzero extra-probe depths, 0.00155 mm on the pad and 0.00110 mm on the beam.

**Numerical checks.** Across the 115 archived endpoints, direct element sums and one complex-step directional derivative per state differed from the assembled evaluations by at most $4.39\times10^{-13}$ and $1.62\times10^{-11}$, respectively, scaled by the larger of one and the absolute reference value. The original and accelerated scorers agreed to $2.35\times10^{-14}$ mm on the 90 primary lip records. The supplemental surface arm also passed the original test. The maximum determinant-affinity discrepancy recorded in lip witness projection, including retries, was $4.97\times10^{-12}$ or less. Two constructed path tests capped a step at 0.323871 before a determinant zero at $1/3$, and at 0.495 before a face crossing at $1/2$. These checks exercise the comparator guards. They provide no temporal collision guarantee for recovery from an intersecting seed.

## 6. Transfer to the partner Run 6 archive

### 6.1. Reconstruction and comparison protocol

The second study uses the actual final volume iterates captured at the partner solver's **e22** save call. Human, Elf and Orcs 1, 2 and 3 each perform pucker, snarl at 1.5 strength and face compression. The archive has no smile and no Orc 17. The two studies share carrier geometry, while the anatomy selections, boundary conditions, obstacle models, seam definitions and solver domains differ. We count the archive's 15 inputs, 15 prior repairs and 30 new endpoints separately from the 115 records above.

We verified the captured source digest against the partner code, matched the mesh digest and tetrahedron ordering, and compared the reconstructed surface with the stored skin archive. The capture retains the interior state that cannot be reconstructed uniquely from the skin. Every pose uses 12,944 nodes and the original selection $V_e>10^{-3}$ mm³, leaving 63,184–63,850 tetrahedra per pose. All orientation counts use this retained list. The five integration regions partition the block. In the closed template, label each cell center by the closer upper or lower lip vertex, override lateral centers beyond $x=\pm19$ mm by left and right regions, then assign any center more than 9 mm from the lips to a peripheral region. These labels agree with the controlled mesh on its cell subset. A sixth, overlapping integral uses the original e22 cells incident to a free node and having activation above 0.99. We freeze this subset before any release. The drawing map for the 2,117 embedded skin points is $s=P_1+T(x-N_1)$, with $P_1$ the copied skin and $N_1$ the copied material pose. The rest of the head remains at its copied positions.

**Positive seed.** We rerun the prior point repair on each incoming volume. It preserves the 84 unmasked pair vectors unless their mean error $e_0$ exceeds 0.45 mm, in which case it requests the fraction $1-0.45/e_0$ of each vector discrepancy toward the scaled target. It adds constraints for eligible dental samples deeper than 0.10 mm, including face centers. Local L-BFGS minimizes squared volume deficits on the affected stars. The allowable neighborhood expands for unresolved defects, beginning with a high-cofactor pin on a blocked star. This procedure uses neither the controlled anchor cost nor its approximation bound. Directional updates then close the six integrals. Casewise agreement with the archived point repair is recorded separately.

**Contact transfer.** We apply the active-set solve to the union of all fully loose faces and the fixed 1,388 lip faces, including fixed-grid triangles incident to gum attachments. The original loose vertices are also retained. The search reuses the earlier proximity kernels and bounded dual. We replace the controlled five-row Schur block by six exact sums. An SVD of the mobile, scaled opening operator at relative tolerance $10^{-11}$ turns the 84 seed vectors into independent hard rows. The current displacement from the seed supplies the right side, so a Newton proposal can be retracted onto the same affine seam. We start from the seed without a new elastic predictor. For a near or penetrating row with gap below 0.008 mm and total absolute free weight below 0.45, we allow its largest absolute coefficient to release a held non-edge node. This data-dependent heuristic prevents small interpolation weights demanding large displacements. Its cost is measured in changed pins.

The search uses a short-band hierarchy for the extra grid and the partner's winding query for retained sites, vertices and centers. Crossing and segment-minimum rows enter from the first triad. We use a 0.045 mm margin and up to 30 triads, checking motion below 0.003 mm, all six relative errors below $10^{-8}$ percent and a searched gap above 0.006 mm. Excess motion is recorded separately from geometric failure. These stopping quantities are internal diagnostics. All figures and tables use a fresh score of saved positions.

**Hybrid.** Starting at the strict witness pose, we take two iterations of the same sampled projected-Newton solver with $M=I$, reference $R_0$ and a tether to the incoming e22 nodes. We cap each proposed step by 0.08 mm of maximum drawn motion before the step safety factor. The Newton merit includes the five disjoint patch penalties, seam and sampled barriers. We restore all six integrals and the seed seam by projection with no more releases. This isotropic objective is a refinement surrogate. It does not reproduce e22's active ADMM shape targets.

### 6.2. Where contact is measured

The original e22 evaluator uses vertices free of bone support with at least one mobile embedding node, plus triangles whose three vertices qualify. It exempts sites already inside the corresponding arch at rest. We retain that score, including the native lip-in-lip heuristic, and add the following tests without rest exemptions.

- **Fixed patch.** Map the 1,388 control triangles back to global vertex IDs. Reuse their 33,312 probes per pose, including restricted skin. Test every triangle for proper intersections with both arches.
- **Loose surface.** Retain the original loose mask, independent of all new releases. Test all its complete triangles at the same 24 locations per face and intersect them with both arches. This mask and the fixed patch overlap. Their counts cannot be added as independent observations.
- **Entire sheet.** Check both arches against all 24,820 skin and mouth-lining faces, including the gum interface and triangles beyond the simulated block. Count one proper crossing per triangle pair by testing edges in both directions. The determinant cutoff is $10^{-11}$ and the interior barycentric and segment-parameter tolerance is $10^{-8}$.

Each Orc has two curved tusks, each represented by 25 axis points with varying radii and the partner's lower-jaw transform. We respect the original root exclusion by starting at index 4. The native test evaluates radius at the closest centerline parameter. For the separate whole-triangle test we apply (6) to all 40 exposed segments across both tusks. Minimization includes the native parameter as a candidate, so a negative native gap implies a negative minimum. The converse can fail. Conservative bounding boxes remove distant pairs. We also check unchanged rigid geometry directly.

![Partner Run 6 shaded triptychs with matched sagittal contours and numerical scores](r1_partner_visual_proof.webp)

**Figure 3.** Incoming e22, prior point repair and transferred witness projection. The first two rows show interior orientation changes with small visible differences. On Orc 2 snarl the fixed patch has 80 crossing dental pairs after point repair and zero after projection. The red segment at $x=-8.51$ mm identifies the prior penetration. Tusks already clear the incoming sheet by 1.933 mm in this example. Witness clearance is 1.926 mm. Cyan marks tested skin in section, gray marks other skin, gold marks rigid anatomy and red marks intervals of tested contours inside the displayed solids. Each plane passes through the prior method's deepest extra probe, or the midline if clear. Section meshes illustrate the result. The independent score uses the analytic segment envelopes.

### 6.3. Results on all 15 cases

**Table 5.** Outcomes on all 15 Run 6 poses. The first two columns are the incoming states and prior point repairs. Counts of inverted cells, negative probe values, crossing pairs, reversed normals and changed pins are cohort sums. Errors and displacements are maxima over poses. Exact means all six regional residuals below $10^{-8}$ percent. The native score includes the partner lip test.

| Measurement | Incoming e22 | Point repair | Witness | Hybrid |
|---|---:|---:|---:|---:|
| Nonpositive cells | 294 | 0 | 0 | 0 |
| Minimum $J$ | -11.13 | 0.009593 | 0.02370 | 0.02516 |
| Exact poses | 0 | 15 | 15 | 15 |
| Worst of five patches (%) | 5.391 | 1.310e-12 | 4.452e-12 | 3.864e-12 |
| Hot subset error (%) | 1.744 | 1.210e-12 | 3.997e-13 | 8.438e-13 |
| Native passes below 0.15 mm | 12 | 15 | 15 | 15 |
| Native depth (mm) | 1.0223 | 0.1205 | 0.1205 | 0.1098 |
| Fixed probe passes below 0.15 mm | 12 | 12 | 15 | 15 |
| Fixed probe depth (mm) | 0.8978 | 0.8975 | 0.0000 | 0.0000 |
| Fixed probes inside | 99 | 104 | 0 | 0 |
| Loose probe depth (mm) | 0.0000 | 0.0000 | 0.0000 | 0.0000 |
| Fixed-patch dental pairs | 208 | 208 | 0 | 0 |
| Loose dental pairs | 3 | 0 | 0 | 0 |
| Entire-sheet dental pairs | 8261 | 8288 | 8262 | 8241 |
| Entire-sheet tusk overlaps | 0 | 0 | 0 | 0 |
| Mean opening drift (mm) | 0.0000 | 0.0782 | 0.0782 | 0.0782 |
| Mean opening error (mm) | 0.5282 | 0.4500 | 0.4500 | 0.4500 |
| Outer normals reversed vs. rest | 137 | 140 | 140 | 142 |
| Held nodes moved | 0 | 96 | 123 | 123 |
| Largest held motion (mm) | 0.000 | 5.398 | 5.398 | 5.398 |
| Largest skin motion (mm) | 0.000 | 8.978 | 8.977 | 8.819 |

**Volume and opening.** The 15 captures agree with the skin archive to a worst vertex discrepancy of $1.70\times10^{-5}$ mm. Rerunning the prior bridge reproduced all 15 stored node fields exactly. The bridge accounts for the change from 294 nonpositive cells in 954,864 cell instances to zero. Both new arms preserve that result and increase the cohort minimum $J$. The largest observed discrepancy in (3) over the two projection stages was $1.12\times10^{-11}$. The maximum mean drift over the 84 pairs was 0.07822 mm, occurring on Human snarl. The largest individual pair change was 0.31911 mm. Both mean drift and mean discrepancy to the anatomical target passed 0.5 mm for all 15 poses.

**Which test found what?** There were 499,680 fixed extra probes and 1,383,984 loose extra probes per method. The loose probes never registered penetration. On incoming Orc 1 snarl, three lower-arch pairs crossed despite both grids reading zero. The point repair removed those three pairs. On Orc 2 pucker its fixed-patch count rose from 64 to 67, explaining the unchanged aggregate of 208. All 208 remaining pairs after point repair occurred on Orc 2 (61 compression, 67 pucker, 80 snarl). Both new arms cleared all of them. Even applying the rest mask to the fixed probes left two prior-repair failures, with a maximum of 0.319 mm. No new endpoint had a negative rigid gap on either grid. The largest residual in the native score, 0.121 mm on Elf pucker after projection, came from the lip-in-lip heuristic.

**Limits of the contact domain.** The full skin and lining had 7,707 proper dental pairs at rest across the 15 pose instances, counting repeated anatomy once per pose. There were 216 even in the fixed patch at rest. The new methods passed the fixed-patch and loose-face checks in every case, while **zero of 15** passed the whole-sheet dental test. The remaining crossings lie outside the two scored lip domains, and the entire-sheet count after projection is one greater than on input. Counts need not track the same primitive pairs between poses.

A lower bound separates a boundary-condition conflict from search failure. Mark a skin vertex immobile if its embedding has no nonzero coefficient on a free node, including vertices outside the simulated block. If all three vertices of a face are immobile, its entire image is invariant under every legal update for that mask. Since dental positions are fixed too, every proper crossing on this subset persists. Using the post-seed pin positions and the final allowed releases, we counted **2,100 such crossing pairs across all 15 poses**, with at least one in every pose. More iterations under this mask cannot clear the entire sheet. This argument makes no claim about attainability for the remaining pairs.

**Tusks and lateral motion.** The minimum exposed tusk gap across the nine Orc cases was 0.1462 mm on input, 0.1473 mm after point repair, 0.1514 mm after witness projection and 0.1415 mm after the hybrid. The archive therefore tests preservation of separation. The controlled Orc 17 snarl in Figure 1 tests recovery from overlap. For each exterior lip vertex we measured $(x_{\rm out}-x_{\rm ref})\operatorname{sign}(x_{\rm ref})$ using the lateral coordinate and the posed reference in the controlled set or incoming reference in Run 6. Across 290 controlled Orc 17 snarl sites the witness median was 0.325 mm outward, the 95th percentile 5.627 mm and the maximum 14.232 mm. Overall width increased by 4.816 mm. The Run 6 Orc 2 snarl maximum was only 0.118 mm and its median was approximately zero. These are displacements. A natural-looking bulge cannot be inferred from the large controlled outliers or the small partner changes.

**Boundary cost.** Fourteen incoming inverted cells across ten cases had all four nodes fixed. The point repair moved 96 originally held node instances. Contact released nine additional gum nodes on each Orc 2 pose for a total of 123 moved and 85,284 unchanged out of 85,407 held instances in each new arm. Nine changes involved edge nodes, all inherited. No rigid geometry moved. The maximum skin displacement occurred on Elf pucker. Surface reversals rose from 137 to 140 with projection and 142 with the hybrid. These costs preclude interpreting the results as preservation of every attachment or an overall improvement in skin quality.

**Refinement and elapsed cost.** The first witness correction used one to five triads. All 15 two-step Newton solves completed, followed by two triads per case. Every final motion test passed. The hybrid reduced the surrogate energy in all 15 paired comparisons, with median paired reduction 6.93%. Median energies were 25,487 and 23,722. Inclusive of the recomputed point repair, median one-core elapsed times were 3.976 s for projection (0.595–36.412 s) and 19.062 s for the hybrid (7.210–82.211 s). These exclude capture, setup, audit and serialization. The dispersion reflects a shared host as well as different cases. These timings do not establish an equal-budget ranking.

## 7. Limitations and implications

**Stationarity and mechanics.** The strongest result is a positive, regionally volume-preserving position with measured clearance on specified faces. A projection can have small final motion while carrying a large residual force. We have no joint unilateral KKT test, calibrated stresses, frictional tractions or validated pressure response. Individual cells can lose most of their volume. The beam inherits its bent branch. The pad's excessive widening warns against equating every visible bulge with tissue realism.

**Spatial and temporal scope.** The scalar bound protects each accepted directional material segment after untangling. The seed recovery itself can start inside out. Contact recovery can move through an obstacle, and the face test has finite tolerances. There is no proof of continuous-time collision detection, global injectivity, absence of lip self-collision, or correct classification on arbitrary open dental meshes. A margin in the numerical problem need not survive off-grid. The entire-sheet counterexample persists even when both selected surfaces pass.

**Attachment and appearance.** Releasing pins alters the boundary-value problem. The static cover only addresses one necessary condition. A production model would need explicit decisions on which gum contacts are anatomical attachments, which should slide and which must separate. The exterior area-vector tests differ between studies. The controlled count compares with the posed target, the partner count with rest. Neither defines a topological inversion of a free surface in three dimensions. Transition creases, sharp lateral protrusions, and actual facial appearance require independent assessment. We have no blinded perceptual study.

**Evaluation.** All five controlled identities share topology. The restart rules were tuned on this cohort. The larger transfer shares the underlying carrier and was inspected during development. The two synthetic fixtures are single examples. We did not test mesh refinement, independent anatomies, dynamic time-step convergence or equal-time optimization. A shared CPU host, a historical method with a different timing boundary, warm starts, and different effective barrier quadratures limit performance comparisons. A fairer mechanics study would fix both compute budgets and initial conditions, refine the surface and certify the full complementarity residual.

## 8. Conclusion

The useful property of a common direction is that one sparse matrix predicts the **finite** change of every determinant. This allows exact regional equations to coexist with elementwise bounds while contact points migrate across an embedded surface. The controlled and archive studies show two distinct ways a contact claim can fail. A sampled solver can miss the interior of a triangle, and an entire set of tested triangles can omit the actual collision. Publishing the face domain, remaining crossings and pin changes is therefore as important as reporting the volume residual.

## Reproducibility and availability

The [artifact report](REPORT.md) links the [case ledger](run6_endpoints.csv), [joined metrics](metrics_lane_19.json), [experiment contract](PROTOCOL.md) and [reproduction instructions](PARTNER_HANDOFF_V2.md). The controlled results were recomputed from archived endpoint scores after checking 64 state and input archives and both source metrics files. The partner results were solved and scored anew. All quantities use millimetres and binary64 host arithmetic except the partner's single-precision Warp geometry kernels and stored source data. Mesh-dependent reproduction requires the original local assets and predecessor archives. The release does not include a claim of public data availability.

## References

Bouaziz, S., Martin, S., Liu, T., Kavan, L., and Pauly, M. 2014. [Projective Dynamics: Fusing Constraint Projections for Fast Simulation](https://doi.org/10.1145/2601097.2601116). *ACM Transactions on Graphics* 33(4), Article 154.

Chvátal, V. 1979. [A Greedy Heuristic for the Set-Covering Problem](https://doi.org/10.1287/moor.4.3.233). *Mathematics of Operations Research* 4(3), 233–235.

Irving, G., Teran, J., and Fedkiw, R. 2004. [Invertible Finite Elements for Robust Simulation of Large Deformation](https://www.math.ucdavis.edu/~jteran/papers/ITF04.pdf). *Symposium on Computer Animation*.

Irving, G., Schroeder, C., and Fedkiw, R. 2007. [Volume Conserving Finite Element Simulations of Deformable Models](https://physbam.stanford.edu/papers/stanford2007-01.pdf). *ACM Transactions on Graphics* 26(3).

Li, M., Ferguson, Z., Schneider, T., Langlois, T., Zorin, D., Panozzo, D., Jiang, C., and Kaufman, D. M. 2020. [Incremental Potential Contact: Intersection- and Inversion-Free, Large-Deformation Dynamics](https://doi.org/10.1145/3386569.3392425). *ACM Transactions on Graphics* 39(4), Article 49.

Macklin, M., Müller, M., and Chentanez, N. 2016. [XPBD: Position-Based Simulation of Compliant Constrained Dynamics](https://doi.org/10.1145/2994258.2994272). *Motion in Games*, 49–54.

Rohmer, D., Hahmann, S., and Cani, M.-P. 2009. [Exact Volume Preserving Skinning with Shape Control](https://imagecomputing.net/old_storage/old_website2/publications/2009_sca_skinning/index.html). *Symposium on Computer Animation*.

Sheen, S. H., Larionov, E., and Pai, D. K. 2021. [Volume Preserving Simulation of Soft Tissue with Skin](https://doi.org/10.1145/3480143). *Proceedings of the ACM on Computer Graphics and Interactive Techniques* 4(3), Article 32.

Sifakis, E., Neverov, I., and Fedkiw, R. 2005. [Automatic Determination of Facial Muscle Activations from Sparse Motion Capture Marker Data](https://pages.cs.wisc.edu/~sifakis/papers/activations_siggraph_2005.pdf). *ACM Transactions on Graphics* 24(3).
