// Real-time display chain for native hosts (extras/loft-postfx `AgxBloomPostFx`), upstreamed from
// loft_race_app's preview_blit.rs. Input: an Rgba16Float target holding Loft's ACES-encoded present.
// 1. Exact analytical inverse of Loft's `aces_fit` (`Rgba16Float` -> true linear HDR `[0..10]`).
// 2. Karis-weighted soft-knee thresholded bloom (highlights, ruby taillights, hot brake discs).
// 3. Dual-scale half/quarter-res 9-tap tent optical halation blur.
// 4. Blender 4.0 / Troy Sobotka AgX Filmic Tone Mapping + refined Punchy look + optical vignette.
// 5. Edge-only FXAA 3.11 (`SUBPIX_QUALITY = 0.0`) on perceptual sRGB so diagonal non-TAA glass/mirror
//    stair-steps smooth cleanly without smearing interior textures, grilles, or brake rotors.
// 6. AMD FidelityFX RCAS (5-tap cross kernel in perceptual sRGB space with exact anti-ringing lobe
//    clamping and isolated-spike attenuation) to restore TAA crispness with zero black/white halos.
struct PostFxUniforms {
    pre_exposure: f32,
    post_exposure: f32,
    bloom_intensity: f32,
    bloom_threshold: f32,
    bloom_knee: f32,
    vignette_strength: f32,
    agx_punch: f32,
    encode_srgb: f32,
    rcas_sharpness: f32,
    scene_linear: f32,
    _pad1: f32,
    _pad2: f32,
};

@group(0) @binding(0) var<uniform> u: PostFxUniforms;
@group(0) @binding(1) var tex_primary: texture_2d<f32>;
@group(0) @binding(2) var tex_secondary: texture_2d<f32>;
@group(0) @binding(3) var tex_tertiary: texture_2d<f32>;
@group(0) @binding(4) var linear_sampler: sampler;

struct VsOut {
    @builtin(position) pos: vec4<f32>,
    @location(0) uv: vec2<f32>,
};

@vertex
fn vs_full(@builtin(vertex_index) vid: u32) -> VsOut {
    var pts = array<vec2<f32>, 3>(
        vec2<f32>(-1.0, -1.0),
        vec2<f32>( 3.0, -1.0),
        vec2<f32>(-1.0,  3.0),
    );
    let p = pts[vid];
    var out: VsOut;
    out.pos = vec4<f32>(p, 0.0, 1.0);
    out.uv = vec2<f32>(p.x * 0.5 + 0.5, 0.5 - p.y * 0.5);
    return out;
}

// Exact analytical inverse of Narkowicz aces_fit(x) = (x*(2.51*x+0.03))/(x*(2.43*x+0.59)+0.14).
fn inv_aces_fit_ch(y_in: f32) -> f32 {
    let y = clamp(y_in, 0.0, 0.996);
    let a = max(2.51 - 2.43 * y, 1e-4);
    let b = 0.59 * y - 0.03;
    let c = 0.14 * y;
    return max((b + sqrt(max(b * b + 4.0 * a * c, 0.0))) / (2.0 * a), 0.0);
}

fn recover_hdr(encoded: vec3<f32>, uv: vec2<f32>) -> vec3<f32> {
    if u.scene_linear != 0.0 { return encoded; }
    let raw = vec3<f32>(
        inv_aces_fit_ch(encoded.r),
        inv_aces_fit_ch(encoded.g),
        inv_aces_fit_ch(encoded.b),
    );
    // Undo Loft fs_tonemap's built-in 0.15 vignette and pre-tonemap exposure cleanly.
    let radius = length((uv - 0.5) * 2.0);
    let loft_vig = max(1.0 - 0.15 * smoothstep(0.45, 1.41, radius), 0.25);
    return raw / max(u.pre_exposure * loft_vig, 1e-3);
}

