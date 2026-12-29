// SPDX-License-Identifier: Apache-2.0
//@import "../../stdlib/materials/karst_solid_bake.wgsl"

struct QuadOut {
    @builtin(position) clip: vec4f,
    @location(0) uv: vec2f,
}

@vertex
fn vs_tri(@builtin(vertex_index) vid: u32) -> QuadOut {
    let p = array(vec2f(-1.0, -1.0), vec2f(3.0, -1.0), vec2f(-1.0, 3.0))[vid % 3u];
    return QuadOut(vec4f(p, 0.0, 1.0), 0.5 * p + 0.5);
}

@fragment
fn fs_karst(in: QuadOut) -> @location(0) vec4f {
    let p_m = vec3f(in.uv.x * 0.8, in.uv.y * 0.8, 0.25);
    let n_geo = normalize(vec3f(0.2, 0.9, 0.38));
    let sun_dir = normalize(vec3f(0.35, 0.82, 0.45));
    let basis = mat3x3f(vec3f(1.0, 0.0, 0.0), vec3f(0.0, 1.0, 0.0), vec3f(0.0, 0.0, 1.0));

    let s0 = ks_sample(p_m, n_geo, 0.004);
    let s1 = ks_sample_grad(p_m, vec3f(0.0), basis, KS_DEFAULT_TILE_M, 0.006, 17u);
    let nr = ks_apply_surface(s1, n_geo, 0.028, KS_DEFAULT_TILE_M, 0.65, sun_dir);
    let horizon = ks_micro_horizon(s1, 0.028, sun_dir);

    let ndl = max(0.0, dot(nr.xyz, sun_dir)) * horizon;
    let albedo = mix(vec3f(0.24, 0.23, 0.20), vec3f(0.55, 0.46, 0.34), saturate(0.5 * (s0.b + s1.ochre)));
    let lit = albedo * (0.25 * s1.g + ndl) + vec3f(0.04 * (1.0 - nr.w));
    return vec4f(lit, 1.0);
}
