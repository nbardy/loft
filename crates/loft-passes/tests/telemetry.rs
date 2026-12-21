use loft_passes::{program::ShaderModule, telemetry::ModuleTelemetry};

fn counts(wgsl: &str) -> ModuleTelemetry {
    let naga = naga::front::wgsl::parse_str(wgsl).unwrap();
    naga::valid::Validator::new(naga::valid::ValidationFlags::all(), naga::valid::Capabilities::default()).validate(&naga).unwrap();
    ModuleTelemetry::from_shader(&ShaderModule { name: "fixture".into(), wgsl: wgsl.into(), naga, span: None, origins: vec![] })
}

#[test]
fn l23a_exact_naga_counts_and_json() {
    assert_eq!(serde_json::to_value(counts(include_str!("../../../tests/fixtures/telemetry.wgsl"))).unwrap(), serde_json::json!({
        "module_id": "fixture", "wgsl_lines": 10, "alu_ops": 2, "transcendentals": 1, "storage_loads": 1,
        "storage_stores": 1, "texture_samples": 0, "workgroup_bytes": 64, "max_loop_depth": 1, "branch_count": 1, "call_sites": 1
    }));
}

#[test]
fn l23a_detects_five_inline_bsdf_copies() {
    let (entry, lobe) = ("@compute @workgroup_size(32) fn main(@builtin(local_invocation_index) i: u32) { var x = f32(i);", "x = (x * x + 0.2) / (x + 0.4);");
    let original = counts(&format!("fn lobe(v: f32) -> f32 {{ var x = v; {lobe} return x; }} {entry} x = lobe(x); }}"));
    let mutant = counts(&format!("{entry} {} }}", lobe.repeat(5)));
    assert_eq!(((original.alu_ops, original.call_sites), (mutant.alu_ops, mutant.call_sites)), ((4, 1), (20, 0)));
}
