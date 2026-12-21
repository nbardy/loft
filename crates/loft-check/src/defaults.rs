//! Elaborate an omitted render schedule, inline schedule functions, and expand Stage-0 `build for` / `build if`.
use loft_ir::{Code, Diag, Res, Span};
use loft_parse::ast::*;
use std::collections::{BTreeMap, BTreeSet, VecDeque};

pub const ENV_DEFAULTS: [&str; 3] = ["DEFAULT_SUN_COLOR", "DEFAULT_ZENITH", "DEFAULT_HORIZON"];
/// Hard Stage-0 meta-unroll cap for `build for` in schedules.
pub const MAX_UNROLL: usize = 64;

fn e520(span: Span, msg: impl Into<String>, fix: impl Into<String>) -> Diag { Diag::new(Code::E520, span, msg, fix) }

/// Inline authored schedule calls, expand Stage-0 `build for`/`build if`, and fill in a default recipe when needed.
pub fn schedule(modules: &mut Vec<Module>, next: &mut u32, recipe: Option<ScheduleDecl>, library: &[ScheduleDecl]) -> Res<()> {
    compose(modules, next, recipe, library)?;
    let worlds: BTreeMap<_, _> = modules.iter().flat_map(|m| &m.items).filter_map(|i| if let Item::World(n, ms) = i { Some((n.name.clone(), ms.clone())) } else { None }).collect();
    let data_kinds: BTreeSet<_> = modules.iter().flat_map(|m| &m.items).filter_map(|i| {
        if let Item::Kind(k) = i && k.queries.is_empty() && k.name.name != "Mesh" { Some(k.name.name.clone()) } else { None }
    }).collect();
    let Some(s) = modules.iter_mut().flat_map(|m| &mut m.items).find_map(|i| if let Item::Schedule(s) = i { Some(s) } else { None }) else { return Ok(()) };
    for pass in &mut s.passes { expand_pass_worlds(pass, &worlds, &data_kinds, next); }
    Ok(())
}

fn expand_names(names: &mut Vec<Ident>, worlds: &BTreeMap<String, Vec<Ident>>, data_kinds: &BTreeSet<String>, geometry: bool) {
    *names = std::mem::take(names).into_iter().flat_map(|n| match worlds.get(&n.name) {
        Some(ms) if geometry && ms.iter().any(|k| !data_kinds.contains(&k.name)) => ms.iter().filter(|k| !data_kinds.contains(&k.name)).cloned().collect(),
        Some(ms) => ms.clone(), None => vec![n],
    }).collect();
}

fn expand_args(args: &mut Vec<Arg>, worlds: &BTreeMap<String, Vec<Ident>>, data_kinds: &BTreeSet<String>, next: &mut u32) {
    let mut out = Vec::new();
    for arg in std::mem::take(args) {
        if arg.name.is_none() && let ExprKind::Name(n) = &arg.value.kind && let Some(ms) = worlds.get(n) {
            let filter = ms.iter().any(|k| !data_kinds.contains(&k.name));
            for m in ms.iter().filter(|k| !filter || !data_kinds.contains(&k.name)) {
                out.push(Arg { name: None, value: Expr { id: *next, span: arg.value.span, kind: ExprKind::Name(m.name.clone()) } }); *next += 1;
            }
        } else { out.push(arg); }
    }
    *args = out;
}

fn expand_pass_worlds(pass: &mut PassDecl, worlds: &BTreeMap<String, Vec<Ident>>, data_kinds: &BTreeSet<String>, next: &mut u32) {
    if let Some(rep) = &mut pass.repeat { for child in &mut rep.passes { expand_pass_worlds(child, worlds, data_kinds, next); } }
    if let Some(res) = &mut pass.resources { expand_names(&mut res.reads, worlds, data_kinds, res.writes.iter().any(|n| n.name == "IndirectBuf")); }
    let shadow = pass.verb.name == "find_shadow_map";
    if let Some(BakeClock::Dirty(ns)) = &mut pass.clock { expand_names(ns, worlds, data_kinds, shadow); }
    if let Some(ScheduleTrigger::Dirty(ns)) = &mut pass.trigger { expand_names(ns, worlds, data_kinds, shadow); }
    match pass.verb.name.as_str() {
        "find_shadow_map" => expand_args(&mut pass.args, worlds, data_kinds, next),
        "render_bundle" => for (v, args) in &mut pass.body { if v.name == "draw_indirect" { expand_args(args, worlds, data_kinds, next); } },
        _ => {}
    }
}

fn take_items(passes: &mut Vec<PassDecl>, items: &mut Vec<ScheduleItem>) -> Vec<ScheduleItem> {
    if !items.is_empty() { passes.clear(); std::mem::take(items) } else { std::mem::take(passes).into_iter().map(ScheduleItem::Pass).collect() }
}

