//! CPU-only static diagnostics, Lipschitz sub-expression attribution, clean symbol identity,
//! and scene lints (`W_UNSCHEDULED_LAW`, `W_DISCONTINUOUS_SKY_HORIZON`).
use crate::Prog;
use loft_ir::{Sources, Span};
use loft_parse::ast::*;
use std::collections::{BTreeSet, HashMap, HashSet};

pub const LIPSCHITZ_WARN_THRESHOLD: f64 = 4.0;

#[derive(serde::Serialize, Clone, Debug, PartialEq, Eq)]
pub struct CheckWarning {
    pub code: String,
    pub span: Span,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub location: Option<String>,
    pub message: String,
    pub fix: String,
}

#[derive(serde::Serialize, Clone, Debug)]
pub struct LipschitzSite {
    pub span: Span,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub location: Option<String>,
    pub snippet: String,
    pub local_l: Option<f64>,
    pub unbounded: bool,
    pub reason: String,
}

#[derive(serde::Serialize, Clone, Debug)]
pub struct LipschitzAttribution {
    pub kind: SymbolIdentity,
    pub estimated_l: Option<f64>,
    pub exceeds_threshold: bool,
    pub top_contributors: Vec<LipschitzSite>,
}

#[derive(serde::Serialize, Clone, Debug, Default)]
pub struct StaticDiagnostics {
    pub warnings: Vec<CheckWarning>,
    pub lipschitz: Vec<LipschitzAttribution>,
}

pub fn decode_symbol_identity(symbol: &str) -> SymbolIdentity {
    if let Some((hex, name)) = symbol.strip_prefix("loft_m_").and_then(|r| r.split_once('_'))
        && !hex.is_empty() && hex.is_ascii() && hex.len().is_multiple_of(2)
        && let Some(bytes) = (0..hex.len()).step_by(2).map(|i| u8::from_str_radix(&hex[i..i + 2], 16).ok()).collect::<Option<Vec<_>>>()
        && let Ok(module) = String::from_utf8(bytes)
    {
        return SymbolIdentity { module, name: name.to_owned(), symbol: symbol.to_owned() };
    }
    SymbolIdentity { module: String::new(), name: symbol.to_owned(), symbol: symbol.to_owned() }
}

fn span_location(src: Option<&Sources>, span: Span) -> Option<String> {
    let src = src.filter(|s| usize::from(span.file) < s.files.len())?;
    let (path, line, col, _, _) = src.locate(span);
    Some(format!("{path}:{line}:{col}"))
}

fn span_snippet(src: Option<&Sources>, span: Span) -> String {
    let Some((_, text)) = src.and_then(|s| s.files.get(usize::from(span.file))) else { return String::new() };
    let (lo, hi) = ((span.lo as usize).min(text.len()), (span.hi as usize).min(text.len()));
    if lo > hi || !text.is_char_boundary(lo) || !text.is_char_boundary(hi) { return String::new(); }
    let s = text[lo..hi].split_whitespace().collect::<Vec<_>>().join(" ");
    if s.chars().count() > 120 { format!("{}...", s.chars().take(117).collect::<String>()) } else { s }
}

fn is_stdlib_span(src: Option<&Sources>, span: Span) -> bool {
    src.and_then(|s| s.files.get(usize::from(span.file)))
        .is_some_and(|(p, _)| p.starts_with("stdlib/") || p.starts_with("stdlib\\"))
}

pub fn analyze(p: &Prog<'_>, src: Option<&Sources>) -> StaticDiagnostics {
    let mut warnings = unscheduled_laws(p, src);
    warnings.extend(sky_horizon_lints(p, src));
    StaticDiagnostics { warnings, lipschitz: attribute_lipschitz(p, src, LIPSCHITZ_WARN_THRESHOLD) }
}

fn visit_passes<'a>(passes: &'a [PassDecl], f: &mut impl FnMut(&'a PassDecl)) {
    for pass in passes {
        if let Some(rep) = &pass.repeat { visit_passes(&rep.passes, f); }
        f(pass);
    }
}

