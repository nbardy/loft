//! A clear on the second strip erases earlier pixels. Restarting the viewport
//! instead of scissoring it shifts every row after the first boundary.
use std::{fs, path::Path, process::Command};

#[test]
fn partial_last_band_preserves_previous_rows_and_global_coordinates() {
    let dir = tempfile::tempdir().unwrap();
    let root = Path::new(env!("CARGO_MANIFEST_DIR")).join("../..");
    fs::copy(root.join("Cargo.toml"), dir.path().join("Cargo.toml")).unwrap();
    fs::write(dir.path().join("test.loft"), r#"
schedule Main {
  pass picture reads [FrameUniform] writes [Swapchain] {
    draw("rows.wgsl", "quad", "rows", vertices: 3, cull: none)
  }
}
"#).unwrap();
    fs::write(dir.path().join("rows.wgsl"), r"
@vertex fn quad(@builtin(vertex_index) i:u32)->@builtin(position) vec4f {
  return vec4f(f32(i&1u)*4.-1.,f32((i>>1u)&1u)*4.-1.,0.,1.);
}
@fragment fn rows(@builtin(position) p:vec4f)->@location(0) vec4f {
  return vec4f(p.xy/16.,1.,1.);
}
").unwrap();
    let render = |args: &[&str], name: &str| {
        let out = Command::new(env!("CARGO_BIN_EXE_loft")).current_dir(dir.path())
            .args(["render", "test.loft", "--size", "13x11", "--out", name]).args(args).output().unwrap();
        assert!(out.status.success(), "{}", String::from_utf8_lossy(&out.stderr));
        loft_cli::read_png(&dir.path().join(name)).unwrap().1
    };
    let reference = render(&[], "reference.png");
    assert_ne!(reference[1], reference[13*10*4+1]);
    assert_eq!(reference, render(&["--band-rows", "4"], "bands.png"));
}
