//! Elaborate an omitted render schedule from the authored realtime recipe,
//! inline schedule functions, and expand Stage-0 `build for` / `build if` meta-unrolling.
use loft_ir::{Code, Diag, Res, Span};
use loft_parse::ast::*;
use std::collections::{BTreeMap, BTreeSet, VecDeque};

pub const ENV_DEFAULTS: [&str; 3] = ["DEFAULT_SUN_COLOR", "DEFAULT_ZENITH", "DEFAULT_HORIZON"];
/// Hard Stage-0 meta-unroll cap for `build for` in schedules.
pub const MAX_UNROLL: usize = 64;

fn e520(span: Span, msg: impl Into<String>, fix: impl Into<String>) -> Diag {
    Diag::new(Code::E520, span, msg, fix)
}

/// Inline authored schedule calls, expand Stage-0 `build for`/`build if`, and fill in a default recipe when needed.
pub fn schedule(modules: &mut Vec<Module>, next: &mut u32, recipe: Option<ScheduleDecl>, library: &[ScheduleDecl]) -> Res<()> {
    compose(modules, next, recipe, library)?;
    let worlds: BTreeMap<_, _> = modules.iter().flat_map(|m| &m.items).filter_map(|item| {
        if let Item::World(name, members) = item { Some((name.name.clone(), members.clone())) } else { None }
    }).collect();
    let data_kinds: BTreeSet<_> = modules.iter().flat_map(|m| &m.items).filter_map(|item| {
        if let Item::Kind(kind) = item && kind.queries.is_empty() && kind.name.name != "Mesh" { Some(kind.name.name.clone()) } else { None }
    }).collect();
    let Some(s) = modules.iter_mut().flat_map(|m| &mut m.items).find_map(|i| if let Item::Schedule(s) = i { Some(s) } else { None }) else {
        return Ok(());
    };
    for pass in &mut s.passes {
        expand_pass_worlds(pass, &worlds, &data_kinds, next);
    }
    Ok(())
}

fn expand_names(names: &mut Vec<Ident>, worlds: &BTreeMap<String, Vec<Ident>>, data_kinds: &BTreeSet<String>, geometry: bool) {
    *names = std::mem::take(names).into_iter().flat_map(|n| match worlds.get(&n.name) {
        Some(members) if geometry && members.iter().any(|k| !data_kinds.contains(&k.name)) =>
            members.iter().filter(|k| !data_kinds.contains(&k.name)).cloned().collect(),
        Some(members) => members.clone(),
        None => vec![n],
    }).collect();
}

fn expand_args(args: &mut Vec<Arg>, worlds: &BTreeMap<String, Vec<Ident>>, data_kinds: &BTreeSet<String>, next: &mut u32) {
    let mut expanded = Vec::new();
    for arg in std::mem::take(args) {
        if arg.name.is_none() && let ExprKind::Name(n) = &arg.value.kind && let Some(members) = worlds.get(n) {
            let filter_data = members.iter().any(|k| !data_kinds.contains(&k.name));
            for member in members.iter().filter(|k| !filter_data || !data_kinds.contains(&k.name)) {
                expanded.push(Arg { name: None, value: Expr { id: *next, span: arg.value.span, kind: ExprKind::Name(member.name.clone()) } });
                *next += 1;
            }
        } else {
            expanded.push(arg);
        }
    }
    *args = expanded;
}

fn expand_pass_worlds(pass: &mut PassDecl, worlds: &BTreeMap<String, Vec<Ident>>, data_kinds: &BTreeSet<String>, next: &mut u32) {
    if let Some(rep) = &mut pass.repeat {
        for child in &mut rep.passes {
            expand_pass_worlds(child, worlds, data_kinds, next);
        }
    }
    if let Some(resources) = &mut pass.resources {
        let geometry = resources.writes.iter().any(|n| n.name == "IndirectBuf");
        expand_names(&mut resources.reads, worlds, data_kinds, geometry);
    }
    if let Some(BakeClock::Dirty(names)) = &mut pass.clock {
        expand_names(names, worlds, data_kinds, pass.verb.name == "find_shadow_map");
    }
    if let Some(ScheduleTrigger::Dirty(names)) = &mut pass.trigger {
        expand_names(names, worlds, data_kinds, pass.verb.name == "find_shadow_map");
    }
    match pass.verb.name.as_str() {
        "find_shadow_map" => expand_args(&mut pass.args, worlds, data_kinds, next),
        "render_bundle" => for (verb, args) in &mut pass.body {
            if verb.name == "draw_indirect" { expand_args(args, worlds, data_kinds, next); }
        },
        _ => {}
    }
}

fn schedule_items_of(s: &mut ScheduleDecl) -> Vec<ScheduleItem> {
    if !s.items.is_empty() {
        s.passes.clear();
        std::mem::take(&mut s.items)
    } else {
        std::mem::take(&mut s.passes).into_iter().map(ScheduleItem::Pass).collect()
    }
}

