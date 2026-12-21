use super::{SceneInputs, Timings, schedule::Schedule};
use crate::{CompileOptions, KindReport, Prog, as_v3, cache, emit, eval, fail, gltf, lip, pose_field, program::{Draw, Instance, KindTable, SegmentRows, abi}, transform_point};
use emit::paths::PathTrace;
use eval::{Eval, Lut, RowVal, Tables, Val};
use lip::Iv;
use loft_check::{defaults, geometry_fields};
use loft_eval::{as_f32, pack, stage0, unpack_field};
use loft_ir::{Code, Diag, Res, Span};
use loft_parse::ast::*;

pub(super) struct Stage0Scene { pub(super) tables: Tables, pub(super) luts: Vec<Lut>, pub(super) lut_words: Vec<f32>, pub(super) lut_refs: Vec<emit::LutRef>, pub(super) segments: SegmentRows, pub(super) guard_table: Vec<Option<u32>>, pub(super) params: Vec<f32>, pub(super) kinds: Vec<KindTable>, pub(super) instances: Vec<Instance>, pub(super) reports: Vec<KindReport> }

pub(super) fn evaluate<'a>(p: &Prog<'a>, types: &mut Vec<Ty>, input: &SceneInputs<'a, '_>, schedule: &mut Schedule<'_>, timings: &mut Timings) -> Res<Stage0Scene> {
    let SceneInputs { modules, src, opts, meshes } = *input;
    let luts = scans(p, modules, types, opts.overrides)?;
    timings.lap("scans");
    let (tables, params) = evaluate_rows(p, types, src, &opts, schedule, &luts)?;
    timings.lap("stage0");

    schedule.select_drawables(p, &tables)?;
    let (mut ev, mut segments) = (Eval::<f32>::new(p, types, tables, opts.overrides), SegmentRows::new());
    for (module, name) in schedule.drawn.iter().enumerate() {
        let (k, kind) = (p.kinds[*name], p.kind_index(name));
        let Some(args) = emit::segment_arguments(p, k, src).filter(|_| ev.tables[kind].len() >= 8) else { continue };
        let query = k.query(QueryKind::Visible).expect("recognized exact segment");
        let mut balls = Vec::with_capacity(ev.tables[kind].len());
        for row in 0..ev.tables[kind].len() {
            ev.bind(&query.params[0].name.name, Val::Row(kind, row));
            let [a, b, ra, rb] = args.map(|e| ev.expr(e).and_then(|v| eval::concrete(&v, e.span)));
            ev.unbind();
            let pose = pose_field(k).and_then(|i| ev.tables[kind][row].get(i));
            let world = |pt: [f32; 3], r: f32| { let p = if let Some(RowVal::X(x)) = pose { transform_point(x, pt) } else { pt }; [p[0], p[1], p[2], r] };
            balls.push([world(as_v3(&a?, args[0].span)?, as_f32(ra?, args[2].span)?), world(as_v3(&b?, args[1].span)?, as_f32(rb?, args[3].span)?)]);
        }
        segments.insert(module as u32, balls);
    }
    let tables = ev.tables;
    let mut plans = schedule.drawn.iter().enumerate().map(|(id, &name)| plan_kind(p, types, &opts, &tables, &luts, meshes, (id, name))).collect::<Res<Vec<_>>>()?;
    let derived = derive_all(p, types, &opts, &tables, &luts, &mut plans)?;
    let (mut lut_words, lut_refs) = pack_luts(meshes, &luts, schedule.tiled_world.is_some());
    let (mut guard_table, guard_header, guarded) = (vec![None; plans.len()], lut_words.len(), |d: &[ShapeBounds]| d.iter().any(|s| s.guard.is_some()));
    if derived.iter().any(|(d, _)| guarded(d)) { lut_words.resize(guard_header + plans.len(), 0.0); }
    let (mut kinds, mut instances, mut reports) = (vec![], vec![], vec![]);
    for (plan, (derived, derive_s)) in plans.iter().zip(&derived) {
        let first = lut_words.len();
        if guarded(derived) {
            let addr = |n: usize| u32::try_from(n).map_err(|_| Diag::new(Code::E602, plan.k.name.span, "visibility intervals exceed the LUT address range", "reduce the number of rows"));
            (lut_words[guard_header + plan.id], guard_table[plan.id]) = (f32::from_bits(addr(lut_words.len())?), Some(addr(guard_header)?));
            for &shape in &plan.shape_of {
                let s = &derived[shape];
                lut_words.extend(s.guard.as_ref().map_or([0.0; 10], |g| loft_eval::guard::words(&s.proxy, g, pose_field(plan.k).is_some())));
            }
            addr(lut_words.len())?;
        }
        let (kind, report) = plan.pack(&tables[plan.t], meshes, derived, *derive_s, first..lut_words.len(), &mut instances)?;
        kinds.push(kind);
        reports.push(report);
    }
    timings.lap("derive");
    Ok(Stage0Scene { tables, luts, lut_words, lut_refs, segments, guard_table, params, kinds, instances, reports })
}

