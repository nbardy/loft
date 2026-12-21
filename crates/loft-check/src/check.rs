//! The checker (draft §2A, §2B, §3): affine spaces (`Pt - Pt : Vec`, `Pt + Pt` is E104, a transform applies only in
//! its source space), generative map spaces with `.cell`/`.to_parent`/`.from_parent`, query signatures, and staging:
//! E401/E402 on kind parameters, E403 stage-0 statements outside `comptime fn`, E404 kind code reading stage 0.
//! Output: the type of every expression, by id.

use crate::Prog;
use loft_builtins::{ArgShape, Builtin, BuiltinSpec, MotionClass, PolyRule, RetShape, SigRule, lookup};
use loft_ir::{Code, Diag, ImageFormat, Res, Span};
use loft_parse::ast::*;
use std::collections::{BTreeMap, HashMap, HashSet};

#[derive(Clone)]
struct Local {
    ty: Ty,
    mutable: bool,
    /// For a `map` name: the parent space and whether a mirror stage gives it a `.cell`.
    map: Option<(Space, bool)>,
    span: Span,
}

pub struct Ck<'p, 'a> {
    pub(crate) hints: Option<&'p mut crate::infer::Hints>,
    kernel: Option<&'a KernelDecl>,
    atomic_writes: BTreeMap<String, Determinism>,
    ownership: Option<(String, Vec<String>)>,
    /// A kind query is being checked: `K[i]` reads kind K's rows (laws declare `[K]` parameters instead).
    query: bool,
    p: &'p Prog<'a>,
    types: &'p mut Vec<Ty>,
    scopes: Vec<HashMap<String, Local>>,
    /// The fn being checked is stage 0.
    comptime: bool,
    stage: Option<ShaderStage>,
    ret: Ty,
    fresh: u32,
    /// Space variables of the fn being checked (`'s` in its signature).
    sig_vars: Vec<String>,
}

/// Values a kind's parameters may jointly take (spec §2.4: "cardinality ≤ 8"). A scene compiles
/// the one variant its rows use; stage 0 rejects rows that disagree.
pub const VARIANT_BUDGET: u64 = 8;

pub struct CheckedEffects {
    pub kernels: BTreeMap<String, BTreeMap<String, Determinism>>,
}

#[derive(Clone, Copy, Debug)]
pub struct Target { pub format: ImageFormat, pub extent: TargetExtent, pub samples: u8, pub persistent: bool, pub reset_on_cut: bool, pub ping_pong: bool }

impl PartialEq for Target {
    fn eq(&self, o: &Self) -> bool {
        std::mem::discriminant(&self.format) == std::mem::discriminant(&o.format)
            && (self.extent, self.samples, self.persistent, self.reset_on_cut, self.ping_pong)
                == (o.extent, o.samples, o.persistent, o.reset_on_cut, o.ping_pong)
    }
}

fn diag(code: Code, span: Span, msg: impl Into<String>, fix: impl Into<String>) -> Diag { Diag::new(code, span, msg, fix) }
fn e003(span: Span, msg: impl Into<String>, fix: impl Into<String>) -> Diag { diag(Code::E003, span, msg, fix) }
fn e011(span: Span, msg: impl Into<String>, fix: impl Into<String>) -> Diag { diag(Code::E011, span, msg, fix) }
fn e104(span: Span, msg: impl Into<String>, fix: impl Into<String>) -> Diag { diag(Code::E104, span, msg, fix) }
fn e403(span: Span, msg: impl Into<String>, fix: impl Into<String>) -> Diag { diag(Code::E403, span, msg, fix) }
fn e404(span: Span, msg: impl Into<String>, fix: impl Into<String>) -> Diag { diag(Code::E404, span, msg, fix) }
fn e405(span: Span, msg: impl Into<String>, fix: impl Into<String>) -> Diag { diag(Code::E405, span, msg, fix) }
fn e504(span: Span, msg: impl Into<String>, fix: impl Into<String>) -> Diag { diag(Code::E504, span, msg, fix) }
fn e602(span: Span, msg: impl Into<String>, fix: impl Into<String>) -> Diag { diag(Code::E602, span, msg, fix) }

pub(crate) fn target(decl: &TargetDecl) -> Res<Target> {
    let format = match decl.format.name.as_str() {
        "rg32uint" => ImageFormat::Rg32Uint,
        "rgba16f" | "rgba16float" => ImageFormat::Rgba16Float,
        "rgba32f" | "rgba32float" => ImageFormat::Rgba32Float,
        "depth32f" | "depth32float" => ImageFormat::Depth32Float,
        _ => return Err(e003(decl.format.span, "unknown target format", "use rg32uint, rgba16f, rgba32f or depth32f")),
    };
    match decl.extent {
        TargetExtent::Fixed(w, h) if w == 0 || h == 0 => {
            return Err(e602(decl.span, "target sides must be positive", "write a nonzero width and height"));
        }
        TargetExtent::View(scale) if !scale.is_finite() || scale <= 0.0 => {
            return Err(e602(decl.span, "target scale must be finite and positive", "write `view` or `view * scale`"));
        }
        TargetExtent::Fixed(..) | TargetExtent::View(_) => {}
    }
    let samples = match decl.samples {
        1 => 1,
        4 => 4,
        _ => return Err(e602(decl.span, "unsupported target sample count", "use `msaa 1` or `msaa 4`")),
    };
    Ok(Target { format, extent: decl.extent, samples, persistent: decl.persistent, reset_on_cut: decl.reset_on_cut, ping_pong: decl.ping_pong })
}

pub fn check(p: &Prog, types: &mut Vec<Ty>) -> Res<CheckedEffects> {
    let mut ck = Ck::new(p, types);
    for (name, target) in p.aliases.values() {
        ck.resolve_named(name, true, &mut vec![])?;
        ck.resolve(target, true)?;
    }
    for (name, fields) in p.structs.values() {
        ck.resolve_named(name, true, &mut vec![])?;
        ck.comptime = true;
        ck.scopes = vec![HashMap::new()];
        let mut seen = HashSet::new();
        for field in *fields {
            if !seen.insert(&field.name.name) {
                return Err(e011(field.name.span, "duplicate struct column", "give each column a distinct name"));
            }
            let t = ck.resolve(&field.ty, true)?;
            if let Some(range) = &field.range { ck.range(range)?; }
            if let Some(value) = &field.default {
                let from = ck.expr(value)?;
                ck.check_contextual(value, &from, &t)?;
            }
        }
    }
    for c in p.consts.values() {
        ck.comptime = c.comptime;
        ck.scopes = vec![HashMap::new()];
        let t = ck.expr(&c.value)?;
        if let Some(r) = &c.range { ck.range(r)?; }
        if let Some(ty) = &c.ty {
            let want = ck.resolve(ty, true)?;
            if c.comptime && let Ty::Struct(sname) = &want && let Some(&(_, fields)) = p.structs.get(sname.as_str()) {
                if c.range.is_some() {
                    return Err(e003(c.name.span, "grouped `param` struct cannot carry a scalar range",
                        "put `in lo..hi` ranges on the struct's fields instead of the whole param"));
                }
                for field in fields {
                    let ft = ck.resolve(&field.ty, true)?;
                    if !matches!(ft, Ty::F32 | Ty::VecN(2..=4)) {
                        return Err(e003(field.ty.span(), format!("grouped `param` struct field `{}` has unsupported type `{ft}`", field.name.name),
                            "use f, v2, v3/rgb, or v4 fields in a param struct"));
                    }
                }
            }
            ck.check_contextual(&c.value, &t, &want)?;
        }
    }
    for w in p.wgsl_uses.values() {
        ck.comptime = true;
        ck.scopes = vec![HashMap::new()];
        let mut seen = HashSet::new();
        for (key, val) in &w.overrides {
            if !seen.insert(&key.name) {
                return Err(e011(key.span, format!("duplicate WGSL override `{}`", key.name), "specify each override once"));
            }
            let t = ck.expr(val)?;
            if !matches!(t, Ty::F32 | Ty::U32 | Ty::I32 | Ty::Bool | Ty::AbstractInt) {
                return Err(e003(val.span, format!("WGSL override `{}` must be a scalar f, u, i or bool, found {t}", key.name),
                    "pass a scalar stage-0 expression"));
            }
            if let Some(abi) = p.wgsl_abis.get(w.alias.name.as_str())
                && !abi.overrides.iter().any(|o| o == &key.name)
            {
                return Err(e011(key.span, format!("unknown WGSL override `{}` in `{}`", key.name, w.path),
                    "name an `override` constant declared in the imported WGSL module"));
            }
        }
    }
    for sc in p.scans.values() { ck.scan(sc)?; }
    for k in p.kinds.values() { ck.kind_params(k)?; }
    for f in p.fns.values() { ck.func(f, None)?; }
    for k in p.kinds.values() { ck.kind(k)?; }
    let (mut owners, mut tiers) = (HashMap::new(), HashMap::new());
    for s in motion_schedule(p)? {
        let (Some(law), Some(k)) = (s.law, s.target) else { continue };
        if let Some((tier, first)) = tiers.insert(&k.name, (law.tier, law.f.name.span)) && tier != law.tier {
            return Err(e504(law.f.name.span, "Det and NonDet laws share a row table", "schedule the NonDet laws on their own kind")
                .note(first, "other tier scheduled here"));
        }
        for f in &law.writes {
            if let Some(prev) = owners.insert((&k.name, &f.name), f.span) {
                return Err(diag(Code::E502, f.span, format!("conflicting writes on {}.{}", k.name, f.name),
                    "give one scheduled law ownership of this field").note(prev, "first writer declared here"));
            }
        }
    }
    let det_roots = p.laws.values().filter(|l| l.tier.is_det()).map(|l| &l.f)
        .chain(p.kernels.values().filter(|k| k.tier.is_det()).map(|k| &k.f));
    for root in det_roots {
        let (reachable, constants) = crate::references::reachable(p, &[root], &[]);
        let mut calls = crate::references::References::default();
        for name in constants { calls.expr(&p.consts[name.as_str()].value, &[]); }
        for f in std::iter::once(root).chain(reachable) {
            if f.refuses_unverified_raw() {
                return Err(e504(f.name.span, "deterministic operation reaches unverified raw WGSL",
                    "mark the law or kernel nondet, or write the operation in Loft"));
            }
            calls.calls.extend(crate::references::References::function(f).calls);
        }
        if let Some(call) = calls.calls.iter().find(|c| {
            let Some((alias, member)) = c.name.split_once("::") else { return false };
            if !p.wgsl_uses.contains_key(alias) { return false; }
            let det_ok = p.wgsl_abis.get(alias)
                .and_then(|abi| abi.functions.iter().find(|f| f.name == member))
                .is_some_and(|f| f.profile.det
                    && f.profile.purity != loft_ir::wgsl_abi::WgslPurity::SideEffecting
                    && !f.profile.reads_frame_clock);
            !det_ok
        }) {
            return Err(e504(call.span, format!("deterministic operation reaches non-deterministic or impure WGSL function `{}`", call.name),
                "mark the law or kernel `nondet`, or call a pure deterministic WGSL helper"));
        }
        if let Some(call) = calls.calls.into_iter().find(|c| !p.fns.contains_key(c.name.as_str())
            && lookup(builtin_name(&c.name)).is_some_and(|spec| spec.motion_math == MotionClass::Unavailable))
        {
            return Err(e504(call.span, "no deterministic motion implementation for this operation", "rewrite it using deterministic operations"));
        }
    }
    for k in p.kinds.values() {
        if let Some(trace) = k.query(QueryKind::Trace) {
            let deps = crate::references::proof_dependencies(p, trace);
            if let Some(f) = deps.iter().find(|f| f.raw.is_some()) {
                return Err(diag(Code::E211, f.name.span, "raw WGSL has no proven spatial Lipschitz bound",
                    "write the trace term in Loft or move it to the material"));
            }
            if let Some(call) = std::iter::once(trace).chain(deps).flat_map(|f| crate::references::References::function(f).calls)
                .find(|c| c.name.split_once("::").is_some_and(|(a, _)| p.wgsl_uses.contains_key(a)))
            {
                return Err(diag(Code::E211, call.span, "imported WGSL function has no proven spatial Lipschitz bound",
                    "write the trace term in Loft or move it to the material"));
            }
        }
    }
    let mut effects = BTreeMap::new();
    for k in p.kernels.values() { effects.insert(k.f.name.name.clone(), ck.kernel(k)?); }
    for law in p.laws.values() { ck.motion(&law.f, Some(&law.writes))?; }
    for f in p.checks.values() { ck.motion(f, None)?; }
    check_schedule_passes(p)?;
    Ok(CheckedEffects { kernels: effects })
}

fn check_trigger(trigger: &ScheduleTrigger) -> Res<()> {
    if let ScheduleTrigger::Every { period, phase, .. } = trigger {
        if let ExprKind::Num { value, float, .. } = &period.kind && (*float || *value < 1.0 || value.fract() != 0.0) {
            return Err(e602(period.span, "`on every(N)` requires a positive integer period", "write e.g. `on every(4)`"));
        }
        if let Some(p) = phase && let ExprKind::Num { value, float, .. } = &p.kind && (*float || *value < 0.0 || value.fract() != 0.0) {
            return Err(e602(p.span, "`on every(N, phase: K)` requires a nonnegative integer phase", "write e.g. `on every(4, phase: 1)`"));
        }
    }
    Ok(())
}

fn check_pass_list(p: &Prog<'_>, passes: &[PassDecl]) -> Res<()> {
    for pass in passes {
        if let Some(trig) = &pass.trigger { check_trigger(trig)?; }
        if let Some(rep) = &pass.repeat { check_pass_list(p, &rep.passes)?; }
        if let Some(fuse) = &pass.fuse {
            if fuse.stmts.is_empty() {
                return Err(diag(Code::E520, fuse.span, "empty `fuse` block", "add at least one `|>` stage statement"));
            }
            let mut seen_binds = HashSet::new();
            for (idx, stmt) in fuse.stmts.iter().enumerate() {
                if let Some(bind) = &stmt.bind {
                    if !seen_binds.insert(bind.name.as_str()) {
                        return Err(e011(bind.span, format!("duplicate fuse binding `{}`", bind.name),
                            "give each `let` binding in a fuse block a distinct name"));
                    }
                } else if idx + 1 < fuse.stmts.len() {
                    return Err(diag(Code::E520, stmt.span, "intermediate fuse statement must bind a name",
                        "write `let name = ...` for every statement before the final sink"));
                }
                if let FuseInput::Add(ids) = &stmt.input && ids.len() < 2 {
                    return Err(diag(Code::E520, stmt.span, "additive fuse input needs at least two operands", "write `a + b`"));
                }
                for stage in &stmt.stages {
                    if pass.is_det()
                        && let Some((alias, member)) = stage.callee.name.split_once("::")
                        && p.wgsl_uses.contains_key(alias)
                        && p.wgsl_abis.get(alias)
                            .and_then(|abi| abi.functions.iter().find(|f| f.name == member))
                            .is_some_and(|f| !f.profile.det || f.profile.purity == loft_ir::wgsl_abi::WgslPurity::SideEffecting)
                    {
                        return Err(e504(stage.callee.span,
                            format!("deterministic fuse block invokes non-deterministic or impure WGSL stage `{member}`"),
                            "mark the fuse block `nondet(...)` or call a pure deterministic stage"));
                    }
                }
            }
        }
        let Some(resources) = &pass.resources else { continue };
        let Some((last, head)) = resources.tiers.split_last() else { continue };
        if !last.is_default {
            return Err(diag(Code::E520, pass.label.span, format!("tiered pass `{}` must end with a mandatory portable `tier default {{ ... }}`", pass.label.name), "add a portable `tier default { ... }` block as the final tier"));
        }
        for tier in head {
            if tier.is_default { return Err(diag(Code::E520, tier.span, "`tier default` must be the final fallback tier", "move `tier default { ... }` to the end of the pass")); }
        }
        for tier in &resources.tiers {
            if tier.is_default && !tier.requires.is_portable() {
                return Err(e504(tier.span, format!("`tier default` in pass `{}` must be portable (features = empty, shmem <= {} B, storage_binding <= {} B)",
                    pass.label.name, loft_ir::execution::PORTABLE_MAX_WORKGROUP_STORAGE, loft_ir::execution::PORTABLE_MAX_STORAGE_BINDING),
                    "move hardware features or elevated limits into an earlier `tier requires(...)` block"));
            }
            if pass.is_det() && tier.requires.gpu_features().requires_nondet() {
                return Err(e504(tier.span, format!("deterministic pass `{}` cannot require non-deterministic hardware features ({:?})",
                    pass.label.name, tier.requires.gpu_features().nondet_subset()),
                    "mark the pass `nondet(...)` with an explicit tolerance contract, or remove f16/coop_matrix/float32_atomics/ray_query from this tier"));
            }
        }
    }
    Ok(())
}