fn has_render_bundle(passes: &[PassDecl]) -> bool {
    passes.iter().any(|p| p.verb.name == "render_bundle" || p.repeat.as_ref().is_some_and(|r| has_render_bundle(&r.passes)))
}

fn writes_swapchain(passes: &[PassDecl]) -> bool {
    passes.iter().any(|p| {
        p.resources.as_ref().is_some_and(|r| r.writes.iter().any(|n| n.name == "Swapchain"))
            || p.fuse.as_ref().is_some_and(|f| f.output.as_ref().is_none_or(|o| o.name == "Swapchain"))
            || p.repeat.as_ref().is_some_and(|r| writes_swapchain(&r.passes))
    })
}

fn compose(modules: &mut Vec<Module>, next: &mut u32, recipe: Option<ScheduleDecl>, library: &[ScheduleDecl]) -> Res<()> {
    let consts: BTreeMap<_, _> = modules.iter().flat_map(|m| &m.items).filter_map(|i| if let Item::Const(c) = i { Some((c.name.name.clone(), c.value.clone())) } else { None }).collect();
    let mut cameras = modules.iter().flat_map(|m| &m.items).filter_map(|i| if let Item::Camera(c) = i { Some(c) } else { None });
    let camera = cameras.next();
    if let Some(c) = cameras.next() { return Err(e520(c.name.span, "multiple default cameras", "declare one camera")); }
    let mut authored = modules.iter().flat_map(|m| &m.items).find_map(|i| if let Item::Schedule(s) = i { Some(s.clone()) } else { None });
    let initial = authored.as_mut().map_or_else(Vec::new, |s| take_items(&mut s.passes, &mut s.items));
    let mut expander = Expander { library, consts: &consts, next, used_labels: BTreeSet::new() };
    let mut before = expander.expand_items(&initial, &[], &[], 0)?;
    let stock_bundle = has_render_bundle(&before);
    let authored_present = writes_swapchain(&before);
    let has_camera = |p: &PassDecl| matches!(p.verb.name.as_str(), "orbit" | "use_camera");
    if let Some(camera) = camera.filter(|_| !stock_bundle && !before.iter().any(has_camera)) {
        let name = Ident { name: "use_camera".into(), span: camera.name.span };
        let args = vec![Arg { name: None, value: Expr { id: expander.fresh_id(), span: camera.name.span, kind: ExprKind::Name(camera.name.name.clone()) } }];
        before.insert(0, PassDecl { label: name.clone(), verb: name, call_site: None, args, body: vec![], resources: None, clock: None, trigger: None, determinism: None, repeat: None, fuse: None });
    }
    let schedule = if stock_bundle || authored_present {
        let mut s = authored.expect("expanded authored schedule"); s.passes = before; s.items.clear(); s
    } else {
        let mut s = recipe.ok_or_else(|| e520(Span::NONE, "no render schedule was selected", "import an engine or write a complete schedule"))?;
        s.implicit = true;
        if let Some(a) = authored { s.name = a.name; if a.radiance.is_some() { s.radiance = a.radiance; } }
        before.retain(|p| p.verb.name != "realtime" || !p.args.is_empty());
        let recipe_items = take_items(&mut s.passes, &mut s.items);
        s.passes = expander.expand_items(&recipe_items, &[], &[], 0)?; s.items.clear();
        if before.iter().any(has_camera) { s.passes.retain(|p| p.verb.name != "orbit"); }
        let existing: BTreeSet<String> = before.iter().filter(|p| p.resources.is_some()).map(|p| p.label.name.clone()).collect();
        s.passes.retain(|p| !(p.resources.is_some() && existing.contains(p.label.name.as_str())));
        before.append(&mut s.passes); s.passes = before; s
    };
    if let Some(slot) = modules.iter_mut().flat_map(|m| &mut m.items).find_map(|i| if let Item::Schedule(s) = i { Some(s) } else { None }) { *slot = schedule; }
    else { modules.push(Module { items: vec![Item::Schedule(schedule)], ..Module::default() }); }
    Ok(())
}

#[derive(Clone)]
enum Bound { One(Expr), Rest(Vec<Expr>) }
type Env = Vec<(String, Bound)>;
const MAX_DEPTH: u32 = 8;
#[derive(Clone, Copy)]
enum MetaVal { Int(i64), Float(f64), Bool(bool) }

struct Expander<'a> { library: &'a [ScheduleDecl], consts: &'a BTreeMap<String, Expr>, next: &'a mut u32, used_labels: BTreeSet<String> }

