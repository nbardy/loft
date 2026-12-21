// SPDX-License-Identifier: Apache-2.0
// Geometry-agnostic edge, chamfer, tube, and corner light-transport primitives.
// Pure compute- & fragment-safe WGSL: zero @group/@binding, zero entry points,
// zero screen-space derivatives (see edge_optics_frag.wgsl for dpdx/dpdy wrappers).
// Does NOT import or depend on legacy pbr_layers.wgsl::pbr_ggx_albedo or energy.in.
//
// Conventions:
//   - Unit directions point away from the shading interaction.
//   - Perceptual roughness r is squared once to GGX shape alpha = r^2.
//   - Footprint-to-GGX covariance folding is calibrated to independent Gaussian
//     slope variance (Beckmann core equivalent) with a single trace clamp on
//     the summed added matrix.

const EDGE_PI: f32 = 3.14159265359;
const EDGE_INV_PI: f32 = 0.31830988618;
const EDGE_ALPHA_MIN: f32 = 0.001;

struct EdgeFilterResult {
    alpha_xy: vec2f,
    trace_added: f32,
    clamped: f32,
    major_tangent: vec3f,
    _pad0: f32,
    bitangent: vec3f,
    _pad1: f32,
}

struct EdgeConductorNk {
    n: vec3f,
    _pad0: f32,
    k: vec3f,
    _pad1: f32,
}

struct EdgeShapeOp {
    s: vec4f, // (s00, s01, s10, s11) in local (t, b) frame
    valid: u32,
    _pad0: u32,
    _pad1: u32,
    _pad2: u32,
}

struct EdgeCurvature {
    mean_h: f32,
    gauss_k: f32,
    k1: f32,
    k2: f32,
    k_valid: u32,
    valid: u32,
    _pad0: u32,
    _pad1: u32,
}

struct EdgeBevelResult {
    alpha_eff: vec2f,
    wear_weight: f32,
    crevice_vis: f32,
}

alias loft_type_EdgeFilterResult = EdgeFilterResult;
alias loft_type_EdgeConductorNk = EdgeConductorNk;
alias loft_type_EdgeShapeOp = EdgeShapeOp;
alias loft_type_EdgeCurvature = EdgeCurvature;
alias loft_type_EdgeBevelResult = EdgeBevelResult;

// Right-handed orthonormal basis (t, b, n) with safe fallback when hint_t || n.
fn edge_orthonormal_frame(n_in: vec3f, hint_t: vec3f) -> mat3x3f {
    let n_len2 = dot(n_in, n_in);
    let n = select(vec3f(0.0, 0.0, 1.0), n_in * inverseSqrt(max(n_len2, 1e-30)), n_len2 > 1e-20);
    let proj = hint_t - n * dot(n, hint_t);
    let proj2 = dot(proj, proj);
    let fallback_axis = select(vec3f(0.0, 0.0, 1.0), vec3f(0.0, 1.0, 0.0), abs(n.z) > 0.9);
    let fb = cross(fallback_axis, n);
    let t = select(
        fb * inverseSqrt(max(dot(fb, fb), 1e-30)),
        proj * inverseSqrt(max(proj2, 1e-30)),
        proj2 > 1e-12
    );
    let b = normalize(cross(n, t));
    return mat3x3f(t, b, n);
}

