use loft_check::{Prog, check::check};
use loft_emit::emit::{Emitter, paths::{self, Integrator, PathTrace}};
use loft_emit::provenance::{END, OPEN};
use loft_parse::parse;
use naga::valid::{Capabilities, ValidationFlags, Validator};

#[test]
fn world_queries_lower_to_valid_wgsl() {
    let source = concat!(
        "space World\nspace Local\ntype Radiance = rgb\n",
        include_str!("../../../stdlib/lighting/world.loft"),
        "\n",
        include_str!("../../../stdlib/integrators/restir.loft"),
        r#"
fn sky_dome(d: d3@World) -> rgb = rgb(0.0)
fn make_ray(o: v3, d: v3) -> Ray = wgsl(o: v3, d: v3) -> Ray {
    return loft_type_Ray(o, d, 0.001, 100.0, vec2f(0.0));
}
fn key(seed: u) -> RngKey = wgsl(seed: u) -> RngKey { return array<u32, 4>(seed, 1u, 2u, 3u); }
fn at_hit(w: World, h: Hit) -> Bsdf = material(w, h)
fn shade(h: Hit, rng: RngKey) -> rgb {
    let direct = light(0, h.p, rng)
    let picked = pick_light(SceneWorld, h.p, rng)
    let bsdf = at_hit(SceneWorld, h)
    eval_bsdf(bsdf, h.n, direct.wi, picked.wi) + direct.l + picked.l
}
fn probe(o: v3, d: v3, seed: u, bounces: u) -> rgb = shade(trace(make_ray(o, d)), key(seed))
"#,
    );
    let mut m = parse(0, source, &mut 0).unwrap();
    m.links = ["sky_dome", "reservoir_add", "reservoir_scale", "reservoir_reuse"]
        .map(|name| (name.into(), name.into())).into();
    let modules = [m];
    let p = Prog::index(&modules).unwrap();
    let mut types = vec![];
    check(&p, &mut types).unwrap();
    let path = PathTrace { integrator: Integrator::Reference, bounces: 1, lens: [0.0, 1.0], lamps: vec![], worlds: vec![], media: vec![] };
    let wgsl = paths::module(Emitter::new(&p, &types), &[], &[], &path, "probe").unwrap();
    for name in ["loft_material", "loft_light", "loft_pick_light", "loft_eval_material"] {
        assert!(wgsl.matches(&format!("{name}(")).count() >= 2, "{name}");
    }
    let mut chunks = wgsl.split(OPEN);
    let code = std::iter::once(chunks.next().unwrap()).chain(chunks.map(|s| s.split_once(END).unwrap().1));
    let wgsl: String = code.collect();
    let m = naga::front::wgsl::parse_str(&wgsl).unwrap_or_else(|e| panic!("{}", e.emit_to_string(&wgsl)));
    Validator::new(ValidationFlags::all(), Capabilities::default())
        .validate(&m).unwrap_or_else(|e| panic!("{}", e.emit_to_string(&wgsl)));
}
