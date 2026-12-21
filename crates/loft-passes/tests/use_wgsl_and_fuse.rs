// SPDX-License-Identifier: Apache-2.0
//! Wave 2B + Wave 3 CPU-only integration tests for `use wgsl`, `//@import`, `with` substitution,
//! `override` specialization, `naga::compact` DCE, explicit binding aliases, `fuse` DAG lowering,
//! and `--no-fuse` (`with_no_fuse`) A/B split.

use loft_ir::Code;
use loft_passes::{
    bundle,
    naga_fuse::with_no_fuse,
    program::{AuthoredPass, AuthoredRun, FrameView, Pass},
    source::Graph,
};
use std::{collections::BTreeSet, path::{Path, PathBuf}};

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

fn compile_inline(text: &str, assets: &[(&str, &str)]) -> (Graph, loft_passes::program::Program, loft_passes::Compiled) {
    let dir = tempfile::tempdir_in(workspace_root()).expect("tempdir");
    for &(name, body) in assets {
        std::fs::write(dir.path().join(name), body).expect("write inline asset");
    }
    let entry = dir.path().join("inline_wave3_test.loft");
    std::fs::write(&entry, text).expect("write inline scene");
    let src = Graph::file(&entry, "").expect("load inline scene");
    let (program, _, compiled) = loft_passes::compile(&src, &[])
        .unwrap_or_else(|d| panic!("compile failed:\n{}", d.render(&src)));
    (src, program, compiled)
}

#[test]
fn use_wgsl_import_with_substitution_override_and_compact_dce() {
    let entry_wgsl = r#"
//@import "default_curve.wgsl" as curve
override SCALE: f32 = 1.0;

struct Row {
    val: vec4f,
}

@group(1) @binding(0) var<storage, read> UsedBuf: array<Row>;
@group(1) @binding(1) var<storage, read> DeadUnusedBuf: array<Row>;
@group(2) @binding(0) var<storage, read_write> OutBuf: array<Row>;

@compute @workgroup_size(64)
fn main(@builtin(global_invocation_id) gid: vec3u) {
    let i = gid.x;
    if i >= arrayLength(&OutBuf) || i >= arrayLength(&UsedBuf) { return; }
    OutBuf[i] = Row(vec4f(curve::apply(UsedBuf[i].val.rgb) * SCALE, 1.0));
}
"#;
    let default_curve = "fn apply(c: vec3f) -> vec3f { return c * 0.5; }";
    let tier_curve = "fn apply(c: vec3f) -> vec3f { return c * 3.0; }";
    let scene = r#"
use wgsl "entry.wgsl" with curve = "tier_curve.wgsl" as fx override { SCALE: 2.5 }

struct Row {
    val: v4,
}

schedule Main {
    table(UsedBuf, row: Row, capacity: 16)
    table(OutBuf, row: Row, capacity: 16)
    pass run reads [UsedBuf] writes [OutBuf] {
        dispatch(fx::main, 1)
    }
}
"#;
    let (_, program, compiled) = compile_inline(
        scene,
        &[
            ("entry.wgsl", entry_wgsl),
            ("default_curve.wgsl", default_curve),
            ("tier_curve.wgsl", tier_curve),
        ],
    );
    let _bundle = bundle::lower(&program, &compiled, (64, 64), |_, _| vec![0; 256])
        .expect("bundle lowering failed");
    assert_eq!(program.compute.bundle.passes.len(), 1);
    let wgsl = String::from_utf8_lossy(&program.compute.bundle.modules[0].bytes);
    assert!(wgsl.contains("2.5"), "missing override value 2.5:\n{wgsl}");
    assert!(wgsl.contains("3f") || wgsl.contains("3.0"), "missing tier_curve value 3:\n{wgsl}");
    assert!(!wgsl.contains("0.5"), "default_curve should have been replaced:\n{wgsl}");
    assert!(!wgsl.contains("DeadUnusedBuf"), "compact DCE must strip DeadUnusedBuf:\n{wgsl}");
}

