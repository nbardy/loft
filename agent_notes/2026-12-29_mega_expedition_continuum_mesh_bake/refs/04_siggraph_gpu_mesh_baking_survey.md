# Reference Survey 04: SIGGRAPH / EGSR / JCGT GPU Mesh Baking, SDF Extraction & Foliage AA

> **Target constraint:** Deterministic WGSL `@compute on load` passes — **zero atomics, zero workgroup shared-memory races**, or strictly fixed-slot / exclusive-prefix-sum allocation so baked vertex, index, and texture-pyramid buffers are bit-reproducible across invocations.

---

## 0. Shared GPU Allocation Pattern (Zero-Atomics Deterministic Emission)

Dynamic `atomicAdd` append buffers serialize writes and break cross-run vertex ordering. Replace them with either:
1. **Fixed-slot worst-case addressing** (single pass): grid cell / edge / branch ring writes to a closed-form slot `idx(x, y, z, slot)`; inactive slots write degenerate `(0,0,0)` triangles or a sentinel `0u` flag.
2. **Three-pass exclusive prefix-sum compaction** (zero atomics):
   - *Pass 1 (Classify):* thread `i` writes `count[i] ∈ {0, 1, k}` independently.
   - *Pass 2 (Scan):* multi-dispatch disjoint-write Blelloch/tree exclusive scan computes `offset[i] = Σ_{j<i} count[j]`.
   - *Pass 3 (Emit):* thread `i` writes directly to `[offset[i], offset[i] + count[i])`.

---

## 1. SDF Surface Extraction & Adaptive Displacement for Karst Overhangs

Standard 2.5D heightfields ($z = f(x,y)$) fail on caves, arches, and limestone overhangs (*Paris et al., SIGGRAPH Asia, "Terrain Amplification with Implicit 3D Features"*). A volumetric SDF baked into a dual mesh supports arbitrary overhang topology, followed by bounded normal-aligned displacement.

### 1.1 Constrained Elastic & Naive Surface Nets
*References: Frisken Gibson (1998); Lysenko (2012); Frisken, JCGT 11(1), 2022 (multi-label sharp boundaries).*

- **Active cell & edge zero-crossing:** cell $c$ is active iff corner sign mask $m \notin \{0, 255\}$. For each sign-changing edge $(a,b)$ with SDF samples $s_a, s_b$:
  $$t = \frac{-s_a}{s_b - s_a} \in [0,1], \qquad \mathbf{p}_e = (1 - t)\mathbf{x}_a + t\mathbf{x}_b$$
- **Initial placement (Naive Surface Nets):**
  $$\mathbf{v}_c^{(0)} = \frac{1}{|E_c|} \sum_{e \in E_c} \mathbf{p}_e$$
- **Constrained Elastic relaxation (double-buffered ping-pong, zero atomics):**
  $$\mathbf{v}_c^{(k+1)} = \operatorname{clamp}_{\mathcal{B}_c}\!\left(\mathbf{v}_c^{(k)} + \omega\!\left(\frac{1}{|\mathcal{N}(c)|}\sum_{j \in \mathcal{N}(c)} \mathbf{v}_j^{(k)} - \mathbf{v}_c^{(k)}\right)\right)$$
  where $\mathcal{B}_c$ is the cell AABB and $\mathcal{N}(c)$ are the edge-adjacent active dual cells. Ping-ponging `v_in -> v_out` guarantees strict determinism; 2–4 iterations remove stair-stepping while bounding geometric error to $\le \frac{\sqrt{3}}{2}\Delta x$.
- **Topology:** each interior sign-changing grid edge emits **exactly one** quad connecting its 4 incident cells (fixed slot `edge_slot(x, y, z, axis)`), oriented by the sign of $s_a$.
- **Multi-label extension (Frisken, JCGT 2022):** generalizes sign tests to indexed material label maps (rock / moss / travertine / water), keeping multi-material karst strata boundaries sharp and crack-free.

### 1.2 Dual Contouring with Numerically Stable QEF
*References: Ju, Losasso, Schaefer & Warren, SIGGRAPH 2002; Schaefer & Warren follow-up notes.*

