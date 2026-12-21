// SPDX-License-Identifier: Apache-2.0
// Unified Composable DI Cinema Pipeline:
//   exposure -> optional Stage A grade_aov -> Vision3 halation -> DRT (OpenDRT/AgX/ACES)
//   -> optional 33^3 LUT3D stock -> optional cinema print look -> vignette -> silver grain -> TPDF dither.
// Keep comments free of double-brace template markers.
{{GRADE_AOV}}
{{OPTICS}}
{{CINEMA_LOOKS}}

// loft-struct: PostPipelineRow
struct PostPipelineRow {
    grade_a: vec4f,
    grade_b: vec4f,
    optics_a: vec4f,
    optics_b: vec4f,
    finish: vec4f,
    look: vec4f,
}

@group(1) @binding(0) var<storage, read> PostPipelineBuf: array<PostPipelineRow>;
@group(1) @binding(1) var<storage, read> Lut3dGrade: array<u32>;
@group(3) @binding(0) var hdr_tex: texture_2d<f32>;
@group(3) @binding(1) var vis_tex: texture_2d<u32>;

struct PostVert {
    @builtin(position) clip: vec4<f32>,
    @location(0) uv: vec2<f32>,
}

@vertex
fn vs_post(@builtin(vertex_index) vid: u32) -> PostVert {
    var pos = array<vec2<f32>, 3>(
        vec2<f32>(-1.0, -1.0),
        vec2<f32>(3.0, -1.0),
        vec2<f32>(-1.0, 3.0),
    );
    let p = pos[vid];
    return PostVert(vec4<f32>(p, 0.0, 1.0), vec2<f32>(p.x * 0.5 + 0.5, 0.5 - p.y * 0.5));
}

fn post_preset_row(idx: i32) -> PostPipelineRow {
    switch idx {
        case 1: {
            return PostPipelineRow(
                vec4f(0.0, 1.0, 1.0, 1.0),
                vec4f(0.0, 0.0, 0.34, 0.0),
                vec4f(0.0, 0.0, 1.0, 16.0),
                vec4f(1.0, 1.28, 100.0, 0.0),
                vec4f(0.015, 1.4, 0.18, 0.08),
                vec4f(0.0, 0.0, 1.0, 0.0),
            );
        }
        case 2: {
            return PostPipelineRow(
                vec4f(1.18, 0.94, 1.18, 1.0),
                vec4f(0.45, 0.20, 0.34, 0.80),
                vec4f(0.0, 0.22, 0.90, 16.0),
                vec4f(0.0, 1.15, 100.0, 0.0),
                vec4f(0.022, 1.4, 0.18, 0.08),
                vec4f(6.0, 0.65, 1.0, 0.12),
            );
        }
        case 3: {
            return PostPipelineRow(
                vec4f(0.0, 1.0, 1.0, 1.0),
                vec4f(0.0, 0.0, 0.34, 0.0),
                vec4f(0.0, 0.14, 0.95, 16.0),
                vec4f(1.0, 1.22, 100.0, 0.85),
                vec4f(0.028, 1.5, 0.20, 0.14),
                vec4f(0.0, 0.0, 1.0, 0.0),
            );
        }
        case 4: {
            return PostPipelineRow(
                vec4f(0.0, 1.0, 1.0, 1.0),
                vec4f(0.0, 0.0, 0.34, 0.0),
                vec4f(0.0, 0.10, 1.10, 16.0),
                vec4f(0.0, 1.10, 100.0, 0.0),
                vec4f(0.012, 1.2, 0.14, 0.04),
                vec4f(4.0, 0.55, 1.0, 0.08),
            );
        }
        case 5: {
            return PostPipelineRow(
                vec4f(0.0, 1.0, 1.0, 1.0),
                vec4f(0.0, 0.0, 0.34, 0.0),
                vec4f(0.0, 0.18, 0.90, 16.0),
                vec4f(0.0, 1.15, 100.0, 0.80),
                vec4f(0.018, 1.4, 0.18, 0.12),
                vec4f(0.0, 0.0, 1.0, 0.0),
            );
        }
        default: {
            return PostPipelineRow(
                vec4f(0.0, 1.0, 1.0, 1.0),
                vec4f(0.0, 0.0, 0.34, 0.0),
                vec4f(0.0, 0.0, 1.0, 16.0),
                vec4f(0.0, 1.12, 100.0, 0.0),
                vec4f(0.0, 1.4, 0.18, 0.0),
                vec4f(0.0, 0.0, 1.0, 0.0),
            );
        }
    }
}

