//! A material's layout depends on the shape of its staged lobe expression.
use loft_check::Prog;
use loft_ir::{Code, Diag, Res, Span};
use loft_parse::ast::{BinOp, Block, Expr, ExprKind, FnDecl, Stmt, TyExpr, builtin_name};
use std::{collections::BTreeSet, fmt::Write};

pub(super) const WORLD_MATERIAL: &str = "world material";

#[derive(Clone, Debug, PartialEq, Eq)] enum Op { Lobe(usize), Layer, Mix(usize), Select(usize) }
#[derive(Clone, Debug, Default, PartialEq, Eq)] pub(super) struct Shape { pub lobes: Vec<(String, usize)>, pub lobe_normals: Vec<Option<usize>>, pub weights: usize, pub normals: usize, ops: Vec<Op> }
#[derive(Clone, Copy, PartialEq, Eq)] pub(super) enum Combine { Layer, Mix, Select }

impl Shape {
    pub fn lobe(name: &str, arity: usize) -> Self { Self { lobes: vec![(name.to_owned(), arity)], lobe_normals: vec![None], weights: 0, normals: 0, ops: vec![Op::Lobe(0)] } }
    pub fn world() -> Self { Self::lobe(WORLD_MATERIAL, 1) }

    pub fn with_normal(mut inner: Shape) -> Shape {
        let slot = inner.normals;
        for n in &mut inner.lobe_normals { if n.is_none() { *n = Some(slot); } }
        inner.normals += 1; inner
    }

    pub fn join(a: Shape, b: Shape, combine: Combine) -> Self {
        if combine == Combine::Select && a.same_as(&b) { return a; }
        let (lobes, weights, normals, mut ops, mut all, mut all_normals) = (a.lobes.len(), a.weights, a.normals, a.ops, a.lobes, a.lobe_normals);
        ops.extend(b.ops.into_iter().map(|op| match op { Op::Lobe(i) => Op::Lobe(i + lobes), Op::Mix(k) => Op::Mix(k + weights), Op::Select(k) => Op::Select(k + weights), Op::Layer => Op::Layer }));
        let weights = weights + b.weights + usize::from(combine != Combine::Layer);
        ops.push(match combine { Combine::Layer => Op::Layer, Combine::Mix => Op::Mix(weights - 1), Combine::Select => Op::Select(weights - 1) });
        all.extend(b.lobes);
        all_normals.extend(b.lobe_normals.into_iter().map(|n| n.map(|k| k + normals)));
        Self { lobes: all, lobe_normals: all_normals, weights, normals: normals + b.normals, ops }
    }

    pub fn same_as(&self, other: &Self) -> bool { self.lobes == other.lobes && self.lobe_normals == other.lobe_normals && self.normals == other.normals && (self.weights == 0 && other.weights == 0 || self.ops == other.ops) }
    pub fn key(&self) -> String { format!("{:?}/{:?}/{}/{}", self.lobes, self.lobe_normals, self.weights, self.normals) }

    pub fn first_field(&self, field: impl Fn(usize, &str) -> Option<String>, zero: &str) -> Option<String> {
        fn first(ops: &mut std::slice::Iter<'_, Op>, lobes: &[(String, usize)], field: &impl Fn(usize, &str) -> Option<String>, fallback: Option<String>, zero: &str) -> Option<String> {
            match ops.next_back() {
                None => fallback, Some(Op::Lobe(i)) => field(*i, &lobes[*i].0).or(fallback),
                Some(Op::Layer | Op::Mix(_)) => { let u = first(ops, lobes, field, fallback, zero); first(ops, lobes, field, u, zero) }
                Some(Op::Select(slot)) => {
                    let (yes, no) = (first(ops, lobes, field, fallback.clone(), zero), first(ops, lobes, field, fallback, zero));
                    if yes == no { yes } else { Some(format!("select({}, {}, b.mix{slot} != 0.0)", no.as_deref().unwrap_or(zero), yes.as_deref().unwrap_or(zero))) }
                }
            }
        }
        first(&mut self.ops.iter(), &self.lobes, &field, None, zero)
    }

