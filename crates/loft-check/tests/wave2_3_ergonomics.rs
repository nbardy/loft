// SPDX-License-Identifier: Apache-2.0
//! Wave 2B + Wave 3 soundness, module resolution, and frontend ergonomics integration tests.

use loft_check::{
    Prog,
    check::check,
    defaults,
    source::{Graph, Provider},
};
use loft_ir::{
    Code, GpuFeatures,
    wgsl_abi::{
        WgslAdClass, WgslFnSig, WgslFnSummaryProfile, WgslModuleAbi, WgslPurity, WgslScalarTy,
    },
};
use loft_parse::{
    ast::{Geo, Item, Module, ScheduleDecl, Space, Stmt, Ty},
    parse,
};
use std::{
    io,
    path::{Path, PathBuf},
};

fn parse_one(src: &str) -> Module {
    let mut next = 0u32;
    parse(0, src, &mut next).unwrap_or_else(|d| panic!("parse failed: {} ({})", d.msg, d.fix))
}

fn check_src(src: &str) -> Result<Vec<Ty>, loft_ir::Diag> {
    let module = parse_one(src);
    let modules = [module];
    let prog = Prog::index(&modules)?;
    let mut types = Vec::new();
    check(&prog, &mut types)?;
    Ok(types)
}

fn synthetic_wgsl_abi() -> WgslModuleAbi {
    let profile = |purity, det, ad, reads_frame_clock| WgslFnSummaryProfile {
        purity,
        det,
        ad,
        reads_frame_clock,
        features: GpuFeatures::empty(),
    };
    let unary_f = |name: &str, prof: WgslFnSummaryProfile| WgslFnSig {
        name: name.into(),
        params: vec![("x".into(), WgslScalarTy::F32)],
        ret: Some(WgslScalarTy::F32),
        profile: prof,
    };
    WgslModuleAbi {
        functions: vec![
            unary_f("pure_det", profile(WgslPurity::Pure, true, WgslAdClass::SmoothC1, false)),
            unary_f("nondet_fn", profile(WgslPurity::Pure, false, WgslAdClass::SmoothC1, false)),
            unary_f("impure_fn", profile(WgslPurity::SideEffecting, true, WgslAdClass::NonDiff, false)),
            unary_f("clock_fn", profile(WgslPurity::ReadsBindings, true, WgslAdClass::SmoothC1, true)),
        ],
        skipped_functions: vec![(
            "tier3_ptr".into(),
            "param `p`: non-value type is not a Tier-1 value type".into(),
        )],
        entry_points: Vec::new(),
        overrides: Vec::new(),
    }
}

fn check_with_wgsl_abi(src: &str) -> Result<(), loft_ir::Diag> {
    let mut module = parse_one(src);
    module.wgsl_abis.insert("lib".into(), synthetic_wgsl_abi());
    let modules = [module];
    let prog = Prog::index(&modules)?;
    let mut types = Vec::new();
    check(&prog, &mut types)?;
    Ok(())
}

#[test]
fn use_wgsl_soundness_guards_all_five_codes() {
    // E403: stage-0 build code calling GPU-only WGSL function.
    let err = check_with_wgsl_abi(
        r#"
        use wgsl "dummy.wgsl" as lib
        build { let y = lib::pure_det(1.0) }
        "#,
    )
    .expect_err("build block must reject WGSL call with E403");
    assert_eq!(err.code, Code::E403, "{err:?}");

    // E211: proven trace query calling imported WGSL without spatial Lipschitz bound.
    let err = check_with_wgsl_abi(
        r#"
        use wgsl "dummy.wgsl" as lib
        space World
        lobe lambert(albedo: rgb, n: rgb, v: rgb, l: rgb) { vec4f(albedo * max(dot(n, l), 0.0), 1.0) }
        kind K @World () {
            trace(p) = lib::pure_det(length(p - p3(0.0, 0.0, 0.0)@World))
            material(p, n) = lambert(rgb(0.5))
        }
        "#,
    )
    .expect_err("proven trace query must reject WGSL call with E211");
    assert_eq!(err.code, Code::E211, "{err:?}");

    // E504: deterministic kernel/law calling non-deterministic, side-effecting, or clock-reading WGSL.
    for (label, body) in [
        ("nondet_fn", "kernel probe(x: f) { let y = lib::nondet_fn(x) }"),
        ("impure_fn", "kernel probe(x: f) { let y = lib::impure_fn(x) }"),
        ("clock_fn", "kernel probe(x: f) { let y = lib::clock_fn(x) }"),
        (
            "law_clock_fn",
            "space World\nkind K @World (v: f) {}\nlaw step(h: K, dt: f) writes h.{v} { h.v = lib::clock_fn(dt) }",
        ),
    ] {
        let err = check_with_wgsl_abi(&format!("use wgsl \"dummy.wgsl\" as lib\n{body}"))
            .expect_err("Det kernel/law must reject non-det/impure/clock WGSL with E504");
        assert_eq!(err.code, Code::E504, "{label}: {err:?}");
    }

    // Allowed: Det kernel calling pure_det, and nondet kernel calling nondet_fn.
    check_with_wgsl_abi(
        r#"
        use wgsl "dummy.wgsl" as lib
        kernel ok_det(x: f) { let y = lib::pure_det(x) }
        kernel ok_nondet(x: f) nondet { let y = lib::nondet_fn(x) }
        "#,
    )
    .unwrap_or_else(|e| panic!("expected valid WGSL kernel calls: {e:?}"));

    // E307: differentiating an imported WGSL function inside unproved block.
    let err = check_with_wgsl_abi(
        r#"
        use wgsl "dummy.wgsl" as lib
        space World
        kind K @World () {
            trace(p) = unproved(1.0) { diff(lib::pure_det, x)(length(p - p3(0.0, 0.0, 0.0)@World)) }
        }
        "#,
    )
    .expect_err("diff on imported WGSL must fail with E307");
    assert_eq!(err.code, Code::E307, "{err:?}");

    // E701: GPU fn calling a skipped Tier-3 WGSL function.
    let err = check_with_wgsl_abi(
        r#"
        use wgsl "dummy.wgsl" as lib
        fn caller(x: f) -> f = lib::tier3_ptr(x)
        "#,
    )
    .expect_err("Tier-3 WGSL call must fail with E701");
    assert_eq!(err.code, Code::E701, "{err:?}");
}

