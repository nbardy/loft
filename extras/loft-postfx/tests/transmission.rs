//! Dual-Kawase transmission pyramid: WGSL validity, uniform layout and pyramid depth.
use loft_postfx::transmission::{DUAL_KAWASE_WGSL, MAX_LEVELS, PASS_BYTES, TRANSMISSION_WGSL, TransmissionPyramid, mip_levels, uniform_stride};
use wgpu::naga::{ShaderStage, TypeInner, front::wgsl, valid};

fn validate(source: &str) -> wgpu::naga::Module {
    let module = wgsl::parse_str(source).unwrap_or_else(|err| panic!("{}", err.emit_to_string(source)));
    valid::Validator::new(valid::ValidationFlags::all(), valid::Capabilities::empty())
        .validate(&module)
        .unwrap_or_else(|err| panic!("{}", err.emit_to_string(source)));
    module
}

#[test]
fn dual_kawase_validates_and_pass_uniform_is_16_byte_aligned() {
    let module = validate(DUAL_KAWASE_WGSL);
    for (stage, name) in [(ShaderStage::Vertex, "vs"), (ShaderStage::Fragment, "down"), (ShaderStage::Fragment, "up")] {
        assert!(module.entry_points.iter().any(|e| e.stage == stage && e.name == name), "missing {name}");
    }
    // The host packs [texel.x, texel.y, offset, flags] as four little-endian words.
    let (_, pass) = module.types.iter().find(|(_, ty)| ty.name.as_deref() == Some("Pass")).expect("Pass struct");
    let TypeInner::Struct { members, span } = &pass.inner else { panic!("Pass is not a struct") };
    assert_eq!(u64::from(*span), PASS_BYTES);
    assert_eq!(members.iter().map(|m| (m.name.as_deref().unwrap_or(""), m.offset)).collect::<Vec<_>>(), [("texel", 0), ("offset", 8), ("flags", 12)]);
    // Consecutive passes share one buffer at the device's uniform offset alignment.
    for (align, stride) in [(1, 16), (16, 16), (64, 64), (256, 256)] {
        assert_eq!(uniform_stride(align), stride, "alignment {align}");
    }
}

#[test]
fn transmission_helper_validates_inside_a_glass_style_fragment() {
    // A forked fs_glass appends the helper and binds the pyramid after SceneDepth/OpaqueColor.
    let probe = format!(
        "{TRANSMISSION_WGSL}
@group(3) @binding(2) var TransmissionColor: texture_2d<f32>;
@group(3) @binding(3) var TransmissionSampler: sampler;
@fragment fn fs_probe(@builtin(position) p: vec4f) -> @location(0) vec4f {{
    if p.z > 0.5 {{ discard; }}
    let sigma = transmission_sigma_px(0.4, 1.52, 2.0, 5.0, 900.0);
    return vec4f(sample_rough_transmission(TransmissionColor, TransmissionSampler, p.xy / 1024.0, sigma, 5.3), 1.0);
}}
"
    );
    validate(&probe);
}

#[test]
fn pyramid_depth_follows_the_shorter_side() {
    assert_eq!(mip_levels([1920, 1080]), MAX_LEVELS);
    assert_eq!(mip_levels([64, 16]), 3); // 16 >> 3 = 2
    assert_eq!(mip_levels([16, 64]), 3);
    assert_eq!(mip_levels([7, 7]), 1); // 7 >> 2 = 1
    assert_eq!(mip_levels([3, 3]), 1);
    assert_eq!(mip_levels([1, 1]), 1);
    assert_eq!(mip_levels([0, 0]), 1);
    // Every level the pyramid renders (output mip l and Kawase level l + 1) is at least 1 px.
    for size in [[1920, 1080], [1280, 720], [333, 129], [64, 16]] {
        let n = mip_levels(size);
        assert!(size[0].min(size[1]) >> n >= 2, "{size:?} -> {n}");
    }
}

#[test]
fn each_mip_doubles_the_modelled_blur() {
    assert_eq!(TransmissionPyramid::level_sigma_px(0), 0.0);
    let s1 = TransmissionPyramid::level_sigma_px(1);
    assert!((s1 - 5.33).abs() < 0.01, "{s1}");
    for level in 1..MAX_LEVELS {
        let ratio = TransmissionPyramid::level_sigma_px(level + 1) / TransmissionPyramid::level_sigma_px(level);
        assert!((1.95..=2.05).contains(&ratio), "mip {level}: ratio {ratio}");
    }
}
