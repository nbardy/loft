//! Shared world lowering for the authored path schedules.
use super::{Emitter, KindModule, LUTS, References, fn_symbol, reachable, tpl};
use loft_check::{Prog, program::{Draw, KindTable, abi}};
pub use loft_check::paths::{Integrator, PathTrace, WorldResources, cpu};
use loft_ir::{Code, Diag, Res, Span};
use loft_parse::ast::{FnDecl, QueryKind, Ty};
use std::{collections::BTreeSet, fmt::Write};

pub(super) enum WorldStorage { Screen, Tiled }

pub(super) fn declarations(text: &str) -> BTreeSet<&str> {
    text.lines().filter_map(|line| {
        ["struct ", "fn ", "const "].iter().find_map(|p| line.strip_prefix(p))?
            .split(|c: char| !(c.is_ascii_alphanumeric() || c == '_')).next()
    }).collect()
}

fn namespace(text: &str, kind: usize) -> String {
    let (names, mut out) = (declarations(text), String::with_capacity(text.len()));
    for token in text.split_inclusive(|c: char| !(c.is_ascii_alphanumeric() || c == '_')) {
        if names.contains(token.trim_end_matches(|c: char| !(c.is_ascii_alphanumeric() || c == '_'))) { let _ = write!(out, "kind{kind}_"); }
        out.push_str(token);
    }
    out
}

