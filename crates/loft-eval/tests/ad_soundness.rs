use loft_eval::ad;
use loft_ir::{Code, Span};
use loft_parse::ast::*;
use std::collections::HashSet;

fn collect_ids(value: &serde_json::Value, ids: &mut HashSet<u64>) {
    match value {
        serde_json::Value::Object(fields) => {
            if let Some(id) = fields.get("id").and_then(serde_json::Value::as_u64) {
                assert!(ids.insert(id), "duplicate expression id {id}");
            }
            for field in fields.values() { collect_ids(field, ids); }
        }
        serde_json::Value::Array(items) => for item in items { collect_ids(item, ids); },
        serde_json::Value::Null | serde_json::Value::Bool(_) | serde_json::Value::Number(_) | serde_json::Value::String(_) => {}
    }
}

fn ids_of<T: serde::Serialize>(value: &T) -> HashSet<u64> {
    let mut ids = HashSet::new();
    collect_ids(&serde_json::to_value(value).unwrap(), &mut ids);
    ids
}

#[test]
fn copies_all_expression_ids_through_nested_arms() {
    let mut next = 0u32;
    let mut expr = |kind| { let id = next; next += 1; Expr { id, span: Span::NONE, kind } };
    let num = |v: f64, expr: &mut dyn FnMut(ExprKind) -> Expr| {
        expr(ExprKind::Num { value: v, suffix: NumSuffix::None, text: v.to_string(), float: true })
    };
    let name = Ident { name: "x".into(), span: Span::NONE };
    let arg = Arg { name: Some(name.clone()), value: num(0.25, &mut expr) };
    let finite = expr(ExprKind::FiniteDiff { function: name.clone(), parameter: name.clone(), args: vec![arg] });
    let (value, step_scale) = (expr(ExprKind::Name(name.name.clone())), num(0.5, &mut expr));
    let unproved = expr(ExprKind::Unproved {
        step_scale: Box::new(step_scale),
        body: ExprBlock { body: Block { stmts: vec![Stmt::Let { mutable: false, name: name.clone(), ty: None, value: finite }] }, value: Box::new(value) },
    });
    let (cond, zero) = (expr(ExprKind::Bool(true)), num(0.0, &mut expr));
    let nested = expr(ExprKind::If {
        condition: Box::new(cond),
        then: ExprBlock { body: Block { stmts: vec![] }, value: Box::new(unproved) },
        otherwise: ExprBlock { body: Block { stmts: vec![] }, value: Box::new(zero) },
        cases: None,
    });
    let ret = expr(ExprKind::Name(name.name.clone()));
    let f = FnDecl {
        raw: None, comptime: false, attrs: vec![], name: Ident { name: "f".into(), span: Span::NONE },
        params: vec![Param { name: name.clone(), ty: Some(TyExpr::Name(Ident { name: "f32".into(), span: Span::NONE })), default: None }],
        ret: Some(TyExpr::Name(Ident { name: "f32".into(), span: Span::NONE })),
        body: Block { stmts: vec![Stmt::Expr(nested), Stmt::Return(Some(ret), Span::NONE)] },
    };
    let original = ids_of(&f.body.stmts[0]);
    let mut modules = vec![Module {
        items: vec![Item::Fn(f)],
        diffs: vec![(Ident { name: "f".into(), span: Span::NONE }, name)],
        ..Module::default()
    }];
    ad::run(&mut modules, &mut next).unwrap();
    let jvp = modules.last().unwrap().items.iter().find_map(|i| {
        if let Item::Fn(f) = i && f.name.name == "f__jvp" { Some(f) } else { None }
    }).expect("generated f__jvp");
    let copied = ids_of(&jvp.body.stmts[0]);
    assert_eq!(original.len(), copied.len());
    assert!(original.is_disjoint(&copied));
}

#[test]
fn remainder_rejects_either_active_operand() {
    let run_ad = |src: &str| {
        let mut next = 0u32;
        let mut modules = vec![loft_parse::parse(0, src, &mut next).unwrap()];
        ad::run(&mut modules, &mut next)
    };
    assert_eq!(run_ad("fn r1(x: f, y: f) -> f = x % y\nfn c(a: f, b: f) -> f = diff(r1, x)(a, b)").unwrap_err().code, Code::E307);
    assert_eq!(run_ad("fn r1(x: f, y: f) -> f = x % y\nfn c(a: f, b: f) -> f = diff(r1, y)(a, b)").unwrap_err().code, Code::E307);
    run_ad("fn r0(x: f) -> f = x + (5.0 % 2.0)\nfn c(a: f) -> f = diff(r0, x)(a)").unwrap();
}
