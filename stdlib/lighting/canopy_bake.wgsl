// SPDX-License-Identifier: Apache-2.0
//@import "canopy_grid.wgsl"

@group(3) @binding(0) var Vox: texture_2d<f32>;
@group(3) @binding(1) var CoarseOut: texture_storage_2d<rgba16float, write>;
@group(3) @binding(2) var Coarse: texture_2d<f32>;
@group(3) @binding(3) var ExitantOut: texture_storage_2d<rgba16float, write>;
@group(3) @binding(4) var Exitant: texture_2d<f32>;
@group(3) @binding(5) var BounceOut: texture_storage_2d<rgba16float, write>;
@group(3) @binding(6) var OpeningOut: texture_storage_2d<rgba16float, write>;

// Directions point from donor to sun. Set weight to 1 for a single scene sun.
override CG_SUN0_X: f32 = 0.28;
override CG_SUN0_Y: f32 = 0.86;
override CG_SUN0_Z: f32 = 0.42;
override CG_SUN1_X: f32 = -0.38;
override CG_SUN1_Y: f32 = 0.82;
override CG_SUN1_Z: f32 = -0.42;
override CG_SUN0_WEIGHT: f32 = 0.50;
override CG_BACKLIT_TRANS: f32 = 0.0;

@compute @workgroup_size(8, 8, 1)
fn cg_reduce(@builtin(global_invocation_id) id: vec3u) {
    let base = 2u * cg_unaddr(id.xy, CG_COARSE_DIMS);
    let lo = cg_addr(base, CG_DIMS);
    // Even Z always starts a pair in the same eight-tile row.
    let hi = lo + vec2i(i32(CG_DIMS.x), 0);
    let dx = vec2i(1, 0);
    let dy = vec2i(0, 1);
    let merged = ravine_merge_octant_12path(
        textureLoad(Vox, lo, 0),
        textureLoad(Vox, lo + dx, 0),
        textureLoad(Vox, lo + dy, 0),
        textureLoad(Vox, lo + dx + dy, 0),
        textureLoad(Vox, hi, 0),
        textureLoad(Vox, hi + dx, 0),
        textureLoad(Vox, hi + dy, 0),
        textureLoad(Vox, hi + dx + dy, 0),
    );
    textureStore(CoarseOut, id.xy, merged);
}

// Uniform in elevation sine and spaced by the golden angle in azimuth.
fn cg_upper(j: u32) -> vec3f {
    let y = (f32(j) + 0.5) / 8.0;
    let az = 2.39996323 * f32(j);
    let r = sqrt(1.0 - y * y);
    return vec3f(r * cos(az), y, r * sin(az));
}

// Start in cell-edge coordinates. Return premultiplied radiance and residual T.
fn cg_trace(tex: texture_2d<f32>, dims: vec3u, start: vec3f, d: vec3f) -> vec4f {
    var cell = vec3i(start);
    let stride = vec3i(sign(d));
    // A parallel axis has its first crossing far beyond either box.
    let dt = vec3f(1.0) / max(abs(d), vec3f(1e-8));
    let f = fract(start);
    var next_t = select(f, 1.0 - f, d > vec3f(0.0)) * dt;
    var light = vec3f(0.0);
    var trans = 1.0;

    // Each iteration crosses at least one face: at most 184 fine or 92 coarse.
    let limit = dims.x + dims.y + dims.z;
    for (var i = 0u; i < limit; i++) {
        // Advance before loading to skip self. Cross tied faces together so
        // a corner touch never contributes a zero-length occluder.
        let t = min(next_t.x, min(next_t.y, next_t.z));
        let crossed = next_t == vec3f(t);
        cell += select(vec3i(0), stride, crossed);
        if any(cell < vec3i(0)) || any(cell >= vec3i(dims)) {
            break;
        }
        next_t += select(vec3f(0.0), dt, crossed);
        let donor = textureLoad(tex, cg_addr(vec3u(cell), dims), 0);
        light += trans * donor.rgb;
        trans *= 1.0 - donor.a;
        if trans < 1.0 / 256.0 {
            break;
        }
    }
    return vec4f(light, trans);
}

fn cg_opacity(c: vec3i) -> f32 {
    // Clamp signed neighbours before tiling, especially across Z slice rows.
    let cell = clamp(c, vec3i(0), vec3i(CG_DIMS) - 1);
    return textureLoad(Vox, cg_addr(vec3u(cell), CG_DIMS), 0).a;
}

// Unit sun directions and nine accumulated upper-hemisphere transmittances.
// Each rear lobe shares the visibility of its light, including in deep shade.
fn cg_return_eval_dual(
    vox: vec4f, n_est: vec3f, sky_sum: f32,
    sun0: vec3f, sun0_vis: f32, sun1: vec3f, sun1_vis: f32,
    w0: f32, backlit_trans: f32,
) -> vec4f {
    let mu = vec2f(dot(n_est, sun0), dot(n_est, sun1));
    let incidence = max(mu, vec2f(0)) + saturate(backlit_trans) * max(-mu, vec2f(0));
    let w = saturate(w0);
    let visible = vec2f(w, 1.0 - w) * vec2f(sun0_vis, sun1_vis);
    let solar = dot(visible, 0.28 + 0.72 * incidence);
    let diffuse = min(vox.rgb, vec3f(vox.a));
    let emission = vox.rgb - diffuse;
    let irradiance = vec3f(1.45 * sky_sum / 9.0) + vec3f(3.8, 3.45, 2.75) * solar;
    return vec4f(diffuse * irradiance + emission, vox.a);
}

