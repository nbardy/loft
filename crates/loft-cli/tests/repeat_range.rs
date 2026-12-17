//! Repeating only the first stage, or ticking the whole frame, changes the accumulated sum.
use std::{fs, path::Path, process::Command};

#[test]
fn repeated_range_leaves_the_prefix_and_suffix_alone() {
    let dir = tempfile::tempdir().unwrap();
    let root = Path::new(env!("CARGO_MANIFEST_DIR")).join("../..");
    fs::copy(root.join("Cargo.toml"), dir.path().join("Cargo.toml")).unwrap();
    fs::write(dir.path().join("test.loft"), r#"
struct StateRow { value: v4 }
schedule Main {
  table(State, row: StateRow, capacity: 1)
  pass tick reads [FrameUniform] writes [State] { dispatch("step.wgsl", "tick", 1) }
  pass add_value reads [FrameUniform] writes [State] { dispatch("step.wgsl", "add_value", 1) }
  pass add_total reads [FrameUniform] writes [State] { dispatch("step.wgsl", "add_total", 1) }
  pass finish_frame reads [FrameUniform] writes [State] { dispatch("step.wgsl", "finish_frame", 1) }
  pass picture reads [FrameUniform, State] writes [Swapchain] {
    draw("show.wgsl", "quad", "result", vertices: 3, cull: none)
  }
}
"#).unwrap();
    fs::write(dir.path().join("step.wgsl"), r"
@group(1) @binding(0) var<storage, read_write> State: array<vec4f>;
@compute @workgroup_size(1) fn tick() { State[0].x += 1.; }
@compute @workgroup_size(1) fn add_value() { State[0].y += State[0].x; }
@compute @workgroup_size(1) fn add_total() { State[0].z += State[0].y; }
@compute @workgroup_size(1) fn finish_frame() { State[0].w += 1.; }
").unwrap();
    fs::write(dir.path().join("show.wgsl"), r"
@group(1) @binding(0) var<storage, read> State: array<vec4f>;
@vertex fn quad(@builtin(vertex_index) i:u32)->@builtin(position) vec4f {
  return vec4f(f32(i&1u)*4.-1.,f32((i>>1u)&1u)*4.-1.,0.,1.);
}
@fragment fn result()->@location(0) vec4f {
  return vec4f(select(vec3f(0.),vec3f(1.),State[0].xzw == vec3f(3.,30.,1.)),1.);
}
").unwrap();
    let run = |spec: &str| {
        Command::new(env!("CARGO_BIN_EXE_loft")).current_dir(dir.path())
            .args(["render", "test.loft", "--size", "4x4", "--preroll", "tick=2",
                   "--repeat", spec, "--out", "frame.png"]).output().unwrap()
    };
    // Three ticks in all. Four iterations sum 3 + 6 + 9 + 12. Finish once.
    let out = run("add_value..add_total=4");
    assert!(out.status.success(), "{}", String::from_utf8_lossy(&out.stderr));
    assert_eq!(loft_cli::read_png(&dir.path().join("frame.png")).unwrap().1, vec![255; 64]);
    for invalid in ["add_total..add_value=4", "tick..gone=4", "tick..add_total=0"] {
        let out = run(invalid);
        assert!(!out.status.success());
        assert!(String::from_utf8_lossy(&out.stderr).contains("--repeat"));
    }
}