impl Expander<'_> {
    fn fresh_id(&mut self) -> u32 { let id = *self.next; *self.next += 1; id }
    fn claim_label(&mut self, base: &str) -> String {
        if self.used_labels.insert(base.to_owned()) { return base.to_owned(); }
        let mut k = 2usize;
        loop {
            let cand = format!("{base}__{k}");
            if self.used_labels.insert(cand.clone()) { return cand; }
            k += 1;
        }
    }
    fn int_expr(&mut self, val: i64, span: Span) -> Expr {
        let num = |this: &mut Self, v: i64| Expr { id: this.fresh_id(), span, kind: ExprKind::Num { value: v as f64, suffix: NumSuffix::None, text: v.to_string(), float: false } };
        if val < 0 { let inner = num(self, -val); Expr { id: self.fresh_id(), span, kind: ExprKind::Unary(UnOp::Neg, Box::new(inner)) } } else { num(self, val) }
    }
    fn expand_items(&mut self, items: &[ScheduleItem], env: &[(String, Bound)], suffixes: &[String], depth: u32) -> Res<Vec<PassDecl>> {
        let mut out = Vec::with_capacity(items.len());
        for item in items {
            match item {
                ScheduleItem::BuildForRange { var, lo, hi, body, span } => {
                    let (mut lo_e, mut hi_e) = (lo.clone(), hi.clone());
                    self.subst_expr(&mut lo_e, env, false)?; self.subst_expr(&mut hi_e, env, false)?;
                    let (lo_v, hi_v) = (eval_int(&lo_e, env, self.consts, 0)?, eval_int(&hi_e, env, self.consts, 0)?);
                    let count = hi_v.saturating_sub(lo_v).max(0) as usize;
                    if count > MAX_UNROLL { return Err(e520(*span, format!("`build for` unroll count {count} exceeds MAX_UNROLL ({MAX_UNROLL})"), "use `repeat N as step { ... }` for large runtime loops or reduce the range to at most 64")); }
                    for val in lo_v..hi_v {
                        let (mut ce, mut cs) = (env.to_vec(), suffixes.to_vec());
                        ce.push((var.name.clone(), Bound::One(self.int_expr(val, var.span)))); cs.push(val.to_string());
                        out.extend(self.expand_items(body, &ce, &cs, depth)?);
                    }
                }
                ScheduleItem::BuildForEach { var, values, body, span } => {
                    if values.len() > MAX_UNROLL { return Err(e520(*span, format!("`build for` list length {} exceeds MAX_UNROLL ({MAX_UNROLL})", values.len()), "keep compile-time unroll lists to at most 64 elements")); }
                    for (idx, raw) in values.iter().enumerate() {
                        let mut val_e = raw.clone(); self.subst_expr(&mut val_e, env, false)?;
                        let (mut ce, mut cs) = (env.to_vec(), suffixes.to_vec());
                        cs.push(value_label(&val_e, idx)); ce.push((var.name.clone(), Bound::One(val_e)));
                        out.extend(self.expand_items(body, &ce, &cs, depth)?);
                    }
                }
                ScheduleItem::BuildIf { cond, then, otherwise, .. } => {
                    let mut c = cond.clone(); self.subst_expr(&mut c, env, false)?;
                    let branch = if eval_bool(&c, env, self.consts, 0)? { then } else { otherwise };
                    out.extend(self.expand_items(branch, env, suffixes, depth)?);
                }
                ScheduleItem::Pass(pass) => {
                    let mut step = if env.is_empty() && suffixes.is_empty() { pass.clone() } else { self.subst_pass(pass, env)? };
                    if let Some(rep) = &mut step.repeat {
                        let body_items = take_items(&mut rep.passes, &mut rep.items);
                        let inner_env: Env = env.iter().filter(|(n, _)| n != &rep.var.name).cloned().collect();
                        rep.passes = self.expand_items(&body_items, &inner_env, suffixes, depth)?;
                        if !suffixes.is_empty() { step.label.name = format!("{}__{}", step.label.name, suffixes.join("__")); }
                        if depth > 0 { step.label.name = self.claim_label(&step.label.name); }
                        else { self.used_labels.insert(step.label.name.clone()); }
                        out.push(step); continue;
                    }
                    let Some(func) = self.library.iter().find(|f| step.resources.is_none() && step.fuse.is_none() && f.name.name == step.verb.name) else {
                        let is_node = step.resources.is_some() || step.fuse.is_some();
                        if !suffixes.is_empty() && is_node { step.label.name = format!("{}__{}", step.label.name, suffixes.join("__")); }
                        if is_node {
                            if depth > 0 { step.label.name = self.claim_label(&step.label.name); }
                            else { self.used_labels.insert(step.label.name.clone()); }
                        }
                        out.push(step); continue;
                    };
                    if depth == MAX_DEPTH { return Err(e520(step.verb.span, format!("schedule functions nest more than {MAX_DEPTH} deep at `{}`", step.verb.name), "remove the recursive schedule call")); }
                    if !step.body.is_empty() { return Err(e520(step.verb.span, format!("`{}` is a schedule function and takes no body", step.verb.name), "pass its inputs as arguments")); }
                    let fn_env = bind(func, &step)?;
                    let fn_items = if !func.items.is_empty() { func.items.clone() } else { func.passes.iter().cloned().map(ScheduleItem::Pass).collect() };
                    let mut expanded = self.expand_items(&fn_items, &fn_env, suffixes, depth + 1)?;
                    let site = step.scheduled_from();
                    for child in &mut expanded {
                        child.call_site = Some(site);
                        if child.clock.is_none() && child.trigger.is_none() { child.clock.clone_from(&step.clock); child.trigger.clone_from(&step.trigger); }
                    }
                    out.extend(expanded);
                }
            }
        }
        Ok(out)
    }
    fn subst_pass(&mut self, step: &PassDecl, env: &[(String, Bound)]) -> Res<PassDecl> {
        let mut step = step.clone();
        if let Some(rep) = &mut step.repeat {
            self.subst_expr(&mut rep.count, env, false)?;
            if let Some(cond) = &mut rep.cond { cond.table = single_store(&cond.table, env, "repeat while condition")?; self.subst_expr(&mut cond.offset, env, false)?; }
        }
        if step.resources.is_none() && step.repeat.is_none() && step.fuse.is_none() && lookup(env, &step.verb.name).is_some() { step.verb = single_store(&step.verb, env, "schedule callee")?; }
        step.args = self.subst_args(&step.args, env, false)?;
        if let Some(BakeClock::Dirty(ns)) = &mut step.clock { *ns = stores(ns, env)?; }
        if let Some(trig) = &mut step.trigger {
            match trig {
                ScheduleTrigger::Load => {} ScheduleTrigger::Dirty(ns) => *ns = stores(ns, env)?,
                ScheduleTrigger::Every { period, phase, .. } => { self.subst_expr(period, env, false)?; if let Some(p) = phase { self.subst_expr(p, env, false)?; } }
            }
        }
        for (_, args) in &mut step.body { *args = self.subst_args(args, env, false)?; }
        if let Some(res) = &mut step.resources {
            res.reads = stores(&res.reads, env)?; res.writes = stores(&res.writes, env)?;
            for v in res.read_views.iter_mut().chain(&mut res.write_views) { v.table = single_store(&v.table, env, "view(...)")?; self.subst_expr(&mut v.offset, env, false)?; self.subst_expr(&mut v.size, env, false)?; }
            for stmt in &mut res.body.stmts { self.subst_stmt(stmt, env, false)?; }
            for tier in &mut res.tiers { for stmt in &mut tier.body.stmts { self.subst_stmt(stmt, env, false)?; } }
        }
        if let Some(fuse) = &mut step.fuse {
            if let Some(out) = &mut fuse.output { *out = single_store(out, env, "fuse output")?; }
            let mut local_env = env.to_vec();
            for stmt in &mut fuse.stmts {
                match &mut stmt.input {
                    FuseInput::Target(id) => *id = single_store(id, &local_env, "fuse input")?,
                    FuseInput::Add(ids) => *ids = stores(ids, &local_env)?,
                }
                for stage in &mut stmt.stages {
                    if lookup(&local_env, &stage.callee.name).is_some() {
                        stage.callee = single_store(&stage.callee, &local_env, "fuse stage")?;
                    }
                    stage.args = self.subst_args(&stage.args, &local_env, false)?;
                }
                if let Some(bind) = &stmt.bind { local_env.retain(|(n, _)| n != &bind.name); }
            }
        }
        Ok(step)
    }
    fn subst_args(&mut self, args: &[Arg], env: &[(String, Bound)], refresh_only: bool) -> Res<Vec<Arg>> {
        let mut out = Vec::with_capacity(args.len());
        for arg in args {
            if !refresh_only && arg.name.is_none() && let ExprKind::Name(n) = &arg.value.kind && let Some(Bound::Rest(vs)) = lookup(env, n) {
                for v in vs { let mut c = v.clone(); self.subst_expr(&mut c, &[], true)?; out.push(Arg { name: None, value: c }); }
                continue;
            }
            let mut arg = arg.clone(); self.subst_expr(&mut arg.value, env, refresh_only)?; out.push(arg);
        }
        Ok(out)
    }
    fn subst_stmt(&mut self, stmt: &mut Stmt, env: &[(String, Bound)], refresh_only: bool) -> Res<()> {
        match stmt {
            Stmt::Expr(e) | Stmt::Let { value: e, .. } | Stmt::Return(Some(e), _) => self.subst_expr(e, env, refresh_only),
            Stmt::Assign { target, value, .. } => { self.subst_expr(target, env, refresh_only)?; self.subst_expr(value, env, refresh_only) }
            Stmt::Return(None, _) => Ok(()),
            Stmt::For { lo, hi, body, .. } => {
                self.subst_expr(lo, env, refresh_only)?; self.subst_expr(hi, env, refresh_only)?;
                for s in &mut body.stmts { self.subst_stmt(s, env, refresh_only)?; } Ok(())
            }
            Stmt::Map { head, stages, .. } if refresh_only => {
                self.subst_expr(head, env, true)?; for a in stages.iter_mut().flat_map(|(_, v)| v) { self.subst_expr(a, env, true)?; } Ok(())
            }
            Stmt::If { cond, then, otherwise } if refresh_only => {
                self.subst_expr(cond, env, true)?; for s in &mut then.stmts { self.subst_stmt(s, env, true)?; }
                if let Some(o) = otherwise { for s in &mut o.stmts { self.subst_stmt(s, env, true)?; } } Ok(())
            }
            Stmt::Each { values, body, .. } if refresh_only => {
                for v in values { self.subst_expr(v, env, true)?; } for s in &mut body.stmts { self.subst_stmt(s, env, true)?; } Ok(())
            }
            Stmt::Emit { fields, .. } if refresh_only => { for (_, e) in fields { self.subst_expr(e, env, true)?; } Ok(()) }
            Stmt::ImportTable { index, .. } if refresh_only => self.subst_expr(index, env, true),
            Stmt::Map { name, .. } | Stmt::Each { var: name, .. } | Stmt::Emit { kind: name, .. } | Stmt::ImportTable { kind: name, .. } =>
                Err(e520(name.span, "a schedule function's pass body is one dispatch or draw call", "move the logic into the template or a kernel")),
            Stmt::If { cond, .. } =>
                Err(e520(cond.span, "a schedule function's pass body is one dispatch or draw call", "choose between template fragments with an `if` expression")),
        }
    }
    fn subst_arm(&mut self, arm: &mut ExprBlock, env: &[(String, Bound)], refresh_only: bool) -> Res<()> {
        for s in &mut arm.body.stmts { self.subst_stmt(s, env, refresh_only)?; }
        self.subst_expr(&mut arm.value, env, refresh_only)
    }
    fn subst_expr(&mut self, e: &mut Expr, env: &[(String, Bound)], refresh_only: bool) -> Res<()> {
        e.id = self.fresh_id();
        if !refresh_only && let ExprKind::Name(n) = &e.kind {
            return match lookup(env, n) {
                None => Ok(()),
                Some(Bound::One(v)) => { *e = v.clone(); self.subst_expr(e, &[], true) }
                Some(Bound::Rest(_)) => Err(e520(e.span, format!("`..{n}` is a list of arguments"), "pass it as positional arguments or list it in reads/writes")),
            };
        }
        match &mut e.kind {
            ExprKind::Name(_) | ExprKind::Num { .. } | ExprKind::Bool(_) | ExprKind::String(_) => {}
            ExprKind::If { condition, then, otherwise, cases } => {
                self.subst_expr(condition, env, refresh_only)?;
                if let Some(c) = cases { for (_, v) in &mut c.rest { self.subst_expr(v, env, refresh_only)?; } }
                self.subst_arm(then, env, refresh_only)?; self.subst_arm(otherwise, env, refresh_only)?;
            }
            ExprKind::Unproved { step_scale, body } => { self.subst_expr(step_scale, env, refresh_only)?; self.subst_arm(body, env, refresh_only)?; }
            ExprKind::FiniteDiff { args, .. } | ExprKind::Call { args, .. } | ExprKind::Ctor { args, .. } => { *args = self.subst_args(args, env, refresh_only)?; }
            ExprKind::Member(b, _) | ExprKind::Unary(_, b) => self.subst_expr(b, env, refresh_only)?,
            ExprKind::Index(a, b) | ExprKind::Binary(_, a, b) => { self.subst_expr(a, env, refresh_only)?; self.subst_expr(b, env, refresh_only)?; }
        }
        if !refresh_only {
            let folded = match &e.kind {
                ExprKind::Binary(op, a, b) => exact_int(a).zip(exact_int(b)).and_then(|(x, y)| eval_int_binop(*op, x, y)),
                ExprKind::Unary(UnOp::Neg, a) => exact_int(a).and_then(i64::checked_neg),
                ExprKind::Unary(UnOp::Not, _) | ExprKind::Unproved { .. } | ExprKind::FiniteDiff { .. } | ExprKind::If { .. } | ExprKind::Num { .. } | ExprKind::Bool(_) | ExprKind::String(_) | ExprKind::Name(_) | ExprKind::Member(..) | ExprKind::Index(..) | ExprKind::Call { .. } | ExprKind::Ctor { .. } => None,
            };
            if let Some(val) = folded { *e = self.int_expr(val, e.span); }
        }
        Ok(())
    }
}