#[test]
fn explicit_reads_writes_aliasing_user_target_and_color_hdr() {
    // Subtest A: User target & buffer aliasing in scenes/smoke_use_wgsl.loft.
    let smoke_path = workspace_root().join("scenes/smoke_use_wgsl.loft");
    let src = Graph::file(&smoke_path, "").expect("load smoke_use_wgsl.loft");
    let (program, _, compiled) = loft_passes::compile(&src, &[])
        .unwrap_or_else(|d| panic!("{}", d.render(&src)));
    let _bundle = bundle::lower(&program, &compiled, (64, 64), |_, _| vec![0; 256])
        .expect("smoke_use_wgsl bundle lower failed");
    assert_eq!(program.passes.len(), 3);
    let p0 = authored(&program.passes[0]);
    let p1 = authored(&program.passes[1]);
    let p2 = authored(&program.passes[2]);
    assert_eq!(p0.label, "fill_palette");
    assert_eq!(p1.label, "splat_preview");
    assert_eq!(p2.label, "present_preview");
    assert!(p0.named_bindings.iter().any(|(_, _, n)| n == "PaletteBuf"));
    assert!(p1.named_bindings.iter().any(|(_, _, n)| n == "PaletteBuf"));
    assert!(p1.named_bindings.iter().any(|(_, _, n)| n == "PreviewHdr"));
    assert!(p2.named_bindings.iter().any(|(_, _, n)| n == "PreviewHdr"));
    for m in &program.modules {
        assert!(!m.wgsl.contains("DeadUnusedBuf"), "module `{}` kept DeadUnusedBuf:\n{}", m.name, m.wgsl);
    }

    // Subtest B: ColorHdr stock store aliasing.
    let hdr_wgsl = r#"
@group(2) @binding(0) var MyHdrOut: texture_storage_2d<rgba16float, write>;
@group(1) @binding(0) var MyHdrIn: texture_2d<f32>;

@compute @workgroup_size(8, 8)
fn write_hdr(@builtin(global_invocation_id) gid: vec3u) {
    let dims = textureDimensions(MyHdrOut);
    if gid.x >= dims.x || gid.y >= dims.y { return; }
    textureStore(MyHdrOut, vec2i(gid.xy), vec4f(0.2, 0.4, 0.6, 1.0));
}

@vertex
fn vs(@builtin(vertex_index) i: u32) -> @builtin(position) vec4f {
    let uv = vec2f(f32((i << 1u) & 2u), f32(i & 2u));
    return vec4f(uv * 2.0 - 1.0, 0.0, 1.0);
}

@fragment
fn fs(@builtin(position) pos: vec4f) -> @location(0) vec4f {
    return textureLoad(MyHdrIn, vec2i(pos.xy), 0);
}
"#;
    let hdr_scene = r#"
use wgsl "hdr_alias.wgsl" as h

schedule Main {
    pass gen writes [ColorHdr as MyHdrOut] {
        dispatch(h::write_hdr, [8, 8, 1])
    }
    pass show reads [ColorHdr as MyHdrIn] writes [Swapchain] {
        draw(h::vs, h::fs, vertices: 3, cull: none)
    }
}
"#;
    let (_, hdr_program, hdr_compiled) = compile_inline(hdr_scene, &[("hdr_alias.wgsl", hdr_wgsl)]);
    let _hdr_bundle = bundle::lower(&hdr_program, &hdr_compiled, (64, 64), |_, _| vec![0; 256])
        .expect("ColorHdr alias bundle lower failed");
    assert_eq!(hdr_program.passes.len(), 2);
    assert!(authored(&hdr_program.passes[0]).bindings.iter().any(|(_, _, v)| *v == FrameView::HdrStore));
    assert!(authored(&hdr_program.passes[1]).bindings.iter().any(|(_, _, v)| *v == FrameView::HdrSample));
}

#[test]
fn fuse_dag_end_to_end_and_no_fuse_ab_split() {
    let path = workspace_root().join("scenes/smoke_fuse_dag.loft");
    let src = Graph::file(&path, "").expect("load smoke_fuse_dag.loft");

    // Fused path: 4 passes, only 2 transient `__fuse_*` textures allocated.
    let (fused_prog, _, fused_compiled) = with_no_fuse(false, || loft_passes::compile(&src, &[]))
        .unwrap_or_else(|d| panic!("fused compile failed:\n{}", d.render(&src)));
    assert_eq!(fused_prog.passes.len(), 4, "expected 4 fused passes: {:?}", fused_prog.passes);

    let p0 = authored(&fused_prog.passes[0]);
    let p1 = authored(&fused_prog.passes[1]);
    let p2 = authored(&fused_prog.passes[2]);
    let p3 = authored(&fused_prog.passes[3]);
    assert_eq!(p0.label, "render_beauty");
    assert!(matches!(&p0.run, AuthoredRun::Compute { .. }));

    let p1_wgsl = &fused_prog.modules[p1.module].wgsl;
    assert!(matches!(&p1.run, AuthoredRun::Compute { .. }));
    assert!(p1_wgsl.contains("exposure_stage(") && p1_wgsl.contains("grade_stage("), "{p1_wgsl}");
    assert!(p1.named_bindings.iter().any(|(_, _, n)| n.starts_with("__fuse_") && n.ends_with("_base")));

    assert!(matches!(&p2.run, AuthoredRun::Compute { .. }));
    assert!(p2.named_bindings.iter().any(|(_, _, n)| n.starts_with("__fuse_") && n.ends_with("_base")));
    assert!(p2.named_bindings.iter().any(|(_, _, n)| n.starts_with("__fuse_") && n.ends_with("_halo")));

    let p3_wgsl = &fused_prog.modules[p3.module].wgsl;
    assert!(matches!(&p3.run, AuthoredRun::FullScreen { targets: None, .. }));
    assert!(p3_wgsl.contains("lut_stage") && p3_wgsl.contains("optics_stage") && p3_wgsl.contains("@fragment"), "{p3_wgsl}");

    let _fused_bundle = bundle::lower(&fused_prog, &fused_compiled, (128, 128), |_, _| vec![0; 256])
        .expect("fused bundle lower failed");

    let fuse_targets: BTreeSet<&str> = fused_prog
        .passes
        .iter()
        .map(authored)
        .flat_map(|p| p.named_bindings.iter().map(|(_, _, n)| n.as_str()))
        .filter(|n| n.starts_with("__fuse_"))
        .collect();
    assert_eq!(fuse_targets.len(), 2, "only barrier wires should allocate transient targets: {fuse_targets:?}");
    assert!(fuse_targets.iter().any(|n| n.ends_with("_base")) && fuse_targets.iter().any(|n| n.ends_with("_halo")), "{fuse_targets:?}");

    // Unfused A/B path: 7 passes (`render_beauty` + 6 unfused stages), pass 6 presents to Swapchain.
    let (unfused_prog, _, unfused_compiled) = with_no_fuse(true, || loft_passes::compile(&src, &[]))
        .unwrap_or_else(|d| panic!("unfused compile failed:\n{}", d.render(&src)));
    assert_eq!(unfused_prog.passes.len(), 7, "expected 7 unfused passes: {:?}", unfused_prog.passes);
    assert!(unfused_prog.passes[6].presents());
    assert!(matches!(&authored(&unfused_prog.passes[6]).run, AuthoredRun::FullScreen { targets: None, .. }));
    let _unfused_bundle = bundle::lower(&unfused_prog, &unfused_compiled, (128, 128), |_, _| vec![0; 256])
        .expect("unfused bundle lower failed");
}

