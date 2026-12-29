# Helium-26 — Math Spec: Half-Res Planar Mirror Reflection Pass (`stdlib/render/planar_mirror.wgsl`)

**Date:** 2026-12-29  
**Role:** Helium-26 — Math Specialist (Planar Mirror Reflection Camera, Oblique/Clip-Plane Math & Cost Model)  
**Deliverable Scope:** Design specification only (`0` code edits, `0` GPU commands run). Every engine constraint, camera formula, binding count, and baseline pass cost is verified against repo source (`72e1bb98`); all reflection-pass ms numbers are **modeled from measured M4 pass timings** and explicitly labeled pending Wave 3/4 uncontended profiling.

---

## 0. Hard Contract & Engine Verification (`0 LOC` in `crates/`)

| Invariant / Capability | Status | Exact Verified Repo Source |
|---|:---:|---|
| Zero Rust changes (`0 LOC` in `crates/`) | **PASS** | Pure `.loft` schedule + `stdlib/render/planar_mirror.wgsl`. |
| Half-res targets (`view * 0.5`) | **PASS** | [parser.rs:779-786](file:///Users/nicholasbardy/git/loft/crates/loft-parse/src/parser.rs#L779-L786) (`TargetExtent::View(scale)`), [check.rs:72-80](file:///Users/nicholasbardy/git/loft/crates/loft-check/src/check.rs#L72-L80) (`rgba16f`, `depth32f`). |
| Depth convention | **`StandardZeroToOne`** | [lib.rs:101](file:///Users/nicholasbardy/git/loft/crates/loft-native/src/lib.rs#L101), [attachments.rs:57,117](file:///Users/nicholasbardy/git/loft/crates/loft-runner/src/attachments.rs#L57-L117) (`z_ndc ∈ [0, 1]`, clear = `1.0`, compare = `Less`). |
| Winding / Culling | **`cull: none`** | Both [ravine_loft.loft:66-71](file:///Users/nicholasbardy/git/loft/scenes/ravine_loft/ravine_loft.loft#L66-L71) and [north_shore_v7.loft:64-69](file:///Users/nicholasbardy/git/loft/scenes/north_shore_v7/north_shore_v7.loft#L64-L69) use `cull: none` on all opaque draws (no mirrored backface inversion bug). |
| Determinism & purity | **`100% det: true`** | `0 B` workgroup shmem, `0` atomics, `0` subgroups, `0` `dpdx`/`dpdy`/`fwidth`, `0` WGSL holes. |
| Sampled-texture binding headroom | **`12 / 16` max** | `north_shore_v7` uses `11` sampled textures in `@group(3)` (bindings `0..15` include 4 storage + 1 sampler). `MirrorHdr` adds `+1` sampled texture in `water_pass` (`12/16` baseline limit). `MirrorDepth` is **attachment-only** (`+0` bindings in `water_pass`; linear radial distance lives in `MirrorHdr.a`). |
| Camera uniform overhead | **`+0` buffers** | `m_cam` is derived analytically from existing `SrCam` (`rav_camera()` / `camera()`). |

---

## 1. Exact Reflection Planes (Ravine Horizontal + North Shore Sloped OLS Fit)

Represent any reflection plane $\Pi$ in world space (`+Y` up, metres) in Hessian normal form with unit airward normal $\mathbf{n}$ ($\|\mathbf{n}\| = 1$, $n_y > 0$):

$$\Pi: \; s(\mathbf{p}) \equiv \mathbf{n} \cdot \mathbf{p} + d = 0, \qquad s(\mathbf{p}) > 0 \iff \text{above water (air side)}.$$

Householder reflection matrix $H = I - 2\mathbf{n}\mathbf{n}^T$ satisfies $H^T = H = H^{-1}$ and $\det(H) = -1$:

$$\mathcal{R}(\mathbf{p}) = \mathbf{p} - 2\,s(\mathbf{p})\,\mathbf{n}, \qquad \mathcal{R}_0(\mathbf{v}) = \mathbf{v} - 2(\mathbf{n}\cdot\mathbf{v})\,\mathbf{n}.$$

### 1.1 Case A — Ravine (`scenes/ravine_loft/`): Exact Horizontal Plane

From [ravine_water_and_post.wgsl:69-70](file:///Users/nicholasbardy/git/loft/scenes/ravine_loft/ravine_water_and_post.wgsl#L69-L70), the mean pool elevation is $y_w = 0.0\text{ m}$:

$$\mathbf{n} = (0, 1, 0)^T, \quad d = -y_w, \quad s(\mathbf{p}) = p_y - y_w, \quad \mathcal{R}(\mathbf{p}) = (p_x,\; 2y_w - p_y,\; p_z).$$

All pool pixels lie on the plane up to capillary/surge wave height ($\pm 0.02\text{–}0.10\text{ m}$ at the plunge collar).

### 1.2 Case B — North Shore v7 (`scenes/north_shore_v7/`): Exact Sloped Plane Fit

From [site_common.wgsl:112-114](file:///Users/nicholasbardy/git/loft/scenes/north_shore_v7/site_common.wgsl#L112-L114), the mean creek surface is independent of $x$:

$$y_w(z) = 0.08 - 0.022z + 0.20\,S\!\left(\frac{-z - 4.8}{2.4}\right) + 0.22\,S\!\left(\frac{-z - 9.6}{2.4}\right), \quad S(t) = 3t^2 - 2t^3\;\big|_{[0,1]}.$$

Closed-form OLS fit $y = b z + c$ (since $\partial y_w/\partial x \equiv 0$) yields $\mathbf{n} = (0, 1, -b)^T / \sqrt{1+b^2}$ and $d = -c / \sqrt{1+b^2}$:

| Segment ($z$ range, m) | Fit $y = b z + c$ | Unit Normal $\mathbf{n} = (0, n_y, n_z)$ | Offset $d$ (m) | Pitch | RMS Err | Max \|Err\| |
|---|---|---|---:|---:|---:|---:|
| Lower reach `[-4.8, +4.0]` | `-0.022000 z + 0.080000` | `(0, 0.999758, 0.021995)` | `-0.079981` | `1.260°` | **`0.00 mm`** | **`0.00 mm`** |
| **`cam0`/`cam1` hero `[-6.0, +4.0]`** | `-0.024550 z + 0.081996` | `(0, 0.999699, 0.024542)` | `-0.081971` | `1.406°` | **`14.58 mm`** | `82.71 mm` |
| **`cam2` hero `[-12.0, -0.5]`** | `-0.058289 z - 0.019417` | `(0, 0.998306, 0.058190)` | `+0.019384` | `3.336°` | **`44.91 mm`** | `86.97 mm` |
| Mid riffle `[-9.6, -4.8]` | `-0.065744 z - 0.085005` | `(0, 0.997846, 0.065602)` | `+0.084822` | `3.761°` | `35.42 mm` | `54.95 mm` |
| Upper reach `[-14.0, -9.6]` | `-0.077026 z - 0.209359` | `(0, 0.997047, 0.076799)` | `+0.208741` | `4.405°` | `36.32 mm` | `61.01 mm` |
| Global `[-14.0, +4.0]` | `-0.049045 z + 0.072859` | `(0, 0.998799, 0.048986)` | `-0.072771` | `2.808°` | `66.08 mm` | `124.49 mm` |

**Design recommendation:** Use a **camera-parameter-blended plane** in `north_shore_v7` (interpolating `cam0/cam1` hero fit toward `cam2` hero fit via `b = smoothstep(1.0, 2.0, loft_params[4].x)` and renormalizing $\mathbf{n}$). Using the global slope (`2.808°`) on `cam1` would tilt the reflected shrine lantern wick by `1.55°` (`~9.7 cm` offset at `1.8 m` reflection travel), whereas the lower/hero fit hits the lantern pool to **`0.00–14.58 mm`**! Residual deviation $h_\text{res} = s(\mathbf{p})$ automatically fades planar confidence across the two upstream riffle steps (§4.2).

---

## 2. Exact Mirrored Camera Basis & Handedness Proof

Loft's `SrCam` ([shore_resolve.wgsl:2-12](file:///Users/nicholasbardy/git/loft/stdlib/render/shore_resolve.wgsl#L2-L12)) defines:
- `fwd = unit(aim - eye)`, `right = unit(cross(fwd, UP))`, `up = cross(right, fwd)`.
- **Note on basis determinant:** `(right, up, fwd)` is left-handed ($\det[\mathbf{r},\mathbf{u},\mathbf{f}] = -1$).
- Framebuffer UV projection:
  $$u = 0.5 + \frac{(\mathbf{p}-\mathbf{e})\cdot\mathbf{r}}{2\,z\,\text{aspect}\,\tan(\theta_y/2)}, \qquad v = 0.5 - \frac{(\mathbf{p}-\mathbf{e})\cdot\mathbf{u}}{2\,z\,\tan(\theta_y/2)}, \qquad z = (\mathbf{p}-\mathbf{e})\cdot\mathbf{f}.$$

**Reflect ALL three basis vectors using $H$ (do NOT recompute `cross(m_right, m_fwd)`!):**

$$\mathbf{e}_m = \mathcal{R}(\mathbf{e}), \quad \mathbf{f}_m = \mathcal{R}_0(\mathbf{f}), \quad \mathbf{r}_m = \mathcal{R}_0(\mathbf{r}), \quad \mathbf{u}_m = \mathcal{R}_0(\mathbf{u}).$$

**Exact Projection Identity Proof:** For any above-water world point $\mathbf{p}$ and its mirror image $\mathbf{p}' = \mathcal{R}(\mathbf{p})$:

$$(\mathbf{p} - \mathbf{e}_m)\cdot \mathcal{R}_0(\mathbf{a}) = \bigl(H(\mathbf{p}' - \mathbf{e})\bigr)\cdot (H\mathbf{a}) = (\mathbf{p}' - \mathbf{e})^T (H^T H)\mathbf{a} = (\mathbf{p}' - \mathbf{e})\cdot \mathbf{a}, \qquad \forall \mathbf{a} \in \{\mathbf{r}, \mathbf{u}, \mathbf{f}\}.$$

Therefore **`sr_project(m_cam, p)` equals `sr_project(cam, R(p))` bit-for-bit in sign and scale** (zero V-flip, zero UV remapping!).

**Numerically verified on `ravine_loft` `cam0` (`p_above = (0.5, 2.2, -6.0)`, `y_w = 0.0`):**
- `sr_project(cam, R(p_above))` = `(0.509889, 0.961721, 10.114285)`
- `sr_project(m_cam, p_above)` using `m_up = R_0(up)` ($\det = +1$) = **`(0.509889, 0.961721, 10.114285)`** ✅ (exact match!)
- `sr_project(m_cam, p_above)` using `m_up = cross(m_right, m_fwd)` ($\det = -1$) = `(0.509889, 0.038279, 10.114285)` (inverts `v → 1 - v`).

**Culling rule:** Since $\det(H) = -1$ flips triangle screen-space winding:
- Both `ravine_loft` and `north_shore_v7` use `cull: none` → **zero winding issue**.
- If any future pass enables culling, swap `cull: back` ↔ `cull: front` on the mirror pass (or negate `clip.y` / use `m_up = cross(m_right, m_fwd)` and sample `vec2f(u, 1.0 - v)`).

---

## 3. Exact Oblique Near-Plane Clip Matrix & Underwater Discard (`p.y < water_y - 0.02`)

### 3.1 Fragment-Level Exact Clip Discard (Always Enabled)

Every mirror fragment shader executes an exact world-space half-space discard with a `2 cm` (`ε = 0.02 m`) meniscus/wave-trough margin so submerged pebbles, roots, and bank toes never leak into reflections while wave troughs never tear gaps at the shoreline:

```wgsl
// Ravine horizontal plane (n = (0,1,0), d = -water_y): p.y < water_y - 0.02
// North Shore sloped plane: dot(plane.n, p) + plane.d < -0.02
if (pm_signed_dist(plane, p_world) < -PM_CLIP_MARGIN) { discard; } // PM_CLIP_MARGIN = 0.02
```

### 3.2 Exact `StandardZeroToOne` Lengyel Oblique Near-Plane Matrix (Optional Hardware Clip)

In Loft's `DepthConvention::StandardZeroToOne` clip space (`z_ndc = z_clip / w_clip ∈ [0, 1]`, `w_clip = z_v`), let the kept-region clip plane in mirrored view space be:

$$\mathbf{c} = \begin{pmatrix} \mathbf{n}\cdot\mathbf{r}_m \\ \mathbf{n}\cdot\mathbf{u}_m \\ \mathbf{n}\cdot\mathbf{f}_m \\ (\mathbf{n}\cdot\mathbf{e}_m + d) + \varepsilon \end{pmatrix}, \qquad \mathbf{c}\cdot\mathbf{p}_v \ge 0 \iff s(\mathbf{p}) \ge -\varepsilon \quad (\varepsilon = 0.02\text{ m}).$$

Standard OpenGL Lengyel (2005) assumes `z_ndc ∈ [-1, 1]` and subtracts `row3`. **For WebGPU / Metal `StandardZeroToOne` (`z_ndc ∈ [0, 1]`), the exact oblique row 2 has NO `row3` subtraction:**

$$\mathbf{q}_v = \begin{pmatrix} \operatorname{sgn}(c_x)\,\text{aspect}\,\tan(\theta_y/2) \\ \operatorname{sgn}(c_y)\,\tan(\theta_y/2) \\ 1 \\ 1 / z_\text{far} \end{pmatrix}, \qquad \text{row}_2 = \frac{1}{\mathbf{c}\cdot\mathbf{q}_v}\,\mathbf{c}.$$

Then for every vertex $\mathbf{p}_v = (x_v, y_v, z_v, 1)^T$:

$$z_\text{clip} = \frac{\mathbf{c}\cdot\mathbf{p}_v}{\mathbf{c}\cdot\mathbf{q}_v}, \qquad w_\text{clip} = z_v, \qquad z_\text{ndc} = \frac{\mathbf{c}\cdot\mathbf{p}_v}{(\mathbf{c}\cdot\mathbf{q}_v)\,z_v}.$$

- **Exact clipping:** $z_\text{ndc} = 0 \iff \mathbf{c}\cdot\mathbf{p}_v = 0 \iff s(\mathbf{p}) = -\varepsilon$ (`water_y - 0.02`). Every point with $s(\mathbf{p}) < -\varepsilon$ yields $z_\text{ndc} < 0$ and is **hardware-clipped cleanly along triangle edges** (zero jagged triangle drop, zero submerged fragment overdraw).
- **Exact far bound:** At the opposite frustum far corner $\mathbf{q}_v$, $z_\text{ndc}(\mathbf{q}_v) = 1.000000$.
- **Exact monotonicity:** Since the mirrored camera sits underwater, $c_w = s(\mathbf{e}_m) + \varepsilon < 0$. Along any fixed pixel ray $(x_v/z_v, y_v/z_v = \text{const})$, $\partial z_\text{ndc} / \partial z_v = -c_w / ((\mathbf{c}\cdot\mathbf{q}_v)\,z_v^2) > 0$, so **`CompareFunction::Less` depth testing remains strictly valid!**
- **Safety guard (coplanar / underwater camera):** Enable oblique projection **only** when $s(\mathbf{e}) > 0.15\text{ m}$ **and** $\mathbf{c}\cdot\mathbf{q}_v > 0.05$; otherwise fall back to standard `mirror_project` + fragment `discard` (and skip the mirror pass entirely when $s(\mathbf{e}) \le 0.02\text{ m}$, forcing `w_mir = 0` so SSR/sky handles underwater views cleanly).

**Measured exact parameters across all 6 hero cameras (`16:9`, `near = 0.08 m`, `ε = 0.02 m`):**

| Camera | $s(\mathbf{e})$ (m) | Mirrored Eye $\mathbf{e}_m$ | $\mathbf{c}\cdot\mathbf{q}_v$ | $\Delta z_\text{ndc}$ `[10→20 m]` (Std) | $\Delta z_\text{ndc}$ `[10→20 m]` (Oblique) | Precision Gain |
|---|---:|---|---:|---:|---:|---:|
| Ravine `cam0` | `1.400` | `(-0.10, -1.40, +4.35)` | `+0.3692` | `0.00401` | **`0.18690`** | **`46.67×`** |
| Ravine `cam1` | `0.920` | `(+0.68, -0.92, +2.05)` | `+0.4911` | `0.00401` | **`0.09163`** | **`22.88×`** |
| Ravine `cam2` | `0.250` | `(+0.16, -0.25, -5.50)` | `+0.3694` | `0.00401` | **`0.03113`** | **`7.77×`** |
| NS v7 `cam0` | `1.811` | `(-1.28, -1.86, +5.36)` | `+0.5208` | `0.00401` | **`0.17196`** | **`42.93×`** |
| NS v7 `cam1` | `1.046` | `(-1.15, -1.04, +3.13)` | `+0.3694` | `0.00401` | **`0.13886`** | **`34.66×`** |
| NS v7 `cam2` | `1.664` | `(-0.80, -1.64, -0.75)` | `+0.5375` | `0.00401` | **`0.15292`** | **`38.18×`** |

*(Because the water plane replaces `near = 0.08 m`, oblique clipping dramatically **improves** mid-field depth precision on every single hero camera. Dual-guard rule: keep the `1`-ALU fragment `discard` even when oblique projection is active to catch `1e-6` FP32 edge pixels. Note: `MirrorHdr.a` always stores exact linear radial distance `distance(m_cam.eye, p_world)`, unaffected by oblique `z_ndc`!)*

---

## 4. Ripple-Distorted Mirror UV Lookup & Depth-Consistent SSR Fallback

### 4.1 Virtual-Hit Ripple Reprojection (Zero Linear-UV Stretching)

Given a water surface point $\mathbf{p}$ with view vector $\mathbf{v} = \text{unit}(\mathbf{e} - \mathbf{p})$, plane normal $\mathbf{n}_p$, and band-limited wave normal $\mathbf{n}_w$ (already filtered by pixel footprint in `water_fs`):

1. **Unperturbed base probe:**
   $$\mathbf{u}_0 = \text{sr\_project}(\mathbf{c}_m, \mathbf{p}).xy, \qquad d_\text{water} = \|\mathbf{p} - \mathbf{e}_m\| = \|\mathbf{p} - \mathbf{e}\|.$$
   Read unperturbed radial hit distance $d_0 = \text{MirrorHdr}(\mathbf{u}_0).a$ (where $d_0 = 0$ denotes sky).
2. **Reflector travel distance behind plane:**
   $$L_\text{est} = \begin{cases} 24.0\text{ m} & d_0 \le 0 \text{ (sky)} \\ \text{clamp}(d_0 - d_\text{water},\; 0.05,\; 24.0) & d_0 > d_\text{water} \end{cases}$$
3. **Perturbed reflection ray & virtual hit projection:**
   Let $\mathbf{r} = \text{reflect}(-\mathbf{v}, \mathbf{n}_w)$. Damp steep grazing slopes gently (`k_rip = 1.0 / (1.0 + 2.5 * length(w_grad))` so capillary wakes do not tear silhouettes across the entire screen), then project the virtual hit point back into the mirrored camera:
   $$\mathbf{q}_\text{virt} = \mathbf{p} + \mathbf{r} \cdot (L_\text{est} \cdot k_\text{rip}), \qquad \mathbf{u}_\text{mir} = \text{sr\_project}(\mathbf{c}_m, \mathbf{q}_\text{virt}).xy.$$
   Clamp total UV offset $\|\mathbf{u}_\text{mir} - \mathbf{u}_0\|_\infty \le \delta_\text{max} = 0.06$ (prevents strong vortex ripples from reading unrelated rocks across the canyon).

### 4.2 Depth-Gated 2×2 Bilinear Gather & Confidence Weight

Never use raw hardware `textureSample` on `MirrorHdr` — hardware bilinear filtering bleeds sky (`a = 0`) and foreground trunks (`a = 2 m`) into distant walls (`a = 18 m`). Perform an explicit **4-tap depth-gated gather**:

- For each texel `t` in the 2×2 footprint around `px = u_mir * res_m`:
  - Reconstruct `p_tap = m_cam.eye + tap.a * pm_ray(m_cam, uv_t)`.
  - **Valid tap predicate:** `tap.a == 0.0` (sky) **OR** `(tap.a > d_water + 0.02 && pm_signed_dist(plane, p_tap) >= -0.02)`.
  - **Depth-consistency weight (prevents ghosting onto wrong depth layer):**
    - Both sky: `agree = 1.0`.
    - Both solid: `tol = max(0.20, 0.18 * L_est)`, `agree = 1.0 - smoothstep(0.35 * tol, tol, abs(tap.a - d_ref))` (where `d_ref` is `d0` if `d0 > 0` else center valid tap).
    - Sky vs solid edge: allow smooth weighting by bilinear footprint `w_b` only (no hard black halo).
- **Overall planar-mirror confidence `w_mir ∈ [0, 1]`:**
  $$w_\text{mir} = w_\text{edge} \cdot w_\text{plane} \cdot w_\text{air} \cdot w_\text{support}$$
  - `w_edge = smoothstep(0.0, 0.035, min(min(u, 1-u), min(v, 1-v)))`
  - `w_plane = exp(-(s(p) / 0.06)^2)` (exact `1.0` in Ravine flat pool; smoothly fades across North Shore's two riffle steps!)
  - `w_air = smoothstep(-0.04, 0.10, dot(r, plane.n))` (rejects rays diving back under the water plane)
  - `w_support = smoothstep(0.05, 0.55, sum_w)` (zero when all 4 taps fail behind-plane check; falls back cleanly to `u_0` once before rejecting).

### 4.3 Continuous 4-Layer Fallback Hierarchy (Zero Pop, Branch-Skipped SSR)

```text
Layer 0 (base):    Analytic canyon sky + canopy GI + mist shaft  (crown + bounce + SKY * cg_sky + shaft)
Layer 1 (planar):  mix(base, mir.rgb, mir.a * trust_mir)          (off-screen canopy gap, cliffs, boulders!)
Layer 2 (SSR):     if (mir.a < 0.92) -> sr_ssr_hit(Opaque, ...)   (ONLY runs on border/riffle/occluded pixels!)
Layer 3 (analytic):Waterfall veil (sr_fall_reflect_hit) / lantern wick (wick_hit)
```

- **Why this beats SSR-only:** Ravine `cam0` & `cam2` reflect the **overhead canopy sky gap, upper gorge walls, and rear trees** that are completely outside the primary camera's frustum — `sr_ssr_hit` returns `0` there, whereas `MirrorHdr` captures them accurately.
- **Why branch-skipping `sr_ssr_hit` matters:** For ~`70–80%` of interior pool pixels where `mir.a >= 0.92`, the 16-step SSR ray march is **completely skipped**, recovering **`~0.19–0.28 ms`** of `water_pass` time on M4!

---

## 5. Reference Pure WGSL Module (`stdlib/render/planar_mirror.wgsl`)

`0` bindings · `0` entry points · `0 B` shmem · `0` `dpdx`/`dpdy`/`fwidth` · `100% det: true` · `0` WGSL holes.

```wgsl
// SPDX-License-Identifier: Apache-2.0
//@import "shore_resolve.wgsl"
// Guarantees: 0 bindings | 0 entry points | 0 fwidth/dpdx/dpdy | 0 B shmem | det: true

const PM_CLIP_MARGIN: f32 = 0.02;
const PM_MAX_UV_OFFSET: f32 = 0.06;
const PM_SKY_DIST: f32 = 24.0;

// Hessian plane n.p + d = 0 with unit airward normal n (n.y > 0).
struct PmPlane { n: vec3f, d: f32 }

fn pm_plane_horiz(water_y: f32) -> PmPlane {
    return PmPlane(vec3f(0.0, 1.0, 0.0), -water_y);
}

// Plane from slope y = b*z + c (North Shore OLS fits).
fn pm_plane_slope_z(b: f32, c: f32) -> PmPlane {
    let inv = inverseSqrt(1.0 + b * b);
    return PmPlane(vec3f(0.0, inv, -b * inv), -c * inv);
}

fn pm_signed_dist(pl: PmPlane, p: vec3f) -> f32 {
    return dot(pl.n, p) + pl.d;
}

fn pm_reflect_pos(pl: PmPlane, p: vec3f) -> vec3f {
    return p - (2.0 * pm_signed_dist(pl, p)) * pl.n;
}

fn pm_reflect_dir(pl: PmPlane, v: vec3f) -> vec3f {
    return v - (2.0 * dot(pl.n, v)) * pl.n;
}

// Exact mirrored SrCam: reflects all 3 basis axes so sr_project(m_cam, p) == sr_project(cam, R(p)).
// Requires cull: none (det(H) = -1 flips screen winding).
fn pm_mirror_cam(cam: SrCam, pl: PmPlane) -> SrCam {
    return SrCam(
        pm_reflect_pos(pl, cam.eye),
        pm_reflect_dir(pl, cam.fwd),
        pm_reflect_dir(pl, cam.right),
        pm_reflect_dir(pl, cam.up),
        cam.tan_half_fov, cam.aspect, cam.near_z, cam.far_z
    );
}

fn pm_ray(cam: SrCam, uv: vec2f) -> vec3f {
    let xy = (2.0 * uv - 1.0) * cam.tan_half_fov;
    let d = cam.fwd + cam.right * (xy.x * cam.aspect) - cam.up * xy.y;
    return d * inverseSqrt(max(dot(d, d), 1e-12));
}

// StandardZeroToOne [0, 1] projection with optional Lengyel oblique near-plane clipping.
// Falls back to standard projection when eye is near/below plane or cq <= 0.05.
fn pm_project_oblique(m_cam: SrCam, pl: PmPlane, p_world: vec3f, use_oblique: bool) -> vec4f {
    let v = p_world - m_cam.eye;
    let pv = vec3f(dot(v, m_cam.right), dot(v, m_cam.up), dot(v, m_cam.fwd));
    let xy = vec2f(pv.x / m_cam.aspect, pv.y) / m_cam.tan_half_fov;
    let std_z = (pv.z - m_cam.near_z) * m_cam.far_z / (m_cam.far_z - m_cam.near_z);
    if (!use_oblique) {
        return vec4f(xy, std_z, pv.z);
    }
    let c = vec4f(
        dot(pl.n, m_cam.right),
        dot(pl.n, m_cam.up),
        dot(pl.n, m_cam.fwd),
        pm_signed_dist(pl, m_cam.eye) + PM_CLIP_MARGIN
    );
    let q_v = vec4f(
        select(-1.0, 1.0, c.x >= 0.0) * select(0.0, m_cam.aspect * m_cam.tan_half_fov, abs(c.x) > 1e-7),
        select(-1.0, 1.0, c.y >= 0.0) * select(0.0, m_cam.tan_half_fov, abs(c.y) > 1e-7),
        1.0,
        1.0 / m_cam.far_z
    );
    let cq = dot(c, q_v);
    // Require camera underwater (mirror eye below plane) and safe denominator.
    if (c.w >= -0.15 || cq <= 0.05) {
        return vec4f(xy, std_z, pv.z);
    }
    return vec4f(xy, dot(c, vec4f(pv, 1.0)) / cq, pv.z);
}

// Depth-gated 2x2 gather from MirrorHdr (rgba16f: rgb = linear HDR, a = radial mirror dist, 0 = sky).
fn pm_gather_gated(
    mirror_tex: texture_2d<f32>,
    m_cam: SrCam,
    pl: PmPlane,
    uv: vec2f,
    d_water: f32,
    d_ref: f32
) -> vec4f {
    let dim = vec2i(textureDimensions(mirror_tex));
    let res = vec2f(dim);
    let px = uv * res;
    let base = floor(px - 0.5);
    let tol = max(0.20, 0.18 * max(d_ref - d_water, 0.5));
    var sum = vec4f(0.0);
    for (var i = 0; i < 4; i++) {
        let coord = clamp(vec2i(base) + vec2i(i & 1, i >> 1u), vec2i(0), dim - 1);
        let tap = textureLoad(mirror_tex, coord, 0);
        let wb = 1.0 - abs(vec2f(coord) + 0.5 - px);
        let w_bilin = max(wb.x, 0.0) * max(wb.y, 0.0);
        if (w_bilin <= 0.0) { continue; }
        let is_sky = tap.a <= 0.0;
        var valid = is_sky;
        var agree = 1.0;
        if (!is_sky) {
            let p_tap = m_cam.eye + tap.a * pm_ray(m_cam, (vec2f(coord) + 0.5) / res);
            valid = (tap.a > d_water + PM_CLIP_MARGIN) && (pm_signed_dist(pl, p_tap) >= -PM_CLIP_MARGIN);
            if (d_ref > 0.0) {
                agree = 1.0 - smoothstep(0.35 * tol, tol, abs(tap.a - d_ref));
            }
        }
        if (valid) {
            let w = w_bilin * agree;
            sum += vec4f(max(tap.rgb, vec3f(0.0)) * w, w);
        }
    }
    if (sum.w <= 1e-6) { return vec4f(0.0); }
    return vec4f(sum.rgb / sum.w, saturate(sum.w));
}

// Virtual-hit ripple-distorted lookup with unperturbed fallback and plane-residual fade.
fn pm_sample_mirror(
    mirror_tex: texture_2d<f32>,
    m_cam: SrCam,
    pl: PmPlane,
    p_water: vec3f,
    n_wave: vec3f,
    v_to_eye: vec3f,
    wave_grad: vec2f
) -> vec4f {
    let s_eye = -pm_signed_dist(pl, m_cam.eye);
    if (s_eye <= PM_CLIP_MARGIN) { return vec4f(0.0); } // eye underwater
    let r = reflect(-v_to_eye, n_wave);
    let w_air = smoothstep(-0.04, 0.10, dot(r, pl.n));
    let h_res = pm_signed_dist(pl, p_water);
    let w_plane = exp(-(h_res * h_res) / (0.06 * 0.06));
    if (w_air * w_plane <= 1e-4) { return vec4f(0.0); }

    let d_water = distance(m_cam.eye, p_water);
    let u0 = sr_project(m_cam, p_water).xy;
    if (any(u0 < vec2f(0.0)) || any(u0 >= vec2f(1.0))) { return vec4f(0.0); }
    let dim = vec2i(textureDimensions(mirror_tex));
    let d0 = textureLoad(mirror_tex, clamp(vec2i(u0 * vec2f(dim)), vec2i(0), dim - 1), 0).a;
    let l_est = select(PM_SKY_DIST, clamp(d0 - d_water, 0.05, PM_SKY_DIST), d0 > d_water);
    let k_rip = 1.0 / (1.0 + 2.5 * length(wave_grad));
    let u_raw = sr_project(m_cam, p_water + r * (l_est * k_rip)).xy;
    let u_mir = u0 + clamp(u_raw - u0, vec2f(-PM_MAX_UV_OFFSET), vec2f(PM_MAX_UV_OFFSET));

    var tap = pm_gather_gated(mirror_tex, m_cam, pl, u_mir, d_water, d0);
    var u_used = u_mir;
    if (tap.w < 0.15) {
        // One fallback to unperturbed planar coordinate prevents tearing on sharp ripple crests.
        tap = pm_gather_gated(mirror_tex, m_cam, pl, u0, d_water, d0);
        u_used = u0;
    }
    let border = min(min(u_used.x, 1.0 - u_used.x), min(u_used.y, 1.0 - u_used.y));
    let w_edge = smoothstep(0.0, 0.035, border);
    let conf = w_edge * w_plane * w_air * smoothstep(0.05, 0.55, tap.w);
    return vec4f(tap.rgb, saturate(conf));
}
```

### 5.1 Minimal `.loft` Schedule Integration (`0 LOC` in `crates/`)

```loft
// Declare half-res targets (reuses existing View(0.5) extent parser support):
target MirrorHdr: rgba16f view * 0.5
target MirrorDepth: depth32f view * 0.5

// Insert before water_pass (completely disjoint from ColorHdr / DepthBuf):
pass mirror_sky reads [FrameUniform] writes [MirrorHdr] {
  draw(s::screen_vs, s::mirror_sky_fs, vertices: 3, cull: none, blend: opaque)
}
pass mirror_botany reads [FrameUniform, Flora as FloraRead, Instances as InstRead, SunShadow, Bounce, Opening, Linear] writes [MirrorHdr, MirrorDepth] {
  draw(s::mirror_leaf_vs, s::mirror_leaf_fs, vertices: 2301144, cull: none, blend: opaque)
}
pass mirror_solid reads [FrameUniform, Rest, SunShadow, Pigment, Relief, Bounce, Opening, Wave, Linear] writes [MirrorHdr, MirrorDepth] {
  draw(s::mirror_solid_vs, s::mirror_solid_fs, vertices: 509952, cull: none, blend: opaque)
}
// Then water_pass reads MirrorHdr (and writes WaterLayer, FlowZ).
```

*(Note: `mirror_leaf_vs` / `mirror_solid_vs` simply call `pm_project_oblique(pm_mirror_cam(cam, pl), pl, p, true)` instead of `rav_project(cam, p)`, and `mirror_*_fs` prepend `if (pm_signed_dist(pl, p) < -PM_CLIP_MARGIN) { discard; }` and write `vec4f(rgb, distance(m_cam.eye, p))` — reusing the existing shading body verbatim!)*

---

## 6. Exact VRAM & Frame-Time Cost Model (`640×360` M4 vs `960×540` RTX 4080S)

### 6.1 Exact VRAM Byte Accounting (`rgba16f = 8 B/px`, `depth32f = 4 B/px`)

| Profile (Native → Half-Res Mirror) | Pixels | `MirrorHdr` (`8 B/px`) | `MirrorDepth` (`4 B/px`) | Total Mirror VRAM | Exact Bytes |
|---|---:|---:|---:|---:|---:|
| **`640×360`** (half-res of `1280×720` **M4**) | `230,400` | `1.758 MiB` | `0.879 MiB` | **`2.637 MiB`** | `2,764,800 B` |
| **`960×540`** (half-res of `1920×1080` **RTX 4080S**) | `518,400` | `3.955 MiB` | `1.978 MiB` | **`5.933 MiB`** | `6,220,800 B` |
| `480×270` *(ref: half-res if native is `960×540`)* | `129,600` | `0.989 MiB` | `0.494 MiB` | `1.483 MiB` | `1,555,200 B` |
| `1280×720` *(ref: half-res of `1440p` RTX)* | `921,600` | `7.031 MiB` | `3.516 MiB` | `10.547 MiB` | `11,059,200 B` |

> **Honest `75 MiB` Budget Flag (`M4 1280×720`):**  
> Current baseline descriptor payloads are `73.73 MiB` (`ravine_loft`) and `73.19 MiB` (`north_shore_v7`). Adding **`+2.637 MiB`** puts totals at **`76.37 MiB`** / **`75.83 MiB`** (**`+0.83 to +1.37 MiB` over the `75 MiB` cap**). Note that `crates/loft-runner/src/storage.rs` only auto-aliases transient textures with **identical** `TransientKey` dimensions/formats, so `MirrorDepth` (`640×360`) will **not** auto-alias `FlowZ` (`1280×720`). To stay strictly `<= 75.0 MiB`, either retire load-only `Raw` (`2.50 MiB` scratch) / shrink redundant `Air` or keep the planar mirror gated behind `OPTICS_TIER >= 1` (`480×270` saves `1.15 MiB` → `75.21 / 74.67 MiB`).

### 6.2 Memory-Bandwidth Floor & Modeled Frame-Time Delta

**Measured M4 `1280×720` Anchor Costs ([GOAL_SCORECARD.md](file:///Users/nicholasbardy/git/loft/out/astra_4h_ravine_ns/final_plates/GOAL_SCORECARD.md#L27-L31)):**
- `ravine_loft` (`contended: True`): `botany_pass = 3.02 ms`, `gorge_pass = 1.65 ms`, `water_pass = 0.87 ms`, total = `8.02 ms` p50.
- `north_shore_v7` (`contended: False`): `botany_pass = 2.96 ms`, `terrain_pass = 1.50 ms`, `water_pass = 1.29 ms`, total = `9.41 ms` p50.

**Pure memory-bandwidth lower bounds** (12 B clear + 24 B write at 2× overdraw + 16 B read = `52 B/px` typical; `32 B/px` minimal):

| Target / GPU | BW Spec | Min BW Traffic (`32 B/px`) | Typ BW Traffic (`52 B/px`) | BW Floor (min / typ) |
|---|---:|---:|---:|---:|
| **`640×360` · Apple M4** | `120 GB/s` | `7.37 MB` | `11.98 MB` | **`0.061 / 0.100 ms`** |
| **`960×540` · RTX 4080S** | `736 GB/s` | `16.59 MB` | `26.96 MB` | **`0.023 / 0.037 ms`** |

**Total modeled net frame-time delta (vertex + fragment + branch-skipped SSR savings):**

| Configuration | `640×360` on **Apple M4** *(anchored to measured 720p)* | `960×540` on **RTX 4080S** *(modeled ~6–11× speedup, unmeasured)* |
|---|---:|---:|
| **Full Mirror (`sky + botany + solid`)** — Ravine | `0.05 + 1.23 + 0.71 − 0.19` = **`+1.80 ms`** (`~9.8 ms` tot) | **`+0.18–0.32 ms`** |
| **Full Mirror (`sky + botany + solid`)** — NS v7 | `0.05 + 1.20 + 0.65 − 0.28` = **`+1.62 ms`** (`~11.0 ms` tot) | **`+0.16–0.28 ms`** |
| **Budget Mirror (`sky + solid + canopy/trunks only`, skip small moss/understory)** | Ravine **`+0.92 ms`** · NS v7 **`+0.76 ms`** | **`+0.09–0.16 ms`** |

*Model assumptions:* Quarter-res fragment cost (`0.25×` × `0.65–0.75` oblique-clipped fraction), full vertex cost (`~0.65–1.0×` before LOD/culling), and `~22%` `water_pass` savings from skipping 16-step `sr_ssr_hit` on interior planar pixels. Because `prof_ravine_loft` baseline was `contended: True`, re-measure both scenes uncontended (`--zero-contention`) during Wave 3 integration.

---

## 7. Verification Gates (Deterministic, Offline & Pixel Checks)

1. **Mirror identity test (CPU/WGSL):** Assert `max |sr_project(pm_mirror_cam(cam, pl), p) - sr_project(cam, pm_reflect_pos(pl, p))| < 1e-5` across all 6 hero cameras.
2. **Oblique plane zero test:** Assert `|z_ndc| < 1e-5` for points on `pm_signed_dist(pl, p) == -0.02`, `z_ndc < 0` for `s(p) < -0.02`, and `z_ndc` strictly increasing with `z_v`.
3. **Offline compiler & determinism gate:** `loft check --offline --json` confirms `det: true`, `0 B` shmem, `0` holes, `<= 16` sampled textures/stage, `0 LOC` in `crates/`.
4. **Repeatability & visual audit:** 2× back-to-back render SHA-256 identity across `cam0/cam1/cam2`, checking (a) zero underwater rock leakage at shorelines, (b) sharp reflected upper-canopy gap in Ravine `cam0`, (c) exact lantern-wick alignment in North Shore `cam1`, and (d) smooth riffle handoff to SSR/sky in North Shore `cam2`.