fn scans<'a>(p: &Prog<'a>, modules: &'a [Module], types: &[Ty], overrides: &[(String, f64)]) -> Res<Vec<Lut>> {
    let mut luts = vec![];
    for sc in modules.iter().flat_map(|m| &m.items).filter_map(|it| if let Item::Scan(s) = it { Some(s) } else { None }) {
        let mut ev: Eval<f32> = Eval::new(p, types, vec![], overrides);
        ev.luts = &luts;
        let mut num = |e: &'a Expr| as_f32(eval::concrete(&ev.expr(e)?, e.span)?, e.span);
        let (lo, hi, n) = (num(&sc.lo)?, num(&sc.hi)?, num(&sc.steps)? as usize);
        if !(4..=65_536).contains(&n) || hi <= lo { return fail(Code::E602, sc.name.span, "a scan needs 4 to 65,536 steps over a range lo < hi", "fix `steps` or the range"); }
        let frame = |v: Val<f32>, span| if let Val::V(c, _) = &v && let Ok(f) = <[f32; 12]>::try_from(c.as_slice()) && f.iter().all(|x| x.is_finite()) { Ok(f) } else { fail(Code::E701, span, format!("the scan produced {v:?}"), "keep the step's frame finite (a zero tangent cannot be normalised)") };
        ev.bind(&sc.var.name, Val::S(lo));
        let mut frames = vec![frame(ev.expr(&sc.init)?, sc.init.span)?];
        ev.unbind();
        for i in 1..n {
            ev.bind(&sc.prev.name, Val::V(frames[i - 1].to_vec(), 0.0));
            ev.bind(&sc.at.name, Val::S(lo + (hi - lo) * i as f32 / (n - 1) as f32));
            frames.push(frame(ev.expr(&sc.step)?, sc.step.span)?);
            ev.unbind();
            ev.unbind();
        }
        luts.push(Lut { name: sc.name.name.clone(), lo, hi, frames });
    }
    Ok(luts)
}

