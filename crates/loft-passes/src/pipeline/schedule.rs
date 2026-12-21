use crate::{AuthoredCompute, CompileOptions, GPU_ORDER, Prog, arg, as_v3, authored_compute::{compute_repeat, eval_u64_stage0, lower_trigger}, check, emit, eval::Tables, fail, frame_pass::{FramePass, FusePass, stock_store}, kind_args, named_arg, program::{Orbit, RepeatGroupInfo, StepClock, abi}, schedule_params, shade_schedule, source::Graph};
use emit::{paths::{PathTrace, WorldResources}, shade_tiles::{Lighting, Visibility}};
use loft_eval::{as_f32, stage0};
use loft_ir::{Code, Diag, Res, Span, execution::PassTrigger};
use loft_parse::ast::*;
use std::collections::{BTreeMap, HashSet};

const STOCK_AVAILABLE: [&str; 8] = ["FrameUniform", "InputsBuf", "ParamsBuf", "RowTables", "LutTables", "BodyTables", "StateBuf", "PoseBuf"];

pub(super) struct Schedule<'a> {
    pub(super) decl: &'a ScheduleDecl, pub(super) rows_fns: Vec<&'a FnDecl>, pub(super) camera: Orbit, pub(super) sun: [f32; 3],
    pub(super) lighting: Lighting<'a>, pub(super) sky: &'a str, pub(super) steps: Vec<Step<'a>>, pub(super) drawn: Vec<&'a str>,
    casters: Vec<&'a str>, pub(super) caster_ids: Vec<u32>, pub(super) shadow_size: u32, pub(super) shadow_clock: StepClock,
    pub(super) shadow_trigger: Option<PassTrigger>, pub(super) path: Option<PathTrace>, pub(super) tiled_world: Option<PathTrace>,
    pub(super) path_entry: Option<&'a str>, pub(super) paper: Option<&'a str>, pub(super) compute: AuthoredCompute, pub(super) ids: Vec<u32>,
}

pub(super) enum Step<'a> { Vis, Shadow, Shade, Frame(Box<FramePass<'a>>), Fuse(Box<FusePass<'a>>) }

#[derive(Default)]
struct Draft<'a> {
    camera: Option<Orbit>, sun: Option<[f32; 3]>, light: Option<Lighting<'a>>, steps: Vec<Step<'a>>, drawn: Vec<&'a str>,
    casters: Vec<&'a str>, shadow_size: u32, shadow_clock: StepClock, shadow_trigger: Option<PassTrigger>,
    path: Option<PathTrace>, path_entry: Option<&'a str>, paper: Option<&'a str>,
}

