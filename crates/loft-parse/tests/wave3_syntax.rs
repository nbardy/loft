use loft_parse::ast::*;
use loft_parse::parse;

fn parse_ok(src: &str) -> Module {
    let mut next = 0u32;
    parse(0, src, &mut next).unwrap_or_else(|d| panic!("parse failed: {} ({})", d.msg, d.fix))
}

fn first_fn(m: &Module) -> &FnDecl {
    m.items.iter().find_map(|i| match i {
        Item::Fn(f) => Some(f),
        Item::Use(_) | Item::Space(_) | Item::Struct(..) | Item::TypeAlias(..) | Item::Const(_)
        | Item::Kind(_) | Item::Scan(_) | Item::Schedule(_) | Item::Build(_) | Item::Law(_)
        | Item::Kernel(_) | Item::Check(_) | Item::Camera(_) | Item::Target(_) | Item::World(..)
        | Item::Bake(_) => None,
    }).expect("expected fn item")
}

#[test]
fn space_qualified_geo_ctors_parse() {
    let m = parse_ok(
        "space World
         space Local
         fn f(x: v3, raw: v3) -> f {
           let a = d3(1, 0, 0)@World
           let b = n3(raw)@Local
           let c = p3(x)@World
           let d = v3(x)@Local
           0.0
         }",
    );
    let body = &first_fn(&m).body.stmts;
    let geos: Vec<Geo> = body.iter().filter_map(|s| match s {
        Stmt::Let { value: Expr { kind: ExprKind::Ctor { ty: TyExpr::Geo(g, _), .. }, .. }, .. } => Some(*g),
        Stmt::Let { .. } | Stmt::Assign { .. } | Stmt::Map { .. } | Stmt::Return(..) | Stmt::If { .. }
        | Stmt::Each { .. } | Stmt::For { .. } | Stmt::Emit { .. } | Stmt::ImportTable { .. } | Stmt::Expr(_) => None,
    }).collect();
    assert_eq!(geos, vec![Geo::Dir, Geo::Norm, Geo::Pt, Geo::Vec]);
}

#[test]
fn array_type_sugar_and_table_preservation() {
    let m = parse_ok(
        "fn f(a: [f; 4], b: [u; 6], c: [rgb; 3], d: [[f; 2]; 3], t: [Orb]) -> f = 0.0",
    );
    let params = &first_fn(&m).params;
    assert!(matches!(&params[0].ty, Some(TyExpr::Array(el, 4, _)) if matches!(el.as_ref(), TyExpr::Name(n) if n.name == "f32")));
    assert!(matches!(&params[1].ty, Some(TyExpr::Array(el, 6, _)) if matches!(el.as_ref(), TyExpr::Name(n) if n.name == "u32")));
    assert!(matches!(&params[2].ty, Some(TyExpr::Array(el, 3, _)) if matches!(el.as_ref(), TyExpr::Name(n) if n.name == "vec3f")));
    assert!(matches!(&params[3].ty, Some(TyExpr::Array(el, 3, _)) if matches!(el.as_ref(), TyExpr::Array(_, 2, _))));
    assert!(matches!(&params[4].ty, Some(TyExpr::Table(n)) if n.name == "Orb"));
}

#[test]
fn bracket_array_literals_parse_any_length() {
    let m = parse_ok(
        "fn f() -> f {
           let a = [1.0]
           let b = [1, 2, 3, 4, 5, 6]
           let c = [1u, 2u, 3u]
           0.0
         }",
    );
    let lens: Vec<u32> = first_fn(&m).body.stmts.iter().filter_map(|s| match s {
        Stmt::Let { value: Expr { kind: ExprKind::Ctor { ty: TyExpr::Array(el, n, _), args }, .. }, .. }
            if matches!(el.as_ref(), TyExpr::Name(id) if id.name == BRACKET_ARRAY) =>
        {
            assert_eq!(args.len() as u32, *n);
            Some(*n)
        }
        Stmt::Let { .. } | Stmt::Assign { .. } | Stmt::Map { .. } | Stmt::Return(..) | Stmt::If { .. }
        | Stmt::Each { .. } | Stmt::For { .. } | Stmt::Emit { .. } | Stmt::ImportTable { .. } | Stmt::Expr(_) => None,
    }).collect();
    assert_eq!(lens, vec![1, 6, 3]);
}

