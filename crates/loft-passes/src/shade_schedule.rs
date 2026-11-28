use super::{Prog, fail, fn_name_arg, named_arg, require_schedule_fn};
use loft_emit::emit::shade_tiles::{BsdfLight, Lighting, Visibility};
use loft_ir::{Code, Res};
use loft_parse::ast::{Arg, Expr, ExprKind, Geo, PassDecl, Space, Ty};
use std::collections::BTreeSet;

pub(crate) fn lighting<'a>(p: &Prog, types: &mut Vec<Ty>, pass: &'a PassDecl) -> Res<Lighting<'a>> {
    let mut names = BTreeSet::new();
    for arg in &pass.args {
        if let Some(n) = &arg.name && (!["light", "shade", "edges", "sun", "contact"].contains(&n.name.as_str()) || !names.insert(n.name.as_str())) {
            return fail(Code::E003, n.span, format!("unknown or duplicate shade_tiles argument {}", n.name), "use one shade or light callback, a sun direction, optional edges and optional contact");
        }
    }
    let mut pos = pass.args.iter().filter(|a| a.name.is_none());
    if !matches!(pos.next(), Some(Arg { value: Expr { kind: ExprKind::Name(n), .. }, .. }) if n == "Vis64") || pos.next().is_some() {
        return fail(Code::E003, pass.verb.span, "shade_tiles needs one Vis64 input", "pass Vis64 first");
    }
    let visibility = match named_arg(pass, "edges") {
        None => Visibility::Center,
        Some(e) => match if let ExprKind::Name(n) = &e.kind { n.as_str() } else { "" } {
            "none" => Visibility::Center,
            "coverage" => Visibility::Coverage,
            "taps" => Visibility::SubpixelEdges,
            _ => return fail(Code::E602, e.span, "shade_tiles edges must be none, coverage or taps", "use edges: coverage for analytic edge antialiasing or edges: taps for four rays per edge pixel"),
        },
    };
    let contact = match named_arg(pass, "contact") {
        None => false,
        Some(e) => if let ExprKind::Bool(b) = e.kind { b } else {
            return fail(Code::E602, e.span, "shade_tiles contact must be true or false", "use contact: true for deep crevice AO and soft contact shadows");
        },
    };
    match (names.contains("light"), names.contains("shade"), visibility) {
        (true, false, Visibility::SubpixelEdges) => fail(Code::E003, pass.verb.span, "edges: taps needs a shade callback", "use shade: callback, or edges: coverage with light:"),
        (true, false, visibility) => Ok(Lighting::Bsdf(BsdfLight { callback: fn_name_arg(p, pass, "light")?, contact }, visibility)),
        (false, true, visibility) => {
            if contact {
                return fail(Code::E003, pass.verb.span, "contact: true needs a light callback", "use light: callback with contact: true");
            }
            let callback = fn_name_arg(p, pass, "shade")?;
            let dir = Ty::Geo(Geo::Dir, Space::Named("World".into()));
            require_schedule_fn(p, types, callback, pass.verb.span,
                (&[Ty::Struct("World".into()), Ty::Struct("Hit".into()), dir, Ty::Bool, Ty::VecN(2)], Ty::VecN(3)),
                "write fn shade(w: World, h: Hit, wo: d3@World, ink: bool, px: v2) -> rgb")?;
            Ok(Lighting::World { callback, visibility })
        }
        (true, true, _) | (false, false, _) => fail(Code::E003, pass.verb.span, "shade_tiles needs either light or shade", "use shade: callback for World queries and subpixel coverage"),
    }
}

#[cfg(test)]
mod tests {
    use crate::program::Pass;
    use loft_ir::Code;
    use std::path::Path;

    #[test]
    fn tiled_world_callback_keeps_raster_passes() {
        let root = Path::new(env!("CARGO_MANIFEST_DIR")).join("../..").canonicalize().unwrap();
        let (fixture, entry) = (include_str!("../../../stdlib/engines/capsules.loft"), root.join("stdlib/engines/capsules.loft"));
        let scene = format!("use stdlib::lighting::world::*\n{fixture}")
            .replace("schedule Main {", "fn probe(w: World, h: Hit, wo: d3@World, ink: bool, px: v2) -> rgb { visible(w, h.p, h.p) }\nschedule Main {")
            .replace("light: sun_sky", "shade: probe, edges: taps");
        let src = crate::source::Graph::text(&root, &entry, &scene);
        let (program, _, compiled) = crate::compile(&src, &[("count".into(), 1.0)]).unwrap_or_else(|e| panic!("{}", e.render(&src)));
        let labels: Vec<_> = program.passes.iter().map(|p| format!("{p:?}")).collect();
        assert!(matches!(&program.passes[..], [Pass::Authored(_), Pass::Vis(_), Pass::Authored(_), Pass::Shade(_), Pass::Authored(_)]), "{labels:?}");
        assert!(program.path.is_none() && program.modules[0].wgsl.contains(", hit, wo, false, px)"));
        assert!(crate::bundle::lower(&program, &compiled, (64, 64), |_, _| vec![0; 256]).is_ok());
        assert_eq!(crate::compile(&crate::source::Graph::text(&root, &entry, &scene.replace("edges: taps", "edges: four")), &[]).err().unwrap().code, Code::E602);
        for scene in [scene.replace("edges: taps", "edges: coverage"), format!("use stdlib::lighting::world::*\n{fixture}").replace("light: sun_sky", "light: sun_sky, edges: coverage")] {
            let src = crate::source::Graph::text(&root, &entry, &scene);
            let (program, _, compiled) = crate::compile(&src, &[("count".into(), 1.0)]).unwrap_or_else(|e| panic!("{}", e.render(&src)));
            assert!(program.modules[0].wgsl.contains("loft_coverage_alpha(px, v, near.y != 0u)"));
            assert!(crate::bundle::lower(&program, &compiled, (64, 64), |_, _| vec![0; 256]).is_ok());
        }
        let enhanced = fixture
            .replace("light: sun_sky", "light: sun_sky_deep, contact: true")
            .replace("tonemap_aces(ColorHdr, sky: sky_color)", "tonemap_aces(ColorHdr, sky: sky_color, aa: true)");
        let src = crate::source::Graph::text(&root, &entry, &enhanced);
        let (program, _, compiled) = crate::compile(&src, &[("count".into(), 1.0)]).unwrap_or_else(|e| panic!("{}", e.render(&src)));
        assert!(program.modules[0].wgsl.contains("loft_shadow(p, n, px) * loft_contact_shadow"));
        assert!(program.modules[0].wgsl.contains("min(ao, loft_screen_ao(p, n, px))"));
        assert!(program.modules.iter().any(|m| m.wgsl.contains("l_range < max(0.0312")));
        assert!(crate::bundle::lower(&program, &compiled, (64, 64), |_, _| vec![0; 256]).is_ok());
        assert_eq!(crate::compile(&crate::source::Graph::text(&root, &entry, &fixture.replace("light: sun_sky", "light: sun_sky, contact: 1")), &[]).err().unwrap().code, Code::E602);
    }
}
