use loft_check::{Prog, check::check, program::Draw};
use loft_emit::{emit::{Aov, Emitter, emit_kind_module, shade_tiles::{BsdfLight, Lighting, Visibility}, template_module}, naga_ir::{self, lower_fn_module}};
use loft_parse::{ast::Ty, parse};
use loft_emit::provenance::{END, OPEN};
use naga::valid::{Capabilities, ValidationFlags, Validator};

fn checked<'a>(p: &'a Prog<'a>) -> Vec<Ty> {
    let mut types = Vec::new();
    check(p, &mut types).unwrap();
    types
}

// These tests call the emitter below the pass that decodes source spans.
// Check the same shader text the WGSL parser receives in that pass.
fn shader(marked: &str) -> String {
    let mut text = String::with_capacity(marked.len());
    let mut rest = marked;
    while let Some((prefix, chunk)) = rest.split_once(OPEN) {
        text.push_str(prefix);
        let (tag, tail) = chunk.split_once(END).unwrap();
        if tag == "!" { text.push(OPEN); }
        rest = tail;
    }
    text.push_str(rest);
    text
}

fn validate_wgsl(wgsl: &str) {
    let clean = shader(wgsl);
    let module = naga::front::wgsl::parse_str(&clean).unwrap_or_else(|e| panic!("{}\n{clean}", e.emit_to_string(&clean)));
    Validator::new(ValidationFlags::all(), Capabilities::empty()).validate(&module).unwrap_or_else(|e| panic!("{e:#?}\n{clean}"));
}

#[test]
fn const_arrays_and_indexing_lower_both_paths() {
    let source = r#"
const PALETTE: [f; 4] = [0.1, 0.4, 0.7, 1.0]
fn pick(i: u) -> f = PALETTE[2] + PALETTE[i]
"#;
    let modules = [parse(0, source, &mut 0).unwrap()];
    let p = Prog::index(&modules).unwrap();
    let types = checked(&p);
    let wgsl = shader(&template_module(&p, &types, &["pick"], ""));
    assert!(wgsl.contains("const loft_const_PALETTE: array<f32, 4> = array<f32, 4>"), "{wgsl}");
    validate_wgsl(&wgsl);
    let ir = lower_fn_module(&p, &types, &[p.fns["pick"]]).unwrap();
    naga_ir::validate(&ir.module).unwrap();
}

#[test]
fn template_and_callbacks_share_structs_and_aliases_but_still_emit_dependencies() {
    let source = r#"
struct Atom { weight: f }
struct Pair { left: Atom, right: Atom }
struct Packet { pair: Pair }
fn relay(value: Packet) -> Packet = value
"#;
    let modules = [parse(0, source, &mut 0).unwrap()];
    let p = Prog::index(&modules).unwrap();
    let types = checked(&p);
    let body = r#"
// struct loft_type_Atom { weight: u32 }
/* outer /* nested */ alias loft_type_Atom = u32; */
struct PairData { left: loft_type_Atom, right: loft_type_Atom }
alias/* shared */loft_type_Pair = PairData;
  struct
    loft_type_Packet { pair: loft_type_Pair }
"#;
    let wgsl = shader(&template_module(&p, &types, &["relay"], body));
    assert!(wgsl.ends_with(body));
    assert!(!wgsl.contains("struct loft_type_Pair "));
    assert!(!wgsl.contains("struct loft_type_Packet "));
    validate_wgsl(&wgsl);
}

#[test]
fn gpu_structs_named_args_and_grouped_params_lower_both_paths() {
    let source = r#"
struct Inner { bias: f = 0.25 }
struct LookCfg { exposure: f = 0.1, contrast: f = 1.1, tint: rgb = rgb(1.0), inner: Inner = Inner { bias: 0.5 } }
struct Rig { exposure: f = 0.15, contrast: f = 1.18, tint: rgb = rgb(1.0, 0.9, 0.8) }
param rig: Rig = Rig { exposure: 0.15, contrast: 1.18, tint: [1.0, 0.9, 0.8] }
fn scale(x: f, factor: f) -> f = x * factor
fn make_cfg(e: f) -> LookCfg = LookCfg { contrast: scale(factor: 1.5, x: e), exposure: e }
fn read_rig(r: Rig) -> rgb = r.tint * r.contrast + vec3f(rig.exposure)
fn probe(e: f) -> rgb {
    let c = make_cfg(e)
    read_rig(rig) + c.tint * c.inner.bias
}
"#;
    let modules = [parse(0, source, &mut 0).unwrap()];
    let p = Prog::index(&modules).unwrap();
    let types = checked(&p);
    // The prelude already owns the parameter binding.
    let wgsl = shader(&template_module(&p, &types, &["probe"], ""));
    assert!(wgsl.contains("struct loft_type_Inner"));
    assert!(wgsl.contains("struct loft_type_LookCfg"));
    assert!(wgsl.contains("struct loft_type_Rig"));
    assert!(wgsl.contains("loft_params["));
    validate_wgsl(&wgsl);
    let ir = lower_fn_module(&p, &types, &[p.fns["probe"]]).unwrap();
    naga_ir::validate(&ir.module).unwrap();
}

#[test]
fn with_normal_and_space_constructors_lower_cleanly() {
    let source = r#"
space World
space Local
lobe lambert(albedo: rgb, n: rgb, v: rgb, l: rgb) {
    let ndl = max(dot(n, l), 0.0)
    vec4f(albedo * ndl, 1.0)
}
lobe coat(strength: f, n: rgb, v: rgb, l: rgb) {
    let ndl = max(dot(n, l), 0.0)
    vec4f(vec3f(strength * ndl), 1.0)
}
fn light_one(b: Bsdf, n: rgb, v: rgb, l: rgb, sh: f, ao: f) -> rgb = eval_bsdf(b, n, v, l) * sh * ao
fn make_dir(x: f, y: f, z: f) -> d3@World = d3(x, y, z)@World
fn make_norm(raw: v3) -> n3@World = n3(raw)@World
kind Demo @Local (pos: xf@Local>World, r: f) {
    trace(p) = length(coords(p)) - r
    material(p, n) {
        let bumped = normalize(coords(n) + vec3f(0.1, 0.0, 0.0))
        with_normal(bumped, lambert(vec3f(0.5))) + coat(0.2)
    }
}
"#;
    let mut m = parse(0, source, &mut 0).unwrap();
    m.links = [("light_one".into(), "light_one".into())].into();
    let modules = [m];
    let p = Prog::index(&modules).unwrap();
    let types = checked(&p);
    let wgsl = shader(&template_module(&p, &types, &["make_dir", "make_norm"], ""));
    assert!(wgsl.contains("normalize(vec3<f32>("));
    validate_wgsl(&wgsl);
    let ir = lower_fn_module(&p, &types, &[p.fns["make_dir"], p.fns["make_norm"]]).unwrap();
    naga_ir::validate(&ir.module).unwrap();
    let shading = BsdfLight { callback: "light_one", contact: false };
    let km = emit_kind_module(
        Emitter::new(&p, &types),
        p.kinds["Demo"],
        Lighting::Bsdf(shading, Visibility::Center),
        Draw::Traced,
        (Aov::Beauty, false),
        None,
        &loft_ir::Sources::default(),
    ).unwrap();
    let kind_wgsl = shader(&km.source(&p));
    assert!(kind_wgsl.contains("n0: vec3<f32>"));
    assert!(kind_wgsl.contains("b.n0"));
    validate_wgsl(&kind_wgsl);
}