// Unified footprint-to-GGX covariance filter (single trace clamp on summed A_add).
// gx, gy are tangent-plane normal changes (t·dn/dx, b·dn/dx) and (t·dn/dy, b·dn/dy)
// over a unit box footprint (variance factor 1/12). Returns rotated (alpha_xy, t, b).
fn edge_filter_footprint(
    alpha_xy: vec2f,
    n_in: vec3f,
    t_in: vec3f,
    b_in: vec3f,
    gx: vec2f,
    gy: vec2f,
    strength: f32,
    max_trace: f32
) -> EdgeFilterResult {
    let k_str = max(strength, 0.0);
    let tr_cap = max(max_trace, 0.0);

    // Ensure a valid orthonormal frame even if caller passes unnormalized vectors.
    let frame = edge_orthonormal_frame(n_in, t_in);
    let t0 = frame[0];
    let n0 = frame[2];
    let handed = select(-1.0, 1.0, dot(cross(t0, b_in), n0) >= 0.0);
    let b0 = frame[1] * handed;

    let a_in = clamp(alpha_xy, vec2f(0.0), vec2f(1.0));
    if k_str <= 0.0 || tr_cap <= 0.0 {
        let a_out = clamp(a_in, vec2f(EDGE_ALPHA_MIN), vec2f(1.0));
        return EdgeFilterResult(a_out, 0.0, 0.0, t0, 0.0, b0, 0.0);
    }

    // Box-filter slope covariance C = (gx gx^T + gy gy^T) / 12.
    // A_add = 2 * strength * C = (strength / 6) * (gx gx^T + gy gy^T).
    let scale = k_str * (1.0 / 6.0);
    var add00 = scale * (gx.x * gx.x + gy.x * gy.x);
    var add01 = scale * (gx.x * gx.y + gy.x * gy.y);
    var add11 = scale * (gx.y * gx.y + gy.y * gy.y);

    // Single trace clamp on the summed added matrix (preserves anisotropy ratio & angle).
    let raw_tr = add00 + add11;
    var was_clamped = 0.0;
    if raw_tr > tr_cap {
        let s = tr_cap / max(raw_tr, 1e-30);
        add00 *= s;
        add01 *= s;
        add11 *= s;
        was_clamped = 1.0;
    }
    let tr_applied = add00 + add11;

    // Symmetric positive-semidefinite matrix A = diag(alpha^2) + A_add.
    let m00 = a_in.x * a_in.x + add00;
    let m01 = add01;
    let m11 = a_in.y * a_in.y + add11;

    let mid = 0.5 * (m00 + m11);
    let half_diff = 0.5 * (m00 - m11);
    let disc = sqrt(max(half_diff * half_diff + m01 * m01, 0.0));

    // Relative near-isotropic threshold keeps original frame at ties (zero roll flip).
    if disc <= 1e-6 * max(mid, 1e-6) {
        let r_iso = clamp(sqrt(max(mid, 0.0)), EDGE_ALPHA_MIN, 1.0);
        return EdgeFilterResult(vec2f(r_iso, r_iso), tr_applied, was_clamped, t0, 0.0, b0, 0.0);
    }

    // Stable eigenpair: large = mid + disc, small = det / large when conditioned.
    let lam_large = max(mid + disc, 0.0);
    let det = max(m00 * m11 - m01 * m01, 0.0);
    let lam_small = det / max(lam_large, 1e-30);

    // Principal eigenvector in (t0, b0) basis with consistent sign alignment to t0.
    let angle = 0.5 * atan2(2.0 * m01, m00 - m11);
    var ev = vec2f(cos(angle), sin(angle));
    if ev.x < 0.0 {
        ev = -ev;
    }
    let t_rot_raw = ev.x * t0 + ev.y * b0;
    let t_proj = t_rot_raw - n0 * dot(n0, t_rot_raw);
    let t_rot = t_proj * inverseSqrt(max(dot(t_proj, t_proj), 1e-30));
    let b_rot = normalize(cross(n0, t_rot)) * handed;

    let alpha_out = clamp(
        sqrt(vec2f(lam_large, lam_small)),
        vec2f(EDGE_ALPHA_MIN),
        vec2f(1.0)
    );
    return EdgeFilterResult(alpha_out, tr_applied, was_clamped, t_rot, 0.0, b_rot, 0.0);
}

// Toksvig normal-length approximation routed through edge_filter_footprint so it
// shares the exact same single trace clamp. Zero-mean normal maps to max_trace.
fn edge_toksvig_footprint(
    alpha_xy: vec2f,
    n_in: vec3f,
    t_in: vec3f,
    b_in: vec3f,
    mean_normal: vec3f,
    strength: f32,
    max_trace: f32
) -> EdgeFilterResult {
    let l = clamp(length(mean_normal), 0.0, 1.0);
    // First-order normal-length slope variance: sigma^2 = (1 - l) / l.
    // Equivalent isotropic box-filter derivatives satisfy (gx^2) / 12 = sigma^2.
    let sigma2 = select(max(max_trace, 0.0) / max(4.0 * strength, 1e-20), (1.0 - l) / max(l, 1e-6), l > 1e-6);
    let g = sqrt(max(12.0 * sigma2, 0.0));
    return edge_filter_footprint(
        alpha_xy, n_in, t_in, b_in,
        vec2f(g, 0.0), vec2f(0.0, g),
        strength, max_trace
    );
}

