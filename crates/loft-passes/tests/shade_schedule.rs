use loft_ir::Code;
use loft_passes::program::Pass;
use std::path::Path;

#[test]
fn tiled_world_callback_keeps_raster_passes() {
    let root = Path::new(env!("CARGO_MANIFEST_DIR")).join("../..").canonicalize().unwrap();
    let (fixture, entry) = (include_str!("../../../stdlib/engines/capsules.loft"), root.join("stdlib/engines/capsules.loft"));
    let scene = format!("use stdlib::lighting::world::*\n{fixture}")
        .replace("schedule Main {", "fn probe(w: World, h: Hit, wo: d3@World, ink: bool, px: v2) -> rgb { visible(w, h.p, h.p) }\nschedule Main {")
        .replace("light: sun_sky", "shade: probe, edges: taps");
    let src = loft_passes::source::Graph::text(&root, &entry, &scene);
    let (program, _, compiled) = loft_passes::compile(&src, &[("count".into(), 1.0)]).unwrap_or_else(|e| panic!("{}", e.render(&src)));
    let labels: Vec<_> = program.passes.iter().map(|p| format!("{p:?}")).collect();
    assert!(matches!(&program.passes[..], [Pass::Authored(_), Pass::Vis(_), Pass::Authored(_), Pass::Shade(_), Pass::Authored(_)]), "{labels:?}");
    assert!(program.path.is_none() && program.modules[0].wgsl.contains(", hit, wo, false, px)"));
    assert!(loft_passes::bundle::lower(&program, &compiled, (64, 64), |_, _| vec![0; 256]).is_ok());
    assert_eq!(loft_passes::compile(&loft_passes::source::Graph::text(&root, &entry, &scene.replace("edges: taps", "edges: four")), &[]).err().unwrap().code, Code::E602);
    for scene in [scene.replace("edges: taps", "edges: coverage"), format!("use stdlib::lighting::world::*\n{fixture}").replace("light: sun_sky", "light: sun_sky, edges: coverage")] {
        let src = loft_passes::source::Graph::text(&root, &entry, &scene);
        let (program, _, compiled) = loft_passes::compile(&src, &[("count".into(), 1.0)]).unwrap_or_else(|e| panic!("{}", e.render(&src)));
        assert!(program.modules[0].wgsl.contains("loft_coverage_alpha(px, v, near.y != 0u)"));
        assert!(loft_passes::bundle::lower(&program, &compiled, (64, 64), |_, _| vec![0; 256]).is_ok());
    }
    let enhanced = fixture
        .replace("light: sun_sky", "light: sun_sky_deep, contact: true")
        .replace("tonemap_aces(ColorHdr, sky: sky_color)", "tonemap_aces(ColorHdr, sky: sky_color, aa: true)");
    let src = loft_passes::source::Graph::text(&root, &entry, &enhanced);
    let (program, _, compiled) = loft_passes::compile(&src, &[("count".into(), 1.0)]).unwrap_or_else(|e| panic!("{}", e.render(&src)));
    assert!(program.modules[0].wgsl.contains("loft_shadow(p, n, px) * loft_contact_shadow"));
    assert!(program.modules[0].wgsl.contains("min(ao, loft_screen_ao(p, n, px))"));
    assert!(program.modules.iter().any(|m| m.wgsl.contains("l_range < max(0.0312")));
    assert!(loft_passes::bundle::lower(&program, &compiled, (64, 64), |_, _| vec![0; 256]).is_ok());
    assert_eq!(loft_passes::compile(&loft_passes::source::Graph::text(&root, &entry, &fixture.replace("light: sun_sky", "light: sun_sky, contact: 1")), &[]).err().unwrap().code, Code::E602);
}
