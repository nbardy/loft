use super::*;
use std::collections::BTreeMap;

type Axes = [u8; 2];

fn axes<'e>(em: &Emitter<'_, '_>, e: &'e Expr, locals: &BTreeMap<&str, Axes>, hoisted: &mut Option<&'e Expr>) -> Axes {
    let join = |a: Axes, b: Axes| [a[0] | b[0], a[1] | b[1]];
    match &e.kind {
        ExprKind::Num { .. } | ExprKind::Bool(_) => [0; 2],
        ExprKind::Name(n) => locals.get(n.as_str()).copied().unwrap_or([3; 2]),
        ExprKind::Member(v, f) => {
            let a = axes(em, v, locals, hoisted);
            match f.name.as_str() { "x" => [a[0]; 2], "y" => [a[1]; 2], _ => [3; 2] }
        }
        ExprKind::Binary(_, l, r) => join(axes(em, l, locals, hoisted), axes(em, r, locals, hoisted)),
        ExprKind::Unary(_, v) => axes(em, v, locals, hoisted),
        ExprKind::Ctor { args, .. } if args.len() == 2 && matches!(em.ty_of(e), Ty::VecN(2)) =>
            [axes(em, &args[0].value, locals, hoisted)[0], axes(em, &args[1].value, locals, hoisted)[0]],
        ExprKind::Call { callee, args } => {
            let all = args.iter().fold([0; 2], |a, arg| join(a, axes(em, &arg.value, locals, hoisted)));
            let name = callee.name.as_str();
            match (name, args.as_slice()) {
                ("loft_vec", [_]) => all,
                ("abs" | "min" | "max" | "clamp" | "smoothstep", _) if !em.p.fns.contains_key(name) => all,
                ("sin" | "cos" | "exp" | "log" | "sqrt", [_]) if !em.p.fns.contains_key(name) => {
                    if all[0] == 1 && matches!(em.ty_of(e), Ty::F32) && hoisted.is_none() { *hoisted = Some(e); }
                    all
                }
                _ => [3; 2],
            }
        }
        ExprKind::Unproved { .. } | ExprKind::FiniteDiff { .. } | ExprKind::If { .. }
        | ExprKind::String(_) | ExprKind::Index(..) | ExprKind::Ctor { .. } => [3; 2],
    }
}

pub(super) fn emit(em: &mut Emitter<'_, '_>, texel: &FnDecl) -> Option<u32> {
    if texel.raw.is_some() { return None; }
    let coord = texel.params.first()?.name.name.as_str();
    let (mut locals, mut prefix) = (BTreeMap::from([(coord, [1, 2])]), Vec::new());
    for statement in &texel.body.stmts {
        let (bind, value) = match statement {
            Stmt::Let { mutable: false, name, value, .. } => (Some(name.name.as_str()), value),
            Stmt::Return(Some(value), _) | Stmt::Expr(value) => (None, value),
            Stmt::Let { .. } | Stmt::Return(None, _) | Stmt::Assign { .. } | Stmt::Map { .. }
            | Stmt::If { .. } | Stmt::Each { .. } | Stmt::For { .. } | Stmt::Emit { .. }
            | Stmt::ImportTable { .. } => break,
        };
        let mut hoisted = None;
        let dep = axes(em, value, &locals, &mut hoisted);
        if let Some(value) = hoisted {
            let _ = writeln!(em.out, "fn loft_bake_column({}: vec2f) -> f32 {{", wgsl_name(coord));
            em.maps.clear();
            em.locals = vec![coord.to_owned()];
            for prior in prefix { em.stmt(prior, 1); }
            let out = em.expr(value);
            let _ = writeln!(em.out, "  return {out};\n}}");
            return Some(value.id);
        }
        let Some(bind) = bind else { break };
        if dep == [3, 3] { break; }
        locals.insert(bind, dep);
        prefix.push(statement);
    }
    None
}