// Ray-cone pushforward through a 2D Weingarten shape operator S into the exact
// same footprint filter. cone_width is full cone width in metres at the hit.
fn edge_ray_cone_footprint(
    alpha_xy: vec2f,
    n_in: vec3f,
    t_in: vec3f,
    b_in: vec3f,
    ray_dir: vec3f,
    cone_width: f32,
    shape_op: EdgeShapeOp,
    strength: f32,
    max_trace: f32
) -> EdgeFilterResult {
    if shape_op.valid == 0u || !(cone_width > 0.0) || dot(ray_dir, ray_dir) < 1e-20 {
        return edge_filter_footprint(
            alpha_xy, n_in, t_in, b_in,
            vec2f(0.0), vec2f(0.0),
            0.0, max_trace
        );
    }
    let frame = edge_orthonormal_frame(n_in, t_in);
    let n0 = frame[2];
    let t0 = frame[0];
    // S is expressed in the caller's frame, including mirrored UV charts.
    let b0 = frame[1] * select(-1.0, 1.0, dot(frame[1], b_in) >= 0.0);
    let rd = ray_dir * inverseSqrt(max(dot(ray_dir, ray_dir), 1e-30));
    let mu = max(abs(dot(n0, rd)), 0.05);
    let d_tan = vec2f(dot(t0, rd), dot(b0, rd));
    let d_tan2 = dot(d_tan, d_tan);
    let u_par = select(vec2f(1.0, 0.0), d_tan * inverseSqrt(max(d_tan2, 1e-30)), d_tan2 > 1e-10);
    let u_perp = vec2f(-u_par.y, u_par.x);

    let dx = u_par * (cone_width / mu);
    let dy = u_perp * cone_width;

    // Linear pushforward dn = S * dp in common (t0, b0) coordinates.
    let s = shape_op.s;
    let gx = vec2f(s.x * dx.x + s.y * dx.y, s.z * dx.x + s.w * dx.y);
    let gy = vec2f(s.x * dy.x + s.y * dy.y, s.z * dy.x + s.w * dy.y);
    return edge_filter_footprint(alpha_xy, n0, t0, b0, gx, gy, strength, max_trace);
}

// Signed paraxial ray-cone update across distance dist on curvature normal_k.
// Returns vec2f(next_width, next_spread). Preserves signed focusing before focus.
fn edge_advance_cone(cone_width: f32, cone_spread: f32, dist: f32, normal_k: f32, rough_alpha: f32) -> vec2f {
    let w = max(cone_width, 0.0);
    // A cone crossing focus widens again. Positive roughness requests a conservative LOD.
    let signed_w = w + max(dist, 0.0) * cone_spread;
    let w_next = abs(signed_w);
    let paraxial = select(cone_spread, -cone_spread, signed_w <= 0.0 && cone_spread < 0.0) + 2.0 * normal_k * w_next;
    let spread_next = select(paraxial, max(abs(paraxial), rough_alpha), rough_alpha > 0.0);
    return vec2f(w_next, spread_next);
}

// Snell angular magnification in the incidence plane with critical-incidence cap.
fn edge_advance_cone_refract(
    cone_width: f32,
    cone_spread: f32,
    dist: f32,
    eta_o: f32,
    eta_i: f32,
    cos_i: f32,
    cos_t: f32
) -> vec2f {
    let advanced = edge_advance_cone(cone_width, cone_spread, dist, 0.0, 0.0);
    let rho = max(eta_o, 1e-5) / max(eta_i, 1e-5);
    let mag = clamp(rho * max(cos_i, 0.0) / max(cos_t, 0.05), 0.05, 20.0);
    return vec2f(advanced.x, advanced.y * mag);
}

