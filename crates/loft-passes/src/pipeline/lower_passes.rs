use super::{SceneInputs, Timings, schedule::{Schedule, Step}, stage0::Stage0Scene};
use crate::{CompileOptions, Prog, bake_tex, emit, shader::naga_module};
use crate::frame_pass::{Facts, FramePass};
use crate::program::{Dispatch, Pass, ShaderModule, abi};
use loft_eval::pack;
use loft_eval::eval::{RowVal, Tables};
use loft_ir::{Code, Diag, Res};
use loft_parse::ast::*;
use std::collections::BTreeMap;
use emit::shade_tiles::{Lighting, Visibility};

pub(super) struct LoweredPasses {
    pub(super) bakes: Vec<bake_tex::Bake>,
    pub(super) dispatches: Vec<Dispatch>,
    pub(super) modules: Vec<ShaderModule>,
    pub(super) passes: Vec<Pass>,
}

enum Lowered<'a> {
    Pass(Pass),
    Template(FramePass<'a>, usize),
}

pub(super) fn lower(
    p: &Prog<'_>, types: &mut Vec<Ty>, input: &SceneInputs<'_, '_>,
    schedule: &mut Schedule<'_>, scene: &mut Stage0Scene, timings: &mut Timings,
) -> Res<LoweredPasses> {
    let SceneInputs { modules, src, opts, .. } = *input;
    let CompileOptions { aov, features, .. } = opts;
    let Schedule { drawn, lighting, .. } = &*schedule;
    let Stage0Scene { kinds, lut_refs, .. } = &*scene;
    let lighting = *lighting;
    let world_shading = matches!(lighting, Lighting::World { .. });
    // The paper presentation recipe uses the split normal/AO loops on analytic draws.
    let split_ao = schedule.paper.is_some() && !world_shading;
    let fixed = fixed_parameters(p, &scene.tables)?;
    let mut kind_modules = Vec::with_capacity(kinds.len());
    let mut tiled = vec![];
    for (module, ((name, kt), guard)) in drawn.iter().zip(kinds).zip(&scene.guard_table).enumerate() {
        if emit::tile_form(p, p.kinds[*name], kt.draw, aov, src) { tiled.push(module as u32); }
        let shader = emit::emit_kind_module(emit::Emitter::for_scene(p, types, lut_refs, &fixed),
            p.kinds[*name], lighting, kt.draw, (aov, split_ao),
            guard.map(|base| (base, loft_eval::guard::EYE_REACH)), src,
        )?;
        kind_modules.push(shader);
    }
    // Stage 0 collects endpoint rows for every stock segment kind whatever the aov. Only kinds whose module was just
    // emitted in tile form keep them, so a bundle cannot build tile lists for a shader that ignores them.
    scene.segments.retain(|module, _| tiled.contains(module));
    // Rows a kind's queries read (`K[i]`) bind to the read kind's table in the vis, shadow and shade passes. The tiled
    // World and the path tracer compile every kind into one module, which has no such binding.
    for (i, name) in drawn.iter().enumerate() {
        let k = p.kinds[*name];
        let mut reads = vec![];
        for read in emit::kind_reads(p, k) {
            let index = drawn.iter().position(|d| *d == read).ok_or_else(|| Diag::new(Code::E405, k.name.span,
                format!("`{}` reads rows of `{read}`, which is not drawn", k.name.name), format!("draw `{read}`, or copy the column into `{}`", k.name.name)))?;
            if world_shading || schedule.path.is_some() {
                return Err(Diag::new(Code::E405, k.name.span, format!("`{}` reads another kind's rows under World shading", k.name.name),
                    "shade with a BSDF light (`shade_tiles(Vis64, light: ...)`), or copy the column into the kind"));
            }
            reads.push(index as u32);
        }
        scene.kinds[i].reads = reads;
    }
    let (visibility, sources) = lower_world(p, types, &opts, schedule, scene, &kind_modules, &fixed)?;
    let mut texts = schedule.drawn.iter().map(|name| name.to_string()).zip(sources).collect::<Vec<_>>();
    let dispatches = lower_dispatches(p, types, &opts, schedule, scene, &fixed, &mut texts)?;
    let Schedule { path, steps, shadow_size, path_entry, paper, ids, .. } = schedule;
    let Stage0Scene { kinds, lut_refs, .. } = scene;
    let mut order = vec![];
    if let Some(path) = path.as_ref() {
        // The path integrator draws the whole frame; the raster steps and the present template are not lowered.
        *shadow_size = 0;
        order.push(Lowered::Pass(Pass::Path(texts.len())));
        let em = emit::Emitter::for_scene(p, types, lut_refs, &fixed);
        texts.push(("present".into(), emit::paths::module(em, kinds, &kind_modules, path, path_entry.expect("checked path entry"))?));
    } else {
        let facts = Facts { drawn: ids.len() as u32, edges: visibility, aov, paper: *paper };
        for step in std::mem::take(steps) {
            match step {
                Step::Stock(pass) => order.push(Lowered::Pass(pass)),
                Step::Frame(frame) => {
                    let index = texts.len();
                    texts.push((frame.decl.label.name.clone(), frame.module(p, types, src, &facts)?));
                    order.push(Lowered::Template(frame, index));
                }
            }
        }
    }
    drop(kind_modules);
    let mut bakes = Vec::new();
    for item in modules.iter().flat_map(|m| &m.items) {
        if let Item::Bake(decl) = item {
            let (bake, wgsl) = bake_tex::bake_module(p, types, decl, texts.len())?;
            texts.push((bake.name.clone(), wgsl));
            bakes.push(bake);
        }
    }
    timings.lap("emit");
    if texts.iter().any(|(_, w)| w.contains("loft_ggx_energy(")
        && (w.contains("var<storage, read> luts:") || w.contains("var<storage, read> world_luts:")))
    {
        scene.lut_words.extend(crate::bsdf::energy_words());
    }
    let shader_modules = texts.into_iter().map(|(n,w)| {
        let mut m=naga_module(&n, w, src, features)?;
        if let Some(k)=p.kinds.get(n.as_str()) {let (file,line,col,_,_)=src.locate(k.name.span); m.span=Some((file,line,col));}
        Ok(m)
    }).collect::<Res<Vec<_>>>()?;
    timings.lap("naga");
    let passes = order.into_iter().map(|step| match step {
        Lowered::Pass(pass) => Ok(pass),
        Lowered::Template(frame, index) => frame.lowered(&shader_modules[index], index).map(Pass::Authored),
    }).collect::<Res<Vec<_>>>()?;
    Ok(LoweredPasses { bakes, dispatches, modules: shader_modules, passes })
}