fn compose(modules: &mut Vec<Module>, next: &mut u32, recipe: Option<ScheduleDecl>, library: &[ScheduleDecl]) -> Res<()> {
    let consts: BTreeMap<String, Expr> = modules.iter().flat_map(|m| &m.items).filter_map(|item| {
        if let Item::Const(c) = item { Some((c.name.name.clone(), c.value.clone())) } else { None }
    }).collect();
    let mut cameras = modules.iter().flat_map(|m| &m.items).filter_map(|i| if let Item::Camera(c) = i { Some(c) } else { None });
    let camera = cameras.next();
    if let Some(c) = cameras.next() { return Err(e520(c.name.span, "multiple default cameras", "declare one camera")); }
    let mut authored = modules.iter().flat_map(|m| &m.items).find_map(|i| if let Item::Schedule(s) = i { Some(s.clone()) } else { None });
    let initial_items = authored.as_mut().map_or_else(Vec::new, schedule_items_of);
    let mut expander = Expander { library, consts: &consts, next };
    let mut before = expander.expand_items(&initial_items, &[], &[], 0)?;
    let stock_bundle = before.iter().any(|p| p.verb.name == "render_bundle");
    let template_present = before.iter().any(|p| p.call_site.is_some()
        && p.resources.as_ref().is_some_and(|r| r.writes.iter().any(|n| n.name == "Swapchain")));
    let has_camera = |p: &PassDecl| matches!(p.verb.name.as_str(), "orbit" | "use_camera");
    if let Some(camera) = camera.filter(|_| !stock_bundle && !before.iter().any(has_camera)) {
        let name = Ident { name: "use_camera".into(), span: camera.name.span };
        let args = vec![Arg { name: None, value: Expr { id: *expander.next, span: camera.name.span, kind: ExprKind::Name(camera.name.name.clone()) } }];
        *expander.next += 1;
        before.insert(0, PassDecl {
            label: name.clone(), verb: name, call_site: None, args, body: vec![], resources: None,
            clock: None, trigger: None, determinism: None, repeat: None,
        });
    }
    let schedule = if stock_bundle || template_present {
        let mut schedule = authored.expect("expanded authored schedule");
        schedule.passes = before;
        schedule.items.clear();
        schedule
    } else {
        let mut schedule = recipe.ok_or_else(|| e520(Span::NONE, "no render schedule was selected", "import an engine or write a complete schedule"))?;
        schedule.implicit = true;
        if let Some(s) = authored {
            schedule.name = s.name;
            if s.radiance.is_some() { schedule.radiance = s.radiance; }
        }
        before.retain(|p| p.verb.name != "realtime" || !p.args.is_empty());
        let recipe_items = schedule_items_of(&mut schedule);
        schedule.passes = expander.expand_items(&recipe_items, &[], &[], 0)?;
        schedule.items.clear();
        if before.iter().any(has_camera) { schedule.passes.retain(|p| p.verb.name != "orbit"); }
        before.append(&mut schedule.passes);
        schedule.passes = before;
        schedule
    };
    if let Some(slot) = modules.iter_mut().flat_map(|m| &mut m.items).find_map(|i| if let Item::Schedule(s) = i { Some(s) } else { None }) {
        *slot = schedule;
    } else {
        modules.push(Module { items: vec![Item::Schedule(schedule)], ..Module::default() });
    }
    Ok(())
}

/// What a schedule-function parameter or `build for` variable is bound to.
#[derive(Clone)]
enum Bound { One(Expr), Rest(Vec<Expr>) }

type Env = Vec<(String, Bound)>;
const MAX_DEPTH: u32 = 8;

#[derive(Clone, Copy)]
enum MetaVal { Int(i64), Float(f64), Bool(bool) }

struct Expander<'a> {
    library: &'a [ScheduleDecl],
    consts: &'a BTreeMap<String, Expr>,
    next: &'a mut u32,
}