    pub fn eval(&self, shader: &mut String) -> String {
        let mix = |op, a: &str, b: &str, w: &str| { let [c, t, e] = ["c", "t", "e"].map(|f| format!("{op}({a}.{f},{b}.{f},{w})")); format!("LoftMaterial({c}, {t}, {e})") };
        let mut stack: Vec<String> = Vec::new();
        for (i, op) in self.ops.iter().enumerate() {
            let value = match *op {
                Op::Lobe(l) if self.lobes[l].0 == "emit_lobe" => format!("LoftMaterial(vec3<f32>(0.0), 1.0, r{l}.xyz)"),
                Op::Lobe(l) => format!("LoftMaterial(r{l}.xyz, r{l}.w, vec3<f32>(0.0))"),
                Op::Layer | Op::Mix(_) | Op::Select(_) => {
                    let (b, a) = (stack.pop().expect("upper material"), stack.pop().expect("base material"));
                    match *op {
                        Op::Layer => format!("LoftMaterial({a}.c*{b}.t+{b}.c, {a}.t*{b}.t, {a}.e+{b}.e)"),
                        Op::Mix(w) => mix("mix", &a, &b, &format!("clamp(b.mix{w},0.0,1.0)")),
                        Op::Select(s) => mix("select", &a, &b, &format!("b.mix{s} != 0.0")),
                        Op::Lobe(_) => unreachable!("a lobe is a leaf"),
                    }
                }
            };
            let _ = writeln!(shader, "  let m{i} = {value};"); stack.push(format!("m{i}"));
        }
        let m = stack.pop().expect("static material"); format!("{m}.c+{m}.e")
    }
}

pub(super) fn is_bsdf_select(p: &Prog, name: &str) -> bool { matches!(builtin_name(name), "select" | "loft_conditional") && !p.fns.contains_key(name) }
pub(super) fn is_bsdf_mix(name: &str) -> bool { builtin_name(name) == "mix_bsdf" }
pub(super) fn is_with_normal(p: &Prog, name: &str) -> bool { builtin_name(name) == "with_normal" && !p.fns.contains_key(name) }
pub(super) fn is_lobe(p: &Prog, name: &str) -> bool { p.fns.get(name).is_some_and(|f| f.attrs.iter().any(|a| a.name.name == "lobe")) }
pub(super) fn returns_bsdf(f: &FnDecl) -> bool { matches!(&f.ret, Some(TyExpr::Name(n)) if n.name == "Bsdf") }
pub(super) fn lookup_local(env: &[(String, Option<Shape>)], name: &str) -> Option<Shape> { env.iter().rev().find(|(n, _)| n == name).and_then(|(_, s)| s.clone()) }
fn e405(span: Span, msg: &str, hint: &str) -> Diag { Diag::new(Code::E405, span, msg, hint) }
fn no_layout(e: &Expr) -> Diag { e405(e.span, "material has no static lobe layout", "build it from lobes, `+`, `mix_bsdf`, `select`, Bsdf lets and helpers that return a Bsdf") }