// Singularity-free unpolarized air-conductor Fresnel for complex IOR (n + i*k).
// Explicit (n=1, k=0) bypass; cancellation-free a^2 formula when U < 0.
fn edge_conductor_fresnel(mu_in: f32, n_in: f32, k_in: f32) -> f32 {
    let n = max(n_in, 1e-5);
    let k = max(k_in, 0.0);
    if n == 1.0 && k == 0.0 {
        return 0.0;
    }
    let mu = clamp(mu_in, 0.0, 1.0);
    let mu2 = mu * mu;
    let s2 = max(0.0, 1.0 - mu2);
    let n2 = n * n;
    let k2 = k * k;
    let u = n2 - k2 - s2;
    let cross_nk = 2.0 * n * k;
    let r = sqrt(u * u + cross_nk * cross_nk);
    // Avoid subtraction cancellation when u < 0.
    let a2 = select(
        0.5 * (r + u),
        (2.0 * n2 * k2) / max(r - u, 1e-30),
        u < 0.0
    );
    let a = sqrt(max(a2, 0.0));
    let b2 = select(0.5 * (r - u), 2.0 * n2 * k2 / max(r + u, 1e-30), u > 0.0);
    let rs = ((a - mu) * (a - mu) + b2) / max((a + mu) * (a + mu) + b2, 1e-30);
    let am = a * mu;
    let bm2 = b2 * mu * mu;
    let rp = rs * (((am - s2) * (am - s2) + bm2) / max((am + s2) * (am + s2) + bm2, 1e-30));
    return clamp(0.5 * (rs + rp), 0.0, 1.0);
}

fn edge_conductor_fresnel_rgb(mu_in: f32, n_rgb: vec3f, k_rgb: vec3f) -> vec3f {
    return vec3f(
        edge_conductor_fresnel(mu_in, n_rgb.x, k_rgb.x),
        edge_conductor_fresnel(mu_in, n_rgb.y, k_rgb.y),
        edge_conductor_fresnel(mu_in, n_rgb.z, k_rgb.z)
    );
}

// Gulbrandsen (2014) artistic (F0, artist_edge_tint) -> complex (n, k) inversion.
// Distinct from OpenPBR F82 tint. Explicit dielectric endpoint at g == 0.
fn edge_gulbrandsen_nk_scalar(f0_in: f32, artist_edge_tint: f32) -> vec2f {
    let r = clamp(f0_in, 0.0, 0.999);
    if r <= 1e-6 {
        return vec2f(1.0, 0.0);
    }
    let g = clamp(artist_edge_tint, 0.0, 1.0);
    let sr = sqrt(r);
    let n_min = (1.0 - r) / (1.0 + r);
    let n_max = (1.0 + sr) / max(1.0 - sr, 1e-6);
    let n = mix(n_max, n_min, g);
    if g <= 0.0 {
        return vec2f(n, 0.0);
    }
    // Factor the quadratic at both dielectric roots to avoid cancellation near g=0.
    let k2 = g * (n_max - n_min) * (n - 1.0 / n_max);
    return vec2f(n, sqrt(max(k2, 0.0)));
}

fn edge_gulbrandsen_nk_rgb(f0: vec3f, artist_edge_tint: vec3f) -> EdgeConductorNk {
    let x = edge_gulbrandsen_nk_scalar(f0.x, artist_edge_tint.x);
    let y = edge_gulbrandsen_nk_scalar(f0.y, artist_edge_tint.y);
    let z = edge_gulbrandsen_nk_scalar(f0.z, artist_edge_tint.z);
    return EdgeConductorNk(vec3f(x.x, y.x, z.x), 0.0, vec3f(x.y, y.y, z.y), 0.0);
}

// Cosine-weighted Schlick average Fresnel: (1 + 20 F0) / 21.
fn edge_fresnel_avg_schlick(f0: vec3f) -> vec3f {
    return (vec3f(1.0) + 20.0 * clamp(f0, vec3f(0.0), vec3f(1.0))) * (1.0 / 21.0);
}