impl Expander<'_> {
    fn fresh_id(&mut self) -> u32 {
        let id = *self.next;
        *self.next += 1;
        id
    }

    fn int_expr(&mut self, val: i64, span: Span) -> Expr {
        if val < 0 {
            let inner = Expr {
                id: self.fresh_id(),
                span,
                kind: ExprKind::Num { value: (-val) as f64, suffix: NumSuffix::None, text: (-val).to_string(), float: false },
            };
            Expr { id: self.fresh_id(), span, kind: ExprKind::Unary(UnOp::Neg, Box::new(inner)) }
        } else {
            Expr {
                id: self.fresh_id(),
                span,
                kind: ExprKind::Num { value: val as f64, suffix: NumSuffix::None, text: val.to_string(), float: false },
            }
        }
    }

    fn expand_items(&mut self, items: &[ScheduleItem], env: &[ (String, Bound) ], suffixes: &[String], depth: u32) -> Res<Vec<PassDecl>> {
        let mut out = Vec::with_capacity(items.len());
        for item in items {
            match item {
                ScheduleItem::BuildForRange { var, lo, hi, body, span } => {
                    let mut lo_expr = lo.clone();
                    let mut hi_expr = hi.clone();
                    self.substitute_expr(&mut lo_expr, env)?;
                    self.substitute_expr(&mut hi_expr, env)?;
                    let lo_v = eval_int(&lo_expr, env, self.consts, 0)?;
                    let hi_v = eval_int(&hi_expr, env, self.consts, 0)?;
                    let count = hi_v.saturating_sub(lo_v).max(0) as usize;
                    if count > MAX_UNROLL {
                        return Err(e520(
                            *span,
                            format!("`build for` unroll count {count} exceeds MAX_UNROLL ({MAX_UNROLL})"),
                            "use `repeat N as step { ... }` for large runtime loops or reduce the range to at most 64",
                        ));
                    }
                    for val in lo_v..hi_v {
                        let mut child_env = env.to_vec();
                        let val_expr = self.int_expr(val, var.span);
                        child_env.push((var.name.clone(), Bound::One(val_expr)));
                        let mut child_suffixes = suffixes.to_vec();
                        child_suffixes.push(val.to_string());
                        out.extend(self.expand_items(body, &child_env, &child_suffixes, depth)?);
                    }
                }
                ScheduleItem::BuildForEach { var, values, body, span } => {
                    if values.len() > MAX_UNROLL {
                        return Err(e520(
                            *span,
                            format!("`build for` list length {} exceeds MAX_UNROLL ({MAX_UNROLL})", values.len()),
                            "keep compile-time unroll lists to at most 64 elements",
                        ));
                    }
                    for (idx, raw_val) in values.iter().enumerate() {
                        let mut val_expr = raw_val.clone();
                        self.substitute_expr(&mut val_expr, env)?;
                        let mut child_env = env.to_vec();
                        let label_part = value_label(&val_expr, idx);
                        child_env.push((var.name.clone(), Bound::One(val_expr)));
                        let mut child_suffixes = suffixes.to_vec();
                        child_suffixes.push(label_part);
                        out.extend(self.expand_items(body, &child_env, &child_suffixes, depth)?);
                    }
                }
                ScheduleItem::BuildIf { cond, then, otherwise, .. } => {
                    let mut cond_expr = cond.clone();
                    self.substitute_expr(&mut cond_expr, env)?;
                    let taken = eval_bool(&cond_expr, env, self.consts, 0)?;
                    let branch = if taken { then } else { otherwise };
                    out.extend(self.expand_items(branch, env, suffixes, depth)?);
                }
                ScheduleItem::Pass(pass) => {
                    let mut step = if env.is_empty() && suffixes.is_empty() {
                        pass.clone()
                    } else {
                        self.substitute_pass(pass, env)?
                    };
                    if let Some(rep) = &mut step.repeat {
                        let body_items: Vec<ScheduleItem> = if !rep.items.is_empty() {
                            std::mem::take(&mut rep.items)
                        } else {
                            std::mem::take(&mut rep.passes).into_iter().map(ScheduleItem::Pass).collect()
                        };
                        // Do not substitute the runtime loop variable `rep.var` from outer meta-env.
                        let inner_env: Env = env.iter().filter(|(n, _)| n != &rep.var.name).cloned().collect();
                        rep.passes = self.expand_items(&body_items, &inner_env, suffixes, depth)?;
                        rep.items.clear();
                        if !suffixes.is_empty() {
                            step.label.name = format!("{}__{}", step.label.name, suffixes.join("__"));
                        }
                        out.push(step);
                        continue;
                    }
                    let Some(function) = self.library.iter().find(|f| step.resources.is_none() && f.name.name == step.verb.name) else {
                        if !suffixes.is_empty() && step.resources.is_some() {
                            step.label.name = format!("{}__{}", step.label.name, suffixes.join("__"));
                        }
                        out.push(step);
                        continue;
                    };
                    if depth == MAX_DEPTH {
                        return Err(e520(step.verb.span, format!("schedule functions nest more than {MAX_DEPTH} deep at `{}`", step.verb.name), "remove the recursive schedule call"));
                    }
                    if !step.body.is_empty() {
                        return Err(e520(step.verb.span, format!("`{}` is a schedule function and takes no body", step.verb.name), "pass its inputs as arguments"));
                    }
                    let fn_env = bind(function, &step)?;
                    let fn_items: Vec<ScheduleItem> = if !function.items.is_empty() {
                        function.items.clone()
                    } else {
                        function.passes.iter().cloned().map(ScheduleItem::Pass).collect()
                    };
                    let mut expanded = self.expand_items(&fn_items, &fn_env, suffixes, depth + 1)?;
                    let site = step.scheduled_from();
                    for child in &mut expanded {
                        child.call_site = Some(site);
                        if child.clock.is_none() && child.trigger.is_none() {
                            child.clock.clone_from(&step.clock);
                            child.trigger.clone_from(&step.trigger);
                        }
                    }
                    out.extend(expanded);
                }
            }
        }
        Ok(out)
    }

    fn substitute_pass(&mut self, step: &PassDecl, env: &[(String, Bound)]) -> Res<PassDecl> {
        let mut step = step.clone();
        if let Some(rep) = &mut step.repeat {
            self.substitute_expr(&mut rep.count, env)?;
            if let Some(cond) = &mut rep.cond {
                let names = stores(std::slice::from_ref(&cond.table), env)?;
                if let [name] = names.as_slice() {
                    cond.table = name.clone();
                } else {
                    return Err(e520(cond.table.span, "expected one table name for repeat while condition", "pass a single table name"));
                }
                self.substitute_expr(&mut cond.offset, env)?;
            }
        }
        if step.resources.is_none() && step.repeat.is_none() && lookup(env, &step.verb.name).is_some() {
            let names = stores(std::slice::from_ref(&step.verb), env)?;
            let [name] = names.as_slice() else {
                return Err(e520(step.verb.span, "expected one schedule function name", "pass a single name as the schedule callee"));
            };
            step.verb = name.clone();
        }
        step.args = self.substitute_args(&step.args, env)?;
        if let Some(BakeClock::Dirty(names)) = &mut step.clock { *names = stores(names, env)?; }
        if let Some(trig) = &mut step.trigger {
            match trig {
                ScheduleTrigger::Load => {}
                ScheduleTrigger::Dirty(names) => { *names = stores(names, env)?; }
                ScheduleTrigger::Every { period, phase, .. } => {
                    self.substitute_expr(period, env)?;
                    if let Some(p) = phase { self.substitute_expr(p, env)?; }
                }
            }
        }
        for (_, args) in &mut step.body { *args = self.substitute_args(args, env)?; }
        if let Some(resources) = &mut step.resources {
            resources.reads = stores(&resources.reads, env)?;
            resources.writes = stores(&resources.writes, env)?;
            for view in resources.read_views.iter_mut().chain(&mut resources.write_views) {
                let names = stores(std::slice::from_ref(&view.table), env)?;
                if let [name] = names.as_slice() {
                    view.table = name.clone();
                } else {
                    return Err(e520(view.table.span, "view(...) expects a single table name", "pass a single table name to view(...)"));
                }
                self.substitute_expr(&mut view.offset, env)?;
                self.substitute_expr(&mut view.size, env)?;
            }
            for stmt in &mut resources.body.stmts { self.substitute_stmt(stmt, env)?; }
            for tier in &mut resources.tiers {
                for stmt in &mut tier.body.stmts { self.substitute_stmt(stmt, env)?; }
            }
        }
        Ok(step)
    }

    fn substitute_args(&mut self, args: &[Arg], env: &[(String, Bound)]) -> Res<Vec<Arg>> {
        let mut out = Vec::with_capacity(args.len());
        for arg in args {
            if arg.name.is_none() && let ExprKind::Name(n) = &arg.value.kind && let Some(Bound::Rest(values)) = lookup(env, n) {
                for v in values {
                    let mut cloned = v.clone();
                    self.refresh_ids(&mut cloned);
                    out.push(Arg { name: None, value: cloned });
                }
                continue;
            }
            let mut arg = arg.clone();
            self.substitute_expr(&mut arg.value, env)?;
            out.push(arg);
        }
        Ok(out)
    }

    fn substitute_stmt(&mut self, stmt: &mut Stmt, env: &[(String, Bound)]) -> Res<()> {
        match stmt {
            Stmt::Expr(e) | Stmt::Let { value: e, .. } | Stmt::Return(Some(e), _) => self.substitute_expr(e, env),
            Stmt::Assign { target, value, .. } => { self.substitute_expr(target, env)?; self.substitute_expr(value, env) }
            Stmt::Return(None, _) => Ok(()),
            Stmt::For { lo, hi, body, .. } => {
                self.substitute_expr(lo, env)?;
                self.substitute_expr(hi, env)?;
                for s in &mut body.stmts { self.substitute_stmt(s, env)?; }
                Ok(())
            }
            Stmt::Map { name, .. } | Stmt::Each { var: name, .. }
            | Stmt::Emit { kind: name, .. } | Stmt::ImportTable { kind: name, .. } =>
                Err(e520(name.span, "a schedule function's pass body is one dispatch or draw call", "move the logic into the template or a kernel")),
            Stmt::If { cond, .. } =>
                Err(e520(cond.span, "a schedule function's pass body is one dispatch or draw call", "choose between template fragments with an `if` expression")),
        }
    }

    fn substitute_arm(&mut self, arm: &mut ExprBlock, env: &[(String, Bound)]) -> Res<()> {
        for stmt in &mut arm.body.stmts { self.substitute_stmt(stmt, env)?; }
        self.substitute_expr(&mut arm.value, env)
    }

    fn substitute_expr(&mut self, e: &mut Expr, env: &[(String, Bound)]) -> Res<()> {
        e.id = self.fresh_id();
        if let ExprKind::Name(n) = &e.kind {
            return match lookup(env, n) {
                None => Ok(()),
                Some(Bound::One(value)) => {
                    *e = value.clone();
                    self.refresh_ids(e);
                    Ok(())
                }
                Some(Bound::Rest(_)) => Err(e520(e.span, format!("`..{n}` is a list of arguments"), "pass it as positional arguments or list it in reads/writes")),
            };
        }
        match &mut e.kind {
            ExprKind::Name(_) | ExprKind::Num { .. } | ExprKind::Bool(_) | ExprKind::String(_) => {}
            ExprKind::If { condition, then, otherwise, cases } => {
                self.substitute_expr(condition, env)?;
                if let Some(cases) = cases {
                    for (_, value) in &mut cases.rest { self.substitute_expr(value, env)?; }
                }
                self.substitute_arm(then, env)?;
                self.substitute_arm(otherwise, env)?;
            }
            ExprKind::Unproved { step_scale, body } => {
                self.substitute_expr(step_scale, env)?;
                self.substitute_arm(body, env)?;
            }
            ExprKind::FiniteDiff { args, .. } | ExprKind::Call { args, .. } | ExprKind::Ctor { args, .. } => {
                *args = self.substitute_args(args, env)?;
            }
            ExprKind::Member(base, _) | ExprKind::Unary(_, base) => self.substitute_expr(base, env)?,
            ExprKind::Index(a, b) | ExprKind::Binary(_, a, b) => {
                self.substitute_expr(a, env)?;
                self.substitute_expr(b, env)?;
            }
        }
        self.fold_int_const(e);
        Ok(())
    }

    fn fold_int_const(&mut self, e: &mut Expr) {
        let span = e.span;
        let folded = match &e.kind {
            ExprKind::Binary(op, a, b) => {
                let (Some(x), Some(y)) = (exact_int(a), exact_int(b)) else { return };
                match op {
                    BinOp::Add => x.checked_add(y),
                    BinOp::Sub => x.checked_sub(y),
                    BinOp::Mul => x.checked_mul(y),
                    BinOp::Div if y != 0 => x.checked_div(y),
                    BinOp::Rem if y != 0 => x.checked_rem(y),
                    BinOp::BitAnd => Some(x & y),
                    BinOp::BitOr => Some(x | y),
                    BinOp::BitXor => Some(x ^ y),
                    BinOp::Shl if (0..64).contains(&y) => x.checked_shl(y as u32),
                    BinOp::Shr if (0..64).contains(&y) => x.checked_shr(y as u32),
                    BinOp::Div | BinOp::Rem | BinOp::Shl | BinOp::Shr
                    | BinOp::Lt | BinOp::Le | BinOp::Gt | BinOp::Ge | BinOp::Eq | BinOp::Ne
                    | BinOp::And | BinOp::Or => None,
                }
            }
            ExprKind::Unary(UnOp::Neg, a) => exact_int(a).and_then(i64::checked_neg),
            ExprKind::Unary(UnOp::Not, _) | ExprKind::Unproved { .. } | ExprKind::FiniteDiff { .. }
            | ExprKind::If { .. } | ExprKind::Num { .. } | ExprKind::Bool(_) | ExprKind::String(_)
            | ExprKind::Name(_) | ExprKind::Member(..) | ExprKind::Index(..) | ExprKind::Call { .. }
            | ExprKind::Ctor { .. } => None,
        };
        if let Some(val) = folded {
            *e = self.int_expr(val, span);
        }
    }

    fn refresh_ids(&mut self, e: &mut Expr) {
        e.id = self.fresh_id();
        match &mut e.kind {
            ExprKind::Name(_) | ExprKind::Num { .. } | ExprKind::Bool(_) | ExprKind::String(_) => {}
            ExprKind::If { condition, then, otherwise, cases } => {
                self.refresh_ids(condition);
                if let Some(cases) = cases {
                    for (_, value) in &mut cases.rest { self.refresh_ids(value); }
                }
                self.refresh_arm_ids(then);
                self.refresh_arm_ids(otherwise);
            }
            ExprKind::Unproved { step_scale, body } => {
                self.refresh_ids(step_scale);
                self.refresh_arm_ids(body);
            }
            ExprKind::FiniteDiff { args, .. } | ExprKind::Call { args, .. } | ExprKind::Ctor { args, .. } => {
                for arg in args { self.refresh_ids(&mut arg.value); }
            }
            ExprKind::Member(base, _) | ExprKind::Unary(_, base) => self.refresh_ids(base),
            ExprKind::Index(a, b) | ExprKind::Binary(_, a, b) => {
                self.refresh_ids(a);
                self.refresh_ids(b);
            }
        }
    }

    fn refresh_arm_ids(&mut self, arm: &mut ExprBlock) {
        for stmt in &mut arm.body.stmts { self.refresh_stmt_ids(stmt); }
        self.refresh_ids(&mut arm.value);
    }

    fn refresh_stmt_ids(&mut self, stmt: &mut Stmt) {
        match stmt {
            Stmt::Expr(e) | Stmt::Let { value: e, .. } | Stmt::Return(Some(e), _) | Stmt::ImportTable { index: e, .. } => self.refresh_ids(e),
            Stmt::Assign { target, value, .. } => { self.refresh_ids(target); self.refresh_ids(value); }
            Stmt::Return(None, _) => {}
            Stmt::Map { head, stages, .. } => {
                self.refresh_ids(head);
                for (_, args) in stages { for a in args { self.refresh_ids(a); } }
            }
            Stmt::If { cond, then, otherwise } => {
                self.refresh_ids(cond);
                for s in &mut then.stmts { self.refresh_stmt_ids(s); }
                if let Some(o) = otherwise { for s in &mut o.stmts { self.refresh_stmt_ids(s); } }
            }
            Stmt::Each { values, body, .. } => {
                for v in values { self.refresh_ids(v); }
                for s in &mut body.stmts { self.refresh_stmt_ids(s); }
            }
            Stmt::For { lo, hi, body, .. } => {
                self.refresh_ids(lo);
                self.refresh_ids(hi);
                for s in &mut body.stmts { self.refresh_stmt_ids(s); }
            }
            Stmt::Emit { fields, .. } => {
                for (_, e) in fields { self.refresh_ids(e); }
            }
        }
    }
}

