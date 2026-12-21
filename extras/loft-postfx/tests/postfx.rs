//! AgX/bloom/RCAS math and WGSL validity, ported from loft_race_app's `preview_blit.rs` tests.
//! The `*_cpu` functions are CPU references of the matching functions in `stdlib/post/agx_postfx.wgsl`.
use loft_postfx::postfx::{POSTFX_WGSL, PREVIEW_BLIT_WGSL};
use wgpu::naga::{ShaderStage, front::wgsl, valid};

type Rgb = [f32; 3];

/// CPU reference of `inv_aces_fit_ch`.
fn inv_aces_fit_ch_cpu(y_in: f32) -> f32 {
    let y = y_in.clamp(0.0, 0.996);
    let a = (2.51 - 2.43 * y).max(1e-4);
    let b = 0.59 * y - 0.03;
    let c = 0.14 * y;
    ((b + (b * b + 4.0 * a * c).max(0.0).sqrt()) / (2.0 * a)).max(0.0)
}

/// CPU reference of Blender 4.0 AgX Punchy tone mapper (`agx_punchy`).
fn agx_punchy_cpu(hdr_in: Rgb, punch: f32) -> Rgb {
    let [r, g, b] = hdr_in.map(|v| v.max(1e-10));
    let inset = [
        (0.842_479_06 * r + 0.078_433_6 * g + 0.079_223_75 * b).max(1e-10),
        (0.042_328_24 * r + 0.878_468_63 * g + 0.079_166_13 * b).max(1e-10),
        (0.042_375_655 * r + 0.078_433_6 * g + 0.879_143 * b).max(1e-10),
    ];
    let poly = |v: f32| {
        let x = ((v.log2() + 12.47393) / 16.5).clamp(0.0, 1.0);
        let x2 = x * x;
        let x4 = x2 * x2;
        15.5 * x4 * x2 - 40.14 * x4 * x + 31.96 * x4 - 6.868 * x2 * x + 0.4298 * x2 + 0.1191 * x - 0.00232
    };
    let s = inset.map(poly);
    let outset = [
        (1.196_879 * s[0] - 0.098_020_88 * s[1] - 0.099_029_74 * s[2]).clamp(0.0, 1.0),
        (-0.052_896_85 * s[0] + 1.151_903_1 * s[1] - 0.098_961_18 * s[2]).clamp(0.0, 1.0),
        (-0.052_971_636 * s[0] - 0.098_043_45 * s[1] + 1.151_073_7 * s[2]).clamp(0.0, 1.0),
    ];
    let p = outset.map(|v| v.powf(punch));
    let luma = 0.2126 * p[0] + 0.7152 * p[1] + 0.0722 * p[2];
    p.map(|v| (luma + 1.22 * (v - luma)).clamp(0.0, 1.0))
}

/// CPU reference of `apply_rcas` on the cross `b` (north), `d` (west), `e` (centre), `f` (east), `h` (south).
fn apply_rcas_cpu([b, d, e, f, h]: [Rgb; 5], sharpness: f32) -> Rgb {
    let luma2 = |c: Rgb| 0.5 * c[0] + c[1] + 0.5 * c[2];
    let (b_l, d_l, e_l, f_l, h_l) = (luma2(b), luma2(d), luma2(e), luma2(f), luma2(h));
    let min_l = e_l.min(b_l.min(d_l).min(f_l.min(h_l)));
    let max_l = e_l.max(b_l.max(d_l).max(f_l.max(h_l)));
    let nz_raw = 0.25 * (b_l + d_l + f_l + h_l) - e_l;
    let nz = 1.0 - 0.5 * (nz_raw.abs() / (max_l - min_l).max(1e-6)).clamp(0.0, 1.0);

    let lobe_max = (0..3)
        .map(|c| {
            let mn4 = b[c].min(d[c]).min(f[c].min(h[c]));
            let mx4 = b[c].max(d[c]).max(f[c].max(h[c]));
            let hit_min = mn4.min(e[c]) / (4.0 * mx4).max(1e-6);
            let hit_max = (1.0 - mx4.max(e[c])) / (4.0 * (1.0 - mn4)).max(1e-6);
            hit_min.min(hit_max)
        })
        .fold(f32::INFINITY, f32::min)
        .max(0.0);
    let s = sharpness.clamp(0.0, 1.0);
    let w = -lobe_max.min(0.1875) * s * nz;
    let rcp_l = 1.0 / (4.0 * w + 1.0);
    std::array::from_fn(|c| ((w * (b[c] + d[c] + f[c] + h[c]) + e[c]) * rcp_l).clamp(0.0, 1.0))
}