struct WsFs;

impl Provider for WsFs {
    fn read(&self, path: &Path) -> io::Result<(PathBuf, String)> {
        let text = match path.to_str() {
            Some("/ws/stdlib/core.loft") => "pub const TAU = 6.2831853",
            Some("/ws/stdlib/engines/realtime.loft") => "pub schedule Realtime { render_bundle(Vis64) }",
            Some("/ws/lib/math_helpers.loft") => "pub fn double_x(x: f) -> f = x * 2.0",
            Some("/ws/scenes/sub/entry.loft") => "schedule Main { render_bundle(Vis64) }",
            _ => return Err(io::ErrorKind::NotFound.into()),
        };
        Ok((path.to_path_buf(), text.to_owned()))
    }
}

#[test]
fn super_relative_imports_and_workspace_escape_e011() {
    let ok_graph = Graph::load(
        Path::new("/ws"),
        Path::new("scenes/sub/entry.loft"),
        &WsFs,
        "use super::super::lib::math_helpers::{double_x}\nfn run(x: f) -> f = double_x(x)",
    );
    ok_graph.validate_imports().unwrap_or_else(|d| panic!("{}", d.render(&ok_graph)));

    let escape_graph = Graph::load(
        Path::new("/ws"),
        Path::new("scenes/sub/entry.loft"),
        &WsFs,
        "use super::super::super::outside::{leak}\nfn run(x: f) -> f = leak(x)",
    );
    let err = escape_graph.validate_imports().expect_err("workspace escape must fail with E011");
    assert_eq!(err.code, Code::E011, "{err:?}");
    assert!(err.msg.contains("escapes the workspace root"), "{err:?}");
}

#[test]
fn gpu_struct_constructors_and_struct_returns() {
    check_src(
        r#"
        struct Shade {
            c: rgb,
            r: f,
        }
        fn make_named(x: f) -> Shade = Shade(c: rgb(x, x, x), r: 0.5)
        fn make_pos(x: f) -> Shade = Shade(rgb(x, 0.0, 0.0), 0.25)
        fn make_brace(x: f) -> Shade = Shade { c: rgb(0.0, x, 0.0), r: 0.75 }
        fn use_it(x: f) -> f = make_named(x).r + make_pos(x).c.x + make_brace(x).c.y
        "#,
    )
    .unwrap_or_else(|e| panic!("GPU struct constructors failed: {e:?}"));
}

#[test]
fn exp2_log2_round_polymorphic_and_det_rules() {
    check_src(
        r#"
        fn poly(a: f, b: v3) -> v3 {
            let s = exp2(a) + log2(max(a, 0.25)) + round(a)
            let v = exp2(log2(max(round(b), rgb(0.25))))
            v + s
        }
        kernel det_round(x: f) { let y = round(x) }
        kernel nondet_exp_log(x: f) nondet { let y = exp2(log2(max(x, 0.25))) }
        "#,
    )
    .unwrap_or_else(|e| panic!("exp2/log2/round check failed: {e:?}"));

    for op in ["exp2(x)", "log2(max(x, 0.25))"] {
        let err = check_src(&format!("kernel bad_det(x: f) {{ let y = {op} }}"))
            .expect_err("Det kernel must reject exp2/log2 with E504");
        assert_eq!(err.code, Code::E504, "{op}: {err:?}");
    }
}

