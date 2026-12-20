use loft_ir::{
    Code, PassRun, TableLifetime,
    execution::{Execution, PassTrigger},
};
use loft_passes::{BuildTarget, bundle, source::Graph};
use std::{fs, path::Path};

fn root() -> std::path::PathBuf {
    Path::new(env!("CARGO_MANIFEST_DIR")).join("../..")
}

fn compile_err(text: &str, overrides: &[(String, f64)]) -> loft_ir::Diag {
    let src = Graph::text(&root(), Path::new("scenes/exec_v4_test.loft"), text);
    match loft_passes::compile(&src, overrides) {
        Ok(_) => panic!("expected compile failure, but succeeded"),
        Err(d) => d,
    }
}

fn compile_and_prepare_with_files(
    text: &str,
    shaders: &[(&str, &str)],
    target: BuildTarget,
    det_only: bool,
) -> (loft_passes::program::Program, bundle::Prepared) {
    let dir = tempfile::tempdir().unwrap();
    for &(name, source) in shaders {
        fs::write(dir.path().join(name), source).unwrap();
    }
    let src = Graph::text(&root(), &dir.path().join("exec_v4_test.loft"), text);
    let (program, _, compiled) = loft_passes::compile_for_target(&src, &[], target, det_only)
        .unwrap_or_else(|d| panic!("{}", d.render(&src)));
    let params = bundle::parameters(&program, &compiled).unwrap();
    let opts = bundle::Options {
        target,
        det_only,
        ..Default::default()
    };
    let prepared = bundle::lower_program(&program, params, (64, 64), opts, |_, _| vec![0u8; 256])
        .unwrap_or_else(|e| panic!("bundle prepare failed: {e}"));
    (program, prepared)
}

fn compile_and_prepare(
    text: &str,
    target: BuildTarget,
    det_only: bool,
) -> (loft_passes::program::Program, bundle::Prepared) {
    compile_and_prepare_with_files(text, &[], target, det_only)
}

#[test]
fn d1_build_for_unroll_max_unroll_guard_and_bare_for_e520() {
    let (_program, prepared) = compile_and_prepare(
        r"
        space World
        struct Word { value: i }
        kernel bump(dst: [Word]) allow(atomics) { atomic_add(dst[0].value, 1) }
        schedule Main {
            table(Out, row: Word, capacity: 4)
            build for i in 0..3 {
                pass step writes [Out] {
                    compute(entry: bump, extent: 1, dst: Out)
                }
            }
            build for s in [2, 4] {
                pass scale writes [Out] {
                    compute(entry: bump, extent: s, dst: Out)
                }
            }
            build if 1 == 1 {
                pass kept writes [Out] {
                    compute(entry: bump, extent: 1, dst: Out)
                }
            } else {
                pass dropped writes [Out] {
                    compute(entry: bump, extent: 1, dst: Out)
                }
            }
        }
        ",
        BuildTarget::Portable,
        false,
    );
    assert_eq!(prepared.bundle.passes.len(), 6);
    let labels: Vec<&str> = prepared.pass_labels.iter().map(|(_, s)| s.as_str()).collect();
    assert!(labels.contains(&"step__0"), "labels={labels:?}");
    assert!(labels.contains(&"step__1"), "labels={labels:?}");
    assert!(labels.contains(&"step__2"), "labels={labels:?}");
    assert!(labels.contains(&"scale__2"), "labels={labels:?}");
    assert!(labels.contains(&"scale__4"), "labels={labels:?}");
    assert!(labels.contains(&"kept"), "labels={labels:?}");
    assert!(!labels.contains(&"dropped"), "labels={labels:?}");

    // MAX_UNROLL guard (> 64 iterations rejected)
    let too_many = compile_err(
        r"
        space World
        struct Word { value: i }
        kernel bump(dst: [Word]) allow(atomics) { atomic_add(dst[0].value, 1) }
        schedule Main {
            table(Out, row: Word, capacity: 4)
            build for i in 0..65 {
                pass step writes [Out] {
                    compute(entry: bump, extent: 1, dst: Out)
                }
            }
        }
        ",
        &[],
    );
    assert!(
        too_many.msg.contains("64") || too_many.msg.to_ascii_lowercase().contains("unroll"),
        "unexpected MAX_UNROLL diagnostic: {:?}",
        too_many
    );

    // Bare `for` directly in schedule scope emits E520 steering to `build for` vs `repeat`
    let bare_for = compile_err(
        r"
        space World
        struct Word { value: i }
        kernel bump(dst: [Word]) allow(atomics) { atomic_add(dst[0].value, 1) }
        schedule Main {
            table(Out, row: Word, capacity: 4)
            for i in 0..3 {
                pass step writes [Out] {
                    compute(entry: bump, extent: 1, dst: Out)
                }
            }
        }
        ",
        &[],
    );
    assert_eq!(bare_for.code, Code::E520, "bare_for={bare_for:?}");
    let combined = format!("{} {}", bare_for.msg, bare_for.fix);
    assert!(combined.contains("build for") && combined.contains("repeat"), "bare_for={bare_for:?}");
}

