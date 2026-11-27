use loft_eval::eval::{Eval, RowVal, Tables};
use loft_ir::{Code, Diag, Res};
use loft_parse::ast::Item;
use loft_passes::{Prog, front, source::Graph};
use std::{fs, path::Path};

fn evaluate(source: &str) -> Res<Tables> {
    let root = tempfile::tempdir().unwrap();
    fs::create_dir(root.path().join("stdlib")).unwrap();
    fs::write(root.path().join("stdlib/core.loft"), "").unwrap();
    let source = format!("{source}\nschedule Main {{ render_bundle(Vis64) }}\n");
    let graph = Graph::text(root.path(), Path::new("spread.loft"), &source);
    let (modules, types) = front(&graph)?;
    let program = Prog::index(&modules)?;
    let mut eval = Eval::<f32>::new(&program, &types, vec![vec![]; program.kind_order.len()], &[]);
    let build = modules.iter().flat_map(|module| &module.items).find_map(|item| {
        if let Item::Build(f) = item { Some(f) } else { None }
    }).unwrap();
    eval.call_fn(build, vec![], build.name.span)?;
    Ok(eval.tables)
}

const SPREADS: &str = r#"
struct RigCfg {
    a: p3@World, b: p3@World, r: f, gain: f, tone: f, tier: u, offset: f = 0.5, ignored: bool,
}
struct Seg { b: p3@World, a: p3@World }
struct Style { a: p3@World, r: f = 0.375, gain: f }

kind Rod @World (a: p3@World, b: p3@World, r: f in 0.1..1.0, gain: f, marker: u = 9) {}
kind Coat @World (r: f, tone: f, tier: u) {}
kind Stamp @World (count: u = 1) {}
kind Score @World (value: f) {}

build fn forward(a: p3@World, b: p3@World, r: f, gain: f, tone: f, tier: u, offset: f, marker: u = 7) {
    emit Rod(a: a, b: b, r: r, gain: gain + offset, marker: marker)
    emit Coat(r: r, tone: tone, tier: tier)
}
build fn style() -> Style {
    emit Stamp()
    Style(a: [9, 9, 9]@World, gain: 0.75)
}
fn weight(gain: f, tone: f, offset: f) -> f = gain + tone * 10.0 + offset * 100.0

build {
    let cfg = RigCfg(tier: 2, ignored: 1 < 2, a: [0, 0, 0]@World, b: [1, 0, 0]@World, r: 0.25, gain: 0.5, tone: 0.125)
    emit Rod(r: 0.2, ..cfg)
    emit Coat(..cfg)
    forward(tier: 3, ..cfg, ..Style(a: [9, 9, 9]@World, r: 0.875, gain: 0.75))
    emit Score(value: weight(tone: 0.25, ..cfg) + cfg.offset)
    build for seg in [Seg(a: [0, 0, 0]@World, b: [1, 0, 0]@World), Seg(a: [1, 0, 0]@World, b: [1, 1, 0]@World)] {
        emit Rod(..seg, ..style())
    }
}
"#;

#[test]
fn spreads_forward_matching_fields_and_evaluate_each_operand_once() {
    use RowVal::{F, U, V};
    let p0 = V(vec![0., 0., 0.]);
    let p1 = V(vec![1., 0., 0.]);
    let p2 = V(vec![1., 1., 0.]);
    assert_eq!(evaluate(SPREADS).unwrap(), [
        vec![
            vec![p0.clone(), p1.clone(), F(0.2), F(0.5), U(9)],
            vec![p0.clone(), p1.clone(), F(0.25), F(1.0), U(7)],
            vec![p0, p1.clone(), F(0.375), F(0.75), U(9)],
            vec![p1, p2, F(0.375), F(0.75), U(9)],
        ],
        vec![vec![F(0.25), F(0.125), U(2)], vec![F(0.25), F(0.125), U(3)]],
        vec![vec![U(1)], vec![U(1)]],
        vec![vec![F(53.5)]],
    ]);
}

const LISTS: &str = r#"
kind Floats @World (value: f) {}
kind Ints @World (value: i) {}
kind UInts @World (value: u) {}
kind Vectors @World (value: v3) {}
kind Points @World (value: p3@World) {}
build {
    build for x in [1, 2.5] { emit Floats(value: x) }
    build for x in [i32(-1), i32(2)] { emit Ints(value: x) }
    build for x in [u32(3), u32(4)] { emit UInts(value: x) }
    build for x in [v3(1, 2, 3), v3(4, 5, 6)] { emit Vectors(value: x) }
    build for x in [[0, 0, 0]@World, [1, 0, 0]@World] { emit Points(value: x) }
}
"#;

#[test]
fn build_lists_keep_their_element_types() {
    use RowVal::{F, I, U, V};
    assert_eq!(evaluate(LISTS).unwrap(), [
        vec![vec![F(1.0)], vec![F(2.5)]],
        vec![vec![I(-1)], vec![I(2)]],
        vec![vec![U(3)], vec![U(4)]],
        vec![vec![V(vec![1., 2., 3.])], vec![V(vec![4., 5., 6.])]],
        vec![vec![V(vec![0., 0., 0.])], vec![V(vec![1., 0., 0.])]],
    ]);
}

const BAD_RANGE: &str = r#"
struct Style { r: f }
kind Rod @World (r: f in 0.1..1.0) {}
build { emit Rod(..Style(r: 2.0)) }
"#;

const BAD_SPACE: &str = r#"
space Room
struct Seg { a: p3@Room }
kind Rod @World (a: p3@World) {}
build { emit Rod(..Seg(a: [0, 0, 0]@Room)) }
"#;

const BAD_TYPE: &str = r#"
struct Style { r: bool }
build fn take(r: f) {}
build { take(..Style(r: 1 < 2)) }
"#;

const MISSING: &str = r#"
struct Style { width: f }
fn take(r: f) -> f = r
build { take(..Style(width: 1.0)) }
"#;

const NOT_RECORD: &str = r#"
kind Rod @World (r: f = 1.0) {}
build { emit Rod(..2.0) }
"#;

const MIXED_LIST: &str = r#"
struct Seg { a: f }
struct Style { a: f }
build { build for s in [Seg(a: 1.0), Style(a: 1.0)] {} }
"#;

#[test]
fn spread_and_list_failures_keep_the_normal_diagnostics() {
    for (source, code) in [
        (BAD_RANGE, Code::E602),
        (BAD_SPACE, Code::E104),
        (BAD_TYPE, Code::E003),
        (MISSING, Code::E003),
        (NOT_RECORD, Code::E003),
        (MIXED_LIST, Code::E003),
    ] {
        let diag: Diag = evaluate(source).unwrap_err();
        assert_eq!(diag.code, code, "{source}\n{diag:?}");
    }
}
