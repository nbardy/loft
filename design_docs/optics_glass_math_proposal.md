# First-Principles Mathematical Specification: Composable `stdlib/` Optics & Glass Primitives

> Historical proposal. See the [Gate 2 audit](ASTRA_GATE2_CODE_AUDIT.md) for the implemented contract.

**Status:** Stage 1 Proposal — Ready for Hostile Mathematical Critique Gate (`Astra 6.3`)
**Scope:** **0 LOC in `crates/`** — strictly composable, forkable `stdlib/` WGSL + Loft modules
**Target Worktree:** `feat/stdlib-optics-glass`
**Modules Specified:**
1. `stdlib/materials/edge_optics` (`edge_optics.wgsl` + `edge_optics.loft`)
2. `stdlib/materials/glass` (`glass.wgsl` + `glass.loft`)
3. `stdlib/post/light_wrap` (`light_wrap.wgsl` + `light_wrap.loft`)

---

## 0. Audit of Existing Loft Foundations & Defects Found

Before specifying new primitives, we audited the existing `stdlib/` and Serenity v4 prototype code so the new modules align with repository conventions and fix real mathematical bugs rather than wrapping them:

| File | Existing Symbol | Observation / Defect |
| :--- | :--- | :--- |
| `stdlib/materials/pbr_layers.wgsl` | `pbr_ggx_albedo`, `pbr_ggx_multiscatter` | **Exact algebraic cancellation bug:** `ab = vec2f(-1.04, 1.04) * a004 + r.zw`, so `ab.x + ab.y` cancels `a004` identically (`(-1.04 + 1.04) * a004 == 0`), reducing `pbr_ggx_albedo` to the angle-independent ramp `clamp(1.0 - 0.55 * rough, 0.28, 1.0)`. For height-correlated Smith GGX at `rough = 1.0`, exact directional albedo is `E(mu=0.02) = 0.907` and `E(mu=1.0) = 0.307`, while `pbr_ggx_albedo` returns `0.450` at both — causing an ~11× excess multi-scatter boost at rough grazing rims (`(1-E)/E = 1.22` vs `0.10`) and under-compensation at normal incidence. `pbr_ggx_multiscatter` is also view-only (non-reciprocal in direct lighting) and hard-capped at `2.2`. |
| `stdlib/materials/openpbr.wgsl` | `openpbr_fold_slope_variance`, `openpbr_specular_aa` | Computationally safe (`r' = (alpha^2 + 0.5 * trace)^(1/4)` implies `alpha'^2 = alpha^2 + 0.5 * trace`), **but** is isotropic only, loses principal curvature orientation across anisotropic pixel footprints, adds `0.5 * tr(Σ_s)` (half the exact Beckmann slope-variance match `tr(Σ_s)`), and has no variance clamp against 2×2 quad edge discontinuities or ray-cone fallback for path tracers. |
| `stdlib/materials/openpbr.wgsl` | `energy_compensation`, `op_dv`, `op_vndf`, `op_vndf_pdf`, `op_f82_fresnel`, `op_interface` | Reuse directly (`op_vndf` Dupuy–Benyoub spherical-cap sampler, `op_d`/`op_mask`/`op_dv` anisotropic GGX, `op_f82_fresnel`). Note `energy_compensation` is Turquin (2019), which is exact for single-bounce white-furnace IBL when `F == F0` but **non-reciprocal** in `(v, l)`. |
| `stdlib/materials/bsdf.loft` | `ggx_dv`, `ggx_ms`, `ggx`, `coat` | `ggx_ms(eo, ei, favg)` is the true **reciprocal** Kulla–Conty (2017) multi-scatter lobe; reuse its mathematical contract. Guard `1 - E_avg -> 0` when `alpha -> 0`. |
| `stdlib/materials/water.wgsl` | `tannin_transmittance`, `water_fresnel` | Unpolarized dielectric Fresnel with TIR, but lacks chromatic dispersion, `ct = sqrt(max(0.0, 1.0 - st2))` explicit guard, and equal-IOR degenerate bypass. |
| `stdlib/materials/surface_eval.wgsl` / `rolled_alloy.wgsl` | `AlloyFootprint`, `raFilter` | Explicit `(dx, dy)` footprint derivative contract for traced/non-fragment callers; adopt the same pattern in `edge_optics`. |
| `stdlib/sdf/shape_detail.loft` | `sdf_curvature_masks` | 6-tap central Laplacian approximates mean curvature `2H` only (assumes unit gradient `|∇d| = 1`); loses Gaussian curvature `K` and principal curvatures `(κ1, κ2)` needed to distinguish 1D tubes/edges (`K = 0, H > 0`) from 3D corners (`K > 0, H > 0`). |
| `stdlib/post/optics.wgsl` | `optics_luma`, `optics_halation_energy`, `optics_halation_tint`, `optics_halation_annular_weight` | Reuse Rec.709 `optics_luma` and Jimenez `C^1` quadratic breakthrough + firefly cap (`optics_halation_energy`). |
| `stdlib/post/stages_halation.wgsl` / `pipeline_fused.loft` | `stage_halation`, `fuse { ... }` | Composable `@compute` barrier stage model with `override` specialization constants; `light_wrap` integrates cleanly as a sibling barrier stage with `!(gain > 0.0)` bit-exact identity bypass. |
| `scenes/serenity_studies/inserts/surface.wgsl` & `finish.wgsl` | `contact()`, `watchVeil()`, `pane` branch | Scene-local prototypes containing hardcoded ship coordinates (`P.x - .172`, `P.y - .405 + .113*x`, `SceneDepth >= 1.0`). Notice `watchVeil()` correctly divides by the *unconditional* tap count (`20.0`) rather than uncovered count — preserving solid-angle linearity. Notice Serenity's pane dust uses ad-hoc `transmit *= 1 - 0.135*scatter` plus uncoupled `seen += scatter*(earth+warm)`, which can exceed energy conservation on bright rims. |

---

## Global Conventions & Notation

- **Coordinate / Radiance convention** (matches `openpbr.wgsl`): All BSDF direction vectors $\boldsymbol{\omega}_o$ (toward viewer / previous vertex) and $\boldsymbol{\omega}_i$ (toward light / next vertex) are **unit vectors pointing away from the shading interaction**.
- **Tangent frame:** Orthonormal right-handed basis $(\mathbf{t}, \mathbf{b}, \mathbf{n})$ with $\mathbf{n}$ oriented into the $\boldsymbol{\omega}_o$ hemisphere ($\mathbf{n}\cdot\boldsymbol{\omega}_o \ge 0$), except where explicit geometric normal $\mathbf{n}_g$ is specified for sidedness checks (`front_face = dot(n_g, wo) > 0`).
- **Roughness parameterization:** Perceptual roughness $r \in [r_{\min}, 1]$ ($r_{\min} = 0.02$ default for metals, $0.001$ minimum $\alpha$ floor matching `openpbr.wgsl`), squared **once** to Trowbridge–Reitz (GGX) shape parameter $\alpha = r^2$ (anisotropic $\boldsymbol{\alpha} = (\alpha_t, \alpha_b)$).
- **Wavelength units:** Nanometres ($\text{nm}$) for user parameters; micrometres ($\mu\text{m} = \text{nm} \cdot 10^{-3}$) inside Cauchy/Sellmeier equations to preserve `f32` precision.
- **Luminance weights:** Canonical Rec.709 $Y(\mathbf{c}) = 0.2126 c_r + 0.7152 c_g + 0.0722 c_b$ (matches `optics_luma`).
- **Spectral primaries (3-channel RGB fallback):** $\lambda_R = 650\text{ nm}$, $\lambda_G = 532\text{ nm}$, $\lambda_B = 450\text{ nm}$ (matches `bsdf.loft::airy`; within 2–10 nm of `pbr_layers.wgsl`).
- **Numeric hygiene:** All divisions guarded with explicit positive $\epsilon$; all `sqrt(x)` guarded with `max(x, 0.0)`; all `pow(x, p)` with `x >= 0` guarded with `max(x, 1e-6)` where required; IEEE-754 finite checks before spatial accumulation.

---

## 1. Module `stdlib/materials/edge_optics`

**Purpose:** Geometry-agnostic edge, chamfer, tube, and corner light-transport primitives working identically on **any SDF or triangle mesh** (rasterizer or path tracer, zero scene-specific coordinates).

### 1.1 Specular Antialiasing: Kaplanyan–Hill / Toksvig & Ray-Cone Fallback

#### 1.1.1 Tangent-Plane Normal-Slope Covariance (Anisotropic & Isotropic)

Let $\mathbf{n}_0 \in \mathbb{S}^2$ be the unit surface normal at the shading point, $(\mathbf{t}, \mathbf{b}, \mathbf{n}_0)$ its right-handed material tangent frame (with anisotropy axes along $\mathbf{t}, \mathbf{b}$), and $\mathbf{J}_n = [\partial_x \mathbf{n},\; \partial_y \mathbf{n}] \in \mathbb{R}^{3\times 2}$ the screen-space (or footprint-space) Jacobian of the unit normal field.

Since $\|\mathbf{n}\| \equiv 1$, both columns lie in $T_{\mathbf{n}_0}\mathbb{S}^2$. Project into the local tangent plane:
$$\mathbf{g}_x = \begin{bmatrix} \mathbf{t} \cdot \partial_x \mathbf{n} \\ \mathbf{b} \cdot \partial_x \mathbf{n} \end{bmatrix}, \qquad \mathbf{g}_y = \begin{bmatrix} \mathbf{t} \cdot \partial_y \mathbf{n} \\ \mathbf{b} \cdot \partial_y \mathbf{n} \end{bmatrix}$$

For a uniform pixel box filter $(x, y) \in [-\tfrac{1}{2}, \tfrac{1}{2}]^2$, $\mathbb{E}[x^2] = \mathbb{E}[y^2] = \tfrac{1}{12}$, $\mathbb{E}[xy] = 0$. The first-order normal-slope covariance matrix is:
$$\Sigma_s = c_k \left(\mathbf{g}_x \mathbf{g}_x^\top + \mathbf{g}_y \mathbf{g}_y^\top\right) = c_k \begin{bmatrix} g_{xx}^2 + g_{yx}^2 & g_{xx} g_{xy} + g_{yx} g_{yy} \\ g_{xx} g_{xy} + g_{yx} g_{yy} & g_{xy}^2 + g_{yy}^2 \end{bmatrix} \in \mathbb{S}_+^2$$
with default box-filter constant $c_k = \tfrac{1}{12}$ (or $c_k = \sigma_f^2$ for a Gaussian reconstruction filter of standard deviation $\sigma_f$ px).