#[test]
fn fuse_compute_policy_on_swapchain_rejected_e520() {
    let stages = r#"
fn exposure_stage(p: vec4f) -> vec4f { return vec4f(p.rgb * 1.25, p.a); }
"#;
    let scene = r#"
use wgsl "stages.wgsl" as post
target Beauty: rgba16f view persistent

schedule Main {
    fuse @compute {
        Swapchain = Beauty |> post::exposure_stage
    }
}
"#;
    let dir = tempfile::tempdir_in(workspace_root()).expect("tempdir");
    std::fs::write(dir.path().join("stages.wgsl"), stages).expect("write stages");
    let entry = dir.path().join("fuse_bad_compute.loft");
    std::fs::write(&entry, scene).expect("write scene");
    let src = Graph::file(&entry, "").expect("load scene");
    let err = loft_passes::compile(&src, &[]).err().expect("fuse @compute writing Swapchain must fail E520");
    assert_eq!(err.code, Code::E520, "{err:?}");
    assert!(err.msg.contains("Swapchain") && err.msg.contains("fragment"), "{err:?}");
}

#[test]
fn fuse_over_color_hdr_stock_store() {
    let stages = r#"
@group(2) @binding(0) var HdrOut: texture_storage_2d<rgba16float, write>;

@compute @workgroup_size(8, 8)
fn gen_hdr(@builtin(global_invocation_id) gid: vec3u) {
    let dims = textureDimensions(HdrOut);
    if gid.x >= dims.x || gid.y >= dims.y { return; }
    textureStore(HdrOut, vec2i(gid.xy), vec4f(0.4, 0.5, 0.6, 1.0));
}

fn exposure_stage(p: vec4f) -> vec4f { return vec4f(p.rgb * 1.5, p.a); }
fn optics_stage(p: vec4f) -> vec4f { return vec4f(clamp(p.rgb, vec3f(0.0), vec3f(1.0)), 1.0); }
"#;
    let scene = r#"
use wgsl "hdr_stages.wgsl" as post

schedule Main {
    pass gen writes [ColorHdr as HdrOut] {
        dispatch(post::gen_hdr, [8, 8, 1])
    }
    fuse {
        Swapchain = ColorHdr |> post::exposure_stage |> post::optics_stage
    }
}
"#;
    let (_, program, compiled) = compile_inline(scene, &[("hdr_stages.wgsl", stages)]);
    assert_eq!(program.passes.len(), 2, "expected 2 passes: {:?}", program.passes);
    let fuse_pass = authored(&program.passes[1]);
    assert!(matches!(&fuse_pass.run, AuthoredRun::FullScreen { targets: None, .. }));
    assert!(fuse_pass.bindings.iter().any(|(_, _, v)| *v == FrameView::HdrSample));
    let wgsl = &program.modules[fuse_pass.module].wgsl;
    assert!(wgsl.contains("exposure_stage(") && wgsl.contains("optics_stage("), "{wgsl}");
    let _bundle = bundle::lower(&program, &compiled, (64, 64), |_, _| vec![0; 256])
        .expect("fuse over ColorHdr bundle lower failed");
}

#[test]
fn smoke_v2_ergonomics_compiles_and_lowers() {
    let path = workspace_root().join("scenes/smoke_v2_ergonomics.loft");
    let src = Graph::file(&path, "").expect("load smoke_v2_ergonomics.loft");
    let (program, _, compiled) = loft_passes::compile(&src, &[])
        .unwrap_or_else(|d| panic!("smoke_v2_ergonomics compile failed:\n{}", d.render(&src)));
    let _bundle = bundle::lower(&program, &compiled, (64, 64), |_, _| vec![0; 256])
        .expect("smoke_v2_ergonomics bundle lower failed");
}
