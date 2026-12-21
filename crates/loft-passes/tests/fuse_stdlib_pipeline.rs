// SPDX-License-Identifier: Apache-2.0
//! Wave 3 offline integration tests for stdlib `fuse { |> }` pipelines, meta-engines,
//! Serenity Cinema look-dev fusion, read-only storage table SSBO binding inside `fuse`,
//! and `wgsl-check --forbid-holes` validation of all v2.1 standalone WGSL modules.

use loft_ir::GpuFeatures;
use loft_passes::{
    Compiled,
    bundle,
    naga_fuse::with_no_fuse,
    naga_link::check_wgsl_file,
    program::{AuthoredPass, AuthoredRun, Pass, Program},
    source::Graph,
};
use std::path::{Path, PathBuf};

fn workspace_root() -> PathBuf {
    Path::new(env!("CARGO_MANIFEST_DIR")).join("../..")
}

fn authored(pass: &Pass) -> &AuthoredPass {
    match pass {
        Pass::Authored(a) => a,
        Pass::Vis(_) | Pass::Shadow(_) | Pass::Shade(_) | Pass::Path(_) => {
            panic!("expected Authored pass, got {pass:?}")
        }
    }
}

fn compile_ab(src: &Graph, size: (u32, u32)) -> ((Program, Compiled), (Program, Compiled)) {
    let (fused_prog, _, fused_compiled) = with_no_fuse(false, || loft_passes::compile(src, &[]))
        .unwrap_or_else(|d| panic!("fused compile failed:\n{}", d.render(src)));
    let _ = bundle::lower(&fused_prog, &fused_compiled, size, |_, _| vec![0; 256])
        .expect("fused bundle lower failed");

    let (unfused_prog, _, unfused_compiled) = with_no_fuse(true, || loft_passes::compile(src, &[]))
        .unwrap_or_else(|d| panic!("unfused compile failed:\n{}", d.render(src)));
    let _ = bundle::lower(&unfused_prog, &unfused_compiled, size, |_, _| vec![0; 256])
        .expect("unfused bundle lower failed");

    ((fused_prog, fused_compiled), (unfused_prog, unfused_compiled))
}

#[test]
fn smoke_fuse_dag_lowers_fused_vs_no_fuse() {
    let path = workspace_root().join("scenes/smoke_fuse_dag.loft");
    let src = Graph::file(&path, "").expect("load smoke_fuse_dag.loft");
    let ((fused, _), (unfused, _)) = compile_ab(&src, (128, 128));
    assert_eq!(fused.passes.len(), 4, "expected 4 fused passes: {:?}", fused.passes);
    assert_eq!(unfused.passes.len(), 7, "expected 7 unfused passes: {:?}", unfused.passes);
    assert!(fused.passes.len() < unfused.passes.len());
}

#[test]
fn stdlib_post_pipeline_fused_lowers_and_reduces_passes() {
    let path = workspace_root().join("scenes/smoke_fuse_post.loft");
    let src = Graph::file(&path, "").expect("load smoke_fuse_post.loft");
    let ((fused, _), (unfused, _)) = compile_ab(&src, (128, 128));
    assert_eq!(fused.passes.len(), 4, "expected 4 fused passes: {:?}", fused.passes);
    assert_eq!(unfused.passes.len(), 8, "expected 8 unfused passes: {:?}", unfused.passes);
    let tail = authored(&fused.passes[3]);
    assert!(matches!(&tail.run, AuthoredRun::FullScreen { targets: None, .. }));
    let tail_wgsl = &fused.modules[tail.module].wgsl;
    assert!(
        tail_wgsl.contains("stage_opendrt")
            && tail_wgsl.contains("stage_print_2383")
            && tail_wgsl.contains("stage_finish_swapchain"),
        "{tail_wgsl}"
    );
}

