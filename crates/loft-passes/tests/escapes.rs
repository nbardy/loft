use loft_ir::{BindAccess, PassRun, Verdict};
use loft_parse::ast::{Determinism, GeometryProof, UnprovedReason};
use loft_passes::source::Graph;
use std::path::Path;

fn sources(scene: &str, body: &str) -> Graph {
    let root = Path::new(env!("CARGO_MANIFEST_DIR")).join("../..");
    let path = Path::new("crates/loft-passes/tests/escapes").join(scene);
    Graph::text(&root, &path, body)
}

#[test]
fn shader_sources_are_private_to_the_graph_that_supplied_them() {
    // Two live editors can use the same virtual scene path. Neither should
    // materialize a shader for the other, even when both graphs exist at once.
    let scene = || sources("unsaved/main.loft", include_str!("escapes/compute.loft"));
    let valid = scene().with_assets(&[
        ("seed.wgsl", include_str!("escapes/seed.wgsl")),
        ("copy.wgsl", include_str!("escapes/copy.wgsl")),
    ]);
    let missing = scene();
    assert!(loft_passes::compile(&missing, &[]).is_err());
    let (_, _, compiled) = loft_passes::compile(&valid, &[]).unwrap_or_else(|d| panic!("{}", d.render(&valid)));
    assert_eq!(compiled.compute.bundle.passes.len(), 9);
    assert!(loft_passes::compile(&missing, &[]).is_err());
}

#[test]
fn authored_compute_links_shader_access_and_reports_effects() {
    let src = sources("compute.loft", include_str!("escapes/compute.loft"));
    let (_, _, compiled) =
        loft_passes::compile(&src, &[]).unwrap_or_else(|d| panic!("{}", d.render(&src)));
    let out = compiled.compute;
    assert_eq!(out.determinism[&out.tables["Fixed"]], Determinism::Det);
    assert_eq!(out.determinism[&out.tables["Float"]], Determinism::NonDet);
    assert_eq!(
        out.truth["copy_rows"],
        Verdict::Unknown {
            reason: "NoCpuTwin".into()
        }
    );
    assert_eq!(out.bundle.passes.len(), 9);
    assert!(
        out.bundle.passes[5]
            .bindings
            .iter()
            .any(|b| b.group == 3 && b.access == BindAccess::SampledTex)
    );
    let pass = &out.bundle.passes[8];
    assert!(matches!(pass.run, PassRun::Compute { ref entry, .. } if entry == "copy_rows"));
    assert_eq!(
        pass.bindings
            .iter()
            .map(|b| (b.group, b.slot, b.access))
            .collect::<Vec<_>>(),
        [
            (1, 5, BindAccess::ReadStorage),
            (2, 5, BindAccess::ReadWriteStorage)
        ]
    );
}

#[test]
fn subgroup_operation_reaches_a_valid_compute_entry() {
    let scene = include_str!("escapes/compute.loft")
        .replace(
            "workgroup, dynamic_loops)",
            "workgroup, dynamic_loops, subgroups)",
        )
        .replace("i32(x + 1)", "i32(subgroup_add(x + 1))");
    let src = sources("compute.loft", &scene);
    let (_, _, compiled) =
        loft_passes::compile(&src, &[]).unwrap_or_else(|d| panic!("{}", d.render(&src)));
    let shader = std::str::from_utf8(&compiled.compute.bundle.modules[0].bytes).unwrap();
    assert!(shader.contains("subgroupAdd("));
}

#[test]
fn opted_out_geometry_has_an_explicit_step_and_numeric_normals() {
    let src = sources("geometry.loft", include_str!("escapes/geometry.loft"));
    let (program, report, compiled) =
        loft_passes::compile(&src, &[]).unwrap_or_else(|d| panic!("{}", d.render(&src)));
    for kind in &report.kinds {
        assert_eq!(
            kind.proof,
            GeometryProof::Unproved(UnprovedReason::AuthorOptOut)
        );
    }
    let sharp = program.kinds.iter().find(|k| k.name == "Sharp").unwrap();
    assert_eq!(sharp.rows[sharp.stride as usize - 1], 2.0);
    let patch = program
        .kinds
        .iter()
        .position(|k| k.name == "Patch")
        .unwrap();
    let query = compiled
        .cpu_query(patch, 0, [0.25, 0.5, 0.0], [0.0, 0.0, 1.0])
        .unwrap();
    assert!(query.surf_n[1] < -0.9);
    assert!(
        !program.modules[program.kinds[patch].module]
            .wgsl
            .contains("loft_surface_jvp")
    );
}