fn extract_automotive_bloom(hdr: vec3<f32>) -> vec3<f32> {
    let luma = dot(hdr, vec3<f32>(0.2126, 0.7152, 0.0722));
    let peak = max(hdr.r, max(hdr.g, hdr.b));
    // Pure ruby taillights & glowing rotors have low Rec.709 luma (0.2126*R); boost chromatic
    // sensitivity for deep-red/amber emitters so LEDs get a refined halo without blooming sky.
    let red_purity = clamp((hdr.r - max(hdr.g, hdr.b) * 2.2) / max(hdr.r, 1e-4), 0.0, 1.0);
    let energy = max(luma, peak * (0.46 + 0.80 * red_purity));
    let knee = max(u.bloom_knee, 1e-4);
    let soft = clamp(energy - u.bloom_threshold + knee, 0.0, 2.0 * knee);
    // C1-continuous quadratic knee (Jimenez SIGGRAPH 2014): max(hard, soft^2/(4*knee)) avoids
    // the slope discontinuity of adding both terms at energy == threshold.
    let excess = max(energy - u.bloom_threshold, (soft * soft) / (4.0 * knee));
    let contrib = excess / max(energy, 1e-4);
    // Continuous sky guard (no abrupt 0.35 -> 1.0 step) keeps cool blue sky crisp and un-veiled.
    let blue_dom = smoothstep(0.75, 1.05, hdr.b / max(hdr.r, 1e-4));
    let low_energy = 1.0 - smoothstep(1.9, 2.6, energy);
    let sky_guard = mix(1.0, 0.35, blue_dom * low_energy);
    return min(hdr * contrib * sky_guard, vec3<f32>(4.5));
}

// Exact-texel 4x4 separable [1, 3, 3, 1]/8 tent prefilter (sum = 64).
// NEVER bilinearly filter ACES-encoded values before inv_aces_fit (nonlinear F^-1(0.5*F(x)) << 0.5*x
// causes a 2x energy-doubling wobble on thin 1-2 px red LED strips during slow camera pans).
// Per-texel HDR recovery + normalized linear [1,3,3,1]x[1,3,3,1] tent guarantees exact 1.000x
// shift-invariant energy conservation across 1-pixel source translations.
@fragment
fn fs_bloom_prefilter(in: VsOut) -> @location(0) vec4<f32> {
    let src_dims = vec2<i32>(textureDimensions(tex_primary));
    let max_p = max(src_dims - vec2<i32>(1), vec2<i32>(0));
    let inv_src = 1.0 / max(vec2<f32>(src_dims), vec2<f32>(1.0));
    let dst_p = vec2<i32>(floor(in.pos.xy));
    let base = dst_p * 2;
    let w1 = array<f32, 4>(1.0, 3.0, 3.0, 1.0);
    var sum = vec3<f32>(0.0);
    for (var dy: i32 = 0; dy < 4; dy++) {
        let wy = w1[dy];
        let py = clamp(base.y + dy - 1, 0, max_p.y);
        for (var dx: i32 = 0; dx < 4; dx++) {
            let px = clamp(base.x + dx - 1, 0, max_p.x);
            let p = vec2<i32>(px, py);
            let suv = (vec2<f32>(p) + 0.5) * inv_src;
            let s = textureLoad(tex_primary, p, 0).rgb;
            let b = extract_automotive_bloom(recover_hdr(s, suv));
            sum += b * (w1[dx] * wy);
        }
    }
    return vec4<f32>(sum * (1.0 / 64.0), 1.0);
}

