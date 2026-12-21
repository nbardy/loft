mod lower_passes;
mod schedule;
mod stage0;

use crate::{CompileOptions, Compiled, Prog, Report, check_modules, eval, fail, gltf, parse_all, program::Program, reflect_params, source::Graph};
use loft_eval::as_f32;
use loft_ir::{Code, Diag, Res, Span};
use loft_parse::ast::*;
use std::{collections::{BTreeMap, BTreeSet}, time::Instant};

struct SceneInputs<'a, 's> { modules: &'a [Module], meshes: &'s [gltf::Mesh], src: &'s Graph, opts: CompileOptions<'s> }
struct Timings { clock: Instant, ms: Vec<(&'static str, f64)> }
impl Timings { fn lap(&mut self, name: &'static str) { self.ms.push((name, self.clock.elapsed().as_secs_f64() * 1e3)); self.clock = Instant::now(); } }

pub(super) fn compile(src: &Graph, opts: &CompileOptions<'_>) -> Res<(Program, Report, Compiled)> {
    let (mut timings, mut modules) = (Timings { clock: Instant::now(), ms: vec![] }, parse_all(src)?);
    let meshes = gltf::lower(src, &mut modules)?;
    let resolved = opts.overrides.iter().map(|(n, v)| Ok((param_key(&modules, n)?, *v))).collect::<Res<Vec<_>>>()?;
    let opts = &CompileOptions { overrides: &resolved, ..*opts };
    apply_overrides(&mut modules, opts.overrides)?;
    timings.lap("parse+ad");

    let mut types = vec![];
    check_modules(&mut modules, &mut types)?;
    let p = Prog::index(&modules)?;
    check_scene(&p, &types, opts.overrides)?;
    timings.lap("check");
    let mut schedule = schedule::resolve(&p, &modules, &mut types, src, opts)?;
    timings.lap("schedule");
    let input = SceneInputs { modules: &modules, meshes: &meshes, src, opts: *opts };
    let mut scene = stage0::evaluate(&p, &mut types, &input, &mut schedule, &mut timings)?;
    let lower_passes::LoweredPasses { bakes, dispatches, modules: shader_modules, passes, module_caps } =
        lower_passes::lower(&p, &types, &input, &mut schedule, &mut scene, &mut timings)?;
    let schedule::Schedule { drawn, compute, path, camera, sun, shadow_size, shadow_clock, shadow_trigger, .. } = schedule;
    let stage0::Stage0Scene { tables, luts, params, segments, lut_words, kinds, instances, reports, .. } = scene;
    let program = Program { segments, param_ranges: reflect_params(&p, &types)?, bakes, path, dispatches, modules: shader_modules, kinds, instances, camera, sun, params, shadow_size, luts: lut_words, passes, shadow_clock, shadow_trigger, module_caps, compute: compute.clone() };
    let drawn = drawn.iter().map(|d| (p.kind_index(d), d.to_string())).collect();
    Ok((program, Report { kinds: reports, ms: timings.ms }, Compiled { modules, types, tables, luts, drawn, meshes, compute }))
}

/// The declaration key of the `param` an author names on the command line (`--set NAME=V`, `--live NAME=V`).
pub fn param_key(modules: &[Module], name: &str) -> Res<String> {
    if let Some((base, field)) = name.split_once('.') {
        return Ok(format!("{}.{field}", param_key(modules, base)?));
    }
    let params: BTreeMap<&str, &ConstDecl> = modules.iter().flat_map(|m| &m.items).filter_map(|it| if let Item::Const(c) = it && c.comptime { Some((c.name.name.as_str(), c)) } else { None }).collect();
    let keys: BTreeSet<&str> = modules.iter().flat_map(|m| &m.links).filter(|(a, k)| a == name && params.contains_key(k.as_str())).map(|(_, k)| k.as_str()).chain(params.contains_key(name).then_some(name)).collect();
    let mut found = keys.iter().map(|k| params[k]);
    match (found.next(), found.next()) {
        (Some(c), None) => Ok(c.name.name.clone()),
        (None, _) => Ok(name.to_owned()),
        (Some(first), Some(second)) => {
            let mut d = Diag::new(Code::E011, first.name.span, format!("`{name}` names {} different parameters", keys.len()),
                "declare the parameter once, `pub` in one module, and import it where it is read");
            for c in std::iter::once(second).chain(found) { d = d.note(c.name.span, "another parameter with this name"); }
            Err(d)
        }
    }
}

fn apply_overrides(modules: &mut [Module], overrides: &[(String, f64)]) -> Res<()> {
    let mut seen = BTreeSet::new();
    for (name, _) in overrides {
        if !seen.insert(name.as_str()) {
            let base = name.split_once('.').map_or(name.as_str(), |(b, _)| b);
            let span = modules.iter().flat_map(|m| &m.items).find_map(|it| if let Item::Const(c) = it && c.comptime && c.name.name == base { Some(c.name.span) } else { None }).unwrap_or(Span::NONE);
            return fail(Code::E602, span, format!("duplicate --set `{name}`"), format!("pass `--set {name}=...` only once"));
        }
    }
    for (name, v) in overrides {
        if name.contains('.') && !v.is_finite() {
            return fail(Code::E602, Span::NONE, format!("invalid parameter override `{name}`"), "supply a finite scalar value");
        }
    }
    for c in modules.iter_mut().flat_map(|m| &mut m.items).filter_map(|it| if let Item::Const(c) = it { Some(c) } else { None }) {
        if c.comptime && let Some((_, v)) = overrides.iter().find(|(n, _)| n == &c.name.name) {
            let ty_name = if let Some(TyExpr::Name(n)) = &c.ty { n.name.as_str() } else { "" };
            let bad = !v.is_finite() || matches!(ty_name, "u32" | "i32") && (v.fract() != 0. || ty_name == "u32" && !(0.0..=u32::MAX as f64).contains(v) || ty_name == "i32" && !(i32::MIN as f64..=i32::MAX as f64).contains(v));
            if bad { return fail(Code::E602, c.name.span, "invalid parameter override", "supply a finite value in the parameter type's domain"); }
            c.value.kind = ExprKind::Num { value: *v, float: !matches!(ty_name, "u32" | "i32"), text: v.to_string(), suffix: NumSuffix::None };
        }
    }
    Ok(())
}

fn check_scene(p: &Prog<'_>, types: &[Ty], overrides: &[(String, f64)]) -> Res<()> {
    for (name, _) in overrides {
        if !p.consts.get(name.as_str()).is_some_and(|c| c.comptime) && p.param_slot(name).is_none() {
            return fail(Code::E011, Span::NONE, format!("`--set {name}`: no scene parameter with this name"), "override a declared `param`");
        }
    }
    for c in p.consts.values() {
        if let Some(range) = &c.range {
            let mut ev: eval::Eval<f32> = eval::Eval::new(p, types, vec![], overrides);
            let x = match overrides.iter().find(|(n, _)| n == &c.name.name) {
                Some((_, v)) => *v as f32,
                None => as_f32(eval::concrete(&ev.expr(&c.value)?, c.value.span)?, c.value.span)?,
            };
            ev.validate_range(&c.name, range, x, c.value.span)?;
        }
    }
    loft_eval::refine::check(p, types, overrides)
}