- **Hermite data** on each sign-changing edge $i \in E_c$: $(\mathbf{p}_i, \mathbf{n}_i)$ with $\mathbf{n}_i = \nabla f(\mathbf{p}_i)/\|\nabla f(\mathbf{p}_i)\|$.
- **Quadratic Error Function (QEF)** centered at the mass point $\bar{\mathbf{p}} = \frac{1}{|E_c|}\sum_i \mathbf{p}_i$ with $\mathbf{y} = \mathbf{x} - \bar{\mathbf{p}}$:
  $$E_c(\mathbf{y}) = \sum_{i \in E_c} \bigl(\mathbf{n}_i^\top (\mathbf{y} - (\mathbf{p}_i - \bar{\mathbf{p}}))\bigr)^2 = \|\mathbf{A}\mathbf{y} - \mathbf{b}\|_2^2$$
- **Closed-form ridge-regularized solve** (fast, branch-light WGSL; squares condition number so add $\lambda$ bias toward $\bar{\mathbf{p}}$):
  $$(\mathbf{A}^\top \mathbf{A} + \lambda \mathbf{I}_3)\,\mathbf{y} = \mathbf{A}^\top \mathbf{b}, \qquad \mathbf{x}^* = \operatorname{clamp}_{\mathcal{B}_c}(\bar{\mathbf{p}} + \mathbf{y})$$
- **Preferred stable solve (Givens QR + truncated SVD):** accumulate each row $[\mathbf{n}_i^\top \mid \mathbf{n}_i^\top(\mathbf{p}_i - \bar{\mathbf{p}})]$ into a $3 \times 3$ upper-triangular $\mathbf{R}$ and $\mathbf{z} \in \mathbb{R}^3$ via **Givens rotations** (avoids forming $\mathbf{A}^\top \mathbf{A}$). Zero singular values with $\sigma_k < \tau \sigma_{\max}$ so:
  - flat walls lock to $\bar{\mathbf{p}}$ (rank 1),
  - karst ridge creases slide along the line of intersection (rank 2),
  - sharp stalactite/ledge corners resolve uniquely (rank 3).

### 1.3 Quad-Split Choice & Adaptive Overhang Displacement
*References: Shen et al. (FlexiCubes), SIGGRAPH 2023; Paris et al., SIGGRAPH Asia.*

- **FlexiCubes takeaway:** Dual Marching Cubes / dual quads avoid non-manifold cracks while exposing per-corner/edge weights $(\alpha, \beta)$ and a quad-diagonal split weight $\gamma$ (plus developability regularizer $L_{\text{dev}}$). For non-optimized static load-time baking, pick each quad's split diagonal deterministically by minimizing surface error at the diagonal midpoint $|f(\mathbf{m}_d)|$ (or aligning with the ridge of smaller dihedral angle).
- **Hybrid overhang amplification (chart / shell-prism displacement):**
  - Bake a coarse dual mesh capturing caves/overhangs/arches.
  - Subdivide into fixed-slot micro-charts or displacement shells; displace along smoothed vertex normal $\mathbf{n}$ by strata/crack height $h(\mathbf{u})$ clamped to the local SDF clearance / prism envelope:
    $$\mathbf{v}' = \mathbf{v} + \operatorname{clamp}\!\bigl(h(\mathbf{u}), -d_{\text{in}}, d_{\text{out}}\bigr)\,\mathbf{n}$$
  - Avoids self-intersection inside tight limestone crevices and keeps overhangs crisp without exhausting voxel memory.

---

## 2. Space-Colonization, Pipe-Model & Twist-Free GPU Tree/Vine Baking

### 2.1 Space Colonization (Deterministic Inverted Assignment)
*Reference: Runions, Lane & Prusinkiewicz, Eurographics Workshop on Natural Phenomena (2007).*