// Jimenez SIGGRAPH 2014 13-tap overlapping-box downsample (half -> quarter) eliminating firefly
// pulsing and sub-pixel phase aliasing across consecutive bloom pyramid levels.
@fragment
fn fs_bloom_down(in: VsOut) -> @location(0) vec4<f32> {
    let dims = vec2<f32>(textureDimensions(tex_primary));
    let t = 1.0 / max(dims, vec2<f32>(1.0));
    let a = textureSample(tex_primary, linear_sampler, in.uv + vec2<f32>(-2.0 * t.x,  2.0 * t.y)).rgb;
    let b = textureSample(tex_primary, linear_sampler, in.uv + vec2<f32>( 0.0,        2.0 * t.y)).rgb;
    let c = textureSample(tex_primary, linear_sampler, in.uv + vec2<f32>( 2.0 * t.x,  2.0 * t.y)).rgb;
    let d = textureSample(tex_primary, linear_sampler, in.uv + vec2<f32>(-2.0 * t.x,  0.0)).rgb;
    let e = textureSample(tex_primary, linear_sampler, in.uv).rgb;
    let f = textureSample(tex_primary, linear_sampler, in.uv + vec2<f32>( 2.0 * t.x,  0.0)).rgb;
    let g = textureSample(tex_primary, linear_sampler, in.uv + vec2<f32>(-2.0 * t.x, -2.0 * t.y)).rgb;
    let h = textureSample(tex_primary, linear_sampler, in.uv + vec2<f32>( 0.0,       -2.0 * t.y)).rgb;
    let i = textureSample(tex_primary, linear_sampler, in.uv + vec2<f32>( 2.0 * t.x, -2.0 * t.y)).rgb;
    let j = textureSample(tex_primary, linear_sampler, in.uv + vec2<f32>(-t.x,  t.y)).rgb;
    let k = textureSample(tex_primary, linear_sampler, in.uv + vec2<f32>( t.x,  t.y)).rgb;
    let l = textureSample(tex_primary, linear_sampler, in.uv + vec2<f32>(-t.x, -t.y)).rgb;
    let m = textureSample(tex_primary, linear_sampler, in.uv + vec2<f32>( t.x, -t.y)).rgb;

    var out_c = e * 0.125;
    out_c += (a + c + g + i) * 0.03125;
    out_c += (b + d + f + h) * 0.0625;
    out_c += (j + k + l + m) * 0.125;
    return vec4<f32>(out_c, 1.0);
}

@fragment
fn fs_bloom_blur(in: VsOut) -> @location(0) vec4<f32> {
    let dims = vec2<f32>(textureDimensions(tex_primary));
    let d = 1.15 / max(dims, vec2<f32>(1.0));
    let c0 = textureSample(tex_primary, linear_sampler, in.uv).rgb * 4.0;
    let c1 = textureSample(tex_primary, linear_sampler, in.uv + vec2<f32>( d.x,  0.0)).rgb * 2.0;
    let c2 = textureSample(tex_primary, linear_sampler, in.uv + vec2<f32>(-d.x,  0.0)).rgb * 2.0;
    let c3 = textureSample(tex_primary, linear_sampler, in.uv + vec2<f32>( 0.0,  d.y)).rgb * 2.0;
    let c4 = textureSample(tex_primary, linear_sampler, in.uv + vec2<f32>( 0.0, -d.y)).rgb * 2.0;
    let c5 = textureSample(tex_primary, linear_sampler, in.uv + vec2<f32>( d.x,  d.y)).rgb;
    let c6 = textureSample(tex_primary, linear_sampler, in.uv + vec2<f32>(-d.x,  d.y)).rgb;
    let c7 = textureSample(tex_primary, linear_sampler, in.uv + vec2<f32>( d.x, -d.y)).rgb;
    let c8 = textureSample(tex_primary, linear_sampler, in.uv + vec2<f32>(-d.x, -d.y)).rgb;
    return vec4<f32>((c0 + c1 + c2 + c3 + c4 + c5 + c6 + c7 + c8) / 16.0, 1.0);
}

// Blender 4.0 / Troy Sobotka AgX Inset Matrix (column-major).
const AGX_INSET = mat3x3<f32>(
    vec3<f32>(0.842479062253094, 0.0423282422610123, 0.0423756549057051),
    vec3<f32>(0.0784335999999992, 0.878468636469772, 0.0784336),
    vec3<f32>(0.0792237451477643, 0.0791661274605434, 0.879142973793104),
);