pub(super) fn resolve<'a>(p: &Prog<'a>, modules: &'a [Module], types: &mut Vec<Ty>, src: &Graph, opts: &CompileOptions<'_>) -> Res<Schedule<'a>> {
    let CompileOptions { overrides, features, aov, .. } = *opts;
    let sched = p.schedule.ok_or_else(|| Diag::new(Code::E520, Span::NONE, "the program has no `schedule`", "add `schedule Main { ... }` to the scene"))?;
    let mut rows_fns: Vec<&FnDecl> = modules.iter().flat_map(|m| &m.items).filter_map(|item| if let Item::Build(f) = item { Some(f) } else { None }).collect();
    let (mut draft, mut compute) = (Draft::default(), AuthoredCompute { standalone: src.compute_only(), ..AuthoredCompute::default() });
    let entry_passes = || sched.passes.iter().filter(|pass| pass.scheduled_from().file == src.entry());
    let has_graph_res = |pass: &PassDecl| {
        let single = |pd: &PassDecl| pd.fuse.is_some()
            || pd.resources.as_ref().is_some_and(|r| FramePass::draws(r) || r.reads.iter().chain(&r.writes).any(|n| p.targets.contains_key(n.name.as_str())));
        single(pass) || pass.repeat.as_ref().is_some_and(|rep| rep.passes.iter().any(single))
    };
    let explicit_graph = entry_passes().any(has_graph_res) && !entry_passes().any(|pass| pass.resources.is_none() && pass.repeat.is_none() && matches!(pass.verb.name.as_str(), "render_bundle" | "shade_tiles" | "screen_pass" | "woodblock" | "realtime"));
    let screen_only = sched.implicit && entry_passes().any(|pass| pass.verb.name == "screen_pass") && !p.kinds.values().any(|k| !k.queries.is_empty() || k.name.name == "Mesh");
    let entry_only = compute.standalone || screen_only || explicit_graph;
    let passes = || sched.passes.iter().filter(|pd| !entry_only || pd.scheduled_from().file == src.entry());
    let (has_shadow, mut emitted_passes, mut compute_rows, mut labels, mut path_position, mut next_repeat) = (passes().any(|p| p.verb.name == "find_shadow_map"), HashSet::new(), BTreeMap::new(), HashSet::new(), None, 0u32);
    let mut available: HashSet<&'a str> = STOCK_AVAILABLE.into_iter().chain(p.bakes.keys().copied()).chain(p.targets.iter().filter_map(|(&n, t)| t.persistent.then_some(n))).collect();
    if let Some(&name) = p.targets.keys().find(|&&n| stock_store(n) || STOCK_AVAILABLE.contains(&n) || p.bakes.contains_key(n) || matches!(n, "Drawables" | "Casters")) {
        return fail(Code::E011, sched.name.span, format!("`{name}` is a stock frame store"), "choose a distinct target name");
    }
    let register_frame = |frame: FramePass<'a>, label_ident: &'a Ident, available: &mut HashSet<&'a str>, labels: &mut HashSet<&'a str>, compute: &mut AuthoredCompute, draft: &mut Draft<'a>| -> Res<()> {
        check_reads(available, frame.reads.iter().map(|&r| (r, label_ident.span)))?;
        if !labels.insert(label_ident.name.as_str()) || compute.truth.contains_key(&label_ident.name) || p.kinds.contains_key(label_ident.name.as_str()) {
            return fail(Code::E505, label_ident.span, format!("duplicate render pass {}", label_ident.name), "give each frame pass its own label and schedule one producer per renderer resource");
        }
        for &id in frame.writes.iter().filter_map(|name| compute.tables.get(*name)) { compute.producers.entry(id).or_insert(label_ident.span); compute.determinism.insert(id, Determinism::NonDet); }
        available.extend(frame.writes.iter().copied());
        draft.steps.push(Step::Frame(Box::new(frame)));
        Ok(())
    };
    for pd in passes() {
        if let Some(rep) = &pd.repeat {
            let all_custom = !rep.passes.is_empty() && rep.passes.iter().all(|c| c.resources.as_ref().is_some_and(|r| !FramePass::draws(r) && r.reads.iter().chain(&r.writes).all(|n| compute_rows.contains_key(n.name.as_str()) || p.bakes.contains_key(n.name.as_str()))));
            if all_custom {
                if let Some(cond) = &rep.cond && !available.contains(cond.table.name.as_str()) { return fail(Code::E505, cond.table.span, format!("{} read before it was written", cond.table.name), "schedule its producer before this repeat loop"); }
                for child in &rep.passes {
                    if labels.contains(child.label.name.as_str()) { return fail(Code::E505, child.label.span, format!("duplicate pass {}", child.label.name), "give each pass its own label"); }
                    if let Some(r) = &child.resources { check_reads(&available, r.reads.iter().map(|n| (n.name.as_str(), n.span)))?; available.extend(r.writes.iter().map(|n| n.name.as_str())); }
                }
                compute.lower_repeat(p, types, src, overrides, pd, rep, &compute_rows, features)?;
                compute.positions.resize(compute.bundle.passes.len(), if path_position.is_some() { 1 } else { draft.steps.len() });
                continue;
            }
            let max_iters = compute_repeat(p, types, overrides, &rep.count)?;
            let cond = rep.cond.as_ref().map(|c| -> Res<_> {
                if !available.contains(c.table.name.as_str()) { return fail(Code::E505, c.table.span, format!("{} read before it was written", c.table.name), "schedule its producer before this repeat loop"); }
                let off = u32::try_from(eval_u64_stage0(p, types, overrides, &c.offset, "repeat condition offset")?).map_err(|_| Diag::new(Code::E602, c.offset.span, "repeat condition offset exceeds u32", "use a smaller byte offset"))?;
                Ok((c.table.name.clone(), off))
            }).transpose()?;
            let (trigger, dirty_tables) = pd.effective_trigger().map(|t| lower_trigger(p, types, overrides, &t, &compute.tables)).transpose()?.map_or((None, Vec::new()), |(t, d)| (Some(t), d));
            let info = RepeatGroupInfo { id: next_repeat, max_iters, cond, trigger, dirty_tables };
            next_repeat += 1;
            for child in &rep.passes {
                let resources = child.resources.as_ref().ok_or_else(|| Diag::new(Code::E520, child.label.span, "repeat body requires pass declarations with reads/writes", "write pass label reads [...] writes [...] { ... }"))?;
                let mut frame = FramePass::classify(p, types, src, overrides, child, resources, &compute)?.ok_or_else(|| Diag::new(Code::E520, child.label.span, format!("pass `{}` in frame repeat cannot mix standalone compute and frame targets", child.label.name), "use consistent frame passes or compute passes in one repeat block"))?;
                frame.repeat_group = Some(info.clone());
                register_frame(frame, &child.label, &mut available, &mut labels, &mut compute, &mut draft)?;
            }
            continue;
        }
        if let Some(fuse) = &pd.fuse {
            if opts.det_only && !pd.is_det() { return fail(Code::E504, pd.label.span, format!("fuse pass `{}` is marked nondet, which is disallowed under --det-only", pd.label.name), "remove `nondet` or build without --det-only"); }
            let fp = FusePass::classify(p, types, src, overrides, pd, fuse, &compute, features)?;
            check_reads(&available, fp.external_reads.iter().map(|r| (r.as_str(), pd.label.span)))?;
            if !labels.insert(pd.label.name.as_str()) || compute.truth.contains_key(&pd.label.name) || p.kinds.contains_key(pd.label.name.as_str()) {
                return fail(Code::E505, pd.label.span, format!("duplicate render pass {}", pd.label.name), "give each frame pass its own label and schedule one producer per renderer resource");
            }
            for w in &fp.external_writes {
                let key: &'a str = if let Some((&k, _)) = p.targets.get_key_value(w.as_str()) { k } else if w == "Swapchain" { "Swapchain" } else if w == "ColorHdr" { "ColorHdr" } else { continue };
                available.insert(key);
            }
            draft.steps.push(Step::Fuse(Box::new(fp)));
            continue;
        }
        if let Some(resources) = &pd.resources {
            if opts.det_only && !pd.is_det() && resources.tiers.is_empty() { return fail(Code::E504, pd.label.span, format!("pass `{}` is marked nondet, which is disallowed under --det-only", pd.label.name), "remove `nondet` or build without --det-only"); }
            let custom = resources.reads.iter().chain(&resources.writes).all(|r| compute_rows.contains_key(r.name.as_str()) || p.bakes.contains_key(r.name.as_str()));
            if (!custom || FramePass::draws(resources)) && let Some(frame) = FramePass::classify(p, types, src, overrides, pd, resources, &compute)? {
                register_frame(frame, &pd.label, &mut available, &mut labels, &mut compute, &mut draft)?;
                continue;
            }
            if labels.contains(pd.label.name.as_str()) { return fail(Code::E505, pd.label.span, format!("duplicate pass {}", pd.label.name), "give each pass its own label"); }
            check_reads(&available, resources.reads.iter().map(|r| (r.name.as_str(), r.span)))?;
            compute.lower(p, types, src, overrides, (pd, resources, &compute_rows), features)?;
            compute.positions.resize(compute.bundle.passes.len(), if path_position.is_some() { 1 } else { draft.steps.len() });
            available.extend(resources.writes.iter().map(|r| r.name.as_str()));
            continue;
        }
        let verb = pd.verb.name.as_str();
        if GPU_ORDER.contains(&verb) && !emitted_passes.insert(verb) { return fail(Code::E505, pd.verb.span, format!("duplicate render pass {verb}"), "schedule one producer per renderer resource"); }
        match verb {
            "texture" | "sampler" => {
                let (name, input) = crate::frame_pass::Input::parse(pd)?;
                if stock_store(name) || p.targets.contains_key(name) || p.kinds.contains_key(name) || !available.insert(name) {
                    return fail(Code::E011, pd.label.span, format!("duplicate frame resource {name}"), "choose a distinct input name");
                }
                compute.inputs.insert(name.to_owned(), input);
            }
            "table" => {
                let (name, row) = compute.declare_table(p, types, src, overrides, pd)?;
                if p.targets.contains_key(name) || compute.inputs.contains_key(name) { return fail(Code::E011, pd.label.span, format!("`{name}` already names a frame resource"), "choose a distinct table name"); }
                compute_rows.insert(name, row);
                available.insert(name);
            }
            v if p.fns.get(v).is_some_and(|f| f.comptime) => {
                if !pd.args.is_empty() || !p.fns[v].params.is_empty() { return fail(Code::E405, pd.verb.span, "a rows pass calls a `comptime fn` with no arguments", "read stage-0 constants inside the fn"); }
                rows_fns.push(p.fns[v]);
            }
            _ => draft.lower_pass(p, modules, types, overrides, pd, &compute.tables)?,
        }
        if verb == "screen_pass" { path_position = Some(compute.positions.len()); }
        let (reads, writes) = renderer_effects(verb, has_shadow);
        check_reads(&available, reads.iter().map(|&r| (r, pd.verb.span)))?;
        available.extend(writes);
    }
    let Draft { camera, sun, light, steps, drawn, casters, shadow_size, shadow_clock, shadow_trigger, path, path_entry, paper } = draft;
    let generic_frame = !steps.is_empty() && steps.iter().all(|s| matches!(s, Step::Frame(_) | Step::Fuse(_)));
    if let Some(pos) = path_position { compute.positions[..pos].fill(0); }
    let camera = match camera {
        Some(c) => c,
        None if compute.standalone || generic_frame => Orbit { at: [0.0; 3], radius: 4.0, height: 0.5, period: 24.0, fov: 40_f32.to_radians(), fixed_eye: None },
        None => return fail(Code::E520, sched.name.span, "no camera", "add `orbit(at: ..., radius: ..., height: ..., period: ..., fov: ...)`"),
    };
    let (sky, world_lighting) = (steps.iter().find_map(|s| if let Step::Frame(f) = s { f.sky(p) } else { None }), matches!(light, Some(Lighting::World { .. })));
    let (lighting, sky, sun) = match (light, sky, sun) {
        (Some(l), Some(sky), Some(sun)) => (l, sky, sun),
        (l, _, sun) if path.is_some() || compute.standalone || generic_frame => (l.unwrap_or(Lighting::World { callback: "", visibility: Visibility::Center }), "", sun.unwrap_or([0.5, 0.75, 0.35])),
        _ => return fail(Code::E520, sched.name.span, "incomplete raster schedule", "schedule shade_tiles and a tonemap pass"),
    };
    if world_lighting && path.is_some() || matches!(lighting, Lighting::World { visibility: Visibility::SubpixelEdges | Visibility::Coverage, .. } | Lighting::Bsdf(_, Visibility::Coverage)) && paper.is_some() {
        return fail(Code::E520, sched.name.span, "conflicting raster and presentation recipes", "use one shade and film recipe for the raster schedule");
    }
    let tiled_world = (world_lighting && aov == emit::Aov::Beauty).then(|| PathTrace { integrator: emit::paths::Integrator::Reference, bounces: 0, lens: [0.0, 1.0], lamps: vec![], worlds: vec![], media: vec![] });
    Ok(Schedule { decl: sched, rows_fns, camera, sun, lighting, sky, steps, drawn, casters, shadow_size, shadow_clock, shadow_trigger, path, tiled_world, path_entry, paper, compute, ids: vec![], caster_ids: vec![] })
}