fn evaluate_rows(p: &Prog<'_>, types: &[Ty], src: &crate::source::Graph, opts: &CompileOptions<'_>, schedule: &mut Schedule<'_>, luts: &[Lut]) -> Res<(Tables, Vec<f32>)> {
    let mut ev: Eval<f32> = Eval::new(p, types, vec![vec![]; p.kind_order.len()], opts.overrides);
    (ev.luts, ev.source) = (luts, Some(src));
    for f in &schedule.rows_fns { ev.call_fn(f, vec![], f.name.span)?; }
    let mut scratch = vec![];
    let ck = loft_check::check::Ck::new(p, &mut scratch);
    for sample in opts.samples {
        let k = p.kinds.get(sample.kind.as_str()).ok_or_else(|| Diag::new(Code::E602, Span::NONE, "snapshot names an unknown kind", "sample the same scene revision"))?;
        let t = p.kind_index(&sample.kind);
        for (field, values) in &sample.fields {
            let col = k.row.iter().position(|f| f.name.name == *field).ok_or_else(|| Diag::new(Code::E602, k.name.span, "snapshot field is absent", "sample the current row layout"))?;
            let rf = &k.row[col];
            let ty = ck.resolve(&rf.ty, true)?;
            let width = ty.words().ok_or_else(|| {
                Diag::new(Code::E602, rf.name.span, format!("motion field `{}` has non-storable type `{ty}`", rf.name.name), "use a scalar, vector, point, frame or Xform column")
            })? as usize;
            if width == 0 || ev.tables[t].len().checked_mul(width) != Some(values.len()) {
                return fail(Code::E602, rf.name.span, "motion field size differs from build", "sample the same scene and parameter values");
            }
            for (i, words) in values.chunks_exact(width).enumerate() {
                let value = unpack_field(&ty, words).ok_or_else(|| Diag::new(Code::E602, rf.name.span, "invalid or nonfinite motion result", "guard the law expression"))?;
                if let Some(range) = &rf.range { ev.validate_range(&rf.name, range, as_f32(value.clone(), rf.name.span)?, rf.name.span)?; }
                ev.tables[t][i][col] = value;
            }
        }
    }
    let mut authored = Vec::new();
    for pf in p.param_slots() {
        let mut words = [0.0f32; 4];
        match pf.field {
            None => words[0] = as_f32(eval::concrete(&ev.module_expr(&pf.decl.value)?, pf.decl.name.span)?, pf.decl.name.span)?,
            Some(rf) => {
                let val = if let Some((_, x)) = opts.overrides.iter().find(|(k, _)| k == &pf.full_name) {
                    RowVal::F(*x as f32)
                } else if let ExprKind::Call { args, .. } = &pf.decl.value.kind {
                    let field_idx = p.struct_param_slots(pf.const_name).and_then(|(sn, _)| p.structs.get(sn)).and_then(|(_, fs)| fs.iter().position(|f| f.name.name == rf.name.name));
                    let expr = args.iter().find(|a| a.name.as_ref().is_some_and(|n| n.name == rf.name.name))
                        .or_else(|| field_idx.and_then(|i| args.get(i)).filter(|a| a.name.is_none())).map(|a| &a.value).or(rf.default.as_ref())
                        .ok_or_else(|| Diag::new(Code::E003, pf.decl.name.span, format!("missing param struct field `{}`", pf.full_name), "supply the field or give it a default"))?;
                    eval::concrete(&ev.module_expr(expr)?, expr.span)?
                } else { return fail(Code::E003, pf.decl.value.span, format!("grouped param `{}` must be constructed with a struct literal", pf.const_name), "write `StructName { field: value, ... }`"); };
                match val {
                    RowVal::F(x) => words[0] = x,
                    RowVal::V(cs) => for (w, c) in words.iter_mut().zip(cs) { *w = c; },
                    RowVal::I(x) => words[0] = x as f32,
                    RowVal::U(x) => words[0] = x as f32,
                    RowVal::B(_) | RowVal::X(_) => return fail(Code::E003, rf.name.span, format!("unsupported param struct field value for `{}`", pf.full_name), "use f, v2, v3/rgb, or v4"),
                }
            }
        }
        authored.push(words);
    }
    let mut env_defaults = [[0.; 3]; 3];
    for (color, name) in env_defaults.iter_mut().zip(defaults::ENV_DEFAULTS) {
        let d = p.consts.get(name).ok_or_else(|| Diag::new(Code::E011, Span::NONE, format!("missing environment default {name}"), "load the light prelude"))?;
        *color = as_v3(&eval::concrete(&ev.module_expr(&d.value)?, d.name.span)?, d.name.span)?;
    }
    let tables = ev.tables;
    let env_row = |kind: &str| -> Res<Option<[[f32; 3]; 2]>> {
        let Some(k) = p.kinds.get(kind) else { return Ok(None) };
        match tables[p.kind_index(kind)].as_slice() {
            [] => Ok(None),
            [row] if row.len() == 2 => Ok(Some([as_v3(&row[0], k.name.span)?, as_v3(&row[1], k.name.span)?])),
            _ => fail(Code::E602, k.name.span, format!("expected one {kind} environment row"), "emit one environment for this view"),
        }
    };
    if let Some(path) = schedule.path.as_mut().or(schedule.tiled_world.as_mut()) { add_path_resources(p, &tables, path)?; }
    let (sky_colors, sun_row, [def_sun, def_zenith, def_horizon]) = (env_row("Sky")?, env_row("Sun")?, env_defaults);
    let ([sun, sun_color], [zenith, horizon]) = (sun_row.unwrap_or([schedule.sun, def_sun]), sky_colors.unwrap_or([def_zenith, def_horizon]));
    schedule.sun = sun;
    let params = [sun_color, zenith, horizon].into_iter().zip([0., f32::from(sky_colors.is_some()), 0.]).flat_map(|([r, g, b], f)| [r, g, b, f]).chain(authored.into_iter().flatten()).collect();
    Ok((tables, params))
}

