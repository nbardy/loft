use serde_json::Value;
use std::{
    fs,
    path::Path,
    process::{Command, Output},
};

const ROOT: &str = concat!(env!("CARGO_MANIFEST_DIR"), "/../..");

fn run(cwd: &Path, args: &[&str]) -> Output {
    Command::new(env!("CARGO_BIN_EXE_loft"))
        .current_dir(cwd)
        .args(args)
        .output()
        .unwrap()
}

#[test]
fn loft_spec_tokens_within_1000_budget_and_core_contents() {
    let root = Path::new(ROOT);
    let out = run(root, &["spec", "--tokens", "--json"]);
    assert!(out.status.success(), "stderr={}", String::from_utf8_lossy(&out.stderr));
    let doc: Value = serde_json::from_slice(&out.stdout).expect("valid JSON from loft spec --tokens --json");
    assert_eq!(doc["budget_tokens"], 1000);
    assert_eq!(doc["all_within_budget"], true);
    let cards = doc["cards"].as_array().expect("cards array");
    assert_eq!(cards.len(), 8, "expected core + 7 topic cards");
    let expected_topics = ["core", "schedule", "lighting", "sdf", "materials", "audio", "neural", "cli"];
    for topic in expected_topics {
        let card = cards.iter().find(|c| c["topic"] == topic).unwrap_or_else(|| panic!("missing topic {topic}"));
        let tokens = card["tokens"].as_u64().unwrap();
        assert!(tokens <= 1000, "spec card {topic} exceeded 1000 tokens: {tokens}");
        assert_eq!(card["within_budget"], true);
    }

    // Text mode `loft spec --tokens` succeeds and prints core + all 7 cards
    let text_tok = run(root, &["spec", "--tokens"]);
    assert!(text_tok.status.success());
    let text_stdout = String::from_utf8(text_tok.stdout).unwrap();
    for topic in expected_topics {
        assert!(text_stdout.contains(topic), "missing {topic} in loft spec --tokens");
    }

    // Core card contains required ttys010 essentials
    let core_out = run(root, &["spec", "core"]);
    assert!(core_out.status.success());
    let core_md = String::from_utf8(core_out.stdout).unwrap();
    for needle in ["orbit(", "t = 0", "use self::", "Lipschitz", "Exit:"] {
        assert!(core_md.contains(needle), "core.md missing required content: {needle}");
    }
}