// 3-point Gauss-Legendre approximation in u = mu^2 for conductor F_avg.
fn edge_fresnel_avg_conductor(n_rgb: vec3f, k_rgb: vec3f) -> vec3f {
    return (
        5.0 * edge_conductor_fresnel_rgb(0.335711, n_rgb, k_rgb) +
        8.0 * edge_conductor_fresnel_rgb(0.707107, n_rgb, k_rgb) +
        5.0 * edge_conductor_fresnel_rgb(0.941965, n_rgb, k_rgb)
    ) * (1.0 / 18.0);
}

// Pure reciprocal Kulla-Conty (2017) multi-scatter BRDF term from matched (e_o, e_i, e_avg).
// Smooth limit guard returns 0 when 1 - e_avg < 1e-7.
fn edge_ggx_kulla_conty_raw(e_o: f32, e_i: f32, e_avg: f32, f_avg_in: vec3f) -> vec3f {
    let ea = clamp(e_avg, 0.0, 1.0);
    let lost = 1.0 - ea;
    if lost < 1e-7 {
        return vec3f(0.0);
    }
    let favg = clamp(f_avg_in, vec3f(0.0), vec3f(1.0));
    let eo = clamp(e_o, 0.0, 1.0);
    let ei = clamp(e_i, 0.0, 1.0);
    let f_ms = (favg * favg * ea) / max(vec3f(1.0) - favg * lost, vec3f(1e-6));
    return f_ms * (((1.0 - eo) * (1.0 - ei) * EDGE_INV_PI) / lost);
}

// EdgeDfg stores 1-E on cubic cosine knots, quadratic roughness knots.
// Interpolate linearly in physical cosine, so the row integral stays exact.
fn edge_dfg_knot(x: i32, last: i32) -> f32 {
    let t = f32(x) / f32(last);
    return t*t*t;
}

fn edge_dfg_loss(lut: texture_2d<f32>, x: i32, y: f32, last: i32) -> f32 {
    let j = i32(y);
    return mix(textureLoad(lut, vec2i(x,j), 0).r,
               textureLoad(lut, vec2i(x,min(j+1,last)), 0).r, fract(y));
}

fn edge_dfg_e_lookup(lut: texture_2d<f32>, mu: f32, rough: f32) -> f32 {
    let last = vec2i(textureDimensions(lut)) - 1;
    let m = saturate(mu);
    let y = sqrt(saturate(rough)) * f32(last.y);
    let i = min(i32(pow(m, 1.0/3.0)*f32(last.x)), last.x-1);
    let lo = edge_dfg_knot(i,last.x);
    let hi = edge_dfg_knot(i+1,last.x);
    return 1.0 - mix(edge_dfg_loss(lut,i,y,last.y), edge_dfg_loss(lut,i+1,y,last.y),
                     saturate((m-lo)/(hi-lo)));
}

// Integrate each linear segment against 2 mu. Cache this once per
// roughness outside the light loop, never once per sampled direction.
fn edge_dfg_mean(lut: texture_2d<f32>, rough: f32) -> f32 {
    let last = vec2i(textureDimensions(lut)) - 1;
    let y = sqrt(saturate(rough)) * f32(last.y);
    var a = edge_dfg_loss(lut,0,y,last.y);
    var lo = 0.0;
    var total = 0.0;
    for (var i = 1; i <= last.x; i++) {
        let b = edge_dfg_loss(lut,i,y,last.y);
        let hi = edge_dfg_knot(i,last.x);
        total += (hi-lo) * ((2.0*lo+hi)*a+(lo+2.0*hi)*b);
        lo = hi;
        a = b;
    }
    return saturate(1.0-total/3.0);
}

// Isotropic only. Supply edge_dfg_mean from the same LUT and roughness.
fn edge_ggx_kulla_conty_dfg(
    lut: texture_2d<f32>, mu_o: f32, mu_i: f32, rough: f32, e_avg: f32, f_avg: vec3f
) -> vec3f {
    return edge_ggx_kulla_conty_raw(edge_dfg_e_lookup(lut, mu_o, rough),
        edge_dfg_e_lookup(lut, mu_i, rough), e_avg, f_avg);
}