fn eval_int_binop(op: BinOp, x: i64, y: i64) -> Option<i64> {
    match op {
        BinOp::Add => x.checked_add(y), BinOp::Sub => x.checked_sub(y), BinOp::Mul => x.checked_mul(y),
        BinOp::Div if y != 0 => x.checked_div(y), BinOp::Rem if y != 0 => x.checked_rem(y),
        BinOp::BitAnd => Some(x & y), BinOp::BitOr => Some(x | y), BinOp::BitXor => Some(x ^ y),
        BinOp::Shl if (0..64).contains(&y) => x.checked_shl(y as u32), BinOp::Shr if (0..64).contains(&y) => x.checked_shr(y as u32),
        BinOp::Div | BinOp::Rem | BinOp::Shl | BinOp::Shr | BinOp::Lt | BinOp::Le | BinOp::Gt | BinOp::Ge | BinOp::Eq | BinOp::Ne | BinOp::And | BinOp::Or => None,
    }
}
fn exact_int(e: &Expr) -> Option<i64> {
    match &e.kind {
        ExprKind::Num { value, float: false, suffix: NumSuffix::None, .. } if value.fract() == 0.0 => Some(*value as i64),
        ExprKind::Unary(UnOp::Neg, inner) => exact_int(inner).and_then(i64::checked_neg),
        ExprKind::Num { .. } | ExprKind::Unary(..) | ExprKind::Unproved { .. } | ExprKind::FiniteDiff { .. } | ExprKind::If { .. } | ExprKind::Bool(_) | ExprKind::String(_) | ExprKind::Name(_) | ExprKind::Member(..) | ExprKind::Index(..) | ExprKind::Call { .. } | ExprKind::Ctor { .. } | ExprKind::Binary(..) => None,
    }
}
fn value_label(e: &Expr, idx: usize) -> String {
    let clean = |s: &str| { let out: String = s.chars().filter(|c| c.is_ascii_alphanumeric() || *c == '_').collect(); if out.is_empty() { idx.to_string() } else { out } };
    match &e.kind {
        ExprKind::Name(n) => clean(n), ExprKind::Num { value, float: false, .. } if value.fract() == 0.0 => (*value as i64).to_string(),
        ExprKind::Num { text, .. } => clean(&text.replace('.', "_")), ExprKind::Bool(b) => b.to_string(), ExprKind::String(s) => clean(s.trim_matches('"')),
        ExprKind::Unary(UnOp::Neg, inner) => exact_int(inner).map_or_else(|| idx.to_string(), |v| format!("neg_{v}")),
        ExprKind::Unary(UnOp::Not, _) | ExprKind::Unproved { .. } | ExprKind::FiniteDiff { .. } | ExprKind::If { .. } | ExprKind::Member(..) | ExprKind::Index(..) | ExprKind::Call { .. } | ExprKind::Ctor { .. } | ExprKind::Binary(..) => idx.to_string(),
    }
}