fn find_fn<'a>(m: &'a Module, name: &str) -> &'a loft_parse::ast::FnDecl {
    m.items
        .iter()
        .find_map(|item| match item {
            Item::Fn(f) if f.name.name == name => Some(f),
            Item::Use(_) | Item::Space(_) | Item::Struct(..) | Item::TypeAlias(..) | Item::Const(_)
            | Item::Fn(_) | Item::Kind(_) | Item::Scan(_) | Item::Schedule(_) | Item::Build(_)
            | Item::Law(_) | Item::Kernel(_) | Item::Check(_) | Item::Camera(_) | Item::Target(_)
            | Item::World(..) | Item::Bake(_) => None,
        })
        .expect("expected fn item")
}

fn find_schedule(m: &Module) -> &ScheduleDecl {
    m.items
        .iter()
        .find_map(|item| match item {
            Item::Schedule(s) => Some(s),
            Item::Use(_) | Item::Space(_) | Item::Struct(..) | Item::TypeAlias(..) | Item::Const(_)
            | Item::Fn(_) | Item::Kind(_) | Item::Scan(_) | Item::Build(_) | Item::Law(_)
            | Item::Kernel(_) | Item::Check(_) | Item::Camera(_) | Item::Target(_) | Item::World(..)
            | Item::Bake(_) => None,
        })
        .expect("expected schedule item")
}

