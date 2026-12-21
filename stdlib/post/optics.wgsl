// SPDX-License-Identifier: Apache-2.0
// Pure WGSL include fragment for photochemical film optics & scene-linear DRTs.
// Zero @group/@binding declarations and zero entry points — safe to inject via the optics template slot
// into any display/develop shader while reusing existing Film0..Film8 mip pyramids.
// Both optics_opendrt and optics_agx_punchy return display-referred linear RGB in [0, 1],
// ready for optics_silver_grain, optics_tpdf_dither, and optics_srgb_encode.

// Rec.709 luminance weights (single canonical standard across Loft DI & scopes).
fn optics_luma(c: vec3f) -> f32 {
    return dot(c, vec3f(0.2126, 0.7152, 0.0722));
}

// Exact IEC 61966-2-1 linear -> sRGB piecewise transfer, clamped >= 0.0.
fn optics_srgb_encode(lin: vec3f) -> vec3f {
    let c = max(lin, vec3f(0.0));
    let hi = 1.055 * pow(max(c, vec3f(1e-6)), vec3f(1.0 / 2.4)) - 0.055;
    return select(12.92 * c, hi, c > vec3f(0.0031308));
}

// Exact IEC 61966-2-1 sRGB -> linear piecewise transfer, clamped >= 0.0.
fn optics_srgb_decode(srgb: vec3f) -> vec3f {
    let s = max(srgb, vec3f(0.0));
    let hi = pow(max((s + 0.055) / 1.055, vec3f(1e-6)), vec3f(2.4));
    return select(s / 12.92, hi, s > vec3f(0.04045));
}

// Analytical OpenDRT v1.1 Michaelis-Menten scene-linear DRT:
// f(x) = (x / (x + s))^p anchored at 0.18 scene gray with smooth purity compression
// toward D65 white and zero Narkowicz channel-clip hue skew. Returns display-linear [0, 1].
fn optics_opendrt(lin: vec3f, peak_nits: f32, contrast: f32) -> vec3f {
    let rgb = max(lin, vec3f(0.0));
    let m = max(rgb.r, max(rgb.g, rgb.b));
    if m <= 0.0 {
        return vec3f(0.0);
    }
    let lp = max(peak_nits, 100.0);
    let hdr_ratio = max(lp / 100.0, 1.0);
    let p = clamp(contrast, 0.5, 2.5);
    let grey_disp = clamp(0.18 * pow(max(hdr_ratio, 1e-6), 0.13) / hdr_ratio, 0.005, 0.5);
    let s_scale = 0.18 * (pow(max(grey_disp, 1e-6), -1.0 / p) - 1.0);
    // Soft toe flare (OpenDRT v1.1 hyperbolic pre-toe) keeps shadows dense without crush.
    let ts_in = (m * m) / max(m + 0.003, 1e-6);
    let ts = pow(max(ts_in / max(ts_in + s_scale, 1e-6), 1e-6), p);
    // Ratio-preserving chromaticity compressed smoothly toward D65 white near peak.
    let chroma_rgb = rgb / m;
    let pt_str = clamp(0.32 + 0.58 * ts * ts, 0.0, 1.0);
    let desat_c = mix(chroma_rgb, vec3f(1.0), pt_str * pow(max(ts, 1e-6), 1.6));
    let luma_c = optics_luma(desat_c);
    let shadow_guard = smoothstep(0.0, 0.04, ts);
    let final_c = mix(vec3f(luma_c), desat_c, mix(0.82, 1.0, shadow_guard));
    return clamp(final_c * ts, vec3f(0.0), vec3f(1.0));
}