impl<'a> Draft<'a> {
    fn lower_pass(&mut self, p: &Prog<'a>, modules: &'a [Module], types: &mut Vec<Ty>, overrides: &[(String, f64)], pd: &'a PassDecl, tables: &BTreeMap<String, loft_ir::TableId>) -> Res<()> {
        match pd.verb.name.as_str() {
            "run_laws" | "check" => {}
            "orbit" => self.camera = Some(orbit(p, types, overrides, pd)?),
            "use_camera" => self.camera = Some(named_camera(p, modules, types, overrides, pd)?),
            "render_bundle" => {
                if !matches!(pd.args.first().map(|a| &a.value.kind), Some(ExprKind::Name(n)) if n == "Vis64") { return fail(Code::E405, pd.verb.span, "the bundle draws into `Vis64` only", "write `render_bundle(Vis64) { draw_indirect(K); }`"); }
                for (call, args) in &pd.body {
                    if call.name != "draw_indirect" { return fail(Code::E520, call.span, format!("`{}` in a render bundle", call.name), "write `draw_indirect(Kind, ...)`"); }
                    self.drawn.extend(kind_args(p, args.iter().map(|a| &a.value))?);
                }
                self.steps.push(Step::Vis);
            }
            "find_shadow_map" => {
                self.casters = kind_args(p, pd.args.iter().filter(|a| a.name.is_none()).map(|a| &a.value))?;
                self.shadow_size = eval_f32(p, types, overrides, arg(pd, "size")?)? as u32;
                if !(64..=8192).contains(&self.shadow_size) { return fail(Code::E520, pd.verb.span, "a shadow map needs a size of 64 to 8192 texels", "write `find_shadow_map(Kind, ..., size: 1024u)`"); }
                self.shadow_clock = shadow_clock(pd, &self.casters)?;
                if let Some(trig) = pd.effective_trigger() { self.shadow_trigger = Some(lower_trigger(p, types, overrides, &trig, tables)?.0); }
                self.steps.push(Step::Shadow);
            }
            "shade_tiles" => { self.light = Some(shade_schedule::lighting(p, types, pd)?); self.sun = Some(eval_v3(p, types, overrides, arg(pd, "sun")?)?); self.steps.push(Step::Shade); }
            "screen_pass" => {
                let (entry, path) = screen_pass(p, types, overrides, pd)?;
                self.path_entry = Some(entry);
                if self.path.replace(path).is_some() { return fail(Code::E505, pd.verb.span, "duplicate path pass", "schedule one path integrator"); }
            }
            "outline_and_paper" => self.paper = Some(p.linked(pd.verb.span, "paper_grain")?),
            other => return fail(Code::E520, pd.verb.span, format!("unknown pass `{other}`"), format!("passes: a `comptime fn` (rows), orbit, {}", GPU_ORDER.join(", "))),
        }
        Ok(())
    }
}