fn check_schedule_passes(p: &Prog<'_>) -> Res<()> {
    for bake in p.bakes.values() { if let Some(trig) = &bake.trigger { check_trigger(trig)?; } }
    if let Some(sched) = p.schedule { check_pass_list(p, &sched.passes)?; }
    Ok(())
}

/// Types one stage-0 expression (a schedule argument): it may read `comptime const`s and call any fn.
pub fn check_stage0_expr(p: &Prog, types: &mut Vec<Ty>, e: &Expr) -> Res<Ty> {
    let mut ck = Ck::new(p, types);
    ck.scopes.push(HashMap::new());
    ck.comptime = true;
    ck.expr(e)
}

fn runtime_read<'a>(p: &Prog<'a>, mut refs: crate::references::References<'a>) -> Option<Span> {
    let (mut visited, mut next) = (HashSet::new(), vec![]);
    loop {
        for (name, span) in refs.names {
            if name == "time" { return Some(span); }
            if let Some(c) = p.consts.get(name) && visited.insert((false, name)) {
                let mut child = crate::references::References::default();
                child.expr(&c.value, &[]);
                next.push(child);
            }
        }
        for call in refs.calls {
            let name = call.name.as_str();
            if let Some(f) = p.fns.get(name) {
                if visited.insert((true, name)) { next.push(crate::references::References::function(f)); }
            } else if matches!(name, "sample" | "sample_lod") {
                return Some(call.span);
            }
        }
        refs = next.pop()?;
    }
}

fn stage_error(site: Span, read: Span) -> Diag {
    e403(site, "build depends on runtime time", "move this calculation into a query or a law").note(read, "runtime time is read here")
}

fn swizzle_len(m: &str, max: usize) -> Option<usize> {
    let ok = m.len() <= 4 && (m.chars().all(|c| "xyzw"[..max].contains(c)) || m.chars().all(|c| "rgba"[..max].contains(c)));
    ok.then_some(m.len())
}

pub fn vec_like(g: Geo) -> bool { matches!(g, Geo::Vec | Geo::Dir | Geo::Norm) }

/// A scheduled row law or check, in schedule order.
pub struct Scheduled<'a> {
    pub f: &'a FnDecl,
    /// Absent for a check.
    pub law: Option<&'a LawDecl>,
    /// The kind named by the first parameter's type.
    pub target: Option<&'a Ident>,
    /// The schedule argument.
    pub span: Span,
}

fn collect_motion_passes<'a>(p: &Prog<'a>, passes: &'a [PassDecl], out: &mut Vec<Scheduled<'a>>) -> Res<()> {
    for pass in passes {
        if let Some(rep) = &pass.repeat {
            collect_motion_passes(p, &rep.passes, out)?;
            continue;
        }
        let is_law = match pass.verb.name.as_str() { "run_laws" => true, "check" => false, _ => continue };
        for a in &pass.args {
            let span = a.value.span;
            let ExprKind::Name(n) = &a.value.kind else {
                return Err(if is_law { e003(span, "expected a law name", "name a declared law") }
                    else { e405(span, "expected a scheduled law or check name", "use a row-local operation on a kind") });
            };
            let law = if is_law {
                Some(*p.laws.get(n.as_str()).ok_or_else(|| e011(span, "unknown scheduled law", "declare the law before scheduling it"))?)
            } else { None };
            let f = match law {
                Some(law) => &law.f,
                None => *p.checks.get(n.as_str()).ok_or_else(|| e011(span, "unknown scheduled law or check", "declare the named function"))?,
            };
            let target = if let Some(TyExpr::Name(k)) = f.params.first().and_then(|prm| prm.ty.as_ref()) { Some(k) } else { None };
            out.push(Scheduled { f, law, target, span });
        }
    }
    Ok(())
}

/// The one reading of `run_laws` and `check` passes: the checker enforces tiers
/// and write ownership on it, and motion lowering selects each kind's entries.
pub fn motion_schedule<'a>(p: &Prog<'a>) -> Res<Vec<Scheduled<'a>>> {
    let mut out = vec![];
    if let Some(s) = p.schedule {
        collect_motion_passes(p, &s.passes, &mut out)?;
    }
    Ok(out)
}

/// One slot per parameter or struct field. Supplied operands keep their source evaluation order.
#[derive(Clone, Copy)]
pub enum Argument<'a> {
    Supplied(usize),
    Spread { argument: usize, field: usize },
    Default(&'a Ident, &'a Expr),
}

pub enum ParameterList<'a> { Function(&'a FnDecl), Struct(&'a [RowField]) }

pub fn struct_fields<'a>(p: &Prog<'a>, ty: &Ty, span: Span) -> Res<&'a [RowField]> {
    if let Ty::Struct(name) = ty && let Some(&(_, fields)) = p.structs.get(name.as_str()) { return Ok(fields); }
    Err(e003(span, format!("cannot spread {ty}"), "spread a struct value"))
}

pub fn bind_arguments<'a>(
    parameters: ParameterList<'a>, args: &[Arg], span: Span,
    mut spread: impl FnMut(usize) -> Res<&'a [RowField]>,
) -> Res<Vec<Argument<'a>>> {
    let (parameters, parameter, argument, hint): (Vec<_>, _, _, _) = match parameters {
        ParameterList::Function(f) => {
            let (parameter, argument, hint) = if f.comptime {
                ("build parameter", "build argument", "use a name from the build fn signature")
            } else {
                ("parameter", "argument", "use a name from the fn signature")
            };
            (f.params.iter().map(|p| (&p.name, p.default.as_ref())).collect(), parameter, argument, hint)
        }
        ParameterList::Struct(fields) => (
            fields.iter().map(|f| (&f.name, f.default.as_ref())).collect(),
            "field", "struct argument", "use a declared struct field name",
        ),
    };
    let (mut slots, mut named) = (vec![None; parameters.len()], false);
    let first_spread = args.partition_point(|arg| !arg.is_spread());
    for (i, arg) in args[..first_spread].iter().enumerate() {
        let slot = match &arg.name {
            Some(label) => {
                named = true;
                parameters.iter().position(|(p, _)| p.name == label.name)
                    .ok_or_else(|| e003(label.span, format!("unknown {parameter} `{}`", label.name), hint))?
            }
            None if named => return Err(e003(arg.value.span, "positional argument after a named argument", "move positional arguments first")),
            None if i >= slots.len() => return Err(e003(arg.value.span, format!("extra positional {argument}"), "remove the extra argument")),
            None => i,
        };
        if slots[slot].replace(Argument::Supplied(i)).is_some() {
            return Err(e003(arg.value.span, format!("{parameter} `{}` was supplied twice", parameters[slot].0.name), "supply each parameter or field once"));
        }
    }
    // Fill only the vacant slots so explicit arguments and earlier spreads always win.
    for index in first_spread..args.len() {
        let fields = spread(index)?;
        for ((name, _), slot) in parameters.iter().zip(&mut slots) {
            if slot.is_none() && let Some(field) = fields.iter().position(|f| f.name.name == name.name) {
                *slot = Some(Argument::Spread { argument: index, field });
            }
        }
    }
    parameters.into_iter().zip(slots).map(|((name, default), supplied)| match (supplied, default) {
        (Some(binding), _) => Ok(binding),
        (None, Some(e)) => Ok(Argument::Default(name, e)),
        (None, None) => Err(e003(span, format!("missing {argument} `{}`", name.name), format!("supply `{}: ...`", name.name))),
    }).collect()
}

fn gpu_handle_type(name: &str, span: Span) -> Res<Ty> {
    let canonical = match name {
        "Depth2D" | "Sampler" | "ComparisonSampler" | "Tlas" => name.to_owned(),
        _ => {
            let Some((image @ ("Image" | "Image2D" | "Image3D" | "SampledImage2D" | "StorageImage2D"), format)) =
                name.strip_suffix('>').and_then(|n| n.split_once('<'))
            else {
                return Err(e003(span, "unknown GPU handle type", "declare an image, depth, sampler or acceleration structure parameter"));
            };
            let format = match format {
                "r16f" | "r16float" => "r16float",
                "r32f" | "r32float" => "r32float",
                "rgba16f" | "rgba16float" => "rgba16float",
                "rgba32f" | "rgba32float" => "rgba32float",
                "depth32f" | "depth32float" => "depth32float",
                "r8unorm" | "r32uint" | "rg32uint" | "rgba8unorm" => format,
                _ => return Err(e003(span, format!("unknown image handle format `{format}`"),
                    "use a supported image format, such as rgba16f, r32f or depth32f")),
            };
            format!("{image}<{format}>")
        }
    };
    // A nominal name keeps resource kinds distinct without changing downstream exhaustive type matches.
    Ok(Ty::Struct(format!("{GPU_HANDLE_PREFIX}{canonical}")))
}

impl<'p, 'a> Ck<'p, 'a> {
    pub fn new(p: &'p Prog<'a>, types: &'p mut Vec<Ty>) -> Self {
        Self {
            p, types, scopes: vec![], comptime: false, stage: None, ret: Ty::Void, fresh: 0, sig_vars: vec![],
            hints: None, ownership: None, query: false, kernel: None, atomic_writes: BTreeMap::new(),
        }
    }

    fn lookup(&self, n: &str) -> Option<&Local> { self.scopes.iter().rev().find_map(|s| s.get(n)) }
    fn bind(&mut self, n: &str, l: Local) { self.scopes.last_mut().expect("a scope").insert(n.into(), l); }
    fn bind_val(&mut self, name: &Ident, ty: Ty) {
        self.bind(&name.name, Local { ty, mutable: false, map: None, span: name.span });
    }
    fn resolve_name(&self, name: &str, span: Span) -> Res<Ty> {
        self.resolve(&TyExpr::Name(Ident { name: name.into(), span }), true)
    }

    fn set(&mut self, e: &Expr, t: Ty) -> Ty {
        let i = e.id as usize;
        if self.types.len() <= i { self.types.resize(i + 1, Ty::Void); }
        if matches!(t, Ty::F32 | Ty::I32 | Ty::U32) {
            match &e.kind {
                ExprKind::If { then, otherwise, cases: Some(cases), .. } => {
                    for arm in cases.arms(&then.value).map(|(_, arm)| arm).chain([otherwise.value.as_ref()]) {
                        if self.types.get(arm.id as usize) == Some(&Ty::AbstractInt) { self.set(arm, t.clone()); }
                    }
                }
                // Context can reach the match through an otherwise abstract arithmetic expression.
                ExprKind::Unary(..) | ExprKind::Binary(..) => self.coerce_match_int(e, &t),
                ExprKind::Unproved { .. } | ExprKind::FiniteDiff { .. } | ExprKind::Num { .. } | ExprKind::Bool(_)
                | ExprKind::String(_) | ExprKind::Name(_) | ExprKind::Member(..) | ExprKind::Index(..)
                | ExprKind::Call { .. } | ExprKind::Ctor { .. } | ExprKind::If { cases: None, .. } => {}
            }
        }
        self.types[i] = t.clone();
        t
    }

    // A match materializes a local in WGSL, so its abstract integer
    // result must take the expected type before that local is emitted.
    fn coerce_match_int(&mut self, e: &Expr, want: &Ty) {
        if !matches!(want, Ty::F32 | Ty::I32 | Ty::U32) || self.types.get(e.id as usize) != Some(&Ty::AbstractInt) { return; }
        if matches!(&e.kind, ExprKind::If { cases: Some(_), .. }) {
            self.set(e, want.clone());
        } else if let ExprKind::Unary(UnOp::Neg, value) = &e.kind && *want != Ty::U32 {
            self.coerce_match_int(value, want);
        } else if let ExprKind::Binary(BinOp::Add | BinOp::Sub | BinOp::Mul | BinOp::Div | BinOp::Rem, a, b) = &e.kind {
            self.coerce_match_int(a, want);
            self.coerce_match_int(b, want);
        }
    }

    /// Resolves written type syntax. `sig`: a `'s` is a signature variable; otherwise it names a map in scope.
    pub fn resolve(&self, t: &TyExpr, sig: bool) -> Res<Ty> { self.resolve_type(t, sig, &mut vec![]) }

    fn resolve_named(&self, name: &Ident, sig: bool, stack: &mut Vec<String>) -> Res<Ty> {
        if stack.contains(&name.name) {
            return Err(e011(name.span, "cyclic type declaration", "use a finite, nonrecursive payload type"));
        }
        stack.push(name.name.clone());
        let result = if let Some((_, alias)) = self.p.aliases.get(name.name.as_str()) {
            self.resolve_type(alias, sig, stack)
        } else {
            for field in self.p.structs[name.name.as_str()].1 { self.resolve_type(&field.ty, sig, stack)?; }
            Ok(Ty::Struct(name.name.clone()))
        };
        stack.pop();
        result
    }

    fn resolve_type(&self, t: &TyExpr, sig: bool, stack: &mut Vec<String>) -> Res<Ty> {
        let space = |s: &SpaceRef| -> Res<Space> {
            if s.var {
                if sig { return Ok(Space::Var(s.name.clone())); }
                return match self.lookup(&s.name).and_then(|l| l.map.as_ref().map(|_| l.ty.clone())) {
                    Some(Ty::Geo(_, sp)) => Ok(sp),
                    _ if self.sig_vars.contains(&s.name) => Ok(Space::Var(s.name.clone())),
                    _ => Err(e011(s.span, format!("no map `{}` in scope for the space `'{}`", s.name, s.name),
                        format!("introduce it with `map {} = ...;` before this line", s.name))),
                };
            }
            if matches!(s.name.as_str(), "World" | "Local") || self.p.spaces.contains(s.name.as_str()) {
                Ok(Space::Named(s.name.clone()))
            } else {
                Err(e011(s.span, format!("unknown space `{}`", s.name), format!("declare it: `space {};`", s.name)))
            }
        };
        match t {
            TyExpr::Name(i) => {
                let n = i.name.as_str();
                if let Some(handle) = n.strip_prefix(GPU_HANDLE_PREFIX) { return gpu_handle_type(handle, i.span); }
                if let Some((_, ty)) = CORE_TYPES.iter().find(|(name, _)| *name == n) { return Ok(ty.clone()); }
                match n {
                    n if self.p.aliases.contains_key(n) || self.p.structs.contains_key(n) => self.resolve_named(i, sig, stack),
                    RADIANCE => Ok(Ty::VecN(3)),
                    n if self.p.kinds.contains_key(n) => Ok(Ty::Id(n.into())),
                    n => Err(e011(i.span, format!("unknown type `{n}`"), "use f, u, i, bool, a declared type, p3@Space or xf@A>B")),
                }
            }
            TyExpr::Array(element, count, span) => {
                if *count == 0 { return Err(e003(*span, "array length must be positive", "use a positive count")); }
                Ok(Ty::Array(Box::new(self.resolve_type(element, sig, stack)?), *count))
            }
            TyExpr::Geo(g, s) => Ok(Ty::Geo(*g, space(s)?)),
            TyExpr::Xform(a, b) => Ok(Ty::Xform(space(a)?, space(b)?)),
            TyExpr::Field(s) => space(s).map(|_| Ty::F32),
            TyExpr::Frame(s) => Ok(Ty::Frame(space(s)?)),
            TyExpr::Table(n) if self.p.kinds.contains_key(n.name.as_str()) || self.p.structs.contains_key(n.name.as_str()) => Ok(Ty::Table(n.name.clone())),
            TyExpr::Table(n) => Err(e011(n.span, "unknown table row type", "declare the kind or struct")),
        }
    }