// Direct scene-linear Rec.709 AgX + optional Punchy power/saturation (no inv_aces_fit hack).
// Pass punch = 1.0 for neutral base AgX, or ~1.25-1.35 for Punchy look.
// Returns display-referred linear RGB in [0, 1].
fn optics_agx_punchy(lin: vec3f, punch: f32) -> vec3f {
    let agx_inset = mat3x3f(
        vec3f(0.842479062253094, 0.0423282422610123, 0.0423756549057051),
        vec3f(0.0784335999999992, 0.878468636469772, 0.0784336),
        vec3f(0.0792237451477643, 0.0791661274605434, 0.879142973793104)
    );
    let agx_outset = mat3x3f(
        vec3f(1.19687900512017, -0.0528968517574562, -0.0529716355144438),
        vec3f(-0.0980208811401368, 1.15190312990417, -0.0980434501171241),
        vec3f(-0.0990297440797205, -0.0989611768448433, 1.15107367264116)
    );
    var val = agx_inset * max(lin, vec3f(1e-6));
    val = clamp((log2(max(val, vec3f(1e-6))) + 12.47393) / 16.5, vec3f(0.0), vec3f(1.0));
    let x2 = val * val;
    let x4 = x2 * x2;
    val = 15.5 * x4 * x2
        - 40.14 * x4 * val
        + 31.96 * x4
        - 6.868 * x2 * val
        + 0.4298 * x2
        + 0.1191 * val
        - 0.00232;
    val = clamp(agx_outset * val, vec3f(0.0), vec3f(1.0));
    let p = max(punch, 0.1);
    let val_p = pow(max(val, vec3f(1e-6)), vec3f(p));
    let sat = mix(1.0, 1.22, saturate((p - 1.0) / 0.35));
    let lum = optics_luma(val_p);
    let punched = clamp(vec3f(lum) + sat * (val_p - vec3f(lum)), vec3f(0.0), vec3f(1.0));
    return pow(max(punched, vec3f(1e-6)), vec3f(2.2));
}

// Exact annular mass integral of the 2D radial exponential PSF K(r) = exp(-r/r0)/(2*pi*r0^2):
// E(a, b) = (1 + u_a) * exp(-u_a) - (1 + u_b) * exp(-u_b), u = r / r0
// over bins [0, 2, 4, 8, 16, 32, 64] px for level_idx in 0..5 (Film1..Film6).
fn optics_halation_annular_weight(r0_px: f32, level_idx: i32) -> f32 {
    var a = 0.0;
    var b = 0.0;
    switch level_idx {
        case 0: { a = 0.0;  b = 2.0; }
        case 1: { a = 2.0;  b = 4.0; }
        case 2: { a = 4.0;  b = 8.0; }
        case 3: { a = 8.0;  b = 16.0; }
        case 4: { a = 16.0; b = 32.0; }
        case 5: { a = 32.0; b = 64.0; }
        default: { return 0.0; }
    }
    let inv_r0 = 1.0 / max(r0_px, 1e-3);
    let ua = a * inv_r0;
    let ub = b * inv_r0;
    return max((1.0 + ua) * exp(-ua) - (1.0 + ub) * exp(-ub), 0.0);
}

// Smooth Jimenez C1 quadratic knee breakthrough in linear HDR with firefly cap.
fn optics_halation_energy(c: vec3f, thresh: f32, clamp_peak: f32) -> vec3f {
    let rgb = max(c, vec3f(0.0));
    let peak = max(rgb.r, max(rgb.g, rgb.b));
    let energy = max(optics_luma(rgb), peak * 0.5);
    let knee = max(thresh * 0.5, 1e-4);
    let soft = clamp(energy - thresh + knee, 0.0, 2.0 * knee);
    let excess = max(energy - thresh, (soft * soft) / (4.0 * knee));
    let contrib = excess / max(energy, 1e-6);
    return min(rgb * contrib, vec3f(max(clamp_peak, 0.0)));
}

// Vision3 triacetate base-bounce layer weights (default green_ratio=0.24, blue_ratio=0.03).
fn optics_halation_tint(energy: vec3f, gain: f32, green_ratio: f32, blue_ratio: f32) -> vec3f {
    let layers = vec3f(1.0, max(green_ratio, 0.0), max(blue_ratio, 0.0));
    return max(energy, vec3f(0.0)) * layers * max(gain, 0.0);
}

// Deterministic PCG-style 3-channel hash in [0, 1).
fn optics_hash3(p: vec2u, seed: u32) -> vec3f {
    var v = vec3u(
        p.x * 1664525u + seed * 374761393u,
        p.y * 22695477u + seed * 668265263u,
        (p.x ^ p.y) * 1103515245u + seed * 1442695041u
    );
    v ^= v >> vec3u(16u);
    v *= vec3u(0x7feb352du, 0x846ca68bu, 0x27d4eb2du);
    v ^= v >> vec3u(15u);
    v *= vec3u(0x846ca68bu, 0x27d4eb2du, 0x7feb352du);
    v ^= v >> vec3u(16u);
    return vec3f(v >> vec3u(8u)) * (1.0 / 16777216.0);
}