fn exact_int(e: &Expr) -> Option<i64> {
    match &e.kind {
        ExprKind::Num { value, float: false, suffix: NumSuffix::None, .. } if value.fract() == 0.0 => Some(*value as i64),
        ExprKind::Unary(UnOp::Neg, inner) => exact_int(inner).and_then(i64::checked_neg),
        ExprKind::Num { .. } | ExprKind::Unary(..) | ExprKind::Unproved { .. } | ExprKind::FiniteDiff { .. }
        | ExprKind::If { .. } | ExprKind::Bool(_) | ExprKind::String(_) | ExprKind::Name(_)
        | ExprKind::Member(..) | ExprKind::Index(..) | ExprKind::Call { .. } | ExprKind::Ctor { .. }
        | ExprKind::Binary(..) => None,
    }
}

fn value_label(e: &Expr, idx: usize) -> String {
    match &e.kind {
        ExprKind::Name(n) => {
            let clean: String = n.chars().filter(|c| c.is_ascii_alphanumeric() || *c == '_').collect();
            if clean.is_empty() { idx.to_string() } else { clean }
        }
        ExprKind::Num { value, float: false, .. } if value.fract() == 0.0 => (*value as i64).to_string(),
        ExprKind::Num { text, .. } => {
            let clean: String = text.chars().map(|c| if c.is_ascii_alphanumeric() { c } else { '_' }).collect();
            if clean.is_empty() { idx.to_string() } else { clean }
        }
        ExprKind::Bool(b) => b.to_string(),
        ExprKind::String(s) => {
            let clean: String = s.trim_matches('"').chars().filter(|c| c.is_ascii_alphanumeric() || *c == '_').collect();
            if clean.is_empty() { idx.to_string() } else { clean }
        }
        ExprKind::Unary(UnOp::Neg, inner) => {
            if let Some(v) = exact_int(inner) { format!("neg_{v}") } else { idx.to_string() }
        }
        ExprKind::Unary(UnOp::Not, _) | ExprKind::Unproved { .. } | ExprKind::FiniteDiff { .. }
        | ExprKind::If { .. } | ExprKind::Member(..) | ExprKind::Index(..) | ExprKind::Call { .. }
        | ExprKind::Ctor { .. } | ExprKind::Binary(..) => idx.to_string(),
    }
}

