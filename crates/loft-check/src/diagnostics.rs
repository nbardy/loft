//! CPU-only static diagnostics, Lipschitz sub-expression attribution, clean symbol identity,
//! and high-leverage scene lints (`W_UNSCHEDULED_LAW`, `W_DISCONTINUOUS_SKY_HORIZON`).
use crate::Prog;
use loft_ir::{Sources, Span};
use loft_parse::ast::*;
use std::collections::{BTreeSet, HashMap, HashSet};

/// Default threshold above which `derived L` attribution flags a kind.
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
    /// Estimated local Lipschitz factor (`None` when unbounded/discontinuous).
    pub local_l: Option<f64>,
    pub unbounded: bool,
    pub reason: String,
}

#[derive(serde::Serialize, Clone, Debug)]
pub struct LipschitzAttribution {
    pub kind: SymbolIdentity,
    /// Static estimated upper bound for L (`None` when unbounded).
    pub estimated_l: Option<f64>,
    pub exceeds_threshold: bool,
    /// Top-3 highest-L sub-expressions in the kind's `trace` query.
    pub top_contributors: Vec<LipschitzSite>,
}

#[derive(serde::Serialize, Clone, Debug, Default)]
pub struct StaticDiagnostics {
    pub warnings: Vec<CheckWarning>,
    pub lipschitz: Vec<LipschitzAttribution>,
}

/// Decode a mangled symbol (`loft_m_<hex>_<name>`) into clean `(module, name, symbol)` metadata.
pub fn decode_symbol_identity(symbol: &str) -> SymbolIdentity {
    if let Some(rest) = symbol.strip_prefix("loft_m_")
        && let Some((hex, name)) = rest.split_once('_')
        && hex.len().is_multiple_of(2)
        && !hex.is_empty()
        && hex.bytes().all(|b| b.is_ascii_hexdigit())
    {
        let mut bytes = Vec::with_capacity(hex.len() / 2);
        let raw = hex.as_bytes();
        let mut ok = true;
        let mut i = 0;
        while i < raw.len() {
            if let Ok(s) = std::str::from_utf8(&raw[i..i + 2])
                && let Ok(byte) = u8::from_str_radix(s, 16)
            {
                bytes.push(byte);
            } else {
                ok = false;
                break;
            }
            i += 2;
        }
        if ok && let Ok(module) = String::from_utf8(bytes) {
            return SymbolIdentity { module, name: name.to_owned(), symbol: symbol.to_owned() };
        }
    }
    SymbolIdentity { module: String::new(), name: symbol.to_owned(), symbol: symbol.to_owned() }
}

fn span_location(src: Option<&Sources>, span: Span) -> Option<String> {
    let src = src?;
    if usize::from(span.file) >= src.files.len() {
        return None;
    }
    let (path, line, col, _, _) = src.locate(span);
    Some(format!("{path}:{line}:{col}"))
}

fn span_snippet(src: Option<&Sources>, span: Span) -> String {
    let Some(src) = src else { return String::new() };
    let Some((_, text)) = src.files.get(usize::from(span.file)) else { return String::new() };
    let lo = (span.lo as usize).min(text.len());
    let hi = (span.hi as usize).min(text.len()).max(lo);
    if !text.is_char_boundary(lo) || !text.is_char_boundary(hi) {
        return String::new();
    }
    let collapsed = text[lo..hi].split_whitespace().collect::<Vec<_>>().join(" ");
    if collapsed.chars().count() > 120 {
        let mut out: String = collapsed.chars().take(117).collect();
        out.push_str("...");
        out
    } else {
        collapsed
    }
}

fn is_stdlib_span(src: Option<&Sources>, span: Span) -> bool {
    src.and_then(|s| s.files.get(usize::from(span.file)))
        .is_some_and(|(path, _)| path.starts_with("stdlib/") || path.starts_with("stdlib\\"))
}

/// Run all CPU-only static warnings and Lipschitz attribution on a checked program.
pub fn analyze(p: &Prog<'_>, src: Option<&Sources>) -> StaticDiagnostics {
    let mut warnings = unscheduled_laws(p, src);
    warnings.extend(sky_horizon_lints(p, src));
    let lipschitz = attribute_lipschitz(p, src, LIPSCHITZ_WARN_THRESHOLD);
    StaticDiagnostics { warnings, lipschitz }
}

/// Warn on any authored `law` that is never invoked by `run_laws(...)` in the active schedule.
pub fn unscheduled_laws(p: &Prog<'_>, src: Option<&Sources>) -> Vec<CheckWarning> {
    let mut scheduled: BTreeSet<&str> = BTreeSet::new();
    if let Some(sched) = p.schedule {
        collect_scheduled_laws(&sched.passes, &mut scheduled);
    }
    let mut out = Vec::new();
    for (&sym, law) in &p.laws {
        if is_stdlib_span(src, law.f.name.span) {
            continue;
        }
        if !scheduled.contains(sym) {
            let id = p.symbol_identity(sym);
            out.push(CheckWarning {
                code: "W_UNSCHEDULED_LAW".into(),
                span: law.f.name.span,
                location: span_location(src, law.f.name.span),
                message: format!("law `{}` is declared but never scheduled by `run_laws(...)`; its motion will stay frozen", id.name),
                fix: format!("add `run_laws({})` to the active schedule or remove the unused law", id.name),
            });
        }
    }
    out
}