// Irwin-Hall 3-hash approximate Gaussian N(0, 1), clamped to [-3, 3].
fn optics_ih3_gauss(p: vec2u, seed: u32) -> vec3f {
    let u0 = optics_hash3(p, seed);
    let u1 = optics_hash3(p, seed + 1013u);
    let u2 = optics_hash3(p, seed + 2027u);
    return clamp((u0 + u1 + u2 - 1.5) * 2.0, vec3f(-3.0), vec3f(3.0));
}

// Bilinearly interpolated Gaussian clump lattice with variance compensation (1.5x).
fn optics_grain_octave(coord: vec2f, seed: u32) -> vec3f {
    let i0 = vec2i(floor(coord));
    let f = fract(coord);
    let p00 = bitcast<vec2u>(i0);
    let p10 = bitcast<vec2u>(i0 + vec2i(1, 0));
    let p01 = bitcast<vec2u>(i0 + vec2i(0, 1));
    let p11 = bitcast<vec2u>(i0 + vec2i(1, 1));
    let a = mix(optics_ih3_gauss(p00, seed), optics_ih3_gauss(p10, seed), f.x);
    let b = mix(optics_ih3_gauss(p01, seed), optics_ih3_gauss(p11, seed), f.x);
    return mix(a, b, f.y) * 1.5;
}

// 3-octave (50% / 33% / 17%) Irwin-Hall silver-halide emulsion grain with bilinear clump
// interpolation, dye-cloud chroma correlation (default chroma=0.18 -> 82/18%), and Beta
// density bell envelope peaking at d ~ 0.324 and vanishing cleanly in blacks & highlights.
fn optics_silver_grain(
    pos: vec2f,
    dims: vec2f,
    seed: u32,
    luma_display: f32,
    amp: f32,
    pitch_px: f32,
    chroma: f32
) -> vec3f {
    let d = saturate(1.0 - luma_display);
    if amp <= 0.0 || d <= 0.0 || d >= 1.0 {
        return vec3f(0.0);
    }
    let env = 2.91 * pow(max(d, 1e-5), 0.55) * pow(max(1.0 - d, 1e-5), 1.15);
    let res_scale = clamp(dims.y / 1080.0, 0.5, 4.0);
    let base_uv = pos / max(pitch_px * res_scale, 0.25);
    let g_fine = optics_grain_octave(base_uv, seed);
    let g_mid = optics_grain_octave(base_uv * 0.5, seed + 4099u);
    let g_coarse = optics_grain_octave(base_uv * 0.25, seed + 8191u);
    let g = 0.50 * g_fine + 0.33 * g_mid + 0.17 * g_coarse;
    let mono = (g.x + g.y + g.z) * (1.0 / 3.0);
    let dye = mix(vec3f(mono), g, clamp(chroma, 0.0, 1.0));
    return dye * (amp * env);
}

fn optics_ign(pos: vec2f, offset: vec2f) -> f32 {
    return fract(52.9829189 * fract(dot(pos + offset, vec2f(0.06711056, 0.00583715))));
}

// True triangular PDF dither in [-1.0, +1.0] / 255.0 (two decorrelated IGN uniforms - 1.0).
// Apply AFTER print curves / LUTs right before 8-bit quantization.
fn optics_tpdf_dither(pos: vec2f, seed: u32) -> f32 {
    let s = f32(seed & 1023u);
    let u0 = optics_ign(pos, vec2f(s * 5.588238, s * 3.171573));
    let u1 = optics_ign(pos, vec2f(s * 11.131917 + 19.19, s * 7.419329 + 37.73));
    return (u0 + u1 - 1.0) / 255.0;
}

// Subtle 24 fps quantized micro-gate-weave (sigma_x = 0.5 * sigma_y) with automatic
// overscan guard (1.0 + 3.0 * amp) so borders never clamp-smear.
fn optics_gate_weave_uv(uv: vec2f, frame24: u32, amp: f32) -> vec2f {
    let a = max(amp, 0.0);
    if a <= 0.0 {
        return uv;
    }
    let f = f32(frame24);
    let j = optics_hash3(vec2u(frame24, frame24 * 17u + 3u), frame24 ^ 0x9e3779b9u) - 0.5;
    let dy = clamp(0.45 * sin(f * 0.37) + 1.10 * j.y, -1.0, 1.0) * a;
    let dx = clamp(0.45 * cos(f * 0.29 + 1.3) + 1.10 * j.x, -1.0, 1.0) * (0.5 * a);
    let inv_guard = 1.0 / (1.0 + 3.0 * a);
    return (uv - 0.5) * inv_guard + 0.5 + vec2f(dx, dy);
}
