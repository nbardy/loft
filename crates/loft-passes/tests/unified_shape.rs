use loft_eval::eval::{Eval, Layer, Val};
use loft_eval::lip::Iv;
use loft_parse::ast::QueryKind;
use loft_passes::{compile_cached, source::Graph};
use serde_json::Value;
use std::{collections::HashSet, path::Path};

const FLAT: &str = r#"
space World
fn left(q: p3@World) -> f = length(q - p3(-0.2, 0, 0)@World) - 0.35
fn right(q: p3@World) -> f = length(q - p3(0.2, 0, 0)@World) - 0.35
fn ball(q: p3@World) -> f = length(q - p3(0)@World) - 0.6

fn joined(q: p3@World) -> f = union {
    left(q)
    right(q)
    ball(q) + 0.55
}
fn rounded(q: p3@World) -> f = union(0.05) { left(q); right(q); ball(q) + 0.55 }
fn hollow(q: p3@World) -> f = subtract { ball(q); left(q); right(q) }
fn clipped(q: p3@World) -> f = intersect { left(q); right(q) }
fn round_cut(q: p3@World) -> f = subtract(0.05) { ball(q); left(q); right(q) }
fn round_clip(q: p3@World) -> f = intersect(0.05) { left(q); right(q) }
fn union(x: f) -> f = x
fn with(x: f) -> f = union(x)
fn shape(x: f) -> f = with(x)
fn intersect(x: f) -> bool = x >= 0.0
fn old_call(x: f) -> f = if intersect(x) { 1.0 } else { 0.0 }
fn old_name(union: bool) -> f = if union { 1.0 } else { 0.0 }
fn alias(q: p3@World) -> f = shape(smooth_union(0.0) { left(q); right(q) })
fn varying(x: f, k: f) -> f = union(k) { x; x }

kind Flat @World {
    trace(q) = union {
        joined(q); rounded(q); hollow(q); clipped(q); round_cut(q); round_clip(q); alias(q)
    }
    material(q, n) = emit_lobe(rgb(0.5))
}
build { emit Flat() }
camera Main { at: p3(0)@World, radius: 3, fov: 38deg }
"#;

const UNIFIED: &str = r#"
space World
fn left[S](q: p3@S) -> f = length(q - p3(-0.2, 0, 0)@S) - 0.35
fn right[S](q: p3@S) -> f = length(q - p3(0.2, 0, 0)@S) - 0.35

kind Unified @World {
    shape(q, n) {
        map local = q |> translate([0.0, 0.0, 0.0])
        let point = local.p
        let red = emit_lobe(rgb(n.y, 0.0, 0.0))
        union(0.04) {
            left(point) with red
            right(point) with emit_lobe(rgb(0.0, 1.0, 0.0))
        }
    }
}
kind Cut @World {
    shape(q, n) = subtract {
        union {
            left(q) with emit_lobe(rgb(1.0, 0.0, 0.0))
            right(q) with emit_lobe(rgb(0.0, 1.0, 0.0))
        }
        length(q - p3(0)@World) - 0.07 with emit_lobe(rgb(0.0, 0.0, 1.0))
    }
}
build { emit Unified(); emit Cut() }
camera Main { at: p3(0)@World, radius: 3, fov: 38deg }
"#;

fn compile(text: &str) -> (loft_passes::program::Program, loft_passes::Report, loft_passes::Compiled) {
    let root = Path::new(env!("CARGO_MANIFEST_DIR")).join("../..");
    let src = Graph::text(&root, Path::new("unified_shape.loft"), text);
    let cache = tempfile::tempdir().unwrap();
    let (program, report, compiled) = compile_cached(&src, &[], cache.path())
        .unwrap_or_else(|d| panic!("{}", d.render(&src)));
    for shader in &program.modules {
        let module = naga::front::wgsl::parse_str(&shader.wgsl)
            .unwrap_or_else(|d| panic!("{}", d.emit_to_string(&shader.wgsl)));
        naga::valid::Validator::new(naga::valid::ValidationFlags::all(), naga::valid::Capabilities::all())
            .validate(&module).unwrap();
    }
    (program, report, compiled)
}

