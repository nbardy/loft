# Helium-H12 · `aniso_footprint.wgsl` × GNM UV-Stretch Skin Adapter Audit

**Date:** 2026-12-29 · **Role:** Helium-H12 (read-only code audit; adapter specified below as a drop-in WGSL blueprint)
**Primary sources:**
- [`stdlib/materials/aniso_footprint.wgsl`](../../../stdlib/materials/aniso_footprint.wgsl) (96 LOC, 0 imports, 0 bindings, 0 `dpdx`/`dpdy`/`fwidth`)
- [`stdlib/materials/openpbr.wgsl`](../../../stdlib/materials/openpbr.wgsl) (`openpbr_fold_slope_variance` L41–45, `openpbr_specular_aa` L48–54)
- [`stdlib/materials/continuum_nature_pages.wgsl`](../../../stdlib/materials/continuum_nature_pages.wgsl) (dual-basis reference L194–205)
- [`agent_notes/2026-12-28_nobody_deep_study/05_astra_ultra_architecture_and_gap_audit.md`](../../2026-12-28_nobody_deep_study/05_astra_ultra_architecture_and_gap_audit.md) (§1.3, §2.3A, §2.4, §4.3)
- [`out/tier_pyramid_v1/tier2_tables/tier2_ogrenci.wgsl`](../../../out/tier_pyramid_v1/tier2_tables/tier2_ogrenci.wgsl) (L19–53)
- [`out/tier_pyramid_v1/tier2_tables/tier2_manifest.json`](../../../out/tier_pyramid_v1/tier2_tables/tier2_manifest.json) (L892–908)
- [`out/tier_pyramid_v1/tier3_optics/tier3_voronoi_skin.wgsl`](../../../out/tier_pyramid_v1/tier3_optics/tier3_voronoi_skin.wgsl) (L19–157)
- [`out/tier_pyramid_v1/tier3_hair_and_scene/tier_pyramid_compare.wgsl`](../../../out/tier_pyramid_v1/tier3_hair_and_scene/tier_pyramid_compare.wgsl) (L48–87, L250–280)

> **Scope & evidence boundary:** Read-only on code. No shaders compiled or rendered. All numerical values below are either cited verbatim from `05_astra_ultra_architecture_and_gap_audit.md` / `tier2_manifest.json` or verified analytically in Python (CPU float64).

---

## 1. Executive Summary