**Mapping slope variance to GGX $\alpha^2$ (Kaplanyan & Hill 2016):**
A Beckmann NDF in slope coordinates $\mathbf{s} = (m_x/m_z, m_y/m_z)^\top$ has Gaussian density:
$$p_B(\mathbf{s}) = \frac{1}{\pi \alpha_t \alpha_b} \exp\!\left(-\frac{s_t^2}{\alpha_t^2} - \frac{s_b^2}{\alpha_b^2}\right) \implies \operatorname{Cov}(\mathbf{s}) = \frac{1}{2}\operatorname{diag}(\alpha_t^2, \alpha_b^2)$$
Matching the GGX peak curvature/density $D_{\text{GGX}}(\mathbf{n}) = D_B(\mathbf{n}) = \frac{1}{\pi \alpha_t \alpha_b}$ identifies the material shape matrix $\mathbf{A}_{\text{mat}} = \operatorname{diag}(\alpha_t^2, \alpha_b^2) = 2\,\operatorname{Cov}(\mathbf{s})$. Under convolution with an independent pixel-footprint slope perturbation of covariance $\Sigma_s$ (remembering that for microfacet reflection, $\mathbf{h} = \mathbf{m}$ directly — **not** $2\mathbf{m}$, which applies only to filtering an environment map in reflection-vector space):
$$\mathbf{A}_{\text{add}} = 2\,\kappa_s\,\Sigma_s$$
where $\kappa_s \ge 0$ is user AA strength (default `1.0`).

> **Note on Heavy-Tailed GGX Variance:** True $\mathbb{E}_{\text{GGX}}[\|\mathbf{s}\|^2] = +\infty$. Following Kaplanyan & Hill (2016), $\mathbf{A}_{\text{filt}} = \mathbf{A}_{\text{mat}} + 2\kappa_s \Sigma_s$ matches the Gaussian/vMF core second moment, so clamping $\mathbf{A}_{\text{add}}$ prevents grazing/edge over-blurring.