fn collect_scheduled_laws<'a>(passes: &'a [PassDecl], out: &mut BTreeSet<&'a str>) {
    for pass in passes {
        if let Some(rep) = &pass.repeat {
            collect_scheduled_laws(&rep.passes, out);
        }
        if pass.verb.name == "run_laws" {
            for arg in &pass.args {
                if let ExprKind::Name(n) = &arg.value.kind {
                    out.insert(n.as_str());
                }
            }
        }
    }
}

/// Warn on user-authored sky functions that perform a hard step/branch at `d.y == 0` without `smoothstep`.
pub fn sky_horizon_lints(p: &Prog<'_>, src: Option<&Sources>) -> Vec<CheckWarning> {
    let mut sky_fns: BTreeSet<&str> = BTreeSet::new();
    if let Some(sched) = p.schedule {
        collect_schedule_sky_fns(&sched.passes, p, &mut sky_fns);
    }
    for &sym in p.fns.keys() {
        let id = p.symbol_identity(sym);
        if id.name.to_ascii_lowercase().contains("sky") {
            sky_fns.insert(sym);
        }
    }
    let mut out = Vec::new();
    for sym in sky_fns {
        let Some(&f) = p.fns.get(sym) else { continue };
        if f.raw.is_some() || is_stdlib_span(src, f.name.span) {
            continue;
        }
        let dir_params: HashSet<String> = f.params.iter()
            .filter(|prm| {
                matches!(prm.name.name.as_str(), "d" | "dir" | "rd" | "ray_dir")
                    || prm.ty.as_ref().is_some_and(|t| {
                        matches!(t, TyExpr::Geo(Geo::Dir | Geo::Vec, _))
                            || matches!(t, TyExpr::Name(Ident { name, .. }) if matches!(name.as_str(), "vec3f" | "rgb" | "v3"))
                    })
            })
            .map(|prm| prm.name.name.clone())
            .collect();
        if dir_params.is_empty() {
            continue;
        }
        let mut checker = SkyHorizonChecker { dir_params, y_locals: HashSet::new(), has_smoothstep: false, hard_sites: Vec::new() };
        checker.block(&f.body);
        if !checker.has_smoothstep && let Some(&site) = checker.hard_sites.first() {
            let id = p.symbol_identity(sym);
            out.push(CheckWarning {
                code: "W_DISCONTINUOUS_SKY_HORIZON".into(),
                span: site,
                location: span_location(src, site),
                message: format!("sky function `{}` has a hard horizon branch at d.y == 0 without `smoothstep` blending", id.name),
                fix: "blend ground and sky across the horizon with `smoothstep(-0.05, 0.05, d.y)` instead of a hard branch at 0.0".into(),
            });
        }
    }
    out
}

fn collect_schedule_sky_fns<'a>(passes: &'a [PassDecl], p: &Prog<'a>, out: &mut BTreeSet<&'a str>) {
    for pass in passes {
        if let Some(rep) = &pass.repeat {
            collect_schedule_sky_fns(&rep.passes, p, out);
        }
        for arg in &pass.args {
            if arg.name.as_ref().is_some_and(|n| n.name.eq_ignore_ascii_case("sky"))
                && let ExprKind::Name(n) = &arg.value.kind
                && p.fns.contains_key(n.as_str())
            {
                out.insert(n.as_str());
            }
        }
        if let Some(res) = &pass.resources {
            let blocks = std::iter::once(&res.body).chain(res.tiers.iter().map(|t| &t.body));
            for block in blocks {
                for stmt in &block.stmts {
                    if let Stmt::Expr(Expr { kind: ExprKind::Call { args, .. }, .. }) = stmt {
                        for arg in args {
                            if arg.name.as_ref().is_some_and(|n| n.name.eq_ignore_ascii_case("sky"))
                                && let ExprKind::Name(n) = &arg.value.kind
                                && p.fns.contains_key(n.as_str())
                            {
                                out.insert(n.as_str());
                            }
                        }
                    }
                }
            }
        }
    }
}

struct SkyHorizonChecker {
    dir_params: HashSet<String>,
    y_locals: HashSet<String>,
    has_smoothstep: bool,
    hard_sites: Vec<Span>,
}