#[test]
fn wave3_ergonomics_space_ctors_match_const_arrays_if_emit_param_structs() {
    // 1. Space-qualified constructors: v3/p3/d3/n3(...)@Space + Pt + Pt soundness E101.
    let geo_mod = parse_one(
        r#"
        space World
        fn ctors() -> f {
            let v = v3(1.0, 2.0, 3.0)@World
            let p = p3(0.0, 1.0, 0.0)@World
            let d = d3(1.0, 0.0, 0.0)@World
            let n = n3(0.0, 1.0, 0.0)@World
            let q = p + v
            dot(d, n) + q.y
        }
        "#,
    );
    let geo_modules = [geo_mod];
    let geo_prog = Prog::index(&geo_modules).unwrap();
    let mut geo_types = Vec::new();
    check(&geo_prog, &mut geo_types).unwrap_or_else(|e| panic!("geo ctors failed: {e:?}"));
    let body = &find_fn(&geo_modules[0], "ctors").body.stmts;
    let let_ty = |idx: usize| -> &Ty {
        match &body[idx] {
            Stmt::Let { value, .. } => &geo_types[value.id as usize],
            Stmt::Assign { .. } | Stmt::Map { .. } | Stmt::Return(..) | Stmt::If { .. }
            | Stmt::Each { .. } | Stmt::For { .. } | Stmt::Emit { .. } | Stmt::ImportTable { .. }
            | Stmt::Expr(_) => panic!("expected let statement at index {idx}"),
        }
    };
    let world = Space::Named("World".into());
    assert_eq!(let_ty(0), &Ty::Geo(Geo::Vec, world.clone()));
    assert_eq!(let_ty(1), &Ty::Geo(Geo::Pt, world.clone()));
    assert_eq!(let_ty(2), &Ty::Geo(Geo::Dir, world.clone()));
    assert_eq!(let_ty(3), &Ty::Geo(Geo::Norm, world));

    let err = check_src(
        "space World\nfn bad() -> f { let p = p3(0.0, 1.0, 0.0)@World + p3(1.0, 0.0, 0.0)@World\n p.x }",
    )
    .expect_err("Pt + Pt must remain rejected with E101");
    assert_eq!(err.code, Code::E101, "{err:?}");

    // 2. Match expression with integer arms + `_` wildcard; duplicate arm rejected with E003.
    check_src(
        r#"
        fn pick(k: u) -> f = match k {
            0u => 1.0,
            1u => 2.0,
            _ => 3.0,
        }
        "#,
    )
    .unwrap_or_else(|e| panic!("valid match failed: {e:?}"));
    let err = check_src(
        r#"
        fn dup(k: i) -> f = match k {
            1 => 2.0,
            1 => 3.0,
            _ => 0.0,
        }
        "#,
    )
    .expect_err("duplicate match arm must fail with E003");
    assert_eq!(err.code, Code::E003, "{err:?}");

    // 3. `if cond { emit K(...) } else { emit K(...) }` inside `build { ... }`.
    check_src(
        r#"
        space World
        kind Orb @World (r: f, active: bool) {}
        build {
            for i in 0..3 {
                if i == 1 {
                    emit Orb(r: 0.5, active: true)
                } else {
                    emit Orb(r: 0.25, active: false)
                }
            }
        }
        "#,
    )
    .unwrap_or_else(|e| panic!("build if/emit failed: {e:?}"));

    // 4. `[T; N]` const array indexing + out-of-bounds literal index rejected with E003.
    check_src(
        r#"
        const PALETTE: [f; 4] = [0.1, 0.4, 0.7, 1.0]
        fn sample_ok(i: u) -> f = PALETTE[2] + PALETTE[i]
        "#,
    )
    .unwrap_or_else(|e| panic!("const array indexing failed: {e:?}"));
    let err = check_src(
        r#"
        const PALETTE: [f; 4] = [0.1, 0.4, 0.7, 1.0]
        fn sample_oob() -> f = PALETTE[4]
        "#,
    )
    .expect_err("out-of-bounds literal array index must fail with E003");
    assert_eq!(err.code, Code::E003, "{err:?}");

    // 5. Grouped `param` struct + `Prog::param_slots()` + non-float field rejection.
    let param_mod = parse_one(
        r#"
        struct LookCfg {
            exposure: f = 0.0,
            contrast: f = 1.0,
        }
        param look: LookCfg = LookCfg { exposure: 0.15, contrast: 1.18 }
        fn exposure_gain() -> f = exp2(look.exposure) * look.contrast
        "#,
    );
    let param_modules = [param_mod];
    let param_prog = Prog::index(&param_modules).unwrap();
    let mut param_types = Vec::new();
    check(&param_prog, &mut param_types).unwrap_or_else(|e| panic!("grouped param struct failed: {e:?}"));
    let slots = param_prog.param_slots();
    assert_eq!(slots.len(), 2);
    assert_eq!(slots[0].full_name, "look.exposure");
    assert_eq!(slots[0].slot, 3);
    assert_eq!(slots[0].width, 1);
    assert_eq!(slots[1].full_name, "look.contrast");
    assert_eq!(slots[1].slot, 4);
    assert_eq!(slots[1].width, 1);

    let err = check_src(
        r#"
        struct BadCfg { count: u = 1u }
        param bad: BadCfg = BadCfg { count: 1u }
        "#,
    )
    .expect_err("non-float/vector param struct field must fail with E003");
    assert_eq!(err.code, Code::E003, "{err:?}");

    // 6. `with_normal(n2, bsdf)` lobe combinator.
    check_src(
        r#"
        space World
        lobe lambert(albedo: rgb, n: rgb, v: rgb, l: rgb) { vec4f(albedo * max(dot(n, l), 0.0), 1.0) }
        kind Slab @World () {
            trace(p) = p.y
            material(p, n) = with_normal(n3(0.1, 1.0, 0.0)@World, lambert(rgb(0.5)))
        }
        "#,
    )
    .unwrap_or_else(|e| panic!("with_normal check failed: {e:?}"));

    // 7. Parameterized imported `schedule` expansion via `defaults::schedule` without E505 duplicate cull.
    let mut lib_next = 10_000u32;
    let lib_mod = parse(
        1,
        r#"
        pub schedule my_blur(src, dst) {
            pass blur reads [src] writes [dst] {
                dispatch("blur.wgsl", "main", dst)
            }
        }
        "#,
        &mut lib_next,
    )
    .unwrap();
    let lib_sched = find_schedule(&lib_mod).clone();
    let mut recipe_next = 20_000u32;
    let recipe_mod = parse(
        2,
        r#"
        pub schedule Realtime {
            pass cull writes [IndirectBuf] {
                dispatch("cull.wgsl", "main", 1)
            }
        }
        "#,
        &mut recipe_next,
    )
    .unwrap();
    let recipe = find_schedule(&recipe_mod).clone();
    let mut next = 0u32;
    let scene_mod = parse(
        0,
        r#"
        target A: rgba16f view
        target B: rgba16f view
        target C: rgba16f view
        schedule Main {
            my_blur(A, B)
            my_blur(B, C)
            pass present reads [C] writes [Swapchain] {
                draw("p.wgsl", "vs", "fs")
            }
        }
        "#,
        &mut next,
    )
    .unwrap();
    let mut modules = vec![scene_mod];
    defaults::schedule(&mut modules, &mut next, Some(recipe), &[lib_sched])
        .unwrap_or_else(|e| panic!("parameterized schedule expansion failed: {e:?}"));
    let expanded = find_schedule(&modules[0]);
    let labels: Vec<&str> = expanded.passes.iter().map(|p| p.label.name.as_str()).collect();
    assert_eq!(labels, vec!["blur", "blur__2", "present"], "unexpected expanded schedule: {labels:?}");
}