fn eval_meta(e: &Expr, env: &[(String, Bound)], consts: &BTreeMap<String, Expr>, depth: u32) -> Res<MetaVal> {
    if depth > 32 { return Err(e520(e.span, "cyclic constant in schedule meta-expression", "remove the cycle")); }
    match &e.kind {
        ExprKind::Num { value, float, .. } => Ok(if !float && value.fract() == 0.0 { MetaVal::Int(*value as i64) } else { MetaVal::Float(*value) }),
        ExprKind::Bool(b) => Ok(MetaVal::Bool(*b)),
        ExprKind::Name(n) => {
            if let Some(Bound::One(v)) = lookup(env, n) { return eval_meta(v, env, consts, depth + 1); }
            if let Some(v) = consts.get(n) { return eval_meta(v, env, consts, depth + 1); }
            Err(e520(e.span, format!("unknown stage-0 constant `{n}` in schedule meta-expression"), "use a literal, `const`, `param`, or `build for` variable"))
        }
        ExprKind::Unary(UnOp::Neg, x) => match eval_meta(x, env, consts, depth + 1)? {
            MetaVal::Int(v) => Ok(MetaVal::Int(-v)), MetaVal::Float(v) => Ok(MetaVal::Float(-v)),
            MetaVal::Bool(_) => Err(e520(e.span, "cannot negate a boolean in schedule meta-expression", "negate a number")),
        },
        ExprKind::Unary(UnOp::Not, x) => match eval_meta(x, env, consts, depth + 1)? {
            MetaVal::Bool(b) => Ok(MetaVal::Bool(!b)),
            MetaVal::Int(_) | MetaVal::Float(_) => Err(e520(e.span, "cannot apply `!` to a number", "apply `!` to a boolean")),
        },
        ExprKind::Binary(op, a, b) => match (op, eval_meta(a, env, consts, depth + 1)?, eval_meta(b, env, consts, depth + 1)?) {
            (BinOp::And, MetaVal::Bool(x), MetaVal::Bool(y)) => Ok(MetaVal::Bool(x && y)), (BinOp::Or, MetaVal::Bool(x), MetaVal::Bool(y)) => Ok(MetaVal::Bool(x || y)),
            (BinOp::Eq, MetaVal::Bool(x), MetaVal::Bool(y)) => Ok(MetaVal::Bool(x == y)), (BinOp::Ne, MetaVal::Bool(x), MetaVal::Bool(y)) => Ok(MetaVal::Bool(x != y)),
            (op, MetaVal::Int(x), MetaVal::Int(y)) => match op {
                BinOp::Lt => Ok(MetaVal::Bool(x < y)), BinOp::Le => Ok(MetaVal::Bool(x <= y)), BinOp::Gt => Ok(MetaVal::Bool(x > y)), BinOp::Ge => Ok(MetaVal::Bool(x >= y)), BinOp::Eq => Ok(MetaVal::Bool(x == y)), BinOp::Ne => Ok(MetaVal::Bool(x != y)),
                BinOp::Add | BinOp::Sub | BinOp::Mul | BinOp::Div | BinOp::Rem | BinOp::BitAnd | BinOp::BitOr | BinOp::BitXor | BinOp::Shl | BinOp::Shr | BinOp::And | BinOp::Or =>
                    eval_int_binop(*op, x, y).map(MetaVal::Int).ok_or_else(|| e520(e.span, "invalid integer operation in schedule meta-expression", "check divisor and shift bounds")),
            },
            (op, MetaVal::Int(x), MetaVal::Float(y)) => eval_float_binop(*op, x as f64, y, e.span),
            (op, MetaVal::Float(x), MetaVal::Int(y)) => eval_float_binop(*op, x, y as f64, e.span),
            (op, MetaVal::Float(x), MetaVal::Float(y)) => eval_float_binop(*op, x, y, e.span),
            (BinOp::Add | BinOp::Sub | BinOp::Mul | BinOp::Div | BinOp::Rem | BinOp::Lt | BinOp::Le | BinOp::Gt | BinOp::Ge | BinOp::Eq | BinOp::Ne | BinOp::And | BinOp::Or | BinOp::BitAnd | BinOp::BitOr | BinOp::BitXor | BinOp::Shl | BinOp::Shr, MetaVal::Int(_) | MetaVal::Float(_) | MetaVal::Bool(_), MetaVal::Int(_) | MetaVal::Float(_) | MetaVal::Bool(_)) =>
                Err(e520(e.span, "invalid operand types in schedule meta-expression", "use integer or boolean constants")),
        },
        ExprKind::If { condition, then, otherwise, cases: None } => {
            let arm = if eval_bool(condition, env, consts, depth + 1)? { then } else { otherwise };
            if !arm.body.stmts.is_empty() { return Err(e520(e.span, "meta `if` arm must be a single expression", "use a pure expression")); }
            eval_meta(&arm.value, env, consts, depth + 1)
        }
        ExprKind::Call { callee, args } if matches!(callee.name.as_str(), "min" | "max" | "abs") => {
            let vs: Vec<_> = args.iter().map(|a| eval_meta(&a.value, env, consts, depth + 1)).collect::<Res<_>>()?;
            match (callee.name.as_str(), vs.as_slice()) {
                ("min", [MetaVal::Int(a), MetaVal::Int(b)]) => Ok(MetaVal::Int((*a).min(*b))), ("max", [MetaVal::Int(a), MetaVal::Int(b)]) => Ok(MetaVal::Int((*a).max(*b))), ("abs", [MetaVal::Int(a)]) => Ok(MetaVal::Int(a.abs())),
                ("min", [MetaVal::Float(a), MetaVal::Float(b)]) => Ok(MetaVal::Float(a.min(*b))), ("max", [MetaVal::Float(a), MetaVal::Float(b)]) => Ok(MetaVal::Float(a.max(*b))), ("abs", [MetaVal::Float(a)]) => Ok(MetaVal::Float(a.abs())),
                _ => Err(e520(e.span, "invalid arguments to meta builtin", "pass scalar numeric constants")),
            }
        }
        ExprKind::Index(base, index) => {
            let idx = eval_int(index, env, consts, depth + 1)?;
            let mut arr: Expr = base.as_ref().clone();
            let mut d = depth;
            while let ExprKind::Name(n) = &arr.kind {
                if d > 32 { return Err(e520(arr.span, "cyclic constant in schedule meta-expression", "remove the cycle")); }
                d += 1;
                arr = if let Some(Bound::One(v)) = lookup(env, n) { v.clone() }
                    else if let Some(v) = consts.get(n) { v.clone() }
                    else { return Err(e520(arr.span, format!("unknown stage-0 array `{n}` in schedule meta-expression"), "declare a `const` array")); };
            }
            let ExprKind::Ctor { args, .. } = &arr.kind else {
                return Err(e520(base.span, "expected a constant array literal in schedule meta-expression", "index a `const` array literal `[...]`"));
            };
            if idx < 0 || idx as usize >= args.len() {
                return Err(e520(index.span, format!("array index {idx} out of bounds for length {}", args.len()), "use a valid index"));
            }
            eval_meta(&args[idx as usize].value, env, consts, d + 1)
        }
        ExprKind::If { cases: Some(_), .. } | ExprKind::Unproved { .. } | ExprKind::FiniteDiff { .. } | ExprKind::String(_) | ExprKind::Member(..) | ExprKind::Call { .. } | ExprKind::Ctor { .. } =>
            Err(e520(e.span, "unsupported expression in schedule `build for` / `build if`", "use stage-0 integer or boolean constants")),
    }
}
fn eval_float_binop(op: BinOp, x: f64, y: f64, span: Span) -> Res<MetaVal> {
    match op {
        BinOp::Add => Ok(MetaVal::Float(x + y)), BinOp::Sub => Ok(MetaVal::Float(x - y)), BinOp::Mul => Ok(MetaVal::Float(x * y)), BinOp::Div if y != 0.0 => Ok(MetaVal::Float(x / y)),
        BinOp::Lt => Ok(MetaVal::Bool(x < y)), BinOp::Le => Ok(MetaVal::Bool(x <= y)), BinOp::Gt => Ok(MetaVal::Bool(x > y)), BinOp::Ge => Ok(MetaVal::Bool(x >= y)), BinOp::Eq => Ok(MetaVal::Bool(x == y)), BinOp::Ne => Ok(MetaVal::Bool(x != y)),
        BinOp::Div | BinOp::Rem | BinOp::And | BinOp::Or | BinOp::BitAnd | BinOp::BitOr | BinOp::BitXor | BinOp::Shl | BinOp::Shr => Err(e520(span, "unsupported floating-point operator in schedule meta-expression", "use integer constants")),
    }
}
fn eval_int(e: &Expr, env: &[(String, Bound)], consts: &BTreeMap<String, Expr>, depth: u32) -> Res<i64> {
    match eval_meta(e, env, consts, depth)? { MetaVal::Int(n) => Ok(n), MetaVal::Float(x) if x.is_finite() && x.fract() == 0.0 => Ok(x as i64), MetaVal::Float(_) | MetaVal::Bool(_) => Err(e520(e.span, "expected an integer bound in `build for`", "use an integer expression")) }
}
fn eval_bool(e: &Expr, env: &[(String, Bound)], consts: &BTreeMap<String, Expr>, depth: u32) -> Res<bool> {
    match eval_meta(e, env, consts, depth)? { MetaVal::Bool(b) => Ok(b), MetaVal::Int(_) | MetaVal::Float(_) => Err(e520(e.span, "expected a boolean condition in `build if`", "write a boolean comparison such as `lvl > 0`")) }
}