fn eval_meta(e: &Expr, env: &[(String, Bound)], consts: &BTreeMap<String, Expr>, depth: u32) -> Res<MetaVal> {
    if depth > 32 {
        return Err(e520(e.span, "cyclic constant in schedule meta-expression", "remove the cycle"));
    }
    match &e.kind {
        ExprKind::Num { value, float, .. } => {
            if !float && value.fract() == 0.0 { Ok(MetaVal::Int(*value as i64)) } else { Ok(MetaVal::Float(*value)) }
        }
        ExprKind::Bool(b) => Ok(MetaVal::Bool(*b)),
        ExprKind::Name(n) => {
            if let Some(Bound::One(bound)) = lookup(env, n) {
                return eval_meta(bound, env, consts, depth + 1);
            }
            if let Some(val) = consts.get(n) {
                return eval_meta(val, env, consts, depth + 1);
            }
            Err(e520(e.span, format!("unknown stage-0 constant `{n}` in schedule meta-expression"), "use a literal, `const`, `param`, or `build for` variable"))
        }
        ExprKind::Unary(UnOp::Neg, x) => match eval_meta(x, env, consts, depth + 1)? {
            MetaVal::Int(v) => Ok(MetaVal::Int(-v)),
            MetaVal::Float(v) => Ok(MetaVal::Float(-v)),
            MetaVal::Bool(_) => Err(e520(e.span, "cannot negate a boolean in schedule meta-expression", "negate a number")),
        },
        ExprKind::Unary(UnOp::Not, x) => match eval_meta(x, env, consts, depth + 1)? {
            MetaVal::Bool(b) => Ok(MetaVal::Bool(!b)),
            MetaVal::Int(_) | MetaVal::Float(_) => Err(e520(e.span, "cannot apply `!` to a number", "apply `!` to a boolean")),
        },
        ExprKind::Binary(op, a, b) => {
            let va = eval_meta(a, env, consts, depth + 1)?;
            let vb = eval_meta(b, env, consts, depth + 1)?;
            match (op, va, vb) {
                (BinOp::And, MetaVal::Bool(x), MetaVal::Bool(y)) => Ok(MetaVal::Bool(x && y)),
                (BinOp::Or, MetaVal::Bool(x), MetaVal::Bool(y)) => Ok(MetaVal::Bool(x || y)),
                (BinOp::Eq, MetaVal::Bool(x), MetaVal::Bool(y)) => Ok(MetaVal::Bool(x == y)),
                (BinOp::Ne, MetaVal::Bool(x), MetaVal::Bool(y)) => Ok(MetaVal::Bool(x != y)),
                (BinOp::Add, MetaVal::Int(x), MetaVal::Int(y)) => Ok(MetaVal::Int(x.wrapping_add(y))),
                (BinOp::Sub, MetaVal::Int(x), MetaVal::Int(y)) => Ok(MetaVal::Int(x.wrapping_sub(y))),
                (BinOp::Mul, MetaVal::Int(x), MetaVal::Int(y)) => Ok(MetaVal::Int(x.wrapping_mul(y))),
                (BinOp::Div, MetaVal::Int(x), MetaVal::Int(y)) if y != 0 => Ok(MetaVal::Int(x / y)),
                (BinOp::Rem, MetaVal::Int(x), MetaVal::Int(y)) if y != 0 => Ok(MetaVal::Int(x % y)),
                (BinOp::BitAnd, MetaVal::Int(x), MetaVal::Int(y)) => Ok(MetaVal::Int(x & y)),
                (BinOp::BitOr, MetaVal::Int(x), MetaVal::Int(y)) => Ok(MetaVal::Int(x | y)),
                (BinOp::BitXor, MetaVal::Int(x), MetaVal::Int(y)) => Ok(MetaVal::Int(x ^ y)),
                (BinOp::Shl, MetaVal::Int(x), MetaVal::Int(y)) if (0..64).contains(&y) => Ok(MetaVal::Int(x << y)),
                (BinOp::Shr, MetaVal::Int(x), MetaVal::Int(y)) if (0..64).contains(&y) => Ok(MetaVal::Int(x >> y)),
                (BinOp::Lt, MetaVal::Int(x), MetaVal::Int(y)) => Ok(MetaVal::Bool(x < y)),
                (BinOp::Le, MetaVal::Int(x), MetaVal::Int(y)) => Ok(MetaVal::Bool(x <= y)),
                (BinOp::Gt, MetaVal::Int(x), MetaVal::Int(y)) => Ok(MetaVal::Bool(x > y)),
                (BinOp::Ge, MetaVal::Int(x), MetaVal::Int(y)) => Ok(MetaVal::Bool(x >= y)),
                (BinOp::Eq, MetaVal::Int(x), MetaVal::Int(y)) => Ok(MetaVal::Bool(x == y)),
                (BinOp::Ne, MetaVal::Int(x), MetaVal::Int(y)) => Ok(MetaVal::Bool(x != y)),
                (op, MetaVal::Int(x), MetaVal::Float(y)) => eval_float_binop(*op, x as f64, y, e.span),
                (op, MetaVal::Float(x), MetaVal::Int(y)) => eval_float_binop(*op, x, y as f64, e.span),
                (op, MetaVal::Float(x), MetaVal::Float(y)) => eval_float_binop(*op, x, y, e.span),
                (BinOp::Add | BinOp::Sub | BinOp::Mul | BinOp::Div | BinOp::Rem | BinOp::Lt | BinOp::Le
                | BinOp::Gt | BinOp::Ge | BinOp::Eq | BinOp::Ne | BinOp::And | BinOp::Or
                | BinOp::BitAnd | BinOp::BitOr | BinOp::BitXor | BinOp::Shl | BinOp::Shr,
                MetaVal::Int(_) | MetaVal::Float(_) | MetaVal::Bool(_),
                MetaVal::Int(_) | MetaVal::Float(_) | MetaVal::Bool(_)) => {
                    Err(e520(e.span, "invalid operand types in schedule meta-expression", "use integer or boolean constants"))
                }
            }
        }
        ExprKind::If { condition, then, otherwise, cases: None } => {
            let taken = eval_bool(condition, env, consts, depth + 1)?;
            let arm = if taken { then } else { otherwise };
            if !arm.body.stmts.is_empty() {
                return Err(e520(e.span, "meta `if` arm must be a single expression", "use a pure expression"));
            }
            eval_meta(&arm.value, env, consts, depth + 1)
        }
        ExprKind::Call { callee, args } if matches!(callee.name.as_str(), "min" | "max" | "abs") => {
            let vals: Vec<_> = args.iter().map(|a| eval_meta(&a.value, env, consts, depth + 1)).collect::<Res<_>>()?;
            match (callee.name.as_str(), vals.as_slice()) {
                ("min", [MetaVal::Int(a), MetaVal::Int(b)]) => Ok(MetaVal::Int((*a).min(*b))),
                ("max", [MetaVal::Int(a), MetaVal::Int(b)]) => Ok(MetaVal::Int((*a).max(*b))),
                ("abs", [MetaVal::Int(a)]) => Ok(MetaVal::Int(a.abs())),
                ("min", [MetaVal::Float(a), MetaVal::Float(b)]) => Ok(MetaVal::Float(a.min(*b))),
                ("max", [MetaVal::Float(a), MetaVal::Float(b)]) => Ok(MetaVal::Float(a.max(*b))),
                ("abs", [MetaVal::Float(a)]) => Ok(MetaVal::Float(a.abs())),
                _ => Err(e520(e.span, "invalid arguments to meta builtin", "pass scalar numeric constants")),
            }
        }
        ExprKind::If { cases: Some(_), .. } | ExprKind::Unproved { .. } | ExprKind::FiniteDiff { .. }
        | ExprKind::String(_) | ExprKind::Member(..) | ExprKind::Index(..) | ExprKind::Call { .. }
        | ExprKind::Ctor { .. } => Err(e520(e.span, "unsupported expression in schedule `build for` / `build if`", "use stage-0 integer or boolean constants")),
    }
}