/// CPU reference of `extract_automotive_bloom`.
fn extract_automotive_bloom_cpu(hdr: Rgb, threshold: f32, knee: f32) -> Rgb {
    let smoothstep = |e0: f32, e1: f32, x: f32| {
        let t = ((x - e0) / (e1 - e0)).clamp(0.0, 1.0);
        t * t * (3.0 - 2.0 * t)
    };
    let luma = 0.2126 * hdr[0] + 0.7152 * hdr[1] + 0.0722 * hdr[2];
    let peak = hdr[0].max(hdr[1].max(hdr[2]));
    let red_purity = ((hdr[0] - hdr[1].max(hdr[2]) * 2.2) / hdr[0].max(1e-4)).clamp(0.0, 1.0);
    let energy = luma.max(peak * (0.46 + 0.80 * red_purity));
    let k = knee.max(1e-4);
    let soft = (energy - threshold + k).clamp(0.0, 2.0 * k);
    let excess = (energy - threshold).max((soft * soft) / (4.0 * k));
    let contrib = excess / energy.max(1e-4);
    let blue_dom = smoothstep(0.75, 1.05, hdr[2] / hdr[0].max(1e-4));
    let low_energy = 1.0 - smoothstep(1.9, 2.6, energy);
    let sky_guard = 1.0 + (0.35 - 1.0) * (blue_dom * low_energy);
    hdr.map(|v| (v * contrib * sky_guard).min(4.5))
}

fn validate(source: &str) -> wgpu::naga::Module {
    let module = wgsl::parse_str(source).unwrap_or_else(|err| panic!("{}", err.emit_to_string(source)));
    valid::Validator::new(valid::ValidationFlags::all(), valid::Capabilities::empty())
        .validate(&module)
        .unwrap_or_else(|err| panic!("{}", err.emit_to_string(source)));
    module
}

fn has_fragment(module: &wgpu::naga::Module, name: &str) -> bool {
    module.entry_points.iter().any(|entry| entry.stage == ShaderStage::Fragment && entry.name == name)
}

#[test]
fn postfx_validates_with_fxaa_fragment_entry() {
    let module = validate(POSTFX_WGSL);
    for entry in ["fs_integrate", "fs_integrate_group", "fs_resolve_exposure", "fs_bloom_prefilter", "fs_bloom_down", "fs_bloom_blur", "fs_agx_composite", "fs_fxaa", "fs_rcas"] {
        assert!(has_fragment(&module, entry), "missing {entry}");
    }
    assert!(
        POSTFX_WGSL.contains("const SUBPIX_QUALITY = 0.0;"),
        "FXAA must run edge-span AA only (SUBPIX_QUALITY = 0.0) to avoid TAA double-blur"
    );
    // The host writes 12 words (48 bytes) in this member order.
    let uniforms = module.types.iter().find(|(_, ty)| ty.name.as_deref() == Some("PostFxUniforms")).expect("PostFxUniforms");
    assert_eq!(uniforms.1.inner.size(module.to_ctx()), 48);
}

#[test]
fn preview_blit_validates() {
    let module = validate(PREVIEW_BLIT_WGSL);
    assert!(has_fragment(&module, "fs_dim") && has_fragment(&module, "fs_blit"));
}

