use std::{path::Path, process::Command};

#[test]
fn all_help_forms_print_usage_and_succeed() {
    for args in [&[][..], &["--help"], &["-h"], &["help"]] {
        let out = Command::new(env!("CARGO_BIN_EXE_loft-tools")).args(args).output().unwrap();
        assert!(out.status.success());
        assert!(out.stderr.is_empty());
        let usage = String::from_utf8(out.stdout).unwrap();
        for cmd in ["run", "inspect", "slice", "diff", "serve", "help"] {
            assert!(usage.contains(&format!("loft-tools {cmd}")), "{usage}");
        }
    }
}

#[test]
fn inspect_emits_the_same_bound_warning_on_stderr_and_in_json() {
    let dir = tempfile::tempdir().unwrap();
    let scene = Path::new(env!("CARGO_MANIFEST_DIR")).join("tests/fixtures/lookdev.loft");
    let out = Command::new(env!("CARGO_BIN_EXE_loft-tools")).current_dir(dir.path())
        .arg("inspect").arg(scene).arg("--json").output().unwrap();
    let stderr = String::from_utf8(out.stderr).unwrap();
    assert!(out.status.success(), "{stderr}");
    let metrics: serde_json::Value = serde_json::from_slice(&out.stdout).unwrap();
    assert_eq!(metrics["global_l_max"], 16.0);
    let warning = metrics["warnings"][0].as_str().unwrap();
    assert!(warning.contains("16.0") && warning.contains("vol_build_custom"));
    assert!(stderr.lines().any(|line| line == format!("warning: {warning}")));
}

#[test]
fn cached_steps_replay_warnings_and_keep_them_in_the_report() {
    let dir = tempfile::tempdir().unwrap();
    let graph = dir.path().join("graph.json");
    let scene = Path::new(env!("CARGO_MANIFEST_DIR")).join("tests/fixtures/lookdev.loft");
    let spec = serde_json::json!({
        "scene": scene, "out_dir": dir.path(),
        "steps": [{ "id": "bounds", "tool": "inspect", "cache": true }]
    });
    std::fs::write(&graph, spec.to_string()).unwrap();
    for status in ["ok", "cached"] {
        let out = Command::new(env!("CARGO_BIN_EXE_loft-tools")).arg("run").arg(&graph).output().unwrap();
        let stderr = String::from_utf8(out.stderr).unwrap();
        assert!(out.status.success(), "{stderr}");
        let report: serde_json::Value = serde_json::from_slice(&std::fs::read(dir.path().join("report.json")).unwrap()).unwrap();
        let step = &report["steps"][0];
        assert_eq!(step["status"], status);
        let warning = step["metrics"]["warnings"][0].as_str().unwrap();
        assert!(stderr.lines().any(|line| line == format!("warning: {warning}")));
    }
}