fn eval_float_binop(op: BinOp, x: f64, y: f64, span: Span) -> Res<MetaVal> {
    match op {
        BinOp::Add => Ok(MetaVal::Float(x + y)),
        BinOp::Sub => Ok(MetaVal::Float(x - y)),
        BinOp::Mul => Ok(MetaVal::Float(x * y)),
        BinOp::Div if y != 0.0 => Ok(MetaVal::Float(x / y)),
        BinOp::Lt => Ok(MetaVal::Bool(x < y)),
        BinOp::Le => Ok(MetaVal::Bool(x <= y)),
        BinOp::Gt => Ok(MetaVal::Bool(x > y)),
        BinOp::Ge => Ok(MetaVal::Bool(x >= y)),
        BinOp::Eq => Ok(MetaVal::Bool(x == y)),
        BinOp::Ne => Ok(MetaVal::Bool(x != y)),
        BinOp::Div | BinOp::Rem | BinOp::And | BinOp::Or | BinOp::BitAnd | BinOp::BitOr
        | BinOp::BitXor | BinOp::Shl | BinOp::Shr => {
            Err(e520(span, "unsupported floating-point operator in schedule meta-expression", "use integer constants"))
        }
    }
}

fn eval_int(e: &Expr, env: &[(String, Bound)], consts: &BTreeMap<String, Expr>, depth: u32) -> Res<i64> {
    match eval_meta(e, env, consts, depth)? {
        MetaVal::Int(n) => Ok(n),
        MetaVal::Float(x) if x.is_finite() && x.fract() == 0.0 => Ok(x as i64),
        MetaVal::Float(_) | MetaVal::Bool(_) => Err(e520(e.span, "expected an integer bound in `build for`", "use an integer expression")),
    }
}