impl SkyHorizonChecker {
    fn is_zero(e: &Expr) -> bool {
        match &e.kind {
            ExprKind::Num { value, .. } => *value == 0.0,
            ExprKind::Unary(UnOp::Neg, inner) => Self::is_zero(inner),
            ExprKind::Unary(UnOp::Not, _) | ExprKind::Unproved { .. } | ExprKind::FiniteDiff { .. }
            | ExprKind::If { .. } | ExprKind::Bool(_) | ExprKind::String(_) | ExprKind::Name(_)
            | ExprKind::Member(..) | ExprKind::Index(..) | ExprKind::Call { .. } | ExprKind::Ctor { .. }
            | ExprKind::Binary(..) => false,
        }
    }

    fn is_horizon_y(&self, e: &Expr) -> bool {
        match &e.kind {
            ExprKind::Member(base, m) if m.name == "y" => {
                matches!(&base.kind, ExprKind::Name(n) if self.dir_params.contains(n))
            }
            ExprKind::Name(n) => self.y_locals.contains(n),
            ExprKind::Unary(UnOp::Neg, inner) => self.is_horizon_y(inner),
            ExprKind::Call { callee, args } if matches!(builtin_name(&callee.name), "clamp" | "saturate") => {
                args.first().is_some_and(|a| self.is_horizon_y(&a.value))
            }
            ExprKind::Member(..) | ExprKind::Unary(UnOp::Not, _) | ExprKind::Call { .. }
            | ExprKind::Unproved { .. } | ExprKind::FiniteDiff { .. } | ExprKind::If { .. }
            | ExprKind::Num { .. } | ExprKind::Bool(_) | ExprKind::String(_) | ExprKind::Index(..)
            | ExprKind::Ctor { .. } | ExprKind::Binary(..) => false,
        }
    }

    fn is_horizon_cmp(&self, e: &Expr) -> bool {
        match &e.kind {
            ExprKind::Binary(BinOp::Lt | BinOp::Le | BinOp::Gt | BinOp::Ge | BinOp::Eq | BinOp::Ne, a, b) => {
                (self.is_horizon_y(a) && Self::is_zero(b)) || (Self::is_zero(a) && self.is_horizon_y(b))
            }
            ExprKind::Binary(BinOp::And | BinOp::Or, a, b) => self.is_horizon_cmp(a) || self.is_horizon_cmp(b),
            ExprKind::Unary(UnOp::Not, a) => self.is_horizon_cmp(a),
            ExprKind::Binary(BinOp::Add | BinOp::Sub | BinOp::Mul | BinOp::Div | BinOp::Rem
            | BinOp::BitAnd | BinOp::BitOr | BinOp::BitXor | BinOp::Shl | BinOp::Shr, _, _)
            | ExprKind::Unary(UnOp::Neg, _) | ExprKind::Unproved { .. } | ExprKind::FiniteDiff { .. }
            | ExprKind::If { .. } | ExprKind::Num { .. } | ExprKind::Bool(_) | ExprKind::String(_)
            | ExprKind::Name(_) | ExprKind::Member(..) | ExprKind::Index(..) | ExprKind::Call { .. }
            | ExprKind::Ctor { .. } => false,
        }
    }

    fn block(&mut self, b: &Block) {
        for stmt in &b.stmts { self.stmt(stmt); }
    }

    fn stmt(&mut self, s: &Stmt) {
        match s {
            Stmt::Let { name, value, .. } => {
                self.expr(value);
                if self.is_horizon_y(value) {
                    self.y_locals.insert(name.name.clone());
                }
            }
            Stmt::Assign { target, value, .. } => { self.expr(target); self.expr(value); }
            Stmt::Map { head, stages, .. } => {
                self.expr(head);
                for (_, args) in stages { for a in args { self.expr(a); } }
            }
            Stmt::Return(v, _) => { if let Some(e) = v { self.expr(e); } }
            Stmt::If { cond, then, otherwise } => {
                if self.is_horizon_cmp(cond) { self.hard_sites.push(cond.span); }
                self.expr(cond);
                self.block(then);
                if let Some(o) = otherwise { self.block(o); }
            }
            Stmt::Each { values, body, .. } => {
                for v in values { self.expr(v); }
                self.block(body);
            }
            Stmt::For { lo, hi, body, .. } => {
                self.expr(lo); self.expr(hi); self.block(body);
            }
            Stmt::Emit { fields, .. } => { for (_, e) in fields { self.expr(e); } }
            Stmt::ImportTable { index, .. } => self.expr(index),
            Stmt::Expr(e) => self.expr(e),
        }
    }