pub fn unscheduled_laws(p: &Prog<'_>, src: Option<&Sources>) -> Vec<CheckWarning> {
    let mut scheduled = BTreeSet::new();
    if let Some(s) = p.schedule {
        visit_passes(&s.passes, &mut |pass| {
            if pass.verb.name == "run_laws" {
                scheduled.extend(pass.args.iter().filter_map(|a| if let ExprKind::Name(n) = &a.value.kind { Some(n.as_str()) } else { None }));
            }
        });
    }
    p.laws.iter().filter(|&(&sym, law)| !is_stdlib_span(src, law.f.name.span) && !scheduled.contains(sym)).map(|(&sym, law)| {
        let id = p.symbol_identity(sym);
        CheckWarning {
            code: "W_UNSCHEDULED_LAW".into(), span: law.f.name.span, location: span_location(src, law.f.name.span),
            message: format!("law `{}` is declared but never scheduled by `run_laws(...)`; its motion will stay frozen", id.name),
            fix: format!("add `run_laws({})` to the active schedule or remove the unused law", id.name),
        }
    }).collect()
}

fn collect_sky<'a>(p: &Prog<'a>, args: &[Arg], out: &mut BTreeSet<&'a str>) {
    for a in args {
        if a.name.as_ref().is_some_and(|n| n.name.eq_ignore_ascii_case("sky"))
            && let ExprKind::Name(n) = &a.value.kind && let Some((&k, _)) = p.fns.get_key_value(n.as_str())
        { out.insert(k); }
    }
}

pub fn sky_horizon_lints(p: &Prog<'_>, src: Option<&Sources>) -> Vec<CheckWarning> {
    let mut sky_fns = BTreeSet::new();
    if let Some(s) = p.schedule {
        visit_passes(&s.passes, &mut |pass| {
            collect_sky(p, &pass.args, &mut sky_fns);
            if let Some(res) = &pass.resources {
                for b in std::iter::once(&res.body).chain(res.tiers.iter().map(|t| &t.body)) {
                    for stmt in &b.stmts {
                        if let Stmt::Expr(Expr { kind: ExprKind::Call { args, .. }, .. }) = stmt { collect_sky(p, args, &mut sky_fns); }
                    }
                }
            }
        });
    }
    for &sym in p.fns.keys() {
        if p.symbol_identity(sym).name.to_ascii_lowercase().contains("sky") { sky_fns.insert(sym); }
    }
    let mut out = Vec::new();
    for sym in sky_fns {
        let Some(&f) = p.fns.get(sym) else { continue };
        if f.raw.is_some() || is_stdlib_span(src, f.name.span) { continue; }
        let dir_params: HashSet<String> = f.params.iter().filter(|prm| {
            matches!(prm.name.name.as_str(), "d" | "dir" | "rd" | "ray_dir")
                || prm.ty.as_ref().is_some_and(|t| matches!(t, TyExpr::Geo(Geo::Dir | Geo::Vec, _))
                    || matches!(t, TyExpr::Name(Ident { name, .. }) if matches!(name.as_str(), "vec3f" | "rgb" | "v3")))
        }).map(|prm| prm.name.name.clone()).collect();
        if dir_params.is_empty() { continue; }
        let mut ck = SkyHorizonChecker { dir_params, y_locals: HashSet::new(), has_smoothstep: false, hard_sites: Vec::new() };
        ck.block(&f.body);
        if !ck.has_smoothstep && let Some(&site) = ck.hard_sites.first() {
            let id = p.symbol_identity(sym);
            out.push(CheckWarning {
                code: "W_DISCONTINUOUS_SKY_HORIZON".into(), span: site, location: span_location(src, site),
                message: format!("sky function `{}` has a hard horizon branch at d.y == 0 without `smoothstep` blending", id.name),
                fix: "blend ground and sky across the horizon with `smoothstep(-0.05, 0.05, d.y)` instead of a hard branch at 0.0".into(),
            });
        }
    }
    out
}

struct SkyHorizonChecker { dir_params: HashSet<String>, y_locals: HashSet<String>, has_smoothstep: bool, hard_sites: Vec<Span> }