**Comparison to `openpbr.wgsl::openpbr_specular_aa`:**
For the isotropic limit $\Sigma_s = \sigma^2 \mathbf{I}_2$, $\mathrm{tr}(\Sigma_s) = 2\sigma^2$, so exact Beckmann variance matching gives:
$$\tilde{\alpha}^2 = \alpha^2 + \kappa_s\,\mathrm{tr}(\Sigma_s) = \alpha^2 + \kappa_s\,c_k\left(\|\mathbf{g}_x\|^2 + \|\mathbf{g}_y\|^2\right)$$
(Thus `openpbr.wgsl`'s `0.5 * trace` equals our formula at $\kappa_s = 0.5$.)

**Trace-Preserving Variance Clamp (Mandatory):**
Across geometric silhouette edges, a 2×2 pixel quad can straddle two unrelated primitives, making $\|\partial_x \mathbf{n}\| \sim O(1)$–$O(2)$. Let $\tau_{\max} \in [0, 1]$ (default $\tau_{\max} = 0.25$ in $\alpha^2$, i.e. added roughness $\Delta r \le \sqrt{0.5} \approx 0.707$ when $\alpha = 0$):
$$t = \operatorname{tr}(\mathbf{A}_{\text{add}}) = A_{00} + A_{11}, \qquad \mathbf{A}_{\text{add}}^{\text{clamped}} = \begin{cases} \mathbf{A}_{\text{add}} \cdot \dfrac{\tau_{\max}}{t} & t > \tau_{\max} \\ \mathbf{A}_{\text{add}} & t \le \tau_{\max} \end{cases}$$
Scaling uniformly preserves the principal anisotropy direction while bounding energy spread.

**Closed-Form 2×2 Anisotropic Eigendecomposition:**
Let $\mathbf{A}_{\text{filt}} = \mathbf{A}_{\text{mat}} + \mathbf{A}_{\text{add}}^{\text{clamped}} = \begin{bmatrix} a & c \\ c & b \end{bmatrix}$ (SPD). Define:
$$m = \frac{a + b}{2}, \qquad d = \sqrt{\left(\frac{a - b}{2}\right)^2 + c^2}$$
$$\tilde{\alpha}_t = \operatorname{clamp}\!\left(\sqrt{\max(m + d,\; 0)},\; \alpha_{\min},\; 1\right), \qquad \tilde{\alpha}_b = \operatorname{clamp}\!\left(\sqrt{\max(m - d,\; 0)},\; \alpha_{\min},\; 1\right)$$
If $d > 10^{-8}$, the rotated major tangent axis is $\tilde{\mathbf{t}} = \cos\phi\,\mathbf{t} + \sin\phi\,\mathbf{b}$, $\tilde{\mathbf{b}} = -\sin\phi\,\mathbf{t} + \cos\phi\,\mathbf{b}$ with $\phi = \tfrac{1}{2}\operatorname{atan2}(2c, a - b)$. If $d \le 10^{-8}$ (isotropic), keep $(\mathbf{t}, \mathbf{b})$ unchanged (zero branch-flip instability under camera roll!).
- **Axis-aligned fast path (for fixed-frame material callers):** $\tilde{\alpha}_t = \operatorname{clamp}(\sqrt{\alpha_t^2 + A_{00}^{\text{clamped}}}, \alpha_{\min}, 1)$, $\tilde{\alpha}_b = \operatorname{clamp}(\sqrt{\alpha_b^2 + A_{11}^{\text{clamped}}}, \alpha_{\min}, 1)$.

#### 1.1.2 Toksvig Normal-Length Equivalence (Filtered Normal Maps / Mips)

When given a linearly filtered (non-unit) average normal $\bar{\mathbf{n}}$ of length $\ell = \|\bar{\mathbf{n}}\| \in [0, 1]$ (e.g., normal mip pyramid or sub-texel SDF super-sample):
Under small tangent slopes $\mathbf{s} \sim \mathcal{N}(\mathbf{0}, \sigma^2 \mathbf{I}_2)$,
$$\ell = \mathbb{E}\!\left[(1 + \|\mathbf{s}\|^2)^{-1/2}\right] \approx 1 - \frac{1}{2}\mathbb{E}[\|\mathbf{s}\|^2] = 1 - \sigma^2 \implies \sigma^2 \approx \frac{1 - \ell}{\ell}$$
Matching Beckmann/GGX $\Delta \alpha^2 = 2\sigma^2$ yields the exact Toksvig update:
$$\Delta \alpha_{\text{Toksvig}}^2 = \min\!\left(\kappa_s \cdot \frac{2(1 - \ell)}{\max(\ell, \ell_{\min})},\; \tau_{\max}\right), \qquad \ell_{\min} = 0.05$$
(Cross-check with Toksvig 2005 Phong exponent $s' = \frac{s}{1 + s(1-\ell)/\ell}$ using $s = 2/\alpha^2$: $\frac{2}{\tilde{\alpha}^2} = \frac{2/\alpha^2}{1 + (2/\alpha^2)(1-\ell)/\ell} \iff \tilde{\alpha}^2 = \alpha^2 + \frac{2(1-\ell)}{\ell}$. Exact.)

#### 1.1.3 Path-Tracer / Raymarcher Fallback (Ray Cones + Weingarten Map)

In compute path tracers, raymarchers, and secondary bounce rays where `dpdx`/`dpdy` do not exist:
Propagate an Akenine-Möller et al. (2019/2021) ray cone with width $w(t) = w_0 + t\,\gamma$:
- Primary ray spread: $\gamma_0 = \frac{2\tan(\text{FOV}_y / 2)}{H}$ (radians per pixel).
- Curved reflection update: $\gamma' = \gamma + 2\kappa_n w$ where $\kappa_n$ is normal curvature along the plane of incidence ($\kappa_n > 0$ convex diverges, $\kappa_n < 0$ concave converges).
- Rough-bounce update: $\gamma' = \max(\gamma, \alpha_{\text{eff}})$.

At hit point $\mathbf{p}$ with ray direction $\hat{\mathbf{d}}$, let $\mu = \max(|\mathbf{n}_0 \cdot \hat{\mathbf{d}}|, \mu_{\min})$ ($\mu_{\min} = 0.05$ guards grazing blowup), and project $\hat{\mathbf{d}}$ onto $T_{\mathbf{n}_0}\mathbb{S}^2$ to form unit major axis $\hat{\mathbf{u}}_\parallel$ (fallback $\mathbf{t}$ when $|\mathbf{n}_0\cdot\hat{\mathbf{d}}| > 1 - 10^{-5}$) and orthogonal $\hat{\mathbf{u}}_\perp = \mathbf{n}_0 \times \hat{\mathbf{u}}_\parallel$. The tangent-plane position covariance of the elliptical ray footprint is:
$$\Sigma_p = c_k\left(\frac{w^2}{\mu^2}\hat{\mathbf{u}}_\parallel \hat{\mathbf{u}}_\parallel^\top + w^2 \hat{\mathbf{u}}_\perp \hat{\mathbf{u}}_\perp^\top\right)$$
Push forward linearly through the surface Weingarten shape operator $\mathbf{S} \in \mathbb{R}^{2\times 2}$ ($d\mathbf{n} = \mathbf{S}\,d\mathbf{p}$):
$$\Sigma_s^{\text{ray}} = \mathbf{S}\,\Sigma_p\,\mathbf{S}^\top, \qquad \mathbf{A}_{\text{add}}^{\text{ray}} = 2\,\kappa_s\,\mathbf{S}\,\Sigma_p\,\mathbf{S}^\top$$
**Sanity check (sphere of radius $R$, normal incidence):** $\mathbf{S} = \frac{1}{R}\mathbf{I}_2$, $\Sigma_p = c_k w^2 \mathbf{I}_2 \implies \mathbf{A}_{\text{add}}^{\text{ray}} = 2\kappa_s c_k \frac{w^2}{R^2}\mathbf{I}_2$, matching an angular footprint $\Delta\theta = w/R$. Pass $\mathbf{A}_{\text{add}}^{\text{ray}}$ through the **exact same** trace clamp and 2×2 eigendecomposition as §1.1.1.

#### 1.1.4 WGSL Uniform Control Flow Hazard

`dpdx(n)` and `dpdy(n)` **must** be invoked in **uniform control flow** before any material-ID or shading-branch `if`/`return`. All helpers split cleanly into:
- `edge_aa_cov_fragment(n, t, b, strength, clamp_max)` — called unconditionally at fragment entry.
- `edge_aa_cov_ray_cone(n, t, b, ray_dir, cone_width, S2x2, strength, clamp_max)` — safe in any `@compute` or divergent branch.
- `edge_aa_fold_aniso(alpha_t, alpha_b, t, b, cov_add)` — pure math, uniform-agnostic.

---

### 1.2 Conductor Grazing Fresnel & Energy-Conserving Multi-Scatter

#### 1.2.1 Exact Unpolarized Conductor Fresnel (Singularity-Free)

For an air-conductor interface ($n_1 = 1$, complex IOR $\tilde{n}_2 = n + i k$, $n > 0, k \ge 0$) and $\mu = \operatorname{clamp}(\boldsymbol{\omega}_o \cdot \mathbf{h}, 0, 1)$, $\sin^2\theta = \max(0, 1 - \mu^2)$:
$$u = n^2 - k^2 - \sin^2\theta, \qquad a^2 + b^2 = \sqrt{u^2 + 4 n^2 k^2}, \qquad a = \sqrt{\max\!\left(\frac{(a^2 + b^2) + u}{2},\; 0\right)}$$
To eliminate the $\tan\theta$ singularity at grazing incidence ($\mu \to 0$), multiply $R_p$'s ratio by $\mu^2 / \mu^2$:
$$R_s = \frac{(a^2 + b^2) - 2 a \mu + \mu^2}{\max((a^2 + b^2) + 2 a \mu + \mu^2,\; \epsilon_f)}$$
$$R_p = R_s \cdot \frac{(a^2 + b^2)\mu^2 - 2 a \mu \sin^2\theta + \sin^4\theta}{\max((a^2 + b^2)\mu^2 + 2 a \mu \sin^2\theta + \sin^4\theta,\; \epsilon_f)}$$
$$F_c(\mu; n, k) = \frac{1}{2}(R_s + R_p), \qquad \epsilon_f = 10^{-8}$$

**Properties verified numerically:**
- At $\mu = 0$: $\sin^2\theta = 1$, numerator = denominator = $1 \implies R_s = R_p = F_c = 1.00000$ (exact, zero `NaN`).
- At $\mu = 1$: $\sin^2\theta = 0$, $R_s = R_p = \frac{(n-1)^2 + k^2}{(n+1)^2 + k^2}$.
- Since $a \ge 0, \mu \ge 0, \sin^2\theta \ge 0$: $0 \le R_p \le R_s \le 1 \implies F_c \in [0, 1]$ everywhere.

**Artistic Gulbrandsen (2014) `(F0, edge_tint)` $\to$ `(n, k)` mapping** (per RGB channel, clamping $r = \operatorname{clamp}(F_0, 0, 0.999)$, $g = \operatorname{clamp}(\text{edge\_tint}, 0, 1)$):
$$n_{\min} = \frac{1 - r}{1 + r}, \quad n_{\max} = \frac{1 + \sqrt{r}}{1 - \sqrt{r}}, \quad n = g\,n_{\min} + (1 - g)\,n_{\max}, \quad k = \sqrt{\max\!\left(\frac{(n+1)^2 r - (n-1)^2}{1 - r},\; 0\right)}$$
(Verified: $g = 0$ gives dielectric limit $k = 0$; $g = 1$ gives pure reflector $n = n_{\min}, k = 2\sqrt{r}/(1+r)$.)

#### 1.2.2 Fast OpenPBR F82-Tint Fallback
When complex $(n, k)$ is not supplied, reuse `openpbr.wgsl::op_f82_fresnel(F0, clamp(edge_tint, 0, 1), mu)`, ensuring `saturate(...)` prevents overshoot above `1.0`.

#### 1.2.3 Multi-Scatter Energy Conservation: Reciprocal Kulla–Conty vs Turquin

Single-scatter GGX directional albedo (with $F \equiv 1$) and cosine-weighted hemispherical average are:
$$E(\mu, \alpha) = \int_{\Omega^+} f_{\text{ss}}(\boldsymbol{\omega}_o, \boldsymbol{\omega}_i; F \equiv 1)\,(\mathbf{n}\cdot\boldsymbol{\omega}_i)\,d\boldsymbol{\omega}_i \in (0, 1], \qquad E_{\text{avg}}(\alpha) = 2\int_0^1 E(\mu, \alpha)\,\mu\,d\mu \in (0, 1]$$
(For anisotropic $\alpha_t \ne \alpha_b$, use the effective geometric-mean $\bar{\alpha} = \sqrt{\alpha_t \alpha_b}$ for fast lookup, or exact `openpbr.wgsl::op_aniso_dfg` per hit in path-tracer mode.)

**CRITICAL:** Do **not** call `pbr_layers.wgsl::pbr_ggx_albedo` (see §0 cancellation bug). Supply an accurate **analytic or LUT** $E(\mu, r)$ matching height-correlated Smith GGX (e.g., Loft's existing `dfg_lookup(lut, mu, r)` = `dfg.x + dfg.y`, or `ggx_energy(rough, mu)` in `bsdf.loft`, or a verified polynomial fit with max error $< 0.01$ over $[0,1]^2$).

We specify **two** explicitly separated modes:

1. **Direct Lighting & Path Tracer — Kulla–Conty (2017) (Reciprocal, Exact Conservation):**
   Matches `stdlib/materials/bsdf.loft::ggx_ms`:
   $$f_{\text{ms}}(\boldsymbol{\omega}_o, \boldsymbol{\omega}_i) = \mathbf{F}_{\text{ms}} \cdot \frac{(1 - E(\mu_o, \alpha))(1 - E(\mu_i, \alpha))}{\pi\,(1 - E_{\text{avg}}(\alpha))}, \qquad \mathbf{F}_{\text{ms}} = \frac{\mathbf{F}_{\text{avg}}^2\,E_{\text{avg}}}{1 - \mathbf{F}_{\text{avg}}(1 - E_{\text{avg}})}$$
   - **Smooth-limit guard:** If $1 - E_{\text{avg}}(\alpha) < 10^{-5}$ (i.e. $\alpha \to 0$), return $f_{\text{ms}} = \mathbf{0}$ (exact limit, avoids $0/0$).
   - **Average Fresnel $\mathbf{F}_{\text{avg}}$:** For Schlick, exact analytic $\mathbf{F}_{\text{avg}} = \frac{1 + 20\mathbf{F}_0}{21}$. For conductor $(n, k)$ or F82 tint, 3-point Gauss–Legendre quadrature in $u = \mu^2$ (same nodes already used in `bsdf.loft::film`: $\mu \in \{0.335711, 0.707107, 0.941965\}$, weights $\{5, 8, 5\}/18$).
   - **Proof of Helmholtz Reciprocity:** $f_{\text{ms}}(\boldsymbol{\omega}_o, \boldsymbol{\omega}_i) \equiv f_{\text{ms}}(\boldsymbol{\omega}_i, \boldsymbol{\omega}_o)$ manifestly by symmetry in $(\mu_o, \mu_i)$.
   - **Proof of Energy Conservation (Pointwise):**
     For lossless $F \equiv 1$,
     $$\int_{\Omega^+} (f_{\text{ss}} + f_{\text{ms}})\mu_i\,d\boldsymbol{\omega}_i = E(\mu_o) + \frac{1 - E(\mu_o)}{1 - E_{\text{avg}}} \cdot 2\int_0^1 (1 - E(\mu_i))\mu_i\,d\mu_i = E(\mu_o) + (1 - E(\mu_o)) = 1$$
     For constant $F_0 \in [0, 1]$, since $1 - F_0(1 - E_{\text{avg}}) \ge E_{\text{avg}}$, we have $F_{\text{ms}} = \frac{F_0^2 E_{\text{avg}}}{1 - F_0(1 - E_{\text{avg}})} \le F_0 \le 1$, so:
     $$R(\mu_o) = E(\mu_o) F_0 + (1 - E(\mu_o)) F_{\text{ms}} \le F_0 \le 1 \qquad \forall\,\mu_o \in [0, 1]$$
     For angle-varying $F(\mu) \in [0, 1]$, $F_{\text{avg}} \in [0, 1] \implies F_{\text{ms}} \in [0, 1] \implies R(\mu_o) \le E(\mu_o) + (1 - E(\mu_o)) = 1$ strictly.

2. **IBL / Split-Sum Pre-Filter Only — Turquin (2019) (Non-Reciprocal, Explicitly Marked):**
   $$\mathbf{C}_{\text{T}}(\mu_o, \alpha, \mathbf{F}_0) = 1 + \mathbf{F}_0 \cdot \frac{1 - E(\mu_o, \alpha)}{\max(E(\mu_o, \alpha),\; 0.05)}$$
   - Exact furnace test at $F \equiv 1$: $E \cdot (1 + (1-E)/E) = 1$.
   - For $F_0 \in [0, 1]$: $E F_0 \cdot (1 + F_0(1-E)/E) = F_0 E + F_0^2(1-E) \le F_0 \le 1$.
   - **Must NOT be used** for bidirectional/adjoint path-tracing or direct-light NEE pairs where reciprocity is assumed.

**Why this eliminates both curved-tube artifacts:**
Evaluate $D$, $G_2$, and $E(\mu, \tilde{\alpha})$ at the **AA-filtered roughness $\tilde{\alpha}$** (§1.1). Unfiltered curved tubes spike $D \propto 1/\alpha^2$ into synthetic white strips; single-scatter GGX drops to dark rims where $E(\mu_o) < 1$. Pairing Kaplanyan–Hill AA with Kulla–Conty preserves integrated flux while eliminating both spikes and black edge bands.

---

### 1.3 Analytic Curvature, Micro-Bevel Grazing Rim & Crevice Darkening

#### 1.3.1 Exact SDF Mean & Gaussian Curvature $(H, K, \kappa_1, \kappa_2)$ from Hessian

Let $d: \mathbb{R}^3 \to \mathbb{R}$ be $C^2$ ($d < 0$ inside), $\mathbf{g} = \nabla d$, $\ell = \|\mathbf{g}\|$, $\mathbf{n} = \mathbf{g}/\max(\ell, \epsilon_g)$, and $\mathbf{H}_d = \nabla^2 d \in \mathbb{S}^3$. With tangent projector $\mathbf{P} = \mathbf{I}_3 - \mathbf{n}\mathbf{n}^\top$, the exact Weingarten shape operator on $T_p\mathcal{M}$ is:
$$\mathbf{S} = \frac{1}{\max(\ell, \epsilon_g)}\,\mathbf{P}\,\mathbf{H}_d\,\mathbf{P}$$
Sign check: sphere $d = \|\mathbf{p}\| - R \implies \mathbf{S} = +\frac{1}{R}\mathbf{P} \implies \kappa_1 = \kappa_2 = +\frac{1}{R} > 0$ (convex positive, concave negative).

Algebraic invariants (zero eigensolver required):
$$H = \frac{\kappa_1 + \kappa_2}{2} = \frac{1}{2\max(\ell, \epsilon_g)}\left(\operatorname{tr}(\mathbf{H}_d) - \mathbf{n}^\top \mathbf{H}_d \mathbf{n}\right)$$
$$\|\mathbf{S}\|_F^2 = \kappa_1^2 + \kappa_2^2 = \frac{1}{\max(\ell^2, \epsilon_g^2)}\left(\|\mathbf{H}_d\|_F^2 - 2\|\mathbf{H}_d \mathbf{n}\|^2 + (\mathbf{n}^\top \mathbf{H}_d \mathbf{n})^2\right)$$
$$K = \kappa_1 \kappa_2 = 2 H^2 - \frac{1}{2}\|\mathbf{S}\|_F^2$$
$$\Delta = \max\!\left(\frac{1}{2}\|\mathbf{S}\|_F^2 - H^2,\; 0\right), \qquad \kappa_1 = H + \sqrt{\Delta}, \qquad \kappa_2 = H - \sqrt{\Delta}$$

*(Sanity checks: Cylinder $\kappa_1 = 1/R, \kappa_2 = 0 \implies H = \frac{1}{2R}, \|\mathbf{S}\|_F^2 = \frac{1}{R^2}, K = 0$. Saddle $\kappa_1 = c, \kappa_2 = -c \implies H = 0, \|\mathbf{S}\|_F^2 = 2c^2, K = -c^2$.)*

**Finite-Difference Stencil:**
- Full Hessian (18 taps + $d_0$, step $h > 0$): central axial taps give $\mathbf{g}_i = \frac{d(\mathbf{p}+h\mathbf{e}_i)-d(\mathbf{p}-h\mathbf{e}_i)}{2h}$ and $\mathbf{H}_{ii} = \frac{d(\mathbf{p}+h\mathbf{e}_i)-2d_0+d(\mathbf{p}-h\mathbf{e}_i)}{h^2}$; 4 diagonal taps per plane give $\mathbf{H}_{ij} = \frac{d_{++}-d_{+-}-d_{-+}+d_{--}}{4h^2}$.
- Cheap 6-tap fallback (matches `shape_detail.loft::sdf_curvature_masks`): $H \approx \frac{\Delta d}{2 h^2}$ (assuming $\ell \approx 1$), $K$ unavailable (`0.0`).
- **Scale normalization (mandatory):** $\kappa$ has units $\text{m}^{-1}$. Always normalize against caller feature/bevel radius $r_b > 0$:
  $$\hat{H} = \operatorname{clamp}(H \cdot r_b,\; -\hat{\kappa}_{\max},\; \hat{\kappa}_{\max}), \qquad \hat{K} = \operatorname{clamp}(K \cdot r_b^2,\; -\hat{\kappa}_{\max}^2,\; \hat{\kappa}_{\max}^2)$$

#### 1.3.2 Triangle Mesh Weingarten Operator (No SDF Required)

In fragment shaders on arbitrary meshes, project screen-space Jacobians $\mathbf{J}_p = [\partial_x \mathbf{p}, \partial_y \mathbf{p}]$ and $\mathbf{J}_n = [\partial_x \mathbf{n}, \partial_y \mathbf{n}]$ into $(\mathbf{t}, \mathbf{b})$:
$$\mathbf{U}_p = \begin{bmatrix} \mathbf{t}^\top \mathbf{J}_p \\ \mathbf{b}^\top \mathbf{J}_p \end{bmatrix}, \qquad \mathbf{U}_n = \begin{bmatrix} \mathbf{t}^\top \mathbf{J}_n \\ \mathbf{b}^\top \mathbf{J}_n \end{bmatrix}$$
If $|\det \mathbf{U}_p| > \epsilon_p$ ($\epsilon_p = 10^{-10}\text{ m}^2$), compute the symmetrized shape operator:
$$\mathbf{S}_{\text{mesh}} = \frac{1}{2}\left(\mathbf{U}_n \mathbf{U}_p^{-1} + (\mathbf{U}_n \mathbf{U}_p^{-1})^\top\right) = \begin{bmatrix} s_{00} & s_{01} \\ s_{01} & s_{11} \end{bmatrix}$$
giving exact $H = \frac{1}{2}(s_{00} + s_{11})$ and $K = s_{00} s_{11} - s_{01}^2$. Also returns $\mathbf{S}_{\text{mesh}}$ directly for §1.1.3 ray-cone AA. If $|\det \mathbf{U}_p| \le \epsilon_p$, return $\mathbf{S}_{\text{mesh}} = \mathbf{0}$ (degenerate grazing triangle).

#### 1.3.3 Passive Micro-Bevel Grazing Rim Response & Crevice Hook

Dimensionless geometric masks:
$$m_{\text{edge}} = \operatorname{smootherstep}(0, 1, \max(\hat{H}, 0)), \quad m_{\text{corner}} = \operatorname{smootherstep}(0, 1, \max(\hat{K}, 0)), \quad m_{\text{conc}} = \operatorname{smootherstep}(0, 1, \max(-\hat{H}, 0))$$
*(Optional seam/bevel distance override: if mesh provides baked edge distance $d_{\text{edge}} \ge 0$, blend $m_{\text{edge}} = \max(m_{\text{edge}}, 1 - \operatorname{smootherstep}(0, w_b, d_{\text{edge}}))$.)*

- **Passive Micro-Bevel Grazing Lobe (NO unphysical additive white glow):**
  Instead of adding constant emission, perturb effective roughness and edge wear via a bounded broadening toward bevel micro-roughness $\alpha_b$ and Fresnel mix weight driven strictly by **incident radiance / local reflection** $L_{\text{env}}$:
  $$w_{\text{bevel}} = \operatorname{saturate}\!\left(k_e\,m_{\text{edge}} + k_c\,m_{\text{corner}}\right), \qquad \alpha_{\text{eff}} = \sqrt{\operatorname{mix}(\tilde{\alpha}^2,\; \max(\tilde{\alpha}^2, \alpha_b^2),\; w_{\text{bevel}})}$$
  $$L_{\text{rim}} = w_{\text{bevel}}\,(1 - \mu_o)^{p_{\text{rim}}}\,F(\mu_o)\,L_{\text{env}}(\mathbf{r}, \alpha_{\text{eff}})$$
  Strictly passive: when $L_{\text{env}} = 0$, $L_{\text{rim}} = 0$.
  **Conservation guard:** Because $L_{\text{rim}}$ represents energy redirected from grazing micro-facets along the chamfer rather than emitted light, blend against base specular by $L_{\text{spec,out}} = \operatorname{mix}(L_{\text{spec}}, \max(L_{\text{spec}}, L_{\text{rim}}), \beta_{\text{rim}})$ with $\beta_{\text{rim}} \in [0, 1]$, guaranteeing total outgoing factor $\le 1$ in a white furnace.

- **Crevice / Contact Darkening Hook:**
  Given optional external AO / screen-space contact factor $a_{\text{ext}} \in [0, 1]$ (e.g., generalized Serenity `contact()` or SDF AO):
  $$a_{\text{eff}} = a_{\text{ext}} \cdot \operatorname{mix}(1.0,\; a_{\min},\; m_{\text{conc}}), \qquad a_{\min} \in [0, 1]$$
  **Contract:** Multiply $a_{\text{eff}}$ onto **indirect/ambient irradiance only** — never double-shadow direct ray-traced or shadow-mapped lights. Optional dust roughness boost: $r_{\text{eff}} = \operatorname{mix}(r_{\text{eff}}, \max(r_{\text{eff}}, r_{\text{grime}}), m_{\text{conc}} \cdot g_{\text{dust}})$.

---

## 2. Module `stdlib/materials/glass`

**Purpose:** Physical dielectric refraction, chromatic dispersion, Total Internal Reflection (TIR), Beer–Lambert absorption, Walter (2007) rough microfacet transmission, and generic perimeter frost/dust — with **dual execution paths** for exact path tracers and fast raster screen-space refraction.

### 2.1 Snell Refraction & Chromatic Dispersion (Cauchy / Sellmeier)

#### 2.1.1 Interface Orientation & Singularity-Free Snell Direction

Let $\boldsymbol{\omega}_o$ point toward the viewer/previous vertex (in medium $\eta_o$), $\mathbf{n}_g$ be the outward geometric normal, and `front_face = dot(n_g, wo) > 0.0`. Set oriented normal $\mathbf{n} = \text{front\_face} ? \mathbf{n}_g : -\mathbf{n}_g$.
- Entering: $\eta_o = \eta_{\text{ext}}$, $\eta_i = \eta_{\text{int}}(\lambda)$.
- Exiting: $\eta_o = \eta_{\text{int}}(\lambda)$, $\eta_i = \eta_{\text{ext}}$.
- Equal-IOR bypass: if $|\eta_o - \eta_i| < 10^{-5}$, emit straight-through Dirac transmission $\boldsymbol{\omega}_t = -\boldsymbol{\omega}_o$, $F = 0$, avoiding $\mathbf{h}_u = \mathbf{0}$ singularities.

Given microfacet normal $\mathbf{h}$ (with $\mathbf{h}\cdot\mathbf{n} > 0$, $c_i = \operatorname{clamp}(\boldsymbol{\omega}_o \cdot \mathbf{h}, 0, 1)$) and relative index $\eta = \eta_o / \eta_i$:
$$\sin^2\theta_t = \eta^2 \max(0, 1 - c_i^2)$$
- If $\sin^2\theta_t \ge 1$: **Total Internal Reflection (TIR)** — no refracted ray exists (`has_refract = false`, $F = 1$).
- Else: $c_t = \sqrt{\max(0, 1 - \sin^2\theta_t)}$, and:
  $$\boldsymbol{\omega}_t = -\eta\,\boldsymbol{\omega}_o + (\eta\,c_i - c_t)\,\mathbf{h}$$
  Analytic unit length: $\|\boldsymbol{\omega}_t\|^2 = \eta^2(1 - c_i^2) + c_t^2 = 1$. Re-normalize only if $|\|\boldsymbol{\omega}_t\|^2 - 1| > 10^{-4}$ to prevent grazing drift.

#### 2.1.2 Cauchy 2-Term Dispersion from `(ior_d, abbe_number)`

Using exact Fraunhofer spectral lines ($\lambda_d = 0.5875618\;\mu\text{m}$, $\lambda_F = 0.4861327\;\mu\text{m}$, $\lambda_C = 0.6562725\;\mu\text{m}$):
$$\lambda_d^{-2} = 2.896629\;\mu\text{m}^{-2}, \qquad \Delta_{FC} = \lambda_F^{-2} - \lambda_C^{-2} = 1.909625\;\mu\text{m}^{-2}$$
From Abbe number $V_d = \frac{n_d - 1}{n_F - n_C}$ (clamped $V_d \ge 5.0$ when dispersion enabled; $V_d \to \infty$ or `dispersion == 0` bypasses to constant $n_d$):
$$B = \frac{n_d - 1}{V_d \cdot 1.909625}, \qquad A = n_d - 2.896629 \cdot B, \qquad n(\lambda_{\mu\text{m}}) = \max\!\left(A + \frac{B}{\lambda_{\mu\text{m}}^2},\; 1.0\right)$$
**Verified preset table** at primaries `(650, 532, 450) nm`:

| Preset | $n_d$ | $V_d$ | $A$ | $B$ ($\mu\text{m}^2$) | $(n_R, n_G, n_B)$ | Critical $\theta_c$ (air) |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: |
| Water | 1.3330 | 55.7 | 1.32393 | 0.003131 | (1.3313, 1.3350, 1.3394) | $48.61^\circ$ |
| Fused Silica | 1.45846 | 67.82 | 1.44821 | 0.003540 | (1.4566, 1.4607, 1.4657) | $43.29^\circ$ |
| N-BK7 Crown | 1.51680 | 64.17 | 1.50458 | 0.004217 | (1.5146, 1.5195, 1.5254) | $41.25^\circ$ |
| N-SF11 Flint | 1.78472 | 25.76 | 1.73851 | 0.015952 | (1.7763, 1.7949, 1.8173) | $34.08^\circ$ |
| Diamond | 2.4168 | 55.3 | 2.37794 | 0.013416 | (2.4097, 2.4253, 2.4442) | $24.44^\circ$ |

#### 2.1.3 Sellmeier 3-Term Dispersion (High-Precision Optical Presets)

$$n^2(\lambda_{\mu\text{m}}) = 1 + \sum_{k=1}^{3} \frac{B_k\,\lambda^2}{\lambda^2 - C_k}$$
**Domain guard (mandatory):** Enforce $\lambda \in [0.38, 0.78]\;\mu\text{m}$ and $\lambda^2 > \max_k C_k + 10^{-4}$ so no visible ray hits a UV/IR resonance pole; return `sqrt(max(n2, 1.0))`.

#### 2.1.4 Hero-Wavelength Stochastic Sampling (Wilkie et al. 2014)

For path tracers carrying $K = 4$ spectral lanes per ray:
1. Sample hero wavelength $\lambda_0 \sim \text{Uniform}(\lambda_{\min}, \lambda_{\max})$ ($\lambda_{\min} = 380\text{ nm}, \lambda_{\max} = 780\text{ nm}$, $\Delta\lambda = 400\text{ nm}$), and form stratified companions:
   $$\lambda_j = \lambda_{\min} + \left(\lambda_0 - \lambda_{\min} + j\,\frac{\Delta\lambda}{K}\right) \bmod \Delta\lambda, \qquad j \in \{0, 1, 2, 3\}$$
   *(Uniformly permute which lane acts as hero or keep lane 0 with uniform $\lambda_0$.)*
2. Sample ray direction $\boldsymbol{\omega}_i$ using hero wavelength $\lambda_0$'s IOR $n(\lambda_0)$.
3. **Dispersive Dirac/smooth glass** ($\alpha < \alpha_{\delta}$, $\alpha_{\delta} = 10^{-3}$): zero out companion lanes ($j = 1, 2, 3$) and scale hero lane throughput by $K$ (equivalently PDF ratio $p(\lambda_0) / (\tfrac{1}{K}\sum_k p(\lambda_k)) = K$). Expectation check: $\mathbb{E}_{\lambda_0}[\mathbf{c}(\lambda_0) L(\lambda_0)/p(\lambda_0)] = \int \mathbf{c}(\lambda) L(\lambda)\,d\lambda$.
4. **Dispersive rough microfacet glass** ($\alpha \ge \alpha_{\delta}$): keep all $K$ lanes alive and weight lane $j$ by Wilkie's **balance-heuristic average PDF**:
   $$W_j(\boldsymbol{\omega}_i) = \frac{f_t(\boldsymbol{\omega}_i \mid \lambda_j)\,|\boldsymbol{\omega}_i \cdot \mathbf{n}|}{\frac{1}{K}\sum_{k=0}^{K-1} p_t(\boldsymbol{\omega}_i \mid \lambda_k)}$$
   **Unbiasedness & Variance Bound:** Because the denominator is the exact mixture PDF $\bar{p} = \frac{1}{K}\sum_k p_t(\cdot \mid \lambda_k)$ over the $K$ lanes, $\mathbb{E}_{\lambda_0, \boldsymbol{\omega}_i}[W_j] = \int f_t(\boldsymbol{\omega}_i \mid \lambda_j)\,|\boldsymbol{\omega}_i\cdot\mathbf{n}|\,d\boldsymbol{\omega}_i$ identically, and $W_j$ never explodes when $p_t(\boldsymbol{\omega}_i \mid \lambda_0) \ll p_t(\boldsymbol{\omega}_i \mid \lambda_j)$.
5. **Deterministic 3-channel fallback** (raster/forward): evaluate Cauchy/Sellmeier at $(650, 532, 450)\text{ nm}$ explicitly to get `(ior_R, ior_G, ior_B)`.

---

### 2.2 Exact Unpolarized Dielectric Fresnel & TIR

Given $c_i = \operatorname{clamp}(\boldsymbol{\omega}_o \cdot \mathbf{h}, 0, 1)$, $\eta_o, \eta_i \ge 1$, $\eta = \eta_o / \eta_i$:
1. If $|\eta_o - \eta_i| < 10^{-5}$: return $F = 0$.
2. $\sin^2\theta_t = \eta^2 \max(0, 1 - c_i^2)$. If $\sin^2\theta_t \ge 1$: return $F = 1$ (TIR).
3. $c_t = \sqrt{\max(0, 1 - \sin^2\theta_t)}$:
   $$r_s = \frac{\eta_o c_i - \eta_i c_t}{\max(\eta_o c_i + \eta_i c_t,\; 10^{-7})}, \qquad r_p = \frac{\eta_i c_i - \eta_o c_t}{\max(\eta_i c_i + \eta_o c_t,\; 10^{-7})}, \qquad F(c_i; \eta_o, \eta_i) = \frac{1}{2}(r_s^2 + r_p^2)$$

**Critical-Angle & Singularity Verification:**
- **Grazing ($c_i \to 0^+$):** $r_s \to -1, r_p \to +1 \implies F \to 1$.
- **Critical angle ($\eta_o > \eta_i,\; c_t \to 0^+$):** $r_s \to +1, r_p \to +1 \implies F \to 1$, $C^0$-continuous with the TIR branch.
- **Brewster angle ($\eta_i c_i = \eta_o c_t$):** $r_p = 0$ cleanly, denominator $= 2\eta_i c_i > 0$.
- **Symmetry (Helmholtz):** $F(c_i; \eta_o, \eta_i) \equiv F(c_t; \eta_i, \eta_o)$ (swapping $(\eta_o, c_i) \leftrightarrow (\eta_i, c_t)$ simply negates $r_s, r_p$, leaving $r_s^2 + r_p^2$ invariant).
- **Range:** $0 \le F \le 1$ strictly.
- **Thick-edge chamfer glow:** On a beveled glass edge (e.g., $45^\circ$ chamfer, $n = 1.5168$), internal rays exceed $\theta_c = 41.25^\circ$, automatically triggering TIR (`F = 1`) and longer Beer–Lambert path lengths $d$, producing physically accurate green/cyan optical glass edges with zero fake edge masks.

---

### 2.3 Beer–Lambert Volumetric Spectral Absorption

$$T(\lambda, d) = \exp\!\left(-\sigma_a(\lambda) \cdot \max(d, 0)\right) \in (0, 1]$$
**Artist parameterization** from transmission color $\mathbf{c}_T \in [0, 1]^3$ at reference thickness $d_{\text{ref}} > 0$:
$$\sigma_a = -\frac{\ln\!\left(\max(\mathbf{c}_T,\; 10^{-5})\right)}{\max(d_{\text{ref}},\; 10^{-5})}$$
*(Caps max optical density per $d_{\text{ref}}$ to $11.51$, eliminating `Inf`/`NaN` at $\mathbf{c}_T = 0$.)*

- **Nested-dielectric medium stack (path tracer):** Maintain a priority-ordered stack of active media `(id, priority, ior, sigma_a)`. Integrate Beer–Lambert transmittance over **every** interior ray segment $d_k$ using the highest-priority active medium's $\sigma_a$ (supports glass-in-water, air bubbles, laminated panes).
- **Thin-walled single-shell approximation:** For a parallel-sided sheet of physical thickness $t_{\text{wall}} > 0$, effective path length is $d_{\text{eff}} = \frac{t_{\text{wall}}}{\max(|\mathbf{n}\cdot\boldsymbol{\omega}_t|,\; 0.25)}$ (the $0.25$ cosine floor caps oblique path length to $4\,t_{\text{wall}}$ for thin canopies where multiple internal bounces are omitted).

---

### 2.4 Walter (2007) GGX Microfacet Rough Transmission BSDF

#### 2.4.1 Transmission Half-Vector (Sign-Invariant)

Given $\boldsymbol{\omega}_o$ (side $\eta_o$, $\boldsymbol{\omega}_o\cdot\mathbf{n} > 0$) and $\boldsymbol{\omega}_i$ (side $\eta_i$, $\boldsymbol{\omega}_i\cdot\mathbf{n} < 0$), assuming $|\eta_o - \eta_i| \ge 10^{-5}$:
$$\mathbf{h}_u = -(\eta_o \boldsymbol{\omega}_o + \eta_i \boldsymbol{\omega}_i)$$
Guard $\|\mathbf{h}_u\|^2 > 10^{-12}$, then orient $\mathbf{h}$ into the macro normal hemisphere ($\mathbf{n}\cdot\mathbf{h} > 0$):
$$\mathbf{h} = \operatorname{sign}(\mathbf{h}_u \cdot \mathbf{n})\,\frac{\mathbf{h}_u}{\|\mathbf{h}_u\|}$$
*(Note: $\eta_o \boldsymbol{\omega}_o + \eta_i \boldsymbol{\omega}_i = (\eta_o(\boldsymbol{\omega}_o\cdot\mathbf{h}) + \eta_i(\boldsymbol{\omega}_i\cdot\mathbf{h}))\mathbf{h}$, so flipping $\mathbf{h}$ into $+\mathbf{n}$ works identically for both entering $\eta_i > \eta_o$ and exiting $\eta_i < \eta_o$!)*

**Validity test (mandatory):** Reject $\boldsymbol{\omega}_i$ (return `f = 0, pdf = 0`) if:
- $\mathbf{h}\cdot\boldsymbol{\omega}_o \le 0$ or $\mathbf{h}\cdot\boldsymbol{\omega}_i \ge 0$ (microfacet back-facing / same-side), OR
- $\eta_o^2 (1 - (\boldsymbol{\omega}_o\cdot\mathbf{h})^2) \ge \eta_i^2$ (inside TIR zone — forbidden for transmission!).

#### 2.4.2 Exact Jacobian $\left|\dfrac{\partial \boldsymbol{\omega}_h}{\partial \boldsymbol{\omega}_i}\right|$

Holding $\boldsymbol{\omega}_o$ fixed, $d\mathbf{h}_u = \pm \eta_i\,d\boldsymbol{\omega}_i$. Projecting $d\mathbf{h}_u$ onto $T_{\mathbf{h}}\mathbb{S}^2$ along an orthonormal basis $(\mathbf{u}_1 \perp \mathbf{h}, \mathbf{u}_2 \in \operatorname{span}(\mathbf{h}, \boldsymbol{\omega}_i))$ scales lengths by $\frac{\eta_i}{\|\mathbf{h}_u\|}$ and $\frac{\eta_i |\boldsymbol{\omega}_i\cdot\mathbf{h}|}{\|\mathbf{h}_u\|}$, giving:
$$\left|\frac{\partial \boldsymbol{\omega}_h}{\partial \boldsymbol{\omega}_i}\right| = \frac{\eta_i^2\,|\boldsymbol{\omega}_i \cdot \mathbf{h}|}{\|\eta_o \boldsymbol{\omega}_o + \eta_i \boldsymbol{\omega}_i\|^2} = \frac{\eta_i^2\,|\boldsymbol{\omega}_i \cdot \mathbf{h}|}{\max\!\left((\eta_o(\boldsymbol{\omega}_o\cdot\mathbf{h}) + \eta_i(\boldsymbol{\omega}_i\cdot\mathbf{h}))^2,\; 10^{-10}\right)}$$
*(Machine-verified by central finite differences: entering `1.0 → 1.5` rel. err `8.16e-7`; exiting `1.5 → 1.0` rel. err `1.94e-6`.)*

#### 2.4.3 BSDF Evaluation & Non-Symmetric Radiance Transport (Veach 1997)

With anisotropic GGX $D(\mathbf{h}; \boldsymbol{\alpha})$ (`op_d`) and height-correlated Smith masking-shadowing $G_2(\boldsymbol{\omega}_o, \boldsymbol{\omega}_i; \boldsymbol{\alpha})$:
- **Reflection lobe** ($\boldsymbol{\omega}_o\cdot\mathbf{n} > 0,\; \boldsymbol{\omega}_i\cdot\mathbf{n} > 0$, $\mathbf{h}_r = \operatorname{normalize}(\boldsymbol{\omega}_o + \boldsymbol{\omega}_i)$):
  $$f_r(\boldsymbol{\omega}_o, \boldsymbol{\omega}_i) = \frac{F(\boldsymbol{\omega}_o\cdot\mathbf{h}_r;\, \eta_o, \eta_i)\,G_2(\boldsymbol{\omega}_o, \boldsymbol{\omega}_i)\,D(\mathbf{h}_r)}{4\,|\boldsymbol{\omega}_o\cdot\mathbf{n}|\,|\boldsymbol{\omega}_i\cdot\mathbf{n}|}$$
- **Transmission lobe** ($\boldsymbol{\omega}_o\cdot\mathbf{n} > 0,\; \boldsymbol{\omega}_i\cdot\mathbf{n} < 0$, valid $\mathbf{h}_t$):
  $$f_t(\boldsymbol{\omega}_o \leftarrow \boldsymbol{\omega}_i) = s_{\text{rad}} \cdot \frac{|\boldsymbol{\omega}_i\cdot\mathbf{h}_t|\,|\boldsymbol{\omega}_o\cdot\mathbf{h}_t|}{|\boldsymbol{\omega}_i\cdot\mathbf{n}|\,|\boldsymbol{\omega}_o\cdot\mathbf{n}|} \cdot \frac{\eta_i^2\,(1 - F(\boldsymbol{\omega}_o\cdot\mathbf{h}_t;\, \eta_o, \eta_i))\,G_2(\boldsymbol{\omega}_o, \boldsymbol{\omega}_i)\,D(\mathbf{h}_t)}{\max\!\left((\eta_o(\boldsymbol{\omega}_o\cdot\mathbf{h}_t) + \eta_i(\boldsymbol{\omega}_i\cdot\mathbf{h}_t))^2,\; 10^{-10}\right)}$$
  where the **transport-mode radiance scaling factor** is:
  $$s_{\text{rad}} = \begin{cases} \dfrac{\eta_o^2}{\eta_i^2} & \text{`Radiance` mode (camera paths, matches Walter 2007 Eq. 21)} \\ 1.0 & \text{`Importance` mode (light paths / adjoint BDPT)} \end{cases}$$

**Check — Exact Basic-Radiance Reciprocity:**
In `Radiance` mode, the factor $\eta_i^2$ cancels against $s_{\text{rad}} = \eta_o^2/\eta_i^2$, leaving $\eta_o^2$ in the numerator. Dividing by $\eta_o^2$:
$$\frac{f_t^{\text{rad}}(\boldsymbol{\omega}_o \leftarrow \boldsymbol{\omega}_i)}{\eta_o^2} = \frac{|\boldsymbol{\omega}_i\cdot\mathbf{h}_t|\,|\boldsymbol{\omega}_o\cdot\mathbf{h}_t|}{|\boldsymbol{\omega}_i\cdot\mathbf{n}|\,|\boldsymbol{\omega}_o\cdot\mathbf{n}|} \cdot \frac{(1 - F)\,G_2\,D(\mathbf{h}_t)}{(\eta_o(\boldsymbol{\omega}_o\cdot\mathbf{h}_t) + \eta_i(\boldsymbol{\omega}_i\cdot\mathbf{h}_t))^2}$$
which is **manifestly symmetric** under $(\boldsymbol{\omega}_o, \eta_o) \leftrightarrow (\boldsymbol{\omega}_i, \eta_i)$! Thus $\eta_i^2 f_t^{\text{rad}}(\boldsymbol{\omega}_i \leftarrow \boldsymbol{\omega}_o) = \eta_o^2 f_t^{\text{rad}}(\boldsymbol{\omega}_o \leftarrow \boldsymbol{\omega}_i)$ (exact Veach non-symmetric adjoint reciprocity), and for a closed glass slab ($\text{air}\to\text{glass}\to\text{air}$) the round-trip scaling is $(1/n^2)\cdot n^2 = 1.0$.

#### 2.4.4 VNDF Sampling, Exact PDF & Energy Verification

Sample $\mathbf{h} \sim D_{\boldsymbol{\omega}_o}(\mathbf{h}) = \frac{G_1(\boldsymbol{\omega}_o)\,|\boldsymbol{\omega}_o\cdot\mathbf{h}|\,D(\mathbf{h})}{|\boldsymbol{\omega}_o\cdot\mathbf{n}|}$ using `openpbr.wgsl::op_vndf` (Dupuy & Benyoub). Evaluate exact $F = F(\boldsymbol{\omega}_o\cdot\mathbf{h}; \eta_o, \eta_i)$ **at the sampled microfacet normal $\mathbf{h}$**:
- **Reflection probability:** $p_r(\boldsymbol{\omega}_o, \mathbf{h}) = F$ (automatically $p_r \equiv 1.0$ under TIR!).
- With $\xi \sim U(0, 1)$: if $\xi < p_r$, reflect $\boldsymbol{\omega}_i = \operatorname{reflect}(-\boldsymbol{\omega}_o, \mathbf{h})$; else refract $\boldsymbol{\omega}_i = \operatorname{refract}(-\boldsymbol{\omega}_o, \mathbf{h}, \eta_o/\eta_i)$.
- **Exact solid-angle PDF** (evaluated with the *same* $F(\boldsymbol{\omega}_o\cdot\mathbf{h})$ inside `glass_bsdf_pdf`):
  $$p_r^{\text{pdf}}(\boldsymbol{\omega}_i) = F(\boldsymbol{\omega}_o\cdot\mathbf{h}_r)\,D_{\boldsymbol{\omega}_o}(\mathbf{h}_r)\,\frac{1}{4\,|\boldsymbol{\omega}_o\cdot\mathbf{h}_r|}$$
  $$p_t^{\text{pdf}}(\boldsymbol{\omega}_i) = (1 - F(\boldsymbol{\omega}_o\cdot\mathbf{h}_t))\,D_{\boldsymbol{\omega}_o}(\mathbf{h}_t)\,\left|\frac{\partial \boldsymbol{\omega}_h}{\partial \boldsymbol{\omega}_i}\right|$$
- **Estimator weights** (notice $F$ and $(1 - F)$ cancel identically — zero Fresnel fireflies!):
  $$W_r = \frac{f_r\,|\boldsymbol{\omega}_i\cdot\mathbf{n}|}{p_r^{\text{pdf}}} = \frac{G_2(\boldsymbol{\omega}_o, \boldsymbol{\omega}_i)}{G_1(\boldsymbol{\omega}_o)} \in [0, 1], \qquad W_t = \frac{f_t\,|\boldsymbol{\omega}_i\cdot\mathbf{n}|}{p_t^{\text{pdf}}} = s_{\text{rad}}\,\frac{G_2(\boldsymbol{\omega}_o, \boldsymbol{\omega}_i)}{G_1(\boldsymbol{\omega}_o)}$$
- **Strict Passivity ($R + T \le 1$):** Since $\int D_{\boldsymbol{\omega}_o}(\mathbf{h})\,d\boldsymbol{\omega}_h = 1$ and $G_2(\boldsymbol{\omega}_o, \boldsymbol{\omega}_i) \le G_1(\boldsymbol{\omega}_o)$ pointwise for height-correlated Smith masking-shadowing, in `Importance` mode ($s_{\text{rad}} = 1$):
  $$R + T = \int_{\mathbb{S}^2} (f_r + f_t)\,|\boldsymbol{\omega}_i\cdot\mathbf{n}|\,d\boldsymbol{\omega}_i = \mathbb{E}_{\mathbf{h} \sim D_{\boldsymbol{\omega}_o}}\!\left[F\frac{G_2}{G_1} + (1 - F)\frac{G_2}{G_1}\right] \le 1$$
  *(Note: single-scatter Walter GGX loses energy at high roughness $\alpha > 0.3$ where $G_2 < G_1$; a future Imageworks/Kulla–Conty rough-dielectric multi-scatter LUT can optionally replenish it without altering this exact base contract.)*
- **Smooth/Dirac Branch:** If $\max(\alpha_t, \alpha_b) < 10^{-3}$, use exact macro-normal specular reflection/refraction (`is_delta = true`, `glass_bsdf_eval = 0`, `glass_bsdf_pdf = 0` for NEE), preventing $1/\alpha^2$ singularities.

---

### 2.5 Generic Laminated Edge-Scatter / Perimeter Frost & Dust

Generalizes Serenity's hardcoded 32 mm cockpit-gasket dust band (`scenes/serenity_studies/inserts/surface.wgsl:786-805`) to **any** signed distance $d_{\text{edge}} \in \mathbb{R}$ from a pane perimeter/frame/gasket ($d_{\text{edge}} = 0$ at gasket, $> 0$ inward toward glass center):

Parameters: `(d_edge, width_m, bleed_m, grit, density, albedo_dust, frost_rough, graze_floor)`:
$$b(d_{\text{edge}}) = \left(1 - \operatorname{smootherstep}(0,\; \max(w, 10^{-5}),\; d_{\text{edge}})\right) \cdot \operatorname{smoothstep}(-\max(w_{\text{bleed}}, 10^{-5}),\; 0,\; d_{\text{edge}})$$
Optical thickness through the thin surface dust/frost film at view cosine $\mu_o = \operatorname{clamp}(\boldsymbol{\omega}_o\cdot\mathbf{n}, 0, 1)$:
$$\tau_{\text{dust}}(\mu_o) = \rho_0\,b(d_{\text{edge}})\,\operatorname{saturate}(g)\,\left(\gamma_0 + (1 - \gamma_0)(1 - \mu_o)\right), \qquad \gamma_0 \in [0, 1]$$
*(Or unbounded slab form $\frac{\rho_0 b g}{\max(\mu_o, 0.2)}$ for thicker frosted laminates.)*

**Energy-conserving dust coupling (fixes Serenity's ad-hoc additive leak):**
$$T_{\text{dust}} = \exp(-\tau_{\text{dust}}) \in (0, 1]$$
$$\alpha_{\text{eff}} = \operatorname{clamp}\!\left(\sqrt{\alpha_{\text{glass}}^2 + b \cdot \alpha_{\text{frost}}^2},\; \alpha_{\min},\; 1\right)$$
$$L_{\text{out}} = T_{\text{dust}}\,L_{\text{through}} + (1 - T_{\text{dust}})\,\mathbf{a}_{\text{dust}}\,\frac{E_{\text{in}}}{\pi}$$
Check: for $\mathbf{a}_{\text{dust}} \in [0, 1]^3$, total weight $T_{\text{dust}} + (1 - T_{\text{dust}})\,\mathbf{a}_{\text{dust}} \le 1$ strictly. (Serenity recovers visually with `width_m = 0.032`, `bleed_m = 0.025`, `grit = 0.38 + 0.39*n1 + 0.23*n2`, `graze_floor = 0.45`.)

---

### 2.6 Dual-Path Execution API: Path Tracer vs Fast Raster Screen-Space Refraction

- **Path A — Path Tracer (`glass_bsdf_eval`, `glass_bsdf_pdf`, `glass_bsdf_sample`):** Exact §§2.1–2.5 including hero-wavelength dispersion, TIR, Beer–Lambert medium stack, and Walter 2007 VNDF.
- **Path B — Raster Screen-Space Refraction (`glass_screen_refract`):**
  Inputs: `bg_hdr`, `bg_depth` (linear view depth), fragment `(P_world, N_world, V_world, uv_fg, z_fg, thickness_m)`, `view_proj`, `env_fallback`, `(ior_d, abbe_number, sigma_a, rough)`.
  1. Compute 3-channel RGB Snell refracted directions $\boldsymbol{\omega}_{t,c}$ ($c \in \{R, G, B\}$) via Cauchy at `(650, 532, 450) nm` (bypass to single direction when dispersion disabled).
  2. Exit offset distance: $d_{\text{eff},c} = \frac{t_{\text{wall}}}{\max(|\mathbf{n}\cdot\boldsymbol{\omega}_{t,c}|,\; 0.25)}$. Project $\mathbf{p}_{\text{exit},c} = \mathbf{P}_{\text{world}} + \boldsymbol{\omega}_{t,c} \cdot d_{\text{eff},c}$ via `view_proj` to screen UV $\mathbf{u}_c$ (guard $|w_{\text{clip}}| > 10^{-5}$).
  3. **Foreground-Leak Depth Guard (mandatory):** For each channel $c$:
     - Border fade: $w_{\text{edge},c} = \operatorname{smoothstep}(0, \delta_u, \min(u_x, 1-u_x, u_y, 1-u_y))$.
     - Sample background depth $z_{s,c} = Z_{\text{lin}}(\mathbf{u}_c)$.
     - Reject **strictly** if $z_{s,c} \le z_{\text{fg}} + \epsilon_z$ ($\epsilon_z = \max(10^{-3}, 0.002\,z_{\text{fg}})$): a closer foreground tube/frame must **never** leak into refracted background!
     - Optional finite-thickness solid guard: if `max_thickness_m > 0`, also reject/fade if $z_{s,c} - z_{\text{fg}} > z_{\max}$ (disabled for architectural windows/canopies looking at distant sky).
     - Valid weight: $w_c = w_{\text{edge},c} \cdot \mathbf{1}[z_{s,c} > z_{\text{fg}} + \epsilon_z]$.
  4. Sample background radiance $L_{\text{bg},c}$ at $\mathbf{u}_c$ (optional blur mip proportional to $\alpha \cdot d_{\text{eff}}$), and fall back invalid weight $(1 - w_c)$ to unrefracted $\mathbf{u}_0$ (only if $Z_{\text{lin}}(\mathbf{u}_0) > z_{\text{fg}} + \epsilon_z$) or environment fallback $L_{\text{env}}(\boldsymbol{\omega}_{t,c})$.
  5. Apply exact unpolarized Fresnel $F_c$ and Beer–Lambert transmittance $T_c = e^{-\sigma_{a,c} d_{\text{eff},c}}$:
     $$L_{\text{out},c} = F_c\,L_{\text{refl},c} + (1 - F_c)\,T_c\,\operatorname{mix}\!\left(L_{\text{fallback},c},\; L_{\text{bg},c},\; w_c\right)$$
     Pass through §2.5 perimeter dust coupling when `d_edge` is supplied.

---

## 3. Module `stdlib/post/light_wrap`

**Purpose:** Geometry-agnostic optical edge light-wrap & spectral veiling glare operating solely on HDR `Color` + `Depth` buffers — works identically on **every** Loft renderer and meta-engine.

### 3.1 Exact Depth-Discontinuity Separation (`depth_bg >> depth_fg`)

Convert raw hardware depth to **positive linear view depth** $z > 0$ (supporting standard Z `[0,1]`, reverse-Z `[1,0]`, and infinite far plane $z_{\infty} = 10^{30}$). Let $z_c = Z(\mathbf{x})$ and $\mathbf{L}_c = \mathbf{L}(\mathbf{x})$ at the center pixel, and $z_y = Z(\mathbf{y})$, $\mathbf{L}_y = \mathbf{L}(\mathbf{y})$ at kernel tap $\mathbf{y} = \mathbf{x} + \mathbf{o}_k$.

Define the scale-invariant **relative depth jump**:
$$\delta_z(\mathbf{x}, \mathbf{y}) = \frac{z_y - z_c}{\max(z_c,\; z_{\min})}, \qquad z_{\min} = 10^{-3}\text{ m}$$
Smooth behind-silhouette gate ($0 \le \delta_{\text{lo}} < \delta_{\text{hi}}$, defaults $\delta_{\text{lo}} = 0.08$, $\delta_{\text{hi}} = 0.35$):
$$g_z(\mathbf{x}, \mathbf{y}) = \begin{cases}
0 & z_c \ge z_{\infty} \text{ (sky never receives wrap)} \\
1 & z_c < z_{\infty} \text{ and } z_y \ge z_{\infty} \text{ (sky behind solid foreground)} \\
\operatorname{smoothstep}(\delta_{\text{lo}},\; \delta_{\text{hi}},\; \delta_z(\mathbf{x}, \mathbf{y})) & \text{both finite}
\end{cases}$$

**Structural anti-bleed guarantees:**
1. **Foreground onto background ($z_y < z_c$):** $\delta_z < 0 \implies g_z \equiv 0$. Zero foreground bleed onto dark background.
2. **Flat interior surfaces ($z_y \approx z_c$):** $|\delta_z| \ll \delta_{\text{lo}} \implies g_z \equiv 0$. Zero loss of interior micro-contrast.
3. **Bright background behind dark foreground ($z_y \gg z_c$):** $g_z \to 1$. Optical diffraction wraps smoothly across thin tubes, corners, pillars, hulls, and glass frames.

### 3.2 Luminance Contrast Gate & Firefly Limiter

Only **brighter** background radiance wraps across darker foreground silhouettes:
$$Y_c = Y(\mathbf{L}_c), \qquad Y_y = Y(\mathbf{L}_y)$$
$$\Delta Y = \max\!\left(Y_y - \tau_{\text{rel}}\,Y_c - \tau_{\text{abs}},\; 0\right)$$
(Default $\tau_{\text{rel}} = 1.0$, $\tau_{\text{abs}} = 0.05$; setting $\tau_{\text{rel}} = 0$ recovers pure geometric veiling glare like Serenity `watchVeil()`.)
Optional firefly limiter (reuses rational knee or `optics_halation_energy` with peak cap $L_{\max}$, default `16.0`):
$$\Delta \mathbf{L}_{y \to x} = \min\!\left(\mathbf{L}_y \cdot \frac{\Delta Y}{\max(Y_y,\; 10^{-6})},\; \vec{L}_{\max}\right)$$
**IEEE-754 non-finite guard** (matches `forward_film.wgsl::resolve`): test `all((bitcast<vec3u>(L_y) & vec3u(0x7f800000u)) != vec3u(0x7f800000u))`. Invalid taps contribute `vec3f(0.0)` to the numerator while leaving the PSF denominator $Z_s$ **unchanged**.

### 3.3 Two-Scale Radial / Anisotropic Optical PSF & Spectral Bleed

Resolution-invariant pixel scale: $s_{\text{res}} = \operatorname{clamp}(H / 1080.0,\; 0.5,\; 4.0)$.
- **Scale 1 (tight aperture edge diffraction):** $r_{0,1} = r_1 \cdot s_{\text{res}}$ (default $r_1 = 1.8\text{ px}$).
- **Scale 2 (broad veiling glare tail):** $r_{0,2} = r_2 \cdot s_{\text{res}}$ (default $r_2 = 10.0\text{ px}$).
- **Optional anisotropic / anamorphic metric:** For aspect $a_{\text{aniso}} \ge 1$ along axis angle $\theta_a$, transform tap offset $\mathbf{o}_k$:
  $$\tilde{\mathbf{o}}_k = \operatorname{diag}\!\left(\frac{1}{a_{\text{aniso}}},\; 1\right)\mathbf{R}(-\theta_a)\,\mathbf{o}_k$$
  (Reduces identically to $\|\mathbf{o}_k\|$ when $a_{\text{aniso}} = 1$.)
- **Deterministic golden-angle Fibonacci disc sampling** (16 taps tight + 20 taps wide, or 24 fused; zero temporal jitter/noise, zero ring banding):
  $$\mathbf{o}_k = R_s \sqrt{\frac{k + 0.5}{N_s}}\,\bigl(\cos(k\,\phi_G),\; \sin(k\,\phi_G)\bigr), \qquad \phi_G = 2.39996323\text{ rad}$$
- **Per-channel chromatic PSF radius (optional lateral spectral bleed):**
  Scale radius per RGB channel by $\boldsymbol{\kappa}_\lambda = (\kappa_R, \kappa_G, \kappa_B)$ (default `(1.0, 1.0, 1.0)` neutral; subtle optical diffraction preset `(1.16, 1.00, 0.87)`):
  $$K_{s,c}(\mathbf{o}_k) = \exp\!\left(-\frac{\|\tilde{\mathbf{o}}_k\|}{r_{0,s}\,\kappa_c}\right), \qquad Z_{s,c} = \sum_{k=1}^{N_s} K_{s,c}(\mathbf{o}_k)$$

> **CRITICAL NORMALIZATION RULE:** Divide by the **unconditional full-kernel sum $Z_{s,c}$**, NEVER by the gated sum $\sum g_z K_{s,c}$. Dividing by the gated sum amplifies a single 1-pixel background peek behind a foreground corner to full weight `1.0`, causing violent temporal popping. Unconditional normalization yields the exact uncovered PSF solid-angle fraction (generalizing `watchVeil()`'s `/ 20.0`).

Two-scale convex combination ($\beta \in [0, 1]$, default `0.45`):
$$\mathbf{W}_s = \frac{1}{\max(\mathbf{Z}_s, 10^{-6})} \sum_{k=1}^{N_s} g_z(\mathbf{x}, \mathbf{x} + \mathbf{o}_k)\,\mathbf{K}_s(\mathbf{o}_k)\,\Delta\mathbf{L}_{k \to x}$$
$$\mathbf{W}(\mathbf{x}) = (1 - \beta)\,\mathbf{W}_1(\mathbf{x}) + \beta\,\mathbf{W}_2(\mathbf{x})$$
$$\bar{g}_z(\mathbf{x}) = (1 - \beta)\,\frac{\sum g_z K_{1,G}}{Z_{1,G}} + \beta\,\frac{\sum g_z K_{2,G}}{Z_{2,G}} \in [0, 1]$$

### 3.4 Energy Budget & Composition Modes

With overall wrap strength $\gamma \ge 0$ and spectral lens tint $\mathbf{T}_{\text{spec}} \in [0, 1]^3$ (default `(1, 1, 1)` neutral; Vision3 base-bounce option `(1.0, 0.24, 0.03)`):
1. **Conserving Veiling Mode (`mode = 0`, physical lens PSF):**
   $$\mathbf{L}_{\text{out}} = \bigl(1 - \operatorname{saturate}(\gamma)\,\bar{g}_z\bigr)\,\mathbf{L}_c + \operatorname{saturate}(\gamma)\,\mathbf{T}_{\text{spec}} \odot \mathbf{W}(\mathbf{x})$$
   *Proof of boundedness:* For uniform radiance $\mathbf{L}_c = \mathbf{L}_y = L_0$, $\tau = 0$, $\mathbf{T}_{\text{spec}} = 1$: $\mathbf{W} = \bar{g}_z L_0 \implies \mathbf{L}_{\text{out}} = (1 - \gamma\bar{g}_z)L_0 + \gamma\bar{g}_z L_0 = L_0$ identically.
2. **Additive Glare Mode (`mode = 1`, artistic bloom-compatible):**
   $$\mathbf{L}_{\text{out}} = \mathbf{L}_c + \gamma\,\mathbf{T}_{\text{spec}} \odot \mathbf{W}(\mathbf{x})$$
   *(Recommended $\gamma \le 0.50$; bounded by $L_{\max}$ firefly cap.)*

### 3.5 Exact `0.0` Identity Guarantee (Bit-Exact When Disabled)

Before **any** texture tap, depth conversion, or floating-point op:
```wgsl
if (!(wrap_gain > 0.0)) {
    return center_hdr;
}
```
Notice `!(wrap_gain > 0.0)` catches `+0.0`, `-0.0`, negative values, **and `NaN`**, guaranteeing **bit-exact** pass-through hashes across every existing Loft `fuse { ... }` schedule when disabled.

---

## 4. Summary of Numerical Hazards & Mitigations

| # | Hazard | Trigger | Mitigation Specified |
| :-: | :--- | :--- | :--- |
| 1 | `pbr_ggx_albedo` view-angle cancellation | Existing `pbr_layers.wgsl` lines 12–14 | Replace with accurate `E(mu, alpha)` LUT/fit matching height-correlated Smith GGX (§1.2.3). |
| 2 | `dpdx`/`dpdy` non-uniform UB & silhouette spikes | Divergent branch or 2×2 quad crossing edge | Evaluate in uniform control flow unconditionally; trace-preserving clamp $\tau_{\max}$ (§1.1.1). |
| 3 | Conductor `tan(theta)` blowup | Grazing incidence $\mu \to 0$ | Numerator/denominator multiplied by $\mu^2$; exact `1.0` at $\mu = 0$ (§1.2.1). |
| 4 | Kulla–Conty `0/0` | Smooth mirror limit $\alpha \to 0$, $E_{\text{avg}} \to 1$ | Return `0.0` when $1 - E_{\text{avg}} < 10^{-5}$ (§1.2.3). |
| 5 | Mesh Weingarten singular inversion | Grazing degenerate triangle $|\det \mathbf{U}_p| \to 0$ | Guard $|\det \mathbf{U}_p| > 10^{-10}\text{ m}^2$; else return $\mathbf{S} = \mathbf{0}$ (§1.3.2). |
| 6 | Half-vector zero division in Walter 2007 | Equal IOR $\eta_o = \eta_i$ or invalid side | Bypass $|\eta_o - \eta_i| < 10^{-5}$ as Dirac pass-through; guard $\|\mathbf{h}_u\|^2 > 10^{-12}$ (§2.1.1, §2.4.1). |
| 7 | Inverted `eta_o^2 / eta_i^2` radiance scaling | Confusing camera vs light transport | Explicitly parameterized `Radiance` vs `Importance` `s_rad`; proved Veach reciprocity & slab cancellation (§2.4.3). |
| 8 | Rough dispersive hero-PDF variance blowup | $p_t(\boldsymbol{\omega}_i \mid \lambda_0) \ll p_t(\boldsymbol{\omega}_i \mid \lambda_j)$ | Balance-heuristic average PDF $\frac{1}{K}\sum_k p_t(\boldsymbol{\omega}_i \mid \lambda_k)$ (§2.1.4). |
| 9 | Sellmeier resonance pole | Out-of-band wavelength $\lambda^2 \approx C_k$ | Clamp $\lambda \in [0.38, 0.78]\;\mu\text{m}$ and guard $\lambda^2 > \max_k C_k + 10^{-4}$ (§2.1.3). |
| 10 | Screen-space refraction foreground leak | Closer pillar/frame at refracted UV $\mathbf{u}_c$ | Strict depth check $z_{s,c} > z_{\text{fg}} + \epsilon_z$; border fade to unrefracted bg/env (§2.6). |
| 11 | Light-wrap single-pixel pop & NaN poisoning | Dividing by gated sum or corrupt HDR tap | Normalize by unconditional $Z_{s,c}$; IEEE-754 finite mask before accumulation (§3.2–§3.3). |
| 12 | Disabled light-wrap hash drift | `-0.0` or `NaN` gain running taps | Early-out `if (!(wrap_gain > 0.0)) { return center_hdr; }` before any tap (§3.5). |

---

## 5. Planned `stdlib/` File & Verification Footprint (Stage 2)

1. **`stdlib/materials/edge_optics.wgsl` + `.loft`** — `edge_aa_cov_fragment`, `edge_aa_cov_ray_cone`, `edge_aa_fold_aniso`, `edge_aa_toksvig`, `edge_conductor_fresnel`, `edge_gulbrandsen_nk`, `edge_ggx_kulla_conty`, `edge_ggx_turquin_ibl`, `edge_sdf_curvature_hessian`, `edge_mesh_curvature`, `edge_bevel_rim`, `edge_crevice_ao`.
2. **`stdlib/materials/glass.wgsl` + `.loft`** — `glass_cauchy_ior`, `glass_sellmeier_ior`, `glass_dielectric_fresnel`, `glass_refract_dir`, `glass_beer_lambert`, `glass_sigma_from_color`, `glass_edge_dust`, `glass_bsdf_eval`, `glass_bsdf_pdf`, `glass_bsdf_sample`, `glass_screen_refract`.
3. **`stdlib/post/light_wrap.wgsl` + `.loft`** — `light_wrap_depth_gate`, `light_wrap_psf`, `stage_light_wrap` (`@compute` barrier stage matching `stages_halation.wgsl` for `fuse { ... }` schedules).
4. **Stage 2 verification suite (CPU + GPU tests in `tests/`):**
   - White-furnace tests for Kulla–Conty (`max |R - 1| < 1e-2` across `mu`, `rough`), Walter 2007 glass ball in uniform env (`mean == 1.0`), and conserving light-wrap on uniform field.
   - Helmholtz reciprocity & Veach adjoint checks (`eta_o^2 f_t(o<-i) == eta_i^2 f_t(i<-o)` to `< 1e-5`).
   - Monte Carlo PDF normalization integral checks ($\int p(\boldsymbol{\omega}_i)\,d\boldsymbol{\omega}_i = 1.000 \pm 0.005$ across entering/exiting/rough/TIR cases).
   - Finite-difference Jacobian checks & analytic edge-case sweep (`mu = 0`, `critical angle`, `equal IOR`, `alpha -> 0`, `wrap_gain = 0.0 / -0.0 / NaN`).
   - Bit-exact hash check verifying existing post pipelines are unchanged with `wrap_gain = 0.0`.