    fn expr(&mut self, e: &Expr) {
        match &e.kind {
            ExprKind::If { condition, then, otherwise, cases } => {
                if cases.is_none() && self.is_horizon_cmp(condition) {
                    self.hard_sites.push(e.span);
                }
                self.expr(condition);
                self.block(&then.body); self.expr(&then.value);
                self.block(&otherwise.body); self.expr(&otherwise.value);
                if let Some(c) = cases {
                    for (_, v) in &c.rest { self.expr(v); }
                }
            }
            ExprKind::Call { callee, args } => {
                match builtin_name(&callee.name) {
                    "smoothstep" => {
                        if args.get(2).is_some_and(|a| self.is_horizon_y(&a.value)) {
                            self.has_smoothstep = true;
                        }
                    }
                    "select" => {
                        if args.get(2).is_some_and(|a| self.is_horizon_cmp(&a.value)) {
                            self.hard_sites.push(e.span);
                        }
                    }
                    "step" => {
                        if let [a, b] = args.as_slice()
                            && ((Self::is_zero(&a.value) && self.is_horizon_y(&b.value))
                                || (self.is_horizon_y(&a.value) && Self::is_zero(&b.value)))
                        {
                            self.hard_sites.push(e.span);
                        }
                    }
                    "sign" => {
                        if args.first().is_some_and(|a| self.is_horizon_y(&a.value)) {
                            self.hard_sites.push(e.span);
                        }
                    }
                    _ => {}
                }
                for a in args { self.expr(&a.value); }
            }
            ExprKind::Unproved { step_scale, body } => {
                self.expr(step_scale); self.block(&body.body); self.expr(&body.value);
            }
            ExprKind::FiniteDiff { args, .. } | ExprKind::Ctor { args, .. } => {
                for a in args { self.expr(&a.value); }
            }
            ExprKind::Member(b, _) | ExprKind::Unary(_, b) => self.expr(b),
            ExprKind::Index(a, b) | ExprKind::Binary(_, a, b) => { self.expr(a); self.expr(b); }
            ExprKind::Num { .. } | ExprKind::Bool(_) | ExprKind::String(_) | ExprKind::Name(_) => {}
        }
    }
}

/// Attribute high Lipschitz factors (`derived L > threshold`) across all traced kinds in the program.
pub fn attribute_lipschitz(p: &Prog<'_>, src: Option<&Sources>, threshold: f64) -> Vec<LipschitzAttribution> {
    p.kind_order.iter()
        .filter_map(|&name| p.kinds.get(name).and_then(|k| attribute_kind_lipschitz(p, k, src, threshold)))
        .collect()
}

/// Static sub-expression Lipschitz attribution for one kind's `trace` query (top-3 contributors).
pub fn attribute_kind_lipschitz(
    p: &Prog<'_>,
    kind: &KindDecl,
    src: Option<&Sources>,
    threshold: f64,
) -> Option<LipschitzAttribution> {
    let trace = kind.query(QueryKind::Trace)?;
    let mut analyzer = LipAnalyzer {
        p,
        kind,
        src,
        stack: Vec::new(),
        candidates: Vec::new(),
    };
    let mut locals = HashMap::new();
    if let Some(pt) = trace.params.get(1) {
        locals.insert(pt.name.name.clone(), LipVal::spatial(1.0));
    }
    let out = analyzer.eval_block(&trace.body, &mut locals);
    let estimated_l = out.lip.is_finite().then_some(out.lip);
    let exceeds_threshold = !out.lip.is_finite() || out.lip > threshold;

    // Deduplicate by exact span (keeping the strongest attribution per span) and return top-3.
    let mut by_span: HashMap<(u16, u32, u32), LipCandidate> = HashMap::new();
    for cand in analyzer.candidates {
        let key = (cand.span.file, cand.span.lo, cand.span.hi);
        by_span.entry(key).and_modify(|existing| {
            if cand.sort_key() > existing.sort_key() { *existing = cand.clone(); }
        }).or_insert(cand);
    }
    let mut sorted: Vec<_> = by_span.into_values().collect();
    sorted.sort_by(|a, b| b.sort_key().total_cmp(&a.sort_key()));
    let top_contributors = sorted.into_iter().take(3).map(|c| LipschitzSite {
        span: c.span,
        location: span_location(src, c.span),
        snippet: span_snippet(src, c.span),
        local_l: c.local_l.is_finite().then_some(c.local_l),
        unbounded: !c.local_l.is_finite(),
        reason: c.reason,
    }).collect();

    Some(LipschitzAttribution {
        kind: p.kind_identity(&kind.name.name),
        estimated_l,
        exceeds_threshold,
        top_contributors,
    })
}

#[derive(Clone, Copy, Debug)]
struct LipVal {
    lip: f64,
    constant: Option<f64>,
    range: Option<(f64, f64)>,
}

impl LipVal {
    const fn zero() -> Self { Self { lip: 0.0, constant: Some(0.0), range: Some((0.0, 0.0)) } }
    const fn constant(v: f64) -> Self { Self { lip: 0.0, constant: Some(v), range: Some((v, v)) } }
    const fn spatial(lip: f64) -> Self { Self { lip, constant: None, range: None } }
    const fn unknown_const() -> Self { Self { lip: 0.0, constant: None, range: None } }

    fn mag(self) -> Option<f64> {
        if let Some(c) = self.constant { return Some(c.abs()); }
        self.range.map(|(lo, hi)| lo.abs().max(hi.abs()))
    }