// Exact inverse AgX Outset Matrix (column-major).
const AGX_OUTSET = mat3x3<f32>(
    vec3<f32>(1.19687900512017, -0.0528968517574562, -0.0529716355144438),
    vec3<f32>(-0.0980208811401368, 1.15190312990417, -0.0980434501171241),
    vec3<f32>(-0.0990297440797205, -0.0989611768448433, 1.15107367264116),
);

fn agx_default_contrast_approx(x: vec3<f32>) -> vec3<f32> {
    let x2 = x * x;
    let x4 = x2 * x2;
    return 15.5 * x4 * x2
        - 40.14 * x4 * x
        + 31.96 * x4
        - 6.868 * x2 * x
        + 0.4298 * x2
        + 0.1191 * x
        - 0.00232;
}

fn agx_punchy(hdr_in: vec3<f32>, punch: f32) -> vec3<f32> {
    var val = max(hdr_in, vec3<f32>(1e-10));
    val = AGX_INSET * val;
    val = max(val, vec3<f32>(1e-10));
    val = clamp((log2(val) - (-12.47393)) / (4.026069 - (-12.47393)), vec3<f32>(0.0), vec3<f32>(1.0));
    val = agx_default_contrast_approx(val);
    val = AGX_OUTSET * val;
    val = clamp(val, vec3<f32>(0.0), vec3<f32>(1.0));

    // Motorsport Punchy Look (sRGB-like perceptual space): crisp midtone/highlight contrast
    // + vivid clearcoat/ruby chroma while keeping shadow toe open and readable.
    val = pow(val, vec3<f32>(punch));
    let luma = dot(val, vec3<f32>(0.2126, 0.7152, 0.0722));
    val = vec3<f32>(luma) + 1.22 * (val - vec3<f32>(luma));
    return clamp(val, vec3<f32>(0.0), vec3<f32>(1.0));
}

fn srgb_to_linear(s: vec3<f32>) -> vec3<f32> {
    return select(s / 12.92, pow((s + 0.055) / 1.055, vec3<f32>(2.4)), s > vec3<f32>(0.04045));
}

@fragment
fn fs_agx_composite(in: VsOut) -> @location(0) vec4<f32> {
    let encoded = textureSample(tex_primary, linear_sampler, in.uv).rgb;
    var hdr = recover_hdr(encoded, in.uv);

    // Dual-scale automotive bloom: tent-smoothed half-res tight core + wide Jimenez quarter-res halation
    // (never composite raw unblurred half-res prefilter texels directly onto full-res LED edges).
    let b_dim = vec2<f32>(textureDimensions(tex_secondary));
    let b_d = 0.65 / max(b_dim, vec2<f32>(1.0));
    let bloom_tight = 0.25 * (
        textureSample(tex_secondary, linear_sampler, in.uv + vec2<f32>(-b_d.x, -b_d.y)).rgb +
        textureSample(tex_secondary, linear_sampler, in.uv + vec2<f32>( b_d.x, -b_d.y)).rgb +
        textureSample(tex_secondary, linear_sampler, in.uv + vec2<f32>(-b_d.x,  b_d.y)).rgb +
        textureSample(tex_secondary, linear_sampler, in.uv + vec2<f32>( b_d.x,  b_d.y)).rgb
    );
    let bloom_wide = textureSample(tex_tertiary, linear_sampler, in.uv).rgb;
    let bloom = bloom_tight * 0.35 + bloom_wide * 0.65;
    hdr += bloom * u.bloom_intensity;

    // Subtle photographic golden-hour balance (warm sun highlights, cool skylight shadows).
    let lum = dot(hdr, vec3<f32>(0.2126, 0.7152, 0.0722));
    let hi_w = smoothstep(0.30, 1.65, lum);
    let sh_w = 1.0 - smoothstep(0.02, 0.25, lum);
    hdr *= mix(vec3<f32>(1.0), vec3<f32>(1.045, 1.008, 0.955), hi_w);
    hdr *= mix(vec3<f32>(1.0), vec3<f32>(0.970, 0.990, 1.040), sh_w);

    // Clean photographic optical vignette.
    let radius = length((in.uv - 0.5) * 2.0);
    let vig = 1.0 - u.vignette_strength * smoothstep(0.55, 1.48, radius);
    hdr *= u.post_exposure * vig;

    let display_srgb = agx_punchy(hdr, u.agx_punch);
    let luma_srgb = dot(display_srgb, vec3<f32>(0.299, 0.587, 0.114));
    return vec4<f32>(display_srgb, luma_srgb);
}