#[test]
fn d1_repeat_ping_pong_triggers_and_persistent_target() {
    let persist_wgsl = r"
@vertex fn vs(@builtin(vertex_index) i: u32) -> @builtin(position) vec4f {
    let p = array(vec2f(-1.0, -1.0), vec2f(3.0, -1.0), vec2f(-1.0, 3.0));
    return vec4f(p[i], 0.5, 1.0);
}
@group(1) @binding(0) var Accum: texture_2d<f32>;
@fragment fn display(@builtin(position) p: vec4f) -> @location(0) vec4f {
    return textureLoad(Accum, vec2i(p.xy), 0);
}
";
    let (_program, prepared) = compile_and_prepare_with_files(
        r#"
        space World
        param gain: f = 1.0 in 0.0..4.0
        struct Word { value: i }
        kernel init_k(dst: [Word]) allow(atomics) { atomic_add(dst[0].value, 1) }
        kernel copy_k(src: [Word], dst: [Word]) allow(atomics) { atomic_add(dst[0].value, src[0].value) }
        target Accum: rgba16f view persistent(reset: cut)
        schedule Main {
            orbit(at: [0, 0, 0]@World, radius: 4m, fov: 40deg)
            table(Ping, row: Word, capacity: 4, lifetime: ping_pong)
            pass init_once on load writes [Ping] {
                compute(entry: init_k, extent: 1, dst: Ping)
            }
            pass on_gain on dirty(gain) writes [Ping] {
                compute(entry: init_k, extent: 1, dst: Ping)
            }
            pass periodic on every(4, phase: 1) writes [Ping] {
                compute(entry: init_k, extent: 1, dst: Ping)
            }
            repeat 4 as step {
                pass ping_step reads [Ping] writes [Ping] {
                    compute(entry: copy_k, extent: 1, src: Ping, dst: Ping)
                }
            }
            pass read_persist reads [Accum] writes [Swapchain] {
                draw("persist.wgsl", "vs", "display")
            }
        }
        "#,
        &[("persist.wgsl", persist_wgsl)],
        BuildTarget::Portable,
        false,
    );

    assert!(
        prepared.bundle.tables.iter().any(|t| t.lifetime == TableLifetime::PingPong),
        "expected PingPong table in bundle"
    );
    assert!(
        prepared.bundle.passes.iter().any(|p| matches!(p.run, PassRun::PassLoop { max_iters: 4, .. })),
        "expected PassRun::PassLoop with max_iters=4 in bundle"
    );
    let exec: Execution = prepared.execution().expect("valid Execution v4 descriptor");
    assert!(exec.triggers.iter().any(|t| matches!(t.trigger, PassTrigger::Load)), "missing Load trigger: {:?}", exec.triggers);
    assert!(exec.triggers.iter().any(|t| matches!(t.trigger, PassTrigger::Dirty { .. })), "missing Dirty trigger: {:?}", exec.triggers);
    assert!(
        exec.triggers.iter().any(|t| matches!(t.trigger, PassTrigger::Every { period: 4, phase: 1 })),
        "missing Every(4, phase: 1) trigger: {:?}",
        exec.triggers
    );
    assert!(
        exec.view_targets.iter().any(|vt| vt.persistent && vt.reset_on_cut),
        "missing persistent ViewTarget with reset_on_cut: {:?}",
        exec.view_targets
    );
}