fn lower_world(
    p: &Prog<'_>, types: &[Ty], opts: &CompileOptions<'_>, schedule: &mut Schedule<'_>,
    scene: &mut Stage0Scene, kind_modules: &[emit::KindModule], fixed: &BTreeMap<(String, String), String>,
) -> Res<(Visibility, Vec<String>)> {
    let Schedule { lighting, tiled_world, drawn, ids, sky, decl: sched, .. } = schedule;
    let Stage0Scene { kinds, instances, lut_words, lut_refs, .. } = scene;
    if let (Lighting::World { callback, visibility }, Some(world)) = (*lighting, tiled_world.as_mut()) {
        // A World view needs the same bounds/rows as the primary raster.
        if sched.passes.iter().any(|pass| pass.verb.name == "run_laws") && opts.samples.is_empty() {
            return Err(Diag::new(Code::E405, sched.name.span, "tiled World queries need a geometry snapshot",
                "snapshot motion before shading with World queries"));
        }
        let primary_world = if drawn.len() == ids.len() {
            0
        } else {
            let index = world.worlds.len() as u32;
            world.worlds.push(emit::paths::WorldResources { kinds: ids.clone(), media: false });
            index
        };
        let span = p.fns[callback].name.span;
        loft_eval::bvh::pack_world(kinds, instances, world, lut_words)?;
        let wgsl = emit::shade_tiles::world_source(p, types, kinds, kind_modules, fixed, span)?;
        let sources = kind_modules.iter().map(|kind| {
            emit::shade_tiles::module(emit::Emitter::new(p, types), lut_refs, kind, &wgsl,
                (callback, sky), visibility, primary_world)
        }).collect();
        return Ok((visibility, sources));
    }
    let coverage = matches!(lighting, Lighting::Bsdf(_, Visibility::Coverage)) && opts.aov == emit::Aov::Beauty;
    let visibility = if coverage { Visibility::Coverage } else { Visibility::Center };
    Ok((visibility, kind_modules.iter().map(|kind| kind.source(p)).collect()))
}

