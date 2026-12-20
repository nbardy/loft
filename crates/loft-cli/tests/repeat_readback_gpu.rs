use loft_ir::{DepthConvention, GpuFeatures, HostCaps, PassId, PassRun, execution::DESCRIPTOR};
use loft_native::{Gpu, Loaded};
use loft_passes::{bundle, source::Graph};
use loft_runner::{Runner, frame::FrameOptions};
use std::{fs, path::Path, sync::Arc};

const SHADER: &str = r"
@group(2) @binding(0) var<storage, read_write> State: array<f32>;
@group(2) @binding(1) var<storage, read_write> Trace: array<f32>;

@compute @workgroup_size(1) fn step() {
    let i = u32(State[2]);
    let src = i % 2u;
    let dst = 1u - src;
    let next = State[src] + f32(i % 7u + 1u);
    State[dst] = next;
    State[2] = f32(i + 1u);
    Trace[i] = next;
}
";

#[test]
fn repeat_matches_unrolled_ping_pong_with_one_timestamp_pair() {
    let root = Path::new(env!("CARGO_MANIFEST_DIR")).join("../..");
    let dir = tempfile::tempdir().unwrap();
    fs::write(dir.path().join("step.wgsl"), SHADER).unwrap();
    let gpu = loft_native::gpu().unwrap();
    assert!(gpu.timestamps, "the M1 gate requires GPU timestamps");
    eprintln!("repeat readback adapter: {}", gpu.adapter);

    for n in [1, 2, 3, 4000_u16] {
        let text = format!(
            r#"
struct Word {{ value: f }}
schedule Main {{
    table(State, row: Word, capacity: 3)
    table(Trace, row: Word, capacity: {n})
    pass step writes [State, Trace] {{ dispatch("step.wgsl", "step", 1, repeat: {n}) }}
}}
"#
        );
        let src = Graph::text(&root, &dir.path().join("scene.loft"), &text);
        let (program, _, compiled) =
            loft_passes::compile(&src, &[]).unwrap_or_else(|d| panic!("{}", d.render(&src)));
        let repeated = Loaded::for_schedule(&gpu, &program, (1, 1)).unwrap();
        let timing = repeated
            .profile_frames(&gpu, [0.0], false)
            .unwrap()
            .pop()
            .unwrap();
        assert_eq!(timing.timestamp_required, [true]);
        assert_eq!(timing.ticks.len(), 2);
        assert_eq!(timing.commands, u32::from(n));

        let mut expanded =
            bundle::lower(&program, &compiled, (1, 1), |_, _| unreachable!()).unwrap();
        let leaf = match &expanded.passes[0].run {
            PassRun::PassLoop { body, .. } => body[0].clone(),
            PassRun::Compute { .. } => expanded.passes[0].clone(),
            PassRun::ComputeFusedTicks { .. }
            | PassRun::RenderBundle { .. }
            | PassRun::GenerateMips { .. }
            | PassRun::ComputeNonDetTicks { .. } => panic!("expected a compute dispatch"),
        };
        // Independent passes in distinct waves provide the explicit unrolled reference.
        expanded.passes = (0..n)
            .map(|wave| {
                let mut pass = leaf.clone();
                (pass.id, pass.wave) = (PassId(u32::from(wave)), wave);
                pass
            })
            .collect();
        expanded.tables.retain(|table| table.id != DESCRIPTOR);
        let mut runner = attach(&gpu);
        let id = runner.load_bundle(&expanded).unwrap();
        // wgpu 30 on Metal can reserve a body and a pre-pass command buffer
        // per wave, with a limit of 4096 outstanding. Submit the independent
        // reference in order on the same tables. The repeated pass stays whole.
        let mut stages = Vec::new();
        for start in (0..n).step_by(1024) {
            let end = n.min(start.saturating_add(1024));
            let omit: Vec<_> = (0..start).chain(end..n).collect();
            let mut enc = gpu.device.create_command_encoder(&Default::default());
            let options = FrameOptions { omit_waves: &omit, ..Default::default() };
            let report = runner.encode_compute(id, &mut enc, 0.0, options).unwrap();
            assert_eq!(report.commands, u32::from(end - start));
            stages.extend(report.stages);
            gpu.queue.submit([enc.finish()]);
        }
        assert!(stages.into_iter().eq((0..n).map(|wave| wave.to_string())));

        for name in ["State", "Trace"] {
            let table = runner
                .export_buffer(id, compiled.compute.tables[name])
                .unwrap();
            let expected = loft_runner::read_buffer(&gpu.device, &gpu.queue, &table).unwrap();
            assert_eq!(repeated.read_table_bytes(&gpu, name).unwrap(), expected);
            let actual: Vec<_> = repeated
                .read_table_f32(&gpu, name)
                .unwrap()
                .into_iter()
                .flat_map(f32::to_le_bytes)
                .collect();
            assert_eq!(actual, expected);
        }
        let expected: Vec<_> = (0..n)
            .scan(0.0, |sum, i| {
                *sum += f32::from(i % 7 + 1);
                Some(*sum)
            })
            .collect();
        assert_eq!(repeated.read_table_f32(&gpu, "Trace").unwrap(), expected);
    }
}

fn attach(gpu: &Gpu) -> Runner {
    Runner::attach(
        Arc::new(gpu.device.clone()),
        Arc::new(gpu.queue.clone()),
        HostCaps {
            depth_convention: DepthConvention::StandardZeroToOne,
            msaa_samples: 1,
            features: GpuFeatures::empty(),
        },
    )
}