pub(super) fn emit_world(em: &mut Emitter<'_, '_>, kinds: &[KindTable], queries: &[KindModule], spectral: bool, storage: WorldStorage, roots: &[&FnDecl], span: Span) -> Res<()> {
    let p = em.p;
    let (helpers, _) = reachable(p, roots, &[]);
    let calls: Vec<_> = roots.iter().chain(&helpers).flat_map(|f| References::function(f).calls).filter(|c| !p.fns.contains_key(c.name.as_str())).collect();
    let material = calls.iter().any(|c| c.name == "material");
    let (prefix, buffer, base) = match storage {
        WorldStorage::Screen => ([crate::BVH_WGSL, include_str!("../../../../stdlib/render/world_storage.wgsl"), LUTS].as_slice(), "world_words", "i"),
        WorldStorage::Tiled => ([crate::BVH_TRAVERSAL, include_str!("../../../../stdlib/render/tiled_world.wgsl")].as_slice(), "luts", "bitcast<u32>(luts[0]) + i"),
    };
    for s in prefix.iter().copied().chain([include_str!("../../../../stdlib/render/world_queries.wgsl"), loft_check::bsdf::VOLUME_STEP_WGSL, include_str!("../../../../stdlib/render/world_medium.wgsl")]) {
        em.out.push_str(s);
    }
    let payload = |name| p.structs.get(name).ok_or_else(|| Diag::new(Code::E011, span, format!("missing World payload `{name}`"), "import stdlib::lighting::world"));
    for name in ["Ray", "Hit", "Sigma", "Vol"] { payload(name)?; super::table_struct(em, &format!("loft_type_{name}"), name, None); }
    let vol = payload("Vol")?;
    let radiance = &vol.1.first().ok_or_else(|| Diag::new(Code::E003, vol.0.span, "Vol has no radiance field", "use the Vol payload from stdlib::lighting::world"))?.ty;
    if em.resolve(radiance) == Ty::VecN(3) { em.out.push_str(include_str!("../../../../stdlib/render/world_rgb_medium.wgsl")); }
    if let Some(call) = calls.iter().find(|c| matches!(c.name.as_str(), "light" | "pick_light")) {
        payload("Lit")?;
        if em.resolve(radiance) != Ty::VecN(3) {
            return Err(Diag::new(Code::E405, call.span, "World lamps need Radiance = rgb", "supply a lamp sampler for the schedule's custom radiance"));
        }
        super::table_struct(em, "loft_type_Lit", "Lit", None);
        let count = match storage { WorldStorage::Screen => "arrayLength(&world_lamps)", WorldStorage::Tiled => "bitcast<u32>(luts[4])" };
        em.out += &tpl(include_str!("../../../../stdlib/render/world_lights.wgsl"), &[("COUNT", count)]);
    }
    let (mut local, mut field, mut eval, mut isect, mut optics) = (vec![], vec![], vec![], vec![], vec![]);
    let mut world_eval = vec![];
    for (i, (kind, module)) in kinds.iter().zip(queries).enumerate() {
        let decl = p.kinds[kind.name.as_str()];
        if matches!(kind.draw, Draw::Surface { .. } | Draw::Mesh { .. }) {
            return Err(Diag::new(Code::E405, decl.name.span, "path schedules require trace geometry for every drawable", "supply a trace kind or use the raster schedule for surfaces and mesh assets"));
        }
        let mut query = em.kind_row(decl, buffer, base);
        query.push_str(&module.queries);
        em.out.push_str(&namespace(&query, i));
        em.sampled_bakes.extend(module.sampled_bakes.iter().cloned());
        local.push(format!("\n    case {i}u: {{ let row = kind{i}_load_row(at); return loft_xf_pt(loft_xf_inv(kind{i}_loft_pose(row)), point); }}"));
        field.push(format!("\n    case {i}u: {{ let row = kind{i}_load_row(at); return kind{i}_q_trace(row, loft_xf_pt(loft_xf_inv(kind{i}_loft_pose(row)), point)); }}"));
        let hit = match kind.draw {
            Draw::Analytic => format!("let row = kind{i}_load_row(at); let xf = loft_xf_inv(kind{i}_loft_pose(row)); let t = kind{i}_q_visible(row, loft_xf_pt(xf, ray.o + ray.t0 * ray.d), loft_xf_vec(xf, ray.d)); let hit = ray.t0 + t; return select(-1.0, hit, t >= 0.0 && hit >= span.x && hit <= span.y);"),
            Draw::Traced => "return loft_bvh_march(leaf, LoftRay(ray.o, ray.d, span.x, span.y), world_word(b + 6u));".into(),
            Draw::Surface { .. } | Draw::Mesh { .. } => unreachable!("raster-only geometry refused above"),
        };
        isect.push(format!("case {i}u: {{ {hit} }}"));
        let uv = if decl.query(QueryKind::Material).expect("draw material").params.len() == 4 { ", vec2<f32>(0.0)" } else { "" };
        let mat = format!("\n    case {i}u: {{\n      let row = kind{i}_load_row(h.at);\n      let xf = loft_xf_inv(kind{i}_loft_pose(row));\n      let b = kind{i}_q_material(row, loft_xf_pt(xf, h.p), loft_xf_vec(xf, select(-h.n, h.n, h.entering)){uv});");
        eval.push(format!("{mat}\n      return kind{i}_eval_bsdf(b, h.n, wo, wi);\n    }}"));
        if material {
            let uv = if uv.is_empty() { "" } else { ", h.uv" };
            world_eval.push(format!("case {i}u: {{ let row = kind{i}_load_row(at); let xf = loft_xf_inv(kind{i}_loft_pose(row));\n      let b = kind{i}_q_material(row, h.local_p, loft_xf_vec(xf, h.n){uv});\n      return kind{i}_eval_bsdf(b, n, wo, wi); }}"));
        }
        if spectral {
            let layout = super::material_layout(p, decl)?;
            let f = |j, zero| layout.first_field(|i, name| has_dispersion_fields(em, p.fns[name]).then(|| format!("b.l{i}_{j}")), zero);
            if let Some(base) = f(0, "0.0") {
                let (disp, absorb) = (f(1, "0.0").expect("spectral lobe"), f(2, "vec3<f32>(0.0)").expect("spectral lobe"));
                optics.push(format!("{mat}\n      return Optics({base}, {disp}, {absorb});\n    }}"));
            }
        }
    }
    em.out += &tpl(include_str!("../../../../stdlib/render/world_dispatch.wgsl"), &[
        ("LOCAL", &local.join("\n")), ("FIELD", &field.join("\n")), ("INTERSECT", &isect.join("\n")), ("EVAL", &eval.join("\n")),
    ]);
    if material { em.out += &tpl(include_str!("../../../../stdlib/render/world_material.wgsl"), &[("EVAL", &world_eval.join("\n"))]); }
    if spectral { em.out += &tpl(include_str!("../../../../stdlib/render/world_optics.wgsl"), &[("OPTICS", &optics.join("\n"))]); }
    Ok(())
}

