use super::{SceneInputs, Timings, schedule::{Schedule, Step}, stage0::Stage0Scene};
use crate::{CompileOptions, Prog, bake_tex, emit, fail, frame_pass::Facts, program::{Dispatch, DispatchRows, KindTable, Pass, ShaderModule, abi}, shader::naga_module};
use emit::shade_tiles::{Lighting, Visibility};
use loft_eval::eval::{RowVal, Tables};
use loft_ir::{Code, Diag, GpuFeatures, ModuleId, Res, execution::ModuleCaps};
use loft_parse::ast::*;
use std::collections::BTreeMap;

pub(super) struct LoweredPasses {
    pub(super) bakes: Vec<bake_tex::Bake>,
    pub(super) dispatches: Vec<Dispatch>,
    pub(super) modules: Vec<ShaderModule>,
    pub(super) passes: Vec<Pass>,
    pub(super) module_caps: BTreeMap<usize, ModuleCaps>,
}

pub(super) fn lower(p: &Prog<'_>, types: &[Ty], input: &SceneInputs<'_, '_>, schedule: &mut Schedule<'_>, scene: &mut Stage0Scene, timings: &mut Timings) -> Res<LoweredPasses> {
    let SceneInputs { modules, src, opts, .. } = *input;
    let CompileOptions { aov, features, .. } = opts;
    let (lighting, world_shading) = (schedule.lighting, matches!(schedule.lighting, Lighting::World { .. }));
    let (split_ao, fixed, mut kind_modules, mut tiled) = (schedule.paper.is_some() && !world_shading, fixed_parameters(p, &scene.tables)?, Vec::with_capacity(scene.kinds.len()), vec![]);
    for (module, ((name, kt), guard)) in schedule.drawn.iter().zip(&scene.kinds).zip(&scene.guard_table).enumerate() {
        if emit::tile_form(p, p.kinds[*name], kt.draw, aov, src) { tiled.push(module as u32); }
        kind_modules.push(emit::emit_kind_module(emit::Emitter::for_scene(p, types, &scene.lut_refs, &fixed), p.kinds[*name], lighting, kt.draw, (aov, split_ao), guard.map(|base| (base, loft_eval::guard::EYE_REACH)), src)?);
    }
    scene.segments.retain(|m, _| tiled.contains(m));
    for (i, name) in schedule.drawn.iter().enumerate() {
        let (k, mut reads) = (p.kinds[*name], vec![]);
        for read in emit::kind_reads(p, k) {
            let idx = schedule.drawn.iter().position(|d| *d == read).ok_or_else(|| Diag::new(Code::E405, k.name.span, format!("`{}` reads rows of `{read}`, which is not drawn", k.name.name), format!("draw `{read}`, or copy the column into `{}`", k.name.name)))?;
            if world_shading || schedule.path.is_some() { return fail(Code::E405, k.name.span, format!("`{}` reads another kind's rows under World shading", k.name.name), "shade with a BSDF light (`shade_tiles(Vis64, light: ...)`), or copy the column into the kind"); }
            reads.push(idx as u32);
        }
        scene.kinds[i].reads = reads;
    }
    let (visibility, sources) = lower_world(p, types, &opts, schedule, scene, &kind_modules, &fixed)?;
    let mut texts: Vec<_> = schedule.drawn.iter().map(|n| n.to_string()).zip(sources).collect();
    let dispatches = lower_dispatches(p, types, &opts, schedule, scene, &fixed, &mut texts)?;
    let written = |i| dispatches.iter().find(|d| matches!(d.input, DispatchRows::Drawable(j) if i == j) && !d.fields.is_empty());
    let mut fit = false;
    for (i, (k, name)) in scene.kinds.iter().zip(&schedule.drawn).enumerate() {
        let decl = p.kinds[*name];
        let foreign = k.reads.iter().any(|&r| written(r as usize).is_some());
        let own = written(i).map(|d| &d.fields);
        let rigid = !foreign && crate::pose_field(decl).is_some_and(|pose| own.is_some_and(|cols| {
            cols.iter().any(|(name, _, _)| *name == decl.row[pose].name.name)
                && loft_check::geometry_fields(decl).iter().all(|&j| cols.iter().all(|(name, _, _)| *name != decl.row[j].name.name))
        }));
        if schedule.path.is_some() || !(own.is_some() || foreign) || !(rigid || decl.query(QueryKind::Bound).is_some() || matches!(k.draw, crate::program::Draw::Surface { .. })) { continue; }
        texts.push((format!("{name}.bounds"), emit::bounds_module(emit::Emitter::for_scene(p, types, &scene.lut_refs, &fixed), decl, k.draw)));
        fit |= schedule.caster_ids.contains(&(i as u32));
    }
    if fit && schedule.path.is_none() {
        let mut em = emit::Emitter::new(p, types);
        em.header(abi::NONCE_PLACEHOLDER);
        texts.push(("loft.frame_bounds".into(), em.out + include_str!("../../../../stdlib/core/shadow_fit.wgsl")));
    }
    let (Schedule { path, steps, shadow_size, path_entry, paper, ids, caster_ids, .. }, Stage0Scene { kinds, lut_refs, lut_words, .. }, first_frame) = (schedule, scene, texts.len());
    let mut text_features: Vec<GpuFeatures> = vec![features; texts.len()];
    let mut module_caps: BTreeMap<usize, ModuleCaps> = BTreeMap::new();
    if let Some(path) = path.as_ref() {
        *shadow_size = 0;
        texts.push(("present".into(), emit::paths::module(emit::Emitter::for_scene(p, types, lut_refs, &fixed), kinds, &kind_modules, path, path_entry.expect("checked path entry"))?));
        text_features.push(features);
    } else {
        let facts = Facts { drawn: ids.len() as u32, edges: visibility, aov, paper: *paper };
        for frame in steps.iter().filter_map(|s| if let Step::Frame(f) = s { Some(f) } else { None }) {
            if frame.tiers.is_empty() {
                texts.push((frame.decl.label.name.clone(), frame.module(p, types, src, &facts)?));
                text_features.push(features);
            } else {
                for (tier, (name, tier_feat, wgsl)) in frame.tiers.iter().zip(frame.tier_modules(p, types, src, &facts)?) {
                    let mod_idx = texts.len();
                    texts.push((name, wgsl));
                    text_features.push(tier_feat);
                    module_caps.insert(mod_idx, ModuleCaps {
                        module: ModuleId(mod_idx as u32),
                        required_features: tier_feat,
                        min_workgroup_storage: tier.requires.shmem_bytes,
                        min_storage_binding: tier.requires.storage_binding_bytes,
                        subgroup_size_range: tier.requires.subgroup_size_range,
                    });
                }
            }
        }
    }
    drop(kind_modules);
    let (mut bakes, mut bake_modules) = (Vec::new(), Vec::new());
    for decl in modules.iter().flat_map(|m| &m.items).filter_map(|it| if let Item::Bake(d) = it { Some(d) } else { None }) {
        let (bake, module) = bake_tex::bake_shader(p, types, opts.overrides, decl, texts.len() + bake_modules.len(), Some(src))?;
        bake_modules.push(module);
        bakes.push(bake);
    }
    timings.lap("emit");
    if texts.iter().any(|(_, w)| w.contains("loft_ggx_energy(") && (w.contains("var<storage, read> luts:") || w.contains("var<storage, read> world_luts:"))) { lut_words.extend(crate::bsdf::energy_words()); }
    let mut shader_modules = texts.into_iter().zip(text_features).map(|((n, w), mod_features)| {
        let mut m = naga_module(&n, w, src, mod_features)?;
        if let Some(k) = p.kinds.get(n.as_str()) { let (file, line, col, _, _) = src.locate(k.name.span); m.span = Some((file, line, col)); }
        Ok(m)
    }).collect::<Res<Vec<_>>>()?;
    shader_modules.extend(bake_modules);
    timings.lap("naga");
    let mut frame_cursor = first_frame;
    let passes = if path.is_some() { vec![Pass::Path(first_frame)] } else {
        steps.iter().map(|step| Ok(match step {
            Step::Vis => Pass::Vis(ids.clone()), Step::Shadow => Pass::Shadow(caster_ids.clone()), Step::Shade => Pass::Shade(ids.clone()),
            Step::Frame(frame) => {
                if frame.tiers.is_empty() {
                    let index = frame_cursor;
                    frame_cursor += 1;
                    Pass::Authored(frame.lowered(&shader_modules[index], index)?)
                } else {
                    let count = frame.tiers.len();
                    let slice: Vec<(usize, &ShaderModule)> = (frame_cursor..frame_cursor + count).map(|i| (i, &shader_modules[i])).collect();
                    frame_cursor += count;
                    let pass = frame.lowered_tiered(&slice)?;
                    for t in &pass.tiers {
                        if let Some(caps) = module_caps.get_mut(&t.module) {
                            caps.min_workgroup_storage = caps.min_workgroup_storage.max(t.min_workgroup_storage);
                        }
                    }
                    Pass::Authored(pass)
                }
            }
        })).collect::<Res<_>>()?
    };
    Ok(LoweredPasses { bakes, dispatches, modules: shader_modules, passes, module_caps })
}