    fn mig(self) -> Option<f64> {
        if let Some(c) = self.constant { return Some(c.abs()); }
        self.range.map(|(lo, hi)| if lo <= 0.0 && hi >= 0.0 { 0.0 } else { lo.abs().min(hi.abs()) })
    }

    fn join(self, other: Self) -> Self {
        let constant = self.constant.zip(other.constant).and_then(|(a, b)| (a == b).then_some(a));
        let range = self.range.zip(other.range).map(|((a0, a1), (b0, b1))| (a0.min(b0), a1.max(b1)));
        Self { lip: self.lip.max(other.lip), constant, range }
    }
}

#[derive(Clone)]
struct LipCandidate {
    span: Span,
    local_l: f64,
    reason: String,
}

impl LipCandidate {
    fn sort_key(&self) -> f64 {
        if self.local_l.is_finite() { self.local_l } else { f64::INFINITY }
    }
}

struct LipAnalyzer<'a> {
    p: &'a Prog<'a>,
    kind: &'a KindDecl,
    src: Option<&'a Sources>,
    stack: Vec<&'a str>,
    candidates: Vec<LipCandidate>,
}

impl<'a> LipAnalyzer<'a> {
    fn record(&mut self, span: Span, local_l: f64, reason: impl Into<String>) {
        if !is_stdlib_span(self.src, span) {
            self.candidates.push(LipCandidate { span, local_l, reason: reason.into() });
        }
    }

    fn eval_const(&mut self, name: &'a str) -> LipVal {
        let Some(&c) = self.p.consts.get(name) else { return LipVal::unknown_const() };
        if self.stack.contains(&name) { return LipVal::unknown_const(); }
        self.stack.push(name);
        let mut empty = HashMap::new();
        let val = self.eval_expr(&c.value, &mut empty);
        self.stack.pop();
        LipVal { lip: 0.0, ..val }
    }

    fn eval_row_field(&mut self, field_name: &str) -> LipVal {
        let Some(rf) = self.kind.row.iter().find(|r| r.name.name == field_name) else {
            return LipVal::unknown_const();
        };
        if let Some(range) = &rf.range {
            let mut empty = HashMap::new();
            let lo = self.eval_expr(&range.lo, &mut empty).constant;
            let hi = range.hi.as_ref().and_then(|e| self.eval_expr(e, &mut empty).constant);
            if let (Some(a), Some(b)) = (lo, hi) {
                return LipVal { lip: 0.0, constant: None, range: Some((a, b)) };
            }
            if let Some(a) = lo {
                return LipVal { lip: 0.0, constant: None, range: Some((a, f64::INFINITY)) };
            }
        }
        if let Some(def) = &rf.default {
            let mut empty = HashMap::new();
            let v = self.eval_expr(def, &mut empty);
            return LipVal { lip: 0.0, ..v };
        }
        LipVal::unknown_const()
    }

