use std::{fs, path::Path, process::Command};

#[test]
fn cli_distinguishes_missing_input_and_failed_truth() {
    let root = Path::new(env!("CARGO_MANIFEST_DIR")).join("../..");
    let scratch = tempfile::TempDir::new().unwrap();
    let run = |args: &[&str]| {
        let output = Command::new(env!("CARGO_BIN_EXE_loft"))
            .current_dir(scratch.path()).args(args).output().unwrap();
        (output.status.code(), String::from_utf8_lossy(&output.stderr).into_owned())
    };
    assert_eq!(run(&["check", "absent.loft"]).0, Some(5));
    fs::copy(root.join("Cargo.toml"), scratch.path().join("Cargo.toml")).unwrap();
    for verdict in ["missed(1.0)", "unknown(MissingSurface)"] {
        fs::write(scratch.path().join("check.loft"), format!("space World
kind Data @World () {{}}
check result(h: Data) -> f {{ {verdict} }}
build {{ emit Data() }}
schedule Main {{ check(result) }}")).unwrap();
        let truth = run(&["check", "check.loft", "--t", "0.5"]);
        assert_eq!(truth.0, Some(2), "{verdict}: {truth:?}");
    }
}

#[test]
fn missing_timestamps_are_an_environment_failure() {
    assert_eq!(loft_cli::budget::timestamps(false).unwrap_err().exit().0, 6);
}

#[test]
fn nearest_rank_uses_the_lower_median_and_exact_p95_boundary() {
    let s = std::array::from_fn::<_, 21, _>(|i| (i + 1) as f64);
    assert_eq!((loft_cli::percentile_nearest_rank(&s[..20], 0.5), loft_cli::percentile_nearest_rank(&s[..20], 0.95), loft_cli::percentile_nearest_rank(&s, 0.95)), (10.0, 19.0, 20.0));
    assert_eq!((loft_cli::percentile_nearest_rank(&s, 0.0), loft_cli::percentile_nearest_rank(&s, 1.0), loft_cli::percentile_nearest_rank(&s[..1], 0.95)), (1.0, 21.0, 1.0));
}

#[test]
fn authored_verdicts_require_a_record_and_finite_evidence() {
    use loft_ir::Verdict;
    use loft_passes::program::MotionSample;
    let fixture = Path::new(concat!(env!("CARGO_MANIFEST_DIR"), "/../../tests/fixtures/pin-drift.loft"));
    let src = loft_cli::sources(fixture).unwrap();
    let (program, _, _) = loft_passes::compile(&src, &[]).unwrap();
    let check_name = &program.dispatches[0].checks[0];
    let kind_name = program.dispatches[0].input.view(&program.kinds).unwrap().0.to_owned();
    assert!(matches!(loft_cli::check_records(&program, &[])[0].1, Verdict::Unknown { .. }));
    for r in [[0.0, 0.0], [1.0, f32::NAN], [3.0, 0.0]] {
        let s = [MotionSample { kind: kind_name.clone(), fields: vec![], checks: vec![(check_name.clone(), vec![r])] }];
        assert!(matches!(loft_cli::check_records(&program, &s)[0].1, Verdict::Unknown { .. }));
    }
    let missed = [MotionSample { kind: kind_name.clone(), fields: vec![], checks: vec![(check_name.clone(), vec![[2.0, 1.0]])] }];
    let held = [MotionSample { kind: kind_name, fields: vec![], checks: vec![(check_name.clone(), vec![[1.0, 1.0]])] }];
    assert!(matches!(loft_cli::check_records(&program, &missed)[0].1, Verdict::Missed { .. }));
    assert!(matches!(loft_cli::check_records(&program, &held)[0].1, Verdict::Held { .. }));
}

#[test]
fn fake_foot_20mm() {
    let fixture = concat!(env!("CARGO_MANIFEST_DIR"), "/../../tests/fixtures/pin-drift.loft");
    let run = |drift: &str| Command::new(env!("CARGO_BIN_EXE_loft")).args(["check", fixture, "--set", &format!("drift_m={drift}")]).output().unwrap().status.code();
    assert_eq!(run("0"), Some(0));
    assert_eq!(run("0.020"), Some(2));
}

#[test]
fn still_accepts_diagnostic_aov() {
    let missing = "definitely-absent-scene-for-aov-check.loft";
    let ok = Command::new(env!("CARGO_BIN_EXE_loft")).args(["render", missing, "--out", "out.png", "--aov", "lipschitz_ratio"]).output().unwrap();
    let ok_err = String::from_utf8_lossy(&ok.stderr);
    assert!(ok_err.contains(missing) && !ok_err.to_ascii_lowercase().contains("aov"), "{ok_err}");
    let bad = Command::new(env!("CARGO_BIN_EXE_loft")).args(["render", missing, "--out", "out.png", "--aov", "bogus_aov"]).output().unwrap();
    assert_eq!(bad.status.code(), Some(5));
}