    /// A scan is stage 0: its init and step run once at load.
    pub(crate) fn scan(&mut self, sc: &ScanDecl) -> Res<()> {
        self.comptime = true;
        self.scopes = vec![HashMap::new()];
        let vt = self.resolve(&sc.var_ty, true)?;
        if vt != Ty::F32 {
            return Err(e003(sc.var_ty.span(), "a scan runs over an f32 parameter", "write `t: f32 in lo..hi`"));
        }
        for e in [&sc.lo, &sc.hi] {
            let t = self.expr(e)?;
            self.assignable(&t, &Ty::F32, e.span)?;
        }
        let st = self.expr(&sc.steps)?;
        if !matches!(sc.steps.kind, ExprKind::Num { .. }) || !matches!(st, Ty::U32 | Ty::AbstractInt) {
            return Err(e003(sc.steps.span, "a scan's step count is a literal", "write `steps: 256u`"));
        }
        self.bind_val(&sc.var, vt.clone());
        let elem = self.expr(&sc.init)?;
        if !matches!(elem, Ty::Frame(_)) {
            return Err(e405(sc.init.span, "Phase 1 scans produce `Frame[S]` tables", "write `-> Table[Frame[S]]`"));
        }
        self.scopes.push(HashMap::new());
        self.bind_val(&sc.prev, elem.clone());
        self.bind_val(&sc.at, vt);
        let t = self.expr(&sc.step)?;
        self.assignable(&t, &elem, sc.step.span)
    }

    fn check_assign(&mut self, e: &Expr, actual: &Ty, want: &Ty) -> Res<()> {
        self.assignable(actual, want, e.span)?;
        if *actual == Ty::AbstractInt { self.set(e, want.clone()); }
        Ok(())
    }

    fn check_contextual(&mut self, e: &Expr, actual: &Ty, want: &Ty) -> Res<()> {
        if self.contextual(e, actual, want) { return Ok(()); }
        self.check_assign(e, actual, want)
    }

    fn fits_contextual(&self, e: &Expr, from: &Ty, to: &Ty) -> bool {
        if self.assignable(from, to, e.span).is_ok() { return true; }
        if matches!(from, Ty::VecN(3)) && matches!(to, Ty::Geo(_, s) if !matches!(s, Space::Var(_)))
            && (matches!(&e.kind, ExprKind::Ctor { ty: TyExpr::Name(n), .. } if n.name == "vec3f") || is_bracket_ctor(e))
        {
            return true;
        }
        if let Ty::Array(elem_ty, count) = to
            && let ExprKind::Ctor { ty: TyExpr::Array(el, _, _), args } = &e.kind
            && matches!(el.as_ref(), TyExpr::Name(n) if n.name == BRACKET_ARRAY)
            && args.len() == *count as usize
        {
            return args.iter().all(|a| {
                let a_ty = self.types.get(a.value.id as usize).unwrap_or(&Ty::Void);
                self.fits_contextual(&a.value, a_ty, elem_ty)
            });
        }
        false
    }

    fn contextual(&mut self, e: &Expr, from: &Ty, to: &Ty) -> bool {
        if matches!(from, Ty::VecN(3)) && matches!(to, Ty::Geo(_, s) if !matches!(s, Space::Var(_)))
            && (matches!(&e.kind, ExprKind::Ctor { ty: TyExpr::Name(n), .. } if n.name == "vec3f") || is_bracket_ctor(e))
        {
            self.set(e, to.clone());
            return true;
        }
        if let Ty::Array(elem_ty, count) = to
            && let ExprKind::Ctor { ty: TyExpr::Array(el, _, _), args } = &e.kind
            && matches!(el.as_ref(), TyExpr::Name(n) if n.name == BRACKET_ARRAY)
            && args.len() == *count as usize
            && self.fits_contextual(e, from, to)
        {
            for a in args {
                let a_ty = self.types.get(a.value.id as usize).cloned().unwrap_or(Ty::Void);
                if matches!(elem_ty.as_ref(), Ty::F32 | Ty::I32 | Ty::U32) {
                    self.coerce_match_int(&a.value, elem_ty);
                }
                if a_ty == Ty::AbstractInt && matches!(elem_ty.as_ref(), Ty::F32 | Ty::I32 | Ty::U32) {
                    self.set(&a.value, (**elem_ty).clone());
                } else {
                    let _ = self.contextual(&a.value, &a_ty, elem_ty);
                }
            }
            self.set(e, to.clone());
            return true;
        }
        false
    }

    fn assignable(&self, from: &Ty, to: &Ty, span: Span) -> Res<()> {
        let ok = from == to
            || matches!((from, to), (Ty::AbstractInt, Ty::F32 | Ty::U32 | Ty::I32))
            || matches!((from, to), (Ty::Xform(Space::Open, b), Ty::Xform(_, c)) if b == c)
            || matches!((from, to), (Ty::Geo(g, a), Ty::Geo(Geo::Vec, b)) if vec_like(*g) && a == b)
            || matches!((from, to), (Ty::Geo(Geo::Pt | Geo::Vec | Geo::Dir | Geo::Norm, _), Ty::VecN(3)));
        if ok { return Ok(()); }
        Err(match (from, to) {
            (Ty::Geo(Geo::Attach, _), Ty::Geo(Geo::Target, _)) | (Ty::Geo(Geo::Target, _), Ty::Geo(Geo::Attach, _)) =>
                diag(Code::E105, span, format!("expected {to}, found {from}"), "supply an independent goal or an attached anchor of the declared type"),
            (Ty::Geo(_, a), Ty::Geo(_, b)) if a != b => e104(span, format!("space mismatch: expected `{to}`, found `{from}`"),
                format!("move the value into `{b}` with a transform or a map's `to_parent`/`from_parent`")),
            (Ty::VecN(3), Ty::Geo(g, s)) => e104(span, format!("a space-less vec3 where `{to}` is expected"), match g {
                Geo::Pt => format!("write the point as `[x, y, z]@{s}`"),
                Geo::Vec | Geo::Dir | Geo::Norm | Geo::Attach | Geo::Target =>
                    format!("derive it from points in `{s}` (`p - at`), or add the space-less offset to one (`p - at - [x, y, z]`)"),
            }),
            (Ty::Geo(Geo::Vec, a), Ty::Geo(Geo::Pt, b)) if a == b => e003(span, format!("expected `{to}`, found `{from}`"),
                format!("this is an offset (a difference like `p - root`), and a point is a place: pass the point itself \
                         (`p`) and place the shape's points from it (`root + [x, y, z]`), or make the offset a point with \
                         `[0, 0, 0]@{b} + offset`")),
            (Ty::Geo(Geo::Pt, a), Ty::Geo(Geo::Vec, b)) if a == b => e003(span, format!("expected `{to}`, found `{from}`"),
                "this is a point (a place), and an offset is a difference of points: subtract an origin (`p - at`)"),
            (Ty::VecN(2), Ty::VecN(3)) => e003(span, format!("expected `{to}`, found `{from}`"),
                "a 2-vector where a 3-vector is expected: widen it (`[v.x, 0.0, v.y]`), or use the planar function \
                 (`noise2`, `fractal2`) for 2-D input"),
            (Ty::Geo(..), Ty::VecN(3)) => e003(span, format!("expected `{to}`, found `{from}`"), "drop the space explicitly with `coords(value)`"),
            (Ty::F32 | Ty::U32 | Ty::I32, Ty::F32) => e003(span, format!("expected `{to}`, found `{from}`"), "convert with `f32(value)`"),
            (Ty::F32 | Ty::U32 | Ty::I32, Ty::U32) => e003(span, format!("expected `{to}`, found `{from}`"), "convert with `u32(value)`"),
            (Ty::F32 | Ty::U32 | Ty::I32, Ty::I32) => e003(span, format!("expected `{to}`, found `{from}`"), "convert with `i32(value)`"),
            _ => e003(span, format!("expected `{to}`, found `{from}`"), format!("convert the value to `{to}`")),
        })
    }

    pub fn func(&mut self, f: &FnDecl, kind: Option<&str>) -> Res<()> {
        self.comptime = f.comptime;
        self.stage = f.shader_stage()?;
        if self.stage.is_some() && (f.comptime || kind.is_some() || self.kernel.is_some() || self.ownership.is_some()) {
            return Err(e003(f.name.span, "shader stage attributes require a top-level shader function",
                "declare an ordinary top-level fn with one stage attribute"));
        }
        let compute = matches!(self.stage, Some(ShaderStage::Compute(_)));
        if compute && let Some(ret) = &f.ret {
            return Err(e003(ret.span(), "a compute entry must return void", "omit the return type"));
        }
        if let Some(h) = &mut self.hints {
            h.current = (f.ret.is_none() && !compute).then(|| f.name.name.clone());
        }
        self.scopes = vec![HashMap::new()];
        self.sig_vars.clear();
        for t in f.params.iter().filter_map(|p| p.ty.as_ref()).chain(f.ret.as_ref()) {
            if let TyExpr::Geo(_, s) | TyExpr::Field(s) | TyExpr::Frame(s) = t && s.var {
                self.sig_vars.push(s.name.clone());
            }
        }
        // Defaults have the lexical scope of the declaration, before any parameter is bound.
        for prm in &f.params {
            if let Some(default) = &prm.default {
                let actual = self.expr(default)?;
                if let Some(annotation) = &prm.ty {
                    let want = self.resolve(annotation, true)?;
                    self.check_contextual(default, &actual, &want)?;
                } else if let Some(hints) = &mut self.hints {
                    hints.defaults.insert(prm.name.span, actual);
                }
            }
        }
        for prm in &f.params {
            let ty = match (&prm.ty, kind) {
                (Some(t), _) => self.resolve(t, true)?,
                (None, Some(k)) if prm.name.name == "self" => Ty::Row(k.into()),
                (None, _) => return Err(e003(prm.name.span, "parameter type could not be inferred",
                    "annotate the parameter or call this helper with typed arguments")),
            };
            let ty = if let Ty::Id(k) = ty { Ty::Row(k) } else { ty };
            self.bind_val(&prm.name, ty);
        }
        self.ret = match &f.ret { Some(t) => self.resolve(t, true)?, None => Ty::Void };
        for a in &f.attrs { self.attr(a, f, kind.is_some())?; }
        self.block(&f.body)?;
        if self.ret != Ty::Void && f.raw.is_none() && !always_returns(&f.body) {
            let what = if kind.is_some() { format!("`{}(...)`", f.name.name) } else { format!("fn `{}`", f.name.name) };
            return Err(e003(f.name.span, format!("{what} can end without returning its value"),
                "end the body with the value itself, e.g. `d` after the last `d = ...`"));
        }
        Ok(())
    }

    pub(crate) fn kernel(&mut self, k: &'a KernelDecl) -> Res<BTreeMap<String, Determinism>> {
        for p in &k.f.params {
            if let Some(t) = &p.ty {
                self.resolve(t, true)?;
            }
        }
        self.kernel = Some(k);
        self.atomic_writes.clear();
        let result = self.func(&k.f, None);
        self.kernel = None;
        result.map(|()| std::mem::take(&mut self.atomic_writes))
    }

    fn require(&self, capability: KernelCapability, span: Span) -> Res<()> {
        if self.kernel.is_some_and(|k| k.allow.contains(&capability)) { return Ok(()); }
        Err(e504(span, format!("operation requires kernel permission {capability:?}"), "declare the capability in the kernel's allow list"))
    }

    pub(crate) fn motion(&mut self, f: &FnDecl, writes: Option<&[Ident]>) -> Res<()> {
        let mut checked = f.clone();
        let Some(first) = checked.params.first() else {
            return Err(e003(f.name.span, "a law or check needs its target row", "give the first parameter its kind type"));
        };
        let Some(TyExpr::Name(k)) = &first.ty else {
            return Err(e003(first.name.span, "missing target kind", "annotate the first parameter with its kind"));
        };
        let kind = self.p.kinds.get(k.name.as_str()).ok_or_else(|| e011(k.span, "unknown target kind", "declare this kind first"))?;
        for field in writes.into_iter().flatten() {
            if !kind.row.iter().any(|f| f.name.name == field.name) {
                return Err(diag(Code::E501, field.span, "writes names an unknown column", "use a field of the target kind"));
            }
            // The GPU modules fold a kind parameter to the value its rows were emitted with.
            if kind.params.iter().any(|prm| prm.name.name == field.name) {
                return Err(diag(Code::E501, field.span, format!("`{}` is a kind parameter, fixed when the row is emitted", field.name),
                    "move it into the kind's column list to change it at run time"));
            }
        }
        self.ownership = writes.map(|w| (first.name.name.clone(), w.iter().map(|i| i.name.clone()).collect()));
        for p in checked.params.iter_mut().skip(1) {
            if p.name.name == "dt" && p.ty.is_none() { p.ty = Some(TyExpr::Name(Ident { name: "f32".into(), span: p.name.span })); }
            if matches!(&p.ty, Some(TyExpr::Name(n)) if self.p.kinds.contains_key(n.name.as_str())) {
                return Err(diag(Code::E108, p.name.span, "read-only rows require a table parameter", "write [Kind] instead of Kind"));
            }
        }
        if writes.is_none() { checked.ret = Some(TyExpr::Name(Ident { name: "Verdict".into(), span: f.name.span })); }
        let result = self.func(&checked, None);
        self.ownership = None;
        result
    }

    /// `@lipschitz(param)` or `@lipschitz(max(a, b))`, naming the fn's own parameters; `@lobe` on a library fn
    /// ending in `n, v, l: vec3<f32>` and returning `vec4<f32>`; `@grid(nu, nv)` on a surface query.
    fn attr(&self, a: &Attr, f: &FnDecl, in_kind: bool) -> Res<()> {
        if a.shader_stage()?.is_some() { return Ok(()); }
        let is_param = |e: &Expr| matches!(&e.kind, ExprKind::Name(n) if f.params.iter().any(|p| &p.name.name == n));
        if a.name.name == "lobe" {
            let tail: Vec<Ty> = f.params.iter().rev().take(3).filter_map(|p| p.ty.as_ref().map(|t| self.resolve(t, true))).collect::<Res<_>>()?;
            let ret = f.ret.as_ref().map(|t| self.resolve(t, true)).transpose()?;
            if in_kind || !a.args.is_empty() || tail != [Ty::VecN(3), Ty::VecN(3), Ty::VecN(3)] || ret != Some(Ty::VecN(4)) {
                return Err(e003(a.name.span, "a lobe is a fn `(params..., n, v, l: vec3<f32>) -> vec4<f32>`",
                    "end the parameters with `n: vec3<f32>, v: vec3<f32>, l: vec3<f32>` and return (radiance factor, transmittance below)"));
            }
            return Ok(());
        }
        if a.name.name == "grid" {
            let lit = |e: &Expr| matches!(e.kind, ExprKind::Num { value, .. } if (1.0..=4096.0).contains(&value));
            if in_kind && a.args.len() == 2 && a.args.iter().all(lit) { return Ok(()); }
            return Err(e003(a.name.span, "`@grid(nu, nv)` takes two literal cell counts on a `query surface`", "write `@grid(192u, 32u)`"));
        }
        let ok = a.name.name == "lipschitz" && match a.args.as_slice() {
            [e] if is_param(e) => true,
            [Expr { kind: ExprKind::Call { callee, args }, .. }] => callee.name == "max" && args.len() == 2 && args.iter().all(|x| is_param(&x.value)),
            _ => false,
        };
        if ok { Ok(()) } else {
            Err(e405(a.name.span,
                "attributes are `@compute`, `@vertex`, `@fragment`, `@lipschitz(p)`, `@lipschitz(max(a, b))`, `@lobe` and `@grid(nu, nv)`",
                "remove the attribute, or name the parameter(s) the result is 1-Lipschitz in"))
        }
    }

    fn range(&mut self, r: &RowRange) -> Res<()> {
        for e in std::iter::once(&r.lo).chain(r.hi.as_ref()) {
            let t = self.expr(e)?;
            if !num(&t) { return Err(e003(e.span, "range endpoint must be a number", "use a scalar build-time expression")); }
        }
        Ok(())
    }