fn has_dispersion_fields(em: &Emitter<'_, '_>, lobe: &FnDecl) -> bool {
    let [ior, dispersion, absorption, _, _, _] = lobe.params.as_slice() else { return false };
    [ior, dispersion, absorption].into_iter().zip([("ior", Ty::F32), ("dispersion", Ty::F32), ("absorption", Ty::VecN(3))])
        .all(|(p, (role, ty))| p.name.name == role && p.ty.as_ref().is_some_and(|t| em.resolve(t) == ty))
}

fn linked_template<'a>(p: &Prog<'a>, span: Span, template: &str, slots: &[(&str, &str)], helpers: &mut Vec<&'a str>) -> Res<String> {
    let owned = slots.iter().map(|&(slot, name)| { let key = p.linked(span, name)?; helpers.push(key); Ok((slot, fn_symbol(key))) }).collect::<Res<Vec<_>>>()?;
    Ok(tpl(template, &owned.iter().map(|(s, v)| (*s, v.as_str())).collect::<Vec<_>>()))
}

pub fn module(mut em: Emitter<'_, '_>, kinds: &[KindTable], queries: &[KindModule], path: &PathTrace, entry: &str) -> Res<String> {
    let p = em.p;
    let f = p.fns.get(entry).ok_or_else(|| Diag::new(Code::E011, Span::NONE, format!("missing path function {entry}"), "load the selected engine recipe"))?;
    let (span, spectral) = (f.name.span, matches!(path.integrator, Integrator::Spectral));
    let mut helper = vec![p.linked(span, "sky_dome")?];
    em.header(abi::NONCE_PLACEHOLDER);
    emit_world(&mut em, kinds, queries, spectral, WorldStorage::Screen, &[f], span)?;
    em.out += &linked_template(p, span, include_str!("../../../../stdlib/render/world_path.wgsl"), &[
        ("RESERVOIR_ADD", "reservoir_add"), ("RESERVOIR_SCALE", "reservoir_scale"), ("RESERVOIR_REUSE", "reservoir_reuse"),
    ], &mut helper)?;
    let [radius, focus] = path.lens;
    let _ = writeln!(em.out, "const LENS_RADIUS: f32 = {}; const FOCUS: f32 = {};", super::f32_lit(f64::from(radius)), super::f32_lit(f64::from(focus)));
    let convert = if spectral {
        for name in ["spectral_path", "spectral_xyz"] { helper.push(p.linked(span, name)?); }
        em.out += &linked_template(p, span, include_str!("../../../../stdlib/render/spectral_path.wgsl"), &[
            ("SPECTRAL_TRANSITION", "spectral_transition"), ("SPECTRAL_IOR", "spectral_ior"), ("SPECTRAL_BAND", "spectral_band"),
        ], &mut helper)?;
        emit_deposit(&mut em, p.linked(span, "deposit_caustic")?)?;
        let display = p.linked(span, "agx_display")?;
        helper.push(display);
        format!("{}(sum / f32(samples))", fn_symbol(display))
    } else { "path_aces(sum / f32(samples))".to_owned() };
    let (fns, consts) = reachable(p, &[f], &helper);
    em.library(&fns, &consts);
    em.func(f, &fn_symbol(entry));
    em.sampled_textures();
    em.out += &tpl(include_str!("../../../../stdlib/render/screen_pass.wgsl"), &[
        ("ENTRY", &fn_symbol(entry)), ("BOUNCES", &path.bounces.to_string()), ("CONVERT", &convert),
    ]);
    Ok(em.out)
}

fn emit_deposit(em: &mut Emitter<'_, '_>, key: &str) -> Res<()> {
    let kernel = em.p.kernels.get(key).ok_or_else(|| Diag::new(Code::E011, Span::NONE, "missing deterministic deposit kernel", "load the kernel used by the path recipe"))?;
    let Some(table) = kernel.f.params.first() else { return Err(Diag::new(Code::E003, kernel.f.name.span, "deposit needs a table", "use deposit_caustic(bins, bin, flux)")); };
    if kernel.writes.get(&table.name.name) != Some(&loft_parse::ast::Determinism::Det) || kernel.writes.len() != 1 || table.name.name != "bins" {
        return Err(Diag::new(Code::E504, kernel.f.name.span, "caustic deposit requires one deterministic table named bins", "use integer atomic accumulation"));
    }
    let mut f = kernel.f.clone();
    f.params.remove(0);
    em.func(&f, "deposit_caustic");
    Ok(())
}