#[test]
fn baked_texture_sampling_emits_dimensioned_wgsl() {
    let src = sources(
        "bake.loft",
        r"
        use stdlib::materials::bsdf::{ggx}
        use stdlib::sdf::solid::{sphere}
        space World
        bake_tex Mask 8x8 r16float on load mips(true) (uv: v2) { uv.x }
        fn mask(uv: v2) -> f = sample_lod(Mask, uv, 1.0)
        kind Shape @World () {
            trace(p) = sphere(p - [0, 0, 0]@World, 0.5) + 0.01 * sample(Mask, p.xz + [0.5, 0.5])
            material(p, n) = ggx(rgb(mask(p.xz) + sample(Mask, p.xz)), 0.7, 0)
        }
        build { emit Shape() }
    ",
    );
    let (program, _, compiled) =
        loft_passes::compile(&src, &[]).unwrap_or_else(|d| panic!("{}", d.render(&src)));
    let query = compiled.cpu_query(0, 0, [0.0; 3], [0.0, 1.0, 0.0]).unwrap();
    assert!((query.trace - (-0.495)).abs() < 1e-6);
    let shader = &program.modules[program.kinds[0].module].wgsl;
    assert!(shader.contains("textureSampleLevel(loft_bake_texture_Mask, loft_bake_sampler,"));
    assert!(shader.contains("@group(3) @binding(3) var loft_bake_texture_Mask: texture_2d<f32>"));
}

#[test]
fn scatter_selects_float_atomics_or_fixed_point_at_link() {
    let src = sources("particle_scatter.loft", include_str!("../../../scenes/particle_scatter.loft"));
    for (features, expected, dispatches) in [
        (loft_ir::GpuFeatures::empty(), "atomic<i32>", 3),
        (loft_ir::GpuFeatures::FLOAT32_ATOMICS, "atomic<f32>", 1),
    ] {
        let (_, _, compiled) = loft_passes::compile_for_device(&src, &[], loft_passes::emit::Aov::Beauty, features)
            .unwrap_or_else(|d| panic!("{}", d.render(&src)));
        let bundle = compiled.compute.bundle;
        assert_eq!(bundle.passes.len(), dispatches);
        assert_eq!(compiled.compute.tiers["scatter"], Determinism::NonDet);
        assert!(std::str::from_utf8(&bundle.modules[0].bytes).unwrap().contains(expected));
    }
}

#[test]
fn det_kernel_refuses_nondet_data_and_untagged_float_atomics() {
    let fixture = include_str!("escapes/compute.loft");
    let untagged = fixture.replace("accumulate_float(dst: [FloatCell]) nondet", "accumulate_float(dst: [FloatCell])");
    let src = sources("compute.loft", &untagged);
    assert_eq!(loft_passes::front(&src).err().unwrap().code, loft_ir::Code::E504);

    let consumer = fixture.replace(
        "schedule Main {",
        "kernel copy_input(src: [FloatCell], dst: [SignedCell]) allow(atomics) {
            atomic_add(dst[0].value, i32(src[0].value))
         }
         schedule Main {",
    ).replace(
        "  pass seed writes",
        "  pass consume reads [Float] writes [Fixed] {
             compute(entry: copy_input, extent: 1, src: Float, dst: Fixed)
         }
         pass seed writes",
    );
    let src = sources("compute.loft", &consumer);
    let error = loft_passes::compile(&src, &[]).err().unwrap();
    assert_eq!(error.code, loft_ir::Code::E504, "{}", error.render(&src));
}

#[test]
fn nondet_law_keeps_gpu_math_and_refuses_mixed_tiers() {
    let scene = r"
        use stdlib::materials::bsdf::{ggx}
        use stdlib::sdf::solid::{sphere}
        space World
        fn raw_sine(x: f) -> f = wgsl (x: f) -> f { return sin(x); }
        kind Body @World (x: f, y: f) {
            trace(p) = sphere(p - [0, 0, 0]@World, 0.5)
            material(p,n) = ggx(rgb(0.4), 0.8, 0)
        }
        build { emit Body(x: 0, y: 0) }
        law drift(b: Body, dt) nondet writes b.{x} { b.x = raw_sine(b.x + dt) }
        law move(b: Body, dt) writes b.{y} { b.y = b.y + dt }
        schedule Main { run_laws(drift) }
    ";
    let src = sources("motion.loft", scene);
    let (program, _, _) = loft_passes::compile(&src, &[]).unwrap_or_else(|d| panic!("{}", d.render(&src)));
    let step = &program.dispatches[0];
    assert_eq!(step.tier, Determinism::NonDet);
    let bundle = loft_passes::motion::motion_bundle(&program, step, 2);
    assert!(matches!(bundle.passes[0].run, PassRun::ComputeNonDetTicks { .. }));
    assert_eq!(bundle.state.unwrap().checkpoint_slots, 0);
    assert!(!program.modules[step.module].wgsl.contains("fn det_sin"));
    for variant in [scene.replace("drift(b: Body, dt) nondet", "drift(b: Body, dt)"), scene.replace("run_laws(drift)", "run_laws(drift, move)")] {
        let src = sources("motion.loft", &variant);
        let error = loft_passes::compile(&src, &[]).err().unwrap();
        assert_eq!(error.code, loft_ir::Code::E504, "{}", error.render(&src));
    }
}