    /// A kind's parameters, before any `emit` is checked: a parameter is also a column, so an
    /// invalid one must be refused as a parameter rather than as a missing column.
    fn kind_params(&mut self, k: &KindDecl) -> Res<()> {
        let mut variants: u64 = 1;
        for prm in &k.params {
            let t = self.resolve(&prm.ty, true)?;
            let n = match (&t, &prm.range) {
                (Ty::Bool, None) => 2,
                (Ty::U32, Some((lo, hi))) => match (&lo.kind, &hi.kind) {
                    (ExprKind::Num { value: a, .. }, ExprKind::Num { value: b, .. }) => (*b - *a).max(0.0) as u64,
                    _ => return Err(diag(Code::E402, prm.span, "a kind parameter's range must be literal", "write `kind K[n: u in 0..4] @S (...)`")),
                },
                (Ty::U32 | Ty::I32, None) => return Err(diag(Code::E402, prm.span, format!("`{}` has an unbounded domain", prm.name.name),
                    format!("bound it in the kind parameter list: `{}: u in 0..{VARIANT_BUDGET}`", prm.name.name))),
                _ => return Err(diag(Code::E401, prm.span, format!("continuous value cannot parameterize kind identity: `{}` is `{t}`", prm.name.name),
                    format!("move `{}: {t}` into the kind’s column list so all instances share one compiled kind", prm.name.name))),
            };
            variants = variants.saturating_mul(n);
            if variants > VARIANT_BUDGET {
                return Err(diag(Code::E402, prm.span, format!("kind variant budget exceeded ({variants} > max {VARIANT_BUDGET})"),
                    format!("move `{}` into the row; each variant is a separate shader module", prm.name.name)));
            }
        }
        Ok(())
    }

    fn kind(&mut self, k: &KindDecl) -> Res<()> {
        self.scopes = vec![HashMap::new()];
        self.comptime = true;
        for f in &k.row {
            let t = self.resolve(&f.ty, true)?;
            if let Some(r) = &f.range {
                if !num(&t) { return Err(e003(f.name.span, "range on a non-scalar row field", "refine a numeric column")); }
                self.range(r)?;
            }
            if let Some(e) = &f.default {
                let from = self.expr(e)?;
                self.check_assign(e, &from, &t)?;
            }
            if t.words().is_none() {
                return Err(e003(f.ty.span(), format!("`{t}` cannot be stored in a row"), "use a scalar, vector, point or Xform"));
            }
        }
        let surface = k.query(QueryKind::Surface).is_some();
        let mut world: Option<(Space, Span)> = None;
        for (q, f) in &k.queries {
            self.query = true;
            let checked = self.func(f, Some(&k.name.name));
            self.query = false;
            checked?;
            let sig: Vec<Ty> = f.params.iter().skip(1).filter_map(|p| p.ty.as_ref().map(|t| self.resolve(t, true))).collect::<Res<_>>()?;
            let ret = f.ret.as_ref().map(|t| (matches!(t, TyExpr::Field(_)), self.resolve(t, true)));
            let (want, ok, space) = match q {
                QueryKind::Bound => ("bound(high: bool)", sig == [Ty::Bool] && matches!(&ret, Some((false, Ok(Ty::Geo(Geo::Pt, _))))), ret.as_ref().and_then(|(_, r)| r.as_ref().ok())),
                QueryKind::Visible => (
                    "query visible(self, ro: Pt[S], rd: Dir[S]) -> f32",
                    matches!(sig.as_slice(), [Ty::Geo(Geo::Pt, a), Ty::Geo(Geo::Dir, b)] if a == b) && matches!(ret, Some((false, Ok(Ty::F32)))),
                    sig.first(),
                ),
                QueryKind::Trace => (
                    "query trace(self, p: Pt[S]) -> Field[S]",
                    matches!(sig.as_slice(), [Ty::Geo(Geo::Pt, _)]) && matches!(ret, Some((true, Ok(_)))),
                    sig.first(),
                ),
                QueryKind::Material => (
                    if surface { "query material(self, p: Pt[S], n: Norm[S], uv: vec2<f32>) -> Bsdf" } else { "query material(self, p: Pt[S], n: Norm[S]) -> Bsdf" },
                    match sig.as_slice() {
                        [Ty::Geo(Geo::Pt, a), Ty::Geo(Geo::Norm, b)] => a == b && !surface,
                        [Ty::Geo(Geo::Pt, a), Ty::Geo(Geo::Norm, b), Ty::VecN(2)] => a == b && surface,
                        _ => false,
                    } && matches!(ret, Some((false, Ok(Ty::Bsdf)))),
                    sig.first(),
                ),
                QueryKind::Surface => {
                    let has_pt = matches!(&ret, Some((false, Ok(Ty::Geo(Geo::Pt, _)))));
                    let ok = matches!(sig.as_slice(), [Ty::F32, Ty::F32]) && has_pt && f.attrs.iter().any(|a| a.name.name == "grid");
                    ("@grid(nu, nv) query surface(self, u: f32, v: f32) -> Pt[S]", ok, ok.then(|| ret.as_ref().and_then(|(_, r)| r.as_ref().ok())).flatten())
                }
            };
            if !ok || f.params.first().is_none_or(|p| p.name.name != "self") {
                return Err(e003(f.name.span, format!("`{}` has the wrong signature", f.name.name), format!("write `{want}`")));
            }
            let Some(Ty::Geo(_, s)) = space else { unreachable!("checked above") };
            match &world {
                Some((w, at)) if w != s => return Err(e104(f.name.span,
                    format!("queries of `{}` are asked in different spaces: `{w}` and `{s}`", k.name.name),
                    format!("ask every query in `{w}`; transform inside the query")).note(*at, format!("`{w}` here"))),
                Some(_) => {}
                None => world = Some((s.clone(), f.name.span)),
            }
        }
        for f in &k.fns { self.func(f, Some(&k.name.name))?; }
        let has = |q| k.query(q).is_some();
        if surface && (has(QueryKind::Trace) || has(QueryKind::Visible)) {
            return Err(e405(k.name.span, "a surface kind is drawn from its grid; `trace`/`visible` beside it are not lowered", "split it into two kinds"));
        }
        if k.queries.is_empty() { return Ok(()); }
        if !(has(QueryKind::Trace) || surface) || !has(QueryKind::Material) {
            return Err(e003(k.name.span,
                format!("kind `{}` needs `query trace` (or `query surface`) and `query material` to be drawn and shaded", k.name.name),
                "add them; `visible` is optional (a closed-form hit replaces sphere tracing)"));
        }
        // A kind asked in its own space is placed by one row field `Xform[S -> World]`; the compiler applies it.
        let (s, at) = world.expect("a query");
        if s != Space::Named("World".into()) {
            let want = Ty::Xform(s.clone(), Space::Named("World".into()));
            let mut poses = 0;
            for f in &k.row { if self.resolve(&f.ty, true)? == want { poses += 1; } }
            if poses != 1 {
                return Err(e104(at, format!("`{}` is asked in `{s}`, so one row field must place it: found {poses} of type `{want}`", k.name.name),
                    format!("add exactly one row field `pose: Xform[{s} -> World]`")));
            }
        }
        Ok(())
    }

    fn block(&mut self, b: &Block) -> Res<()> {
        self.scopes.push(HashMap::new());
        for s in &b.stmts { self.stmt(s)?; }
        self.scopes.pop();
        Ok(())
    }

    fn stmt(&mut self, s: &Stmt) -> Res<()> {
        match s {
            Stmt::Let { mutable, name, ty, value } => {
                let mut t = self.expr(value)?;
                if let Some(ty) = ty {
                    let want = self.resolve(ty, false)?;
                    self.check_contextual(value, &t, &want)?;
                    t = want;
                }
                if t == Ty::AbstractInt { t = Ty::I32; }
                if matches!(&t, Ty::Array(elem, _) if **elem == Ty::AbstractInt) {
                    let Ty::Array(_, n) = t else { unreachable!() };
                    t = Ty::Array(Box::new(Ty::I32), n);
                    self.set(value, t.clone());
                    if let ExprKind::Ctor { args, .. } = &value.kind {
                        for a in args {
                            self.coerce_match_int(&a.value, &Ty::I32);
                            if self.types.get(a.value.id as usize) == Some(&Ty::AbstractInt) { self.set(&a.value, Ty::I32); }
                        }
                    }
                }
                self.bind(&name.name, Local { ty: t, mutable: *mutable, map: None, span: name.span });
            }
            Stmt::Assign { target, value, .. } => {
                let indexed = match &target.kind {
                    ExprKind::Member(base, field) => {
                        let owned = self.ownership.as_ref().is_some_and(|(row, fields)| {
                            matches!(&base.kind, ExprKind::Name(n) if n == row) && fields.contains(&field.name)
                        });
                        if !owned {
                            return Err(diag(Code::E501, field.span, "field assignment outside its declared writes set",
                                "declare the target field in the owning law’s writes clause"));
                        }
                        true
                    }
                    ExprKind::Index(base, _) => matches!(&base.kind, ExprKind::Name(n)
                        if self.lookup(n).is_some_and(|local| local.mutable && matches!(local.ty, Ty::Array(..)))),
                    ExprKind::Name(_) | ExprKind::Unproved { .. } | ExprKind::FiniteDiff { .. } | ExprKind::If { .. }
                    | ExprKind::Num { .. } | ExprKind::Bool(_) | ExprKind::String(_) | ExprKind::Call { .. }
                    | ExprKind::Ctor { .. } | ExprKind::Binary(..) | ExprKind::Unary(..) => false,
                };
                if indexed {
                    let (want, actual) = (self.expr(target)?, self.expr(value)?);
                    return self.check_contextual(value, &actual, &want);
                }
                let ExprKind::Name(n) = &target.kind else {
                    return Err(e003(target.span, "assignment needs a mutable local", "assign the whole variable or a mutable array element"));
                };
                let Some(l) = self.lookup(n).cloned() else {
                    return Err(e011(target.span, format!("unknown name `{n}`"), "declare it with `var`"));
                };
                if !l.mutable {
                    return Err(e003(target.span, format!("`{n}` is a `let`"), format!("declare it with `var {n}`")).note(l.span, "declared here"));
                }
                self.set(target, l.ty.clone());
                let t = self.expr(value)?;
                self.check_contextual(value, &t, &l.ty)?;
                self.coerce_match_int(value, &l.ty);
            }
            Stmt::Map { name, head, stages } => self.map(name, head, stages)?,
            Stmt::Return(v, span) => {
                let t = match v { Some(e) => self.expr(e)?, None => Ty::Void };
                if let Some(h) = &mut self.hints && let Some(n) = &h.current && t != Ty::Void {
                    h.returns.insert(n.clone(), t);
                    return Ok(());
                }
                let want = self.ret.clone();
                if let Some(e) = v { self.check_contextual(e, &t, &want)?; } else { self.assignable(&t, &want, *span)?; }
            }
            Stmt::If { cond, then, otherwise } => {
                let t = self.expr(cond)?;
                self.assignable(&t, &Ty::Bool, cond.span)?;
                self.block(then)?;
                if let Some(o) = otherwise { self.block(o)?; }
            }
            Stmt::Each { var, values, body, span } => {
                if !self.comptime { return Err(e404(*span, "build loop outside build code", "move the loop into a build block")); }
                let (first, rest) = values.split_first().ok_or_else(|| e003(*span, "empty untyped iteration list", "supply at least one value"))?;
                let mut ty = self.expr(first)?;
                if ty == Ty::AbstractInt { ty = self.set(first, Ty::F32); }
                for e in rest {
                    let actual = self.expr(e)?;
                    self.check_assign(e, &actual, &ty)?;
                }
                self.scopes.push(HashMap::new());
                self.bind_val(var, ty);
                self.block(body)?;
                self.scopes.pop();
            }
            Stmt::For { comptime, var, lo, hi, body, span } => {
                if *comptime && !self.comptime {
                    return Err(e404(*span, "`comptime for` is stage 0 and runs only inside a `comptime fn`",
                        "move the loop into a `comptime fn` that `emit`s rows, or drop `comptime` to keep a GPU loop"));
                }
                if self.kernel.is_some() && [lo, hi].iter().any(|e| {
                    let mut refs = crate::references::References::default();
                    refs.expr(e, &[]);
                    refs.names.iter().any(|(n, _)| self.lookup(n).is_some() || !self.p.consts.contains_key(n))
                        || runtime_read(self.p, refs).is_some()
                }) {
                    self.require(KernelCapability::DynamicLoops, *span)?;
                }
                let (a, b) = (self.expr(lo)?, self.expr(hi)?);
                let t = match (&a, &b) {
                    (Ty::AbstractInt, Ty::AbstractInt) => Ty::U32,
                    (Ty::AbstractInt, t) | (t, Ty::AbstractInt) => t.clone(),
                    _ => a.clone(),
                };
                self.check_assign(lo, &a, &t)?;
                self.check_assign(hi, &b, &t)?;
                if !matches!(t, Ty::U32 | Ty::I32) {
                    return Err(e003(lo.span, "a range loop counts integers", "write `for i in 0u..n`"));
                }
                self.scopes.push(HashMap::new());
                self.bind_val(var, t);
                self.block(body)?;
                self.scopes.pop();
            }
            Stmt::ImportTable { kind, index, span, .. } => {
                if !self.comptime { return Err(e404(*span, "import_table appends a row at stage 0", "import inside a build block")); }
                if !self.p.kinds.contains_key(kind.name.as_str()) {
                    return Err(e011(kind.span, format!("unknown kind {}", kind.name), "declare the kind"));
                }
                let ty = self.expr(index)?;
                self.check_assign(index, &ty, &Ty::U32)?;
            }
            Stmt::Emit { kind, fields, span, bind } => {
                if !self.comptime {
                    return Err(e404(*span, "`emit` appends a row at stage 0 and runs only inside a `comptime fn`",
                        "call a `comptime fn` from the schedule's rows pass and emit there"));
                }
                let Some(k) = self.p.kinds.get(kind.name.as_str()) else {
                    return Err(e011(kind.span, format!("unknown kind `{}`", kind.name), "declare the kind"));
                };
                let mut supplied = HashSet::new();
                for (f, e) in fields {
                    if f.is_spread() {
                        let ty = self.expr(e)?;
                        for field in struct_fields(self.p, &ty, e.span)? {
                            if let Some(rf) = k.row.iter().find(|r| r.name.name == field.name.name) && supplied.insert(rf.name.name.as_str()) {
                                let (actual, want) = (self.resolve(&field.ty, true)?, self.resolve(&rf.ty, true)?);
                                self.assignable(&actual, &want, e.span)?;
                            }
                        }
                        continue;
                    }
                    if !supplied.insert(f.name.as_str()) {
                        return Err(e602(f.span, "row field supplied twice", "keep one value for this field"));
                    }
                    let Some(rf) = k.row.iter().find(|r| r.name.name == f.name) else {
                        return Err(e602(f.span, format!("`{}` has no row field `{}`", kind.name, f.name),
                            format!("fields are: {}", k.row.iter().map(|r| r.name.name.as_str()).collect::<Vec<_>>().join(", "))));
                    };
                    let (want, t) = (self.resolve(&rf.ty, true)?, self.expr(e)?);
                    self.check_contextual(e, &t, &want)?;
                }
                if let Some(n) = bind { self.bind_val(n, Ty::Id(kind.name.clone())); }
                if let Some(missing) = k.row.iter().find(|r| r.default.is_none() && !supplied.contains(r.name.name.as_str())) {
                    return Err(e602(*span, format!("row of `{}` misses `{}`", kind.name, missing.name.name),
                        format!("give every field a value; add `{}: ...`", missing.name.name)));
                }
            }
            Stmt::Expr(e) => { self.expr(e)?; }
        }
        Ok(())
    }