pub(super) fn shape_of(p: &Prog, e: &Expr, env: &[(String, Option<Shape>)], stack: &mut BTreeSet<String>) -> Res<Shape> {
    match &e.kind {
        ExprKind::Binary(BinOp::Add, a, b) => Ok(Shape::join(shape_of(p, a, env, stack)?, shape_of(p, b, env, stack)?, Combine::Layer)),
        ExprKind::Call { callee, args } if is_bsdf_mix(&callee.name) || is_bsdf_select(p, &callee.name) => {
            let [a, b, _] = args.as_slice() else { return Err(no_layout(e)) };
            Ok(Shape::join(shape_of(p, &a.value, env, stack)?, shape_of(p, &b.value, env, stack)?, if is_bsdf_mix(&callee.name) { Combine::Mix } else { Combine::Select }))
        }
        ExprKind::Call { callee, args } if is_with_normal(p, &callee.name) => {
            let [_, inner] = args.as_slice() else { return Err(no_layout(e)) };
            Ok(Shape::with_normal(shape_of(p, &inner.value, env, stack)?))
        }
        ExprKind::Call { callee, args } if is_lobe(p, &callee.name) => Ok(Shape::lobe(&callee.name, args.len())),
        ExprKind::Call { callee, .. } if callee.name == "material" && !p.fns.contains_key("material") => Ok(Shape::world()),
        ExprKind::Call { callee, .. } => match p.fns.get(callee.name.as_str()) { Some(f) if returns_bsdf(f) => fn_shape(p, f, stack), Some(_) | None => Err(no_layout(e)) },
        ExprKind::Name(n) => lookup_local(env, n).ok_or_else(|| no_layout(e)),
        ExprKind::If { then, otherwise, cases: Some(cases), .. } => {
            let shape = shape_of(p, &otherwise.value, env, stack)?;
            for (_, arm) in cases.arms(&then.value) { if !shape.same_as(&shape_of(p, arm, env, stack)?) { return Err(e405(arm.span, "match arms use different lobe layouts", "use the same lobes in each arm and vary their arguments")); } }
            Ok(shape)
        }
        ExprKind::Unproved { .. } | ExprKind::FiniteDiff { .. } | ExprKind::If { .. } | ExprKind::Num { .. } | ExprKind::Bool(_) | ExprKind::Member(..) | ExprKind::Index(..) | ExprKind::Ctor { .. } | ExprKind::Binary(..) | ExprKind::Unary(..) | ExprKind::String(_) => Err(no_layout(e)),
    }
}

pub(super) fn fn_shape(p: &Prog, f: &FnDecl, stack: &mut BTreeSet<String>) -> Res<Shape> {
    if !stack.insert(f.name.name.clone()) { return Err(e405(f.name.span, "recursive material helper", "return a finite lobe stack")); }
    let mut shape = None; walk(p, &f.body, &mut Vec::new(), stack, &mut shape)?; stack.remove(&f.name.name);
    shape.ok_or_else(|| Diag::new(Code::E003, f.name.span, "the material returns nothing", "return a sum of lobes"))
}

fn let_shape(p: &Prog, e: &Expr, env: &[(String, Option<Shape>)], stack: &mut BTreeSet<String>) -> Res<Option<Shape>> {
    if matches!(&e.kind, ExprKind::Call { callee, .. } if is_bsdf_mix(&callee.name) || is_with_normal(p, &callee.name) || is_lobe(p, &callee.name) || p.fns.get(callee.name.as_str()).is_some_and(|f| returns_bsdf(f))) { shape_of(p, e, env, stack).map(Some) } else { Ok(shape_of(p, e, env, stack).ok()) }
}

fn walk(p: &Prog, b: &Block, env: &mut Vec<(String, Option<Shape>)>, stack: &mut BTreeSet<String>, out: &mut Option<Shape>) -> Res<()> {
    let mark = env.len();
    for s in &b.stmts {
        match s {
            Stmt::Let { name, value, .. } => { let sh = let_shape(p, value, env, stack)?; env.push((name.name.clone(), sh)); }
            Stmt::Assign { target, value, .. } => if let ExprKind::Name(n) = &target.kind && let Some(was) = lookup_local(env, n) && !let_shape(p, value, env, stack)?.is_some_and(|now| now.same_as(&was)) { return Err(e405(value.span, "a Bsdf var keeps the lobes it was declared with", "bind the new stack with its own `let`")); },
            Stmt::Return(Some(e), _) => {
                let shape = shape_of(p, e, env, stack)?;
                if !out.as_ref().is_none_or(|s| s.same_as(&shape)) { return Err(e405(e.span, "material paths use different lobes", "keep the same lobes on every path and vary their weights")); } *out = Some(shape);
            }
            Stmt::If { then, otherwise, .. } => { walk(p, then, env, stack, out)?; if let Some(o) = otherwise { walk(p, o, env, stack, out)?; } }
            Stmt::Each { body, .. } | Stmt::For { body, .. } => walk(p, body, env, stack, out)?,
            Stmt::Return(None, _) | Stmt::Map { .. } | Stmt::Emit { .. } | Stmt::ImportTable { .. } | Stmt::Expr(_) => {}
        }
    }
    env.truncate(mark); Ok(())
}