fn check_reads<'a>(available: &HashSet<&str>, mut reads: impl Iterator<Item = (&'a str, Span)>) -> Res<()> {
    if let Some((name, span)) = reads.find(|(name, _)| !available.contains(name)) { return fail(Code::E505, span, format!("{name} read before it was written"), "schedule its producer before this pass"); }
    Ok(())
}

fn renderer_effects(verb: &str, has_shadow: bool) -> (&'static [&'static str], &'static [&'static str]) {
    match verb {
        "orbit" | "use_camera" => (&["FrameUniform"], &["CameraSlot"]), "run_laws" => (&["StateBuf", "RowTables"], &["PoseBuf"]),
        "check" => (&["RowTables", "PoseBuf"], &["VerdictBuf"]), "render_bundle" => (&["IndirectBuf"], &["Vis64", "DepthBuf"]),
        "find_shadow_map" => (&["IndirectBuf"], &["ShadowMap"]), "outline_and_paper" => (&["ColorHdr", "Vis64"], &["ColorHdr"]),
        "shade_tiles" if has_shadow => (&["Vis64", "DepthBuf", "TileLists", "ShadowMap"], &["ColorHdr"]),
        "shade_tiles" => (&["Vis64", "DepthBuf", "TileLists"], &["ColorHdr"]), "screen_pass" => (&["CameraSlot"], &["ColorHdr"]),
        _ => (&[], &[]),
    }
}

