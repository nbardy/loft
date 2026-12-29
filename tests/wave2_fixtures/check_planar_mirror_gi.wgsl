// SPDX-License-Identifier: Apache-2.0
//@import "../../stdlib/render/planar_mirror.wgsl"
//@import "../../stdlib/lighting/canopy_grid.wgsl"

@group(3) @binding(0) var VoxOut: texture_storage_2d<rgba16float, write>;
@group(3) @binding(1) var MirrorColor: texture_2d<f32>;
@group(3) @binding(2) var MirrorDepth: texture_depth_2d;
@group(3) @binding(3) var Bounce: texture_2d<f32>;
@group(3) @binding(4) var Opening: texture_2d<f32>;
@group(3) @binding(5) var Linear: sampler;

fn test_cam() -> SrCam {
    let fwd = normalize(vec3f(0.0, -0.18, -1.0));
    let right = normalize(cross(fwd, vec3f(0.0, 1.0, 0.0)));
    let up = cross(right, fwd);
    return SrCam(vec3f(0.0, 1.6, 2.5), fwd, right, up, 0.45, 16.0 / 9.0, 0.05, 80.0);
}

@compute @workgroup_size(8, 8, 1)
fn inject_vox_cs(@builtin(global_invocation_id) id: vec3u) {
    let cell = cg_unaddr(id.xy, CG_DIMS);
    let p = cg_center(cell);
    let canopy = smoothstep(2.0, 5.0, p.y);
    textureStore(VoxOut, id.xy, vec4f(vec3f(0.12, 0.24, 0.08) * canopy, 0.35 * canopy));
}

struct MirrorVert {
    @builtin(position) clip: vec4f,
    @location(0) p_world: vec3f,
}

@vertex
fn mirror_vs(@builtin(vertex_index) vid: u32) -> MirrorVert {
    let pts = array(vec3f(-2.5, 0.5, -5.0), vec3f(2.5, 0.5, -5.0), vec3f(0.0, 3.2, -5.0));
    let p = pts[vid % 3u];
    let pl_h = pm_plane_horiz(0.0);
    let pl_s = pm_plane_slope_z(0.015, 0.0);
    let mv = pm_view(test_cam(), pl_s, vec2f(1.15, 1.15));
    let c0 = pm_clip_guarded(mv, p);
    let c1 = pm_project_oblique(mv.cam, pl_h, p, true);
    let clip = select(c0, c1, vid == 99u);
    return MirrorVert(clip, p);
}

@fragment
fn mirror_fs(in: MirrorVert) -> @location(0) vec4f {
    let mv = pm_view(test_cam(), pm_plane_horiz(0.0), vec2f(1.15, 1.15));
    let ray = pm_ray_guarded(mv, vec2f(0.5, 0.5));
    let dist = length(in.p_world - mv.cam.eye);
    return vec4f(vec3f(0.18, 0.30, 0.16) + 0.05 * abs(ray), dist);
}

struct ScreenVert {
    @builtin(position) clip: vec4f,
    @location(0) uv: vec2f,
}

@vertex
fn screen_vs(@builtin(vertex_index) vid: u32) -> ScreenVert {
    let p = array(vec2f(-1.0, -1.0), vec2f(3.0, -1.0), vec2f(-1.0, 3.0))[vid % 3u];
    return ScreenVert(vec4f(p, 0.0, 1.0), 0.5 * p + 0.5);
}

@fragment
fn resolve_fs(in: ScreenVert) -> @location(0) vec4f {
    let cam = test_cam();
    let pl = pm_plane_horiz(0.0);
    let mv = pm_view(cam, pl, vec2f(1.15, 1.15));
    let p_water = vec3f((in.uv.x - 0.5) * 4.0, 0.0, -4.0 - in.uv.y * 4.0);
    let n_wave = normalize(vec3f(0.03, 1.0, 0.02));
    let v_to_eye = normalize(cam.eye - p_water);
    let refl = reflect(-v_to_eye, n_wave);

    let dr = mat2x3f(vec3f(0.002, 0.0, 0.0), vec3f(0.0, 0.002, 0.0));
    let dp = mat2x3f(vec3f(0.01, 0.0, 0.0), vec3f(0.0, 0.0, 0.01));
    let hit_tr = pm_trace(mv, MirrorColor, MirrorDepth, p_water, refl, dr, dp, 4u);
    let hit_d = pm_trace_depth(mv, MirrorColor, MirrorDepth, p_water, refl, 3u);
    let gated = pm_gather_gated(MirrorColor, mv.cam, pl, in.uv, length(p_water - cam.eye), 5.0);
    let sampled = pm_sample_mirror(MirrorColor, mv.cam, pl, p_water, n_wave, v_to_eye, vec2f(0.02, 0.01));

    let g0 = cg_sample(Bounce, Opening, Linear, p_water + vec3f(0.0, 0.5, 0.0), vec3f(0.0, 1.0, 0.0));
    let g1 = cg_sample_biased(Bounce, Opening, Linear, p_water + vec3f(0.0, 0.5, 0.0), vec3f(0.0, 1.0, 0.0), 0.15);
    let sky_v = cg_sky(g0, n_wave) + cg_sky_soft(g1, n_wave, 0.15);
    let ind = cg_indirect_irradiance(g1, n_wave, vec3f(0.55, 0.72, 0.90));

    let env = ind + vec3f(0.08, 0.12, 0.16) * sky_v;
    let refl_rgb = pm_ssr_fallback(hit_tr, vec4f(hit_d.rgb, hit_d.confidence), hit_d.path, env);
    let mix_refl = mix(refl_rgb, 0.5 * (gated.rgb + sampled.rgb), 0.25);
    let fresnel = sr_fresnel_water(max(0.0, dot(n_wave, v_to_eye)));
    let final_rgb = pm_two_leg_composite(
        vec3f(0.04, 0.08, 0.07), mix_refl, vec3f(0.01, 0.02, 0.025), 0.92,
        fresnel, vec3f(0.005, 0.008, 0.012), 0.96,
    );
    return vec4f(final_rgb, 1.0);
}