fn post_aces_narkowicz(x: vec3f) -> vec3f {
    let v = max(x, vec3f(0.0));
    return clamp((v * (2.51 * v + 0.03)) / max(v * (2.43 * v + 0.59) + 0.14, vec3f(1e-5)), vec3f(0.0), vec3f(1.0));
}

fn post_lut3d_cell(p: vec3u) -> vec3f {
    let bits = Lut3dGrade[dot(p, vec3u(1u, 33u, 1089u))];
    return vec3f(vec3u(bits, bits >> 10u, bits >> 20u) & vec3u(1023u)) / 1023.0;
}

fn post_lut3d_develop(c: vec3f) -> vec3f {
    let p = saturate(c) * 32.0;
    let i = min(vec3u(p), vec3u(31u));
    let d = p - vec3f(i);
    let a = mix(post_lut3d_cell(i), post_lut3d_cell(i + vec3u(1u, 0u, 0u)), d.x);
    let b = mix(post_lut3d_cell(i + vec3u(0u, 1u, 0u)), post_lut3d_cell(i + vec3u(1u, 1u, 0u)), d.x);
    let e = mix(post_lut3d_cell(i + vec3u(0u, 0u, 1u)), post_lut3d_cell(i + vec3u(1u, 0u, 1u)), d.x);
    let f = mix(post_lut3d_cell(i + vec3u(0u, 1u, 1u)), post_lut3d_cell(i + vec3u(1u, 1u, 1u)), d.x);
    return mix(mix(a, b, d.y), mix(e, f, d.y), d.z);
}

fn post_sample_hdr(px: vec2i, dims: vec2i) -> vec3f {
    return textureLoad(hdr_tex, clamp(px, vec2i(0), max(dims - vec2i(1), vec2i(0))), 0).rgb;
}