impl SkyHorizonChecker {
    fn is_zero(e: &Expr) -> bool {
        match &e.kind {
            ExprKind::Num { value, .. } => *value == 0.0,
            ExprKind::Unary(UnOp::Neg, x) => Self::is_zero(x),
            ExprKind::Unary(UnOp::Not, _) | ExprKind::Unproved { .. } | ExprKind::FiniteDiff { .. } | ExprKind::If { .. }
            | ExprKind::Bool(_) | ExprKind::String(_) | ExprKind::Name(_) | ExprKind::Member(..) | ExprKind::Index(..)
            | ExprKind::Call { .. } | ExprKind::Ctor { .. } | ExprKind::Binary(..) => false,
        }
    }
    fn is_horizon_y(&self, e: &Expr) -> bool {
        match &e.kind {
            ExprKind::Member(b, m) if m.name == "y" => matches!(&b.kind, ExprKind::Name(n) if self.dir_params.contains(n)),
            ExprKind::Name(n) => self.y_locals.contains(n),
            ExprKind::Unary(UnOp::Neg, x) => self.is_horizon_y(x),
            ExprKind::Call { callee, args } if matches!(builtin_name(&callee.name), "clamp" | "saturate") =>
                args.first().is_some_and(|a| self.is_horizon_y(&a.value)),
            ExprKind::Member(..) | ExprKind::Unary(UnOp::Not, _) | ExprKind::Call { .. } | ExprKind::Unproved { .. }
            | ExprKind::FiniteDiff { .. } | ExprKind::If { .. } | ExprKind::Num { .. } | ExprKind::Bool(_)
            | ExprKind::String(_) | ExprKind::Index(..) | ExprKind::Ctor { .. } | ExprKind::Binary(..) => false,
        }
    }
    fn is_horizon_cmp(&self, e: &Expr) -> bool {
        match &e.kind {
            ExprKind::Binary(BinOp::Lt | BinOp::Le | BinOp::Gt | BinOp::Ge | BinOp::Eq | BinOp::Ne, a, b) =>
                (self.is_horizon_y(a) && Self::is_zero(b)) || (Self::is_zero(a) && self.is_horizon_y(b)),
            ExprKind::Binary(BinOp::And | BinOp::Or, a, b) => self.is_horizon_cmp(a) || self.is_horizon_cmp(b),
            ExprKind::Unary(UnOp::Not, a) => self.is_horizon_cmp(a),
            ExprKind::Binary(BinOp::Add | BinOp::Sub | BinOp::Mul | BinOp::Div | BinOp::Rem | BinOp::BitAnd
            | BinOp::BitOr | BinOp::BitXor | BinOp::Shl | BinOp::Shr, _, _) | ExprKind::Unary(UnOp::Neg, _)
            | ExprKind::Unproved { .. } | ExprKind::FiniteDiff { .. } | ExprKind::If { .. } | ExprKind::Num { .. }
            | ExprKind::Bool(_) | ExprKind::String(_) | ExprKind::Name(_) | ExprKind::Member(..) | ExprKind::Index(..)
            | ExprKind::Call { .. } | ExprKind::Ctor { .. } => false,
        }
    }
    fn block(&mut self, b: &Block) { for s in &b.stmts { self.stmt(s); } }
    fn stmt(&mut self, s: &Stmt) {
        match s {
            Stmt::Let { name, value, .. } => { self.expr(value); if self.is_horizon_y(value) { self.y_locals.insert(name.name.clone()); } }
            Stmt::Assign { target, value, .. } => { self.expr(target); self.expr(value); }
            Stmt::Map { head, stages, .. } => { self.expr(head); for a in stages.iter().flat_map(|(_, v)| v) { self.expr(a); } }
            Stmt::Return(v, _) => { if let Some(e) = v { self.expr(e); } }
            Stmt::If { cond, then, otherwise } => {
                if self.is_horizon_cmp(cond) { self.hard_sites.push(cond.span); }
                self.expr(cond); self.block(then); if let Some(o) = otherwise { self.block(o); }
            }
            Stmt::Each { values, body, .. } => { for v in values { self.expr(v); } self.block(body); }
            Stmt::For { lo, hi, body, .. } => { self.expr(lo); self.expr(hi); self.block(body); }
            Stmt::Emit { fields, .. } => { for (_, e) in fields { self.expr(e); } }
            Stmt::ImportTable { index, .. } | Stmt::Expr(index) => self.expr(index),
        }
    }
    fn expr(&mut self, e: &Expr) {
        match &e.kind {
            ExprKind::If { condition, then, otherwise, cases } => {
                if cases.is_none() && self.is_horizon_cmp(condition) { self.hard_sites.push(e.span); }
                self.expr(condition); self.block(&then.body); self.expr(&then.value);
                self.block(&otherwise.body); self.expr(&otherwise.value);
                if let Some(c) = cases { for (_, v) in &c.rest { self.expr(v); } }
            }
            ExprKind::Call { callee, args } => {
                match builtin_name(&callee.name) {
                    "smoothstep" if args.get(2).is_some_and(|a| self.is_horizon_y(&a.value)) => self.has_smoothstep = true,
                    "select" if args.get(2).is_some_and(|a| self.is_horizon_cmp(&a.value)) => self.hard_sites.push(e.span),
                    "step" if matches!(args.as_slice(), [a, b] if (Self::is_zero(&a.value) && self.is_horizon_y(&b.value)) || (self.is_horizon_y(&a.value) && Self::is_zero(&b.value))) => self.hard_sites.push(e.span),
                    "sign" if args.first().is_some_and(|a| self.is_horizon_y(&a.value)) => self.hard_sites.push(e.span),
                    _ => {}
                }
                for a in args { self.expr(&a.value); }
            }
            ExprKind::Unproved { step_scale, body } => { self.expr(step_scale); self.block(&body.body); self.expr(&body.value); }
            ExprKind::FiniteDiff { args, .. } | ExprKind::Ctor { args, .. } => { for a in args { self.expr(&a.value); } }
            ExprKind::Member(b, _) | ExprKind::Unary(_, b) => self.expr(b),
            ExprKind::Index(a, b) | ExprKind::Binary(_, a, b) => { self.expr(a); self.expr(b); }
            ExprKind::Num { .. } | ExprKind::Bool(_) | ExprKind::String(_) | ExprKind::Name(_) => {}
        }
    }
}