fn shadow_clock(pd: &PassDecl, casters: &[&str]) -> Res<StepClock> {
    match &pd.clock {
        None => Ok(StepClock::Dirty), Some(BakeClock::Load) => Ok(StepClock::Load),
        Some(BakeClock::Dirty(names)) => {
            if let Some(n) = names.iter().find(|n| n.name != "Casters" && !casters.contains(&n.name.as_str())) {
                return fail(Code::E520, n.span, format!("the shadow map is dirty when its casters move; `{}` is not one", n.name), "write `on dirty(Casters)` or name caster kinds");
            }
            Ok(StepClock::Dirty)
        }
    }
}

fn eval_f32(p: &Prog<'_>, types: &mut Vec<Ty>, overrides: &[(String, f64)], e: &Expr) -> Res<f32> { as_f32(stage0(p, types, e, overrides)?, e.span) }
fn eval_v3(p: &Prog<'_>, types: &mut Vec<Ty>, overrides: &[(String, f64)], e: &Expr) -> Res<[f32; 3]> { as_v3(&stage0(p, types, e, overrides)?, e.span) }

fn orbit(p: &Prog<'_>, types: &mut Vec<Ty>, overrides: &[(String, f64)], pd: &PassDecl) -> Res<Orbit> {
    let opt = |n, default, types: &mut Vec<Ty>| named_arg(pd, n).map_or(Ok(default), |e| eval_f32(p, types, overrides, e));
    Ok(Orbit { at: eval_v3(p, types, overrides, arg(pd, "at")?)?, radius: eval_f32(p, types, overrides, arg(pd, "radius")?)?, height: opt("height", 0.5, types)?, period: opt("period", 24.0, types)?, fov: eval_f32(p, types, overrides, arg(pd, "fov")?)?, fixed_eye: None })
}

fn named_camera(p: &Prog<'_>, modules: &[Module], types: &mut Vec<Ty>, overrides: &[(String, f64)], pd: &PassDecl) -> Res<Orbit> {
    let [Arg { value: Expr { kind: ExprKind::Name(name), .. }, .. }] = pd.args.as_slice() else { return fail(Code::E520, pd.verb.span, "use_camera needs a declared camera", "write use_camera(CameraName)"); };
    let fields = &modules.iter().flat_map(|m| &m.items).find_map(|it| if let Item::Camera(c) = it && c.name.name == *name { Some(c) } else { None }).ok_or_else(|| Diag::new(Code::E520, pd.verb.span, format!("unknown camera {name}"), "declare the camera at module scope"))?.fields;
    let find = |names: &[&str]| fields.iter().find(|(n, _)| names.contains(&n.name.as_str())).map(|(_, e)| e);
    let field = |names: &[&str]| find(names).ok_or_else(|| Diag::new(Code::E520, pd.verb.span, format!("camera needs {}", names[0]), "supply the camera field"));
    let (at, fov) = (eval_v3(p, types, overrides, field(&["at", "target"])?)?, eval_f32(p, types, overrides, field(&["fov"])?)?);
    Ok(match find(&["eye"]) {
        Some(e) => Orbit { at, fov, fixed_eye: Some(eval_v3(p, types, overrides, e)?), radius: 0.0, height: 0.0, period: 1.0 },
        None => Orbit { at, fov, fixed_eye: None, radius: eval_f32(p, types, overrides, field(&["radius"])?)?, height: find(&["height"]).map_or(Ok(0.5), |e| eval_f32(p, types, overrides, e))?, period: find(&["period"]).map_or(Ok(24.0), |e| eval_f32(p, types, overrides, e))? },
    })
}

fn screen_pass<'a>(p: &Prog<'a>, types: &mut Vec<Ty>, overrides: &[(String, f64)], pd: &'a PassDecl) -> Res<(&'a str, PathTrace)> {
    let Some(ExprKind::Name(entry)) = pd.args.first().map(|a| &a.value.kind) else { return fail(Code::E405, pd.verb.span, "screen pass needs a path function", "name a fn with signature (v3, v3, u, u) -> rgb"); };
    let f = p.fns.get(entry.as_str()).ok_or_else(|| Diag::new(Code::E011, pd.args[0].value.span, format!("unknown path function {entry}"), "name a declared fn"))?;
    let (checker, rgb) = (check::Ck::new(p, types), Some(Ty::VecN(3)));
    if schedule_params(&checker, f)? != [rgb.clone(), rgb.clone(), Some(Ty::U32), Some(Ty::U32)] || f.ret.as_ref().map(|ty| checker.resolve(ty, true)).transpose()? != rgb {
        return fail(Code::E003, pd.args[0].value.span, "invalid path function signature", "write fn sample(origin: v3, direction: v3, seed: u, bounces: u) -> rgb");
    }
    let integrator = match named_arg(pd, "spectral").map(|e| &e.kind) {
        Some(ExprKind::Bool(true)) => emit::paths::Integrator::Spectral, Some(ExprKind::Bool(false)) | None => emit::paths::Integrator::Reference,
        Some(_) => return fail(Code::E003, pd.verb.span, "spectral requires a boolean", "use spectral: true or omit the option"),
    };
    let e = arg(pd, "bounces")?;
    let bounces = eval_f32(p, types, overrides, e)?;
    if bounces.fract() != 0.0 || !(0.0..=64.0).contains(&bounces) { return fail(Code::E602, e.span, "invalid path bounce count", "use an integer from 0 to 64"); }
    let opt = |n, default, types: &mut Vec<Ty>| named_arg(pd, n).map_or(Ok(default), |e| eval_f32(p, types, overrides, e));
    let (radius, focus) = (opt("lens_radius", 0.0, types)?, opt("focus", 1.0, types)?);
    if !radius.is_finite() || radius < 0.0 || !focus.is_finite() || focus <= 0.0 { return fail(Code::E602, pd.verb.span, "invalid thin lens", "use a nonnegative lens radius and positive focus distance"); }
    Ok((entry, PathTrace { integrator, bounces: bounces as u32, lens: [radius, focus], lamps: vec![], worlds: vec![], media: vec![] }))
}

impl Schedule<'_> {
    pub(super) fn select_drawables(&mut self, p: &Prog<'_>, tables: &Tables) -> Res<()> {
        let Self { decl: sched, drawn, casters, shadow_size, steps, path, tiled_world, compute, .. } = self;
        let populated = |k: &&str| !tables[p.kind_index(k)].is_empty();
        fn sorted_dup<'s>(list: &[&'s str]) -> (Vec<&'s str>, bool) { let mut v = list.to_vec(); v.sort_unstable(); let dup = v.windows(2).any(|w| w[0] == w[1]); (v, dup) }
        drawn.retain(populated);
        casters.retain(populated);
        if sorted_dup(casters).1 { return fail(Code::E520, sched.name.span, format!("the shadow map lists {casters:?}"), "cast each kind's shadow once"); }
        if casters.is_empty() {
            *shadow_size = 0;
            if let Some(shadow) = steps.iter().position(|s| matches!(s, Step::Shadow)) {
                steps.remove(shadow);
                if path.is_none() { for pos in &mut compute.positions { if *pos > shadow { *pos -= 1; } } }
            }
        }
        let (b, dup) = sorted_dup(drawn);
        if dup || drawn.len() > abi::MAX_KINDS { return fail(Code::E520, sched.name.span, format!("the bundle draws {drawn:?}"), "draw each drawable kind once (up to 32)"); }
        for frame in steps.iter_mut().filter_map(|s| if let Step::Frame(f) = s && f.reads_kinds { Some(f) } else { None }) {
            frame.kinds.retain(populated);
            if sorted_dup(&frame.kinds).0 != b { return fail(Code::E520, frame.decl.label.span, format!("cull lists {:?} but the bundle draws {drawn:?}", frame.kinds), "cull each drawable kind once (up to 32)"); }
        }
        let ids: Vec<u32> = (0..drawn.len() as u32).collect();
        for &c in casters.iter() { if !drawn.contains(&c) { drawn.push(c); } }
        if drawn.len() > abi::MAX_KINDS { return fail(Code::E520, sched.name.span, "too many primary and shadow kinds", "use up to 32 kinds"); }
        if let Some(path) = path.as_mut().or(tiled_world.as_mut()) {
            path.worlds.push(WorldResources { kinds: (0..drawn.len() as u32).collect(), media: true });
            for members in p.worlds.values() {
                path.worlds.push(WorldResources { kinds: members.iter().filter_map(|m| drawn.iter().position(|k| *k == m.name).map(|k| k as u32)).collect(), media: members.iter().any(|m| m.name == "FieldMedium") });
            }
        }
        self.caster_ids = casters.iter().map(|c| drawn.iter().position(|d| d == c).map(|i| i as u32).ok_or_else(|| Diag::new(Code::E520, sched.name.span, format!("shadow caster `{c}` is not drawn"), "cast shadows from drawn kinds"))).collect::<Res<_>>()?;
        self.ids = ids;
        Ok(())
    }
}