    fn map(&mut self, name: &Ident, head: &Expr, stages: &[(Ident, Vec<Expr>)]) -> Res<()> {
        // `mirror_x(p) |> ...`: the head call is the first stage with the point as its first argument.
        let mut all: Vec<(&Ident, &[Expr])> = vec![];
        let point = match &head.kind {
            ExprKind::Call { callee, args } if MAP_OPS.contains(&callee.name.as_str()) => {
                let Some(first) = args.first() else {
                    return Err(e003(head.span, "a map's first stage takes the point", format!("write `{}(p)`", callee.name)));
                };
                if first.is_spread() {
                    return Err(e003(first.value.span, "a map stage cannot take a record spread", "pass the point by position"));
                }
                for a in &args[1..] { self.expr(&a.value)?; }
                all.push((callee, &[]));
                if args.len() > 1 {
                    return Err(e003(head.span, "write the point alone in the first stage", format!("`map {} = p |> {}(...)`", name.name, callee.name)));
                }
                self.expr(&first.value)?
            }
            ExprKind::Unproved { .. } | ExprKind::FiniteDiff { .. } | ExprKind::If { .. } | ExprKind::Num { .. }
            | ExprKind::Bool(_) | ExprKind::String(_) | ExprKind::Name(_) | ExprKind::Member(..) | ExprKind::Index(..)
            | ExprKind::Call { .. } | ExprKind::Ctor { .. } | ExprKind::Binary(..) | ExprKind::Unary(..) => self.expr(head)?,
        };
        let Ty::Geo(Geo::Pt, parent) = point else {
            return Err(e104(head.span, format!("a map takes a point, found `{point}`"), "map a `Pt[S]`"));
        };
        all.extend(stages.iter().map(|(op, args)| (op, args.as_slice())));
        let mut mirrors = 0;
        for (op, args) in &all {
            let want: &[Ty] = match op.name.as_str() {
                "mirror_x" => { mirrors += 1; &[] }
                "translate" => &[Ty::Geo(Geo::Vec, parent.clone())],
                "rot_x" | "rot_y" | "rot_z" => &[Ty::F32],
                other => return Err(e011(op.span, format!("`{other}` is not a map stage"), format!("Phase 0 map stages: {}", MAP_OPS.join(", ")))),
            };
            if args.len() != want.len() {
                return Err(e003(op.span, format!("`{}` takes {} argument(s)", op.name, want.len()), "match the stage's arguments"));
            }
            for (a, w) in args.iter().zip(want) {
                let t = self.expr(a)?;
                if !matches!((op.name.as_str(), &t), ("translate", Ty::VecN(3))) { self.assignable(&t, w, a.span)?; }
            }
        }
        if mirrors > 1 {
            return Err(e405(name.span, "Phase 0 maps carry one mirror (a scalar `.cell`)", "split into two maps, one mirror each"));
        }
        self.fresh += 1;
        let ty = Ty::Geo(Geo::Pt, Space::Fresh(name.name.clone(), self.fresh));
        self.bind(&name.name, Local { ty, mutable: false, map: Some((parent, mirrors == 1)), span: name.span });
        Ok(())
    }

    fn expr_arm(&mut self, arm: &ExprBlock) -> Res<Ty> {
        self.scopes.push(HashMap::new());
        for s in &arm.body.stmts { self.stmt(s)?; }
        let t = self.expr(&arm.value);
        self.scopes.pop();
        t
    }

    fn expr(&mut self, e: &Expr) -> Res<Ty> {
        let t = self.expr_inner(e)?;
        Ok(self.set(e, t))
    }

    fn expr_inner(&mut self, e: &Expr) -> Res<Ty> {
        match &e.kind {
            ExprKind::Unproved { step_scale, body } => {
                let scale = self.expr(step_scale)?;
                self.assignable(&scale, &Ty::F32, step_scale.span)?;
                self.set(step_scale, Ty::F32);
                self.expr_arm(body)
            }
            ExprKind::FiniteDiff { function, parameter, args } => {
                if let Some((alias, member)) = function.name.split_once("::") && self.p.wgsl_uses.contains_key(alias) {
                    return Err(diag(Code::E307, function.span, format!("cannot differentiate imported WGSL function `{member}`"),
                        "differentiate a smooth Loft function or supply an explicit analytical derivative"));
                }
                let f = self.p.fns.get(function.name.as_str())
                    .ok_or_else(|| e011(function.span, "unknown differentiated function", "name a declared function"))?;
                let param = if parameter.name.is_empty() { f.params.first() } else { f.params.iter().find(|p| p.name.name == parameter.name) }
                    .ok_or_else(|| e011(parameter.span, "unknown differentiated parameter", "name a parameter of this function"))?;
                if param.ty.as_ref().map(|ty| self.resolve(ty, true)).transpose()? != Some(Ty::F32) {
                    return Err(e003(param.name.span, "finite differences require a scalar floating parameter", "differentiate with respect to an f parameter"));
                }
                match self.call(function, args, e.span)? {
                    Ty::Geo(Geo::Pt | Geo::Dir | Geo::Norm, space) => Ok(Ty::Geo(Geo::Vec, space)),
                    t @ (Ty::F32 | Ty::VecN(_) | Ty::Geo(Geo::Vec, _)) => Ok(t),
                    Ty::Void | Ty::Bool | Ty::AbstractInt | Ty::Xform(..) | Ty::Map(..) | Ty::Row(_) | Ty::Frame(_) | Ty::Table(_)
                    | Ty::Verdict | Ty::Struct(_) | Ty::Array(..) | Ty::Id(_) | Ty::Bsdf | Ty::I32 | Ty::U32
                    | Ty::Geo(Geo::Attach | Geo::Target, _) => Err(e003(function.span, "finite differences require a floating result", "differentiate a scalar or vector function")),
                }
            }
            ExprKind::If { condition, then, otherwise, cases: Some(cases) } =>
                self.match_expr(condition, cases, &then.value, &otherwise.value),
            ExprKind::If { condition, then, otherwise, cases: None } => {
                let actual = self.expr(condition)?;
                self.assignable(&actual, &Ty::Bool, condition.span)?;
                let (a, b) = (self.expr_arm(then)?, self.expr_arm(otherwise)?);
                let ty = meet(&a, &b).ok_or_else(|| e003(e.span, format!("if values have different types {a} and {b}"), "return a single type from both arms"))?;
                if a == Ty::AbstractInt { self.set(&then.value, ty.clone()); }
                if b == Ty::AbstractInt { self.set(&otherwise.value, ty.clone()); }
                Ok(ty)
            }
            ExprKind::Num { suffix, float, .. } => Ok(match suffix {
                NumSuffix::None if !float => Ty::AbstractInt,
                NumSuffix::None | NumSuffix::Unit => Ty::F32,
            }),
            ExprKind::Bool(_) => Ok(Ty::Bool),
            ExprKind::String(_) => Err(e403(e.span, "string outside an asset call", "pass it to a Stage 0 asset call")),
            ExprKind::Name(n) => {
                if let Some(l) = self.lookup(n) { return Ok(l.ty.clone()); }
                if (n == "SceneWorld" || self.p.worlds.contains_key(n.as_str())) && self.p.structs.contains_key("World") {
                    return Ok(Ty::Struct("World".into()));
                }
                if n == "time" {
                    return if self.comptime { Err(e403(e.span, "time read at build stage", "read time in a query or a law")) } else { Ok(Ty::F32) };
                }
                if let Some(c) = self.p.consts.get(n.as_str()) {
                    if self.comptime {
                        let mut refs = crate::references::References::default();
                        refs.expr(&c.value, &[]);
                        if let Some(read) = runtime_read(self.p, refs) { return Err(stage_error(e.span, read)); }
                    }
                    return Ok(match &c.ty {
                        Some(t) => self.resolve(t, true)?,
                        None => self.types.get(c.value.id as usize).cloned().unwrap_or(Ty::F32),
                    });
                }
                Err(e011(e.span, format!("unknown name `{n}`"), "declare it before use"))
            }
            ExprKind::Member(base, m) => self.member(base, m),
            ExprKind::Index(base, i) => {
                let b = match &base.kind {
                    // `K[i]` in a kind query reads another row (of K) through a row reference or an index.
                    ExprKind::Name(n) if self.lookup(n).is_none() && self.p.kinds.contains_key(n.as_str()) => {
                        if !self.query {
                            return Err(diag(Code::E108, base.span, format!("`{n}` rows are read through a table parameter here"),
                                format!("declare `{}: [{n}]` after `dt` and index it", n.to_lowercase())));
                        }
                        self.set(base, Ty::Table(n.clone()))
                    }
                    ExprKind::Unproved { .. } | ExprKind::FiniteDiff { .. } | ExprKind::Num { .. } | ExprKind::Bool(_)
                    | ExprKind::String(_) | ExprKind::Name(_) | ExprKind::Member(..) | ExprKind::Index(..)
                    | ExprKind::Call { .. } | ExprKind::Ctor { .. } | ExprKind::If { .. } | ExprKind::Binary(..)
                    | ExprKind::Unary(..) => self.expr(base)?,
                };
                let it = self.expr(i)?;
                if let Ty::Table(k) = b {
                    if matches!(it, Ty::U32 | Ty::AbstractInt) {
                        self.set(i, Ty::U32);
                        return Ok(if self.p.structs.contains_key(k.as_str()) { Ty::Struct(k) } else { Ty::Row(k) });
                    }
                    if it != Ty::Id(k.clone()) {
                        return Err(diag(Code::E108, i.span, format!("expected an id of {k}, found {it}"),
                            "index the table with an id emitted for this kind or a u32 row"));
                    }
                    return Ok(Ty::Row(k));
                }
                self.assignable(&it, &Ty::U32, i.span).or_else(|_| self.assignable(&it, &Ty::I32, i.span))?;
                match b {
                    Ty::VecN(_) | Ty::Geo(..) => Ok(Ty::F32),
                    Ty::Array(t, count) => {
                        if matches!(i.kind, ExprKind::Num { value, .. } if !(0.0..f64::from(count)).contains(&value)) {
                            return Err(e003(i.span, "array index is outside its declared extent", "index an element of the array"));
                        }
                        Ok(*t)
                    }
                    other @ (Ty::Void | Ty::Bool | Ty::U32 | Ty::I32 | Ty::F32 | Ty::AbstractInt | Ty::Xform(..) | Ty::Map(..)
                    | Ty::Row(_) | Ty::Frame(_) | Ty::Table(_) | Ty::Verdict | Ty::Struct(_) | Ty::Id(_) | Ty::Bsdf) =>
                        Err(e003(base.span, format!("cannot index `{other}`"), "index a vector")),
                }
            }
            ExprKind::Unary(op, x) => {
                let t = self.expr(x)?;
                match (op, &t) {
                    (UnOp::Neg, Ty::F32 | Ty::I32 | Ty::AbstractInt | Ty::VecN(_)) => Ok(t),
                    (UnOp::Neg, Ty::Geo(g, _)) if vec_like(*g) => Ok(t),
                    (UnOp::Neg, Ty::Geo(Geo::Pt, _)) => Err(e104(e.span, "a point has no negation", "subtract an origin first: `-(p - o)` is a Vec")),
                    (UnOp::Not, Ty::Bool) => Ok(Ty::Bool),
                    _ => Err(e003(e.span, format!("cannot apply `{op:?}` to `{t}`"), "use a number or bool")),
                }
            }
            ExprKind::Binary(op, a, b) => {
                let (ta, tb) = (self.expr(a)?, self.expr(b)?);
                if self.comptime && matches!((*op, &ta, &tb),
                    (BinOp::Mul, Ty::U32 | Ty::I32, Ty::F32) | (BinOp::Mul, Ty::F32, Ty::U32 | Ty::I32))
                {
                    return Ok(Ty::F32);
                }
                let result = binary(*op, &ta, &tb, a.span, b.span, e.span).map_err(|d| {
                    let Ty::Geo(_, Space::Fresh(m, _)) = &tb else { return d };
                    let Some(l) = self.lookup(m) else { return d };
                    let d = match (&ta, path(a)) {
                        (Ty::Xform(..), Some(x)) => Diag {
                            fix: format!("lift it out of `'{m}` first: `{x} * ({m}.to_parent * value)` inverts the map's offset and mirror"),
                            ..d
                        },
                        _ => d,
                    };
                    d.note(l.span, format!("space `'{m}` introduced here"))
                })?;
                for (value, opposite) in [(a, &tb), (b, &ta)] {
                    match opposite {
                        Ty::F32 | Ty::U32 | Ty::I32 => self.coerce_match_int(value, opposite),
                        Ty::VecN(_) | Ty::Geo(..) => self.coerce_match_int(value, &Ty::F32),
                        Ty::Void | Ty::Bool | Ty::AbstractInt | Ty::Xform(..) | Ty::Map(..) | Ty::Row(_) | Ty::Frame(_)
                        | Ty::Table(_) | Ty::Verdict | Ty::Struct(_) | Ty::Array(..) | Ty::Id(_) | Ty::Bsdf => {}
                    }
                }
                Ok(result)
            }
            ExprKind::Ctor { ty, args } => {
                if let TyExpr::Array(elem_expr, _, _) = ty
                    && matches!(elem_expr.as_ref(), TyExpr::Name(n) if n.name == BRACKET_ARRAY)
                {
                    let ts: Vec<Ty> = args.iter().map(|a| self.expr(&a.value)).collect::<Res<_>>()?;
                    if (2..=4).contains(&args.len()) && components(&ts, args.len() as u8, e.span).is_ok() {
                        for arg in args { self.coerce_match_int(&arg.value, &Ty::F32); }
                        return Ok(Ty::VecN(args.len() as u8));
                    }
                    let Some((first, rest)) = ts.split_first() else {
                        return Err(e003(e.span, "empty array literal", "supply at least one element"));
                    };
                    let mut elem_ty = first.clone();
                    for (arg, actual) in args[1..].iter().zip(rest) {
                        elem_ty = meet(&elem_ty, actual).ok_or_else(|| {
                            e003(arg.value.span, format!("array elements have different types `{elem_ty}` and `{actual}`"),
                                "give all elements in the array literal the same type")
                        })?;
                    }
                    if matches!(elem_ty, Ty::Void | Ty::Map(..) | Ty::Table(_) | Ty::Bsdf | Ty::Verdict) {
                        return Err(e003(e.span, format!("cannot build an array of `{elem_ty}`"), "use scalar, vector, point, or struct elements"));
                    }
                    if matches!(elem_ty, Ty::F32 | Ty::I32 | Ty::U32) {
                        for (arg, t) in args.iter().zip(&ts) {
                            if *t == Ty::AbstractInt { self.set(&arg.value, elem_ty.clone()); }
                            else { self.coerce_match_int(&arg.value, &elem_ty); }
                        }
                    }
                    return Ok(Ty::Array(Box::new(elem_ty), args.len() as u32));
                }
                let target = self.resolve(ty, false)?;
                let ts: Vec<Ty> = args.iter().map(|a| self.expr(&a.value)).collect::<Res<_>>()?;
                if let Ty::Xform(a, b) = &target {
                    return if matches!(ts.as_slice(), [Ty::Geo(Geo::Pt, s), Ty::F32 | Ty::AbstractInt] if s == b) {
                        Ok(target)
                    } else {
                        Err(e003(e.span, "an Xform is built from its origin and a yaw", format!("write `Xform[{a} -> {b}](Pt[{b}](x, y, z), yaw)`")))
                    };
                }
                if let Ty::Frame(sp) = &target {
                    let ok = matches!(ts.as_slice(), [Ty::Geo(Geo::Pt, a), Ty::Geo(g1, b), Ty::Geo(g2, c), Ty::Geo(g3, d)]
                        if [a, b, c, d].iter().all(|x| *x == sp) && [g1, g2, g3].iter().all(|g| vec_like(**g)));
                    return if ok { Ok(target) } else {
                        Err(e104(e.span, "a frame is built from its origin and three directions in its space",
                            format!("write `Frame[{sp}](origin, tangent, normal, binormal)`")))
                    };
                }
                if let Ty::Array(elem_ty, count) = &target {
                    if args.len() != *count as usize {
                        return Err(e003(e.span, format!("expected {count} array element(s), got {}", args.len()),
                            "match the declared array length"));
                    }
                    for (arg, actual) in args.iter().zip(&ts) {
                        self.check_contextual(&arg.value, actual, elem_ty)?;
                    }
                    return Ok(target);
                }
                let n = match &target {
                    Ty::VecN(n) => *n,
                    Ty::Geo(..) => 3,
                    other @ (Ty::Void | Ty::Bool | Ty::U32 | Ty::I32 | Ty::F32 | Ty::AbstractInt | Ty::Xform(..) | Ty::Map(..)
                    | Ty::Row(_) | Ty::Frame(_) | Ty::Table(_) | Ty::Verdict | Ty::Struct(_) | Ty::Array(..) | Ty::Id(_) | Ty::Bsdf) =>
                        return Err(e003(e.span, format!("cannot construct `{other}`"), "construct a vector or point")),
                };
                components(&ts, n, e.span)?;
                for arg in args { self.coerce_match_int(&arg.value, &Ty::F32); }
                Ok(target)
            }
            ExprKind::Call { callee, args } => self.call(callee, args, e.span),
        }
    }