- **Core equations:**
  - Attraction point $s$ binds to its nearest tree node $v$ iff $\|s - v\| \le d_i$ (attraction distance).
  - Node $v$ with non-empty attractor set $S(v)$ spawns a new node at internode length $D$ with optional tropism/gravity bias $\mathbf{g}$:
    $$\tilde{\mathbf{n}} = \sum_{s \in S(v)} \frac{s - v}{\|s - v\|} + \mathbf{g}, \qquad \mathbf{n} = \frac{\tilde{\mathbf{n}}}{\|\tilde{\mathbf{n}}\|}, \qquad v' = v + D\,\mathbf{n}$$
  - **Kill distance $d_k$:** remove $s$ once $\exists v : \|s - v\| < d_k$.
- **Zero-atomics WGSL adaptation:**
  1. *Pass A (per attractor $s$):* find closest node index `best[s]` (deterministic min-distance tie-break by lowest node ID) and mark `alive[s] = (d >= d_k)`.
  2. *Pass B (per node $v$):* scan candidate attractors in the local spatial bucket (or fixed-capacity sorted grid) in ascending index order, summing normalized vectors for `best[s] == v` — strictly deterministic floating-point order.
  3. *Vine/root overhang projection:* add a rock-hugging step $v' \leftarrow v' + (d_{\text{off}} - f_{\text{rock}}(v'))\nabla f_{\text{rock}}(v')$ when $f_{\text{rock}}(v') < d_{\text{skin}}$ so hanging vines drape cleanly over karst overhangs.

### 2.2 Pipe Model / Da Vinci's Rule
*References: Shinozaki et al. (Pipe Model Theory); Murray's Law / Da Vinci's Rule.*

- Initialize twig tips to $r_{\text{tip}} = r_0$.
- Execute one compute dispatch per tree depth level strictly bottom-up ($L_{\max} \to 0$, zero atomics):
  $$r_{\text{parent}}^\beta = \sum_{c \in \operatorname{children}(p)} r_c^\beta \implies r_{\text{parent}} = \left(\sum_{c} r_c^\beta\right)^{1/\beta}, \qquad \beta \in [2.0, 2.05]$$
- Produces hydraulically consistent tapering from twigs to trunk with bounded memory (fixed max child slots per node).

### 2.3 Rotation Minimizing Frames (Double Reflection) & Fixed-Slot Skinning
*Reference: Wang, Jüttler, Zheng & Liu, ACM TOG 27(1), 2008.*

Avoids Frenet-Serret twisting at inflection points with **$O(h^4)$ global accuracy** and zero ODE integration:
Given consecutive centerline points/tangents $(\mathbf{x}_i, \mathbf{t}_i)$, $(\mathbf{x}_{i+1}, \mathbf{t}_{i+1})$, and previous reference vector $\mathbf{r}_i$:
$$\mathbf{v}_1 = \mathbf{x}_{i+1} - \mathbf{x}_i, \qquad c_1 = \mathbf{v}_1 \cdot \mathbf{v}_1$$
$$\mathbf{r}_L = \mathbf{r}_i - \frac{2}{c_1}(\mathbf{v}_1 \cdot \mathbf{r}_i)\mathbf{v}_1, \qquad \mathbf{t}_L = \mathbf{t}_i - \frac{2}{c_1}(\mathbf{v}_1 \cdot \mathbf{t}_i)\mathbf{v}_1$$
$$\mathbf{v}_2 = \mathbf{t}_{i+1} - \mathbf{t}_L, \qquad c_2 = \mathbf{v}_2 \cdot \mathbf{v}_2$$
$$\mathbf{r}_{i+1} = \mathbf{r}_L - \frac{2}{c_2}(\mathbf{v}_2 \cdot \mathbf{r}_L)\mathbf{v}_2, \qquad \mathbf{s}_{i+1} = \mathbf{t}_{i+1} \times \mathbf{r}_{i+1}$$
*(Guard $c_1, c_2 < \epsilon$ by keeping $\mathbf{r}_{i+1} = \mathbf{r}_i$.)*

Because two reflections compose to a proper rotation ($\det = +1$), handedness and orthogonality are preserved. **Fixed-slot skinning:** one thread per branch walks its chain (or uses an associative quaternion prefix scan) and writes a ring of $N_\theta$ vertices per node:
$$\mathbf{p}_{i,k} = \mathbf{x}_i + r_i \bigl(\cos\theta_k\,\mathbf{r}_i + \sin\theta_k\,\mathbf{s}_i\bigr), \qquad \theta_k = \frac{2\pi k}{N_\theta}$$

---

## 3. Linear-Moment Normal / Roughness Pyramids (LEAN / LEADR / vMF)

Linearly averaging unit normals shrinks $\|\bar{\mathbf{n}}\| \le 1$, destroying specular energy and producing shimmer/popping under minification. All moment pyramids below build **deterministically level-by-level** (`mip[l] -> mip[l+1]`, disjoint $2\times 2$ reads, zero atomics).

### 3.1 LEAN Mapping (Anisotropic Linear Slope Moments)
*Reference: Olano & Baker, I3D 2010.*

- Convert tangent-space normal $\mathbf{n} = (n_x, n_y, n_z)$ to slope $\mathbf{b} = (b_x, b_y) = (-n_x / n_z, -n_y / n_z)$ (clamp $n_z \ge \epsilon$).
- Store **linearly filterable** 1st and raw 2nd moments (fusing base microfacet roughness variance $\sigma_0^2 = \alpha_0^2 / 2$ directly at mip 0):
  $$\mathbf{B} = (b_x, b_y), \qquad \mathbf{M} = \bigl(b_x^2 + \sigma_{0,x}^2,\; b_y^2 + \sigma_{0,y}^2,\; b_x b_y\bigr)$$
- Reconstruct the 2D slope **covariance matrix** at any mip level $\ell$ after standard box downsampling:
  $$\boldsymbol{\Sigma}_\ell = \begin{bmatrix} \overline{M}_{xx} & \overline{M}_{xy} \\ \overline{M}_{xy} & \overline{M}_{yy} \end{bmatrix} - \begin{bmatrix} \overline{B}_x^2 & \overline{B}_x \overline{B}_y \\ \overline{B}_x \overline{B}_y & \overline{B}_y^2 \end{bmatrix}$$
  Clamp $\Sigma_{xx}, \Sigma_{yy} \ge 0$ and enforce PSD ($\Sigma_{xy}^2 \le \Sigma_{xx}\Sigma_{yy}$) against float cancellation.
- **Beckmann convention:** $\alpha^2 = 2\sigma^2$, so $\mathbf{A}_{\text{Beckmann}} = 2\,\boldsymbol{\Sigma}_\ell$. Ideal for **anisotropic** features (karst limestone striations, bark furrows).

### 3.2 LEADR Mapping (Displacement + Non-Centered Masking-Shadowing)
*References: Dupuy, Heitz, Iehl, Poulin, Neyret & Ostromoukhov, SIGGRAPH Asia 2013; Heitz, JCGT 3(2), 2014; Kaplanyan et al., EGSR/NVIDIA 2016.*

- Extends LEAN from normal maps to **displacement maps** by preserving the **non-centered mean slope** $\overline{\mathbf{B}}$ (tilt) and evaluating height-correlated **Smith masking-shadowing**:
  $$G_2(\boldsymbol{\omega}_o, \boldsymbol{\omega}_i, \boldsymbol{\omega}_m) = \frac{\chi_+(\boldsymbol{\omega}_o \cdot \boldsymbol{\omega}_m)\,\chi_+(\boldsymbol{\omega}_i \cdot \boldsymbol{\omega}_m)}{1 + \Lambda(\boldsymbol{\omega}_o) + \Lambda(\boldsymbol{\omega}_i)}$$
- By **vertical-shear invariance**, the projected Beckmann roughness along azimuth $\phi$ uses the quadratic form of the covariance matrix:
  $$\alpha_\phi^2 = 2\bigl(\cos^2\phi\,\Sigma_{xx} + \sin^2\phi\,\Sigma_{yy} + \sin(2\phi)\,\Sigma_{xy}\bigr)$$
- Exact Beckmann $\Lambda$ with $a = \frac{\cos\theta}{\alpha_\phi \sin\theta}$:
  $$\Lambda(a) = \frac{\operatorname{erf}(a) - 1}{2} + \frac{e^{-a^2}}{2 a \sqrt{\pi}} \quad (a > 0)$$
- Transfers high-frequency displacement geometry seamlessly into energy-conserving macro-roughness + grazing self-shadowing across mip levels.

### 3.3 Toksvig & vMF Normal Pyramids (Compact Isotropic Alternative)
*References: Toksvig (2005); Han, Sun, Ramamoorthi & Grinspun, SIGGRAPH 2007.*

- Average unnormalized normals into $\mathbf{r} = \frac{1}{K}\sum_i \mathbf{n}_i$, with length $r = \|\mathbf{r}\| \in (0, 1]$.
- Exact von Mises-Fisher (vMF) resultant-length identity: $r = A(\kappa) = \coth(\kappa) - \frac{1}{\kappa}$.
- Closed-form real-time inverse approximation (no transcendental loop):
  $$\kappa \approx \frac{3r - r^3}{1 - r^2}$$
- Map to isotropic Beckmann roughness variance: $\alpha^2 = \frac{2}{\kappa}$ (adds directly onto base $\alpha_0^2$). Fits in a single `RGBA16F` pyramid (`r.xyz, alpha^2`).

### 3.4 Alpha-Weighted Moment Downsampling (Continuum Foliage Synthesis)
When building normal/roughness pyramids for alpha-cutout foliage cards or decals, weight moments by texel alpha $\alpha_i$ so transparent background pixels never bias normals or inflate roughness variance:
$$\mathbf{B}_{\ell+1} = \frac{\sum_{i=1}^{4} \alpha_i\,\mathbf{B}_i}{\max\!\left(\sum_{i=1}^{4} \alpha_i,\; \epsilon\right)}, \qquad \mathbf{M}_{\ell+1} = \frac{\sum_{i=1}^{4} \alpha_i\,\mathbf{M}_i}{\max\!\left(\sum_{i=1}^{4} \alpha_i,\; \epsilon\right)}$$

---

## 4. Deterministic Foliage Anti-Aliasing

Standard box mipmapping averages binary alpha below the cutout threshold $\tau$, causing distant canopy silhouettes to shrink and disappear.

### 4.1 Coverage-Preserving Alpha Mipmaps (Load-Time, Zero Runtime Cost)
*Reference: Ignacio Castaño, "Computing Alpha Mipmaps" (2010; used in The Witness).*

- Reference coverage at mip 0:
  $$C_0 = \frac{1}{N_0}\sum_{i} \mathbf{1}\bigl[\alpha_0(i) \ge \tau\bigr]$$
- For each downsampled mip level $\ell \ge 1$, solve for scalar gain $s_\ell$ such that:
  $$C_\ell(s_\ell) = \frac{1}{N_\ell}\sum_{i} \mathbf{1}\bigl[\operatorname{clamp}(s_\ell\,\alpha_\ell(i), 0, 1) \ge \tau\bigr] \approx C_0$$
- **Zero-atomics WGSL implementation:** run a fixed 12–16 iteration binary search over $s_\ell$; each iteration counts passing texels via a disjoint-write parallel tree-reduction sum (deterministic across runs, zero atomics, zero RNG).

### 4.2 Derivative-Sharpened Alpha-to-Coverage (Single-Pass, Deterministic)
*References: Castaño (2010); Ben Golus, "Anti-aliased Alpha Test: The Esoteric Alpha To Coverage".*

- Rescale alpha by its screen-space gradient magnitude to keep silhouette transitions ~1 px wide across all distances:
  $$\alpha' = \operatorname{clamp}\!\left(\frac{\alpha - \tau}{\max(\operatorname{fwidth}(\alpha), \epsilon)} + 0.5,\; 0,\; 1\right)$$
- **With MSAA:** hardware A2C maps $\alpha'$ directly to sub-pixel coverage masks — no sorting, preserves Early-Z-friendly cutout pipelines, zero temporal flicker.
- **Without MSAA:** pair with coverage-preserving mips (§4.1) for mip-invariant cutout silhouettes or crisp edge-AA in forward alpha-blend passes.

### 4.3 Hashed Alpha Testing (Spatial Determinism, Stipple Trade-Off)
*Reference: Wyman & McGuire, I3D 2017.*

- Replace static $\tau = 0.5$ with a world-space, footprint-quantized hash:
  $$\text{discard if } \alpha < \operatorname{hash}_3\!\left(\lfloor \mathbf{p} / \lambda \rfloor\right), \qquad \lambda = 2^{\lfloor \log_2 \max(\|\partial_x \mathbf{p}\|, \|\partial_y \mathbf{p}\|) \rfloor}$$
- Spatially deterministic (no frame-to-frame RNG), preserves distant canopy density, but introduces stipple noise unless resolved by MSAA/TAA. Best kept as a LOD crossfade fallback rather than primary static foliage AA.

### 4.4 Weighted Blended OIT (Soft Layered Canopies / Fronds)
*Reference: McGuire & Bavoil, JCGT 2(2), 2013.*

- Single-pass, sort-free transparency via two additive targets:
  $$C_{\text{accum}} = \frac{\sum_i C_i \alpha_i w(z_i, \alpha_i)}{\sum_i \alpha_i w(z_i, \alpha_i)}, \qquad \alpha_{\text{net}} = 1 - \prod_i (1 - \alpha_i)$$
  $$C_{\text{dst}} = C_{\text{accum}}\,\alpha_{\text{net}} + C_{\text{bg}}\,(1 - \alpha_{\text{net}})$$
- *Caveat:* heuristic depth weight $w(z, \alpha)$ can bleed dense overlapping leaf layers, and hardware float additive blending is order-sensitive in the LSB. Reserve for soft fringe/moss layers rather than opaque cutouts.

---

## 5. WGSL `@compute on load` Transferability Matrix

| Technique | Venue / Year | Zero Atomics? | Key Storage | Best Loft Use Case |
| :--- | :--- | :---: | :--- | :--- |
| Constrained Elastic Surface Nets | Gibson 1998 / JCGT 2022 | Yes (ping-pong + fixed slot/scan) | `vec3` cell verts + edge quads | Smooth caves, karst overhangs, multi-label strata |
| Dual Contouring (Givens QR + TSVD) | SIGGRAPH 2002 | Yes (per-cell + scan) | `mat3 R, vec3 z` registers | Sharp limestone ledges, stalactites, ruins |
| FlexiCubes Quad-Split / Shell Disp. | SIGGRAPH 2023 / Asia | Yes (per-quad / per-vert) | Fixed chart + height clamp | Crack-free overhang micro-displacement |
| Space Colonization (Inverted) | EG NPH 2007 | Yes (per-attractor + ordered sum) | Fixed grid buckets + node ID | Karst trees, cliff-draped vines & roots |
| Pipe Model + Double-Reflection RMF | Shinozaki / TOG 2008 | Yes (depth-level dispatch) | Ring buffer $N_\theta$ per node | Twist-free trunks, branches, hanging vines |
| LEAN / LEADR Moment Pyramid | I3D 2010 / SIG. Asia 2013 | Yes (level-by-level $2\times 2$) | 2× `RGBA16F` (B, M, h) | Anisotropic striated karst, bark, rock wetness |
| vMF / Toksvig Pyramid | 2005 / SIGGRAPH 2007 | Yes (level-by-level $2\times 2$) | 1× `RGBA16F` (`r.xyz`, $\alpha^2$) | Isotropic moss, soil, alpha-weighted canopy |
| Coverage-Preserving Alpha Mip + A2C | Castaño 2010 / Golus | Yes (tree-sum binary search) | `R8`/`RGBA8` mip chain | Flicker-free, distance-stable foliage cutouts |
| Hashed Alpha / Weighted Blended OIT | I3D 2017 / JCGT 2013 | Yes (frag shader) | MRT accum/reveal (OIT) | Optional LOD crossfade / soft translucent fronds |