pub fn attribute_lipschitz(p: &Prog<'_>, src: Option<&Sources>, threshold: f64) -> Vec<LipschitzAttribution> {
    p.kind_order.iter().filter_map(|&n| p.kinds.get(n).and_then(|k| attribute_kind_lipschitz(p, k, src, threshold))).collect()
}

pub fn attribute_kind_lipschitz(p: &Prog<'_>, kind: &KindDecl, src: Option<&Sources>, threshold: f64) -> Option<LipschitzAttribution> {
    let trace = kind.query(QueryKind::Trace)?;
    let mut analyzer = LipAnalyzer { p, kind, src, stack: Vec::new(), candidates: Vec::new() };
    let mut locals = HashMap::new();
    if let Some(pt) = trace.params.get(1) { locals.insert(pt.name.name.clone(), LipVal::spatial(1.0)); }
    let out = analyzer.eval_block(&trace.body, &mut locals);
    let mut by_span: HashMap<(u16, u32, u32), (Span, f64, String)> = HashMap::new();
    for (span, local_l, reason) in analyzer.candidates {
        let key = (span.file, span.lo, span.hi);
        let score = if local_l.is_finite() { local_l } else { f64::INFINITY };
        by_span.entry(key).and_modify(|e| {
            let cur = if e.1.is_finite() { e.1 } else { f64::INFINITY };
            if score > cur { *e = (span, local_l, reason.clone()); }
        }).or_insert((span, local_l, reason));
    }
    let mut sorted: Vec<_> = by_span.into_values().collect();
    sorted.sort_by(|a, b| {
        let k = |x: f64| if x.is_finite() { x } else { f64::INFINITY };
        k(b.1).total_cmp(&k(a.1))
    });
    let top_contributors = sorted.into_iter().take(3).map(|(span, local_l, reason)| LipschitzSite {
        span, location: span_location(src, span), snippet: span_snippet(src, span),
        local_l: local_l.is_finite().then_some(local_l), unbounded: !local_l.is_finite(), reason,
    }).collect();
    Some(LipschitzAttribution {
        kind: p.symbol_identity(&kind.name.name),
        estimated_l: out.lip.is_finite().then_some(out.lip),
        exceeds_threshold: !out.lip.is_finite() || out.lip > threshold,
        top_contributors,
    })
}

#[derive(Clone, Copy, Debug)]
struct LipVal { lip: f64, constant: Option<f64>, range: Option<(f64, f64)> }