@compute @workgroup_size(8, 8, 1)
fn cg_return(@builtin(global_invocation_id) id: vec3u) {
    cg_return_voxel(id, CG_BACKLIT_TRANS);
}

@compute @workgroup_size(8, 8, 1)
fn cg_return_backlit(@builtin(global_invocation_id) id: vec3u) {
    cg_return_voxel(id, max(CG_BACKLIT_TRANS, 0.42));
}

fn cg_return_voxel(id: vec3u, backlit_trans: f32) {
    let vox = textureLoad(Vox, id.xy, 0);
    if vox.a <= 0.002 {
        textureStore(ExitantOut, id.xy, vec4f(0.0));
        return;
    }

    // Keep the fine centre's quarter-cell offset inside its coarse parent.
    let c = vec3i(cg_unaddr(id.xy, CG_DIMS));
    let start = (vec3f(c) + 0.5) * 0.5;
    var sky = cg_trace(Coarse, CG_COARSE_DIMS, start, vec3f(0.0, 1.0, 0.0)).a;
    for (var j = 0u; j < 8u; j++) {
        sky += cg_trace(Coarse, CG_COARSE_DIMS, start, cg_upper(j)).a;
    }
    // Decreasing opacity points out of the donor. Average two solar directions
    // with their own transmittances so a blocked face cannot borrow visibility.
    let dx = vec3i(1, 0, 0);
    let dy = vec3i(0, 1, 0);
    let dz = vec3i(0, 0, 1);
    let n_est = rc_safe_norm(vec3f(cg_opacity(c-dx) - cg_opacity(c+dx),
                                  cg_opacity(c-dy) - cg_opacity(c+dy),
                                  cg_opacity(c-dz) - cg_opacity(c+dz)));
    // Leave literal normalization and accumulation order intact at the defaults.
    // Even a rounding change in a direction can change a tied DDA crossing.
    let dir0 = vec3f(CG_SUN0_X, CG_SUN0_Y, CG_SUN0_Z);
    let dir1 = vec3f(CG_SUN1_X, CG_SUN1_Y, CG_SUN1_Z);
    if backlit_trans > 0.0 || CG_SUN0_WEIGHT != 0.5 ||
       any(dir0 != vec3f(0.28, 0.86, 0.42)) || any(dir1 != vec3f(-0.38, 0.82, -0.42)) {
        let s0 = rc_safe_norm(dir0);
        let s1 = rc_safe_norm(dir1);
        let vis0 = cg_trace(Coarse, CG_COARSE_DIMS, start, s0).a;
        let vis1 = cg_trace(Coarse, CG_COARSE_DIMS, start, s1).a;
        textureStore(ExitantOut, id.xy, cg_return_eval_dual(
            vox, n_est, sky, s0, vis0, s1, vis1, CG_SUN0_WEIGHT, backlit_trans));
        return;
    }
    let suns = array(normalize(vec3f(0.28, 0.86, 0.42)), normalize(vec3f(-0.38, 0.82, -0.42)));
    var solar = 0.0;
    for (var i = 0u; i < 2u; i++) {
        let sun_vis = cg_trace(Coarse, CG_COARSE_DIMS, start, suns[i]).a;
        solar += 0.5 * sun_vis * (0.28 + 0.72 * max(dot(n_est, suns[i]), 0.0));
    }
    // Reflectance is premultiplied. Only the excess above alpha is emission.
    let diffuse = min(vox.rgb, vec3f(vox.a));
    let emission = vox.rgb - diffuse;
    let irradiance = vec3f(1.45 * sky / 9.0) + vec3f(3.8, 3.45, 2.75) * solar;
    let exitant = diffuse * irradiance + emission;
    textureStore(ExitantOut, id.xy, vec4f(exitant, vox.a));
}

@compute @workgroup_size(8, 8, 1)
fn cg_gather(@builtin(global_invocation_id) id: vec3u) {
    let start = vec3f(cg_unaddr(id.xy, CG_DIMS)) + 0.5;
    var bounce = vec4f(0.0);
    var sky = vec4f(0.0);
    for (var j = 0u; j < 8u; j++) {
        let d = cg_upper(j);
        let upper = cg_trace(Exitant, CG_DIMS, start, d);
        let lower = cg_trace(Exitant, CG_DIMS, start, -d);
        bounce += upper + lower;
        sky += upper.a * vec4f(d, 1.0);
    }
    // Eight golden-angle rays have nonzero mean XZ. Integrate a clear dome
    // analytically to match the exterior, retaining the raw moment elsewhere.
    let opening = select(sky / 8.0, vec4f(0.0, 0.5, 0.0, 1.0), sky.a == 8.0);
    // Geometric series with 1/2 to 7/12 recirculated as enclosure increases.
    // Only radiance gains 2.0–2.4x. Both transmittance integrals stay linear.
    let mean = bounce / 16.0;
    let gain = 12.0 / (5.0 + saturate(mean.a));
    textureStore(BounceOut, id.xy, vec4f(mean.rgb * gain, mean.a));
    textureStore(OpeningOut, id.xy, opening);
}
