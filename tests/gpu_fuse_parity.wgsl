// SPDX-License-Identifier: Apache-2.0
// Real-GPU Compute Parity & Invariant Test Suite for Wave 3 `fuse { ... |> ... }` DI stages.
// Executed via `loft test-gpu tests/gpu_fuse_parity.wgsl --json` using the Seam C TestOut ABI.
// 100% self-contained standalone WGSL: zero imports, zero template holes.

@group(0) @binding(0) var<storage, read> test_in: array<f32>;
@group(0) @binding(1) var<storage, read_write> test_out: array<f32>;

struct PixelCtx {
    coord: vec2u,
    uv: vec2f,
    dims: vec2u,
    time: f32,
}

const EXPOSURE_EV: f32 = 0.25;
const GRADE_GAMMA: f32 = 1.14;
const GRADE_PIVOT: f32 = 0.34;
const SHADOW_COOL: f32 = 0.28;
const LUT_MIX: f32 = 0.65;
const DRT_CONTRAST: f32 = 1.15;
const DRT_PEAK_NITS: f32 = 100.0;
const AGX_PUNCH: f32 = 1.24;
const VIGNETTE_AMT: f32 = 0.10;
const DITHER_SEED: u32 = 17u;

// ============================================================================
// Seam C TestOut Helpers (matching tests/gpu_post_parity.wgsl)
// ============================================================================

fn is_finite_f32(x: f32) -> bool {
    return (bitcast<u32>(x) & 0x7f800000u) != 0x7f800000u;
}

fn is_finite_vec3(v: vec3f) -> bool {
    return is_finite_f32(v.x) && is_finite_f32(v.y) && is_finite_f32(v.z);
}

fn is_finite_vec4(v: vec4f) -> bool {
    return is_finite_vec3(v.xyz) && is_finite_f32(v.w);
}

fn max_abs3(a: vec3f, b: vec3f) -> f32 {
    let d = abs(a - b);
    return max(d.x, max(d.y, d.z));
}

fn record_err(err: f32) {
    if is_finite_f32(err) {
        test_out[1] = max(test_out[1], err);
    }
}

fn fail_assert(id: u32, err: f32, actual: f32, expected: f32) {
    if test_out[0] == 0.0 {
        test_out[0] = f32(id);
        test_out[2] = actual;
        test_out[3] = expected;
    }
    record_err(err);
}

fn check_near(id: u32, actual: f32, expected: f32, tol: f32) {
    if !is_finite_f32(actual) || !is_finite_f32(expected) {
        fail_assert(id, tol + 1.0, actual, expected);
        return;
    }
    let err = abs(actual - expected);
    record_err(err);
    if err > tol {
        fail_assert(id, err, actual, expected);
    }
}

fn check_near3(id: u32, actual: vec3f, expected: vec3f, tol: f32) {
    if !is_finite_vec3(actual) || !is_finite_vec3(expected) {
        fail_assert(id, tol + 1.0, actual.x, expected.x);
        return;
    }
    let err = max_abs3(actual, expected);
    record_err(err);
    if err > tol {
        fail_assert(id, err, actual.x, expected.x);
    }
}

fn check_true(id: u32, cond: bool, actual: f32, expected: f32) {
    if !cond {
        fail_assert(id, abs(actual - expected) + 1.0, actual, expected);
    }
}

fn quantize_rgba16f(p: vec4f) -> vec4f {
    return vec4f(
        unpack2x16float(pack2x16float(p.xy)),
        unpack2x16float(pack2x16float(p.zw)),
    );
}

// ============================================================================
// Self-contained mirrors of stdlib/post/optics.wgsl & stages_*.wgsl
// ============================================================================

fn optics_luma(c: vec3f) -> f32 {
    return dot(c, vec3f(0.2126, 0.7152, 0.0722));
}

fn optics_srgb_encode(lin: vec3f) -> vec3f {
    let c = max(lin, vec3f(0.0));
    let hi = 1.055 * pow(max(c, vec3f(1e-6)), vec3f(1.0 / 2.4)) - 0.055;
    return select(12.92 * c, hi, c > vec3f(0.0031308));
}