#[test]
fn struct_brace_literals_and_if_disambiguation() {
    let m = parse_ok(
        "struct LookCfg { exposure: f = 0.0, contrast: f = 1.0 }
         param look: LookCfg = LookCfg { exposure: 0.15, contrast: 1.18 }
         fn f(flag: bool, base: LookCfg) -> f {
           let a = LookCfg {}
           let b = LookCfg { exposure: 0.2, ..base }
           if flag { 1.0 } else { 0.0 }
         }",
    );
    let param_val = m.items.iter().find_map(|i| match i {
        Item::Const(c) if c.comptime => Some(&c.value.kind),
        Item::Use(_) | Item::Space(_) | Item::Struct(..) | Item::TypeAlias(..) | Item::Const(_)
        | Item::Fn(_) | Item::Kind(_) | Item::Scan(_) | Item::Schedule(_) | Item::Build(_)
        | Item::Law(_) | Item::Kernel(_) | Item::Check(_) | Item::Camera(_) | Item::Target(_)
        | Item::World(..) | Item::Bake(_) => None,
    }).expect("expected param");
    assert!(matches!(param_val, ExprKind::Call { callee, args } if callee.name == "LookCfg" && args.len() == 2));

    let body = &first_fn(&m).body.stmts;
    assert!(matches!(&body[0], Stmt::Let { value: Expr { kind: ExprKind::Call { callee, args }, .. }, .. } if callee.name == "LookCfg" && args.is_empty()));
    assert!(matches!(&body[1], Stmt::Let { value: Expr { kind: ExprKind::Call { callee, args }, .. }, .. } if callee.name == "LookCfg" && args.len() == 2 && args[1].is_spread()));
    assert!(matches!(&body[2], Stmt::If { .. }));

    // Uppercase identifier condition in `if` must NOT parse as struct literal.
    let m2 = parse_ok("fn g(Flag: bool) -> f { if Flag { 1.0 } else { 0.0 } }");
    assert!(matches!(&first_fn(&m2).body.stmts[0], Stmt::If { .. }));
}

#[test]
fn fuse_blocks_parse_all_policies_and_stages() {
    let m = parse_ok(
        "schedule Main {
           fuse tile -> Swapchain {
             let base = Beauty |> grade::apply(look.exposure)
             let halo = base |> @no_fuse opt::halation(0.3)
             base + halo |> opt::opendrt(100.0, look.contrast)
           }
           fuse {
             Beauty |> grade::apply
           }
           fuse compute on dirty(Look) {
             Beauty |> opt::pass_a
           }
           fuse no_fuse {
             Swapchain = Beauty |> opt::pass_b
           }
         }",
    );
    let sched = m.items.iter().find_map(|i| match i {
        Item::Schedule(s) => Some(s),
        Item::Use(_) | Item::Space(_) | Item::Struct(..) | Item::TypeAlias(..) | Item::Const(_)
        | Item::Fn(_) | Item::Kind(_) | Item::Scan(_) | Item::Build(_) | Item::Law(_)
        | Item::Kernel(_) | Item::Check(_) | Item::Camera(_) | Item::Target(_) | Item::World(..)
        | Item::Bake(_) => None,
    }).expect("expected schedule");
    assert_eq!(sched.passes.len(), 4);

    let f0 = sched.passes[0].fuse.as_deref().expect("fuse 0");
    assert_eq!(f0.policy, FusePolicyHint::Tile);
    assert_eq!(f0.output.as_ref().map(|i| i.name.as_str()), Some("Swapchain"));
    assert_eq!(f0.stmts.len(), 3);
    assert_eq!(f0.stmts[0].bind.as_ref().map(|i| i.name.as_str()), Some("base"));
    assert!(matches!(&f0.stmts[0].input, FuseInput::Target(id) if id.name == "Beauty"));
    assert_eq!(f0.stmts[1].stages[0].policy, FusePolicyHint::NoFuse);
    assert!(matches!(&f0.stmts[2].input, FuseInput::Add(ids) if ids.len() == 2));
    assert!(f0.stmts[2].bind.is_none());

    let f1 = sched.passes[1].fuse.as_deref().expect("fuse 1");
    assert_eq!(f1.policy, FusePolicyHint::Auto);
    assert!(f1.output.is_none());

    let f2 = sched.passes[2].fuse.as_deref().expect("fuse 2");
    assert_eq!(f2.policy, FusePolicyHint::Compute);
    assert!(matches!(&sched.passes[2].clock, Some(BakeClock::Dirty(_))));

    let f3 = sched.passes[3].fuse.as_deref().expect("fuse 3");
    assert_eq!(f3.policy, FusePolicyHint::NoFuse);
    assert_eq!(f3.output.as_ref().map(|i| i.name.as_str()), Some("Swapchain"));
}