#[test]
fn d2_tiers_mandatory_default_e504_nondet_and_view_lowering() {
    let scene = r"
        space World
        struct Word { value: i }
        kernel fast_k(src: [Word], dst: [Word]) allow(atomics) { atomic_add(dst[0].value, src[0].value + 2) }
        kernel port_k(src: [Word], dst: [Word]) allow(atomics) { atomic_add(dst[0].value, src[0].value + 1) }
        schedule Main {
            table(Src, row: Word, capacity: 16)
            table(Dst, row: Word, capacity: 16)
            pass tiered nondet(max_abs: 0.01, max_rel: 0.02, psnr_min: 38.0)
                reads [view(Src, 0, 16)]
                writes [view(Dst, 16, 16)]
            {
                tier requires(f16, subgroups, shmem: 32 KiB) {
                    compute(entry: fast_k, extent: 1, src: Src, dst: Dst)
                }
                tier default {
                    compute(entry: port_k, extent: 1, src: Src, dst: Dst)
                }
            }
        }
    ";

    // Portable fat bundle keeps both tiers in VariantGroup + ModuleCaps + PassDeterminism + BufferViews
    let (_, fat) = compile_and_prepare(scene, BuildTarget::Portable, false);
    let fat_exec = fat.execution().expect("valid fat Execution v4");
    assert_eq!(fat_exec.variant_groups.len(), 1, "variant_groups={:?}", fat_exec.variant_groups);
    assert_eq!(fat_exec.variant_groups[0].choices.len(), 2);
    assert!(fat_exec.determinism.iter().any(|d| !d.det && (d.psnr_min - 38.0).abs() < 1e-3));
    assert!(fat_exec.ranges.iter().any(|r| r.offset == 0 && r.size == 16), "ranges={:?}", fat_exec.ranges);
    assert!(fat_exec.ranges.iter().any(|r| r.offset == 16 && r.size == 16), "ranges={:?}", fat_exec.ranges);

    // WebGpuBaseline prunes down to the portable default tier
    let (_, baseline) = compile_and_prepare(scene, BuildTarget::WebGpuBaseline, false);
    let base_exec = baseline.execution().expect("valid baseline Execution v4");
    assert!(
        base_exec.variant_groups.iter().all(|g| g.choices.len() == 1 && g.choices[0].is_portable()),
        "expected baseline pruning to single portable choice: {:?}",
        base_exec.variant_groups
    );

    // Missing `tier default` is rejected with E520
    let no_default = compile_err(
        r"
        space World
        struct Word { value: i }
        kernel fast_k(dst: [Word]) allow(atomics) { atomic_add(dst[0].value, 1) }
        schedule Main {
            table(Buf, row: Word, capacity: 4)
            pass bad nondet writes [Buf] {
                tier requires(f16) {
                    compute(entry: fast_k, extent: 1, dst: Buf)
                }
            }
        }
        ",
        &[],
    );
    assert_eq!(no_default.code, Code::E520, "no_default={no_default:?}");

    // Det pass rejecting f16 and float32_atomics with E504
    for feat in ["f16", "float32_atomics"] {
        let diag = compile_err(
            &format!(
                r"
                space World
                struct Word {{ value: i }}
                kernel k(dst: [Word]) allow(atomics) {{ atomic_add(dst[0].value, 1) }}
                schedule Main {{
                    table(Buf, row: Word, capacity: 4)
                    pass det_bad writes [Buf] {{
                        tier requires({feat}) {{
                            compute(entry: k, extent: 1, dst: Buf)
                        }}
                        tier default {{
                            compute(entry: k, extent: 1, dst: Buf)
                        }}
                    }}
                }}
                "
            ),
            &[],
        );
        assert_eq!(diag.code, Code::E504, "feature {feat} must fail E504 in Det pass: {diag:?}");
    }
}