#[test]
fn rcas_is_zero_nan_halo_free_and_contrast_preserving() {
    // Extreme boundary cases must produce strictly finite values in [0, 1].
    let cases: [[Rgb; 5]; 6] = [
        [[0.0; 3], [0.0; 3], [0.0; 3], [0.0; 3], [0.0; 3]],
        [[1.0; 3], [1.0; 3], [1.0; 3], [1.0; 3], [1.0; 3]],
        [[0.0; 3], [0.0; 3], [1.0; 3], [0.0; 3], [0.0; 3]], // 1px bright LED on pure black
        [[1.0; 3], [1.0; 3], [0.0; 3], [1.0; 3], [1.0; 3]], // 1px dark detail on pure white
        [[0.98; 3], [0.02; 3], [0.98; 3], [0.98; 3], [0.98; 3]], // bright side of LED edge
        [[0.02; 3], [0.02; 3], [0.02; 3], [0.98; 3], [0.02; 3]], // dark side of LED edge
    ];
    for cross in cases {
        let out = apply_rcas_cpu(cross, 0.82);
        assert!(out.iter().all(|v| v.is_finite()), "RCAS produced non-finite value: {out:?}");
        assert!(out.iter().all(|v| (0.0..=1.0).contains(v)), "RCAS out of [0,1]: {out:?}");
    }

    // Anti-ringing: extreme LED/mirror step edge must have virtually zero bright/dark halo.
    let led_bright = apply_rcas_cpu([[0.98; 3], [0.02; 3], [0.98; 3], [0.98; 3], [0.98; 3]], 0.82);
    let led_dark = apply_rcas_cpu([[0.02; 3], [0.02; 3], [0.02; 3], [0.98; 3], [0.02; 3]], 0.82);
    assert!((led_bright[0] - 0.98).abs() < 0.01, "LED bright edge ringed: {led_bright:?}");
    assert!((led_dark[0] - 0.02).abs() < 0.01, "LED dark edge ringed: {led_dark:?}");

    // Flat regions and zero-sharpness must remain exact identity.
    let paint = [0.42, 0.28, 0.14];
    let flat = apply_rcas_cpu([paint; 5], 0.82);
    assert!((flat[0] - 0.42).abs() < 1e-5 && (flat[1] - 0.28).abs() < 1e-5 && (flat[2] - 0.14).abs() < 1e-5);
    let passthrough = apply_rcas_cpu([[0.40; 3], [0.42; 3], [0.54; 3], [0.44; 3], [0.41; 3]], 0.0);
    assert!((passthrough[0] - 0.54).abs() < 1e-6);

    // Soft TAA-blurred midtone ridge (paint seam / brake rotor groove) must gain crisp contrast.
    let soft_ridge = apply_rcas_cpu([[0.44, 0.30, 0.18], [0.46, 0.31, 0.19], [0.54, 0.37, 0.23], [0.45, 0.31, 0.19], [0.44, 0.30, 0.18]], 0.82);
    assert!(
        soft_ridge[0] > 0.56 && soft_ridge[0] < 0.72,
        "RCAS should crisply restore midtone detail without harsh clipping: {soft_ridge:?}"
    );
}

#[test]
fn bloom_rejects_midtone_paint_and_preserves_emitters() {
    let threshold = 1.85;
    let knee = 0.30;

    // Sunlit copper paint & sky must never trigger milky bloom halo.
    let copper_mid = extract_automotive_bloom_cpu([1.40, 0.72, 0.28], threshold, knee);
    let copper_bright = extract_automotive_bloom_cpu([1.90, 0.98, 0.38], threshold, knee);
    let blue_sky = extract_automotive_bloom_cpu([0.45, 0.68, 1.10], threshold, knee);
    assert_eq!(copper_mid, [0.0, 0.0, 0.0], "midtone copper must not bloom");
    assert_eq!(copper_bright, [0.0, 0.0, 0.0], "bright sunlit copper must not bloom");
    assert_eq!(blue_sky, [0.0, 0.0, 0.0], "daylight sky must not bloom");

    // Ruby braking taillights, hot brake rotors, and bright headlights must still bloom vividly.
    let brake_tail = extract_automotive_bloom_cpu([2.80, 0.045, 0.012], threshold, knee);
    let hot_rotor_900c = extract_automotive_bloom_cpu([2.30, 0.58, 0.08], threshold, knee);
    let hot_rotor_950c = extract_automotive_bloom_cpu([2.81, 0.83, 0.13], threshold, knee);
    let headlight = extract_automotive_bloom_cpu([4.50, 4.50, 5.00], threshold, knee);
    assert!(brake_tail[0] > 1.0 && brake_tail[0] > brake_tail[1] * 20.0, "ruby taillight bloom: {brake_tail:?}");
    assert!(hot_rotor_900c[0] > 0.08, "900C brake rotor onset bloom: {hot_rotor_900c:?}");
    assert!(hot_rotor_950c[0] > 0.25, "950C brake rotor vivid bloom: {hot_rotor_950c:?}");
    assert!(headlight[0] > 2.0 && headlight[2] > 2.0, "headlight bloom: {headlight:?}");
}