const EDGE_THRESHOLD = 0.0625;
const EDGE_THRESHOLD_MIN = 0.0312;
// Edge-span AA ONLY: Loft's TAA already resolves subpixel aliasing, so non-zero subpixel FXAA
// double-blurs interior micro-detail (brake rotors, front grilles, panel seams, tree foliage).
const SUBPIX_QUALITY = 0.0;
const SEARCH_STEPS = array<f32, 6>(1.0, 1.5, 2.0, 2.0, 4.0, 8.0);

fn fxaa_luma(uv: vec2<f32>) -> f32 {
    return textureSampleLevel(tex_primary, linear_sampler, uv, 0.0).a;
}

@fragment
fn fs_fxaa(in: VsOut) -> @location(0) vec4<f32> {
    let uv = in.uv;
    let dims = vec2<i32>(textureDimensions(tex_primary));
    let max_p = max(dims - vec2<i32>(1), vec2<i32>(0));
    let p = clamp(vec2<i32>(floor(uv * vec2<f32>(dims))), vec2<i32>(0), max_p);
    let inv_size = 1.0 / max(vec2<f32>(dims), vec2<f32>(1.0));
    let dx = vec2<f32>(inv_size.x, 0.0);
    let dy = vec2<f32>(0.0, inv_size.y);

    let center = textureLoad(tex_primary, p, 0);
    let m = center.a;
    let n = textureLoad(tex_primary, clamp(p + vec2<i32>( 0, -1), vec2<i32>(0), max_p), 0).a;
    let s = textureLoad(tex_primary, clamp(p + vec2<i32>( 0,  1), vec2<i32>(0), max_p), 0).a;
    let w = textureLoad(tex_primary, clamp(p + vec2<i32>(-1,  0), vec2<i32>(0), max_p), 0).a;
    let e = textureLoad(tex_primary, clamp(p + vec2<i32>( 1,  0), vec2<i32>(0), max_p), 0).a;
    let luma_min = min(m, min(min(n, s), min(w, e)));
    let luma_max = max(m, max(max(n, s), max(w, e)));
    let contrast = luma_max - luma_min;
    if contrast < max(EDGE_THRESHOLD_MIN, EDGE_THRESHOLD * luma_max) {
        return vec4<f32>(center.rgb, 1.0);
    }

    let nw = textureLoad(tex_primary, clamp(p + vec2<i32>(-1, -1), vec2<i32>(0), max_p), 0).a;
    let ne = textureLoad(tex_primary, clamp(p + vec2<i32>( 1, -1), vec2<i32>(0), max_p), 0).a;
    let sw = textureLoad(tex_primary, clamp(p + vec2<i32>(-1,  1), vec2<i32>(0), max_p), 0).a;
    let se = textureLoad(tex_primary, clamp(p + vec2<i32>( 1,  1), vec2<i32>(0), max_p), 0).a;
    let edge_h = abs(nw + sw - 2.0*w) + 2.0*abs(n + s - 2.0*m) + abs(ne + se - 2.0*e);
    let edge_v = abs(nw + ne - 2.0*n) + 2.0*abs(w + e - 2.0*m) + abs(sw + se - 2.0*s);
    let horizontal = edge_h >= edge_v;
    let neg = select(w, n, horizontal);
    let pos = select(e, s, horizontal);
    let toward_neg = abs(neg - m) >= abs(pos - m);
    let neighbor = select(pos, neg, toward_neg);
    let normal = select(dx, dy, horizontal) * select(1.0, -1.0, toward_neg);
    let tangent = select(dy, dx, horizontal);

    let local_mean = (2.0*(n + s + w + e) + nw + ne + sw + se) / 12.0;
    let subpix = smoothstep(0.0, 1.0, abs(local_mean - m) / contrast);
    let subpix_offset = SUBPIX_QUALITY * subpix * subpix;

    // Search halfway between the two texel rows. Distances are in tangent texels.
    let origin = uv + 0.5 * normal;
    let edge_luma = 0.5 * (m + neighbor);
    let end_threshold = 0.25 * abs(neighbor - m);
    var dist_neg = 0.0;
    var dist_pos = 0.0;
    var delta_neg = 0.0;
    var delta_pos = 0.0;
    var done_neg = false;
    var done_pos = false;
    for (var i = 0u; i < 6u; i++) {
        if !done_neg {
            dist_neg += SEARCH_STEPS[i];
            delta_neg = fxaa_luma(origin - dist_neg * tangent) - edge_luma;
            done_neg = abs(delta_neg) >= end_threshold;
        }
        if !done_pos {
            dist_pos += SEARCH_STEPS[i];
            delta_pos = fxaa_luma(origin + dist_pos * tangent) - edge_luma;
            done_pos = abs(delta_pos) >= end_threshold;
        }
        if done_neg && done_pos { break; }
    }

    // Shift across the edge only when the nearest endpoint has the opposite polarity.
    let nearer_neg = dist_neg < dist_pos;
    let delta = select(delta_pos, delta_neg, nearer_neg);
    let valid_end = select(done_pos, done_neg, nearer_neg) && ((delta < 0.0) != (m < edge_luma));
    let edge_offset = select(0.0, 0.5 - min(dist_neg, dist_pos) / (dist_neg + dist_pos), valid_end);
    let blend_offset = max(edge_offset, subpix_offset);
    if blend_offset <= 0.0 {
        return vec4<f32>(center.rgb, 1.0);
    }
    let final_uv = uv + blend_offset * normal;
    return vec4<f32>(textureSampleLevel(tex_primary, linear_sampler, final_uv, 0.0).rgb, 1.0);
}