    fn match_expr(&mut self, selector: &Expr, cases: &MatchCases, first: &Expr, fallback: &Expr) -> Res<Ty> {
        let ty = self.expr(selector)?;
        if !num(&ty) { return Err(e003(selector.span, format!("cannot match on {ty}"), "match on a scalar number")); }
        let mut seen = HashSet::new();
        for ((key, span), _) in cases.arms(first) {
            let fits = match ty {
                Ty::F32 => (key as f32) as i64 == key,
                Ty::U32 => u32::try_from(key).is_ok(),
                Ty::I32 | Ty::AbstractInt => i32::try_from(key).is_ok(),
                Ty::Void | Ty::Bool | Ty::Xform(..) | Ty::Map(..) | Ty::Row(_) | Ty::Frame(_) | Ty::Table(_)
                | Ty::Verdict | Ty::Struct(_) | Ty::Array(..) | Ty::Id(_) | Ty::Bsdf | Ty::Geo(..) | Ty::VecN(_) => false,
            };
            if !fits {
                return Err(e003(span, format!("match pattern {key} is outside the exact range of {ty}"),
                    "use an integer representable in the selector's type"));
            }
            if !seen.insert(key) { return Err(e003(span, format!("duplicate match pattern {key}"), "list each pattern once")); }
        }
        let mut result = self.expr(fallback)?;
        for (_, arm) in cases.arms(first) {
            let actual = self.expr(arm)?;
            result = meet(&result, &actual).ok_or_else(|| e003(arm.span,
                format!("match arms have different types {result} and {actual}"), "return a single type from all arms"))?;
        }
        if matches!(result, Ty::Void | Ty::Map(..) | Ty::Table(_)) {
            return Err(e003(fallback.span, format!("match cannot return {result}"), "return a value from each arm"));
        }
        Ok(result)
    }

    fn member(&mut self, base: &Expr, m: &Ident) -> Res<Ty> {
        if let ExprKind::Name(n) = &base.kind
            && let Some(Local { ty: Ty::Geo(_, fresh), map: Some((parent, cell)), span, .. }) = self.lookup(n).cloned()
        {
            match m.name.as_str() {
                "cell" if cell => return Ok(Ty::F32),
                "cell" => return Err(e011(m.span, format!("map `{n}` has no `.cell`"), "only a mirror stage gives a cell").note(span, "map introduced here")),
                "to_parent" => { self.set(base, Ty::Geo(Geo::Pt, fresh.clone())); return Ok(Ty::Map(fresh, parent)); }
                "from_parent" => { self.set(base, Ty::Geo(Geo::Pt, fresh.clone())); return Ok(Ty::Map(parent, fresh)); }
                _ => {}
            }
        }
        let b = self.expr(base)?;
        match &b {
            Ty::Row(k) => {
                let kd = self.p.kinds[k.as_str()];
                match kd.row.iter().find(|r| r.name.name == m.name) {
                    Some(r) => self.resolve(&r.ty, true),
                    None => Err(e011(m.span, format!("`{k}` has no row field `{}`", m.name),
                        format!("fields are: {}", kd.row.iter().map(|r| r.name.name.as_str()).collect::<Vec<_>>().join(", ")))),
                }
            }
            Ty::Struct(k) if k.starts_with(GPU_HANDLE_PREFIX) =>
                Err(e003(m.span, format!("`{b}` has no field `{}`", m.name), "use the handle as a shader resource")),
            Ty::Struct(k) => {
                let f = self.p.structs[k.as_str()].1.iter().find(|f| f.name.name == m.name)
                    .ok_or_else(|| e011(m.span, format!("`{k}` has no column `{}`", m.name), "use a declared column"))?;
                self.resolve(&f.ty, true)
            }
            Ty::VecN(n) => swizzle(&m.name, *n as usize, m.span),
            Ty::Geo(..) => swizzle(&m.name, 3, m.span),
            Ty::Frame(sp) => match frame_field(&m.name) {
                "origin" => Ok(Ty::Geo(Geo::Pt, sp.clone())),
                "tangent" | "normal" | "binormal" => Ok(Ty::Geo(Geo::Dir, sp.clone())),
                _ => Err(e011(m.span, format!("`Frame` has no member `{}`", m.name), "use origin, tangent, normal or binormal")),
            },
            other @ (Ty::Void | Ty::Bool | Ty::U32 | Ty::I32 | Ty::F32 | Ty::AbstractInt | Ty::Xform(..) | Ty::Map(..)
            | Ty::Table(_) | Ty::Verdict | Ty::Id(_) | Ty::Array(..) | Ty::Bsdf) =>
                Err(e003(m.span, format!("`{other}` has no member `{}`", m.name), "access a row field or a swizzle")),
        }
    }