fn optics_srgb_decode(srgb: vec3f) -> vec3f {
    let s = max(srgb, vec3f(0.0));
    let hi = pow(max((s + 0.055) / 1.055, vec3f(1e-6)), vec3f(2.4));
    return select(s / 12.92, hi, s > vec3f(0.04045));
}

fn optics_ign(pos: vec2f, offset: vec2f) -> f32 {
    return fract(52.9829189 * fract(dot(pos + offset, vec2f(0.06711056, 0.00583715))));
}

fn optics_tpdf_dither(pos: vec2f, seed: u32) -> f32 {
    let s = f32(seed & 1023u);
    let u0 = optics_ign(pos, vec2f(s * 5.588238, s * 3.171573));
    let u1 = optics_ign(pos, vec2f(s * 11.131917 + 19.19, s * 7.419329 + 37.73));
    return (u0 + u1 - 1.0) / 255.0;
}

// Reference branching OpenDRT v1.1 (exact match to stdlib/post/optics.wgsl).
fn optics_opendrt_ref(lin: vec3f, peak_nits: f32, contrast: f32) -> vec3f {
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
    let ts_in = (m * m) / max(m + 0.003, 1e-6);
    let ts = pow(max(ts_in / max(ts_in + s_scale, 1e-6), 1e-6), p);
    let chroma_rgb = rgb / m;
    let pt_str = clamp(0.32 + 0.58 * ts * ts, 0.0, 1.0);
    let desat_c = mix(chroma_rgb, vec3f(1.0), pt_str * pow(max(ts, 1e-6), 1.6));
    let luma_c = optics_luma(desat_c);
    let shadow_guard = smoothstep(0.0, 0.04, ts);
    let final_c = mix(vec3f(luma_c), desat_c, mix(0.82, 1.0, shadow_guard));
    return clamp(final_c * ts, vec3f(0.0), vec3f(1.0));
}

