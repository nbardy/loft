//! Forward-mode AD (draft §2C) as a source-to-source pass, run before indexing so the checker types the result and
//! every backend (stage 0, the CPU twin, interval bounds, WGSL) runs the same derivative code.

use loft_builtins::{Builtin, lookup, spec};
use loft_ir::{Code, Diag, Res, Span};
use loft_parse::ast::*;
use std::collections::{BTreeMap, HashSet};

/// Tangent type: a point's tangent is a displacement; a unit direction's tangent is not unit.
fn tty(t: &TyExpr) -> TyExpr {
    match t {
        TyExpr::Geo(Geo::Pt | Geo::Dir | Geo::Norm, s) => TyExpr::Geo(Geo::Vec, s.clone()),
        other @ (TyExpr::Name(_) | TyExpr::Array(..) | TyExpr::Geo(..) | TyExpr::Xform(..) | TyExpr::Field(_) | TyExpr::Frame(_) | TyExpr::Table(_)) => other.clone(),
    }
}

struct Ad<'a> {
    orig: BTreeMap<&'a str, &'a FnDecl>,
    next: &'a mut u32,
    todo: Vec<(String, Vec<bool>)>,
    live: HashSet<String>,
}

impl Ad<'_> {
    fn e(&mut self, span: Span, kind: ExprKind) -> Expr { *self.next += 1; Expr { id: *self.next - 1, span, kind } }
    fn num(&mut self, v: f64, span: Span) -> Expr { self.e(span, ExprKind::Num { value: v, suffix: NumSuffix::None, text: format!("{v:?}"), float: true }) }
    fn name(&mut self, n: &str, span: Span) -> Expr { self.e(span, ExprKind::Name(n.into())) }
    fn call(&mut self, n: &str, args: Vec<Expr>, span: Span) -> Expr {
        let args = args.into_iter().map(|value| Arg { name: None, value }).collect();
        self.e(span, ExprKind::Call { callee: Ident { name: n.into(), span }, args })
    }
    fn bin(&mut self, op: BinOp, a: Expr, b: Expr) -> Expr { self.e(a.span.to(b.span), ExprKind::Binary(op, Box::new(a), Box::new(b))) }
    fn neg(&mut self, a: Expr) -> Expr { self.e(a.span, ExprKind::Unary(UnOp::Neg, Box::new(a))) }

    /// A deep copy with fresh ids (the checker types every node by id).
    fn cp(&mut self, x: &Expr) -> Expr {
        let kind = match &x.kind {
            ExprKind::Unproved { step_scale, body } => ExprKind::Unproved { step_scale: Box::new(self.cp(step_scale)), body: self.cp_arm(body) },
            ExprKind::FiniteDiff { function, parameter, args } => ExprKind::FiniteDiff { function: function.clone(), parameter: parameter.clone(), args: self.cp_args(args) },
            ExprKind::If { condition, then, otherwise, cases } => ExprKind::If {
                condition: Box::new(self.cp(condition)), then: self.cp_arm(then), otherwise: self.cp_arm(otherwise),
                cases: cases.as_ref().map(|c| Box::new(MatchCases { first: c.first, rest: c.rest.iter().map(|(k, v)| (*k, self.cp(v))).collect() })),
            },
            ExprKind::Num { value, suffix, text, float } => ExprKind::Num { value: *value, suffix: *suffix, text: text.clone(), float: *float },
            ExprKind::Bool(b) => ExprKind::Bool(*b),
            ExprKind::String(s) => ExprKind::String(s.clone()),
            ExprKind::Name(n) => ExprKind::Name(n.clone()),
            ExprKind::Member(b, m) => ExprKind::Member(Box::new(self.cp(b)), m.clone()),
            ExprKind::Index(a, i) => ExprKind::Index(Box::new(self.cp(a)), Box::new(self.cp(i))),
            ExprKind::Call { callee, args } => ExprKind::Call { callee: callee.clone(), args: self.cp_args(args) },
            ExprKind::Ctor { ty, args } => ExprKind::Ctor { ty: ty.clone(), args: self.cp_args(args) },
            ExprKind::Binary(op, a, b) => ExprKind::Binary(*op, Box::new(self.cp(a)), Box::new(self.cp(b))),
            ExprKind::Unary(op, a) => ExprKind::Unary(*op, Box::new(self.cp(a))),
        };
        self.e(x.span, kind)
    }
    fn cp_args(&mut self, args: &[Arg]) -> Vec<Arg> { args.iter().map(|a| Arg { name: a.name.clone(), value: self.cp(&a.value) }).collect() }
    fn cp_arm(&mut self, arm: &ExprBlock) -> ExprBlock { ExprBlock { body: self.cp_block(&arm.body), value: Box::new(self.cp(&arm.value)) } }

    fn cp_block(&mut self, block: &Block) -> Block {
        let stmts = block.stmts.iter().map(|stmt| match stmt {
            Stmt::Let { mutable, name, ty, value } => Stmt::Let { mutable: *mutable, name: name.clone(), ty: ty.clone(), value: self.cp(value) },
            Stmt::Assign { target, op, value } => Stmt::Assign { target: self.cp(target), op: *op, value: self.cp(value) },
            Stmt::Map { name, head, stages } => Stmt::Map {
                name: name.clone(), head: self.cp(head),
                stages: stages.iter().map(|(n, args)| (n.clone(), args.iter().map(|a| self.cp(a)).collect())).collect(),
            },
            Stmt::Return(value, span) => Stmt::Return(value.as_ref().map(|e| self.cp(e)), *span),
            Stmt::If { cond, then, otherwise } => Stmt::If { cond: self.cp(cond), then: self.cp_block(then), otherwise: otherwise.as_ref().map(|b| self.cp_block(b)) },
            Stmt::Each { var, values, body, span } => Stmt::Each { var: var.clone(), values: values.iter().map(|v| self.cp(v)).collect(), body: self.cp_block(body), span: *span },
            Stmt::For { comptime, var, lo, hi, body, span } => Stmt::For { comptime: *comptime, var: var.clone(), lo: self.cp(lo), hi: self.cp(hi), body: self.cp_block(body), span: *span },
            Stmt::Emit { kind, fields, span, bind } => Stmt::Emit { kind: kind.clone(), fields: fields.iter().map(|(n, v)| (n.clone(), self.cp(v))).collect(), span: *span, bind: bind.clone() },
            Stmt::ImportTable { kind, path, index, span } => Stmt::ImportTable { kind: kind.clone(), path: path.clone(), index: self.cp(index), span: *span },
            Stmt::Expr(e) => Stmt::Expr(self.cp(e)),
        }).collect();
        Block { stmts }
    }

    fn dz(&mut self, x: &Expr) -> Res<Expr> {
        match self.d(x)? {
            Some(d) => Ok(d),
            None if matches!(x.kind, ExprKind::Num { .. }) => Ok(self.num(0.0, x.span)),
            None => { let c = self.cp(x); Ok(self.call("loft_zero", vec![c], x.span)) }
        }
    }
    fn add(&mut self, a: Option<Expr>, b: Option<Expr>, sub: bool) -> Option<Expr> {
        match (a, b) {
            (None, None) => None,
            (Some(a), None) => Some(a),
            (None, Some(b)) => Some(if sub { self.neg(b) } else { b }),
            (Some(a), Some(b)) => Some(self.bin(if sub { BinOp::Sub } else { BinOp::Add }, a, b)),
        }
    }

    /// The tangent of `x`; `None` is zero.
    fn d(&mut self, x: &Expr) -> Res<Option<Expr>> {
        let sp = x.span;
        let refuse = |what: &str| Diag::new(Code::E405, sp, format!("`diff` through {what} is not lowered yet"),
            "differentiate a fn written with arithmetic, calls and the smooth builtins");
        Ok(match &x.kind {
            ExprKind::Unproved { .. } | ExprKind::FiniteDiff { .. } => return Err(Diag::new(Code::E307, sp,
                "automatic differentiation crosses a numerical derivative boundary", "use finite differences inside unproved geometry")),
            ExprKind::If { condition, cases: Some(_), .. } => return Err(Diag::new(Code::E307, condition.span,
                "match may switch arms at the differentiated input", "differentiate the smooth arm expressions or use a smooth blend")),
            ExprKind::If { cases: None, .. } => return Err(Diag::new(Code::E307, sp, "conditional expression has no smooth derivative", "use a smooth blend")),
            ExprKind::Num { .. } | ExprKind::Bool(_) | ExprKind::String(_) => None,
            ExprKind::Name(n) => self.live.contains(n).then(|| self.name(&format!("{n}__t"), sp)),
            ExprKind::Member(b, m) => {
                if matches!(&b.kind, ExprKind::Name(n) if n == "self") { return Ok(None); }
                self.d(b)?.map(|db| {
                    let mem = self.e(sp, ExprKind::Member(Box::new(db), m.clone()));
                    if frame_field(&m.name) == "origin" { self.call("loft_vec", vec![mem], sp) } else { mem }
                })
            }
            ExprKind::Index(a, i) => self.d(a)?.map(|da| { let i = self.cp(i); self.e(sp, ExprKind::Index(Box::new(da), Box::new(i))) }),
            ExprKind::Unary(UnOp::Neg, a) => self.d(a)?.map(|d| self.neg(d)),
            ExprKind::Unary(UnOp::Not, _) => None,
            ExprKind::Binary(op, a, b) => match op {
                BinOp::Add | BinOp::Sub => { let (da, db) = (self.d(a)?, self.d(b)?); self.add(da, db, *op == BinOp::Sub) }
                BinOp::Mul => {
                    let (da, db) = (self.d(a)?, self.d(b)?);
                    let l = da.map(|da| { let bc = self.cp(b); self.bin(BinOp::Mul, da, bc) });
                    let r = db.map(|db| { let ac = self.cp(a); self.bin(BinOp::Mul, ac, db) });
                    self.add(l, r, false)
                }
                BinOp::Div => {
                    let (da, db) = (self.d(a)?, self.d(b)?);
                    let l = da.map(|da| { let bc = self.cp(b); self.bin(BinOp::Div, da, bc) });
                    let r = db.map(|db| {
                        let (ac, b1, b2) = (self.cp(a), self.cp(b), self.cp(b));
                        let bb = self.bin(BinOp::Mul, b1, b2);
                        let q = self.bin(BinOp::Div, db, bb);
                        self.bin(BinOp::Mul, ac, q)
                    });
                    self.add(l, r, true)
                }
                BinOp::Rem => {
                    if self.d(a)?.is_some() || self.d(b)?.is_some() {
                        return Err(Diag::new(Code::E307, sp, "remainder has a jump discontinuity", "keep the remainder outside the differentiated expression"));
                    }
                    None
                }
                BinOp::Lt | BinOp::Le | BinOp::Gt | BinOp::Ge | BinOp::Eq | BinOp::Ne | BinOp::And | BinOp::Or
                | BinOp::BitAnd | BinOp::BitOr | BinOp::BitXor | BinOp::Shl | BinOp::Shr => None,
            },
            ExprKind::Ctor { ty, args } => {
                let ds: Vec<_> = args.iter().map(|a| self.d(&a.value)).collect::<Res<_>>()?;
                if ds.iter().all(Option::is_none) { return Ok(None); }
                let ty = match ty {
                    TyExpr::Geo(Geo::Pt | Geo::Vec, s) => TyExpr::Geo(Geo::Vec, s.clone()),
                    TyExpr::Name(_) => ty.clone(),
                    TyExpr::Array(..) | TyExpr::Geo(..) | TyExpr::Xform(..) | TyExpr::Field(_) | TyExpr::Table(_) | TyExpr::Frame(_) => return Err(refuse("this constructor")),
                };
                let out = args.iter().zip(ds).map(|(a, d)| Ok(Arg { name: None, value: d.map_or_else(|| self.dz(&a.value), Ok)? })).collect::<Res<_>>()?;
                Some(self.e(sp, ExprKind::Ctor { ty, args: out }))
            }
            ExprKind::Call { callee, args } => return self.d_call(&callee.name, args, sp),
        })
    }

    fn enqueue(&mut self, name: &str, active: Vec<bool>) -> String {
        let symbol = jvp_name(name, &active);
        self.todo.push((name.into(), active));
        symbol
    }

    fn d_call(&mut self, f: &str, args: &[Arg], sp: Span) -> Res<Option<Expr>> {
        if let Some(arg) = args.iter().find(|arg| arg.is_spread()) {
            return Err(Diag::new(Code::E003, arg.value.span, "record spreads run at build time", "pass the differentiated function's arguments by position"));
        }
        let a: Vec<&Expr> = args.iter().map(|a| &a.value).collect();
        let mut ds: Vec<_> = a.iter().map(|x| self.d(x)).collect::<Res<_>>()?;
        if ds.iter().all(Option::is_none) { return Ok(None); }
        let mut take = |i: usize| ds[i].take();
        let c = |s: &mut Self, i: usize| s.cp(a[i]);
        let mul = |s: &mut Self, x: Expr, y: Expr| s.bin(BinOp::Mul, x, y);
        use Builtin::*;
        Ok(Some(match lookup(builtin_name(f)).map(|spec| spec.id) {
            Some(Sin) => { let (dx, x) = (take(0).expect("varies"), c(self, 0)); let k = self.call("cos", vec![x], sp); mul(self, k, dx) }
            Some(Cos) => { let (dx, x) = (take(0).expect("varies"), c(self, 0)); let s = self.call("sin", vec![x], sp); let k = self.neg(s); mul(self, k, dx) }
            Some(Exp) => { let (dx, x) = (take(0).expect("varies"), c(self, 0)); let k = self.call("exp", vec![x], sp); mul(self, k, dx) }
            Some(Sqrt) => {
                let (dx, x) = (take(0).expect("varies"), c(self, 0));
                let (r, two) = (self.call("sqrt", vec![x], sp), self.num(2.0, sp));
                let r2 = mul(self, two, r);
                self.bin(BinOp::Div, dx, r2)
            }
            Some(Pow) => {
                if take(1).is_some() {
                    return Err(Diag::new(Code::E405, sp, "`diff` of `pow` with a varying exponent", "write `exp(b * log(a))` once `log` lands, or keep the exponent constant"));
                }
                let (dx, x, k1, k2, one) = (take(0).expect("varies"), c(self, 0), c(self, 1), c(self, 1), self.num(1.0, sp));
                let km1 = self.bin(BinOp::Sub, k2, one);
                let p = self.call("pow", vec![x, km1], sp);
                let kp = mul(self, k1, p);
                mul(self, kp, dx)
            }
            Some(Dot | Cross) => {
                let (da, db) = (take(0), take(1));
                let l = da.map(|da| { let b = c(self, 1); self.call(f, vec![da, b], sp) });
                let r = db.map(|db| { let x = c(self, 0); self.call(f, vec![x, db], sp) });
                self.add(l, r, false).expect("one varies")
            }
            Some(Length) => {
                let (dv, v1, v2) = (take(0).expect("varies"), c(self, 0), c(self, 0));
                let (num, len) = (self.call("dot", vec![v1, dv], sp), self.call("length", vec![v2], sp));
                self.bin(BinOp::Div, num, len)
            }
            Some(Distance) => {
                let dd = self.add(take(0), take(1), true).expect("one varies");
                let (p1, q1, p2, q2) = (c(self, 0), c(self, 1), c(self, 0), c(self, 1));
                let diff = self.bin(BinOp::Sub, p1, q1);
                let (num, len) = (self.call("dot", vec![diff, dd], sp), self.call("distance", vec![p2, q2], sp));
                self.bin(BinOp::Div, num, len)
            }
            Some(Normalize) => {
                let (dv, v1, v2, v3) = (take(0).expect("varies"), c(self, 0), c(self, 0), c(self, 0));
                let (n1, n2, dvc) = (self.call("normalize", vec![v1], sp), self.call("normalize", vec![v2], sp), self.cp(&dv));
                let along = self.call("dot", vec![n2, dvc], sp);
                let proj = mul(self, n1, along);
                let (perp, len) = (self.bin(BinOp::Sub, dv, proj), self.call("length", vec![v3], sp));
                self.bin(BinOp::Div, perp, len)
            }
            Some(Mix) => {
                let (da, db, dt) = (take(0), take(1), take(2));
                let mut out = if da.is_some() || db.is_some() {
                    let (da, db, t) = (da.map_or_else(|| self.dz(a[0]), Ok)?, db.map_or_else(|| self.dz(a[1]), Ok)?, c(self, 2));
                    Some(self.call("mix", vec![da, db, t], sp))
                } else { None };
                if let Some(dt) = dt {
                    let (b, x) = (c(self, 1), c(self, 0));
                    let ba = self.bin(BinOp::Sub, b, x);
                    let r = mul(self, ba, dt);
                    out = self.add(out, Some(r), false);
                }
                out.expect("one varies")
            }
            Some(op @ (Smoothstep | Smootherstep)) => {
                if take(0).is_some() || take(1).is_some() {
                    return Err(Diag::new(Code::E405, sp, format!("`diff` of `{f}` with varying edges"), "keep the edges constant"));
                }
                let (dx, e0, e1, x) = (take(2).expect("varies"), c(self, 0), c(self, 1), c(self, 2));
                let slope = self.call(spec(if op == Smoothstep { DSmoothstep } else { DSmootherstep }).name, vec![e0, e1, x], sp);
                mul(self, slope, dx)
            }
            Some(F32) => take(0).map(|d| self.call("f32", vec![d], sp)).expect("varies"),
            Some(U32 | I32 | LoftZero) => return Ok(None),
            Some(LoftVec) => take(0).expect("varies"),
            Some(Vec2 | Vec3 | Vec4 | Vec2f | Vec3f | Vec4f) => {
                let out = a.iter().enumerate().map(|(i, x)| take(i).map_or_else(|| self.dz(x), Ok)).collect::<Res<_>>()?;
                self.call(f, out, sp)
            }
            Some(SampleC2) => {
                let (dt, tab, t) = (take(1).expect("varies"), c(self, 0), c(self, 1));
                self.call("loft_dsample", vec![tab, t, dt], sp)
            }
            Some(DSample) => return Err(Diag::new(Code::E405, sp, "a second derivative of a sampled table", "Phase 1 reads first derivatives of scans")),
            Some(Abs | Min | Max | Clamp | Saturate | Floor | Fract | Sign | Step | Select | Round) => {
                return Err(Diag::new(Code::E307, sp, format!("cannot differentiate a `C0` expression: `{f}` has a kink"),
                    "keep `diff` on the smooth part (smoothstep/smootherstep, sin, exp, ...), or move the kink outside the differentiated fn"));
            }
            None | Some(DSmoothstep | DSmootherstep | Acos | Atan2 | Fma | Log | Asin | Atan | Tan | Exp2 | Log2 | Conditional | Dist
                | Dir | Coords | Place | Inv | FrameAxes | Sample | SampleLod | HasSky | SkyZenith | SkyHorizon | SunColor
                | Held | Missed | Unknown | EvalBsdf | MixBsdf | GgxEnergy | Dot4I8 | Dot4U8 | UnpackBf16x2 | PackBf16x2
                | UnpackU4Lo | UnpackU4Hi | UnpackI4Lo | UnpackI4Hi | UnpackU2 | UnpackFp8E4m3 | UnpackFp8E5m2) =>
            {
                if !self.orig.contains_key(f) && !f.contains("__jvp") && !f.contains("__d_") {
                    return Err(Diag::new(Code::E405, sp, format!("`diff` through `{f}` is not lowered yet"),
                        "differentiate a fn written with arithmetic, calls and the smooth builtins"));
                }
                let mut out: Vec<Expr> = (0..a.len()).map(|i| c(self, i)).collect();
                let active = ds.iter().map(Option::is_some).collect();
                out.extend(ds.into_iter().flatten());
                let j = self.enqueue(f, active);
                self.call(&j, out, sp)
            }
        }))
    }

    fn block(&mut self, b: &Block) -> Res<Block> {
        let scope = self.live.clone();
        let mut stmts = vec![];
        for s in &b.stmts { stmts.extend(self.stmt(s)?); }
        self.live = scope;
        Ok(Block { stmts })
    }

    fn stmt(&mut self, s: &Stmt) -> Res<Vec<Stmt>> {
        Ok(match s {
            Stmt::Let { mutable, name, ty, value } => {
                let d = if *mutable { Some(self.dz(value)?) } else { self.d(value)? };
                let mut stmts = vec![Stmt::Let { mutable: *mutable, name: name.clone(), ty: ty.clone(), value: self.cp(value) }];
                if let Some(d) = d {
                    self.live.insert(name.name.clone());
                    let tname = Ident { name: format!("{}__t", name.name), span: name.span };
                    stmts.push(Stmt::Let { mutable: *mutable, name: tname, ty: ty.as_ref().map(tty), value: d });
                } else { self.live.remove(&name.name); }
                stmts
            }
            Stmt::Assign { target, op, value } => {
                let ExprKind::Name(n) = &target.kind else { unreachable!("checked: names only") };
                let rhs = match op {
                    Some(o) => { let (t, v) = (self.cp(target), self.cp(value)); self.bin(*o, t, v) }
                    None => self.cp(value),
                };
                let (d, tt, t2) = (self.dz(&rhs)?, self.name(&format!("{n}__t"), target.span), self.cp(target));
                vec![Stmt::Assign { target: tt, op: None, value: d }, Stmt::Assign { target: t2, op: None, value: rhs }]
            }
            Stmt::Return(v, span) => vec![Stmt::Return(v.as_ref().map(|e| self.dz(e)).transpose()?, *span)],
            Stmt::If { cond, then, otherwise } => vec![Stmt::If {
                cond: self.cp(cond), then: self.block(then)?, otherwise: otherwise.as_ref().map(|o| self.block(o)).transpose()?,
            }],
            Stmt::For { comptime, var, lo, hi, body, span } => {
                let (lo, hi, shadowed) = (self.cp(lo), self.cp(hi), self.live.remove(&var.name));
                let body = self.block(body)?;
                if shadowed { self.live.insert(var.name.clone()); }
                vec![Stmt::For { comptime: *comptime, var: var.clone(), lo, hi, body, span: *span }]
            }
            Stmt::Expr(e) => vec![Stmt::Expr(self.cp(e))],
            Stmt::Map { name, .. } => return Err(Diag::new(Code::E405, name.span, "`diff` through a `map` statement is not lowered yet", "differentiate a fn without maps")),
            Stmt::Each { span, .. } | Stmt::Emit { span, .. } | Stmt::ImportTable { span, .. } =>
                return Err(Diag::new(Code::E403, *span, "`emit` in a differentiated fn", "differentiate stage-1 code")),
        })
    }

    fn jvp(&mut self, f: &FnDecl, active: &[bool]) -> Res<FnDecl> {
        if f.raw.is_some() { return Err(Diag::new(Code::E307, f.name.span, "raw WGSL has no symbolic derivative", "write the differentiated function in Loft")); }
        self.live.clear();
        let mut params = f.params.clone();
        for (p, active) in f.params.iter().zip(active) {
            if *active && let Some(t) = &p.ty {
                self.live.insert(p.name.name.clone());
                params.push(Param { default: None, name: Ident { name: format!("{}__t", p.name.name), span: p.name.span }, ty: Some(tty(t)) });
            }
        }
        let body = self.block(&f.body)?;
        Ok(FnDecl { raw: None, comptime: false, attrs: vec![], name: Ident { name: jvp_name(&f.name.name, active), span: f.name.span }, params, ret: f.ret.as_ref().map(tty), body })
    }
}

