use loft_passes::{compile, compile_snapshot, eval::RowVal, program::MotionSample, source::Graph};
use std::path::Path;

const LANES: [f32; 8] = [4.0, 0.75, 1.0, -2.0, 8.0, 0.75, 5.0, -6.0];

fn source() -> Graph {
    let root = Path::new(env!("CARGO_MANIFEST_DIR")).join("../..");
    Graph::text(&root, Path::new("vector_motion.loft"), r#"
space World
param gain: f = 0.25
fn live_gain() -> f = gain
kind State @World (guard: f = 7.0, value: v4) {}
law update(row: State, dt) writes row.{value} {
    row.value = v4(row.value.w, live_gain(), row.value.x, -row.value.y)
}
build {
    emit State(value: [1.0, 2.0, 3.0, 4.0])
    emit State(value: [5.0, 6.0, 7.0, 8.0])
}
schedule Main { run_laws(update) }
"#)
}

#[test]
fn packed_vector_motion_round_trips_bit_exactly() {
    let src = source();
    let (p, _, _) = compile(&src, &[]).unwrap_or_else(|d| panic!("{}", d.render(&src)));
    let step = &p.dispatches[0];
    assert_eq!(step.fields, [("value".to_owned(), 1, 4)]);
    assert!(p.modules[step.module].wgsl.contains("loft_params[3u].x"));
    let (kind, _, stride, initial) = step.input.view(&p.kinds).unwrap();
    let mut words = initial.to_vec();
    for (row, lanes) in words.chunks_exact_mut(stride as usize).zip(LANES.chunks_exact(4)) {
        row[1..5].copy_from_slice(lanes);
    }
    verify_snapshot(&src, &[MotionSample {
        kind: kind.to_owned(), fields: step.read_writes(words.chunks_exact(stride as usize)), checks: vec![],
    }]);
}

#[test]
fn gpu_vector_motion_reads_live_params_and_round_trips_bit_exactly() {
    let src = source();
    let (p, _, c) = compile(&src, &[]).unwrap_or_else(|d| panic!("{}", d.render(&src)));
    let word = c.prog().param_word("gain").unwrap();
    let g = loft_native::gpu().expect("motion readback needs a GPU");
    let samples = loft_native::sample_motion_with_params(&g, &p, 1.0 / 120.0, &[(word, 0.75)]).unwrap();
    verify_snapshot(&src, &samples);
}

fn verify_snapshot(src: &Graph, samples: &[MotionSample]) {
    let expected = LANES.map(f32::to_bits);
    assert!(samples[0].fields[0].1.iter().map(|x| x.to_bits()).eq(expected));
    let (_, _, snapshot) = compile_snapshot(src, &[], samples).unwrap_or_else(|d| panic!("{}", d.render(src)));
    let rows = &snapshot.tables[snapshot.prog().kind_index("State")];
    for (row, lanes) in rows.iter().zip(expected.chunks_exact(4)) {
        let [RowVal::F(guard), RowVal::V(value)] = row.as_slice() else { panic!("expected a scalar and vector row"); };
        assert_eq!(guard.to_bits(), 7.0_f32.to_bits());
        assert!(value.iter().map(|x| x.to_bits()).eq(lanes.iter().copied()));
    }
}
