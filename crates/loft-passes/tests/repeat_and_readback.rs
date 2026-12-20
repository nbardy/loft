use loft_ir::{
    Bundle, PassDecl, PassRun,
    execution::{DESCRIPTOR, Execution},
};
use loft_passes::{bundle, source::Graph};
use std::{fs, path::Path};

const HEADER: &str = r#"
struct Cell { value: f }
kernel increment(dst: [Cell]) nondet allow(atomics) {
    atomic_add(dst[0].value, 1.0)
}
target Scratch: rgba16float 1x1
"#;

const WGSL: &str = r"
@group(2) @binding(0) var<storage, read_write> Output: array<f32>;
@compute @workgroup_size(1) fn step() { Output[0] += 1.0; }
";

const FRAME: &str = r"
@group(1) @binding(0) var<storage, read> Output: array<f32>;
@group(2) @binding(0) var Scratch: texture_storage_2d<rgba16float, write>;
@compute @workgroup_size(1) fn step() { textureStore(Scratch, vec2i(0), vec4f(Output[0])); }
";

fn lower(body: &str) -> Result<Bundle, String> {
    let dir = tempfile::tempdir().unwrap();
    fs::write(dir.path().join("step.wgsl"), WGSL).unwrap();
    fs::write(dir.path().join("frame.wgsl"), FRAME).unwrap();
    let text =
        format!("{HEADER}\nschedule Main {{ table(Output, row: Cell, capacity: 1)\n{body}\n}}");
    let src = Graph::text(
        &Path::new(env!("CARGO_MANIFEST_DIR")).join("../.."),
        &dir.path().join("main.loft"),
        &text,
    );
    let (program, _, compiled) =
        loft_passes::compile(&src, &[]).map_err(|diag| diag.render(&src))?;
    bundle::lower(&program, &compiled, (1, 1), |_, _| vec![0; 256])
}

fn verify(bundle: &Bundle, repeat: u32, body_sizes: &[usize]) {
    let exec = Execution::read(bundle.tables.iter().find(|t| t.id == DESCRIPTOR).unwrap()).unwrap();
    let mut next = 0;
    let mut expected_ranges = 0;
    assert_eq!(bundle.passes.len(), body_sizes.len());
    for (wave, (outer, &size)) in bundle.passes.iter().zip(body_sizes).enumerate() {
        let mut check = |pass: &PassDecl| {
            assert_eq!(pass.id.0, next);
            assert_eq!(usize::from(pass.wave), wave);
            next += 1;
        };
        check(outer);
        let leaves = match &outer.run {
            PassRun::PassLoop {
                max_iters,
                cond_buf,
                body,
            } => {
                assert_eq!(*max_iters, repeat);
                assert!(cond_buf.is_none() && outer.bindings.is_empty());
                assert_eq!(body.len(), size);
                for child in body.iter() {
                    check(child);
                }
                body.as_ref()
            }
            PassRun::Compute { .. } => {
                assert!(repeat == 1 || size == 0);
                std::slice::from_ref(outer)
            }
            PassRun::ComputeFusedTicks { .. }
            | PassRun::RenderBundle { .. }
            | PassRun::GenerateMips { .. }
            | PassRun::ComputeNonDetTicks { .. } => panic!("expected compute"),
        };
        for pass in leaves {
            let PassRun::Compute { module, entry, .. } = &pass.run else {
                panic!("expected compute leaf")
            };
            // A valid module id alone missed the writer renaming the built-in
            // identifier "step" while the pass still requested "step".
            let blob = bundle.modules.iter().find(|m| m.id == *module).unwrap();
            let wgsl = std::str::from_utf8(&blob.bytes).unwrap();
            let ir = naga::front::wgsl::parse_str(wgsl).unwrap();
            assert!(ir.entry_points.iter().any(|ep| {
                ep.stage == naga::ShaderStage::Compute && ep.name == *entry
            }), "unresolved compute entry {entry}");
            for binding in pass.bindings.iter().filter(|b| {
                matches!(
                    b.access,
                    loft_ir::BindAccess::ReadStorage | loft_ir::BindAccess::ReadWriteStorage
                )
            }) {
                let table = &bundle.tables[binding.resource.0 as usize];
                assert_eq!(table.id, binding.resource);
                let range = exec
                    .ranges
                    .iter()
                    .find(|r| (r.pass, r.group, r.slot) == (pass.id, binding.group, binding.slot))
                    .unwrap();
                assert_eq!(
                    (range.offset, range.size),
                    (0, u64::from(table.stride_bytes) * u64::from(table.capacity))
                );
                expected_ranges += 1;
            }
        }
    }
    assert_eq!(exec.ranges.len(), expected_ranges);
}

#[test]
fn repeat_lowers_across_compute_and_frame_paths() {
    for n in [1, 2, 3, 4000] {
        let raw = format!(
            r#"pass step writes [Output] {{ dispatch("step.wgsl", "step", 1, repeat: {n}) }}"#
        );
        let frame = format!(
            r#"pass paint reads [Output] writes [Scratch] {{ dispatch("frame.wgsl", "step", Scratch, repeat: {n}) }}"#
        );
        let typed = format!(
            "pass bump writes [Output] {{ compute(entry: increment, extent: 1, dst: Output, fixed_scale: 256, repeat: {n}) }}"
        );
        let tail = r#"pass done writes [Output] { dispatch("step.wgsl", "step", 1) }"#;
        let typed_slots = if n == 1 { vec![1; 3] } else { vec![3] };
        let mut slots = typed_slots.clone();
        slots.extend([1, 0]);
        verify(
            &lower(&format!("{typed}\n{raw}\n{tail}")).unwrap(),
            n,
            &slots,
        );
        let mut slots = typed_slots;
        slots.extend([1, 1, 0]);
        verify(
            &lower(&format!("{typed}\n{raw}\n{frame}\n{tail}")).unwrap(),
            n,
            &slots,
        );
    }
}

#[test]
fn invalid_repeat_is_rejected() {
    for n in ["0", "2000000", "1.5", "true"] {
        for pass in [
            format!(
                r#"pass bad writes [Output] {{ dispatch("step.wgsl", "step", 1, repeat: {n}) }}"#
            ),
            format!(
                r#"pass bad reads [Output] writes [Scratch] {{ dispatch("frame.wgsl", "step", Scratch, repeat: {n}) }}"#
            ),
            format!(
                "pass bad writes [Output] {{ compute(entry: increment, extent: 1, dst: Output, fixed_scale: 256, repeat: {n}) }}"
            ),
        ] {
            assert!(
                lower(&pass).unwrap_err().contains("invalid compute repeat"),
                "{pass}"
            );
        }
    }
}

#[test]
fn multi_pass_for_loop_lowers_to_single_pass_loop() {
    let body = r#"
pass coupled writes [Output] {
  for _ in 0..4000 {
    dispatch("step.wgsl", "step", 1)
    dispatch("step.wgsl", "step", 1)
    dispatch("step.wgsl", "step", 1)
    dispatch("step.wgsl", "step", 1)
  }
}
"#;
    verify(&lower(body).unwrap(), 4000, &[4]);
}