fn eval_bool(e: &Expr, env: &[(String, Bound)], consts: &BTreeMap<String, Expr>, depth: u32) -> Res<bool> {
    match eval_meta(e, env, consts, depth)? {
        MetaVal::Bool(b) => Ok(b),
        MetaVal::Int(_) | MetaVal::Float(_) => Err(e520(e.span, "expected a boolean condition in `build if`", "write a boolean comparison such as `lvl > 0`")),
    }
}

fn bind(function: &ScheduleDecl, call: &PassDecl) -> Res<Env> {
    let name = &function.name.name;
    let mut positional: VecDeque<_> = call.args.iter().filter(|a| a.name.is_none()).map(|a| a.value.clone()).collect();
    let mut named: Vec<_> = call.args.iter().filter_map(|a| a.name.as_ref().map(|n| (n, &a.value))).collect();
    let mut env = Env::new();
    for param in &function.params {
        match param {
            ScheduleParam::One { name: p, default } => {
                let value = if let Some(i) = named.iter().position(|(n, _)| n.name == p.name) {
                    named.remove(i).1.clone()
                } else if let Some(value) = positional.pop_front() {
                    value
                } else if let Some(value) = default {
                    value.clone()
                } else {
                    return Err(e520(call.verb.span, format!("`{name}` needs `{}`", p.name), format!("write `{name}(..., {}: ...)`", p.name)));
                };
                env.push((p.name.clone(), Bound::One(value)));
            }
            ScheduleParam::Rest(p) => env.push((p.name.clone(), Bound::Rest(positional.drain(..).collect()))),
        }
    }
    if let Some((n, _)) = named.first() { return Err(e520(n.span, format!("`{name}` has no parameter `{}`", n.name), "remove the argument")); }
    if let Some(extra) = positional.front() {
        return Err(e520(extra.span, format!("`{name}` takes {} positional arguments", function.params.len()), "remove the extra argument"));
    }
    Ok(env)
}

fn lookup<'e>(env: &'e [(String, Bound)], name: &str) -> Option<&'e Bound> {
    env.iter().rev().find(|(n, _)| n == name).map(|(_, b)| b)
}

fn stores(names: &[Ident], env: &[(String, Bound)]) -> Res<Vec<Ident>> {
    let mut out = Vec::with_capacity(names.len());
    for n in names {
        let values = match lookup(env, &n.name) {
            None => { out.push(n.clone()); continue; }
            Some(Bound::One(value)) => std::slice::from_ref(value),
            Some(Bound::Rest(values)) => values.as_slice(),
        };
        for value in values {
            let ExprKind::Name(store) = &value.kind else {
                return Err(e520(value.span, format!("`{}` lists a store, but this argument is a value", n.name), "pass a store or kind name"));
            };
            out.push(Ident { name: store.clone(), span: value.span });
        }
    }
    Ok(out)
}
