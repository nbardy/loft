// SPDX-License-Identifier: Apache-2.0
//@import "../../stdlib/materials/continuum_nature_pages.wgsl"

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
fn fs_nature(in: QuadOut) -> @location(0) vec4f {
    let cam_eye = vec3f(0.0, 1.4, 3.2);
    let cam_fwd = normalize(vec3f(0.0, -0.25, -1.0));
    let cam_right = normalize(cross(cam_fwd, vec3f(0.0, 1.0, 0.0)));
    let cam_up = cross(cam_right, cam_fwd);
    let p_m = vec3f(in.uv.x * 2.0 - 1.0, in.uv.y * 1.5, 0.0);
    let n_geo = normalize(vec3f(0.15, 0.92, 0.36));

    let wfp = aniso_world_fp(cam_eye, cam_fwd, cam_right, cam_up, 0.42, 0.05, vec2f(1280.0, 720.0), p_m, n_geo);
    let mf = cn_world_fp_to_mf(wfp);
    let tap_t = aniso_from_tangents(
        cam_eye, cam_fwd, cam_right, cam_up, 0.42, 0.05, vec2f(1280.0, 720.0),
        p_m, vec3f(1.0, 0.0, 0.0), vec3f(0.0, 1.0, 0.0),
        vec2f(1.0), f32(cn_side()), 2.0, f32(cn_max_mip()),
    );
    let tap_e = aniso_ellipse_2tap(vec2f(1.4, 0.2), vec2f(0.1, 0.6), f32(cn_side()), 2.0, f32(cn_max_mip()));

    let hit = CnHit(p_m, n_geo, mf, 17u, 0.35, 0.65, 0.55);
    let collar = bark_furrows_periodic(in.uv, cn_slot_span_m(CN_SLOT_BARK), mf.width_m, 7u, 0.015);
    let stem = CnStem(
        vec3f(in.uv.x, in.uv.y, 0.28),
        mat2x3f(vec3f(1.0, 0.0, 0.0), vec3f(0.0, 1.0, 0.0)),
        1.76, 16u, collar, false,
    );

    let bark_t = cn_bark(hit, stem);
    let gran_t = cn_granite(hit, false, 1.1);
    let karst_t = cn_karst(hit, vec4f(0.012, 0.6, 0.35, 0.4), vec2f(0.8, 0.6));
    let moss_t = cn_moss(hit, 0.45);
    let direct_t = cn_read(CN_SLOT_KARST, in.uv, vec2f(0.002, 0.0), vec2f(0.0, 0.002));
    let aniso_t = cn_read_taps(CN_SLOT_KARST, in.uv, tap_t);

    let base_t = continuum_mix(
        continuum_mix(bark_t, gran_t, 0.5),
        continuum_mix(karst_t, continuum_mix(direct_t, aniso_t, 0.5), 0.5),
        0.5,
    );
    let surf = cn_finish(hit, base_t, moss_t, 0.35, 0.12, n_geo);
    let hp_m = HpSample(surf.albedo, surf.ao, vec2f(0.0), surf.rough, surf.height_m);
    let v = normalize(cam_eye - p_m);
    let l = normalize(vec3f(0.3, 0.8, 0.5));
    let lit = hp_lit_sheen(
        hp_m, surf.normal, n_geo, v, l,
        vec3f(2.4, 2.2, 1.9), vec3f(0.18, 0.22, 0.20), vec3f(0.55, 0.72, 0.90),
        0.75, vec3f(0.1, 0.2, 0.0), vec3f(0.45, 0.52, 0.38), clamp(0.35 + 0.01 * tap_e.lod, 0.1, 1.0),
    );
    return vec4f(lit, 1.0);
}