    fn operand<'e>(
        &self, binding: Argument<'e>, args: &'e [Arg], types: &[Ty], declared: Option<&TyExpr>,
    ) -> Res<(Span, Option<&'e Expr>, Ty)> {
        match binding {
            Argument::Supplied(i) => Ok((args[i].value.span, Some(&args[i].value), types[i].clone())),
            Argument::Spread { argument, field } => {
                let span = args[argument].value.span;
                let fields = struct_fields(self.p, &types[argument], span)?;
                Ok((span, None, self.resolve(&fields[field].ty, true)?))
            }
            Argument::Default(name, e) => {
                let ty = declared.ok_or_else(|| e003(name.span, "an omitted parameter needs a type", "annotate the defaulted parameter"))?;
                Ok((e.span, Some(e), self.resolve(ty, true)?))
            }
        }
    }

    fn call(&mut self, callee: &Ident, args: &[Arg], span: Span) -> Res<Ty> {
        if let Some((_, fields)) = self.p.structs.get(callee.name.as_str()).copied() {
            let types = args.iter().map(|arg| self.expr(&arg.value)).collect::<Res<Vec<_>>>()?;
            let bindings = bind_arguments(ParameterList::Struct(fields), args, span, |i| struct_fields(self.p, &types[i], args[i].value.span))?;
            for (field, binding) in fields.iter().zip(bindings) {
                let want = self.resolve(&field.ty, true)?;
                let (site, value, actual) = self.operand(binding, args, &types, Some(&field.ty))?;
                if !value.is_some_and(|e| self.contextual(e, &actual, &want)) { self.assignable(&actual, &want, site)?; }
                if let Some(e) = value && actual == Ty::AbstractInt { self.set(e, want); }
            }
            return Ok(Ty::Struct(callee.name.clone()));
        }
        let function = self.p.fns.get(callee.name.as_str()).copied();
        if let Some(f) = function && f.shader_stage()?.is_some() {
            return Err(e003(callee.span, "a shader entry must be launched by a pass", "move shared code into an ordinary fn")
                .note(f.name.span, "shader entry declared here"));
        }
        let label = args.iter().find_map(|a| a.name.as_ref());
        if let Some(spread) = args.iter().find(|arg| arg.is_spread())
            && !function.is_some_and(|f| f.comptime || self.comptime)
        {
            return Err(e003(spread.value.span, "record spreads require a user function call in build code",
                "move the call into a build block or pass its arguments by position"));
        }
        if let Some(a) = label && !function.is_some_and(|f| !f.attrs.iter().any(|a| a.name.name == "lobe")) {
            return Err(e405(a.span, "this function takes positional arguments", "pass by position, or use named arguments in a user function call"));
        }
        let spec = lookup(builtin_name(&callee.name)).filter(|_| function.is_none() || label.is_none());
        if let Some(spec) = spec.filter(|s| s.sig == SigRule::Poly(PolyRule::TextureSample)) && function.is_none() {
            builtin_arity(spec, args.len(), span)?;
            let ExprKind::Name(name) = &args[0].value.kind else {
                return Err(e003(args[0].value.span, "expected a baked texture name", "name a bake_tex declaration"));
            };
            let bake = self.p.bakes.get(name.as_str()).ok_or_else(|| e011(span, format!("unknown baked texture {name}"), "declare it with bake_tex"))?;
            if matches!(bake.dim, TexDim::Cube(_)) && (bake.format.name == "r32float" || self.kernel.is_some()) {
                return Err(e003(span, "cube sampling requires a filterable shader binding", "sample a filterable cube in a render query or bake a 2D or 3D texture"));
            }
            if self.comptime || self.ownership.is_some() {
                return Err(e403(span, "texture sampling needs a shader", "sample in a material, trace, surface or kernel"));
            }
            let coord = self.resolve(bake.texel.params[0].ty.as_ref().expect("typed bake coordinate"), true)?;
            let actual = self.expr(&args[1].value)?;
            self.assignable(&actual, &coord, args[1].value.span)?;
            if let Some(lod) = args.get(2) {
                let actual = self.expr(&lod.value)?;
                self.assignable(&actual, &Ty::F32, lod.value.span)?;
                self.set(&lod.value, Ty::F32);
            }
            return self.resolve(bake.texel.ret.as_ref().expect("typed bake value"), true);
        }
        if let Some(spec) = spec.filter(|s| s.sig == SigRule::Poly(PolyRule::ScanFrame)) {
            builtin_arity(spec, args.len(), span)?;
            let sc = match args.first().map(|a| &a.value.kind) { Some(ExprKind::Name(n)) => self.p.scans.get(n.as_str()).copied(), _ => None };
            let Some(sc) = sc else {
                return Err(e003(span, format!("`{}` takes a scan's name and its parameter", callee.name), "write `sample_c2(my_scan, t)`"));
            };
            self.set(&args[0].value, Ty::Void);
            for a in &args[1..] {
                let t = self.expr(&a.value)?;
                self.assignable(&t, &Ty::F32, a.value.span)?;
            }
            return self.types.get(sc.init.id as usize).filter(|t| matches!(t, Ty::Frame(_))).cloned()
                .ok_or_else(|| e003(sc.init.span, "scan result type unavailable", "initialise the scan with a frame"));
        }
        if let Some(spec) = spec.filter(|s| s.id == Builtin::Unknown) && function.is_none() {
            builtin_arity(spec, args.len(), span)?;
            if let ExprKind::Name(reason) = &args[0].value.kind && crate::reason(reason).is_some() { return Ok(Ty::Verdict); }
            return Err(e003(span, "unknown verdict requires a reason tag", "write unknown(MissingSurface)"));
        }
        if callee.name == EMIT_EVENT {
            if self.ownership.is_none() && self.kernel.is_none() {
                return Err(e003(span, "emit_event requires an effectful entry", "call it in a law or kernel"));
            }
            let [tag, instance, site, payload] = args else {
                return Err(e003(span, "emit_event needs four arguments", "provide tag, instance_id, site_id and payload"));
            };
            if !matches!(&tag.value.kind, ExprKind::Name(n) if n.as_bytes().first().is_some_and(u8::is_ascii_uppercase)) {
                return Err(e003(tag.value.span, "expected an event symbol", "name the event tag with an initial capital"));
            }
            self.set(&tag.value, Ty::U32);
            for (arg, want) in [(instance, Ty::U32), (site, Ty::U32), (payload, Ty::VecN(4))] {
                let actual = self.expr(&arg.value)?;
                self.assignable(&actual, &want, arg.value.span)?;
                self.set(&arg.value, want);
            }
            return Ok(Ty::Void);
        }
        let ts: Vec<Ty> = args.iter().map(|a| self.expr(&a.value)).collect::<Res<_>>()?;
        let sp: Vec<Span> = args.iter().map(|a| a.value.span).collect();
        if callee.name.starts_with(CSG_BUILTIN_PREFIX) && matches!(builtin_name(&callee.name), "min" | "max") {
            for (arg, actual) in args.iter().zip(&ts) {
                self.check_assign(&arg.value, actual, &Ty::F32)?;
            }
            return Ok(Ty::F32);
        }
        if let Some(f) = function && f.attrs.iter().any(|a| a.name.name == "lobe") {
            if self.comptime || ts.len() + 3 != f.params.len() {
                return Err(e003(span, format!("lobe `{}` takes {} argument(s) here (the last three, n, v, l, come from the light)",
                    callee.name, f.params.len().saturating_sub(3)), "pass the lobe's own parameters").note(f.name.span, "declared here"));
            }
            for (index, (prm, t)) in f.params.iter().zip(&ts).enumerate() {
                let want = self.resolve(prm.ty.as_ref().ok_or_else(|| e003(prm.name.span, "lobe parameter has no type", "annotate the lobe parameter"))?, true)?;
                self.check_assign(&args[index].value, t, &want)?;
            }
            return Ok(Ty::Bsdf);
        }
        if let Some(f) = function {
            return self.call_user(f, callee, args, &ts, label.is_some(), span);
        }
        if let Some((alias, member)) = callee.name.split_once("::") && self.p.wgsl_uses.contains_key(alias) {
            if self.comptime {
                return Err(e403(callee.span, format!("WGSL function `{member}` is GPU-only and cannot run in build / CPU evaluation"),
                    "call it from a GPU fn, material, or pass instead"));
            }
            let Some(abi) = self.p.wgsl_abis.get(alias) else {
                return Err(diag(Code::E701, callee.span, format!("WGSL module for `{member}` has no reflected ABI for direct Loft calls"),
                    "invoke WGSL entry points via `dispatch`/`draw` or supply reflected WGSL ABIs"));
            };
            if let Some(sig) = abi.functions.iter().find(|f| f.name == member) {
                if ts.len() != sig.params.len() {
                    return Err(e003(span, format!("WGSL function `{member}` takes {} argument(s), got {}", sig.params.len(), ts.len()), "match the WGSL signature"));
                }
                for ((arg, actual), (_, want_w)) in args.iter().zip(&ts).zip(&sig.params) {
                    let want = wgsl_scalar_to_ty(want_w);
                    self.check_assign(&arg.value, actual, &want)?;
                }
                return Ok(sig.ret.as_ref().map_or(Ty::Void, wgsl_scalar_to_ty));
            }
            if let Some((_, reason)) = abi.skipped_functions.iter().find(|(n, _)| n == member) {
                return Err(diag(Code::E701, callee.span, format!("WGSL function `{member}` cannot be called from Loft: {reason}"),
                    "wrap it in a WGSL helper using Tier-1 types (f32, u32, i32, bool, vec2f, vec3f, vec4f)"));
            }
            return Err(e011(callee.span, format!("unknown WGSL function `{member}`"), "check the function name exported by the `.wgsl` file"));
        }
        if let Some(world) = crate::world::WorldCall::resolve(&callee.name, &ts, span)? {
            if matches!(world.query, crate::world::WorldQuery::Sky { .. }) { self.p.linked(callee.span, "sky_dome")?; }
            return self.world_query(world, span);
        }
        if let Some(ty) = self.call_special(callee, args, &ts, &sp, span)? { return Ok(ty); }
        if MAP_OPS.contains(&callee.name.as_str()) {
            return Err(e011(callee.span, format!("`{}` is a map stage", callee.name),
                format!("use it in a map statement: `map m = p |> {}(...);`", callee.name)));
        }
        let Some(spec) = spec.filter(|s| s.sig != SigRule::Poly(PolyRule::Unchecked)) else {
            return Err(e011(span, format!("unknown function `{}`", callee.name), "declare it with `fn`, or check the spelling"));
        };
        builtin_arity(spec, ts.len(), span)?;
        match spec.sig {
            SigRule::Fixed(params, result) => {
                for ((arg, actual), shape) in args.iter().zip(&ts).zip(params) {
                    let expected = match shape {
                        ArgShape::Scalar if num(actual) => continue,
                        ArgShape::Spatial if matches!(actual, Ty::Geo(..)) => continue,
                        ArgShape::Scalar => return Err(e003(arg.value.span, "expected a numeric scalar", "convert the argument to a scalar")),
                        ArgShape::Spatial => return Err(e003(arg.value.span, "expected a spatial value", "pass a point or vector")),
                        ArgShape::F32 => if *actual == Ty::F32 { continue } else { return Err(e003(arg.value.span, "expected f32", "pass an f32 value")) },
                        ArgShape::Float => Ty::F32,
                        ArgShape::U32 => Ty::U32,
                        ArgShape::Vec2 => Ty::VecN(2),
                        ArgShape::Vec3 => Ty::VecN(3),
                        ArgShape::Bsdf => Ty::Bsdf,
                        ArgShape::Reason => unreachable!("named builtin operands are checked before value operands"),
                    };
                    self.assignable(actual, &expected, arg.value.span)?;
                    if (*shape == ArgShape::U32 && *actual == Ty::AbstractInt) || (spec.id == Builtin::MixBsdf && *shape == ArgShape::Float) {
                        self.set(&arg.value, expected);
                    } else if *shape == ArgShape::Float {
                        self.coerce_match_int(&arg.value, &Ty::F32);
                    }
                }
                Ok(match result {
                    RetShape::Bool => Ty::Bool, RetShape::F32 => Ty::F32, RetShape::I32 => Ty::I32, RetShape::U32 => Ty::U32,
                    RetShape::Vec2 => Ty::VecN(2), RetShape::Vec3 => Ty::VecN(3), RetShape::Vec4 => Ty::VecN(4),
                    RetShape::Verdict => Ty::Verdict, RetShape::Bsdf => Ty::Bsdf,
                })
            }
            SigRule::Poly(rule) => {
                let result = builtin_poly(spec.name, rule, &ts, &sp, span)?;
                let scalar = match (rule, &result) {
                    (PolyRule::Place | PolyRule::VectorConstructor(_), _) => Some(&Ty::F32),
                    (PolyRule::Componentwise | PolyRule::Mix | PolyRule::Select, Ty::VecN(_) | Ty::Geo(..)) => Some(&Ty::F32),
                    (PolyRule::Componentwise | PolyRule::Mix | PolyRule::Select, t @ (Ty::F32 | Ty::I32 | Ty::U32)) => Some(t),
                    _ => None,
                };
                if let Some(scalar) = scalar {
                    for arg in args { self.coerce_match_int(&arg.value, scalar); }
                }
                Ok(result)
            }
        }
    }

    fn call_user(&mut self, f: &'a FnDecl, callee: &Ident, args: &[Arg], ts: &[Ty], has_label: bool, span: Span) -> Res<Ty> {
        if self.comptime && let Some(read) = runtime_read(self.p, crate::references::References::function(f)) {
            return Err(stage_error(callee.span, read));
        }
        if f.comptime && !self.comptime {
            return Err(e403(callee.span, format!("GPU code calls the stage-0 fn `{}`", callee.name),
                "call it from a `build` block, or declare it as a regular `fn`").note(f.name.span, "declared `build fn` here"));
        }
        let has_default = f.params.iter().any(|p| p.default.is_some());
        let operands: Vec<_> = if f.comptime || has_label || (has_default && args.len() < f.params.len()) {
            bind_arguments(ParameterList::Function(f), args, span, |i| struct_fields(self.p, &ts[i], args[i].value.span))?
                .into_iter().zip(&f.params).map(|(b, prm)| self.operand(b, args, ts, prm.ty.as_ref())).collect::<Res<_>>()?
        } else {
            args.iter().zip(ts).map(|(arg, t)| (arg.value.span, Some(&arg.value), t.clone())).collect()
        };
        if f.params.len() != operands.len() {
            return Err(e003(span, format!("`{}` takes {} argument(s), got {}", callee.name, f.params.len(), ts.len()), "match the signature")
                .note(f.name.span, "declared here"));
        }
        if f.params.iter().any(|p| p.ty.is_none()) {
            if let Some(h) = &mut self.hints {
                h.args.entry(f.name.name.clone()).or_insert_with(|| operands.iter().map(|(_, _, t)| t.clone()).collect());
            }
            return Err(e003(f.name.span, "parameter type has not been inferred", "annotate the parameter or call the helper with a typed argument"));
        }
        let (mut vars, mut loose) = (HashMap::new(), vec![]);
        for (prm, &(s, value, ref t)) in f.params.iter().zip(&operands) {
            let want = self.resolve(prm.ty.as_ref().expect("free fns type every parameter"), true)?;
            let want = if let (Ty::Id(k), Ty::Row(_)) = (&want, t) { Ty::Row(k.clone()) } else { want };
            let want = subst(&self.unify(&want, t, &mut vars, s, &prm.name)?, &vars);
            if value.is_some_and(|v| self.contextual(v, t, &want)) { continue; }
            if let (Ty::VecN(3), Ty::Geo(g, Space::Var(v))) = (t, &want) && vec_like(*g) {
                loose.push((v.clone(), s));
                continue;
            }
            self.assignable(t, &want, s)?;
            if let Some(value) = value && *t == Ty::AbstractInt { self.set(value, want); }
        }
        let ret = subst(&match &f.ret { Some(r) => self.resolve(r, true)?, None => Ty::Void }, &vars);
        if let Some((v, s)) = loose.iter().find(|(v, _)| matches!(&ret, Ty::Geo(_, Space::Var(r)) | Ty::Frame(Space::Var(r)) if r == v)) {
            return Err(e104(*s, format!("a space-less vec3 where `v3@{v}` is expected and the result is in `{v}`"),
                "derive the offset from points (`p - at`) so the call knows its space"));
        }
        Ok(ret)
    }

    fn call_special(&mut self, callee: &Ident, args: &[Arg], ts: &[Ty], sp: &[Span], span: Span) -> Res<Option<Ty>> {
        match callee.name.as_str() {
            INSCATTER_JOINT => {
                let [world, ray, distance, tail @ ..] = ts else {
                    return Err(e003(span, "inscatter_joint needs a world, ray, ray limit and RNG key", "write inscatter_joint(w, r, t_max, steps, rng)"));
                };
                let rng = match tail {
                    [rng] => rng,
                    [steps, rng] => { self.check_assign(&args[3].value, steps, &Ty::U32)?; rng }
                    _ => return Err(e003(span, "inscatter_joint takes four or five arguments", "omit steps for 24 integration steps")),
                };
                self.assignable(world, &self.resolve_name("World", span)?, sp[0])?;
                self.assignable(ray, &self.resolve_name("Ray", span)?, sp[1])?;
                self.assignable(distance, &Ty::F32, sp[2])?;
                self.assignable(rng, &self.resolve_name("RngKey", span)?, *sp.last().unwrap())?;
                if self.resolve_name("Radiance", span)? != Ty::VecN(3) {
                    return Err(e405(span, "the RGB medium marcher needs Radiance = rgb", "supply a marcher for the schedule's custom radiance"));
                }
                let result = self.resolve_name("Vol", span)?;
                if *distance == Ty::AbstractInt { self.set(&args[2].value, Ty::F32); }
                Ok(Some(result))
            }
            ATOMIC_ADD => {
                self.require(KernelCapability::Atomics, span)?;
                let [dst, val] = args else { return Err(e003(span, "atomic_add needs a destination and value", "write atomic_add(table[i].field, value)")); };
                let ExprKind::Member(row, _) = &dst.value.kind else { return Err(e003(dst.value.span, "atomic destination must be a table field", "index a kernel table parameter")); };
                let ExprKind::Index(table, _) = &row.kind else { return Err(e003(row.span, "expected a table row", "index a kernel table parameter")); };
                let ExprKind::Name(n) = &table.kind else { return Err(e003(table.span, "expected a table parameter", "name a kernel table parameter")); };
                let binding = self.lookup(n).map(|l| l.span);
                let kernel = self.kernel.unwrap();
                if !kernel.f.params.iter().any(|p| p.name.name == *n && Some(p.name.span) == binding && matches!(p.ty, Some(TyExpr::Table(_)))) {
                    return Err(e003(table.span, "atomic destination is not a table parameter", "write the destination through its table parameter"));
                }
                let det = match ts[0] {
                    Ty::U32 | Ty::I32 => kernel.tier,
                    Ty::F32 if kernel.tier == Determinism::NonDet => Determinism::NonDet,
                    Ty::F32 => return Err(e504(dst.value.span, "float atomic accumulation requires NonDet",
                        "tag the kernel nondet or accumulate integers with an explicit fixed-point scale")),
                    Ty::Void | Ty::Bool | Ty::AbstractInt | Ty::Xform(..) | Ty::Map(..) | Ty::Row(_) | Ty::Frame(_) | Ty::Table(_)
                    | Ty::Verdict | Ty::Struct(_) | Ty::Array(..) | Ty::Id(_) | Ty::Bsdf | Ty::Geo(..) | Ty::VecN(_) =>
                        return Err(e003(dst.value.span, "atomic destination must be u, i or f", "use a scalar accumulator")),
                };
                self.check_assign(&val.value, &ts[1], &ts[0])?;
                self.atomic_writes.entry(n.clone()).and_modify(|d| *d = (*d).max(det)).or_insert(det);
                Ok(Some(Ty::Void))
            }
            GLOBAL_ID => {
                if !self.comptime && (self.kernel.is_some() || matches!(self.stage, Some(ShaderStage::Compute(_)))) && let [axis] = ts {
                    self.assignable(axis, &Ty::U32, args[0].value.span)?;
                    self.set(&args[0].value, Ty::U32);
                    return Ok(Some(Ty::U32));
                }
                Err(e003(span, "global invocation ID needs a compute entry or kernel and one axis", "write global_id(0) for the X axis"))
            }
            WORKGROUP_BARRIER => {
                self.require(KernelCapability::Workgroup, span)?;
                if ts.is_empty() { Ok(Some(Ty::Void)) } else { Err(e003(span, "workgroup_barrier takes no arguments", "write workgroup_barrier()")) }
            }
            SUBGROUP_ADD => {
                self.require(KernelCapability::Subgroups, span)?;
                if let [t @ (Ty::F32 | Ty::U32 | Ty::I32)] = ts {
                    if *t == Ty::F32 && self.kernel.unwrap().tier.is_det() {
                        return Err(e504(span, "floating subgroup reduction requires NonDet", "tag the kernel nondet or reduce integer contributions"));
                    }
                    return Ok(Some(t.clone()));
                }
                Err(e003(span, "subgroup_add takes one numeric scalar", "pass an f, i or u value"))
            }
            WITH_NORMAL => {
                let [normal, bsdf] = ts else {
                    return Err(e003(span, "with_normal takes a normal and a Bsdf", "write with_normal(n2, bsdf)"));
                };
                self.assignable(normal, &Ty::VecN(3), sp[0])?;
                self.assignable(bsdf, &Ty::Bsdf, sp[1])?;
                Ok(Some(Ty::Bsdf))
            }
            _ => Ok(None),
        }
    }

    fn world_query(&self, call: crate::world::WorldCall<Ty>, span: Span) -> Res<Ty> {
        use crate::world::{LightSelection, WorldQuery::*};
        let point = Ty::Geo(Geo::Pt, Space::Named("World".into()));
        let dir = Ty::Geo(Geo::Dir, Space::Named("World".into()));
        if let Some(world) = call.world { self.assignable(&world, &Ty::Struct("World".into()), span)?; }
        match call.query {
            Trace { ray } => { self.assignable(&ray, &Ty::Struct("Ray".into()), span)?; self.resolve_name("Hit", span) }
            Visible { a, b } => { self.assignable(&a, &point, span)?; self.assignable(&b, &point, span)?; Ok(Ty::VecN(3)) }
            Material { hit } => { self.assignable(&hit, &Ty::Struct("Hit".into()), span)?; Ok(Ty::Bsdf) }
            Light { selection, point: p, rng } => {
                if let LightSelection::Indexed(i) = selection { self.assignable(&i, &Ty::U32, span)?; }
                self.assignable(&p, &point, span)?;
                self.assignable(&rng, &self.resolve_name("RngKey", span)?, span)?;
                self.resolve_name("Lit", span)
            }
            Sky { direction } => { self.assignable(&direction, &dir, span)?; self.resolve_name("Radiance", span) }
            Medium { point: p } => {
                self.assignable(&p, &point, span)?;
                if self.resolve_name("Radiance", span)? != Ty::VecN(3) {
                    return Err(e405(span, "the field medium sampler needs Radiance = rgb", "supply coefficient sampling for the schedule's custom radiance"));
                }
                self.resolve_name("Sigma", span)
            }
        }
    }

    /// Binds a signature's space variables from an argument; a clash is E104.
    fn unify(&self, want: &Ty, got: &Ty, vars: &mut HashMap<String, Space>, span: Span, prm: &Ident) -> Res<Ty> {
        let (v, s, rebuild): (&String, &Space, fn(&Ty, Space) -> Ty) = match (want, got) {
            (Ty::Geo(_, Space::Var(v)), Ty::Geo(_, s)) => (v, s, |w, s| if let Ty::Geo(g, _) = w { Ty::Geo(*g, s) } else { w.clone() }),
            (Ty::Frame(Space::Var(v)), Ty::Frame(s)) => (v, s, |_, s| Ty::Frame(s)),
            (Ty::Geo(_, Space::Var(_)) | Ty::Frame(Space::Var(_)), _) => return Ok(want.clone()),
            _ => return Ok(subst(want, vars)),
        };
        match vars.get(v) {
            Some(bound) if bound != s => Err(e104(span, format!("`{}` is in `{s}` but `'{v}` is already `{bound}` in this call", prm.name),
                format!("pass every `'{v}` argument in `{bound}`, or move this one there"))),
            Some(_) => Ok(rebuild(want, s.clone())),
            None => { vars.insert(v.clone(), s.clone()); Ok(rebuild(want, s.clone())) }
        }
    }
}

/// `a.b.c` as written, for quoting the author's expression in a fix.
fn path(e: &Expr) -> Option<String> {
    if let ExprKind::Name(n) = &e.kind { Some(n.clone()) }
    else if let ExprKind::Member(b, m) = &e.kind { path(b).map(|p| format!("{p}.{}", m.name)) }
    else { None }
}

pub const MAP_OPS: [&str; 5] = ["mirror_x", "translate", "rot_x", "rot_y", "rot_z"];

fn subst(t: &Ty, vars: &HashMap<String, Space>) -> Ty {
    let s = |x: &Space| if let Space::Var(v) = x { vars.get(v).cloned().unwrap_or_else(|| x.clone()) } else { x.clone() };
    match t {
        Ty::Geo(g, x) => Ty::Geo(*g, s(x)),
        Ty::Xform(a, b) => Ty::Xform(s(a), s(b)),
        Ty::Frame(x) => Ty::Frame(s(x)),
        Ty::Void | Ty::Bool | Ty::U32 | Ty::I32 | Ty::F32 | Ty::AbstractInt | Ty::VecN(_) | Ty::Map(..)
        | Ty::Row(_) | Ty::Struct(_) | Ty::Array(..) | Ty::Bsdf | Ty::Id(_) | Ty::Table(_) | Ty::Verdict => t.clone(),
    }
}

fn swizzle(m: &str, n: usize, span: Span) -> Res<Ty> {
    match swizzle_len(m, n) {
        Some(1) => Ok(Ty::F32),
        Some(k) => Ok(Ty::VecN(k as u8)),
        None => Err(e011(span, format!("no member `{m}`"), "use a swizzle like .x or .xz")),
    }
}

/// Constructor arguments must add up to `n` components, or be one scalar to splat.
fn components(ts: &[Ty], n: u8, span: Span) -> Res<()> {
    let mut total = 0u8;
    for t in ts {
        total += match t {
            Ty::F32 | Ty::AbstractInt => 1,
            Ty::VecN(k) => *k,
            Ty::Geo(..) => return Err(e104(span, "constructing from a value with a space", "drop the space explicitly with `.xyz`")),
            other @ (Ty::Void | Ty::Bool | Ty::U32 | Ty::I32 | Ty::Xform(..) | Ty::Map(..) | Ty::Row(_) | Ty::Frame(_)
            | Ty::Table(_) | Ty::Verdict | Ty::Struct(_) | Ty::Array(..) | Ty::Id(_) | Ty::Bsdf) =>
                return Err(e003(span, format!("cannot build a vector from `{other}`"), "pass f32 components")),
        };
    }
    if total == n || (ts.len() == 1 && total == 1) { Ok(()) }
    else { Err(e003(span, format!("{total} components for a {n}-vector"), format!("pass {n} components or one scalar"))) }
}

fn wgsl_scalar_to_ty(t: &loft_ir::wgsl_abi::WgslScalarTy) -> Ty {
    use loft_ir::wgsl_abi::WgslScalarTy as W;
    match t {
        W::Bool => Ty::Bool, W::F32 => Ty::F32, W::U32 => Ty::U32, W::I32 => Ty::I32,
        W::Vec2F => Ty::VecN(2), W::Vec3F => Ty::VecN(3), W::Vec4F => Ty::VecN(4),
        W::Array(elem, len) => Ty::Array(Box::new(wgsl_scalar_to_ty(elem)), *len),
        W::Struct(name) => Ty::Struct(name.clone()),
    }
}

fn num(t: &Ty) -> bool { matches!(t, Ty::F32 | Ty::U32 | Ty::I32 | Ty::AbstractInt) }

/// The numeric type two operands meet at: an integer literal takes the other side's type.
fn meet(a: &Ty, b: &Ty) -> Option<Ty> {
    match (a, b) {
        _ if a == b => Some(a.clone()),
        (Ty::AbstractInt, t) | (t, Ty::AbstractInt) if num(t) => Some(t.clone()),
        _ => None,
    }
}