fn jvp_name(name: &str, active: &[bool]) -> String {
    if active.iter().all(|enabled| *enabled) { return format!("{name}__jvp"); }
    let mask: String = active.iter().map(|enabled| if *enabled { '1' } else { '0' }).collect();
    format!("{name}__jvp_{mask}")
}

pub fn run(modules: &mut Vec<Module>, next: &mut u32) -> Res<()> {
    let (mut top, mut in_kinds): (Vec<FnDecl>, Vec<(String, FnDecl)>) = (vec![], vec![]);
    {
        let orig = modules.iter().flat_map(|m| &m.items)
            .filter_map(|i| if let Item::Fn(f) = i { Some((f.name.name.as_str(), f)) } else { None }).collect();
        let diffs: Vec<_> = modules.iter().flat_map(|m| m.diffs.iter().cloned()).collect();
        let (mut ad, mut wrappers) = (Ad { orig, next, todo: vec![], live: HashSet::new() }, HashSet::new());
        for (f, x) in &diffs {
            if !wrappers.insert((f.name.clone(), x.name.clone())) { continue; }
            let Some(decl) = ad.orig.get(f.name.as_str()).copied() else {
                return Err(Diag::new(Code::E011, f.span, format!("`diff` of unknown fn `{}`", f.name), "differentiate a top-level fn"));
            };
            let derivative = if x.name.is_empty() { decl.params.first().map(|p| &p.name.name) } else { Some(&x.name) };
            if !decl.params.iter().any(|p| Some(&p.name.name) == derivative) {
                return Err(Diag::new(Code::E011, x.span, format!("`{}` has no parameter `{}`", f.name, x.name), "name one of its parameters"));
            }
            let sp = f.span;
            let active = decl.params.iter().map(|p| Some(&p.name.name) == derivative).collect();
            let jvp = ad.enqueue(&f.name, active);
            let mut args: Vec<_> = decl.params.iter().map(|p| ad.name(&p.name.name, sp)).collect();
            args.push(ad.num(1.0, sp));
            let call = ad.call(&jvp, args, sp);
            top.push(FnDecl {
                raw: None, comptime: false, attrs: vec![], name: Ident { name: format!("{}__d_{}", f.name, x.name), span: sp },
                params: decl.params.clone(), ret: decl.ret.as_ref().map(tty), body: Block { stmts: vec![Stmt::Return(Some(call), sp)] },
            });
        }
        for item in modules.iter().flat_map(|m| &m.items) {
            if let Item::Kind(k) = item && k.proof == GeometryProof::Required && let Some(s) = k.query(QueryKind::Surface) {
                let mut j = ad.jvp(s, &vec![true; s.params.len()])?;
                j.name.name = "surface__jvp".into();
                in_kinds.push((k.name.name.clone(), j));
            }
        }
        let mut done = HashSet::new();
        while let Some((name, active)) = ad.todo.pop() {
            if !done.insert(jvp_name(&name, &active)) { continue; }
            let src = match ad.orig.get(name.as_str()) {
                Some(f) => ad.jvp(f, &active)?,
                None => {
                    let Some(i) = top.iter().position(|f| f.name.name == name) else {
                        return Err(Diag::new(Code::E405, Span::NONE, format!("`diff` reaches `{name}`, which has no body to differentiate"), "differentiate fns with bodies"));
                    };
                    let f = std::mem::replace(&mut top[i], FnDecl { raw: None, comptime: false, attrs: vec![], name: Ident { name: String::new(), span: Span::NONE }, params: vec![], ret: None, body: Block { stmts: vec![] } });
                    let j = ad.jvp(&f, &active);
                    top[i] = f;
                    j?
                }
            };
            top.push(src);
        }
    }
    for (k, f) in in_kinds {
        let kd = modules.iter_mut().flat_map(|m| m.items.iter_mut())
            .find_map(|item| if let Item::Kind(kd) = item && kd.name.name == k { Some(kd) } else { None });
        kd.expect("the kind the jvp came from").fns.push(f);
    }
    modules.push(Module { items: top.into_iter().map(Item::Fn).collect(), ..Module::default() });
    Ok(())
}