#[test]
fn flat_csg_folds_in_both_cpu_domains_and_certifies_geometry() {
    let (_, report, compiled) = compile(FLAT);
    assert!((1.0..=1.000_001).contains(&report.kinds[0].l_max));
    let p = compiled.prog();
    let mut scalar = Eval::<f32>::new(&p, &compiled.types, vec![], &[]);
    let mut interval = Eval::<Iv>::new(&p, &compiled.types, vec![], &[]);
    for (name, expected) in [
        ("joined", -0.15), ("rounded", -0.1625), ("hollow", 0.15), ("clipped", -0.15),
        ("round_cut", 0.1625), ("round_clip", -0.1375), ("alias", -0.15),
    ] {
        let f = p.fns[name];
        let v = scalar.call_fn(f, vec![Val::V(vec![0.0; 3], 1.0)], f.name.span).unwrap();
        assert!(matches!(v, Val::S(d) if (f64::from(d) - expected).abs() < 1e-6), "{name}: {v:?}");
        let x = Iv { lo: 0.0, hi: 0.0, l: 1.0 };
        let v = interval.call_fn(f, vec![Val::V(vec![x; 3], 1.0)], f.name.span).unwrap();
        assert!(matches!(v, Val::S(d) if (d.lo - expected).abs() < 1e-6 &&
            (d.hi - expected).abs() < 1e-6 && d.l <= 1.000_001), "{name}: {v:?}");
    }
    let f = p.fns["varying"];
    let x = Iv { lo: 2.0, hi: 3.0, l: 1.0 };
    let k = Iv { lo: -1.0, hi: 2.0, l: 2.0 };
    let result = interval.call_fn(f, vec![Val::S(x), Val::S(k)], f.name.span).unwrap();
    let Val::S(result) = result else { panic!("expected a distance interval") };
    assert_eq!((result.lo, result.hi, result.l), (1.5, 3.0, 1.5));
}

fn insert_expression_ids(value: &Value, ids: &mut HashSet<u64>) {
    if let Some(object) = value.as_object() {
        if let Some(id) = object.get("id").and_then(Value::as_u64) {
            assert!(ids.insert(id), "duplicate expression ID {id}");
        }
        for value in object.values() {
            insert_expression_ids(value, ids);
        }
    } else if let Some(array) = value.as_array() {
        for value in array {
            insert_expression_ids(value, ids);
        }
    }
}

#[test]
fn shape_lowers_to_one_geometry_walk_per_query_with_disjoint_expression_ids() {
    let (program, report, compiled) = compile(UNIFIED);
    assert_eq!(report.kinds.len(), 2);
    assert!(report.kinds.iter().all(|r| (1.0..=1.000_001).contains(&r.l_max)));
    let p = compiled.prog();
    let k = p.kinds["Unified"];
    let trace = k.query(QueryKind::Trace).unwrap();
    let material = k.query(QueryKind::Material).unwrap();
    assert_eq!((trace.params.len(), material.params.len()), (2, 3));
    let mut ids = HashSet::new();
    insert_expression_ids(&serde_json::to_value(&k.queries).unwrap(), &mut ids);
    assert!(!ids.is_empty());
    let wgsl = program.modules.iter().map(|m| m.wgsl.as_str())
        .find(|s| s.contains("fn q_trace(") && s.contains("loft_local_red")).unwrap();
    let query = |name: &str| wgsl.split_once(name).unwrap().1.split_once("\n}").unwrap().0;
    let trace_wgsl = query("fn q_trace(");
    assert!(trace_wgsl.contains("loft_local_point"));
    assert!(!trace_wgsl.contains("loft_local_red"));
    assert!(!trace_wgsl.contains("Bsdf"));
    assert!(!trace_wgsl.contains("emit_lobe"));
    for f in ["loft_user_left(", "loft_user_right("] {
        assert_eq!(trace_wgsl.matches(f).count(), 1, "{trace_wgsl}");
        assert_eq!(query("fn q_material(").matches(f).count(), 1);
    }
    let table = p.kind_index("Unified");
    let point = Val::V(vec![0.0; 3], 0.0);
    let normal = Val::V(vec![0.0, 1.0, 0.0], 0.0);
    let mut eval = Eval::<f32>::new(&p, &compiled.types, compiled.tables.clone(), &[]);
    let v = eval.call_fn(trace, vec![Val::Row(table, 0), point.clone()], trace.name.span).unwrap();
    assert!(matches!(v, Val::S(d) if (d + 0.16).abs() < 1e-6));
    let v = eval.call_fn(material, vec![Val::Row(table, 0), point.clone(), normal.clone()], material.name.span).unwrap();
    let Val::Bsdf(layers) = v else { panic!("expected a material") };
    assert!(matches!(layers.as_slice(), [Layer::Mix(_, _, t)] if (*t - 0.5).abs() < 1e-6));

    let cut = p.kinds["Cut"].query(QueryKind::Material).unwrap();
    let v = eval.call_fn(cut, vec![Val::Row(p.kind_index("Cut"), 0), point, normal], cut.name.span).unwrap();
    let Val::Bsdf(layers) = v else { panic!("expected a material") };
    assert!(matches!(layers.as_slice(), [Layer::Lobe(_, args)] if
        matches!(args.as_slice(), [Val::V(rgb, _)] if rgb.as_slice() == [0.0, 0.0, 1.0])));
}