// Turquin (2019) split-sum IBL multiplier ONLY. View-dependent, NON-RECIPROCAL:
// never apply to direct-light NEE or bidirectional continuation paths.
fn edge_ggx_turquin_ibl(e_o: f32, f0: vec3f) -> vec3f {
    let e = clamp(e_o, 0.05, 1.0);
    return vec3f(1.0) + clamp(f0, vec3f(0.0), vec3f(1.0)) * ((1.0 - e) / e);
}

// SDF curvature from caller-supplied gradient and symmetric Hessian entries.
// h_diag = (Hxx, Hyy, Hzz), h_off = (Hxy, Hxz, Hyz). Convex-positive convention.
fn edge_sdf_curvature_from_hessian(grad: vec3f, h_diag: vec3f, h_off: vec3f) -> EdgeCurvature {
    let g_len = length(grad);
    if !(g_len > 1e-5) {
        return EdgeCurvature(0.0, 0.0, 0.0, 0.0, 0u, 0u, 0u, 0u);
    }
    let n = grad / g_len;
    let frame = edge_orthonormal_frame(n, vec3f(1.0, 0.0, 0.0));
    let t = frame[0];
    let b = frame[1];
    let inv_len = 1.0 / g_len;

    // Project symmetric 3x3 Hessian onto 2x2 tangent plane (t, b).
    let ht = vec3f(
        h_diag.x * t.x + h_off.x * t.y + h_off.y * t.z,
        h_off.x * t.x + h_diag.y * t.y + h_off.z * t.z,
        h_off.y * t.x + h_off.z * t.y + h_diag.z * t.z
    );
    let hb = vec3f(
        h_diag.x * b.x + h_off.x * b.y + h_off.y * b.z,
        h_off.x * b.x + h_diag.y * b.y + h_off.z * b.z,
        h_off.y * b.x + h_off.z * b.y + h_diag.z * b.z
    );
    let s00 = dot(t, ht) * inv_len;
    let s01 = dot(t, hb) * inv_len;
    let s11 = dot(b, hb) * inv_len;

    let mean_h = 0.5 * (s00 + s11);
    let gauss_k = s00 * s11 - s01 * s01;
    let half_d = 0.5 * (s00 - s11);
    let disc = sqrt(max(half_d * half_d + s01 * s01, 0.0));
    return EdgeCurvature(mean_h, gauss_k, mean_h + disc, mean_h - disc, 1u, 1u, 0u, 0u);
}

// 6-tap Laplacian fallback (unit-gradient SDF assumption). K is UNKNOWN (k_valid = 0).
fn edge_sdf_curvature_6tap(
    d0: f32,
    dxp: f32, dxm: f32,
    dyp: f32, dym: f32,
    dzp: f32, dzm: f32,
    tap_h: f32
) -> EdgeCurvature {
    if !(tap_h > 1e-6) {
        return EdgeCurvature(0.0, 0.0, 0.0, 0.0, 0u, 0u, 0u, 0u);
    }
    let lap = ((dxp - d0) + (dxm - d0)) + ((dyp - d0) + (dym - d0)) + ((dzp - d0) + (dzm - d0));
    let mean_h = lap / (2.0 * tap_h * tap_h);
    return EdgeCurvature(mean_h, 0.0, mean_h, mean_h, 0u, 1u, 0u, 0u);
}