#[test]
fn serenity_cinema_fused_lowers_and_reduces_passes() {
    let path = workspace_root().join("scenes/serenity_studies/cinema_looks/cinema_fused.loft");
    let src = Graph::file(&path, "").expect("load cinema_fused.loft");
    let ((fused, _), (unfused, _)) = compile_ab(&src, (128, 128));
    assert_eq!(fused.passes.len(), 4, "expected 4 fused passes: {:?}", fused.passes);
    assert_eq!(unfused.passes.len(), 8, "expected 8 unfused passes: {:?}", unfused.passes);
    let tail = authored(&fused.passes[3]);
    assert!(matches!(&tail.run, AuthoredRun::FullScreen { targets: None, .. }));
    let tail_wgsl = &fused.modules[tail.module].wgsl;
    assert!(
        tail_wgsl.contains("stage_serenity_opendrt(")
            && tail_wgsl.contains("stage_nocturnal_terminator_look(")
            && tail_wgsl.contains("stage_serenity_finish("),
        "{tail_wgsl}"
    );
}

#[test]
fn stdlib_engines_fused_schedules_lower_cleanly() {
    let root = workspace_root();

    let preview_scene = r#"
use wgsl "smoke_fuse_dag_stages.wgsl" as gen
use stdlib::engines::film_readout_fused::{sensor_preview_fused}

target SensorSrc: rgba16f view

schedule Main {
    pass gen_src reads [FrameUniform] writes [SensorSrc as BeautyOut] {
        dispatch(gen::gen_beauty, SensorSrc)
    }
    sensor_preview_fused(SensorSrc)
}
"#;
    let preview_src = Graph::text(&root, Path::new("scenes/inline_sensor_preview_fused.loft"), preview_scene);
    let ((p_fused, _), (p_unfused, _)) = compile_ab(&preview_src, (64, 64));
    assert_eq!(p_fused.passes.len(), 3, "sensor_preview_fused expected 3 fused passes: {:?}", p_fused.passes);
    assert_eq!(p_unfused.passes.len(), 5, "sensor_preview_fused expected 5 unfused passes: {:?}", p_unfused.passes);
    assert!(p_fused.passes.len() < p_unfused.passes.len());

    let develop_scene = r#"
use wgsl "smoke_fuse_dag_stages.wgsl" as gen
use stdlib::engines::film_readout_fused::{sensor_develop_fused}

target SensorSrc: rgba16f view
target SensorOut: rgba16f view

schedule Main {
    pass gen_src reads [FrameUniform] writes [SensorSrc as BeautyOut] {
        dispatch(gen::gen_beauty, SensorSrc)
    }
    sensor_develop_fused(SensorSrc, SensorOut)
    fuse {
        Swapchain = SensorOut |> gen::optics_stage
    }
}
"#;
    let develop_src = Graph::text(&root, Path::new("scenes/inline_sensor_develop_fused.loft"), develop_scene);
    let ((d_fused, _), (d_unfused, _)) = compile_ab(&develop_src, (64, 64));
    assert_eq!(d_fused.passes.len(), 3, "sensor_develop_fused expected 3 fused passes: {:?}", d_fused.passes);
    assert_eq!(d_unfused.passes.len(), 5, "sensor_develop_fused expected 5 unfused passes: {:?}", d_unfused.passes);
    assert!(d_fused.passes.len() < d_unfused.passes.len());

    let forward_scene = r#"
use wgsl "smoke_fuse_dag_stages.wgsl" as gen
use stdlib::engines::forward_film_fused::{forward_film_fused}

target PlateA: rgba16f view msaa 4 persistent
target PlateB: rgba16f view msaa 4 persistent
target OutHdr: rgba16f view

schedule Main {
    forward_film_fused(PlateA, PlateB, OutHdr)
    fuse {
        Swapchain = OutHdr |> gen::optics_stage
    }
}
"#;
    let forward_src = Graph::text(&root, Path::new("scenes/inline_forward_film_fused.loft"), forward_scene);
    let ((f_fused, _), (f_unfused, _)) = compile_ab(&forward_src, (64, 64));
    assert_eq!(f_fused.passes.len(), 5, "forward_film_fused expected 5 fused passes: {:?}", f_fused.passes);
    assert_eq!(f_unfused.passes.len(), 7, "forward_film_fused expected 7 unfused passes: {:?}", f_unfused.passes);
    assert!(f_fused.passes.len() < f_unfused.passes.len());
}