@fragment
fn fs_post(in: PostVert) -> @location(0) vec4<f32> {
    let dims_u = textureDimensions(hdr_tex);
    let dims = vec2i(i32(dims_u.x), i32(dims_u.y));
    let px = clamp(vec2i(in.clip.xy), vec2i(0), max(dims - vec2i(1), vec2i(0)));
    let vis = textureLoad(vis_tex, px, 0).x;

    if {{AOV_MODE}}u == 1u {
        if vis == 0xffffffffu {
            return vec4f(0.0, 0.0, 0.0, 1.0);
        }
        return vec4f(saturate(post_sample_hdr(px, dims)), 1.0);
    }

    var cfg = post_preset_row(i32(round(f32({{PRESET}}))));
    if arrayLength(&PostPipelineBuf) > 0u {
        let row = PostPipelineBuf[0];
        if row.optics_b.z > 0.0 || row.optics_b.y > 0.0 || row.grade_a.x > 0.0 || row.look.x > 0.0 {
            cfg = row;
        }
    }

    var hdr = max(post_sample_hdr(px, dims), vec3f(0.0));
    if vis == 0xffffffffu {
        let ndc = vec2f(in.uv.x * 2.0 - 1.0, 1.0 - in.uv.y * 2.0);
        let world_h = frame.inv_view_proj * vec4f(ndc, 1.0, 1.0);
        let rd = normalize(world_h.xyz / max(abs(world_h.w), 1e-5) - frame.eye.xyz);
        let sun = normalize(frame.sun.xyz);
        hdr = max({{SKY}}(rd, sun), vec3f(0.0));
    }

    let exp_gain = exp2(cfg.optics_a.x);
    hdr *= exp_gain;

    if cfg.grade_a.x > 0.0 {
        let geo = vec4f(0.0, 0.0, 1.0, select(1.0, 50.0, vis == 0xffffffffu));
        hdr = grade_aov_ship_stage_a(
            hdr, vec3f(0.0), vec3f(0.0), vec3f(0.18), vec3f(0.04),
            geo, cfg.grade_a, cfg.grade_b
        );
    }

    var halo_acc = vec3f(0.0);
    let hal_gain = max(cfg.optics_a.y, 0.0);
    if hal_gain > 1e-4 {
        let hal_thr = max(cfg.optics_a.z, 0.05);
        let hal_cap = select(16.0, cfg.optics_a.w, cfg.optics_a.w > 0.0);
        var w_acc = 0.0;
        for (var ring = 0; ring < 2; ring++) {
            let rad = select(3.5, 11.5, ring == 1);
            let rw = select(1.0, 0.55, ring == 1);
            for (var k = 0; k < 8; k++) {
                let ang = (f32(k) + f32(ring) * 0.5) * 0.78539816;
                let off = vec2i(i32(round(cos(ang) * rad)), i32(round(sin(ang) * rad)));
                let s_hdr = max(post_sample_hdr(px + off, dims), vec3f(0.0)) * exp_gain;
                halo_acc += optics_halation_energy(s_hdr, hal_thr, hal_cap) * rw;
                w_acc += rw;
            }
        }
        halo_acc /= max(w_acc, 1.0);
        hdr += optics_halation_tint(halo_acc, hal_gain, 0.24, 0.03);
    }

    let drt_mode = i32(cfg.optics_b.x + 0.5);
    var disp_lin = vec3f(0.0);
    if drt_mode == 1 {
        let punch = select(1.25, cfg.optics_b.y, cfg.optics_b.y > 0.0);
        disp_lin = optics_agx_punchy(hdr, punch);
    } else if drt_mode == 2 {
        disp_lin = post_aces_narkowicz(hdr);
    } else {
        let contrast = select(1.12, cfg.optics_b.y, cfg.optics_b.y > 0.0);
        let peak_nits = select(100.0, cfg.optics_b.z, cfg.optics_b.z > 0.0);
        disp_lin = optics_opendrt(hdr, peak_nits, contrast);
    }

    var disp_srgb = optics_srgb_encode(disp_lin);
    let lut_mix = saturate(cfg.optics_b.w);
    if lut_mix > 1e-4 && arrayLength(&Lut3dGrade) >= 35937u {
        disp_srgb = mix(disp_srgb, post_lut3d_develop(disp_srgb), lut_mix);
    }

    let seed = u32(max(frame.eye.w * 24.0, 0.0)) + 17u;
    let dims_f = max(vec2f(dims), vec2f(1.0));
    if cfg.look.x > 0.5 && cfg.look.y > 1e-4 {
        let ctrl_a = vec4f(cfg.look.x, cfg.look.y, 0.0, 0.0);
        let ctrl_b = vec4f(0.0, cfg.look.w, 0.0, 0.0);
        disp_srgb = cinema_apply_print_look(disp_srgb, halo_acc, in.clip.xy, dims_f, seed, ctrl_a, ctrl_b);
    }

    var out_lin = optics_srgb_decode(disp_srgb);
    let vig = max(cfg.finish.w, 0.0);
    if vig > 1e-4 {
        let ndc = in.uv * 2.0 - 1.0;
        let edge = smoothstep(0.15, 1.65, dot(ndc, ndc));
        out_lin *= 1.0 - saturate(vig) * edge;
    }

    let grain_amp = max(cfg.finish.x, 0.0);
    if grain_amp > 1e-4 {
        let luma_d = saturate(optics_luma(out_lin));
        let pitch = select(1.4, cfg.finish.y, cfg.finish.y > 0.0);
        let chroma = clamp(cfg.finish.z, 0.0, 1.0);
        out_lin = max(out_lin + optics_silver_grain(in.clip.xy, dims_f, seed, luma_d, grain_amp, pitch, chroma), vec3f(0.0));
    }

    var out_srgb = saturate(optics_srgb_encode(out_lin));
    if cfg.look.z > 0.5 {
        out_srgb = saturate(out_srgb + vec3f(optics_tpdf_dither(in.clip.xy, seed)));
    }
    return vec4f(optics_srgb_decode(out_srgb), 1.0);
}