fn add_path_resources(p: &Prog<'_>, tables: &Tables, path: &mut PathTrace) -> Res<()> {
    if let Some(medium) = p.kinds.get("FieldMedium") {
        for row in &tables[p.kind_index("FieldMedium")] {
            let [lo, hi, sigma_t, albedo, g, emission] = row.as_slice() else { return fail(Code::E003, medium.name.span, "invalid medium layout", "use FieldMedium from the light prelude"); };
            let v = |x: &RowVal| as_v3(x, medium.name.span);
            let (lo, hi, t, albedo, emit, g) = (v(lo)?, v(hi)?, v(sigma_t)?, v(albedo)?, v(emission)?, as_f32(g.clone(), medium.name.span)?);
            if (0..3).any(|i| !(lo[i] < hi[i] && t[i] >= 0.0 && (0.0..=1.0).contains(&albedo[i]) && emit[i] >= 0.0)) || !(g > -1.0 && g < 1.0) {
                return fail(Code::E602, medium.name.span, "invalid medium coefficients or bounds", "use positive extents, nonnegative extinction and emission, albedo in [0,1] and |g| < 1");
            }
            path.media.push([[lo[0], lo[1], lo[2], g], [hi[0], hi[1], hi[2], 0.0], [t[0], t[1], t[2], 0.0], [t[0] * albedo[0], t[1] * albedo[1], t[2] * albedo[2], 0.0], [emit[0], emit[1], emit[2], 0.0]]);
        }
    }
    path.lamps.push([[0.0; 4]; 2]);
    if let Some(lamp) = p.kinds.get("PointLamp") {
        for row in &tables[p.kind_index("PointLamp")] {
            let [pos, color, reach] = row.as_slice() else { return fail(Code::E003, lamp.name.span, "invalid light layout", "use the PointLamp from the light prelude"); };
            let ([x, y, z], [r, g, b]) = (as_v3(pos, lamp.name.span)?, as_v3(color, lamp.name.span)?);
            path.lamps.push([[x, y, z, as_f32(reach.clone(), lamp.name.span)?], [r, g, b, 0.0]]);
        }
    }
    Ok(())
}

struct KindPlan<'a, 't> {
    id: usize, t: usize, k: &'a KindDecl, mesh_kind: bool, shapes: Vec<(usize, Vec<&'t RowVal>)>, shape_of: Vec<usize>,
    surface: Option<&'a FnDecl>, trace: Option<&'a FnDecl>, step_scale: Option<f32>,
    domain: blake3::Hasher, fixed: Option<Vec<lip::Derived>>, guard_key: Option<blake3::Hasher>,
}

fn mesh_asset_of<'m>(k: &KindDecl, meshes: &'m [gltf::Mesh], row: &[RowVal]) -> Res<&'m gltf::Mesh> {
    match row {
        [RowVal::X(_), RowVal::U(id), RowVal::U(0)] if (*id as usize) < meshes.len() => Ok(&meshes[*id as usize]),
        _ => fail(Code::E602, k.name.span, "invalid Mesh asset or LOD", "emit an imported mesh with LOD zero"),
    }
}