fn lower_world(p: &Prog<'_>, types: &[Ty], opts: &CompileOptions<'_>, schedule: &mut Schedule<'_>, scene: &mut Stage0Scene, kind_modules: &[emit::KindModule], fixed: &BTreeMap<(String, String), String>) -> Res<(Visibility, Vec<String>)> {
    let (Schedule { lighting, tiled_world, drawn, ids, sky, decl: sched, .. }, Stage0Scene { kinds, instances, lut_words, lut_refs, .. }) = (schedule, scene);
    if let (Lighting::World { callback, visibility }, Some(world)) = (*lighting, tiled_world.as_mut()) {
        if sched.passes.iter().any(|pass| pass.verb.name == "run_laws") && opts.samples.is_empty() { return fail(Code::E405, sched.name.span, "tiled World queries need a geometry snapshot", "snapshot motion before shading with World queries"); }
        let primary_world = if drawn.len() == ids.len() { 0 } else { let idx = world.worlds.len() as u32; world.worlds.push(emit::paths::WorldResources { kinds: ids.clone(), media: false }); idx };
        loft_eval::bvh::pack_world(kinds, instances, world, lut_words)?;
        let wgsl = emit::shade_tiles::world_source(p, types, kinds, kind_modules, fixed, (callback, sky))?;
        return Ok((visibility, kind_modules.iter().map(|k| emit::shade_tiles::module(emit::Emitter::new(p, types), lut_refs, k, &wgsl, (callback, sky), visibility, primary_world)).collect()));
    }
    let vis = if matches!(lighting, Lighting::Bsdf(_, Visibility::Coverage)) && opts.aov == emit::Aov::Beauty { Visibility::Coverage } else { Visibility::Center };
    Ok((vis, kind_modules.iter().map(|k| k.source(p)).collect()))
}

