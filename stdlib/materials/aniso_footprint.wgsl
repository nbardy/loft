// SPDX-License-Identifier: Apache-2.0
// Explicit pixel differentials. Camera axes are orthonormal, FOV is vertical,
// screen Y increases downwards and the pixels are square.
struct Aniso2Tap {
    lod: f32,
    major_tx: f32,
    eff_tx: f32,
    delta_st: vec2f, // sample at st +/- delta_st, wrapping each separately
}

struct AnisoWorldFp {
    dx_m: vec3f,
    dy_m: vec3f,
    width_m: f32,
    min_axis_m: f32,
}

// tx and ty are the columns of J in level-zero texels per screen pixel.
fn aniso_ellipse_2tap(tx: vec2f, ty: vec2f, tex_dim: f32, max_aniso: f32, max_lod: f32) -> Aniso2Tap {
    // JJ^T gives the principal direction in texture space.
    let a = tx.x * tx.x + ty.x * ty.x;
    let b = tx.x * tx.y + ty.x * ty.y;
    let c = tx.y * tx.y + ty.y * ty.y;
    let half_diff = 0.5 * (a - c);
    let rad = length(vec2f(half_diff, b));
    let lambda_max = 0.5 * (a + c) + rad;
    let major = sqrt(lambda_max);
    // The product of the singular values is |det J|. Subtracting the
    // eigenvalue radius from the mean loses the short axis at grazing angles.
    let minor = abs(tx.x * ty.y - tx.y * ty.x) / max(major, 1e-30);
    let inv_cap = 1.0 / max(max_aniso, 1.0);
    let eff = max(minor, major * inv_cap);
    let lod = clamp(log2(max(1.0, eff)), 0.0, max_lod);
    if rad == 0.0 || inv_cap == 1.0 {
        return Aniso2Tap(lod, major, eff, vec2f(0.0));
    }
    // Choose the longer eigenvector candidate so its diagonal terms add.
    let axis = normalize(select(vec2f(b, rad - half_diff), vec2f(rad + half_diff, b), half_diff >= 0.0));
    // Match the box variance. Use the eigenvalue gap directly near isotropy.
    // When the 2:1 cap binds this gives exactly a quarter-width on each side.
    let gap = min(2.0 * rad, lambda_max * (1.0 - inv_cap * inv_cap));
    return Aniso2Tap(lod, major, eff, axis * (sqrt(gap / 12.0) / tex_dim));
}

// Solve Pu du + Pv dv = pixel * axis + ray dt by scalar triple products.
// This inverts the pinhole Jacobian without ever differencing a wrapped chart.
fn aniso_from_tangents(
    cam_eye: vec3f, cam_fwd: vec3f, cam_right: vec3f, cam_up: vec3f,
    tan_half_fov: f32, near_z: f32, view_size: vec2f,
    p: vec3f, pu: vec3f, pv: vec3f,
    tex_per_unit: vec2f, tex_dim: f32, max_aniso: f32, max_lod: f32
) -> Aniso2Tap {
    let area = cross(pu, pv);
    let area_len = length(area);
    if area_len == 0.0 {
        // No chart inverse at a collapsed pole. Request the coarsest mip.
        return Aniso2Tap(max_lod, tex_dim, tex_dim, vec2f(0.0));
    }
    let d = p - cam_eye;
    let z = dot(d, cam_fwd);
    let depth = max(z, max(near_z, 1e-6));
    let ray = d + (depth - z) * cam_fwd;
    let pixel = 2.0 * depth * tan_half_fov / max(view_size.y, 1.0);
    let det = dot(ray, area);
    let safe_det = select(-1.0, 1.0, det >= 0.0) * max(abs(det), 0.03 * length(ray) * area_len);
    let u = cross(pv, ray);
    let v = cross(ray, pu);
    let scale = tex_per_unit * (pixel / safe_det);
    let tx = scale * vec2f(dot(u, cam_right), dot(v, cam_right));
    let ty = -scale * vec2f(dot(u, cam_up), dot(v, cam_up));
    return aniso_ellipse_2tap(tx, ty, tex_dim, max_aniso, max_lod);
}

// Differentiate a ray-plane intersection. Clamp the shared denominator at
// the silhouette, keeping both numerators tangent even inside the clamp.
fn aniso_world_fp(
    cam_eye: vec3f, cam_fwd: vec3f, cam_right: vec3f, cam_up: vec3f,
    tan_half_fov: f32, near_z: f32, view_size: vec2f,
    p: vec3f, n_geo: vec3f
) -> AnisoWorldFp {
    let d = p - cam_eye;
    let z = dot(d, cam_fwd);
    let depth = max(z, max(near_z, 1e-6));
    let ray = d + (depth - z) * cam_fwd;
    let pixel = 2.0 * depth * tan_half_fov / max(view_size.y, 1.0);
    let dn = dot(ray, n_geo);
    let limit = max(1e-30, 0.03 * length(ray) * length(n_geo));
    let scale = pixel * select(-1.0, 1.0, dn >= 0.0) / max(abs(dn), limit);
    let dx = scale * (dn * cam_right - dot(cam_right, n_geo) * ray);
    let dy = -scale * (dn * cam_up - dot(cam_up, n_geo) * ray);
    let a = dot(dx, dx);
    let c = dot(dy, dy);
    let major = sqrt(0.5 * (a + c) + length(vec2f(0.5 * (a - c), dot(dx, dy))));
    let minor = length(cross(dx, dy)) / max(major, 1e-30);
    return AnisoWorldFp(dx, dy, major, minor);
}