    fn eval_block(&mut self, b: &'a Block, locals: &mut HashMap<String, LipVal>) -> LipVal {
        let mut ret: Option<LipVal> = None;
        for stmt in &b.stmts {
            match stmt {
                Stmt::Let { name, value, .. } => {
                    let v = self.eval_expr(value, locals);
                    locals.insert(name.name.clone(), v);
                }
                Stmt::Assign { target, value, .. } => {
                    let v = self.eval_expr(value, locals);
                    if let ExprKind::Name(n) = &target.kind {
                        locals.insert(n.clone(), v);
                    }
                }
                Stmt::Map { name, head, stages } => {
                    let v = self.eval_expr(head, locals);
                    for (_, args) in stages {
                        for a in args { self.eval_expr(a, locals); }
                    }
                    // Map stages (mirror_x, translate, rot_x/y/z) are isometries.
                    locals.insert(name.name.clone(), LipVal::spatial(v.lip));
                }
                Stmt::Return(v, _) => {
                    let val = v.as_ref().map_or(LipVal::zero(), |e| self.eval_expr(e, locals));
                    ret = Some(match ret { Some(prev) => prev.join(val), None => val });
                }
                Stmt::If { cond, then, otherwise } => {
                    let cv = self.eval_expr(cond, locals);
                    let mut yes = locals.clone();
                    let mut no = locals.clone();
                    let r1 = self.eval_block(then, &mut yes);
                    let r2 = otherwise.as_ref().map_or(LipVal::zero(), |o| self.eval_block(o, &mut no));
                    if cv.lip > 0.0 {
                        self.record(cond.span, f64::INFINITY, "branch condition depends on spatial query point");
                    }
                    for (k, val) in locals.iter_mut() {
                        let a = yes.get(k).copied().unwrap_or(*val);
                        let b = no.get(k).copied().unwrap_or(*val);
                        *val = a.join(b);
                    }
                    if then.stmts.last().is_some_and(|s| matches!(s, Stmt::Return(..))) {
                        let joined = r1.join(r2);
                        ret = Some(match ret { Some(prev) => prev.join(joined), None => joined });
                    }
                }
                Stmt::For { lo, hi, body, .. } => {
                    self.eval_expr(lo, locals);
                    self.eval_expr(hi, locals);
                    let mut inner = locals.clone();
                    self.eval_block(body, &mut inner);
                    for (k, val) in locals.iter_mut() {
                        if let Some(next) = inner.get(k) { *val = val.join(*next); }
                    }
                }
                Stmt::Each { values, body, .. } => {
                    for v in values { self.eval_expr(v, locals); }
                    let mut inner = locals.clone();
                    self.eval_block(body, &mut inner);
                }
                Stmt::Emit { fields, .. } => { for (_, e) in fields { self.eval_expr(e, locals); } }
                Stmt::ImportTable { index, .. } => { self.eval_expr(index, locals); }
                Stmt::Expr(e) => { self.eval_expr(e, locals); }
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
            ExprKind::Bool(_) | ExprKind::String(_) => LipVal::unknown_const(),
            ExprKind::Name(n) => {
                if let Some(&v) = locals.get(n) { return v; }
                if self.p.consts.contains_key(n.as_str()) { return self.eval_const(n); }
                LipVal::unknown_const()
            }
            ExprKind::Member(base, m) => {
                if matches!(&base.kind, ExprKind::Name(n) if n == "self") {
                    return self.eval_row_field(&m.name);
                }
                let bv = self.eval_expr(base, locals);
                LipVal::spatial(bv.lip)
            }
            ExprKind::Index(base, idx) => {
                let bv = self.eval_expr(base, locals);
                let _ = self.eval_expr(idx, locals);
                LipVal::spatial(bv.lip)
            }
            ExprKind::Unary(UnOp::Neg, x) => {
                let v = self.eval_expr(x, locals);
                LipVal {
                    lip: v.lip,
                    constant: v.constant.map(|c| -c),
                    range: v.range.map(|(lo, hi)| (-hi, -lo)),
                }
            }
            ExprKind::Unary(UnOp::Not, x) => {
                let v = self.eval_expr(x, locals);
                LipVal::spatial(v.lip)
            }
            ExprKind::Unproved { step_scale, .. } => {
                // Respect author opt-out boundary.
                let s = self.eval_expr(step_scale, locals);
                let l = s.constant.filter(|&c| c > 0.0).map_or(1.0, |c| 1.0 / c);
                LipVal::spatial(l)
            }
            ExprKind::FiniteDiff { args, .. } => {
                let max_l = args.iter().map(|a| self.eval_expr(&a.value, locals).lip).fold(0.0, f64::max);
                LipVal::spatial(max_l)
            }
            ExprKind::If { condition, then, otherwise, cases } => {
                let cv = self.eval_expr(condition, locals);
                let a = self.eval_arm(then, locals);
                let b = self.eval_arm(otherwise, locals);
                let mut out = a.join(b);
                if let Some(c) = cases {
                    for (_, v) in &c.rest { out = out.join(self.eval_expr(v, locals)); }
                }
                if cv.lip > 0.0 {
                    self.record(e.span, f64::INFINITY, "conditional expression branches on spatial query point");
                    out.lip = f64::INFINITY;
                }
                out
            }
            ExprKind::Ctor { args, .. } => {
                let ls: Vec<f64> = args.iter().map(|a| self.eval_expr(&a.value, locals).lip).collect();
                let sq: f64 = ls.iter().map(|x| x * x).sum();
                let combined = sq.sqrt();
                let max_arg = ls.iter().copied().fold(0.0, f64::max);
                if combined > max_arg + 1e-6 && combined > 2.0 {
                    self.record(e.span, combined, format!("vector constructor combines spatial components (L = {combined:.2})"));
                }
                LipVal::spatial(combined)
            }
            ExprKind::Binary(op, a, b) => {
                let va = self.eval_expr(a, locals);
                let vb = self.eval_expr(b, locals);
                self.eval_binary(*op, va, vb, e.span)
            }
            ExprKind::Call { callee, args } => {
                let vals: Vec<LipVal> = args.iter().map(|a| self.eval_expr(&a.value, locals)).collect();
                self.eval_call(callee, &vals, e.span)
            }
        }
    }

    fn eval_binary(&mut self, op: BinOp, a: LipVal, b: LipVal, span: Span) -> LipVal {
        match op {
            BinOp::Add | BinOp::Sub => {
                let l = a.lip + b.lip;
                if a.lip > 0.0 && b.lip > 0.0 && l > 1.5 {
                    self.record(span, l, format!("sum/difference of spatial terms amplifies L ({:.2} + {:.2} = {l:.2})", a.lip, b.lip));
                }
                let constant = a.constant.zip(b.constant).map(|(x, y)| if op == BinOp::Add { x + y } else { x - y });
                LipVal { lip: l, constant, range: None }
            }
            BinOp::Mul => {
                let constant = a.constant.zip(b.constant).map(|(x, y)| x * y);
                if a.lip == 0.0 && b.lip == 0.0 {
                    return LipVal { lip: 0.0, constant, range: None };
                }
                if a.lip == 0.0 {
                    let factor = a.mag().unwrap_or(1.0);
                    let l = factor * b.lip;
                    if l > b.lip + 1e-6 && l > 1.5 {
                        self.record(span, l, format!("multiplication by {factor:.2} scales local L to {l:.2}"));
                    }
                    return LipVal { lip: l, constant: None, range: None };
                }
                if b.lip == 0.0 {
                    let factor = b.mag().unwrap_or(1.0);
                    let l = factor * a.lip;
                    if l > a.lip + 1e-6 && l > 1.5 {
                        self.record(span, l, format!("multiplication by {factor:.2} scales local L to {l:.2}"));
                    }
                    return LipVal { lip: l, constant: None, range: None };
                }
                let ma = a.mag().unwrap_or(2.0);
                let mb = b.mag().unwrap_or(2.0);
                let l = ma * b.lip + mb * a.lip;
                self.record(span, l, format!("product of two spatial terms amplifies L to {l:.2}"));
                LipVal::spatial(l)
            }
            BinOp::Div => {
                if a.lip == 0.0 && b.lip == 0.0 {
                    let constant = a.constant.zip(b.constant).and_then(|(x, y)| (y != 0.0).then_some(x / y));
                    return LipVal { lip: 0.0, constant, range: None };
                }
                if b.lip > 0.0 {
                    self.record(span, f64::INFINITY, "division by a spatially varying denominator");
                    return LipVal::spatial(f64::INFINITY);
                }
                let denom = b.mig().unwrap_or(0.0);
                if denom <= 0.0 {
                    self.record(span, f64::INFINITY, "division by a denominator that can reach zero");
                    return LipVal::spatial(f64::INFINITY);
                }
                let l = a.lip / denom;
                if l > a.lip + 1e-6 && l > 1.5 {
                    self.record(span, l, format!("division by {denom:.3} amplifies local L to {l:.2}"));
                }
                LipVal::spatial(l)
            }
            BinOp::Rem => {
                let l = if a.lip > 0.0 || b.lip > 0.0 { f64::INFINITY } else { 0.0 };
                if !l.is_finite() {
                    self.record(span, l, "modulo `%` on spatial coordinate is discontinuous");
                }
                LipVal::spatial(l)
            }
            BinOp::Lt | BinOp::Le | BinOp::Gt | BinOp::Ge | BinOp::Eq | BinOp::Ne
            | BinOp::And | BinOp::Or | BinOp::BitAnd | BinOp::BitOr | BinOp::BitXor
            | BinOp::Shl | BinOp::Shr => LipVal::spatial(a.lip.max(b.lip)),
        }
    }

    fn eval_call(&mut self, callee: &'a Ident, args: &[LipVal], span: Span) -> LipVal {
        if callee.name.starts_with(CSG_SMIN_PREFIX) {
            let l = args.first().map_or(0.0, |v| v.lip).max(args.get(1).map_or(0.0, |v| v.lip));
            return LipVal::spatial(l);
        }
        if let Some(&f) = self.p.fns.get(callee.name.as_str()) {
            if let Some(attr) = f.attrs.iter().find(|a| a.name.name == "lipschitz") {
                return self.eval_certified_lip(f, attr, args);
            }
            if !self.stack.contains(&f.name.name.as_str()) && self.stack.len() < 16 {
                self.stack.push(f.name.name.as_str());
                let mut inner = HashMap::new();
                for (prm, val) in f.params.iter().zip(args) {
                    inner.insert(prm.name.name.clone(), *val);
                }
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
        let a0 = args.first().copied().unwrap_or(LipVal::zero());
        let a1 = args.get(1).copied().unwrap_or(LipVal::zero());
        let a2 = args.get(2).copied().unwrap_or(LipVal::zero());
        match name {
            "min" | "max" | "abs" | "clamp" | "length" | "distance" | "dist" | "saturate" => {
                let l = args.iter().map(|v| v.lip).fold(0.0, f64::max);
                LipVal::spatial(l)
            }
            "sin" | "cos" => {
                if a0.lip > 2.0 {
                    self.record(span, a0.lip, format!("{name}(...) of high-frequency coordinate (L = {:.2})", a0.lip));
                }
                LipVal { lip: a0.lip, constant: None, range: Some((-1.0, 1.0)) }
            }
            "smoothstep" => {
                let width = a0.constant.zip(a1.constant)
                    .map(|(e0, e1)| (e1 - e0).abs())
                    .filter(|&w| w > 0.0)
                    .unwrap_or(1.0);
                let l = (1.5 / width) * a2.lip;
                if l > a2.lip + 1e-6 && l > 1.5 {
                    self.record(span, l, format!("smoothstep over narrow width {width:.4} amplifies L to {l:.2}"));
                }
                LipVal { lip: l, constant: None, range: Some((0.0, 1.0)) }
            }
            "mix" => {
                let base = a0.lip.max(a1.lip);
                let l = if a2.lip > 0.0 {
                    let delta = a0.constant.zip(a1.constant).map_or(2.0, |(x, y)| (y - x).abs());
                    base + delta * a2.lip
                } else {
                    base
                };
                if l > base + 1e-6 && l > 1.5 {
                    self.record(span, l, format!("mix with spatially varying blend factor amplifies L to {l:.2}"));
                }
                LipVal::spatial(l)
            }
            "sqrt" => {
                if a0.lip > 0.0 {
                    let lo = a0.mig().unwrap_or(0.0);
                    let l = if lo > 0.0 { a0.lip / (2.0 * lo.sqrt()) } else { f64::INFINITY };
                    if l > a0.lip + 1e-6 && l > 1.5 {
                        self.record(span, l, "sqrt of spatial term has unbounded slope near 0 (add epsilon inside sqrt)");
                    }
                    LipVal::spatial(l)
                } else {
                    LipVal::unknown_const()
                }
            }
            "pow" => {
                if a0.lip > 0.0 {
                    let k = a1.constant.unwrap_or(2.0);
                    let l = k.abs() * a0.lip * a0.mag().unwrap_or(1.0).powf((k - 1.0).max(0.0));
                    if l > a0.lip + 1e-6 && l > 1.5 {
                        self.record(span, l, format!("pow(..., {k:.2}) amplifies local L to {l:.2}"));
                    }
                    LipVal::spatial(l)
                } else {
                    LipVal::unknown_const()
                }
            }
            "exp" => {
                if a0.lip > 0.0 {
                    let hi = a0.range.map_or(2.0, |(_, h)| h.min(10.0));
                    let l = hi.exp() * a0.lip;
                    self.record(span, l, format!("exp(...) of spatial term amplifies L to {l:.2}"));
                    LipVal::spatial(l)
                } else {
                    LipVal::unknown_const()
                }
            }
            "tan" => {
                if a0.lip > 0.0 {
                    self.record(span, f64::INFINITY, "tan(...) has vertical asymptotes with unbounded Lipschitz slope");
                    LipVal::spatial(f64::INFINITY)
                } else {
                    LipVal::unknown_const()
                }
            }
            "floor" | "fract" | "step" | "sign" => {
                let max_l = args.iter().map(|v| v.lip).fold(0.0, f64::max);
                if max_l > 0.0 {
                    self.record(span, f64::INFINITY, format!("discontinuous `{name}(...)` on spatial coordinate"));
                    LipVal::spatial(f64::INFINITY)
                } else {
                    LipVal::unknown_const()
                }
            }
            "noise2" | "noise3" | "fbm" | "fractal2" | "fractal3" => {
                let l = a0.lip * 2.0;
                if l > 2.0 {
                    self.record(span, l, format!("`{name}(...)` amplifies scaled coordinate L to {l:.2}"));
                }
                LipVal { lip: l, constant: None, range: Some((-1.0, 1.0)) }
            }
            "select" => {
                let out = a0.join(a1);
                if a2.lip > 0.0 {
                    self.record(span, f64::INFINITY, "select(...) condition depends on spatial query point");
                    LipVal::spatial(f64::INFINITY)
                } else {
                    out
                }
            }
            "dot" => {
                let l = a0.lip + a1.lip;
                if a0.lip > 0.0 && a1.lip > 0.0 && l > 1.5 {
                    self.record(span, l, format!("dot of two spatial vectors amplifies L to {l:.2}"));
                }
                LipVal::spatial(l)
            }
            _ => {
                let l = args.iter().map(|v| v.lip).fold(0.0, f64::max);
                LipVal::spatial(l)
            }
        }
    }

    fn eval_certified_lip(&self, f: &FnDecl, attr: &Attr, args: &[LipVal]) -> LipVal {
        let param_lip = |name: &str| -> f64 {
            f.params.iter().position(|p| p.name.name == name)
                .and_then(|i| args.get(i))
                .map_or(0.0, |v| v.lip)
        };
        let l = match attr.args.as_slice() {
            [Expr { kind: ExprKind::Name(n), .. }] => param_lip(n),
            [Expr { kind: ExprKind::Call { callee, args: cargs }, .. }] if callee.name == "max" => {
                cargs.iter().filter_map(|a| if let ExprKind::Name(n) = &a.value.kind { Some(param_lip(n)) } else { None })
                    .fold(0.0, f64::max)
            }
            _ => args.iter().map(|v| v.lip).fold(0.0, f64::max),
        };
        LipVal::spatial(l)
    }
}