fn fixed_parameters(p: &Prog<'_>, tables: &Tables) -> Res<BTreeMap<(String, String), String>> {
    let mut fixed = BTreeMap::new();
    for &name in &p.kind_order {
        let (kind, rows) = (p.kinds[name], &tables[p.kind_index(name)]);
        for prm in &kind.params {
            let (col, mut values) = (kind.row.iter().position(|f| f.name.name == prm.name.name).expect("parsed: a parameter is a column"), vec![]);
            for row in rows {
                let (lit, num) = match &row[col] {
                    RowVal::U(v) => (format!("{v}u"), f64::from(*v)), RowVal::I(v) => (format!("{v}i"), f64::from(*v)), RowVal::B(v) => (v.to_string(), 0.0),
                    other @ (RowVal::F(_) | RowVal::V(_) | RowVal::X(_)) => unreachable!("checked: a kind parameter is bool or an integer, not {other:?}"),
                };
                if let Some((ExprKind::Num { value: lo, .. }, ExprKind::Num { value: hi, .. })) = prm.range.as_ref().map(|(lo, hi)| (&lo.kind, &hi.kind)) && !(*lo..*hi).contains(&num) {
                    return fail(Code::E602, prm.span, format!("kind parameter `{}` = {num} lies outside {lo}..{hi}", prm.name.name), "emit a value in the parameter's domain (the upper bound is excluded)");
                }
                if !values.contains(&lit) { values.push(lit); }
            }
            match values.as_slice() {
                [] => {} [one] => { fixed.insert((name.to_string(), prm.name.name.clone()), one.clone()); }
                many => return fail(Code::E402, prm.span, format!("kind parameter `{}` takes {} values in this scene ({})", prm.name.name, many.len(), many.join(", ")), format!("a scene compiles one variant per kind: emit one value, or move `{}` into the column list", prm.name.name)),
            }
        }
    }
    Ok(fixed)
}