/// Each kind parameter as a WGSL literal: the one value every row of its kind was emitted with.
/// Rows still carry the value, so CPU evaluation and live edits read it as a column.
fn fixed_parameters(p: &Prog<'_>, tables: &Tables) -> Res<BTreeMap<(String, String), String>> {
    let mut fixed = BTreeMap::new();
    for &name in &p.kind_order {
        let kind = p.kinds[name];
        let rows = &tables[p.kind_index(name)];
        for prm in &kind.params {
            let column = kind.row.iter().position(|f| f.name.name == prm.name.name).expect("parsed: a parameter is a column");
            let mut values: Vec<String> = vec![];
            for row in rows {
                let (literal, number) = match &row[column] {
                    RowVal::U(v) => (format!("{v}u"), f64::from(*v)),
                    RowVal::I(v) => (format!("{v}i"), f64::from(*v)),
                    RowVal::B(v) => (v.to_string(), 0.0),
                    other @ (RowVal::F(_) | RowVal::V(_) | RowVal::X(_)) => {
                        unreachable!("checked: a kind parameter is bool or an integer, not {other:?}")
                    }
                };
                if let Some((ExprKind::Num { value: lo, .. }, ExprKind::Num { value: hi, .. })) =
                    prm.range.as_ref().map(|(lo, hi)| (&lo.kind, &hi.kind)) && !(*lo..*hi).contains(&number) {
                    return Err(Diag::new(Code::E602, prm.span, format!("kind parameter `{}` = {number} lies outside {lo}..{hi}", prm.name.name),
                        "emit a value in the parameter's domain (the upper bound is excluded)"));
                }
                if !values.contains(&literal) { values.push(literal); }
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

/// Rows read rows (DESIGN §5.3): a read of kind S sees S after the last earlier law in schedule order that writes
/// S, else as the previous tick left it. Dispatches that read a kind written by another dispatch, are read by one,
/// or read their own kind run in lockstep, one tick at a time, ordered by their kind's first scheduled law or check.
/// That order delivers the rule only if each reader sees S on one side of all of S's laws; anything else is E505.
fn order_reads(schedule: &[crate::check::Scheduled<'_>], kinds: &[crate::program::KindTable], dispatches: &mut [Dispatch]) -> Res<()> {
    if dispatches.iter().all(|d| d.reads.is_empty()) { return Ok(()); }
    let steps = schedule.iter()
        .filter_map(|s| Some((s.target?.name.as_str(), s.f, s.law.is_some())))
        .collect::<Vec<_>>();
    let position = |kind: &str| steps.iter().position(|s| s.0 == kind);
    let mut lockstep = std::collections::BTreeSet::new();
    for (r, &(kind, f, _)) in steps.iter().enumerate() {
        for prm in &f.params {
            let Some(TyExpr::Table(read)) = &prm.ty else { continue };
            let read = read.name.as_str();
            if read == kind {
                lockstep.insert(kind);
                continue;
            }
            // A kind no law writes is constant: any order reads the same rows.
            let laws = steps.iter().enumerate().filter_map(|(i, s)| (s.0 == read && s.2).then_some(i)).collect::<Vec<_>>();
            if laws.is_empty() { continue; }
            lockstep.extend([kind, read]);
            let before = laws.iter().any(|&w| w < r);
            let first = position(read) < position(kind);
            if before != first || (before && laws.iter().any(|&w| w > r)) {
                return Err(Diag::new(Code::E505, f.name.span,
                    format!("`{}` reads `{read}`, whose laws are scheduled on both sides of it or of `{kind}`'s first law", f.name.name),
                    format!("schedule every law that writes `{read}` together, all before or all after the laws of `{kind}`")));
            }
        }
    }
    let slots: Vec<_> = dispatches.iter().enumerate().filter_map(|(i, d)| {
        let (name, ..) = d.input.view(kinds).expect("validated dispatch rows");
        lockstep.contains(name).then_some(i)
    }).collect();
    let mut sorted = slots.clone();
    sorted.sort_by_key(|&i| {
        let (name, ..) = dispatches[i].input.view(kinds).expect("validated dispatch rows");
        position(name)
    });
    // Only the lockstep slots are permuted. Row payloads can be large.
    let mut destinations: Vec<_> = (0..dispatches.len()).collect();
    for (&src, dst) in sorted.iter().zip(slots) {
        dispatches[src].lockstep = true;
        destinations[src] = dst;
    }
    for i in 0..destinations.len() {
        while destinations[i] != i {
            let dst = destinations[i];
            dispatches.swap(i, dst);
            destinations.swap(i, dst);
        }
    }
    Ok(())
}

fn lower_dispatches(
    p: &Prog<'_>, types: &mut Vec<Ty>, opts: &CompileOptions<'_>, schedule: &Schedule<'_>,
    scene: &Stage0Scene, fixed: &BTreeMap<(String, String), String>, texts: &mut Vec<(String, String)>,
) -> Res<Vec<Dispatch>> {
    let CompileOptions { samples, .. } = *opts;
    let drawn = &schedule.drawn;
    let Stage0Scene { tables, kinds, .. } = scene;
    let mut dispatches = vec![];
    if samples.is_empty() {
        use crate::program::DispatchRows;
        let motion = crate::check::motion_schedule(p)?;
        let packed = |name: &str| -> Res<DispatchRows> {
            let table = &tables[p.kind_index(name)];
            let stride = p.kinds[name].row.iter().try_fold(abi::HIDDEN_WORDS, |stride, field| {
                let ty = crate::check::Ck::new(p, &mut vec![]).resolve(&field.ty, false)?;
                Ok::<_, Diag>(stride + ty.words().expect("checked storable column"))
            })?;
            let mut words = vec![];
            for row in table {
                pack(row, &mut words);
                words.extend([0.; abi::HIDDEN_WORDS as usize]);
            }
            Ok(DispatchRows::Table { name: name.into(), n_rows: table.len() as u32, stride, words })
        };
        let rows_of = |name: &str, _| match drawn.iter().position(|&n| n == name) {
            Some(draw) => Ok(DispatchRows::Drawable(draw)),
            None => packed(name),
        };
        for &name in &p.kind_order {
            if tables[p.kind_index(name)].is_empty() { continue; }
            let kind = p.kinds[name];
            let output = || Ok((texts.len(), rows_of(name, kind.name.span)?));
            if let Some((entry, dispatch)) = crate::motion::motion_module(p, types, kind, fixed, &motion, output, rows_of)? {
                texts.push((format!("{name}.advance"), entry));
                dispatches.push(dispatch);
            }
        }
        order_reads(&motion, kinds, &mut dispatches)?;
    }
    Ok(dispatches)
}
