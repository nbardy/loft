//! A browser uploads by numeric ID. The sidecar must describe the actual output file.
use loft_ir::{ImageFormat, PassRun};
use sha2::{Digest, Sha256};
use std::{fs, path::Path, process::Command};

#[test]
fn host_frame_and_depth_are_from_the_same_bundle() {
    let dir = tempfile::tempdir().unwrap();
    let bytes = dir.path().join("frame.loftb");
    let json = dir.path().join("frame.json");
    let output = Command::new(env!("CARGO_BIN_EXE_loft"))
        .current_dir(Path::new(env!("CARGO_MANIFEST_DIR")).join("../.."))
        .args(["build", "stdlib/engines/hermit.loft", "--set", "count=1", "--size", "320x200", "-o"])
        .arg(&bytes)
        .arg("--manifest")
        .arg(&json)
        .output()
        .unwrap();
    assert!(output.status.success(), "{}", String::from_utf8_lossy(&output.stderr));
    let plan: serde_json::Value = serde_json::from_slice(&fs::read(json).unwrap()).unwrap();
    let bundle = loft_runner::bundle::decode(&fs::read(bytes).unwrap()).unwrap();
    let frame = bundle.resources.frame.as_ref().unwrap();
    assert_eq!(plan["frame"]["main"], frame.main.0);
    // A view matrix only specifies a ray. An inspector also needs the
    // authored pivot distance along it for panning and orbiting.
    let target = plan["frame"]["target"].as_array().unwrap();
    assert_eq!(target.len(), 3);
    assert!((target[1].as_f64().unwrap() - 0.45).abs() < 1e-6);
    for (_, id) in &frame.variants {
        assert!(plan["frame"]["variants"].as_array().unwrap().iter().any(|v| *v == id.0));
    }
    for name in ["depth", "visibility"] {
        let image = bundle.resources.textures.iter().find(|t| plan["frame"][name] == t.table.0).unwrap();
        assert_eq!(image.extent, [320, 200, 1]);
        assert!(matches!((name, image.format),
            ("depth", ImageFormat::Depth32Float) | ("visibility", ImageFormat::Rg32Uint)));
    }
}

#[test]
fn portable_manifest_maps_the_resized_bundle() {
    let dir = tempfile::tempdir().unwrap();
    let bundle = dir.path().join("demo.loftb");
    let manifest = dir.path().join("demo.json");
    let output = Command::new(env!("CARGO_BIN_EXE_loft"))
        .current_dir(Path::new(env!("CARGO_MANIFEST_DIR")).join("../.."))
        .args([
            "build",
            "scenes/leafy_golem_hero/main.loft",
            "--size",
            "116x58",
            "-o",
        ])
        .arg(&bundle)
        .arg("--manifest")
        .arg(&manifest)
        .output()
        .unwrap();
    assert!(
        output.status.success(),
        "{}",
        String::from_utf8_lossy(&output.stderr)
    );
    let bytes = fs::read(bundle).unwrap();
    let plan: serde_json::Value = serde_json::from_slice(&fs::read(manifest).unwrap()).unwrap();
    let bundle = loft_runner::bundle::decode(&bytes).unwrap();
    assert!(plan.get("frame").is_none(), "an authored lens leaves the stock depth plane unwritten");
    assert_eq!(plan["sha256"], format!("{:x}", Sha256::digest(&bytes)));
    let id = |name: &str| plan["tables"][name].as_u64().unwrap() as u32;
    let table = bundle
        .tables
        .iter()
        .find(|table| table.id.0 == id("Vertices"))
        .unwrap();
    assert_eq!(table.capacity, 2_010_000);
    let image = bundle
        .resources
        .textures
        .iter()
        .find(|t| t.table.0 == id("SurfaceColor"))
        .unwrap();
    assert_eq!(image.extent, [232, 116, 1]);
    // The bundle includes the DfgLut load bake before the named frame passes.
    let shadow = bundle
        .passes
        .iter()
        .find(|pass| {
            matches!(
                &pass.run,
                PassRun::RenderBundle { depth: Some(depth), .. } if depth.table.0 == id("KeyDepth")
            )
        })
        .expect("draw writing KeyDepth");
    assert_eq!(plan["passes"][0]["name"], "dusk_shadows");
    assert_eq!(plan["passes"][0]["wave"], shadow.wave);
}