fn plan_kind<'a, 't>(p: &Prog<'a>, types: &mut Vec<Ty>, opts: &CompileOptions<'_>, tables: &'t Tables, luts: &[Lut], meshes: &[gltf::Mesh], (id, name): (usize, &str)) -> Res<KindPlan<'a, 't>> {
    let ((k, t), rows) = ((p.kinds[name], p.kind_index(name)), &tables[p.kind_index(name)]);
    if rows.is_empty() || rows.len() as u32 >= abi::MAX_ROWS { return fail(Code::E602, k.name.span, format!("kind `{name}` is drawn with {} rows", rows.len()), "emit 1 to 16,777,215 rows from the rows pass"); }
    let mesh_kind = name == "Mesh" && k.queries.is_empty();
    let (key_fields, mut shapes) = (if mesh_kind { vec![1] } else { geometry_fields(k) }, Vec::<(usize, Vec<_>)>::new());
    let shape_of = rows.iter().enumerate().map(|(r, row)| {
        let key: Vec<_> = key_fields.iter().filter_map(|i| row.get(*i)).collect();
        shapes.iter().position(|(_, old)| *old == key).unwrap_or_else(|| { shapes.push((r, key)); shapes.len() - 1 })
    }).collect();
    let (surface, trace, mut step_scale) = (k.query(QueryKind::Surface), k.query(QueryKind::Trace), None);
    if k.proof != GeometryProof::Required {
        for expr in [surface, trace].into_iter().flatten().flat_map(|q| emit::References::function(q).step_scales) {
            let v = as_f32(stage0(p, types, expr, opts.overrides)?, expr.span)?;
            if !v.is_finite() || v <= 0.0 || !v.recip().is_finite() { return fail(Code::E602, expr.span, "invalid unproved step scale", "choose a positive finite scale with a finite reciprocal"); }
            if step_scale.replace(v).is_some_and(|old| old != v) { return fail(Code::E003, expr.span, "one geometry query has conflicting step scales", "use the same scale in each unproved block"); }
        }
    }
    let mut domain = cache::kind_key(p, k, luts)?;
    if !p.bakes.is_empty() {
        let geom: Vec<_> = [surface, trace].into_iter().flatten().collect();
        let (helpers, _) = emit::reachable(p, &geom, &[]);
        for name in geom.into_iter().chain(helpers).flat_map(|f| emit::References::function(f).texture_names).collect::<std::collections::BTreeSet<_>>() {
            if let Some(bake) = p.bakes.get(name) { domain.update(&cache::fingerprint(bake, bake.texel.name.span)?).update(cache::certificate(p, &bake.texel)?.as_bytes()); }
        }
    }
    let fixed = if mesh_kind {
        for row in rows { mesh_asset_of(k, meshes, row)?; }
        Some(shapes.iter().map(|&(row, _)| { let m = mesh_asset_of(k, meshes, &rows[row])?; Ok(lip::Derived { lo: m.lo.map(|x| x.next_down().into()), hi: m.hi.map(|x| x.next_up().into()), l: 0., evals: 0 }) }).collect::<Res<_>>()?)
    } else { None };
    let guard_key = trace.filter(|_| surface.is_none() && k.query(QueryKind::Visible).is_none() && k.proof == GeometryProof::Required).and_then(|f| {
        let (helpers, constants) = emit::reachable(p, &[f], &[]);
        let mutable = p.schedule.is_some_and(|s| s.passes.iter().any(|pass| pass.verb.name == "run_laws"))
            || constants.iter().any(|n| p.param_slot(n).is_some() || p.runtime_constant(n) || !loft_eval::guard::supports_expr(types, &p.consts[n.as_str()].value))
            || std::iter::once(f).chain(helpers).any(|f| {
                let refs = emit::References::function(f);
                f.raw.is_some() || !loft_eval::guard::supports_block(types, &f.body) || !refs.texture_names.is_empty() || !refs.scans.is_empty()
                    || refs.names.iter().any(|&(n, _)| p.kinds.contains_key(n) || n == "time")
                    || refs.calls.iter().any(|c| !p.fns.contains_key(c.name.as_str()) && !matches!(c.name.as_str(),
                        "abs" | "clamp" | "cos" | "sin" | "sqrt" | "min" | "max" | "length" | "distance" | "dist" | "dot" | "cross" | "f32" | "select" | "mix" | "step" | "smoothstep" | "coords" | "inv" | "vec2" | "vec3" | "vec4" | "vec2f" | "vec3f" | "vec4f" | "rgb" | "saturate" | "normalize"))
            });
        if mutable { return None; }
        let mut key = domain.clone();
        key.update(include_bytes!("../../../loft-eval/src/guard.rs")).update(include_bytes!("../../../loft-eval/src/guard_range.rs"));
        for (n, v) in opts.overrides { key.update(&(n.len() as u64).to_le_bytes()).update(n.as_bytes()).update(&v.to_le_bytes()); }
        Some(key)
    });
    Ok(KindPlan { id, t, k, mesh_kind, shapes, shape_of, surface, trace, step_scale, domain, fixed, guard_key })
}