[`aniso_footprint.wgsl`](../../../stdlib/materials/aniso_footprint.wgsl) already supplies **exact, derivative-free pinhole Jacobians** (`aniso_from_tangents`, `aniso_world_fp`, `aniso_ellipse_2tap`) with zero imports and zero `dpdx`/`dpdy`/`fwidth`. Pairing it with [`openpbr_fold_slope_variance`](../../../stdlib/materials/openpbr.wgsl#L41-L45) solves **both** GNM defects diagnosed in `05_` (§2.3A & §2.4):

1. **Zero forehead/cheek UV distortion (`1.346×` S0 / `1.288×` S1 eliminated):** Replace normalized `(T, B)` and the scalar `400/1024` bake pixel with **raw metric chart tangents `(Pu, Pv)`**, exact **biorthogonal dual pullback** $\nabla_{\text{surf}} h = (J G^{-1})\nabla_{uv} h$, and **metric-transformed 2D covariances** $\Sigma_{uv} = J^{-1}\Sigma_{\text{phys}} J^{-\top}$ — verified to `6.94e-18` exact recovery on a `1.34614×`, `22°`-sheared forehead patch (vs `1.3618×` slope error when using naive chart coordinates).
2. **Zero dead portrait activation (`0.308594 mm/px` fixed):** Replace `t3_skin_footprint`'s hard `smoothstep(0.075, 0.225, fp)` cliff (which zeroes height, AO, and roughness on **100%** of portrait pixels) with continuous `AnisoWorldFp` box-filter variance $s_p = (\|dx\|^2 + \|dy\|^2)/24$. Every band that attenuates by $k_j \in [0, 1]$ transfers $(1 - k_j^2)\,\sigma_j^2$ directly into `openpbr_fold_slope_variance`, while `0.54 mm` macro-cells retain **96.1%** of their signal at `0.3086 mm/px` instead of being discarded.
3. **Zero screen-space derivatives:** Safe inside `@compute` passes, divergent skin/lip/eye/hair branches, ray-marched tear strips, and offline bake passes.

---

## 2. Exact Audit of `aniso_footprint.wgsl` for GNM Heads

### 2.1 Verified properties we inherit directly

- **Scale invariance:** In `aniso_from_tangents`, `pixel` has length `[L]`, `pu, pv` have `[L/U]`, `area = pu × pv` has `[L²/U²]`, `det = ray · area` has `[L³/U²]`, `u = pv × ray` has `[L²/U]`, so `(pixel / safe_det) * dot(u, cam_right) * tex_per_unit` yields exact `[tx/px]` in **either mm or metres**, provided `cam_eye, p, near_z, pu, pv` share one length unit.
- **Tangent-pure silhouette clamping:** In `aniso_world_fp` (lines 85–88),
  ```wgsl
  let dx = scale * (dn * cam_right - dot(cam_right, n_geo) * ray);
  let dy = -scale * (dn * cam_up   - dot(cam_up,    n_geo) * ray);
  ```
  Both `dot(dx, n_geo) == 0` and `dot(dy, n_geo) == 0` hold **identically even inside the `0.03 * |ray| * |n_geo|` silhouette clamp**. No normal-directed variance leak occurs at the cheek or nose profile.
- **Exact 2-tap box-variance matching:** In `aniso_ellipse_2tap` (lines 38–42), when `tx = (2, 0), ty = (0, 1)` and `max_aniso = 2.0`, `gap = min(2*rad, λ_max*(1 - 1/4)) = 3.0`, giving `sqrt(3/12) = 0.500000` texels on each side — exactly quarter-width of the 2-texel major footprint.
- **Grazing angle win on GNM forehead (`1024²`):**

| Crop / Angle | `fp` on surface (mm) | `tx` (tx/px) on S0 forehead (`s₋=1.038, s₊=1.416`) | Isotropic LOD | `aniso_ellipse_2tap` (`max_aniso=2`) LOD |
|---|---:|---|---:|---:|
| Eye (`44/512`), face-on | `0.0859` | `(0.212, 0.155)` | `0.000` | `0.000` (`6.44 px/tex`) |
| Portrait (`158/512`), face-on | `0.3086` | `(0.761, 0.558)` | `0.000` | `0.000` (`1.79 px/tex`, exact ellipse axis) |
| Portrait, grazing `cos θ = 0.35` | `0.8817 × 0.3086` | `(2.175, 0.558)` | **`1.121`** (2.18× blur) | **`0.121`** (sharp across cheek turn) |

*(Per-triangle area-weighted median aspect from `05_` §2.4 is **`1.34614`** for S0 and **`1.28830`** for S1; p05/p95 are `1.172/1.571` and `1.156/1.436`. The ratio of separate medians `1.41608/1.03781 = 1.3645` differs slightly because medians do not commute with division.)*

### 2.2 Five integration gotchas caught in this audit

| # | Location | Defect if wired naively into GNM | Required adapter fix |
|---|---|---|---|
| **G1** | `aniso_footprint.wgsl:55` | `if area_len == 0.0` uses exact zero. Near-degenerate GNM ear/nostril/crown sliver triangles (`area_len ~ 1e-11`) slip past it and blow up `pixel / safe_det`. | Guard caller with scale-invariant check matching [`continuum_nature_pages.wgsl:197`](../../../stdlib/materials/continuum_nature_pages.wgsl#L197): `area2 <= 1e-12 * trace * trace` (`trace = dot(pu,pu) + dot(pv,pv)`), falling back to `aniso_world_fp` + coarsest safe LOD. |
| **G2** | `aniso_footprint.wgsl:58–63, 81–86` | Pinhole perspective only. Current [`tier_pyramid_compare.wgsl:57–60`](../../../out/tier_pyramid_v1/tier3_hair_and_scene/tier_pyramid_compare.wgsl#L57-L60) uses **orthographic** projection (`crop().w / 512.0`). | Provide exact `gnm_aniso_world_fp_ortho` / `gnm_aniso_from_tangents_ortho` siblings during Tier compatibility, and switch the production camera to Nobody's 85 mm pinhole (`h=0.37 m @ d=1.5 m`, `tan_half_fov = 0.123333`, `vFOV = 14.062°`, `1024 px → 0.3613 mm/px`). |
| **G3** | `aniso_footprint.wgsl:8` | Comment says *"wrapping each separately"*. GNM head charts are **non-wrapping UV islands** with gutters, not toroidal tiles. | **Never** apply `fract()`! Clamp `st ± delta_st` to the valid UV island AABB (or gutter-replicated bounds) and blend by texel valid mass. |
| **G4** | `tier_pyramid_compare.wgsl:261–263` | Normalizes `T = unit(...)` and `B = sign * cross(rest_n, T)`, discarding metric lengths `‖Pu‖, ‖Pv‖` and chart shear `Pu · Pv ≠ 0`. | Pass **raw** triangle/vertex chart tangents `pu = ∂P/∂u`, `pv = ∂P/∂v` (in rest mm for attachment, rotated/deformed posed mm for shading). |
| **G5** | `aniso_footprint.wgsl:42` vs Nobody `deri.wgsl` | `aniso_footprint` and `openpbr_specular_aa` and `t2_filter_atom` all use unit-box variance **`1/12`**; Nobody's `deri.wgsl` uses **`0.25`** (`3×` larger!). | Standardize on exact unit-box variance `Sp = (dx dxᵀ + dy dyᵀ) / 12`, `sp = (dot(dx,dx) + dot(dy,dy)) / 24` in the adapter. Convert Nobody's empirical `vc` coefficients directly without double-multiplying by `3`. |

---

## 3. Exact Mathematical Formulation

### 3.1 Eliminating `1.346×` Forehead / `2–5×` Ear UV Distortion

Let a GNM triangle have rest positions $P_0, P_1, P_2$ (mm), chart coordinates $u_i \in [0, 1]^2$, and nominal chart scale $C = 400\text{ mm}$ (`u_mm = C * uv`). Its raw chart Jacobian is:

$$U = C \begin{bmatrix} u_1 - u_0 & u_2 - u_0 \end{bmatrix}, \qquad J = \begin{bmatrix} P_1 - P_0 & P_2 - P_0 \end{bmatrix} U^{-1} = \begin{bmatrix} p_u & p_v \end{bmatrix} \in \mathbb{R}^{3\times 2}$$

with metric tensor $G = J^\top J \in \mathbb{R}^{2\times 2}$. Note the relation to `aniso_from_tangents` arguments: passing `pu_uv = C * p_u`, `pv_uv = C * p_v` with `tex_per_unit = vec2f(tex_dim)` equals passing `p_u, p_v` with `tex_per_unit = vec2f(tex_dim / C)`.

1. **Exact biorthogonal dual slope pullback (zero stretch & zero shear bias):**
   Let $n_{\text{raw}} = p_u \times p_v$ and $A^2 = \|n_{\text{raw}}\|^2$. Define:
   $$d_u = \frac{p_v \times n_{\text{raw}}}{A^2}, \qquad d_v = \frac{n_{\text{raw}} \times p_u}{A^2}$$
   Because $d_u \cdot p_u = d_v \cdot p_v = 1$, $d_u \cdot p_v = d_v \cdot p_u = 0$, and $d_u \cdot n_{\text{raw}} = d_v \cdot n_{\text{raw}} = 0$, any chart-space height gradient $\nabla_{uv} h = (h_u, h_v)^\top$ pulls back to the **exact** minimum-norm world-tangent slope covector:
   $$\nabla_{\text{surf}} h = h_u\,d_u + h_v\,d_v = J G^{-1}\,\nabla_{uv} h$$
   *(Verified in Python at S0 `1.34614×`, `22°` shear: exact world slope `0.10000` recovered to error `6.94e-18`, vs naive chart slope `0.13618` = `1.3618×` error.)*
   Raw second slope moments $M_{uv} = \mathbb{E}[\nabla_{uv} h\,\nabla_{uv} h^\top]$ transform **before** centering:
   $$M_{\text{surf}} = D M_{uv} D^\top, \qquad D = \begin{bmatrix} d_u & d_v \end{bmatrix} \in \mathbb{R}^{3\times 2}, \qquad \operatorname{tr}(\Sigma_{\text{surf}}) = \operatorname{tr}(M_{\text{surf}}) - \|\mu_{\text{surf}}\|^2$$
   projected into the orthonormal tangent frame $(T, B)$ as in [`continuum_pullback`](../../../stdlib/materials/continuum.wgsl#L103-L108).

2. **Metric-exact bake filtering for chart-based `Ogrenci` & Gabriel micro-atoms:**
   In [`tier2_ogrenci.wgsl:19–24`](../../../out/tier_pyramid_v1/tier2_tables/tier2_ogrenci.wgsl#L19-L24), `t2_filter_atom` currently widens $\sigma_\perp$ with an isotropic scalar `pixel = 400.0 / 1024.0 = 0.390625 mm`. Replace that scalar with the **actual local metric length** perpendicular to the stroke axis $\hat{e}_\perp \in \mathbb{R}^2$ (unit vector in chart mm):
   $$s_\perp = \sqrt{\hat{e}_\perp^\top G\,\hat{e}_\perp}, \qquad \sigma'_\perp = \sqrt{\sigma_\perp^2 + \frac{h_{\text{tx}}^2}{12\,s_\perp^2}}, \qquad \text{amp}' = \frac{\sigma_\perp}{\sigma'_\perp}$$
   Equivalently, any isotropic physical circle of radius $r$ (e.g., pore radius or Gabriel disk test) maps to chart space via $\Delta u^\top G\,\Delta u \le r^2$, and an anisotropic physical covariance $\Sigma_{\text{phys}}$ pulls back to chart covariance $\Sigma_{uv} = A^{-1}\Sigma_{\text{phys}} A^{-\top}$ where $A = Q^\top J$ (`05_` §2.4). **Result:** a `0.30 mm` crease or pore has identical physical width on the forehead (`1.346×`), cheek, and nose (`2–5×` ear falls back to 3D world coordinates as in Nobody).

3. **Zero-distortion 3D world-space domes, pores & Gabriel atoms:**
   Voronoi domes (`t3_cell_domes`, `0.54 mm`), embedded pores (`0.075 mm`), and `kbPortre` 3-octave breakup (`0.46 / 1.05 / 2.3 mm`) evaluate in **rest-pose 3D mm** `p_rest_mm` — already immune to UV stretch. Their **anti-aliasing footprint** comes directly from `AnisoWorldFp` (rest-frame pixel vectors `dx_rest, dy_rest`), guaranteeing exact isotropic circles in world mm even under `1.346×` chart stretch or `5×` ear distortion.

### 3.2 Eliminating Dead Portrait Activation (`0.308594 mm/px`) & Conserving Slope Energy

With box-filter world pixel covariance $S_p = \frac{1}{12}(dx\,dx^\top + dy\,dy^\top)$ and scalar mean variance $s_p = \frac{1}{2}\operatorname{tr}(S_p) = \frac{\|dx\|^2 + \|dy\|^2}{24}$:

1. **Continuous per-band Gaussian attenuation (never a hard `0.225 mm` cliff):**
   For each micro-relief band $j$ with characteristic physical width $s_j$ (mm):
   $$r_j = \left(\frac{s_j^2}{s_j^2 + s_p}\right)^{3/2} \in (0, 1]$$
   Multiply the band's **normal slope amplitude** by $k_j = r_j$ (or smooth fade only for pure GPU-cost culling when $r_j < 0.05$). **Never** multiply the entire composite dome/AO/roughness struct by zero when $fp > 0.225\text{ mm}$!

2. **Exact variance conservation into `openpbr_fold_slope_variance`:**
   For every band $j$ with raw slope variance trace $v_j = \operatorname{tr}(\Sigma_j)$ and resolved amplitude $k_j$, plus baked Tier-2 unresolved second moments $\operatorname{tr}(\Sigma_{t2})$ and mesh curvature $v_{\text{curv}} = \min(0.18,\; 0.5(\|dn\|^2 + \|dm\|^2))$:
   $$v_{\text{miss}}(\ell) = v_{\text{curv}} + g_\ell^2 \left[\operatorname{tr}(\Sigma_{t2}) + \sum_j (1 - k_j^2)\,v_j\right]$$
   $$\text{roughness}'_\ell = \operatorname{openpbr\_fold\_slope\_variance}(r_\ell,\; v_{\text{miss}}(\ell)) = \left(r_\ell^4 + \tfrac{1}{2}\,v_{\text{miss}}(\ell)\right)^{1/4}$$
   where sharp-lobe gain $g_{\text{sharp}} = \operatorname{mix}(\operatorname{mix}(1.6, 1.15, \text{film}), 1.0, \operatorname{smoothstep}(0.08, 0.24, \|n_0 - N\|))$ and broad-lobe gain $g_{\text{broad}} \le 1.0$ (matching `05_` §1.4 & §4.3).
   **Anisotropic extension** (for tension-aligned Gabriel grooves with eigenvalues $\lambda_\parallel, \lambda_\perp$ along `(t, b)`):
   $$\alpha'_x = \sqrt{\alpha_x^2 + g_\ell^2\lambda_\parallel}, \qquad \alpha'_y = \sqrt{\alpha_y^2 + g_\ell^2\lambda_\perp}$$

3. **Verified quantitative behavior across GNM crops** *(illustrative: Gabriel $D_z/L = 0.018$, stretch $a = 1.5$, pore weight `0.25 × 0.0128`, S0 forehead Tier-2 residual `0.021244`, $g_{\text{sharp}} = 1.6$, input $r = 0.28$)*:

| Framing | `fp` (mm/px) | Old `t3_skin_footprint` | `r_cell` (`0.54 mm`) | `r_gshld` (`0.12 mm`) | `r_gcore` (`0.045 mm`) | `r_pore` (`0.075 mm`) | `v_miss` | `r`: `0.28 → r'` |
|---|---:|---|---:|---:|---:|---:|---:|---|
| Tier Eye (`512`) | `0.0859` | `(0.99, 0.67)` | `0.997` | `0.939` | `0.672` | `0.856` | `0.00303` | **`0.2958`** |
| Tier Hairline (`512`) | `0.1133` | `(0.87, 0.10)` | `0.995` | `0.898` | `0.529` | `0.770` | `0.00445` | **`0.3025`** |
| **Tier Portrait (`512`)** | **`0.3086`** | **`(0.00, 0.00)` DEAD** | **`0.961`** | **`0.518`** | `0.092` | `0.267` | **`0.00973`** | **`0.3239`** |
| **85 mm Portrait (`1024`)** | **`0.3613`** | **`(0.00, 0.00)` DEAD** | **`0.947`** | **`0.430`** | `0.062` | `0.199` | **`0.01023`** | **`0.3258`** |

**Key takeaway for the renderer team:** Notice that folding Tier-2's smooth S0 residual (`0.021244`) alone raises `r = 0.22 → 0.2325` (`+0.0125` with `g=1.6`). True portrait anti-wax requires **all three** contributors together: (a) baked Tier-2 raw moments, (b) unresolved Gabriel/pore/dome variance `(1 - k_j²) vc_j`, and (c) `0.54 mm` macro-cell / `kbPortre` (`0.46 / 1.05 / 2.3 mm`) breakup remaining active at `0.309–0.361 mm/px`.

---

## 4. Drop-In WGSL Adapter Specification (`gnm_aniso_skin_adapter.wgsl`)

> **Read-only audit deliverable:** Proposed module for `stdlib/skin/gnm_aniso_skin_adapter.wgsl` (0 `dpdx`/`dpdy`/`fwidth`; works in `@compute` and `@fragment`). Exact imports match existing signatures in `stdlib/materials/`.

```wgsl
// SPDX-License-Identifier: Apache-2.0
//@import "../materials/aniso_footprint.wgsl"
//@import "../materials/openpbr.wgsl"

struct GnmSkinCamera {
    eye: vec3f, fwd: vec3f, right: vec3f, up: vec3f,
    tan_half_fov: f32, near_z: f32, view_size: vec2f,
    ortho_half_span_mm: f32, // > 0 selects orthographic Tier compatibility mode
    is_ortho: bool,
}

struct GnmSkinFootprint {
    chart_tap: Aniso2Tap,   // UV island 2-tap (CLAMP, never fract()!)
    world_fp: AnisoWorldFp, // tangent-plane dx, dy, major, minor in mm
    sp_box_mm2: f32,        // (||dx||^2 + ||dy||^2) / 24 — exact unit-box variance
    pole_collapsed: bool,   // true if sliver/pole -> use 3D world fallback
    // Resolved amplitude factors r_j = (s_j^2 / (s_j^2 + sp))^(3/2)
    k_cell: f32,            // 0.54 mm Voronoi domes / macro cells
    k_portre: f32,          // 0.46 mm portrait breakup floor
    k_gshld: f32,           // 0.12 mm Gabriel groove shoulder
    k_gcore: f32,           // 0.045 mm Gabriel groove core
    k_pore: f32,            // 0.075 mm embedded pores
}

struct GnmFoldedSkin {
    n_sharp: vec3f,
    n_broad: vec3f,
    r_sharp: f32,
    r_broad: f32,
    // Optional anisotropic GGX widths aligned to Gabriel tension axis (t, b)
    alpha_sharp_xy: vec2f,
    ao_band_scale: f32,     // smooth AO attenuation without zeroing macro relief
}

// Guard G1: scale-invariant degenerate/pole detector (matches continuum_nature_pages.wgsl:197).
fn gnm_chart_is_degenerate(pu: vec3f, pv: vec3f) -> bool {
    let area = cross(pu, pv);
    let tr = dot(pu, pu) + dot(pv, pv);
    return dot(area, area) <= 1e-12 * tr * tr;
}

// Exact biorthogonal dual vectors [du, dv] = J G^-1 in world tangent space (zero UV distortion).
// Works for raw pu = dP/du, pv = dP/dv in ANY consistent unit (mm or m).
fn gnm_pullback_slope(grad_uv: vec2f, pu: vec3f, pv: vec3f) -> vec3f {
    if (gnm_chart_is_degenerate(pu, pv)) { return vec3f(0.0); }
    let n_raw = cross(pu, pv);
    let inv_area2 = 1.0 / dot(n_raw, n_raw);
    let du = cross(pv, n_raw) * inv_area2;
    let dv = cross(n_raw, pu) * inv_area2;
    return grad_uv.x * du + grad_uv.y * dv;
}

// Pull back raw chart-space second slope moments M_uv = (E[hu^2], E[hu*hv], E[hv^2])
// into isotropic trace tr(Sigma_surf) AFTER subtracting pulled-back mean slope mu_surf.
fn gnm_pullback_slope_var_trace(m_uv: vec3f, mean_uv: vec2f, pu: vec3f, pv: vec3f) -> f32 {
    if (gnm_chart_is_degenerate(pu, pv)) { return 0.0; }
    let n_raw = cross(pu, pv);
    let inv_area2 = 1.0 / dot(n_raw, n_raw);
    let du = cross(pv, n_raw) * inv_area2;
    let dv = cross(n_raw, pu) * inv_area2;
    // Cov_uv = PSD(M_uv - mean * mean^T) before trace pullback:
    let c00 = max(0.0, m_uv.x - mean_uv.x * mean_uv.x);
    let c11 = max(0.0, m_uv.z - mean_uv.y * mean_uv.y);
    let c01 = m_uv.y - mean_uv.x * mean_uv.y;
    let lim = sqrt(c00 * c11);
    let cov01 = clamp(c01, -lim, lim);
    // tr(D Cov_uv D^T) = c00 ||du||^2 + 2 c01 (du.dv) + c11 ||dv||^2
    return max(0.0, c00 * dot(du, du) + 2.0 * cov01 * dot(du, dv) + c11 * dot(dv, dv));
}

// Guard G2: Orthographic sibling for Tier compatibility (0 dpdx/dpdy).
fn gnm_world_fp_ortho(cam: GnmSkinCamera, n_geo: vec3f) -> AnisoWorldFp {
    let pixel = 2.0 * cam.ortho_half_span_mm / max(cam.view_size.y, 1.0);
    let ray = cam.fwd;
    let dn = dot(ray, n_geo);
    let limit = max(1e-30, 0.03 * length(n_geo));
    let scale = pixel * select(-1.0, 1.0, dn >= 0.0) / max(abs(dn), limit);
    let dx = scale * (dn * cam.right - dot(cam.right, n_geo) * ray);
    let dy = -scale * (dn * cam.up   - dot(cam.up,    n_geo) * ray);
    let a = dot(dx, dx);
    let c = dot(dy, dy);
    let major = sqrt(0.5 * (a + c) + length(vec2f(0.5 * (a - c), dot(dx, dy))));
    let minor = length(cross(dx, dy)) / max(major, 1e-30);
    return AnisoWorldFp(dx, dy, major, minor);
}

fn gnm_band_resolve(sigma_mm: f32, sp_mm2: f32) -> f32 {
    let s2 = sigma_mm * sigma_mm;
    let r = s2 / max(s2 + sp_mm2, 1e-12);
    return r * sqrt(r); // [s^2 / (s^2 + sp)]^(3/2)
}

// Full 0-derivative footprint builder for GNM skin (pores, domes, Gabriel atoms, Tier2 atlas).
// pu, pv MUST be raw dP/du, dP/dv in mm (for uv in [0, 1]), NOT unit T/B.
fn gnm_skin_footprint(
    cam: GnmSkinCamera,
    p_mm: vec3f, n_geo: vec3f, pu_mm: vec3f, pv_mm: vec3f,
    tex_dim: f32, max_aniso: f32, max_lod: f32
) -> GnmSkinFootprint {
    var wf: AnisoWorldFp;
    if (cam.is_ortho) {
        wf = gnm_world_fp_ortho(cam, n_geo);
    } else {
        wf = aniso_world_fp(cam.eye, cam.fwd, cam.right, cam.up,
                            cam.tan_half_fov, cam.near_z, cam.view_size, p_mm, n_geo);
    }
    let degenerate = gnm_chart_is_degenerate(pu_mm, pv_mm);
    var tap = Aniso2Tap(max_lod, tex_dim, tex_dim, vec2f(0.0));
    if (!degenerate) {
        let tpu = vec2f(tex_dim, tex_dim);
        if (cam.is_ortho) {
            let pixel = 2.0 * cam.ortho_half_span_mm / max(cam.view_size.y, 1.0);
            let area = cross(pu_mm, pv_mm);
            let det = dot(cam.fwd, area);
            let safe_det = select(-1.0, 1.0, det >= 0.0) * max(abs(det), 0.03 * length(area));
            let u = cross(pv_mm, cam.fwd);
            let v = cross(cam.fwd, pu_mm);
            let sc = tpu * (pixel / safe_det);
            let tx = sc * vec2f(dot(u, cam.right), dot(v, cam.right));
            let ty = -sc * vec2f(dot(u, cam.up), dot(v, cam.up));
            tap = aniso_ellipse_2tap(tx, ty, tex_dim, max_aniso, max_lod);
        } else {
            tap = aniso_from_tangents(cam.eye, cam.fwd, cam.right, cam.up,
                                      cam.tan_half_fov, cam.near_z, cam.view_size,
                                      p_mm, pu_mm, pv_mm, tpu, tex_dim, max_aniso, max_lod);
        }
    }
    // Exact unit-box variance (Guard G5: matches OpenPBR /12 & aniso_footprint /12).
    let sp = (dot(wf.dx_m, wf.dx_m) + dot(wf.dy_m, wf.dy_m)) / 24.0;
    return GnmSkinFootprint(
        tap, wf, sp, degenerate,
        gnm_band_resolve(0.540, sp), // Voronoi domes (05_ §1.3)
        gnm_band_resolve(0.460, sp), // kbPortre base octave
        gnm_band_resolve(0.120, sp), // Gabriel groove shoulder (0.12 L)
        gnm_band_resolve(0.045, sp), // Gabriel groove core (0.045 L)
        gnm_band_resolve(0.075, sp), // embedded pore
    );
}

// Guard G3: Clamped UV-island 2-tap sampler (NEVER fract() on a head atlas!).
fn gnm_sample_atlas_2tap(
    tex: texture_2d<f32>, sm: sampler, st: vec2f, tap: Aniso2Tap,
    island_min: vec2f, island_max: vec2f
) -> vec4f {
    let a = clamp(st + tap.delta_st, island_min, island_max);
    let b = clamp(st - tap.delta_st, island_min, island_max);
    return 0.5 * (textureSampleLevel(tex, sm, a, tap.lod)
                + textureSampleLevel(tex, sm, b, tap.lod));
}

// Couple resolved micro-slopes + conserved unresolved variance into OpenPBR roughness.
// Applies PEGIM=1.6 (with 0.08->0.24 crease limiter) ONLY to the sharp reflective lobe.
fn gnm_fold_skin_relief(
    fp: GnmSkinFootprint,
    n_deep: vec3f,
    slope_micro_world: vec3f,   // pulled-back micro slope in world tangent space
    t_axis: vec3f, b_axis: vec3f,
    r_sharp_in: f32, r_broad_in: f32,
    film: f32,
    tier2_var_trace: f32,       // from gnm_pullback_slope_var_trace (un-amplified)
    gabriel_dz_over_l: f32,     // typical groove depth / node spacing
    gabriel_aniso: f32,         // stretch ratio a >= 1 along tension axis
    pore_var_weight: f32,       // local pore density weight in [0, 1]
    mesh_curv_var: f32          // Tokuyoshi-Kaplanyan min(0.18, 0.5*(|dn|^2+|dm|^2))
) -> GnmFoldedSkin {
    // Deep-crease limiter prevents white lines when PEGIM=1.6 amplifies fine relief.
    let mag = length(slope_micro_world);
    let deep_k = smoothstep(0.08, 0.24, mag);
    let g_sharp = mix(mix(1.6, 1.15, saturate(film)), 1.0, deep_k);
    let g_broad = mix(0.65, 1.0, deep_k);
    let s_tan = slope_micro_world - n_deep * dot(n_deep, slope_micro_world);
    let n_sharp = normalize(n_deep - g_sharp * s_tan);
    let n_broad = normalize(n_deep - g_broad * s_tan);

    // Gabriel missing variance (05_ §1.3): vc = 21.3*(1 + 0.5*b^2)*(Dz/L)^2 * [1 - (0.74*rc + 0.26*rs)]
    let b_an = 1.3 * max(0.0, gabriel_aniso - 1.0);
    let kc2_g = 0.74 * fp.k_gcore + 0.26 * fp.k_gshld;
    let vc_gabriel = 21.3 * (1.0 + 0.5 * b_an * b_an)
                   * (gabriel_dz_over_l * gabriel_dz_over_l) * (1.0 - kc2_g);
    let vc_pore = 0.0128 * saturate(pore_var_weight) * (1.0 - fp.k_pore * fp.k_pore);
    let vc_t2 = max(0.0, tier2_var_trace) * (1.0 - fp.k_cell * fp.k_cell);
    let miss_raw = vc_gabriel + vc_pore + vc_t2;
    let curv = clamp(mesh_curv_var, 0.0, 0.18);

    // Fold via stdlib openpbr_fold_slope_variance (gain^2 matches amplified band!).
    let r_sharp = openpbr_fold_slope_variance(r_sharp_in, curv + g_sharp * g_sharp * miss_raw);
    let r_broad = openpbr_fold_slope_variance(r_broad_in, curv + g_broad * g_broad * miss_raw);

    // Optional anisotropic GGX widths: long Gabriel grooves add variance PERPENDICULAR to t_axis.
    let a2_base = r_sharp_in * r_sharp_in * r_sharp_in * r_sharp_in + 0.5 * curv;
    let v_iso = g_sharp * g_sharp * (vc_pore + vc_t2);
    let v_gab_scaled = g_sharp * g_sharp * vc_gabriel;
    let perp_share = clamp(gabriel_aniso / (1.0 + gabriel_aniso), 0.5, 0.85);
    let ax = sqrt(sqrt(a2_base + 0.5 * v_iso + (1.0 - perp_share) * v_gab_scaled));
    let ay = sqrt(sqrt(a2_base + 0.5 * v_iso + perp_share * v_gab_scaled));

    // Smooth AO attenuation retains macro-cell darkening even at portrait distance.
    let ao_scale = max(0.35, fp.k_cell * 0.85 + 0.15);
    return GnmFoldedSkin(n_sharp, n_broad, r_sharp, r_broad, vec2f(ax, ay), ao_scale);
}
```

### Key adapter contract notes
- **Rest vs posed frames:** Evaluate `t3_cell_domes` / `t3_pore_dimples` / `kbPortre` in `p_rest_mm`, compute `gnm_skin_footprint` with **posed** `p_mm, n_geo, pu_mm, pv_mm` (so grazing perspective foreshortening matches the screen), and rotate the resulting world slope into the posed frame.
- **Ear (`2–5×` stretch) & pole fallback:** When `fp.pole_collapsed == true` or `max(‖pu‖, ‖pv‖) / min(‖pu‖, ‖pv‖) > 2.0`, bypass chart-based pore/atom stamps and rely exclusively on 3D world-space domes + Gabriel eval driven by `fp.world_fp`.
- **No double-folding:** Do **not** also call `openpbr_specular_aa(n, r, strength)` on the already-filtered `n_sharp` inside `head_fs` — `mesh_curv_var` enters once inside `gnm_fold_skin_relief`.

---

## 5. Verification Gates (CPU + Offline WGSL)

1. **UV metric invariance test:** Render a constant-radius `0.30 mm` pore grid and a `0.10` linear crease slope on the S0 forehead mesh (`1.346×` stretch) and on a flat `1:1` plane; require slope magnitude error `< 1%` and pore aspect ratio `1.00 ± 0.03` (vs `1.346` before).
2. **Derivative purity check:** Static grep `dpdx|dpdy|fwidth` in `gnm_aniso_skin_adapter.wgsl` and `aniso_footprint.wgsl` returns `0` matches.
3. **Portrait energy conservation test (`05_` §4.6 #3):** Render neutral-clay S0 at `1×` (`0.309 mm/px`), `2×`, and `4×` resolution with `gnm_fold_skin_relief` on vs off; require integrated specular drift `< 1.5%` on the stationary forehead patch and non-zero unresolved variance at `1×`.
4. **Pole/seam safety test:** Feed degenerate sliver triangle (`‖pu × pv‖² = 1e-13·tr²`) and UV-island border `st = island_min + 1e-4`; assert zero `NaN`/`Inf` and zero cross-seam gutter bleed.
5. **Grazing silhouette check:** Verify `dot(wf.dx_m, n_geo) == 0` and `dot(wf.dy_m, n_geo) == 0` to `< 1e-6` across `cos θ ∈ [0.001, 1.0]`.