#[test]
fn d4_wave0_stride_diff_unused_hole_and_duplicate_set() {
    // 1. E602 duplicate --set in loft_passes::compile
    let dup = compile_err(
        r"
        space World
        param x: f = 1.0 in 0.0..10.0
        schedule Main { orbit(at: [0, 0, 0]@World, radius: 4m, fov: 40deg) }
        ",
        &[("x".into(), 2.0), ("x".into(), 3.0)],
    );
    assert_eq!(dup.code, Code::E602, "dup={dup:?}");

    // 2. E520 byte-stride diff (F48)
    let tmp = tempfile::tempdir().unwrap();
    let stride_wgsl = tmp.path().join("bad_stride.wgsl");
    fs::write(
        &stride_wgsl,
        r"
struct Row {
    a: f32,
    b: f32,
    c: f32,
    d: f32,
}
@group(1) @binding(0) var<storage, read_write> Out: array<Row>;
@compute @workgroup_size(1)
fn main(@builtin(global_invocation_id) id: vec3<u32>) {
    Out[id.x].a = 1.0;
}
",
    )
    .unwrap();
    let stride_scene = tmp.path().join("stride_scene.loft");
    fs::write(
        &stride_scene,
        r#"
space World
struct Row { a: f, b: f }
schedule Main {
    table(Out, row: Row, capacity: 4)
    pass bad_stride writes [Out] {
        dispatch("bad_stride.wgsl", "main", 1)
    }
}
"#,
    )
    .unwrap();
    let stride_src = Graph::file(&stride_scene, "").unwrap();
    let stride_err = loft_passes::compile(&stride_src, &[]).err().expect("expected stride mismatch");
    assert_eq!(stride_err.code, Code::E520, "stride_err={stride_err:?}");
    assert!(
        stride_err.msg.contains("E520_STRIDE_MISMATCH")
            && stride_err.msg.contains("wgsl_stride_bytes=16")
            && stride_err.msg.contains("loft_stride_bytes=8")
            && stride_err.msg.contains("delta_bytes=+8"),
        "stride_err={stride_err:?}"
    );

    // 3. E520 unused {{HOLE}} (F21)
    let hole_wgsl = tmp.path().join("hole_test.wgsl");
    fs::write(
        &hole_wgsl,
        r"
@vertex fn vs(@builtin(vertex_index) i: u32) -> @builtin(position) vec4f {
    let p = array(vec2f(-1.0, -1.0), vec2f(3.0, -1.0), vec2f(-1.0, 3.0));
    return vec4f(p[i], 0.5, 1.0);
}
@fragment
fn main(@builtin(position) pos: vec4<f32>) -> @location(0) vec4<f32> {
    let _p = pos;
    return vec4<f32>(0.2, 0.3, 0.4, 1.0);
}
",
    )
    .unwrap();
    let hole_scene = tmp.path().join("hole_scene.loft");
    fs::write(
        &hole_scene,
        r#"
space World
fn helper(d: d3@World) -> rgb = rgb(0.5)
target Out: rgba16f view
schedule Main {
    orbit(at: [0, 0, 0]@World, radius: 4m, fov: 40deg)
    pass bad_hole writes [Out] {
        draw("hole_test.wgsl", "vs", "main", nonexistent_hole: helper)
    }
}
"#,
    )
    .unwrap();
    let hole_src = Graph::file(&hole_scene, "").unwrap();
    let hole_err = loft_passes::compile(&hole_src, &[]).err().expect("expected unused hole error");
    assert_eq!(hole_err.code, Code::E520, "hole_err={hole_err:?}");
    assert!(
        hole_err.msg.contains("E520_UNUSED_HOLE") && hole_err.msg.contains("NONEXISTENT_HOLE"),
        "hole_err={hole_err:?}"
    );
}