#[test]
fn loft_check_json_schema_ttys010_diagnostics_and_backward_compat() {
    let root = Path::new(ROOT);
    let scratch = tempfile::tempdir().unwrap();
    fs::write(
        scratch.path().join("prop.loft"),
        r"
pub kind SiblingOrb @World (at: p3@World, r: m > 0m = 0.4m) {
    trace(p) = sphere(p - at, r)
    material(p, n) = lambert([0.7, 0.5, 0.3])
}
",
    )
    .unwrap();
    let scene_path = scratch.path().join("scene.loft");
    fs::write(
        &scene_path,
        r"
use self::prop::{SiblingOrb}
use stdlib::integrators::direct::{sun_sky}
space World

param gain: f = 1.0 in 0.0..4.0

kind HighLip @World (at: p3@World) {
    trace(p) = sphere(p - at, 0.35m) * 6.0
    material(p, n) = lambert([0.3, 0.6, 0.8])
}

law frozen_orbit(h: SiblingOrb, dt: s) writes h.{r} {
    h.r = h.r + 0.0m
}

fn harsh_sky(d: d3@World, sun: d3@World) -> rgb {
    let _ = sun
    if d.y < 0.0 { return rgb(0.1, 0.1, 0.1) }
    return rgb(0.4, 0.6, 0.9)
}

build {
    emit SiblingOrb(at: [-0.8, 0.0, 0.0]@World)
    emit HighLip(at: [0.8, 0.0, 0.0]@World)
}

schedule Main {
    orbit(at: [0, 0, 0]@World, radius: 4m, fov: 40deg)
    cull_indirect(SiblingOrb, HighLip)
    render_bundle(Vis64) { draw_indirect(SiblingOrb, HighLip) }
    tile_classify(Vis64, tile: 8)
    shade_tiles(Vis64, light: sun_sky, sun: [0.5, 0.75, 0.35])
    tonemap_aces(ColorHdr, sky: harsh_sky)
}
",
    )
    .unwrap();

    // 1. Structured `loft check --json --offline`
    let json_out = run(root, &["check", scene_path.to_str().unwrap(), "--json", "--offline"]);
    assert!(
        json_out.status.success(),
        "loft check --json failed: stdout={} stderr={}",
        String::from_utf8_lossy(&json_out.stdout),
        String::from_utf8_lossy(&json_out.stderr)
    );
    let doc: Value = serde_json::from_slice(&json_out.stdout).expect("valid loft check --json output");
    assert_eq!(doc["ok"], true);
    assert_eq!(doc["exit_code"], 0);
    assert!(doc["elapsed_ms"].as_f64().is_some());

    // L0 static: modules, structured passes, diagnostics
    let l0 = &doc["l0_static"];
    assert!(l0["modules"].as_u64().unwrap() > 0);
    let passes = l0["passes"].as_array().expect("l0_static.passes array");
    assert!(!passes.is_empty());
    for pass in passes {
        assert!(pass["label"].is_string());
        assert!(pass["kind"].is_string());
        assert!(pass["trigger"].is_string());
        assert!(pass["storage_buffers"].is_u64());
        assert!(pass["shmem_bytes"].is_u64());
        assert!(pass["det"].is_boolean());
    }
    let diags = l0["diagnostics"].as_array().expect("l0_static.diagnostics array");
    assert!(
        diags.iter().any(|d| d["code"] == "W_UNSCHEDULED_LAW"),
        "expected W_UNSCHEDULED_LAW in {diags:?}"
    );
    assert!(
        diags.iter().any(|d| d["code"] == "W_DISCONTINUOUS_SKY_HORIZON"),
        "expected W_DISCONTINUOUS_SKY_HORIZON in {diags:?}"
    );
    let lip_diag = diags
        .iter()
        .find(|d| d["code"] == "W_HIGH_LIPSCHITZ")
        .unwrap_or_else(|| panic!("expected W_HIGH_LIPSCHITZ in {diags:?}"));
    assert_eq!(lip_diag["kind"]["name"], "HighLip");
    assert!(
        !lip_diag["contributors"].as_array().unwrap().is_empty(),
        "expected sub-expression contributors in W_HIGH_LIPSCHITZ: {lip_diag:?}"
    );

    // L1 spatial: structured clean kind identities (not raw mangled name) + t=0 camera frustum coverage
    let l1 = &doc["l1_spatial"];
    let kinds = l1["kinds"].as_array().expect("l1_spatial.kinds array");
    let sib = kinds
        .iter()
        .find(|k| k["name"] == "SiblingOrb")
        .unwrap_or_else(|| panic!("expected clean name SiblingOrb in {kinds:?}"));
    assert!(sib["module"].is_string() && sib["symbol"].is_string());
    assert!(sib["bbox"].is_object() || sib["bbox"].is_array());
    assert!(sib["bbox_screen_frac"].as_f64().is_some());
    assert!(sib["clipped_edges"].is_array());

    let cam = &l1["camera"];
    assert!(cam["min_eye_dist_m"].as_f64().is_some(), "camera={cam:?}");
    assert!(cam["near_m"].as_f64().is_some(), "camera={cam:?}");
    assert!(cam["near_clip_risk"].is_boolean(), "camera={cam:?}");
    assert!(cam["bbox_screen_frac"].as_f64().is_some(), "camera={cam:?}");

    // 2. v1.5 text mode backward compatibility (no --json)
    let text_out = run(root, &["check", scene_path.to_str().unwrap(), "--offline"]);
    assert!(text_out.status.success());
    let stdout = String::from_utf8(text_out.stdout).unwrap();
    assert!(stdout.contains("kind ") && stdout.contains("modules ") && stdout.contains("passes ["));

    // 3. E602 duplicate --set rejected on CLI
    let dup_out = run(
        root,
        &["check", scene_path.to_str().unwrap(), "--offline", "--set", "gain=1.0", "--set", "gain=2.0"],
    );
    assert!(!dup_out.status.success());
    let dup_err = String::from_utf8_lossy(&dup_out.stderr);
    assert!(dup_err.contains("E602") && dup_err.contains("duplicate --set"), "stderr={dup_err}");

    // 4. Exit codes backward compatibility: compile error -> 1, usage/missing -> 5
    let bad_scene = scratch.path().join("bad.loft");
    fs::write(&bad_scene, "space World\nschedule Main { unknown_pass() }\n").unwrap();
    assert_eq!(run(root, &["check", bad_scene.to_str().unwrap(), "--offline"]).status.code(), Some(1));
    assert_eq!(run(root, &["check", "definitely_absent_scene.loft"]).status.code(), Some(5));
}