impl LipVal {
    const fn zero() -> Self { Self { lip: 0.0, constant: Some(0.0), range: Some((0.0, 0.0)) } }
    const fn constant(v: f64) -> Self { Self { lip: 0.0, constant: Some(v), range: Some((v, v)) } }
    const fn spatial(lip: f64) -> Self { Self { lip, constant: None, range: None } }
    const fn unknown() -> Self { Self { lip: 0.0, constant: None, range: None } }
    fn mag(self) -> Option<f64> { self.constant.map(f64::abs).or_else(|| self.range.map(|(a, b)| a.abs().max(b.abs()))) }
    fn mig(self) -> Option<f64> { self.constant.map(f64::abs).or_else(|| self.range.map(|(a, b)| if a <= 0.0 && b >= 0.0 { 0.0 } else { a.abs().min(b.abs()) })) }
    fn join(self, o: Self) -> Self {
        Self {
            lip: self.lip.max(o.lip),
            constant: self.constant.zip(o.constant).and_then(|(a, b)| (a == b).then_some(a)),
            range: self.range.zip(o.range).map(|((a0, a1), (b0, b1))| (a0.min(b0), a1.max(b1))),
        }
    }
}

struct LipAnalyzer<'a> { p: &'a Prog<'a>, kind: &'a KindDecl, src: Option<&'a Sources>, stack: Vec<&'a str>, candidates: Vec<(Span, f64, String)> }