struct ShapeBounds { proxy: lip::Derived, guard: Option<lip::Derived> }

fn derive_all(p: &Prog<'_>, types: &[Ty], opts: &CompileOptions<'_>, tables: &Tables, luts: &[Lut], plans: &mut [KindPlan<'_, '_>]) -> Res<Vec<(Vec<ShapeBounds>, f64)>> {
    let shared: &[KindPlan<'_, '_>] = plans;
    let jobs: Vec<(usize, usize)> = shared.iter().enumerate().filter(|(_, pl)| pl.fixed.is_none()).flat_map(|(i, pl)| (0..pl.shapes.len()).map(move |s| (i, s))).collect();
    let (next, workers) = (std::sync::atomic::AtomicUsize::new(0), std::thread::available_parallelism().map_or(1, |n| n.get()).min(jobs.len()));
    let done: Vec<Vec<(usize, Res<ShapeBounds>, f64)>> = std::thread::scope(|sc| {
        (0..workers).map(|_| sc.spawn(|| {
            let (mut iv, mut out) = (Eval::<Iv>::new(p, types, tables.clone(), opts.overrides), vec![]);
            iv.luts = luts;
            loop {
                let j = next.fetch_add(1, std::sync::atomic::Ordering::Relaxed);
                let Some(&(i, s)) = jobs.get(j) else { break };
                let (pl, began) = (&shared[i], std::time::Instant::now());
                let (r, key) = (&pl.shapes[s].0, &pl.shapes[s].1);
                let res = cache::derive(opts.cache, &pl.domain, key, pl.k.name.span, || match (pl.surface, pl.trace) {
                    (Some(f), _) => lip::derive_surface(&mut iv, f, pl.t, *r, pl.k.name.span),
                    (None, Some(f)) if pl.step_scale.is_some() => iv.unproved_bounds(f, pl.t, *r, pl.k.name.span),
                    (None, Some(f)) => lip::derive(&mut iv, f, pl.t, *r, pl.k.name.span),
                    (None, None) => unreachable!("checked: trace or surface"),
                }).and_then(|proxy| {
                    let guard = if let (Some(gk), Some(f)) = (&pl.guard_key, pl.trace) && loft_eval::guard::stored_transforms_exact(key) {
                        Some(cache::derive(opts.cache, gk, key, pl.k.name.span, || loft_eval::guard::derive(&mut iv, f, pl.t, *r, pl.k.name.span, &proxy, pose_field(pl.k).is_some()))?)
                    } else { None };
                    Ok(ShapeBounds { proxy, guard })
                });
                out.push((j, res, began.elapsed().as_secs_f64()));
            }
            out
        })).collect::<Vec<_>>().into_iter().map(|h| h.join().expect("derive thread")).collect()
    });
    let mut results: Vec<Option<(Res<ShapeBounds>, f64)>> = (0..jobs.len()).map(|_| None).collect();
    for (j, r, seconds) in done.into_iter().flatten() { results[j] = Some((r, seconds)); }
    let mut results = results.into_iter();
    plans.iter_mut().map(|pl| match pl.fixed.take() {
        Some(fixed) => Ok((fixed.into_iter().map(|proxy| ShapeBounds { proxy, guard: None }).collect(), 0.)),
        None => {
            let mut seconds = 0.;
            let derived: Res<Vec<_>> = (0..pl.shapes.len()).map(|_| { let (r, s) = results.next().expect("one result per job").expect("job ran"); seconds += s; r }).collect();
            derived.map(|d| (d, seconds / workers.max(1) as f64))
        }
    }).collect()
}

