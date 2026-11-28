use super::{SceneInputs, Timings, schedule::{Schedule, Step}, stage0::Stage0Scene};
use crate::{
    CompileOptions, Prog, bake_tex, emit,
    frame_pass::Facts,
    program::{Dispatch, DispatchRows, KindTable, Pass, ShaderModule, abi},
    shader::naga_module,
};
use emit::shade_tiles::{Lighting, Visibility};
use loft_eval::eval::{RowVal, Tables};
use loft_ir::{Code, Diag, Res};
use loft_parse::ast::*;
use std::collections::BTreeMap;

pub(super) struct LoweredPasses {
    pub(super) bakes: Vec<bake_tex::Bake>,
    pub(super) dispatches: Vec<Dispatch>,
    pub(super) modules: Vec<ShaderModule>,
    pub(super) passes: Vec<Pass>,
}

pub(super) fn lower(
    p: &Prog<'_>, types: &[Ty], input: &SceneInputs<'_, '_>,
    schedule: &mut Schedule<'_>, scene: &mut Stage0Scene, timings: &mut Timings,
) -> Res<LoweredPasses> {
    let SceneInputs { modules, src, opts, .. } = *input;
    let CompileOptions { aov, features, .. } = opts;
    let lighting = schedule.lighting;
    let world_shading = matches!(lighting, Lighting::World { .. });
    let split_ao = schedule.paper.is_some() && !world_shading;
    let fixed = fixed_parameters(p, &scene.tables)?;
    let (mut kind_modules, mut tiled) = (Vec::with_capacity(scene.kinds.len()), vec![]);
    for (module, ((name, kt), guard)) in schedule.drawn.iter().zip(&scene.kinds).zip(&scene.guard_table).enumerate() {
        if emit::tile_form(p, p.kinds[*name], kt.draw, aov, src) { tiled.push(module as u32); }
        kind_modules.push(emit::emit_kind_module(
            emit::Emitter::for_scene(p, types, &scene.lut_refs, &fixed), p.kinds[*name], lighting, kt.draw,
            (aov, split_ao), guard.map(|base| (base, loft_eval::guard::EYE_REACH)), src,
        )?);
    }
    scene.segments.retain(|m, _| tiled.contains(m));
    for (i, name) in schedule.drawn.iter().enumerate() {
        let k = p.kinds[*name];
        let mut reads = vec![];
        for read in emit::kind_reads(p, k) {
            let idx = schedule.drawn.iter().position(|d| *d == read).ok_or_else(|| Diag::new(Code::E405, k.name.span,
                format!("`{}` reads rows of `{read}`, which is not drawn", k.name.name), format!("draw `{read}`, or copy the column into `{}`", k.name.name)))?;
            if world_shading || schedule.path.is_some() {
                return Err(Diag::new(Code::E405, k.name.span, format!("`{}` reads another kind's rows under World shading", k.name.name),
                    "shade with a BSDF light (`shade_tiles(Vis64, light: ...)`), or copy the column into the kind"));
            }
            reads.push(idx as u32);
        }
        scene.kinds[i].reads = reads;
    }
    let (visibility, sources) = lower_world(p, types, &opts, schedule, scene, &kind_modules, &fixed)?;
    let mut texts: Vec<_> = schedule.drawn.iter().map(|n| n.to_string()).zip(sources).collect();
    let dispatches = lower_dispatches(p, types, &opts, schedule, scene, &fixed, &mut texts)?;
    let Schedule { path, steps, shadow_size, path_entry, paper, ids, caster_ids, .. } = schedule;
    let Stage0Scene { kinds, lut_refs, .. } = scene;
    let first_frame = texts.len();
    if let Some(path) = path.as_ref() {
        *shadow_size = 0;
        let em = emit::Emitter::for_scene(p, types, lut_refs, &fixed);
        texts.push(("present".into(), emit::paths::module(em, kinds, &kind_modules, path, path_entry.expect("checked path entry"))?));
    } else {
        let facts = Facts { drawn: ids.len() as u32, edges: visibility, aov, paper: *paper };
        for step in steps.iter() {
            if let Step::Frame(frame) = step {
                texts.push((frame.decl.label.name.clone(), frame.module(p, types, src, &facts)?));
            }
        }
    }
    drop(kind_modules);
    let mut bakes = Vec::new();
    let mut bake_modules = Vec::new();
    for item in modules.iter().flat_map(|m| &m.items) {
        if let Item::Bake(decl) = item {
            let (bake, module) = bake_tex::bake_shader(p, types, decl, texts.len() + bake_modules.len(), Some(src))?;
            bake_modules.push(module);
            bakes.push(bake);
        }
    }
    timings.lap("emit");
    if texts.iter().any(|(_, w)| w.contains("loft_ggx_energy(")
        && (w.contains("var<storage, read> luts:") || w.contains("var<storage, read> world_luts:")))
    {
        scene.lut_words.extend(crate::bsdf::energy_words());
    }
    let mut shader_modules = texts.into_iter().map(|(n, w)| {
        let mut m = naga_module(&n, w, src, features)?;
        if let Some(k) = p.kinds.get(n.as_str()) {
            let (file, line, col, _, _) = src.locate(k.name.span);
            m.span = Some((file, line, col));
        }
        Ok(m)
    }).collect::<Res<Vec<_>>>()?;
    shader_modules.extend(bake_modules);
    timings.lap("naga");
    // Frame templates were emitted in schedule order, before the bake modules.
    let mut frame_modules = shader_modules.iter().enumerate().skip(first_frame);
    let passes = if path.is_some() { vec![Pass::Path(first_frame)] } else {
        steps.iter().map(|step| Ok(match step {
            Step::Vis => Pass::Vis(ids.clone()),
            Step::Shadow => Pass::Shadow(caster_ids.clone()),
            Step::Shade => Pass::Shade(ids.clone()),
            Step::Frame(frame) => {
                let (index, module) = frame_modules.next().expect("emitted frame module");
                Pass::Authored(frame.lowered(module, index)?)
            }
        })).collect::<Res<_>>()?
    };
    Ok(LoweredPasses { bakes, dispatches, modules: shader_modules, passes })
}