#[test]
fn bloom_prefilter_is_shift_invariant_under_one_pixel_pan() {
    // Astra 6.2 regression test: a thin 1-row or 2-row ruby taillight strip translated by
    // 1 full-res pixel must conserve total half-res bloom energy to < 1e-4 (fixing the old
    // bilinear-ACES prefilter bug that caused a 2.0x energy wobble during Shot 2 pans).
    let threshold = 1.85;
    let knee = 0.30;
    let ruby = [2.80_f32, 0.0448, 0.0120];
    let w1 = [1.0_f32, 3.0, 3.0, 1.0];
    let src_h = 32_usize;
    let dst_h = src_h / 2;

    let eval_total_red = |start_row: usize, strip_rows: usize| -> f32 {
        let mut src = vec![[0.0_f32; 3]; src_h];
        src[start_row..start_row + strip_rows].fill(ruby);
        let mut total = 0.0_f32;
        for dst_y in 0..dst_h {
            let base = (dst_y * 2) as isize;
            let mut acc = 0.0_f32;
            for (dy, weight) in w1.iter().enumerate() {
                let py = (base + dy as isize - 1).clamp(0, (src_h - 1) as isize) as usize;
                acc += extract_automotive_bloom_cpu(src[py], threshold, knee)[0] * weight;
            }
            total += acc / 8.0;
        }
        total
    };

    for strip_rows in [1_usize, 2_usize] {
        let e_even = eval_total_red(10, strip_rows);
        let e_odd = eval_total_red(11, strip_rows);
        assert!(e_even > 0.5, "strip_rows={strip_rows} must produce non-zero bloom");
        assert!(
            (e_even - e_odd).abs() < 1e-4,
            "1-px vertical pan must conserve bloom energy (strip_rows={strip_rows}: even={e_even}, odd={e_odd})"
        );
    }
}

#[test]
fn inv_aces_fit_recovers_linear_hdr_accurately() {
    let aces = |x: f32| ((x * (2.51 * x + 0.03)) / (x * (2.43 * x + 0.59) + 0.14)).clamp(0.0, 1.0);
    for x in [0.0_f32, 0.05, 0.18, 0.5, 1.0, 2.0, 4.0, 5.5] {
        let recovered = inv_aces_fit_ch_cpu(aces(x));
        assert!((recovered - x).abs() < 1e-3, "HDR recovery mismatch for x={x}: got {recovered}");
    }
}

#[test]
fn agx_punchy_preserves_ruby_taillights_and_neutral_whites() {
    let grey = agx_punchy_cpu([0.18, 0.18, 0.18], 1.18);
    assert!((grey[0] - grey[1]).abs() < 0.01 && (grey[1] - grey[2]).abs() < 0.01);
    assert!(grey[0] > 0.30 && grey[0] < 0.55, "mid-grey mapped cleanly: {grey:?}");

    let white = agx_punchy_cpu([6.0, 6.0, 6.0], 1.18);
    assert!(white[0] > 0.90 && (white[0] - white[2]).abs() < 0.02, "bright white rolls cleanly: {white:?}");

    let run_ruby = agx_punchy_cpu([0.75, 0.015, 0.005], 1.18);
    assert!(
        run_ruby[0] > 0.65 && run_ruby[0] > run_ruby[1] * 3.5 && run_ruby[1] >= run_ruby[2],
        "running taillight stays deep ruby: {run_ruby:?}"
    );
    let brake_ruby = agx_punchy_cpu([2.80, 0.045, 0.012], 1.18);
    assert!(
        brake_ruby[0] > 0.90 && brake_ruby[0] > brake_ruby[1] * 2.2 && (brake_ruby[1] - brake_ruby[2]).abs() < 0.10,
        "braking taillight rolls cleanly toward bright cherry without salmon shift: {brake_ruby:?}"
    );
}
