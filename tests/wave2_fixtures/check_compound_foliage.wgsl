// SPDX-License-Identifier: Apache-2.0
//@import "../../stdlib/botany/compound_foliage.wgsl"
//@import "../../stdlib/botany/trunk_relief.wgsl"

@group(1) @binding(0) var<storage, read> FloraRead: array<FloraVertex>;
@group(2) @binding(0) var<storage, read_write> FloraOut: array<FloraVertex>;

@compute @workgroup_size(64, 1, 1)
fn grow_foliage_cs(@builtin(global_invocation_id) gid: vec3u) {
    let idx = gid.x;
    if idx >= 512u { return; }
    let corner = vec2f(f32(idx & 1u), f32((idx >> 1u) & 1u));
    let axis = normalize(vec3f(0.2, 0.9, -0.35));
    let wing = normalize(vec3f(0.95, -0.1, 0.28));
    let kind = idx % 6u;
    var pt: RsPoint;
    var organ = 14u;
    if kind == 0u {
        pt = cf_sword_frond(axis, wing, 0.85, 0.3, 11u, idx % 84u, corner, false);
    } else if kind == 1u {
        pt = cf_sword_frond(axis, wing, 0.85, 0.3, 13u, idx % 84u, corner, true);
    } else if kind == 2u {
        pt = cf_cedar_spray(axis, wing, 0.55, 17u, idx % 32u, corner);
        let plume = cf_cedar_plume(pt.p, axis, wing, 0.22, 1.0, 19u, corner);
        pt.p = mix(pt.p, plume.p, 0.5);
        organ = 15u;
    } else if kind == 3u {
        pt = cf_redwood_bough(axis, wing, 0.72, 23u, idx % 32u, corner);
        organ = 18u;
    } else if kind == 4u {
        pt = cf_salal_cane(axis, wing, 0.48, 29u, idx % 24u, corner);
        let blade = RsBlade(pt.p, pt.p + 0.08 * axis, wing, cross(axis, wing), 0.08, 0.045);
        let leaf = cf_salal_leaf(blade, 31u, corner, true);
        pt.p = mix(pt.p, leaf.p, 0.5);
        organ = 19u;
    } else {
        let a = RsBranchEnd(vec3f(0.0, 0.0, 0.0), vec3f(0.0, 1.0, 0.0), vec3f(1.0, 0.0, 0.0), 0.22, 0.0);
        let b = RsBranchEnd(vec3f(0.0, 1.2, 0.0), vec3f(0.0, 1.0, 0.0), vec3f(1.0, 0.0, 0.0), 0.18, 1.2);
        pt = rs_limb_n(a, b, idx % 8u, 8u, corner);
        let c_disp = cedar_fluted_bark_displacement(f32(idx) * 0.25, 0.8, 0.32, 37u);
        let d_disp = deciduous_bark_relief(f32(idx) * 0.25, 0.8, 0.25, 41u);
        let r_disp = redwood_fluted_bark_displacement(f32(idx) * 0.25, 1.2, 0.45, 43u);
        pt.p += pt.n * (0.2 * (c_disp.x + d_disp.x + r_disp.x));
        organ = 14u;
    }
    FloraOut[idx] = cf_pack_proc_vertex(pt.p, pt.n, axis, pt.uv, organ, idx, 1u, vec4f(0.5, 0.4, 0.3, 0.2));
}

struct FloraOutVert {
    @builtin(position) clip: vec4f,
    @location(0) normal: vec3f,
    @location(1) axis: vec3f,
    @location(2) uv: vec2f,
    @location(3) cov: f32,
}

@vertex
fn vs_foliage(@builtin(vertex_index) vid: u32) -> FloraOutVert {
    let v = FloraRead[vid % 512u];
    let mate = FloraRead[(vid + 1u) % 512u];
    let n = rs_oct_unpack(v.normal_oct);
    let axis = rs_oct_unpack(v.axis_oct);
    let uv = unpack2x16unorm(v.uv16);
    let organ = v.tag & 31u;
    let cam_eye = vec3f(0.0, 1.2, 3.0);
    let cam_fwd = normalize(vec3f(0.0, -0.2, -1.0));
    let clamped = cf_clamp_stem_width(v.p, n, axis, mate.p, organ, cam_eye, cam_fwd, 0.42, 0.05, 720.0);
    let exp_w = cf_clamp_stem_width_explicit(v.p, n, axis, 0.004, cam_eye, cam_fwd, 0.42, 0.05, 720.0, 0.75);
    let expanded = cf_stem_expand(v.p, n, axis, 0.004, 0.003, 0.75);
    let p_ws = mix(clamped.xyz, 0.5 * (exp_w.xyz + expanded.xyz), 0.25);
    let clip = vec4f(p_ws.xy * 0.4, saturate(0.5 - p_ws.z * 0.1), 1.0);
    return FloraOutVert(clip, n, axis, uv, clamped.w);
}

@fragment
fn fs_foliage(in: FloraOutVert) -> @location(0) vec4f {
    let m_fern = cf_fern_tooth_alpha(in.uv, 1.0, CF_FERN_TEETH, 4.0, 0.02);
    let m_cedar = cf_cedar_scale_mask(in.uv, 17u, 0.02);
    let m_redwood = cf_redwood_needle_mask(in.uv, 0.02);
    let midrib = cf_salal_midrib_grad(2.0 * in.uv.x - 1.0);
    let organ = CfOrganSample(
        vec3f(0.16, 0.32, 0.09), vec3f(0.22, 0.34, 0.07),
        0.42, vec2f(midrib * 0.2, 0.05), 0.25, 0.18,
    );
    let across = rs_side(in.axis, vec3f(0.0, 1.0, 0.0));
    let n_s = cf_organ_normal(organ, normalize(in.normal), across, normalize(in.axis));
    let v = normalize(vec3f(0.0, 0.2, 1.0));
    let sun = normalize(vec3f(0.3, 0.85, 0.42));
    let lit = cf_shade_thin_leaf(organ, n_s, v, sun, vec3f(2.6, 2.4, 2.0), vec3f(0.2, 0.28, 0.18), vec3f(0.14, 0.22, 0.12));
    let lifted = cf_stem_coverage_lift(lit, in.cov, vec3f(0.15, 0.20, 0.14));
    let mask = saturate(0.34 * (m_fern + m_cedar + m_redwood));
    return vec4f(lifted * max(0.1, mask), 1.0);
}