fn lower_world(
    p: &Prog<'_>, types: &[Ty], opts: &CompileOptions<'_>, schedule: &mut Schedule<'_>,
    scene: &mut Stage0Scene, kind_modules: &[emit::KindModule], fixed: &BTreeMap<(String, String), String>,
) -> Res<(Visibility, Vec<String>)> {
    let Schedule { lighting, tiled_world, drawn, ids, sky, decl: sched, .. } = schedule;
    let Stage0Scene { kinds, instances, lut_words, lut_refs, .. } = scene;
    if let (Lighting::World { callback, visibility }, Some(world)) = (*lighting, tiled_world.as_mut()) {
        if sched.passes.iter().any(|pass| pass.verb.name == "run_laws") && opts.samples.is_empty() {
            return Err(Diag::new(Code::E405, sched.name.span, "tiled World queries need a geometry snapshot",
                "snapshot motion before shading with World queries"));
        }
        let primary_world = if drawn.len() == ids.len() { 0 } else {
            let idx = world.worlds.len() as u32;
            world.worlds.push(emit::paths::WorldResources { kinds: ids.clone(), media: false });
            idx
        };
        loft_eval::bvh::pack_world(kinds, instances, world, lut_words)?;
        let wgsl = emit::shade_tiles::world_source(p, types, kinds, kind_modules, fixed, p.fns[callback].name.span)?;
        let sources = kind_modules.iter().map(|k|
            emit::shade_tiles::module(emit::Emitter::new(p, types), lut_refs, k, &wgsl, (callback, sky), visibility, primary_world)).collect();
        return Ok((visibility, sources));
    }
    let vis = if matches!(lighting, Lighting::Bsdf(_, Visibility::Coverage)) && opts.aov == emit::Aov::Beauty { Visibility::Coverage } else { Visibility::Center };
    Ok((vis, kind_modules.iter().map(|k| k.source(p)).collect()))
}

fn fixed_parameters(p: &Prog<'_>, tables: &Tables) -> Res<BTreeMap<(String, String), String>> {
    let mut fixed = BTreeMap::new();
    for &name in &p.kind_order {
        let (kind, rows) = (p.kinds[name], &tables[p.kind_index(name)]);
        for prm in &kind.params {
            let col = kind.row.iter().position(|f| f.name.name == prm.name.name).expect("parsed: a parameter is a column");
            let mut values = vec![];
            for row in rows {
                let (lit, num) = match &row[col] {
                    RowVal::U(v) => (format!("{v}u"), f64::from(*v)),
                    RowVal::I(v) => (format!("{v}i"), f64::from(*v)),
                    RowVal::B(v) => (v.to_string(), 0.0),
                    other @ (RowVal::F(_) | RowVal::V(_) | RowVal::X(_)) => unreachable!("checked: a kind parameter is bool or an integer, not {other:?}"),
                };
                if let Some((ExprKind::Num { value: lo, .. }, ExprKind::Num { value: hi, .. })) =
                    prm.range.as_ref().map(|(lo, hi)| (&lo.kind, &hi.kind)) && !(*lo..*hi).contains(&num)
                {
                    return Err(Diag::new(Code::E602, prm.span, format!("kind parameter `{}` = {num} lies outside {lo}..{hi}", prm.name.name),
                        "emit a value in the parameter's domain (the upper bound is excluded)"));
                }
                if !values.contains(&lit) { values.push(lit); }
            }
            match values.as_slice() {
                [] => {}
                [one] => { fixed.insert((name.to_string(), prm.name.name.clone()), one.clone()); }
                many => return Err(Diag::new(Code::E402, prm.span,
                    format!("kind parameter `{}` takes {} values in this scene ({})", prm.name.name, many.len(), many.join(", ")),
                    format!("a scene compiles one variant per kind: emit one value, or move `{}` into the column list", prm.name.name))),
            }
        }
    }
    Ok(fixed)
}