fn optics_agx_punchy(lin: vec3f, punch: f32) -> vec3f {
    let agx_inset = mat3x3f(
        vec3f(0.842479062253094, 0.0423282422610123, 0.0423756549057051),
        vec3f(0.0784335999999992, 0.878468636469772, 0.0784336),
        vec3f(0.0792237451477643, 0.0791661274605434, 0.879142973793104),
    );
    let agx_outset = mat3x3f(
        vec3f(1.19687900512017, -0.0528968517574562, -0.0529716355144438),
        vec3f(-0.0980208811401368, 1.15190312990417, -0.0980434501171241),
        vec3f(-0.0990297440797205, -0.0989611768448433, 1.15107367264116),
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
    let sat = mix(1.0, 1.22, clamp((p - 1.0) / 0.35, 0.0, 1.0));
    let lum = optics_luma(val_p);
    let punched = clamp(vec3f(lum) + sat * (val_p - vec3f(lum)), vec3f(0.0), vec3f(1.0));
    return pow(max(punched, vec3f(1e-6)), vec3f(2.2));
}

fn stage_exposure(p: vec4f) -> vec4f {
    return vec4f(max(p.rgb, vec3f(0.0)) * exp2(EXPOSURE_EV), p.a);
}

fn stage_grade_linear(p: vec4f) -> vec4f {
    let rgb = max(p.rgb, vec3f(0.0));
    let y = max(optics_luma(rgb), 0.0);
    let pivot = max(GRADE_PIVOT, 1e-3);
    let gamma = select(1.0, GRADE_GAMMA, GRADE_GAMMA > 0.0);
    let dark = 1.0 - smoothstep(pivot * 0.55, pivot * 2.4, y);
    let rel = max(y, 1e-4) / pivot;
    let target_y = pivot * pow(rel, gamma);
    let scale = clamp(target_y / max(y, 1e-4), 0.40, 1.35);
    let contrasted = rgb * mix(1.0, scale, dark * 0.85 + 0.15);
    let sh_w = 1.0 - smoothstep(0.02, 0.28, y);
    let cool = clamp(max(SHADOW_COOL, 0.0) * sh_w, 0.0, 1.0);
    let graded = contrasted * mix(vec3f(1.0), vec3f(0.86, 0.95, 1.14), cool);
    return vec4f(max(graded, vec3f(0.0)), p.a);
}

fn stage_opendrt(p: vec4f) -> vec4f {
    let rgb = max(p.rgb, vec3f(0.0));
    let m = max(rgb.r, max(rgb.g, rgb.b));
    let lp = max(DRT_PEAK_NITS, 100.0);
    let hdr_ratio = max(lp / 100.0, 1.0);
    let k = clamp(DRT_CONTRAST, 0.5, 2.5);
    let grey_disp = clamp(0.18 * pow(max(hdr_ratio, 1e-6), 0.13) / hdr_ratio, 0.005, 0.5);
    let s_scale = 0.18 * (pow(max(grey_disp, 1e-6), -1.0 / k) - 1.0);
    let ts_in = (m * m) / max(m + 0.003, 1e-6);
    let ts = pow(max(ts_in / max(ts_in + s_scale, 1e-6), 1e-6), k);
    let chroma = rgb / max(m, 1e-6);
    let pt_str = clamp(0.32 + 0.58 * ts * ts, 0.0, 1.0);
    let desat = mix(chroma, vec3f(1.0), pt_str * pow(max(ts, 1e-6), 1.6));
    let luma_c = optics_luma(desat);
    let shadow_guard = smoothstep(0.0, 0.04, ts);
    let final_c = mix(vec3f(luma_c), desat, mix(0.82, 1.0, shadow_guard));
    let toned = select(vec3f(0.0), clamp(final_c * ts, vec3f(0.0), vec3f(1.0)), m > 0.0);
    return vec4f(toned, p.a);
}

fn stage_soft_shoulder(c: vec3f) -> vec3f {
    let peak = max(c.r, max(c.g, c.b));
    let over = max(peak - 0.78, 0.0) * 4.5454545;
    let comp = 0.78 + 0.22 * over / (1.0 + over);
    let scaled = c * (comp / max(peak, 1e-5));
    let roll = smoothstep(0.78, 1.0, comp);
    let rolled = mix(scaled, vec3f(optics_luma(scaled)) * vec3f(1.018, 1.0, 0.972), 0.16 * roll * roll);
    return select(c, rolled, peak > 0.78);
}

// Branchless Clean Kodak 2383 Orbital print emulsion (exact mirror of stdlib/post/stages_lut3d.wgsl).
fn stage_print_2383(p: vec4f) -> vec4f {
    let lin0 = max(p.rgb, vec3f(0.0));
    let y = optics_luma(lin0);
    let sh_w = 1.0 - smoothstep(0.003, 0.22, y);
    let mid_w = smoothstep(0.012, 0.12, y) * (1.0 - smoothstep(0.48, 0.95, y));
    let hi_w = smoothstep(0.20, 0.85, y);
    let toe = vec3f(0.0006, 0.0012, 0.0028) * exp(y * -26.0);
    let cool_w = saturate((lin0.b - lin0.r * 0.82) / (y + 0.025)) * mid_w;
    let tint = mix(vec3f(1.0), vec3f(0.9104, 0.9680, 1.1024), sh_w)
        * mix(vec3f(1.0), vec3f(1.0126, 1.0000, 0.9874), mid_w)
        * mix(vec3f(1.0), vec3f(1.0275, 1.0055, 0.9670), hi_w)
        * mix(vec3f(1.0), vec3f(0.9640, 1.0000, 1.0450), cool_w);
    let graded = stage_soft_shoulder(lin0 * tint + toe);
    return vec4f(saturate(mix(lin0, graded, saturate(LUT_MIX))), p.a);
}

fn stage_agx_punchy(p: vec4f) -> vec4f {
    return vec4f(optics_agx_punchy(p.rgb, AGX_PUNCH), p.a);
}

// Branchless Greig Fraser 35mm Dune print curve (exact mirror of stdlib/post/stages_lut3d.wgsl).
fn stage_print_dune(p: vec4f) -> vec4f {
    let lin0 = max(p.rgb, vec3f(0.0));
    let y = optics_luma(lin0);
    let muted = mix(vec3f(y), lin0, 0.86);
    let sh_w = 1.0 - smoothstep(0.005, 0.26, y);
    let hi_w = smoothstep(0.24, 0.86, y);
    let toe = vec3f(0.0010, 0.0016, 0.0026) * exp(y * -22.0);
    let tint = mix(vec3f(1.0), vec3f(0.9304, 0.9652, 1.0348), sh_w)
        * mix(vec3f(1.0), vec3f(1.0620, 1.0124, 0.9132), hi_w);
    let graded = stage_soft_shoulder(muted * tint + toe);
    return vec4f(saturate(mix(lin0, graded, saturate(LUT_MIX))), p.a);
}

fn stage_finish_swapchain(p: vec4f, ctx: PixelCtx) -> vec4f {
    let ndc = ctx.uv * 2.0 - vec2f(1.0);
    let edge = smoothstep(0.15, 1.65, dot(ndc, ndc));
    let lin = max(p.rgb, vec3f(0.0)) * (1.0 - clamp(VIGNETTE_AMT, 0.0, 1.0) * edge);
    let srgb = clamp(
        optics_srgb_encode(lin) + vec3f(optics_tpdf_dither(vec2f(ctx.coord) + vec2f(0.5), DITHER_SEED)),
        vec3f(0.0),
        vec3f(1.0),
    );
    return vec4f(optics_srgb_decode(srgb), 1.0);
}

// ============================================================================
// 4 GPU Compute Parity & Invariant Test Entrypoints
// ============================================================================

@compute @workgroup_size(1)
fn test_fuse_di_chain_fp16_parity() {
    let in_guard = arrayLength(&test_in);
    test_out[4] = f32(in_guard);

    let ramps = array<vec3f, 16>(
        vec3f(0.0, 0.0, 0.0),
        vec3f(0.001, 0.002, 0.004),
        vec3f(0.01, 0.015, 0.025),
        vec3f(0.04, 0.05, 0.07),
        vec3f(0.09, 0.09, 0.09),
        vec3f(0.18, 0.18, 0.18),
        vec3f(0.32, 0.24, 0.16),
        vec3f(0.16, 0.26, 0.42),
        vec3f(0.90, 0.90, 0.90),
        vec3f(1.5, 1.1, 0.7),
        vec3f(8.5, 6.2, 3.8),
        vec3f(2.0, 0.0, 0.0),
        vec3f(0.0, 2.0, 0.0),
        vec3f(0.0, 0.0, 2.0),
        vec3f(1e-5, 2e-5, 3e-5),
        vec3f(0.05, 1.2, 1.8),
    );

    let dims = vec2u(1280u, 720u);
    let tol_srgb = 2.0 / 255.0;

    for (var i = 0u; i < 16u; i++) {
        let px = vec2u((i * 79u + 13u) % dims.x, (i * 43u + 19u) % dims.y);
        let uv = (vec2f(px) + vec2f(0.5)) / vec2f(dims);
        let ctx = PixelCtx(px, uv, dims, 0.0);
        let src = vec4f(ramps[i], 1.0);

        // Fused evaluation: pure FP32 register SSA across all 5 stages.
        let f0 = stage_exposure(src);
        let f1 = stage_grade_linear(f0);
        let f2 = stage_opendrt(f1);
        let f3 = stage_print_2383(f2);
        let p_fused = stage_finish_swapchain(f3, ctx);

        // Unfused evaluation: RGBA16F intermediate target quantization between every stage.
        let u0 = quantize_rgba16f(stage_exposure(src));
        let u1 = quantize_rgba16f(stage_grade_linear(u0));
        let u2 = quantize_rgba16f(stage_opendrt(u1));
        let u3 = quantize_rgba16f(stage_print_2383(u2));
        let p_unfused = stage_finish_swapchain(u3, ctx);

        let f_ok = is_finite_vec4(p_fused)
            && all(p_fused.rgb >= vec3f(0.0))
            && all(p_fused.rgb <= vec3f(1.0));
        let u_ok = is_finite_vec4(p_unfused)
            && all(p_unfused.rgb >= vec3f(0.0))
            && all(p_unfused.rgb <= vec3f(1.0));
        check_true(1u + i, f_ok && u_ok, p_fused.x, p_unfused.x);
        check_near(40u + i, p_fused.a, 1.0, 0.0);
        check_near(60u + i, p_unfused.a, 1.0, 0.0);

        let f_srgb = optics_srgb_encode(p_fused.rgb);
        let u_srgb = optics_srgb_encode(p_unfused.rgb);
        check_near3(20u + i, f_srgb, u_srgb, tol_srgb);
    }
}

@compute @workgroup_size(1)
fn test_fuse_opendrt_branchless_parity() {
    let cases = array<vec3f, 10>(
        vec3f(0.0, 0.0, 0.0),
        vec3f(1e-7, 1e-7, 1e-7),
        vec3f(1e-5, 2e-5, 5e-6),
        vec3f(0.01, 0.01, 0.01),
        vec3f(0.18, 0.18, 0.18),
        vec3f(1.0, 1.0, 1.0),
        vec3f(4.2, 1.8, 0.4),
        vec3f(0.1, 0.9, 3.5),
        vec3f(25.0, 12.0, 6.0),
        vec3f(100.0, 100.0, 100.0),
    );

    for (var i = 0u; i < 10u; i++) {
        let c = cases[i];
        let got = stage_opendrt(vec4f(c, 0.75));
        let exp = optics_opendrt_ref(c, DRT_PEAK_NITS, DRT_CONTRAST);
        check_true(1u + i, is_finite_vec4(got) && all(got.rgb >= vec3f(0.0)) && all(got.rgb <= vec3f(1.0)), got.x, exp.x);
        check_near3(20u + i, got.rgb, exp, 1e-6);
        check_near(40u + i, got.a, 0.75, 0.0);
    }
}

@compute @workgroup_size(1)
fn test_fuse_agx_dune_monotonicity() {
    let levels = array<f32, 6>(0.0, 0.01, 0.18, 1.0, 4.0, 16.0);
    var prev_y = -1.0;

    for (var i = 0u; i < 6u; i++) {
        let c = vec3f(levels[i]);
        let out_p = stage_print_dune(stage_agx_punchy(vec4f(c, 1.0)));
        let valid = is_finite_vec4(out_p)
            && all(out_p.rgb >= vec3f(0.0))
            && all(out_p.rgb <= vec3f(1.0));
        check_true(1u + i, valid, out_p.x, 0.0);
        let y = optics_luma(out_p.rgb);
        check_true(10u + i, is_finite_f32(y) && y > prev_y, y, prev_y);
        prev_y = y;
    }
}

@compute @workgroup_size(1)
fn test_fuse_combine_add_alpha_invariant() {
    let dims = vec2u(1280u, 720u);
    let alphas_a = array<f32, 4>(1.0, 1.0, 0.5, 0.0);
    let alphas_b = array<f32, 4>(0.0, 1.0, 0.5, 0.25);

    for (var i = 0u; i < 4u; i++) {
        let base = vec4f(0.18, 0.12, 0.08, alphas_a[i]);
        let halo = vec4f(0.05, 0.012, 0.002, alphas_b[i]);
        let ctx = PixelCtx(vec2u(640u + i * 17u, 360u + i * 13u), vec2f(0.5, 0.5), dims, 0.0);
        let out_p = stage_finish_swapchain(base + halo, ctx);
        check_true(1u + i, is_finite_vec4(out_p) && all(out_p.rgb >= vec3f(0.0)) && all(out_p.rgb <= vec3f(1.0)), out_p.x, 0.0);
        check_near(10u + i, out_p.a, 1.0, 0.0);
    }

    // Black floor preservation across 8 pixel coordinates under post-DRT TPDF dither.
    let black_tol = 1.0 / 255.0 + 1e-6;
    for (var i = 0u; i < 8u; i++) {
        let px = vec2u(i * 31u + 7u, i * 19u + 11u);
        let ctx = PixelCtx(px, vec2f(0.5, 0.5), dims, 0.0);
        let out_b = stage_finish_swapchain(vec4f(0.0, 0.0, 0.0, 1.0) + vec4f(0.0, 0.0, 0.0, 1.0), ctx);
        check_near(20u + i, out_b.a, 1.0, 0.0);
        let srgb_b = optics_srgb_encode(out_b.rgb);
        let ok = is_finite_vec3(out_b.rgb)
            && all(out_b.rgb >= vec3f(0.0))
            && all(srgb_b <= vec3f(black_tol));
        check_true(30u + i, ok, srgb_b.x, black_tol);
    }
}