// AMD FidelityFX RCAS (Robust Contrast-Adaptive Sharpening) in perceptual sRGB space.
// 5-tap cross kernel with exact per-channel anti-ringing lobe clamping (FSR_RCAS_LIMIT = 3/16)
// and isolated-spike attenuation (FSR_RCAS_DENOISE) so zero black/white halos form around
// LEDs, mirror edges, or tree silhouettes.
const RCAS_LIMIT = 0.1875; // 0.25 - 1.0 / 16.0

fn rcas_luma2(c: vec3<f32>) -> f32 {
    return 0.5 * c.r + c.g + 0.5 * c.b;
}

fn apply_rcas(
    b: vec3<f32>,
    d: vec3<f32>,
    e: vec3<f32>,
    f: vec3<f32>,
    h: vec3<f32>,
    sharpness: f32,
) -> vec3<f32> {
    let b_l = rcas_luma2(b);
    let d_l = rcas_luma2(d);
    let e_l = rcas_luma2(e);
    let f_l = rcas_luma2(f);
    let h_l = rcas_luma2(h);
    let min_l = min(e_l, min(min(b_l, d_l), min(f_l, h_l)));
    let max_l = max(e_l, max(max(b_l, d_l), max(f_l, h_l)));
    let nz_raw = 0.25 * (b_l + d_l + f_l + h_l) - e_l;
    let nz = 1.0 - 0.5 * clamp(abs(nz_raw) / max(max_l - min_l, 1e-6), 0.0, 1.0);

    let mn4 = min(min(b, d), min(f, h));
    let mx4 = max(max(b, d), max(f, h));

    // Exact per-channel positive lobe ceilings guaranteeing zero undershoot (< 0) or overshoot (> 1):
    //   undershoot guard: lobe <= min(mn4, e) / (4 * mx4)
    //   overshoot  guard: lobe <= (1 - max(mx4, e)) / (4 * (1 - mn4))
    let hit_min = min(mn4, e) / max(4.0 * mx4, vec3<f32>(1e-6));
    let hit_max = (vec3<f32>(1.0) - max(mx4, e)) / max(4.0 * (vec3<f32>(1.0) - mn4), vec3<f32>(1e-6));
    let lobe_rgb = min(hit_min, hit_max);
    let lobe_max = max(min(lobe_rgb.r, min(lobe_rgb.g, lobe_rgb.b)), 0.0);

    let s = clamp(sharpness, 0.0, 1.0);
    let w = -min(lobe_max, RCAS_LIMIT) * s * nz;
    let rcp_l = 1.0 / (4.0 * w + 1.0);
    return clamp((w * (b + d + f + h) + e) * rcp_l, vec3<f32>(0.0), vec3<f32>(1.0));
}