impl KindPlan<'_, '_> {
    fn pack(&self, rows: &[Vec<RowVal>], meshes: &[gltf::Mesh], derived: &[ShapeBounds], derive_s: f64, guard_words: std::ops::Range<usize>, instances: &mut Vec<Instance>) -> Res<(KindTable, KindReport)> {
        let (k, name, pose, mut words, mut lips) = (self.k, &self.k.name.name, pose_field(self.k), vec![], vec![]);
        let evals = derived.iter().map(|d| u64::from(d.proxy.evals) + d.guard.as_ref().map_or(0, |g| u64::from(g.evals))).sum();
        for (r, row) in rows.iter().enumerate() {
            let (d, mut lo, mut hi) = (&derived[self.shape_of[r]].proxy, [f32::INFINITY; 3], [f32::NEG_INFINITY; 3]);
            let x = if let Some(RowVal::X(x)) = pose.map(|i| &row[i]) { *x } else { eval::Rigid::yaw([0.0; 3], 0.0) };
            for c in 0..8 {
                let w = transform_point(&x, [0, 1, 2].map(|i| if c >> i & 1 == 0 { d.lo[i] as f32 } else { d.hi[i] as f32 }));
                for i in 0..3 { lo[i] = lo[i].min(w[i]); hi[i] = hi[i].max(w[i]); }
            }
            pack_row(row, [lo, hi], self.step_scale.map_or(d.l as f32, f32::recip), &mut words);
            lips.push(d.l as f32);
            instances.push(Instance { lo, hi, kind: self.id as u32, row: r as u32 });
        }
        let draw = if self.mesh_kind {
            let mut vertices = 0;
            for row in rows {
                let n = u32::try_from(mesh_asset_of(k, meshes, row)?.triangles.len()).ok().and_then(|n| n.checked_mul(3)).ok_or_else(|| Diag::new(Code::E602, k.name.span, "mesh vertex count exceeds u32", "split the mesh"))?;
                vertices = vertices.max(n);
            }
            Draw::Mesh { vertices }
        } else {
            match (self.surface, k.query(QueryKind::Visible)) {
                (Some(s), _) => {
                    let g = s.attrs.iter().find(|a| a.name.name == "grid").expect("checked grid");
                    let n = |e: &Expr| { let ExprKind::Num { value, .. } = e.kind else { unreachable!("checked literal") }; value as u32 };
                    Draw::Surface { nu: n(&g.args[0]), nv: n(&g.args[1]) }
                }
                (None, Some(_)) => Draw::Analytic, (None, None) => Draw::Traced,
            }
        };
        let report = KindReport {
            name: name.to_string(), proof: k.proof, rows: rows.len(), shapes: self.shapes.len(),
            l_min: lips.iter().copied().fold(f32::INFINITY, f32::min).into(), l_max: lips.iter().copied().fold(0.0, f32::max).into(),
            evals, cache_hits: derived.iter().filter(|d| d.proxy.evals == 0 && d.guard.as_ref().is_none_or(|g| g.evals == 0)).count(), guard_words, derive_s, draw,
        };
        Ok((KindTable { name: name.to_string(), module: self.id, stride: (words.len() / rows.len()) as u32, rows: words, n_rows: rows.len() as u32, lipschitz: lips, draw, reads: vec![] }, report))
    }
}

pub(super) fn pack_row(row: &[RowVal], bounds: [[f32; 3]; 2], l: f32, out: &mut Vec<f32>) { pack(row, out); out.extend(bounds.into_iter().flatten().chain([l])); }

fn pack_luts(meshes: &[gltf::Mesh], luts: &[Lut], tiled_world: bool) -> (Vec<f32>, Vec<emit::LutRef>) {
    let mut lut_words = if tiled_world { vec![0.0; 12] } else { vec![] };
    lut_words.extend(gltf::words(meshes));
    let (mut lut_refs, mut off) = (vec![], lut_words.len().div_ceil(12) as u32);
    for l in luts { lut_refs.push(emit::LutRef { name: l.name.clone(), offset: off, n: l.frames.len() as u32, lo: l.lo, hi: l.hi }); off += l.frames.len() as u32; }
    lut_words.resize(lut_words.len().next_multiple_of(12), 0.);
    lut_words.extend(luts.iter().flat_map(|l| l.frames.iter().flatten().copied()));
    (lut_words, lut_refs)
}