#[cfg(test)]
mod soundness_tests {
    use super::*;

    fn ids(expr: &Expr) -> HashSet<u64> {
        fn collect(value: &serde_json::Value, ids: &mut HashSet<u64>) {
            match value {
                serde_json::Value::Object(fields) => {
                    if let Some(id) = fields.get("id").and_then(serde_json::Value::as_u64) { assert!(ids.insert(id), "duplicate expression id {id}"); }
                    for field in fields.values() { collect(field, ids); }
                }
                serde_json::Value::Array(items) => for item in items { collect(item, ids); },
                serde_json::Value::Null | serde_json::Value::Bool(_) | serde_json::Value::Number(_) | serde_json::Value::String(_) => {}
            }
        }
        let mut result = HashSet::new();
        collect(&serde_json::to_value(expr).unwrap(), &mut result);
        result
    }

    #[test]
    fn copies_all_expression_ids_through_nested_arms() {
        let mut next = 0;
        let mut ad = Ad { orig: BTreeMap::new(), next: &mut next, todo: vec![], live: HashSet::new() };
        let span = Span::NONE;
        let name = Ident { name: "x".into(), span };
        let arg = Arg { name: Some(name.clone()), value: ad.num(0.25, span) };
        let finite = ad.e(span, ExprKind::FiniteDiff { function: name.clone(), parameter: name.clone(), args: vec![arg] });
        let (value, step_scale) = (ad.name(&name.name, span), ad.num(0.5, span));
        let unproved = ad.e(span, ExprKind::Unproved {
            step_scale: Box::new(step_scale),
            body: ExprBlock { body: Block { stmts: vec![Stmt::Let { mutable: false, name, ty: None, value: finite }] }, value: Box::new(value) },
        });
        let (condition, value) = (ad.e(span, ExprKind::Bool(true)), ad.num(0.0, span));
        let expr = ad.e(span, ExprKind::If {
            condition: Box::new(condition),
            then: ExprBlock { body: Block { stmts: vec![] }, value: Box::new(unproved) },
            otherwise: ExprBlock { body: Block { stmts: vec![] }, value: Box::new(value) },
            cases: None,
        });
        let (original, copied) = (ids(&expr), ids(&ad.cp(&expr)));
        assert_eq!(original.len(), copied.len());
        assert!(original.is_disjoint(&copied));
    }

    #[test]
    fn remainder_rejects_either_active_operand() {
        let mut next = 0;
        let mut ad = Ad { orig: BTreeMap::new(), next: &mut next, todo: vec![], live: HashSet::new() };
        let (x, y) = (ad.name("x", Span::NONE), ad.name("y", Span::NONE));
        let rem = ad.bin(BinOp::Rem, x, y);
        assert!(ad.d(&rem).unwrap().is_none());
        for active in ["x", "y"] {
            ad.live = HashSet::from([active.into()]);
            assert_eq!(ad.d(&rem).unwrap_err().code, Code::E307);
        }
    }
}