#[test]
fn fuse_stage_reads_readonly_storage_table_lut3d() {
    let scene = r#"
use wgsl "../stdlib/post/stages_grade.wgsl" as grade
use wgsl "../stdlib/post/stages_lut3d.wgsl" as lut
use wgsl "../stdlib/post/stages_drt.wgsl" as drt

struct LutRow {
    packed: u,
}

target Beauty: rgba16f view persistent

schedule Main {
    table(Lut3dGrade, row: LutRow, capacity: 35937)
    fuse {
        Swapchain = Beauty |> grade::stage_exposure |> lut::stage_lut3d_table |> drt::stage_finish_swapchain
    }
}
"#;
    let src = Graph::text(&workspace_root(), Path::new("scenes/inline_lut3d_fuse.loft"), scene);
    let ((fused, _), (unfused, _)) = compile_ab(&src, (64, 64));

    assert_eq!(fused.passes.len(), 1, "expected 1 fused Swapchain pass: {:?}", fused.passes);
    let fp = authored(&fused.passes[0]);
    assert!(matches!(&fp.run, AuthoredRun::FullScreen { targets: None, .. }));
    assert!(
        fp.named_bindings.iter().any(|(_, _, n)| n == "Lut3dGrade"),
        "expected Lut3dGrade in fused named_bindings: {:?}",
        fp.named_bindings
    );
    let wgsl = &fused.modules[fp.module].wgsl;
    assert!(
        wgsl.contains("stage_exposure(")
            && wgsl.contains("stage_lut3d_table(")
            && wgsl.contains("stage_finish_swapchain("),
        "{wgsl}"
    );

    assert_eq!(unfused.passes.len(), 3, "expected 3 unfused passes: {:?}", unfused.passes);
    let lut_pass = authored(&unfused.passes[1]);
    assert!(
        lut_pass.named_bindings.iter().any(|(_, _, n)| n == "Lut3dGrade"),
        "expected Lut3dGrade in unfused LUT pass named_bindings: {:?}",
        lut_pass.named_bindings
    );
}

#[test]
fn all_v2_1_standalone_wgsl_pass_wgsl_check_forbid_holes() {
    let root = workspace_root();
    const STANDALONE_WGSL: &[&str] = &[
        "stdlib/core/frame_uniform.wgsl",
        "stdlib/post/stages_grade.wgsl",
        "stdlib/post/stages_halation.wgsl",
        "stdlib/post/stages_lut3d.wgsl",
        "stdlib/post/stages_drt.wgsl",
        "stdlib/engines/film_readout_stages.wgsl",
        "stdlib/engines/forward_film_stages.wgsl",
        "stdlib/lighting/xegtao.wgsl",
        "stdlib/lighting/froxel_resolve.wgsl",
        "stdlib/lighting/gtao_v2.wgsl",
        "scenes/serenity_studies/cinema_looks/serenity_fuse_stages.wgsl",
        "tests/gpu_fuse_parity.wgsl",
    ];
    let mut failures = Vec::new();
    for rel in STANDALONE_WGSL {
        let report = check_wgsl_file(&root.join(rel), GpuFeatures::empty(), true);
        if !report.ok {
            failures.push(format!("{rel}: {}", report.error.unwrap_or_default()));
        }
    }
    assert!(
        failures.is_empty(),
        "wgsl-check --forbid-holes failed for:\n{}",
        failures.join("\n")
    );
}