// Mesh Weingarten operator from explicit position & normal Jacobians in (t, b).
// Uses relative determinant conditioning so tiny well-conditioned patches stay valid.
fn edge_mesh_shape_op(
    t: vec3f,
    b: vec3f,
    dp_dx: vec3f,
    dp_dy: vec3f,
    dn_dx: vec3f,
    dn_dy: vec3f
) -> EdgeShapeOp {
    let up0 = vec2f(dot(t, dp_dx), dot(t, dp_dy));
    let up1 = vec2f(dot(b, dp_dx), dot(b, dp_dy));
    let det = up0.x * up1.y - up0.y * up1.x;
    let fro2 = dot(up0, up0) + dot(up1, up1);
    if !(abs(det) > 1e-6 * max(fro2, 1e-30)) {
        return EdgeShapeOp(vec4f(0.0), 0u, 0u, 0u, 0u);
    }
    let inv_det = 1.0 / det;
    let iu0 = vec2f(up1.y, -up0.y) * inv_det;
    let iu1 = vec2f(-up1.x, up0.x) * inv_det;

    let un0 = vec2f(dot(t, dn_dx), dot(t, dn_dy));
    let un1 = vec2f(dot(b, dn_dx), dot(b, dn_dy));

    // S = Un * Up^-1, symmetrized to remove interpolated-normal asymmetry.
    let s00 = un0.x * iu0.x + un0.y * iu1.x;
    let s01 = un0.x * iu0.y + un0.y * iu1.y;
    let s10 = un1.x * iu0.x + un1.y * iu1.x;
    let s11 = un1.x * iu0.y + un1.y * iu1.y;
    let sym = 0.5 * (s01 + s10);
    return EdgeShapeOp(vec4f(s00, sym, sym, s11), 1u, 0u, 0u, 0u);
}

fn edge_curvature_from_shape(op: EdgeShapeOp) -> EdgeCurvature {
    if op.valid == 0u {
        return EdgeCurvature(0.0, 0.0, 0.0, 0.0, 0u, 0u, 0u, 0u);
    }
    let s00 = op.s.x;
    let s01 = 0.5 * (op.s.y + op.s.z);
    let s11 = op.s.w;
    let mean_h = 0.5 * (s00 + s11);
    let gauss_k = s00 * s11 - s01 * s01;
    let half_d = 0.5 * (s00 - s11);
    let disc = sqrt(max(half_d * half_d + s01 * s01, 0.0));
    return EdgeCurvature(mean_h, gauss_k, mean_h + disc, mean_h - disc, 1u, 1u, 0u, 0u);
}

// Quintic smootherstep on [0, 1].
fn edge_smoother01(x: f32) -> f32 {
    let t = clamp(x, 0.0, 1.0);
    return t * t * t * (t * (t * 6.0 - 15.0) + 10.0);
}

// Passive micro-bevel broadening & indirect-only crevice visibility hook.
// No nonlinear max() rim: broadens alpha once via a geometry-weighted convex mix.
// crevice_vis is a visibility multiplier in [0, 1] for INDIRECT irradiance only.
fn edge_bevel_and_crevice(
    alpha_xy: vec2f,
    curv: EdgeCurvature,
    bevel_radius_m: f32,
    bevel_alpha: f32,
    edge_strength: f32,
    corner_strength: f32,
    external_vis: f32,
    crevice_min_vis: f32
) -> EdgeBevelResult {
    let ext_v = clamp(external_vis, 0.0, 1.0);
    let a_base = clamp(alpha_xy, vec2f(EDGE_ALPHA_MIN), vec2f(1.0));
    if curv.valid == 0u || !(bevel_radius_m > 0.0) {
        return EdgeBevelResult(a_base, 0.0, ext_v);
    }
    let h_norm = clamp(curv.mean_h * bevel_radius_m, -8.0, 8.0);
    let k_norm = clamp(curv.gauss_k * bevel_radius_m * bevel_radius_m, -64.0, 64.0);
    let m_edge = edge_smoother01(max(h_norm, 0.0));
    // Require H > 0 and valid K for a true convex 3D corner.
    let m_corner = select(
        0.0,
        edge_smoother01(max(k_norm, 0.0)),
        curv.k_valid != 0u && curv.mean_h > 0.0
    );
    let m_conc = edge_smoother01(max(-h_norm, 0.0));
    let w = clamp(max(edge_strength, 0.0) * m_edge + max(corner_strength, 0.0) * m_corner, 0.0, 1.0);
    let ab = clamp(bevel_alpha, EDGE_ALPHA_MIN, 1.0);
    let a2_target = max(a_base * a_base, vec2f(ab * ab));
    let a_eff = clamp(sqrt(mix(a_base * a_base, a2_target, w)), vec2f(EDGE_ALPHA_MIN), vec2f(1.0));
    let c_vis = ext_v * mix(1.0, clamp(crevice_min_vis, 0.0, 1.0), m_conc);
    return EdgeBevelResult(a_eff, w, c_vis);
}