fn order_reads(schedule: &[crate::check::Scheduled<'_>], kinds: &[KindTable], dispatches: &mut [Dispatch]) -> Res<()> {
    if dispatches.iter().all(|d| d.reads.is_empty()) { return Ok(()); }
    let steps: Vec<_> = schedule.iter().filter_map(|s| Some((s.target?.name.as_str(), s.f, s.law.is_some()))).collect();
    let (position, mut lockstep) = (|kind: &str| steps.iter().position(|s| s.0 == kind), std::collections::BTreeSet::new());
    for (r, &(kind, f, _)) in steps.iter().enumerate() {
        for prm in &f.params {
            let Some(TyExpr::Table(read)) = &prm.ty else { continue };
            let read = read.name.as_str();
            if read == kind { lockstep.insert(kind); continue; }
            let laws = || steps.iter().enumerate().filter_map(|(i, s)| (s.0 == read && s.2).then_some(i));
            let Some(first) = laws().next() else { continue };
            lockstep.extend([kind, read]);
            if (first < r) != (position(read) < position(kind)) || (first < r && laws().any(|w| w > r)) {
                return fail(Code::E505, f.name.span, format!("`{}` reads `{read}`, whose laws are scheduled on both sides of it or of `{kind}`'s first law", f.name.name), format!("schedule every law that writes `{read}` together, all before or all after the laws of `{kind}`"));
            }
        }
    }
    let slots: Vec<_> = dispatches.iter().enumerate().filter_map(|(i, d)| lockstep.contains(d.input.view(kinds).expect("validated dispatch rows").0).then_some(i)).collect();
    let mut sorted = slots.clone();
    sorted.sort_by_key(|&i| position(dispatches[i].input.view(kinds).expect("validated dispatch rows").0));
    let mut dsts: Vec<_> = (0..dispatches.len()).collect();
    for (&src, dst) in sorted.iter().zip(slots) { dispatches[src].lockstep = true; dsts[src] = dst; }
    for i in 0..dsts.len() { while dsts[i] != i { let d = dsts[i]; dispatches.swap(i, d); dsts.swap(i, d); } }
    Ok(())
}

fn lower_dispatches(p: &Prog<'_>, types: &[Ty], opts: &CompileOptions<'_>, schedule: &Schedule<'_>, scene: &Stage0Scene, fixed: &BTreeMap<(String, String), String>, texts: &mut Vec<(String, String)>) -> Res<Vec<Dispatch>> {
    let mut dispatches = vec![];
    if !opts.samples.is_empty() { return Ok(dispatches); }
    let motion = crate::check::motion_schedule(p)?;
    let rows_of = |name: &str, _| match schedule.drawn.iter().position(|&n| n == name) {
        Some(draw) => Ok(DispatchRows::Drawable(draw)),
        None => {
            let (table, mut scratch) = (&scene.tables[p.kind_index(name)], vec![]);
            let checker = crate::check::Ck::new(p, &mut scratch);
            let stride = p.kinds[name].row.iter().try_fold(abi::HIDDEN_WORDS, |stride, f| Ok::<_, Diag>(stride + checker.resolve(&f.ty, false)?.words().expect("checked storable column")))?;
            let mut words = Vec::with_capacity(table.len() * stride as usize);
            for row in table { super::stage0::pack_row(row, [[0.; 3]; 2], 0., &mut words); }
            Ok(DispatchRows::Table { name: name.into(), n_rows: table.len() as u32, stride, words })
        }
    };
    for &name in &p.kind_order {
        if scene.tables[p.kind_index(name)].is_empty() { continue; }
        let kind = p.kinds[name];
        if let Some((entry, dispatch)) = crate::motion::motion_module(p, types, kind, fixed, &motion, || Ok((texts.len(), rows_of(name, kind.name.span)?)), rows_of)? {
            texts.push((format!("{name}.advance"), entry));
            dispatches.push(dispatch);
        }
    }
    order_reads(&motion, &scene.kinds, &mut dispatches)?;
    Ok(dispatches)
}
