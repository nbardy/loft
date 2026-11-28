use loft_check::Prog;
use loft_parse::ast::*;
use std::collections::BTreeMap;

type Axes = [u8; 2];

fn axes<'e>(p: &Prog<'_>, types: &[Ty], e: &'e Expr, locals: &BTreeMap<&str, Axes>, hoisted: &mut Option<&'e Expr>) -> Axes {
    let join = |a: Axes, b: Axes| [a[0] | b[0], a[1] | b[1]];
    match &e.kind {
        ExprKind::Num { .. } | ExprKind::Bool(_) => [0; 2],
        ExprKind::Name(n) => locals.get(n.as_str()).copied().unwrap_or([3; 2]),
        ExprKind::Member(v, f) => {
            let a = axes(p, types, v, locals, hoisted);
            match f.name.as_str() { "x" => [a[0]; 2], "y" => [a[1]; 2], _ => [3; 2] }
        }
        ExprKind::Binary(_, l, r) => join(axes(p, types, l, locals, hoisted), axes(p, types, r, locals, hoisted)),
        ExprKind::Unary(_, v) => axes(p, types, v, locals, hoisted),
        ExprKind::Ctor { args, .. } if args.len() == 2 && matches!(&types[e.id as usize], Ty::VecN(2)) =>
            [axes(p, types, &args[0].value, locals, hoisted)[0], axes(p, types, &args[1].value, locals, hoisted)[0]],
        ExprKind::Call { callee, args } => {
            let all = args.iter().fold([0; 2], |a, arg| join(a, axes(p, types, &arg.value, locals, hoisted)));
            let name = callee.name.as_str();
            match (name, args.as_slice()) {
                ("loft_vec", [_]) => all,
                ("abs" | "min" | "max" | "clamp" | "smoothstep", _) if !p.fns.contains_key(name) => all,
                ("sin" | "cos" | "exp" | "log" | "sqrt", [_]) if !p.fns.contains_key(name) => {
                    if all[0] == 1 && matches!(&types[e.id as usize], Ty::F32) && hoisted.is_none() { *hoisted = Some(e); }
                    all
                }
                _ => [3; 2],
            }
        }
        ExprKind::Unproved { .. } | ExprKind::FiniteDiff { .. } | ExprKind::If { .. }
        | ExprKind::String(_) | ExprKind::Index(..) | ExprKind::Ctor { .. } => [3; 2],
    }
}

pub(super) fn column<'f>(p: &Prog<'_>, types: &[Ty], texel: &'f FnDecl) -> Option<(&'f [Stmt], &'f Expr)> {
    if texel.raw.is_some() { return None; }
    let coord = texel.params.first()?.name.name.as_str();
    let mut locals = BTreeMap::from([(coord, [1, 2])]);
    for (i, statement) in texel.body.stmts.iter().enumerate() {
        let (bind, value) = match statement {
            Stmt::Let { mutable: false, name, value, .. } => (Some(name.name.as_str()), value),
            Stmt::Return(Some(value), _) | Stmt::Expr(value) => (None, value),
            Stmt::Let { .. } | Stmt::Return(None, _) | Stmt::Assign { .. } | Stmt::Map { .. }
            | Stmt::If { .. } | Stmt::Each { .. } | Stmt::For { .. } | Stmt::Emit { .. }
            | Stmt::ImportTable { .. } => break,
        };
        let mut hoisted = None;
        let dep = axes(p, types, value, &locals, &mut hoisted);
        if let Some(value) = hoisted { return Some((&texel.body.stmts[..i], value)); }
        let Some(bind) = bind else { break };
        if dep == [3, 3] { break; }
        locals.insert(bind, dep);
    }
    None
}