fn binary(op: BinOp, a: &Ty, b: &Ty, _sa: Span, sb: Span, span: Span) -> Res<Ty> {
    use BinOp::*;
    use Geo::*;
    let mismatch = |x: &Space, y: &Space| {
        e104(span, format!("space mismatch: `{a}` {} `{b}`", op.wgsl()), format!("bring both into one space; `{x}` and `{y}` differ"))
    };
    match (op, a, b) {
        (And | Or, Ty::Bool, Ty::Bool) => Ok(Ty::Bool),
        (Lt | Le | Gt | Ge, x, y) if num(x) && num(y) && meet(x, y).is_some() => Ok(Ty::Bool),
        (Eq | Ne, x, y) if matches!(meet(x, y), Some(Ty::F32 | Ty::U32 | Ty::I32 | Ty::AbstractInt | Ty::Bool | Ty::Id(_) | Ty::Row(_) | Ty::VecN(_) | Ty::Geo(..))) => Ok(Ty::Bool),
        (BitAnd | BitOr | BitXor | Shl | Shr, x, y) if matches!(meet(x, y), Some(Ty::U32 | Ty::I32 | Ty::AbstractInt)) => Ok(meet(x, y).expect("checked")),
        (Add | Sub | Mul | Div | Rem, x, y) if num(x) && num(y) => meet(x, y).ok_or_else(|| e003(span, format!("`{a}` {} `{b}`", op.wgsl()), "convert one side, e.g. `f32(i)`")),
        (Add, Ty::Bsdf, Ty::Bsdf) => Ok(Ty::Bsdf),
        (Mul, Ty::Xform(x, y), Ty::Xform(z, w)) => if x == w || *x == Space::Open { Ok(Ty::Xform(z.clone(), y.clone())) }
            else { Err(e104(sb, format!("composing `{a}` after `{b}`"), format!("the right transform must end in `{x}`"))) },
        (Add | Sub | Mul | Div, Ty::VecN(n), Ty::VecN(m)) if n == m => Ok(a.clone()),
        (Add | Sub | Mul | Div, Ty::VecN(_), s) if num(s) => Ok(a.clone()),
        (Add | Sub | Mul, s, Ty::VecN(_)) if num(s) => Ok(b.clone()),
        // Affine rules (draft §2A).
        (Sub, Ty::Geo(Pt, x), Ty::Geo(Pt, y)) => if x == y { Ok(Ty::Geo(Vec, x.clone())) } else { Err(mismatch(x, y)) },
        (Add | Sub, Ty::Geo(Pt, _), Ty::VecN(3)) => Ok(a.clone()),
        (Add | Sub, Ty::Geo(Pt, x), Ty::Geo(g, y)) if vec_like(*g) => if x == y { Ok(a.clone()) } else { Err(mismatch(x, y)) },
        (Add, Ty::Geo(g, x), Ty::Geo(Pt, y)) if vec_like(*g) => if x == y { Ok(b.clone()) } else { Err(mismatch(x, y)) },
        (Add, Ty::Geo(Pt, _), Ty::Geo(Pt, _)) => Err(diag(Code::E101, span, "`Pt + Pt` has no meaning: points do not add",
            "write an offset without a space (`at + [0, 1, 0]`), subtract an origin (`Pt - Pt` is a Vec), or use `mix(p, q, t)`")),
        (Add | Sub, Ty::Geo(g, s), Ty::VecN(3)) | (Add | Sub, Ty::VecN(3), Ty::Geo(g, s)) if vec_like(*g) => Ok(Ty::Geo(Vec, s.clone())),
        (Add | Sub, Ty::Geo(g, x), Ty::Geo(h, y)) if vec_like(*g) && vec_like(*h) => if x == y { Ok(Ty::Geo(Vec, x.clone())) } else { Err(mismatch(x, y)) },
        (Mul | Div, Ty::Geo(g, s), s_op) if vec_like(*g) && (num(s_op) || *s_op == Ty::VecN(3)) => Ok(Ty::Geo(Vec, s.clone())),
        (Mul, s_op, Ty::Geo(g, s)) if vec_like(*g) && num(s_op) => Ok(Ty::Geo(Vec, s.clone())),
        (Mul | Div, Ty::Geo(Pt, _), s) if num(s) || *s == Ty::VecN(3) => Ok(Ty::VecN(3)),
        (Mul, s, Ty::Geo(Pt, _)) if num(s) => Ok(Ty::VecN(3)),
        (Mul, Ty::Xform(x, y), Ty::Geo(g, s)) | (Mul, Ty::Map(x, y), Ty::Geo(g, s)) => {
            if x == s || *x == Space::Open { Ok(Ty::Geo(*g, y.clone())) } else {
                let fix = match (a, s) {
                    (Ty::Xform(..), Space::Fresh(m, _)) => format!("lift the value out of `'{m}` first with `{m}.to_parent`, which inverts the map's offset and mirror"),
                    _ => format!("the transform takes `{x}`; bring the value into `{x}` first"),
                };
                Err(e104(sb, format!("space mismatch in transform application: expected `{g:?}[{x}]`, found `{b}`"), fix))
            }
        }
        (Add | Sub, Ty::Geo(_, s), Ty::VecN(3)) | (Add | Sub, Ty::VecN(3), Ty::Geo(_, s)) => Err(e104(span,
            format!("a space-less vec3 combined with a value in `{s}`"),
            format!("put the space-less offset after the point (`at + [x, y, z]`), or write a point as `[x, y, z]@{s}`"))),
        _ => Err(e003(span, format!("no operator `{}` for `{a}` and `{b}`", op.wgsl()), "convert the operands")),
    }
}

fn is_bracket_ctor(e: &Expr) -> bool {
    matches!(&e.kind, ExprKind::Ctor { ty: TyExpr::Array(el, _, _), .. } if matches!(el.as_ref(), TyExpr::Name(n) if n.name == BRACKET_ARRAY))
}

const EMIT_EVENT: &str = "emit_event";
const INSCATTER_JOINT: &str = "inscatter_joint";
const ATOMIC_ADD: &str = "atomic_add";
const GLOBAL_ID: &str = "global_id";
const WORKGROUP_BARRIER: &str = "workgroup_barrier";
const SUBGROUP_ADD: &str = "subgroup_add";
const WITH_NORMAL: &str = "with_normal";
pub fn builtin_names() -> impl Iterator<Item = &'static str> {
    loft_builtins::BUILTINS.iter()
        .filter(|spec| spec.sig != SigRule::Poly(PolyRule::Unchecked))
        .map(|spec| spec.name)
        .chain([EMIT_EVENT, INSCATTER_JOINT, ATOMIC_ADD, GLOBAL_ID, WORKGROUP_BARRIER, SUBGROUP_ADD, WITH_NORMAL])
        .chain(crate::world::QUERY_ARITIES.iter().map(|&(name, _)| name))
}

const CORE_TYPES: &[(&str, Ty)] = &[
    ("f32", Ty::F32), ("u32", Ty::U32), ("i32", Ty::I32), ("bool", Ty::Bool),
    ("vec2f", Ty::VecN(2)), ("vec3f", Ty::VecN(3)), ("vec4f", Ty::VecN(4)),
    ("Bsdf", Ty::Bsdf), ("Verdict", Ty::Verdict),
];
const RADIANCE: &str = "Radiance";

pub fn builtin_types() -> impl Iterator<Item = &'static str> {
    CORE_TYPES.iter().map(|&(name, _)| name).chain([RADIANCE])
}

fn builtin_arity(spec: &BuiltinSpec, actual: usize, span: Span) -> Res<()> {
    let (min, max) = (usize::from(spec.min_arity), usize::from(spec.max_arity));
    if (min..=max).contains(&actual) { return Ok(()); }
    let expected = if min == max { min.to_string() } else { format!("{min} to {max}") };
    Err(e003(span, format!("`{}` takes {expected} argument(s), got {actual}", spec.name), "match the signature"))
}

fn builtin_poly(name: &str, rule: PolyRule, ts: &[Ty], sp: &[Span], span: Span) -> Res<Ty> {
    use Geo::*;
    let same_space = |x: &Space, y: &Space| -> Res<()> {
        if x == y { Ok(()) } else { Err(e104(sp[1], format!("`{name}` of values in `{x}` and `{y}`"), "bring both into one space")) }
    };
    let componentwise = || -> Res<Ty> {
        let mut t = Ty::AbstractInt;
        for (x, s) in ts.iter().zip(sp) {
            t = match (&t, x) {
                (_, Ty::Geo(..)) => return Err(e104(*s, format!("`{name}` is componentwise and drops spaces"), "write `.xyz` to drop the space explicitly")),
                (Ty::AbstractInt, x) if num(x) || matches!(x, Ty::VecN(_)) => x.clone(),
                (t, x) if meet(t, x).is_some() => meet(t, x).expect("checked"),
                (Ty::VecN(_), x) if num(x) => t.clone(),
                (t, Ty::VecN(_)) if num(t) => x.clone(),
                _ => return Err(e003(*s, format!("`{name}` of `{t}` and `{x}`"), "use one numeric type")),
            };
        }
        Ok(if t == Ty::AbstractInt { Ty::F32 } else { t })
    };
    match rule {
        PolyRule::Place => match ts {
            [Ty::Geo(Pt, s)] | [Ty::Geo(Pt, s), Ty::F32 | Ty::AbstractInt] => Ok(Ty::Xform(Space::Open, s.clone())),
            _ => Err(e003(span, "placement requires a point and optional yaw", "write place([x,y,z]@World, yaw)")),
        },
        PolyRule::Direction => match ts {
            [Ty::Geo(_, s)] => Ok(Ty::Geo(Dir, s.clone())),
            _ => Err(e003(span, "direction requires a space", "supply a vector in the requested space")),
        },
        PolyRule::FrameAxes => match ts {
            [Ty::Geo(Pt, s), Ty::Geo(_, a), Ty::Geo(_, b), Ty::Geo(_, c)] if s == a && s == b && s == c => Ok(Ty::Frame(s.clone())),
            _ => Err(e104(span, "frame axes occupy different spaces", "use the origin and axes from one space")),
        },
        PolyRule::Componentwise => componentwise(),
        PolyRule::Zero => Ok(match &ts[0] {
            Ty::Geo(_, s) => Ty::Geo(Geo::Vec, s.clone()),
            Ty::AbstractInt => Ty::I32,
            Ty::Void | Ty::Bool | Ty::Xform(..) | Ty::Map(..) | Ty::Row(_) | Ty::Frame(_) | Ty::Table(_) | Ty::Verdict
            | Ty::Struct(_) | Ty::Array(..) | Ty::Id(_) | Ty::Bsdf | Ty::F32 | Ty::U32 | Ty::I32 | Ty::VecN(_) => ts[0].clone(),
        }),
        PolyRule::Displacement => match ts {
            [Ty::Geo(_, s)] => Ok(Ty::Geo(Geo::Vec, s.clone())),
            _ => Err(e003(span, "`loft_vec` takes a point or vector", "internal")),
        },
        PolyRule::Mix => match ts {
            [Ty::Geo(g, x), Ty::Geo(h, y), t] if g == h && num(t) => same_space(x, y).map(|_| ts[0].clone()),
            _ => componentwise(),
        },
        PolyRule::Select => {
            if ts[2] != Ty::Bool { return Err(e003(sp[2], "`select(f, t, cond)` needs a bool", "compare to get a bool")); }
            meet(&ts[0], &ts[1]).ok_or_else(|| e003(span, "`select` arms differ", "give both arms one type"))
        }
        PolyRule::Length => match &ts[0] {
            Ty::VecN(_) | Ty::F32 => Ok(Ty::F32),
            Ty::Geo(g, _) if vec_like(*g) => Ok(Ty::F32),
            Ty::Geo(Pt, s) => Err(e104(sp[0], format!("`length` of a point in `{s}`"), "subtract an origin: `length(p - o)`")),
            other @ (Ty::Void | Ty::Bool | Ty::U32 | Ty::I32 | Ty::AbstractInt | Ty::Geo(..) | Ty::Xform(..) | Ty::Map(..)
            | Ty::Row(_) | Ty::Frame(_) | Ty::Table(_) | Ty::Verdict | Ty::Struct(_) | Ty::Array(..) | Ty::Id(_) | Ty::Bsdf) =>
                Err(e003(sp[0], format!("`length` of `{other}`"), "pass a vector")),
        },
        PolyRule::Distance => match (&ts[0], &ts[1]) {
            (Ty::VecN(n), Ty::VecN(m)) if n == m => Ok(Ty::F32),
            (Ty::Geo(Pt, x), Ty::Geo(Pt, y)) => same_space(x, y).map(|_| Ty::F32),
            _ => Err(e003(span, "`distance` of two points (or two vectors)", "pass two Pt[S]")),
        },
        PolyRule::Dot | PolyRule::Cross => match (&ts[0], &ts[1]) {
            (Ty::VecN(n), Ty::VecN(m)) if n == m => Ok(if rule == PolyRule::Dot { Ty::F32 } else { Ty::VecN(3) }),
            (Ty::Geo(g, x), Ty::Geo(h, y)) if vec_like(*g) && vec_like(*h) =>
                same_space(x, y).map(|_| if rule == PolyRule::Dot { Ty::F32 } else { Ty::Geo(Vec, x.clone()) }),
            (Ty::Geo(g, x), Ty::VecN(3)) | (Ty::VecN(3), Ty::Geo(g, x)) if vec_like(*g) =>
                Ok(if rule == PolyRule::Dot { Ty::F32 } else { Ty::Geo(Vec, x.clone()) }),
            (Ty::Geo(Pt, s), _) | (_, Ty::Geo(Pt, s)) => Err(e104(span, format!("`{name}` of a point in `{s}`"), "subtract an origin to get a Vec")),
            _ => Err(e003(span, format!("`{name}` of `{}` and `{}`", ts[0], ts[1]), "pass two vectors in one space")),
        },
        PolyRule::Normalize => match &ts[0] {
            Ty::VecN(n) => Ok(Ty::VecN(*n)),
            Ty::Geo(Norm, s) => Ok(Ty::Geo(Norm, s.clone())),
            Ty::Geo(g, s) if vec_like(*g) => Ok(Ty::Geo(Dir, s.clone())),
            other @ (Ty::Void | Ty::Bool | Ty::U32 | Ty::I32 | Ty::F32 | Ty::AbstractInt | Ty::Geo(..) | Ty::Xform(..)
            | Ty::Map(..) | Ty::Row(_) | Ty::Frame(_) | Ty::Table(_) | Ty::Verdict | Ty::Struct(_) | Ty::Array(..) | Ty::Id(_) | Ty::Bsdf) =>
                Err(e104(sp[0], format!("`normalize` of `{other}`"), "normalize a Vec")),
        },
        PolyRule::Inverse => match ts {
            [Ty::Xform(a, b)] => Ok(Ty::Xform(b.clone(), a.clone())),
            _ => Err(e003(span, "`inv` takes an Xform", "pass an `Xform[A -> B]`")),
        },
        PolyRule::VectorConstructor(n) => components(ts, n, span).map(|_| Ty::VecN(n)),
        PolyRule::TextureSample | PolyRule::ScanFrame | PolyRule::Unchecked => unreachable!("only value signatures reach builtin_poly"),
    }
}

pub fn check_kernel_argument<'a>(p: &Prog<'a>, types: &mut Vec<Ty>, kernel: &'a KernelDecl, value: &'a Expr, ty: &TyExpr) -> Res<()> {
    let mut ck = Ck::new(p, types);
    ck.comptime = true;
    ck.kernel = Some(kernel);
    ck.scopes.push(HashMap::new());
    let (expected, actual) = (ck.resolve(ty, true)?, ck.expr(value)?);
    ck.assignable(&actual, &expected, value.span)?;
    ck.set(value, expected);
    Ok(())
}

/// Every path through the block ends in `return value` (a tail expression parses as one).
fn always_returns(b: &Block) -> bool {
    b.stmts.last().is_some_and(|s| matches!(s, Stmt::Return(Some(_), _))
        || matches!(s, Stmt::If { then, otherwise: Some(o), .. } if always_returns(then) && always_returns(o)))
}

#[cfg(test)]
#[path = "../tests/support/soundness.rs"]
mod soundness_tests;
