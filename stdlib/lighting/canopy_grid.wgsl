// SPDX-License-Identifier: Apache-2.0
//@import "ravine_canopy.wgsl"

// World metres, +Y up. Each atlas row holds eight consecutive XY slices.
const CG_ORIGIN: vec3f = vec3f(-7.2, -2.4, -21.6);
const CG_PITCH: f32 = 0.30;
const CG_DIMS: vec3u = vec3u(48u, 40u, 96u);
const CG_COARSE_DIMS: vec3u = vec3u(24u, 20u, 48u);

struct CgLight {
    bounce: vec3f,     // Mean incoming donor radiance over the sphere.
    visibility: f32,   // Mean transmittance over the sphere.
    moment: vec3f,     // Linear upper sky moment. Keep its magnitude when filtering.
    opening: f32,      // Mean transmittance over the upper hemisphere.
}

fn cg_addr(c: vec3u, dims: vec3u) -> vec2i {
    return vec2i(i32(c.x + dims.x * (c.z % 8u)), i32(c.y + dims.y * (c.z / 8u)));
}

fn cg_unaddr(px: vec2u, dims: vec3u) -> vec3u {
    let tile = px / dims.xy;
    return vec3u(px % dims.xy, tile.x + 8u * tile.y);
}

fn cg_center(c: vec3u) -> vec3f {
    return CG_ORIGIN + CG_PITCH * (vec3f(c) + 0.5);
}

fn cg_coarse_center(c: vec3u) -> vec3f {
    return CG_ORIGIN + (2.0 * CG_PITCH) * (vec3f(c) + 0.5);
}

fn cg_tri_sample(
    tex: texture_2d<f32>, sm: sampler, p_world: vec3f, dims: vec3u, pitch: f32,
) -> vec4f {
    // Clamp in local texels before adding either tile origin. Atlas clamping
    // alone would let the bilinear footprint reach an unrelated Z slice.
    let q = clamp((p_world - CG_ORIGIN) / pitch, vec3f(0.5), vec3f(dims) - 0.5);
    let z = q.z - 0.5;
    let z0 = u32(floor(z));
    let z1 = min(z0 + 1u, dims.z - 1u);
    let a = cg_addr(vec3u(0u, 0u, z0), dims);
    let b = cg_addr(vec3u(0u, 0u, z1), dims);
    let size = vec2f(textureDimensions(tex));
    let lo = textureSampleLevel(tex, sm, (vec2f(a) + q.xy) / size, 0.0);
    let hi = textureSampleLevel(tex, sm, (vec2f(b) + q.xy) / size, 0.0);
    return mix(lo, hi, fract(z));
}

fn cg_sample(
    bounce_tex: texture_2d<f32>, open_tex: texture_2d<f32>, sm: sampler,
    p_world: vec3f, n_geo: vec3f,
) -> CgLight {
    // Use the facing geometric normal for the half-cell bias, before shading.
    let p = p_world + 0.5 * CG_PITCH * n_geo;
    let cell = (p - CG_ORIGIN) / CG_PITCH;
    let edge = min(cell, vec3f(CG_DIMS) - cell);
    let weight = smoothstep(0.0, 1.0, min(edge.x, min(edge.y, edge.z)));
    let exterior = CgLight(vec3f(0.0), 1.0, vec3f(0.0, 0.5, 0.0), 1.0);
    if weight <= 0.0 {
        return exterior;
    }
    let b = cg_tri_sample(bounce_tex, sm, p, CG_DIMS, CG_PITCH);
    let o = cg_tri_sample(open_tex, sm, p, CG_DIMS, CG_PITCH);
    return CgLight(
        mix(exterior.bounce, b.rgb, weight),
        mix(exterior.visibility, b.a, weight),
        mix(exterior.moment, o.rgb, weight),
        mix(exterior.opening, o.a, weight),
    );
}

fn cg_sky(g: CgLight, n: vec3f) -> f32 {
    let n_unit = n * inverseSqrt(max(dot(n, n), 1e-12));
    return clamp(0.5 * g.opening + dot(n_unit, g.moment), 0.0, 1.0);
}

// Donor reflectance is baked. The caller applies the receiver material once.
fn cg_indirect_irradiance(g: CgLight, n: vec3f, sky_rgb: vec3f) -> vec3f {
    return g.bounce + sky_rgb * cg_sky(g, n);
}

// Scale the floor by the opening so a sealed cell remains dark.
fn cg_sky_soft(g: CgLight, n: vec3f, floor_gain: f32) -> f32 {
    return clamp(0.55 * g.opening + 0.85 * dot(rc_safe_norm(n), g.moment),
                 floor_gain * g.opening, 1.0);
}

fn cg_sample_biased(
    bounce_tex: texture_2d<f32>, open_tex: texture_2d<f32>, sm: sampler,
    p_world: vec3f, n_geo: vec3f, bias_m: f32,
) -> CgLight {
    // Total displacement in metres (e.g. CG_PITCH for a trunk). Suppress the
    // built-in half-cell shift so zero bias samples the blade centre exactly.
    let p = p_world + bias_m * rc_safe_norm(n_geo);
    return cg_sample(bounce_tex, open_tex, sm, p, vec3f(0));
}
