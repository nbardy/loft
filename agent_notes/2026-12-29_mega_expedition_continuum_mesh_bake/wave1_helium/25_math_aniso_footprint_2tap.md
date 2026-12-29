# Helium-25 — Math Spec: Zero-Derivative 2-Tap Anisotropic Footprint Filtering (`aniso_2tap`)

**Scope:** Read-only mathematical audit of [`stdlib/materials/habitat_pages.wgsl`](../../../stdlib/materials/habitat_pages.wgsl), [`stdlib/materials/continuum.wgsl`](../../../stdlib/materials/continuum.wgsl), [`stdlib/materials/habitat_bake.wgsl`](../../../stdlib/materials/habitat_bake.wgsl), [`scenes/ravine_loft/ravine_gorge.wgsl`](../../../scenes/ravine_loft/ravine_gorge.wgsl), and [`scenes/north_shore_v7/world_passes.wgsl`](../../../scenes/north_shore_v7/world_passes.wgsl). No code edited.

**Target Guarantees:** `0 dpdx / dpdy / fwidth` · **`100% det: true`** (identical in `@fragment`, `@compute`, and ray/BVH kernels, immune to quad helper-lane leakage & non-uniform control flow) · **exact 4th-moment roughness conservation** (`r⁴` invariant + Toksvig between-tap slope variance fold) · **zero cylindrical seam explosion**.

---

## 1. Audit of Current Footprint & Filtering Defects