fn postfx_output(srgb_rgb: vec3<f32>) -> vec4<f32> {
    let out_rgb = select(srgb_to_linear(srgb_rgb), srgb_rgb, u.encode_srgb > 0.5);
    return vec4<f32>(out_rgb, 1.0);
}

@fragment
fn fs_rcas(in: VsOut) -> @location(0) vec4<f32> {
    let dims = vec2<i32>(textureDimensions(tex_primary));
    let max_p = max(dims - vec2<i32>(1), vec2<i32>(0));
    let p = clamp(vec2<i32>(floor(in.uv * vec2<f32>(dims))), vec2<i32>(0), max_p);

    let b = textureLoad(tex_primary, clamp(p + vec2<i32>( 0, -1), vec2<i32>(0), max_p), 0).rgb;
    let d = textureLoad(tex_primary, clamp(p + vec2<i32>(-1,  0), vec2<i32>(0), max_p), 0).rgb;
    let e = textureLoad(tex_primary, p, 0).rgb;
    let f = textureLoad(tex_primary, clamp(p + vec2<i32>( 1,  0), vec2<i32>(0), max_p), 0).rgb;
    let h = textureLoad(tex_primary, clamp(p + vec2<i32>( 0,  1), vec2<i32>(0), max_p), 0).rgb;

    let sharpened = apply_rcas(b, d, e, f, h, u.rcas_sharpness);
    return postfx_output(sharpened);
}

// Accumulate raw radiance. Binary16 addition would overflow for bright
// emitters. Scaling RGB and weight by 1/16 preserves the full input range
// for every supported shutter length. Black samples have the same weight.
@fragment
fn fs_integrate(in: VsOut) -> @location(0) vec4f {
    return vec4f(textureLoad(tex_primary, vec2i(in.pos.xy), 0).rgb, 1.0) * 0.0625;
}

// A group is already premultiplied by its weight. Never divide by alpha
// here. A single final sample in a 17-sample exposure is worth 1/17.
@fragment
fn fs_integrate_group(in: VsOut) -> @location(0) vec4f {
    return textureLoad(tex_primary, vec2i(in.pos.xy), 0) * 0.0625;
}

@fragment
fn fs_resolve_exposure(in: VsOut) -> @location(0) vec4f {
    let sum = textureLoad(tex_primary, vec2i(in.pos.xy), 0);
    // At least 1/16 for a single group or 17/256 for multiple groups.
    // Rounding a partial group just above half-float white must stay finite.
    return vec4f(min(sum.rgb / max(0.0625, sum.a), vec3f(65504.0)), 1.0);
}