fn bind(function: &ScheduleDecl, call: &PassDecl) -> Res<Env> {
    let name = &function.name.name;
    let mut positional: VecDeque<_> = call.args.iter().filter(|a| a.name.is_none()).map(|a| a.value.clone()).collect();
    let mut named: Vec<_> = call.args.iter().filter_map(|a| a.name.as_ref().map(|n| (n, &a.value))).collect();
    let mut env = Env::new();
    for param in &function.params {
        match param {
            ScheduleParam::One { name: p, default } => {
                let value = if let Some(i) = named.iter().position(|(n, _)| n.name == p.name) { named.remove(i).1.clone() }
                    else if let Some(v) = positional.pop_front() { v }
                    else if let Some(v) = default { v.clone() }
                    else { return Err(e520(call.verb.span, format!("`{name}` needs `{}`", p.name), format!("write `{name}(..., {}: ...)`", p.name))); };
                env.push((p.name.clone(), Bound::One(value)));
            }
            ScheduleParam::Rest(p) => env.push((p.name.clone(), Bound::Rest(positional.drain(..).collect()))),
        }
    }
    if let Some((n, _)) = named.first() { return Err(e520(n.span, format!("`{name}` has no parameter `{}`", n.name), "remove the argument")); }
    if let Some(extra) = positional.front() { return Err(e520(extra.span, format!("`{name}` takes {} positional arguments", function.params.len()), "remove the extra argument")); }
    Ok(env)
}

fn lookup<'e>(env: &'e [(String, Bound)], name: &str) -> Option<&'e Bound> { env.iter().rev().find(|(n, _)| n == name).map(|(_, b)| b) }

fn single_store(ident: &Ident, env: &[(String, Bound)], what: &str) -> Res<Ident> {
    let names = stores(std::slice::from_ref(ident), env)?;
    if let [name] = names.as_slice() { Ok(name.clone()) } else { Err(e520(ident.span, format!("expected one name for {what}"), "pass a single identifier")) }
}

fn stores(names: &[Ident], env: &[(String, Bound)]) -> Res<Vec<Ident>> {
    let mut out = Vec::with_capacity(names.len());
    for n in names {
        let values = match lookup(env, &n.name) {
            None => { out.push(n.clone()); continue; }
            Some(Bound::One(v)) => std::slice::from_ref(v),
            Some(Bound::Rest(vs)) => vs.as_slice(),
        };
        for v in values {
            let ExprKind::Name(store) = &v.kind else { return Err(e520(v.span, format!("`{}` lists a store, but this argument is a value", n.name), "pass a store or kind name")); };
            out.push(Ident { name: store.clone(), span: v.span });
        }
    }
    Ok(out)
}