/// Rows read rows (DESIGN §5.3): order lockstep readers/writers consistently or reject with E505.
fn order_reads(schedule: &[crate::check::Scheduled<'_>], kinds: &[KindTable], dispatches: &mut [Dispatch]) -> Res<()> {
    if dispatches.iter().all(|d| d.reads.is_empty()) { return Ok(()); }
    let steps: Vec<_> = schedule.iter().filter_map(|s| Some((s.target?.name.as_str(), s.f, s.law.is_some()))).collect();
    let position = |kind: &str| steps.iter().position(|s| s.0 == kind);
    let mut lockstep = std::collections::BTreeSet::new();
    for (r, &(kind, f, _)) in steps.iter().enumerate() {
        for prm in &f.params {
            let Some(TyExpr::Table(read)) = &prm.ty else { continue };
            let read = read.name.as_str();
            if read == kind { lockstep.insert(kind); continue; }
            let laws = || steps.iter().enumerate().filter_map(|(i, s)| (s.0 == read && s.2).then_some(i));
            let Some(first) = laws().next() else { continue };
            lockstep.extend([kind, read]);
            let before = first < r;
            if before != (position(read) < position(kind)) || (before && laws().any(|w| w > r)) {
                return Err(Diag::new(Code::E505, f.name.span,
                    format!("`{}` reads `{read}`, whose laws are scheduled on both sides of it or of `{kind}`'s first law", f.name.name),
                    format!("schedule every law that writes `{read}` together, all before or all after the laws of `{kind}`")));
            }
        }
    }
    let slots: Vec<_> = dispatches.iter().enumerate().filter_map(|(i, d)| {
        lockstep.contains(d.input.view(kinds).expect("validated dispatch rows").0).then_some(i)
    }).collect();
    let mut sorted = slots.clone();
    sorted.sort_by_key(|&i| position(dispatches[i].input.view(kinds).expect("validated dispatch rows").0));
    let mut dsts: Vec<_> = (0..dispatches.len()).collect();
    for (&src, dst) in sorted.iter().zip(slots) { dispatches[src].lockstep = true; dsts[src] = dst; }
    for i in 0..dsts.len() {
        while dsts[i] != i { let d = dsts[i]; dispatches.swap(i, d); dsts.swap(i, d); }
    }
    Ok(())
}

fn lower_dispatches(
    p: &Prog<'_>, types: &[Ty], opts: &CompileOptions<'_>, schedule: &Schedule<'_>,
    scene: &Stage0Scene, fixed: &BTreeMap<(String, String), String>, texts: &mut Vec<(String, String)>,
) -> Res<Vec<Dispatch>> {
    let mut dispatches = vec![];
    if !opts.samples.is_empty() { return Ok(dispatches); }
    let motion = crate::check::motion_schedule(p)?;
    let rows_of = |name: &str, _| match schedule.drawn.iter().position(|&n| n == name) {
        Some(draw) => Ok(DispatchRows::Drawable(draw)),
        None => {
            let table = &scene.tables[p.kind_index(name)];
            let mut scratch = vec![];
            let checker = crate::check::Ck::new(p, &mut scratch);
            let stride = p.kinds[name].row.iter().try_fold(abi::HIDDEN_WORDS, |stride, f| {
                Ok::<_, Diag>(stride + checker.resolve(&f.ty, false)?.words().expect("checked storable column"))
            })?;
            let mut words = Vec::with_capacity(table.len() * stride as usize);
            for row in table { super::stage0::pack_row(row, [[0.; 3]; 2], 0., &mut words); }
            Ok(DispatchRows::Table { name: name.into(), n_rows: table.len() as u32, stride, words })
        }
    };
    for &name in &p.kind_order {
        if scene.tables[p.kind_index(name)].is_empty() { continue; }
        let kind = p.kinds[name];
        let output = || Ok((texts.len(), rows_of(name, kind.name.span)?));
        if let Some((entry, dispatch)) = crate::motion::motion_module(p, types, kind, fixed, &motion, output, rows_of)? {
            texts.push((format!("{name}.advance"), entry));
            dispatches.push(dispatch);
        }
    }
    order_reads(&motion, &scene.kinds, &mut dispatches)?;
    Ok(dispatches)
}