impl<'a> LipAnalyzer<'a> {
    fn record(&mut self, span: Span, l: f64, reason: impl Into<String>) {
        if !is_stdlib_span(self.src, span) { self.candidates.push((span, l, reason.into())); }
    }
    fn amp(&mut self, span: Span, l: f64, base: f64, min: f64, reason: impl FnOnce() -> String) -> LipVal {
        if l > base + 1e-6 && l > min { self.record(span, l, reason()); }
        LipVal::spatial(l)
    }
    fn eval_const(&mut self, name: &'a str) -> LipVal {
        let Some(&c) = self.p.consts.get(name) else { return LipVal::unknown() };
        if self.stack.contains(&name) { return LipVal::unknown(); }
        self.stack.push(name);
        let val = self.eval_expr(&c.value, &mut HashMap::new());
        self.stack.pop();
        LipVal { lip: 0.0, ..val }
    }
    fn eval_row_field(&mut self, name: &str) -> LipVal {
        let Some(rf) = self.kind.row.iter().find(|r| r.name.name == name) else { return LipVal::unknown() };
        let mut empty = HashMap::new();
        if let Some(r) = &rf.range && let Some(a) = self.eval_expr(&r.lo, &mut empty).constant {
            let b = r.hi.as_ref().and_then(|e| self.eval_expr(e, &mut empty).constant).unwrap_or(f64::INFINITY);
            return LipVal { lip: 0.0, constant: None, range: Some((a, b)) };
        }
        rf.default.as_ref().map_or(LipVal::unknown(), |d| LipVal { lip: 0.0, ..self.eval_expr(d, &mut empty) })
    }
    fn eval_block(&mut self, b: &'a Block, locals: &mut HashMap<String, LipVal>) -> LipVal {
        let mut ret: Option<LipVal> = None;
        for stmt in &b.stmts {
            match stmt {
                Stmt::Let { name, value, .. } => { let v = self.eval_expr(value, locals); locals.insert(name.name.clone(), v); }
                Stmt::Assign { target, value, .. } => {
                    let v = self.eval_expr(value, locals);
                    if let ExprKind::Name(n) = &target.kind { locals.insert(n.clone(), v); }
                }
                Stmt::Map { name, head, stages } => {
                    let v = self.eval_expr(head, locals);
                    for a in stages.iter().flat_map(|(_, v)| v) { self.eval_expr(a, locals); }
                    locals.insert(name.name.clone(), LipVal::spatial(v.lip));
                }
                Stmt::Return(v, _) => {
                    let val = v.as_ref().map_or(LipVal::zero(), |e| self.eval_expr(e, locals));
                    ret = Some(ret.map_or(val, |prev| prev.join(val)));
                }
                Stmt::If { cond, then, otherwise } => {
                    if self.eval_expr(cond, locals).lip > 0.0 { self.record(cond.span, f64::INFINITY, "branch condition depends on spatial query point"); }
                    let (mut yes, mut no) = (locals.clone(), locals.clone());
                    let (r1, r2) = (self.eval_block(then, &mut yes), otherwise.as_ref().map_or(LipVal::zero(), |o| self.eval_block(o, &mut no)));
                    for (k, val) in locals.iter_mut() { *val = yes.get(k).copied().unwrap_or(*val).join(no.get(k).copied().unwrap_or(*val)); }
                    if then.stmts.last().is_some_and(|s| matches!(s, Stmt::Return(..))) {
                        let j = r1.join(r2);
                        ret = Some(ret.map_or(j, |prev| prev.join(j)));
                    }
                }
                Stmt::For { lo, hi, body, .. } => {
                    self.eval_expr(lo, locals); self.eval_expr(hi, locals);
                    let mut inner = locals.clone(); self.eval_block(body, &mut inner);
                    for (k, val) in locals.iter_mut() { if let Some(next) = inner.get(k) { *val = val.join(*next); } }
                }
                Stmt::Each { values, body, .. } => {
                    for v in values { self.eval_expr(v, locals); }
                    self.eval_block(body, &mut locals.clone());
                }
                Stmt::Emit { fields, .. } => { for (_, e) in fields { self.eval_expr(e, locals); } }
                Stmt::ImportTable { index, .. } | Stmt::Expr(index) => { self.eval_expr(index, locals); }
            }
        }
        ret.unwrap_or(LipVal::zero())
    }
    fn eval_arm(&mut self, arm: &'a ExprBlock, locals: &HashMap<String, LipVal>) -> LipVal {
        let mut inner = locals.clone();
        self.eval_block(&arm.body, &mut inner);
        self.eval_expr(&arm.value, &mut inner)
    }
    fn eval_expr(&mut self, e: &'a Expr, locals: &mut HashMap<String, LipVal>) -> LipVal {
        match &e.kind {
            ExprKind::Num { value, .. } => LipVal::constant(*value),
            ExprKind::Bool(_) | ExprKind::String(_) => LipVal::unknown(),
            ExprKind::Name(n) => locals.get(n).copied().unwrap_or_else(|| if self.p.consts.contains_key(n.as_str()) { self.eval_const(n) } else { LipVal::unknown() }),
            ExprKind::Member(b, m) => if matches!(&b.kind, ExprKind::Name(n) if n == "self") { self.eval_row_field(&m.name) } else { LipVal::spatial(self.eval_expr(b, locals).lip) },
            ExprKind::Index(b, i) => { let bv = self.eval_expr(b, locals); self.eval_expr(i, locals); LipVal::spatial(bv.lip) }
            ExprKind::Unary(UnOp::Neg, x) => { let v = self.eval_expr(x, locals); LipVal { lip: v.lip, constant: v.constant.map(|c| -c), range: v.range.map(|(a, b)| (-b, -a)) } }
            ExprKind::Unary(UnOp::Not, x) => LipVal::spatial(self.eval_expr(x, locals).lip),
            ExprKind::Unproved { step_scale, .. } => LipVal::spatial(self.eval_expr(step_scale, locals).constant.filter(|&c| c > 0.0).map_or(1.0, |c| 1.0 / c)),
            ExprKind::FiniteDiff { args, .. } => LipVal::spatial(args.iter().map(|a| self.eval_expr(&a.value, locals).lip).fold(0.0, f64::max)),
            ExprKind::If { condition, then, otherwise, cases } => {
                let cv = self.eval_expr(condition, locals);
                let mut out = self.eval_arm(then, locals).join(self.eval_arm(otherwise, locals));
                if let Some(c) = cases { for (_, v) in &c.rest { out = out.join(self.eval_expr(v, locals)); } }
                if cv.lip > 0.0 { self.record(e.span, f64::INFINITY, "conditional expression branches on spatial query point"); out.lip = f64::INFINITY; }
                out
            }
            ExprKind::Ctor { args, .. } => {
                let ls: Vec<f64> = args.iter().map(|a| self.eval_expr(&a.value, locals).lip).collect();
                let combined = ls.iter().map(|x| x * x).sum::<f64>().sqrt();
                let max_arg = ls.iter().copied().fold(0.0, f64::max);
                self.amp(e.span, combined, max_arg, 2.0, || format!("vector constructor combines spatial components (L = {combined:.2})"))
            }
            ExprKind::Binary(op, a, b) => { let (va, vb) = (self.eval_expr(a, locals), self.eval_expr(b, locals)); self.eval_binary(*op, va, vb, e.span) }
            ExprKind::Call { callee, args } => { let vals: Vec<_> = args.iter().map(|a| self.eval_expr(&a.value, locals)).collect(); self.eval_call(callee, &vals, e.span) }
        }
    }
    fn eval_binary(&mut self, op: BinOp, a: LipVal, b: LipVal, span: Span) -> LipVal {
        match op {
            BinOp::Add | BinOp::Sub => {
                let l = a.lip + b.lip;
                if a.lip > 0.0 && b.lip > 0.0 && l > 1.5 { self.record(span, l, format!("sum/difference of spatial terms amplifies L ({:.2} + {:.2} = {l:.2})", a.lip, b.lip)); }
                LipVal { lip: l, constant: a.constant.zip(b.constant).map(|(x, y)| if op == BinOp::Add { x + y } else { x - y }), range: None }
            }
            BinOp::Mul => {
                if a.lip == 0.0 && b.lip == 0.0 { return LipVal { lip: 0.0, constant: a.constant.zip(b.constant).map(|(x, y)| x * y), range: None }; }
                if a.lip == 0.0 || b.lip == 0.0 {
                    let (c, s) = if a.lip == 0.0 { (a, b) } else { (b, a) };
                    let factor = c.mag().unwrap_or(1.0);
                    return self.amp(span, factor * s.lip, s.lip, 1.5, || format!("multiplication by {factor:.2} scales local L to {:.2}", factor * s.lip));
                }
                let l = a.mag().unwrap_or(2.0) * b.lip + b.mag().unwrap_or(2.0) * a.lip;
                self.record(span, l, format!("product of two spatial terms amplifies L to {l:.2}"));
                LipVal::spatial(l)
            }
            BinOp::Div => {
                if a.lip == 0.0 && b.lip == 0.0 { return LipVal { lip: 0.0, constant: a.constant.zip(b.constant).and_then(|(x, y)| (y != 0.0).then_some(x / y)), range: None }; }
                if b.lip > 0.0 { self.record(span, f64::INFINITY, "division by a spatially varying denominator"); return LipVal::spatial(f64::INFINITY); }
                let denom = b.mig().unwrap_or(0.0);
                if denom <= 0.0 { self.record(span, f64::INFINITY, "division by a denominator that can reach zero"); return LipVal::spatial(f64::INFINITY); }
                self.amp(span, a.lip / denom, a.lip, 1.5, || format!("division by {denom:.3} amplifies local L to {:.2}", a.lip / denom))
            }
            BinOp::Rem => {
                let l = if a.lip > 0.0 || b.lip > 0.0 { self.record(span, f64::INFINITY, "modulo `%` on spatial coordinate is discontinuous"); f64::INFINITY } else { 0.0 };
                LipVal::spatial(l)
            }
            BinOp::Lt | BinOp::Le | BinOp::Gt | BinOp::Ge | BinOp::Eq | BinOp::Ne
            | BinOp::And | BinOp::Or | BinOp::BitAnd | BinOp::BitOr | BinOp::BitXor
            | BinOp::Shl | BinOp::Shr => LipVal::spatial(a.lip.max(b.lip)),
        }
    }
    fn eval_call(&mut self, callee: &'a Ident, args: &[LipVal], span: Span) -> LipVal {
        if callee.name.starts_with(CSG_SMIN_PREFIX) {
            return LipVal::spatial(args.first().map_or(0.0, |v| v.lip).max(args.get(1).map_or(0.0, |v| v.lip)));
        }
        if let Some(&f) = self.p.fns.get(callee.name.as_str()) {
            if let Some(attr) = f.attrs.iter().find(|a| a.name.name == "lipschitz") { return self.eval_certified_lip(f, attr, args); }
            if !self.stack.contains(&f.name.name.as_str()) && self.stack.len() < 16 {
                self.stack.push(f.name.name.as_str());
                let mut inner = f.params.iter().zip(args).map(|(p, v)| (p.name.name.clone(), *v)).collect();
                let out = self.eval_block(&f.body, &mut inner);
                self.stack.pop();
                let max_in = args.iter().map(|v| v.lip).fold(0.0, f64::max);
                if out.lip > max_in + 1e-6 && out.lip > 2.0 {
                    let id = self.p.symbol_identity(&f.name.name);
                    self.record(span, out.lip, format!("call to `{}` amplifies L from {max_in:.2} to {:.2}", id.name, out.lip));
                }
                return out;
            }
        }
        let name = builtin_name(&callee.name);
        let (a0, a1, a2) = (args.first().copied().unwrap_or(LipVal::zero()), args.get(1).copied().unwrap_or(LipVal::zero()), args.get(2).copied().unwrap_or(LipVal::zero()));
        let max_l = args.iter().map(|v| v.lip).fold(0.0, f64::max);
        match name {
            "sin" | "cos" => {
                if a0.lip > 2.0 { self.record(span, a0.lip, format!("{name}(...) of high-frequency coordinate (L = {:.2})", a0.lip)); }
                LipVal { lip: a0.lip, constant: None, range: Some((-1.0, 1.0)) }
            }
            "smoothstep" => {
                let w = a0.constant.zip(a1.constant).map(|(e0, e1)| (e1 - e0).abs()).filter(|&w| w > 0.0).unwrap_or(1.0);
                let l = (1.5 / w) * a2.lip;
                self.amp(span, l, a2.lip, 1.5, || format!("smoothstep over narrow width {w:.4} amplifies L to {l:.2}"));
                LipVal { lip: l, constant: None, range: Some((0.0, 1.0)) }
            }
            "mix" => {
                let base = a0.lip.max(a1.lip);
                let l = if a2.lip > 0.0 { base + a0.constant.zip(a1.constant).map_or(2.0, |(x, y)| (y - x).abs()) * a2.lip } else { base };
                self.amp(span, l, base, 1.5, || format!("mix with spatially varying blend factor amplifies L to {l:.2}"))
            }
            "sqrt" if a0.lip > 0.0 => {
                let lo = a0.mig().unwrap_or(0.0);
                let l = if lo > 0.0 { a0.lip / (2.0 * lo.sqrt()) } else { f64::INFINITY };
                self.amp(span, l, a0.lip, 1.5, || "sqrt of spatial term has unbounded slope near 0 (add epsilon inside sqrt)".into())
            }
            "pow" if a0.lip > 0.0 => {
                let k = a1.constant.unwrap_or(2.0);
                let l = k.abs() * a0.lip * a0.mag().unwrap_or(1.0).powf((k - 1.0).max(0.0));
                self.amp(span, l, a0.lip, 1.5, || format!("pow(..., {k:.2}) amplifies local L to {l:.2}"))
            }
            "exp" if a0.lip > 0.0 => {
                let l = a0.range.map_or(2.0, |(_, h)| h.min(10.0)).exp() * a0.lip;
                self.amp(span, l, a0.lip, 1.5, || format!("exp(...) of spatial term amplifies L to {l:.2}"))
            }
            "tan" if a0.lip > 0.0 => { self.record(span, f64::INFINITY, "tan(...) has vertical asymptotes with unbounded Lipschitz slope"); LipVal::spatial(f64::INFINITY) }
            "floor" | "fract" | "step" | "sign" if max_l > 0.0 => {
                self.record(span, f64::INFINITY, format!("discontinuous `{name}(...)` on spatial coordinate"));
                LipVal::spatial(f64::INFINITY)
            }
            "noise2" | "noise3" | "fbm" | "fractal2" | "fractal3" => {
                let l = a0.lip * 2.0;
                if l > 2.0 { self.record(span, l, format!("`{name}(...)` amplifies scaled coordinate L to {l:.2}")); }
                LipVal { lip: l, constant: None, range: Some((-1.0, 1.0)) }
            }
            "select" if a2.lip > 0.0 => { self.record(span, f64::INFINITY, "select(...) condition depends on spatial query point"); LipVal::spatial(f64::INFINITY) }
            "select" => a0.join(a1),
            "dot" => self.amp(span, a0.lip + a1.lip, a0.lip.max(a1.lip), 1.5, || format!("dot of two spatial vectors amplifies L to {:.2}", a0.lip + a1.lip)),
            "sqrt" | "pow" | "exp" | "tan" | "floor" | "fract" | "step" | "sign" => LipVal::unknown(),
            _ => LipVal::spatial(max_l),
        }
    }
    fn eval_certified_lip(&self, f: &FnDecl, attr: &Attr, args: &[LipVal]) -> LipVal {
        let param_lip = |name: &str| f.params.iter().position(|p| p.name.name == name).and_then(|i| args.get(i)).map_or(0.0, |v| v.lip);
        let l = match attr.args.as_slice() {
            [Expr { kind: ExprKind::Name(n), .. }] => param_lip(n),
            [Expr { kind: ExprKind::Call { callee, args: cargs }, .. }] if callee.name == "max" =>
                cargs.iter().filter_map(|a| if let ExprKind::Name(n) = &a.value.kind { Some(param_lip(n)) } else { None }).fold(0.0, f64::max),
            _ => args.iter().map(|v| v.lip).fold(0.0, f64::max),
        };
        LipVal::spatial(l)
    }
}