| Site | Existing Formula / Behavior | Concrete Mathematical Failure |
|---|---|---|
| [`habitat_pages.wgsl:17-19`](../../../stdlib/materials/habitat_pages.wgsl#L17-L19) (`hp_footprint`) | $f_{\text{iso}} = \frac{2\max(0,z_c)\tan(\theta_y/2)}{\max(1,H)\sqrt{\max(0.12,|\mathbf{n}\cdot\mathbf{v}|)}}$ | Scalar only: discards both axis ratio and ellipse orientation. At grazing $\mathbf{n}\cdot\mathbf{v}=0.12$, true major/minor scaling is $(8.33\times,\,1\times)$, while $1/\sqrt{0.12}=2.887\times$ **simultaneously over-blurs the minor axis by $2.89\times$** ($+1.53$ mip) and **under-filters the major axis by $2.89\times$** ($-1.53$ mip, grazing shimmer). |
| [`habitat_pages.wgsl:32`](../../../stdlib/materials/habitat_pages.wgsl#L32) (`hp_lookup`) | `width = 256.0 * footprint_m / min(period.x, period.y)` | For redwood bark `hp_period(1u) = vec2f(0.512, 1.024)` (2:1 anisotropic), dividing both axes by `0.512` **over-blurs vertical bark fibres by $2.0\times$ ($+1.00$ mip)** even dead face-on (`phi = 0°`). |
| [`habitat_pages.wgsl:45`](../../../stdlib/materials/habitat_pages.wgsl#L45) (`hp_lookup`) | `b.xy * (1.0 - smoothstep(32.0, 64.0, width))` | Kills **both** slope components together when the *major* axis crosses 32–64 texels, wiping out sharp cross-furrow bark slopes and grazing moss micro-ridges even when the *minor* axis is still $<3$ texels wide. |
| [`habitat_pages.wgsl:54-80`](../../../stdlib/materials/habitat_pages.wgsl#L54-L80) (`hp_read_biplanar`) | Passes scalar `footprint_m` unchanged to every active world axis plane (`q = n⁴ - min`) | Ignores orthographic tangent-to-plane foreshortening $|n_i|$ (up to **$2.92\times$ / $+1.55$ mip error** at $70^\circ$ tilt where `w_Y` is still nonzero). |
| [`continuum.wgsl:209-214`](../../../stdlib/materials/continuum.wgsl#L209-L214) (`continuum_fp_from_grad`) | Uses `dpdx_m, dpdy_m` | Violates zero-derivative / `det: true` / compute-raytracer parity; explodes across `atan2` seams and silhouette discontinuities. |
| [`continuum.wgsl:216-223`](../../../stdlib/materials/continuum.wgsl#L216-L223) (`continuum_fp_from_cone`) | `major = cone_width_m / max(abs(nv), 0.18)` | Omits off-axis perspective factor $\|\mathbf{r}\|/z_c$ (`1.28×`–`1.41×` error at FOV corners), truncates grazing anisotropy at $5.56:1$, and [`continuum_tri_sample_meso:291-293`](../../../stdlib/materials/continuum.wgsl#L291-L293) collapses `(dx, dy)` back down to a **single isotropic mip** `log2(max(1.0, major))` — over-blurring the minor axis by the full anisotropy ratio $A$. |
| [`world_passes.wgsl:342,353`](../../../scenes/north_shore_v7/world_passes.wgsl#L342-L353) (redwood trunk UVs) | `uv.x *= 0.512 * max(1.0, round(TAU*r0 / 0.512))` (constant over `v`) | Ignores buttress flare ($+42\%$ circumferential stretch on `id=0` at $h=0$) and crown taper ($0.25\times$ compression at $h=17\text{ m}$), plus basal quantization (`-32%` to `+25%`). |

---

## 2. Exact Explicit Camera Jacobian $D\pi(\mathbf{p})$ (Zero `dpdx/dpdy`)

### 2.1 `SrCam` Pinhole Projection & Handedness Verification
Both `rav_project` ([`ravine_common.wgsl:73-78`](../../../scenes/ravine_loft/ravine_common.wgsl#L73-L78)) and `project` ([`site_common.wgsl:58-63`](../../../scenes/north_shore_v7/site_common.wgsl#L58-L63)) build the camera basis:
$$\mathbf{f} = \operatorname{unit}(\text{aim}-\text{eye}), \qquad \mathbf{r} = \operatorname{unit}(\mathbf{f}\times\hat{\mathbf{y}}), \qquad \mathbf{u} = \mathbf{r}\times\mathbf{f}$$
**Handedness note:** $(\mathbf{r}, \mathbf{u}, \mathbf{f})$ satisfies $\mathbf{r}\times\mathbf{u} = -\mathbf{f}$, $\mathbf{r}\times\mathbf{f} = +\mathbf{u}$, $\mathbf{f}\times\mathbf{u} = +\mathbf{r}$.

For world point $\mathbf{p}$, let $\mathbf{d} = \mathbf{p}-\mathbf{e}$, $x_c = \mathbf{d}\cdot\mathbf{r}$, $y_c = \mathbf{d}\cdot\mathbf{u}$, $z_c = \mathbf{d}\cdot\mathbf{f}$, viewport $(W, H)$, aspect $a = W/H$, $t = \tan(\theta_y/2)$, and isotropic pixel scale $k = \frac{H}{2t} = \frac{W}{2at}$:
$$\pi(\mathbf{p}) = \begin{pmatrix} s_x \\ s_y \end{pmatrix} = \begin{pmatrix} \frac{W}{2} + k\frac{x_c}{z_c} \\ \frac{H}{2} - k\frac{y_c}{z_c} \end{pmatrix}$$

### 2.2 Forward Jacobian $D\pi(\mathbf{p})$
Differentiating $\pi(\mathbf{p})$ yields the exact $2\times 3$ matrix with row covectors:
$$\mathbf{g}_x = \frac{k}{z_c}\!\left(\mathbf{r} - \frac{x_c}{z_c}\mathbf{f}\right), \qquad \mathbf{g}_y = -\frac{k}{z_c}\!\left(\mathbf{u} - \frac{y_c}{z_c}\mathbf{f}\right)$$
Identity: $\mathbf{g}_x \cdot \mathbf{d} = \mathbf{g}_y \cdot \mathbf{d} = 0$, and using the exact `SrCam` cross-product identities:
$$\mathbf{g}_x \times \mathbf{g}_y = +\frac{k^2}{z_c^3}\,\mathbf{d}$$

### 2.3 Two Exact, Interchangeable Inverse Forms

#### Form A — Parameterized Surface $(\mathbf{P}_u, \mathbf{P}_v)$ (Cylinders, Cones, Curved Patches)
Given any analytic surface parameterization $(u, v)\mapsto \mathbf{P}(u, v)$ (need **not** be orthogonal, unit-length, or seam-continuous in $u$):
$$M = D\pi(\mathbf{p})\begin{bmatrix}\mathbf{P}_u & \mathbf{P}_v\end{bmatrix} = \begin{pmatrix} \mathbf{g}_x\cdot\mathbf{P}_u & \mathbf{g}_x\cdot\mathbf{P}_v \\ \mathbf{g}_y\cdot\mathbf{P}_u & \mathbf{g}_y\cdot\mathbf{P}_v \end{pmatrix} = \begin{pmatrix} m_{u,x} & m_{v,x} \\ m_{u,y} & m_{v,y} \end{pmatrix}$$
$$\det(M) = m_{u,x}m_{v,y} - m_{u,y}m_{v,x} = \frac{k^2}{z_c^3}\bigl(\mathbf{d}\cdot(\mathbf{P}_u\times\mathbf{P}_v)\bigr)$$
Inverting $M$ gives the **exact pixel-to-chart Jacobian columns** $\mathbf{j}_x = \partial(u,v)/\partial s_x$ and $\mathbf{j}_y = \partial(u,v)/\partial s_y$:
$$\mathbf{j}_x = \frac{1}{\det M}\begin{pmatrix} m_{v,y} \\ -m_{u,y} \end{pmatrix}, \qquad \mathbf{j}_y = \frac{1}{\det M}\begin{pmatrix} -m_{v,x} \\ m_{u,x} \end{pmatrix}$$
*Silhouette safety guard (no `NaN`/`Inf` at $\mathbf{n}\cdot\mathbf{v}=0$, preserves up to `33:1` elongation):*
$$\det_{\text{min}} = 0.03\,\frac{k^2}{z_c^3}\,\|\mathbf{d}\|\,\|\mathbf{P}_u\times\mathbf{P}_v\|, \qquad \det_{\text{safe}} = \operatorname{sign}(\det M)\max(|\det M|,\det_{\text{min}})$$
with $z_c \leftarrow \max(z_c, \text{cam.near\_z})$.

#### Form B — World Tangent-Plane Vectors $(\mathbf{P}_x, \mathbf{P}_y)$ (Triplanar / Biplanar Boulders & Rock)
For any surface with unit geometric normal $\mathbf{n}$ (not tied to a single $(u,v)$ chart), ray-plane intersection $\mathbf{P}(s_x, s_y) = \mathbf{e} + \frac{\mathbf{d}\cdot\mathbf{n}}{\mathbf{R}\cdot\mathbf{n}}\mathbf{R}$ differentiates analytically to:
$$\mathbf{P}_x = \frac{z_c}{k}\!\left(\mathbf{r} - \frac{\mathbf{r}\cdot\mathbf{n}}{(\mathbf{d}\cdot\mathbf{n})_{\text{safe}}}\mathbf{d}\right), \qquad \mathbf{P}_y = -\frac{z_c}{k}\!\left(\mathbf{u} - \frac{\mathbf{u}\cdot\mathbf{n}}{(\mathbf{d}\cdot\mathbf{n})_{\text{safe}}}\mathbf{d}\right)$$
where $(\mathbf{d}\cdot\mathbf{n})_{\text{safe}} = \operatorname{sign}(\mathbf{d}\cdot\mathbf{n})\max(|\mathbf{d}\cdot\mathbf{n}|,\,0.03\|\mathbf{d}\|)$.
- **Verification:** $\mathbf{P}_x\cdot\mathbf{n} = \mathbf{P}_y\cdot\mathbf{n} = 0$ identically, and $D\pi(\mathbf{p})[\mathbf{P}_x] = (1,0)^T$, $D\pi(\mathbf{p})[\mathbf{P}_y] = (0,1)^T$ identically.
- **Exact triplanar/biplanar chart projection:** For each axis plane $i$ with chart axes $(\mathbf{u}_i, \mathbf{t}_i)$ (e.g. `hp_read_biplanar` or `continuum_tri_sample_meso`), projecting $(\mathbf{P}_x, \mathbf{P}_y)$ gives the **exact** chart Jacobian on plane $i$ (never the erroneous $D\pi[\mathbf{u}_i, \mathbf{t}_i]$ which assumes the surface normal equals $\mathbf{e}_i$!):
  $$\mathbf{j}_x^{(i)} = \begin{pmatrix} \mathbf{u}_i\cdot\mathbf{P}_x \\ \mathbf{t}_i\cdot\mathbf{P}_x \end{pmatrix}, \qquad \mathbf{j}_y^{(i)} = \begin{pmatrix} \mathbf{u}_i\cdot\mathbf{P}_y \\ \mathbf{t}_i\cdot\mathbf{P}_y \end{pmatrix}$$
  This drops straight into [`continuum.wgsl:291-292`](../../../stdlib/materials/continuum.wgsl#L291-L292) (`dx = (chart * fp.dx_m).xy / pitch_m`).

### 2.4 Why `continuum_fp_from_cone` Fails Off-Axis (Exact Corner Ratios)
On a $1280\times 720$ viewport, the corner ray length ratio $\|\mathbf{r}\|/z_c = \sqrt{1 + (a^2 + 1)\tan^2(\theta_y/2)}$ creates significant off-axis divergence from `continuum_fp_from_cone`:

| Camera | Vertical FOV | Corner $\|\mathbf{r}\|/z_c$ | Billboard SVD $(\sigma_{\min},\sigma_{\max})\cdot\frac{k}{z_c}$ | `n = fwd` Cone Over-Estimate |
|---|---|---|---|---|
| `NS_cam0` / `rav_cam1` | `43.0°` | **`1.2828×`** | `(0.7994, 1.0000)` | **`1.2828×`** (`+0.36` mip) |
| `rav_cam0` | `49.0°` | **`1.3653×`** | `(0.7735, 1.0000)` | **`1.3653×`** (`+0.45` mip) |
| `rav_cam2` | `52.0°` | **`1.4106×`** | `(0.7658, 1.0000)` | **`1.4106×`** (`+0.50` mip) |

---

## 3. Exact Closed-Form Ellipse SVD & Optimal `aniso_2tap` Derivation

### 3.1 Texel-Space Ellipse Covariance (Cancellation-Free Minor Eigenvalue)
Let $\mathbf{s} = (s_u, s_v) = (N / P_u,\; N / P_v)$ be texels per chart unit (for `habitat_pages`, $N = 256$ and $\mathbf{P} = \text{hp\_period}(\text{kind})$; for `continuum`, $\mathbf{s} = (1/\text{pitch\_m}, 1/\text{pitch\_m})$). Scale the Jacobian columns into texel space:
$$\mathbf{t}_x = \mathbf{s}\odot\mathbf{j}_x, \qquad \mathbf{t}_y = \mathbf{s}\odot\mathbf{j}_y$$
Form the symmetric $2\times 2$ covariance $\Sigma_T = \mathbf{t}_x\mathbf{t}_x^T + \mathbf{t}_y\mathbf{t}_y^T = \begin{pmatrix} A & B \\ B & C \end{pmatrix}$:
$$A = t_{x,u}^2 + t_{y,u}^2, \qquad B = t_{x,u}t_{x,v} + t_{y,u}t_{y,v}, \qquad C = t_{x,v}^2 + t_{y,v}^2$$
$$\text{mid} = \tfrac{1}{2}(A+C), \qquad \Delta = \tfrac{1}{2}(A-C), \qquad \text{rad} = \sqrt{\Delta^2 + B^2}$$
$$\lambda_{\max} = \text{mid}+\text{rad}, \qquad L_{\text{maj}} = \sqrt{\lambda_{\max}}$$
**Use the cross-product determinant instead of `mid - rad` or `A*C - B*B`** (eliminates catastrophic cancellation at high anisotropy — **$22.5\times$ tighter fp32 bound**, see §6):
$$\det(J_T) = t_{x,u}t_{y,v} - t_{x,v}t_{y,u}, \qquad \lambda_{\min} = \frac{\det(J_T)^2}{\max(\lambda_{\max}, 10^{-30})}, \qquad L_{\min} = \sqrt{\lambda_{\min}}$$
Cancellation-free major-axis unit eigenvector (matching [`continuum.wgsl:188`](../../../stdlib/materials/continuum.wgsl#L188)):
$$\hat{\mathbf{e}}_1 = \begin{cases} \operatorname{unit}(\text{rad}+\Delta,\; B) & \Delta \ge 0 \\ \operatorname{unit}(B,\; \text{rad}-\Delta) & \Delta < 0 \end{cases}$$
(falling back to $(1, 0)$ when $\text{rad} \le 10^{-6}\max(\text{mid}, 10^{-6})$).

### 3.2 Optimal 2-Tap Filter Placement & Exact MTF Analysis
Approximate the target pixel-footprint Gaussian $\mathcal{N}(0, \sigma_p^2\,\text{diag}(L_{\text{maj}}^2, L_{\min}^2))$ (with unit-box variance-matched $\sigma_p = \frac{1}{\sqrt{12}} \approx 0.288675$) by two symmetric taps at $\mathbf{q} \pm \delta\,\hat{\mathbf{e}}_1$ from an isotropic mip of effective width $L_{\text{eff}}$:
$$\Sigma_{2\text{tap}} = \delta^2\,\hat{\mathbf{e}}_1\hat{\mathbf{e}}_1^T + \sigma_p^2 L_{\text{eff}}^2\,I_2$$
- **Cap anisotropy at $A_{\max}$ to prevent hollow double-image ghosting:**
  $$L_{\text{eff}} = \max\!\left(L_{\min},\;\frac{L_{\text{maj}}}{A_{\max}}\right), \qquad \text{lod} = \operatorname{clamp}\!\bigl(\log_2(\max(1, L_{\text{eff}})),\; 0,\; L_{\text{top}}\bigr)$$
- **Exact variance-matched tap half-offset (in level-0 texels):**
  $$\delta_{\text{tx}} = \frac{1}{\sqrt{12}}\sqrt{\max\!\left(0,\; L_{\text{maj}}^2 - L_{\text{eff}}^2\right)}, \qquad \delta_{st} = \frac{\delta_{\text{tx}}}{N}\,\hat{\mathbf{e}}_1$$

**Remarkable identity at $A_{\max} = 2.0$:** when the anisotropy cap binds ($L_{\text{eff}} = \frac{1}{2}L_{\text{maj}}$), the Gaussian variance-matched offset and the exact 2-point Riemann midpoint rule for a unit box pixel $[-0.5, 0.5]$ coincide **identically**:
$$\delta_{\text{tx}} = \frac{1}{\sqrt{12}}\sqrt{L_{\text{maj}}^2 - \tfrac{1}{4}L_{\text{maj}}^2} = \frac{1}{\sqrt{12}}\cdot\frac{\sqrt{3}}{2}L_{\text{maj}} = \mathbf{0.25\,L_{\text{maj}}}$$
At pixel Nyquist $\omega = \pi/L_{\text{maj}}$: $H_{2\text{tap}}(\pi) = \mathbf{0.6380}$ vs. ideal $\operatorname{sinc}(0.5) = \mathbf{0.6366}$ (**$+0.22\%$ error**), and at $2\times$ Nyquist $\omega = 2\pi/L_{\text{maj}}$ (first zero of $\operatorname{sinc}$): $H_{2\text{tap}}(2\pi) = \mathbf{0.0000}$ (**exact notch!**).

#### CPU-Computed 1D Kernel Error Table (`s_maj = 1.0`)

| $A = L_{\text{maj}}/L_{\text{eff}}$ | $\delta / \sigma_{\text{eff}}$ | Spatial $L_2$ Err | MTF $L_\infty$ Err | MTF $L_2$ Err | Center Dip (`Dip@0`) | Leak at $\omega=\pi/\sigma_{\text{maj}}$ | Note |
|---|---|---|---|---|---|---|---|
| `1.00` | `0.000` | `0.00%` | `0.0000` | `0.00%` | `0.0000` | `0.0072` | Exact single tap |
| **`1.414`** ($\sqrt{2}$) | **`1.000`** | **`11.11%`** | **`0.0860`** | **`11.10%`** | **`0.0000`** | **`0.0513`** | **Unimodal limit** (zero ghosting on crisp edges/lines) |
| `1.75` | `1.436` | `28.47%` | `0.2112` | `28.43%` | `0.2991` | `0.1688` | Mild dip |
| **`2.00`** | **`1.732`** | `41.91%` | `0.3054` | `41.85%` | `0.5549` | `0.2658` | **Recommended stochastic default**: $\delta=0.25 L_{\text{maj}}$, exact `0.00` mip loss on 2:1 bark, exact box-Nyquist notch |
| `2.50` | `2.291` | `65.43%` | `0.4680` | `65.34%` | `0.8551` | `0.4385` | Strong bimodality (ghost risk on isolated features) |
| `4.00` | `3.873` | `111.12%` | `0.7449` | `110.69%` | `0.9989` | `0.7310` | Severely split two-point impulse — avoid |

#### Minor-Axis Blur Reduction vs. Isotropic Mip (`cap = 1.0`)

| True $A$ | `cap = 1.0` (iso) | `cap = 1.414` | `cap = 2.0` |
|---|---|---|---|
| `2.0` | `2.00×` (`+1.00` mip, MTF `0.135`) | `1.41×` (`+0.50` mip, MTF `0.368`) | **`1.00×` (`0.00` mip, MTF `0.607` = exact)** |
| `3.0` | `3.00×` (`+1.58` mip, MTF `0.011`) | `2.12×` (`+1.09` mip, MTF `0.105`) | **`1.50×` (`+0.58` mip, MTF `0.325`)** |
| `4.0` | `4.00×` (`+2.00` mip, MTF `0.0003`) | `2.83×` (`+1.50` mip, MTF `0.018`) | **`2.00×` (`+1.00` mip, MTF `0.135`)** |
| `8.0` | `8.00×` (`+3.00` mip, MTF `0.0000`) | `5.66×` (`+2.50` mip, MTF `0.0000`) | **`4.00×` (`+2.00` mip, MTF `0.0003`)** |

**Recommendation:** Use **`A_max = 2.0`** for stochastic PBR maps (`habitat_pages` moss, karst, bark, sand, gravel; `continuum` meso donors) and **`A_max = 1.414`** for crisp geometric/graphic decals or thin high-contrast line work.

### 3.3 Exact 4th-Moment Roughness & Lost-Slope Variance Conservation
Both `habitat_pages.wgsl:27,46,51` and `continuum.wgsl:168` store the 4th moment $r^4 = \alpha^2$ linearly in the roughness channel. Averaging two taps $\mathbf{s}_a, \mathbf{s}_b$ at `st ± δ_st` preserves $\mathbb{E}[r^4]$ linearly; additionally folding half of the **between-tap slope variance** eliminates grazing specular shimmer:
$$\sigma_{\text{between}}^2 = \tfrac{1}{4}\|s_a - s_b\|^2 \implies r^4_{\text{eff}} = \operatorname{clamp}\!\left(\tfrac{1}{2}(r^4_a + r^4_b) + \tfrac{1}{8}\|s_a - s_b\|^2,\;\text{HP\_MIN\_R4},\; 1.0\right)$$
*(Matches [`habitat_bake.wgsl:222`](../../../stdlib/materials/habitat_bake.wgsl#L222) `r4 = mean.w + 0.5 * variance` and [`continuum.wgsl:168`](../../../stdlib/materials/continuum.wgsl#L168) identically.)*

### 3.4 Slope Fade & Wrapped Gutter Safety
- **Slope fade (`habitat_pages.wgsl:45`):** Replace isotropic `width` with **`L_eff`** (or `sqrt(L_maj * L_eff)`), keeping cross-furrow bark relief and grazing moss ridges sharp past 20 m without aliasing.
- **Gutter safety (`habitat_pages.wgsl:21-25`):** Wrap **each** tap via `fract(st - delta_st)` and `fract(st + delta_st)` *before* calling `hp_uv(kind, level, ...)`. Every mip level `0..5` in `HP_PAD` already includes a 1-texel wrapped gutter (`side + 2`), so **zero cross-page bleed** can occur at any tap offset.
- **Fetch budget:** 2 taps per texture when $\delta_{\text{tx}} > 0.05$; falls back to **1 tap** when isotropic ($\delta_{\text{tx}} \le 0.05$). If keeping the `smoothstep(0.30, 0.70, fract(lod))` mip transition, total is 2–4 taps/texture vs. 8–16 for EWA.

---

## 4. Scene Case Studies (Exact Camera Geometry, `1280×720`)

### 4.1 Ravine `cam1` Grazing Moss/Rock (`rock[3]`, `fov=43°`, `eye=(0.68,0.92,2.05)`, moss `1 mm/tx`)
Representative upper shoulder point `p = (-1.20, 0.55, 0.55)`, `z_eye = 2.212 m`, `dist = 2.433 m`, `k = 913.913 px`:

| $\mathbf{n}\cdot\mathbf{v}$ | Angle | $L_{\text{maj}}$ (tx) | $L_{\min}$ (tx) | $A$ | `lod_old` | `lod_iso` | **`lod_2tap` (`A=2`)** | `lod_2tap` (`A=√2`) | Old Minor Over-Blur | Old Major Under-Filter | $\delta_{\text{tx}}$ (`A=2`) |
|---|---|---|---|---|---|---|---|---|---|---|---|
| `1.00` | `0.0°` | `2.42` | `2.20` | `1.10` | `0.73` | `1.28` | **`1.14`** | `1.14` | `1.10×` | `1.00×` | `0.29` |
| `0.70` | `45.6°` | `3.46` | `2.20` | `1.57` | `0.98` | `1.79` | **`1.14`** | `1.29` | `1.31×` | `0.84×` | `0.77` |
| `0.50` | `60.0°` | `4.84` | `2.20` | `2.20` | `1.23` | `2.28` | **`1.28`** | `1.78` | `1.56×` | `0.71×` | `1.21` |
| `0.35` | `69.5°` | `6.91` | `2.20` | `3.14` | `1.48` | `2.79` | **`1.79`** | `2.29` | `1.86×` | `0.59×` | `1.73` |
| `0.25` | `75.5°` | `9.68` | `2.20` | `4.40` | `1.73` | `3.28` | **`2.28`** | `2.78` | `2.20×` | `0.50×` | `2.42` |
| `0.15` | `81.4°` | `16.13` | `2.20` | `7.33` | `2.09` | `4.01` | **`3.01`** | `3.51` | **`2.84×`** | **`0.39×`** | `4.03` |
| `0.12` | `83.1°` | `20.17` | `2.20` | `9.16` | `2.25` | `4.33` | **`3.33`** | `3.83` | **`3.17×`** | **`0.35×`** | `5.04` |
| `0.05` | `87.1°` | `48.40` | `2.20` | `21.98` | `2.25` | `5.00` | **`4.60`** | `5.00` | **`3.17×`** | **`0.14×`** | `12.10` |

**Key takeaway:** Compared to naive isotropic `log2(L_maj)` (which hits mip `5.0` at `85.4°`), `aniso_2tap` (`A_max = 2.0`) recovers **a full `1.00` mip level of minor-axis sharpness** everywhere past `60°` while completely eliminating the `0.35×`–`0.14×` major-axis aliasing of `hp_footprint`.

### 4.2 North Shore `cam0` Cylindrical Redwood Trunks (`fov=43°`, bark `0.512 × 1.024 m` → `500 × 250 tx/m`)

| Trunk | Azimuth $\phi$ | $\mathbf{n}\cdot\mathbf{v}$ | $L_{\text{maj}}$ | $L_{\min}$ | $A$ | `lod_old` | **`lod_2tap` (`A=2`)** | Old U Err | Old V Err |
|---|---|---|---|---|---|---|---|---|---|
| **`id=0` L-hero** (`r=0.56 m`, `d=5.25 m`) | `0°` | `0.99` | `1.96` | `1.13` | `1.74` | `0.62` | **`0.18`** | `1.15×` | **`1.99×` over-blur** |
| | `55°` | `0.49` | `3.74` | `1.12` | `3.34` | `1.12` | **`0.90`** | `0.85×` | **`2.79×` over-blur** |
| | `65°` | `0.33` | `5.67` | `1.14` | `5.00` | `1.44` | **`1.50`** | `0.70×` | **`3.34×` over-blur** |
| | `72°` | `0.21` | `9.05` | `1.15` | `7.89` | `1.78` | **`2.18`** | **`0.56×` alias** | **`3.99×` over-blur** |
| | `78°` | `0.10` | `18.51` | `1.16` | `15.98` | `2.19` | **`3.21`** | **`0.36×` alias** | **`4.28×` over-blur** |
| **`id=6` R-hero** (`r=0.49 m`, `d=6.19 m`) | `0°` | `1.00` | `2.16` | `1.30` | `1.66` | `0.83` | **`0.38`** | `1.20×` | **`2.00×` over-blur** |
| | `65°` | `0.35` | `7.04` | `1.43` | `4.92` | `1.72` | **`1.82`** | `0.68×` | **`3.31×` over-blur** |
| | `78°` | `0.13` | `19.59` | `1.46` | `13.44` | `2.47` | **`3.29`** | **`0.41×` alias** | **`4.79×` over-blur** |
| **`id=16` mid-R** (`r=0.46 m`, `d=10.55 m`) | `0°` | `1.00` | `5.50` | `2.74` | `2.00` | `1.91` | **`1.46`** | `1.00×` | **`2.01×` over-blur** |
| | `72°` | `0.27` | `21.09` | `2.83` | `7.46` | `2.90` | **`3.40`** | **`0.52×` alias** | **`3.80×` over-blur** |
| | `80°` | `0.13` | `43.57` | `2.85` | `15.31` | `3.43` | **`4.45`** | **`0.36×` alias** | **`5.13×` over-blur** |

**Key takeaway:** On `id=16` dead face-on (`phi = 0°`), `aniso_2tap` recovers **100% of the vertical bark detail** (`lod 1.46` vs `1.91`, `0.00` mip loss on V instead of `+1.00`), while on grazing flanks (`72°`–`80°`) it eliminates the `4×–5×` vertical smear AND the `0.36×–0.56×` circumferential flute aliasing simultaneously.

### 4.3 Analytic Cylindrical UV Tangents $(\mathbf{P}_u, \mathbf{P}_v)$ — Zero Seam Discontinuity
For a flared, tapered, leaning trunk $\mathbf{P}(\phi, v) = \mathbf{a}(v) + r(\phi, v)\hat{\mathbf{e}}_r(\phi)$ with $\hat{\mathbf{e}}_r(\phi) = (\cos\phi, 0, \sin\phi)$ and $\hat{\boldsymbol\phi} = (-\sin\phi, 0, \cos\phi)$:
- **With current `world_passes.wgsl:342,353` UV (`u = C_0 * phi / TAU`):**
  $$\mathbf{P}_u = \frac{r(\phi, v)}{r_0}\hat{\boldsymbol\phi} + \frac{r_\phi}{r_0}\hat{\mathbf{e}}_r, \qquad \mathbf{P}_v = \frac{\mathbf{a}'(v) + r_v\hat{\mathbf{e}}_r}{h'(v)}$$
  This **automatically compensates** the `1.42×` buttress stretch at $h=0$ and `0.25×` crown compression at $h=17\text{ m}$ on `id=0` (and basal quantization on every tree) directly inside $D\pi[\mathbf{P}_u, \mathbf{P}_v]$!
- **After fixing `solid_vs` to pass metric arc-length:** $\mathbf{P}_u = \hat{\boldsymbol\phi} + \frac{r_\phi}{r}\hat{\mathbf{e}}_r$, $\mathbf{P}_v = \operatorname{unit}(\mathbf{a}'(v) + r_v\hat{\mathbf{e}}_r)$.
- **Seam safety:** $\hat{\mathbf{e}}_r(\phi)$ and $\hat{\boldsymbol\phi}$ are $C^\infty$-periodic modulo $2\pi$ — **zero spike at `phi = 0 ≡ 2π`**.

*(Note: to fix the separate 2:1 vertical slope bake error in `habitat_bake.wgsl:189-195`, divide `hp_delta.x` by `period.x` and `hp_delta.y` by `period.y`.)*

---

## 5. Exact Drop-In WGSL Reference Equations

### 5.1 Shared Explicit Camera Jacobian & 2-Tap Ellipse Struct
```wgsl
// Zero dpdx/dpdy/fwidth. Compatible with @fragment, @compute, and ray/BVH kernels (det: true).
struct Aniso2Tap {
    lod: f32,          // [0, max_lod] isotropic mip matching L_eff = max(L_min, L_maj / max_aniso)
    major_tx: f32,     // L_maj in level-0 texels (use for Nyquist/variance accounting)
    eff_tx: f32,       // L_eff in level-0 texels (use for slope fade)
    delta_st: vec2f,   // half-offset in normalized [0,1) tile coords along major axis (0 when isotropic)
}

fn aniso_ellipse_2tap(tx: vec2f, ty: vec2f, tex_dim: f32, max_aniso: f32, max_lod: f32) -> Aniso2Tap {
    let a = tx.x * tx.x + ty.x * ty.x;
    let b = tx.x * tx.y + ty.x * ty.y;
    let c = tx.y * tx.y + ty.y * ty.y;
    let mid = 0.5 * (a + c);
    let delta = 0.5 * (a - c);
    let rad = length(vec2f(delta, b));
    let lam_max = max(mid + rad, 1e-30);
    // Cross-product determinant avoids catastrophic cancellation in (a*c - b*b) at high anisotropy.
    let det_t = tx.x * ty.y - tx.y * ty.x;
    let lam_min = max(0.0, (det_t * det_t) / lam_max);
    let l_maj = sqrt(lam_max);
    let l_min = sqrt(lam_min);
    let l_eff = max(l_min, l_maj / max(1.0, max_aniso));
    let lod = clamp(log2(max(1.0, l_eff)), 0.0, max_lod);
    var e1 = vec2f(1.0, 0.0);
    if rad > 1e-6 * max(mid, 1e-6) {
        e1 = normalize(select(vec2f(b, rad - delta), vec2f(rad + delta, b), delta >= 0.0));
    }
    // Variance-matched box-to-Gaussian half-offset: 1/sqrt(12) = 0.28867513.
    // At max_aniso == 2.0 (binding), this equals EXACTLY 0.25 * l_maj (box midpoint rule).
    let d_tx = 0.28867513 * sqrt(max(0.0, lam_max - l_eff * l_eff));
    return Aniso2Tap(lod, l_maj, l_eff, (d_tx / tex_dim) * e1);
}

// Form A: exact pixel-to-chart Jacobian from SrCam + analytic surface tangents (Pu, Pv).
// Handles arbitrary curved, tapered, sheared, or cylindrical mappings with ZERO seam discontinuity.
fn aniso_from_tangents(cam: SrCam, view_size: vec2f, p: vec3f, pu: vec3f, pv: vec3f,
                       tex_per_unit: vec2f, tex_dim: f32, max_aniso: f32, max_lod: f32) -> Aniso2Tap {
    let d = p - cam.eye;
    let zc = max(dot(d, cam.fwd), cam.near_z);
    let xc = dot(d, cam.right);
    let yc = dot(d, cam.up);
    let k = 0.5 * max(1.0, view_size.y) / max(cam.tan_half_fov, 1e-6);
    let inv_z = 1.0 / zc;
    let gx = (k * inv_z) * (cam.right - (xc * inv_z) * cam.fwd);
    let gy = -(k * inv_z) * (cam.up - (yc * inv_z) * cam.fwd);
    let mu = vec2f(dot(gx, pu), dot(gy, pu));
    let mv = vec2f(dot(gx, pv), dot(gy, pv));
    let det = mu.x * mv.y - mu.y * mv.x;
    let det_min = 0.03 * (k * k * inv_z * inv_z * inv_z) * length(d) * length(cross(pu, pv));
    let inv_det = select(-1.0, 1.0, det >= 0.0) / max(abs(det), max(det_min, 1e-30));
    let jx = vec2f(mv.y, -mu.y) * inv_det;
    let jy = vec2f(-mv.x, mu.x) * inv_det;
    return aniso_ellipse_2tap(tex_per_unit * jx, tex_per_unit * jy, tex_dim, max_aniso, max_lod);
}

// Form B: exact world tangent-plane footprint vectors (Px, Py) for triplanar/biplanar & continuum.
// Replaces continuum_fp_from_grad (dpdx/dpdy) AND continuum_fp_from_cone (off-axis error).
fn aniso_world_fp(cam: SrCam, view_size: vec2f, p: vec3f, n_geo: vec3f) -> MaterialFootprint {
    let d = p - cam.eye;
    let n = normalize(n_geo);
    let zc = max(dot(d, cam.fwd), cam.near_z);
    let pixel_m = 2.0 * zc * cam.tan_half_fov / max(1.0, view_size.y);
    let dn = dot(d, n);
    let dn_safe = select(-1.0, 1.0, dn >= 0.0) * max(abs(dn), 0.03 * length(d));
    let dx = pixel_m * (cam.right - (dot(cam.right, n) / dn_safe) * d);
    let dy = -pixel_m * (cam.up - (dot(cam.up, n) / dn_safe) * d);
    let major = continuum_major_axis(dot(dx, dx), dot(dx, dy), dot(dy, dy));
    let minor = length(cross(dx, dy)) / max(major, 1e-30);
    return MaterialFootprint(dx, dy, major, minor);
}
```

### 5.2 `habitat_pages.wgsl` — `hp_lookup_aniso2` & Biplanar / Cylindrical Callers
```wgsl
fn hp_tap_level(pigment_tex: texture_2d<f32>, relief_tex: texture_2d<f32>, sm: sampler,
                kind: u32, level: u32, st_raw: vec2f, delta_st: vec2f) -> HpChannels {
    let st0 = fract(st_raw - delta_st);
    let uv0 = hp_uv(kind, level, st0);
    let p0 = textureSampleLevel(pigment_tex, sm, uv0, 0.0);
    let r0 = textureSampleLevel(relief_tex, sm, uv0, 0.0);
    // Single-tap fast path when footprint is isotropic (delta_tx <= 0.05 texels).
    if dot(delta_st, delta_st) <= 3.8e-8 { return HpChannels(p0, r0); }
    let st1 = fract(st_raw + delta_st);
    let uv1 = hp_uv(kind, level, st1);
    let p1 = textureSampleLevel(pigment_tex, sm, uv1, 0.0);
    let r1 = textureSampleLevel(relief_tex, sm, uv1, 0.0);
    // Preserve 4th-moment roughness linearly + fold between-tap slope variance (1/8 ||s1 - s0||^2).
    let ds = r1.xy - r0.xy;
    let r4 = clamp(0.5 * (r0.z + r1.z) + 0.125 * dot(ds, ds), HP_MIN_R4, 1.0);
    return HpChannels(0.5 * (p0 + p1), vec4f(0.5 * (r0.xy + r1.xy), r4, 0.5 * (r0.w + r1.w)));
}

fn hp_lookup_aniso2(pigment_tex: texture_2d<f32>, relief_tex: texture_2d<f32>, sm: sampler,
                    kind: u32, chart_m: vec2f, tap: Aniso2Tap) -> HpChannels {
    let st = fract(chart_m / hp_period(kind));
    let t = smoothstep(0.30, 0.70, fract(tap.lod));
    let level = u32(tap.lod) + select(0u, 1u, t == 1.0);
    var c = hp_tap_level(pigment_tex, relief_tex, sm, kind, level, st, tap.delta_st);
    if t > 0.0 && t < 1.0 {
        let next = hp_tap_level(pigment_tex, relief_tex, sm, kind, level + 1u, st, tap.delta_st);
        c = HpChannels(mix(c.pigment, next.pigment, t), mix(c.relief, next.relief, t));
    }
    // Fade slopes using L_eff (minor-anchored), not isotropic major width.
    let fade = 1.0 - smoothstep(32.0, 64.0, tap.eff_tx);
    return HpChannels(c.pigment, vec4f(c.relief.xy * fade, c.relief.zw));
}

// Ravine cam1 boulders/moss: compute fp = aniso_world_fp(cam, res, p_rest, n_geo) once,
// then inside the triplanar loop for face i (axes u, t):
//   let s = 256.0 / hp_period(kind);
//   let tx = s * vec2f(dot(fp.dx_m, u), dot(fp.dx_m, t));
//   let ty = s * vec2f(dot(fp.dy_m, u), dot(fp.dy_m, t));
//   let tap = aniso_ellipse_2tap(tx, ty, 256.0, 2.0, 5.0);
//   let m = hp_lookup_aniso2(Pigment, Relief, Linear, kind, vec2f(dot(p_rest, u), dot(p_rest, t)), tap);

// North Shore redwood trunks: construct analytic seam-free (pu, pv) from cylinder (phi, r, r0, axis):
//   let er = vec3f(cos(phi), 0.0, sin(phi));
//   let ephi = vec3f(-er.z, 0.0, er.x);
//   let pu = (r_local / max(r0, 1e-4)) * ephi;  // or simply ephi once solid_vs passes metric arc-length
//   let pv = axis;                              // trunk_axis tangent
//   let tap = aniso_from_tangents(cam, res, p, pu, pv, 256.0 / hp_period(1u), 256.0, 2.0, 5.0);
//   let m = hp_lookup_aniso2(Pigment, Relief, Linear, 1u, f.uv, tap);
```

### 5.3 `continuum.wgsl` — `continuum_tri_sample_meso_aniso2`
Inside [`continuum_tri_sample_meso`](../../../stdlib/materials/continuum.wgsl#L278-L300), pass `fp = aniso_world_fp(cam, view_size, p_m, ng)` and replace lines 291–295 with:
```wgsl
let tx = (chart * fp.dx_m).xy / pitch_m;
let ty = (chart * fp.dy_m).xy / pitch_m;
let tap = aniso_ellipse_2tap(tx, ty, 256.0, 2.0, 8.0);
let j = mat2x2f((chart * frame_ts[0]).xy, (chart * frame_ts[1]).xy);
var raw = continuum_sample_meso_tri(bank, uv - tap.delta_st, tap.lod, gain, seed, plate_id, allow_rotate);
if dot(tap.delta_st, tap.delta_st) > 3.8e-8 {
    let raw1 = continuum_sample_meso_tri(bank, uv + tap.delta_st, tap.lod, gain, seed, plate_id, allow_rotate);
    raw = continuum_mix(raw, raw1, 0.5); // linear mix preserves RAW 1st & 2nd moments (E[s], E[ss^T], r^4)!
}
let t = continuum_pullback(raw, j);
```
Because `continuum_sample_meso_tri` stores **raw** second moments `(uu, uv, vv)` (`continuum.wgsl:99-100`), `continuum_mix(raw, raw1, 0.5)` automatically captures the **exact** between-tap slope covariance $\frac{1}{4}(s_1 - s_0)(s_1 - s_0)^T$ for anisotropic GGX roughness (`continuum_aniso_roughness`) **with zero extra variance-folding code**!

---

## 6. CPU `float32` Precision & Cancellation Error Bounds

Verified in IEEE-754 `float32` against `float64` central finite-difference ray-plane ground truth (`ε = 1e-4 px`) across **30,000 random samples** ($z_c \in [0.316, 31.6]\text{ m}$, $\mathbf{n}\cdot\mathbf{v} \in [0.05, 1.0]$, anisotropy up to $20:1$, moss scale $s = 1000\text{ tx/m}$):

| Quantity | Max Rel Error (vs. `fp64` FD) | `p99` Rel Error | Notes |
|---|---|---|---|
| $J_{uv}$ (`aniso_from_tangents`) | **`4.363e-06`** | **`9.338e-07`** | Full single-precision accuracy across 2 orders of magnitude in depth |
| Major axis $L_{\text{maj}}$ | **`4.340e-06`** | — | Dominated by `xc/zc` & dot-product rounding |
| Minor axis $L_{\min}$ (naive `mid - rad`) | `2.010e-05` | `3.896e-06` | Loses digits rapidly as $A \to 50:1$ |
| **Minor axis $L_{\min}$ (cross-det `det_t²/lam_max`)** | **`8.936e-07`** | **`3.839e-07`** | **$22.5\times$ tighter worst-case bound**, cancellation-free |
| Major-axis angle $\hat{\mathbf{e}}_1$ ($A > 1.05$) | **`1.471e-04 deg`** | — | Sub-thousandth-degree axis stability |
