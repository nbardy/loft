use loft_check::{Prog, check::check};
use loft_emit::naga_ir::{self, LoweredNaga, MaterialLobe, lower_bsdf_module, lower_compute_module, lower_fn_module};
use loft_ir::Span;
use loft_parse::{ast::{Attr, Expr, ExprKind, Ident, NumSuffix, QueryKind, Ty}, parse};
use naga::{AddressSpace, Expression, Literal, MathFunction, Statement, TypeInner, valid::{Capabilities, ValidationFlags, Validator}};

fn checked(p: &Prog<'_>) -> Vec<Ty> {
    let mut types = Vec::new();
    check(p, &mut types).unwrap();
    types
}

fn validate(out: &LoweredNaga) -> naga::valid::ModuleInfo {
    Validator::new(ValidationFlags::all(), Capabilities::empty()).validate(&out.module)
        .unwrap_or_else(|err| panic!("{err:#?}\n{:?}", err.spans().map(|(span, _)| out.spans.origin(*span)).collect::<Vec<_>>()))
}

#[test]
fn scalars_vectors_locals_and_control_flow() {
    let source = r#"
const OFFSET = 2
fn combine(x: f, y: f) -> f = -x * OFFSET + y / 2 + f32(u32(3))
fn vectors(v: rgb, a: f) -> rgb {
    let xy = v.yx
    let same = vec3f(v) == v
    let blended = mix(vec3f(xy, a), v + 1, clamp(a, 0, 1))
    select(v, smoothstep(0, 1, blended), same && a > 0)
}
fn branch(a: f, enabled: bool) -> f {
    var sum = a
    if enabled {
        let sum = a + 1
        combine(sum, a)
    } else {
        sum = 0
    }
    for i in 0..4 {
        sum = sum + f32(i)
    }
    let answer = if enabled {
        let scaled = sum * 2
        scaled + 1
    } else {
        sum - 1
    }
    answer
}
fn indexes(values: array[f, 3], i: u) -> f {
    var copy = values
    copy[i] = 2
    copy[i]
}
"#;
    let modules = [parse(7, source, &mut 0).unwrap()];
    let p = Prog::index(&modules).unwrap();
    let types = checked(&p);
    let out = lower_fn_module(&p, &types, &[p.fns["branch"], p.fns["vectors"], p.fns["indexes"]]).unwrap();
    let info = validate(&out);
    naga_ir::validate(&out.module).unwrap();
    assert!(naga_ir::to_wgsl(&out.module, &info).unwrap().contains("loft_user_branch"));

    let functions = out.module.functions.iter().map(|(_, f)| f).collect::<Vec<_>>();
    assert_eq!(functions.len(), 4);
    assert_eq!(functions[0].name.as_deref(), Some("loft_user_combine"));
    assert!(functions[1].body.iter().any(|s| matches!(s, Statement::Loop { .. })));
    assert!(functions[1].body.iter().any(|s| matches!(s, Statement::If { .. })));
    let expressions = &functions[2].expressions;
    let (clamp, _) = expressions.iter().find(|(_, x)| matches!(x, Expression::Math { fun: MathFunction::Clamp, .. })).unwrap();
    let Span { file, lo, hi } = out.spans.origin(expressions.get_span(clamp)).unwrap();
    assert_eq!(file, 7);
    assert!(source[lo as usize..hi as usize].starts_with("clamp"));
}

#[test]
fn switches_keep_calls_inside_arms_and_share_dependencies() {
    let source = r#"
fn shared(x: f) -> f = x * x
fn first(x: f) -> f = shared(x)
fn second(x: f) -> f = shared(x + 1)
fn signed(key: i, x: f) -> f = match key { -2 => first(x), 3 => second(x), _ => 0 }
fn unsigned(key: u) -> i = match key { 0xffffffff => 7, _ => 9 }
fn floating(key: f) -> f = match key { 0 => 1, 2 => 5, _ => 8 }
"#;
    let modules = [parse(0, source, &mut 0).unwrap()];
    let p = Prog::index(&modules).unwrap();
    let types = checked(&p);
    let out = lower_fn_module(&p, &types, &[p.fns["signed"], p.fns["unsigned"], p.fns["floating"], p.fns["second"]]).unwrap();
    validate(&out);

    let names = out.module.functions.iter().map(|(_, f)| f.name.as_deref().unwrap()).collect::<Vec<_>>();
    assert_eq!(names, ["loft_user_shared", "loft_user_first", "loft_user_second", "loft_user_signed", "loft_user_unsigned", "loft_user_floating"]);
    let signed = out.module.functions.iter().nth(3).unwrap().1;
    let cases = signed.body.iter().find_map(|s| {
        if let Statement::Switch { cases, .. } = s { Some(cases) } else { None }
    }).unwrap();
    assert_eq!(cases[0].value, naga::SwitchValue::I32(-2));
    assert!(cases[0].body.iter().any(|s| matches!(s, Statement::Call { .. })));
    assert!(signed.body.iter().all(|s| !matches!(s, Statement::Call { .. })));
}

#[test]
fn record_layout_named_arguments_and_field_access() {
    let source = r#"
struct Payload { amount: f, direction: rgb, index: u = 1 }
build fn construct(x: f) -> Payload = Payload(direction: vec3f(x), amount: x)
fn read(data: Payload) -> f = data.amount + data.direction.z + f32(data.index)
"#;
    let modules = [parse(0, source, &mut 0).unwrap()];
    let p = Prog::index(&modules).unwrap();
    let types = checked(&p);
    let out = lower_fn_module(&p, &types, &[p.fns["construct"], p.fns["read"]]).unwrap();
    validate(&out);
    let payload = out.module.types.iter().find(|(_, ty)| ty.name.as_deref() == Some("loft_type_Payload")).unwrap().1;
    let TypeInner::Struct { members, span } = &payload.inner else { panic!("expected a record"); };
    assert_eq!(*span, 32);
    assert_eq!(members.iter().map(|m| m.offset).collect::<Vec<_>>(), [0, 16, 28]);
}

#[test]
fn authored_sdf_and_erased_spaces() {
    let mut next = 0;
    let modules = [
        parse(0, include_str!("../../../stdlib/sdf/solid.loft"), &mut next).unwrap(),
        parse(1, r#"
space Room
fn distance_at(p: p3@Room, origin: p3@Room) -> f {
    let offset = p - origin
    smin(sphere(offset, 1), box_sdf(offset, vec3f(1)), 0.2)
}
fn mapped(p: p3@Room, angle: f) -> rgb {
    map folded = p |> mirror_x |> translate([0, 1, 0]) |> rot_y(angle)
    let parent = folded.out(folded.p)
    coords(parent) + vec3f(folded.cell)
}
fn moved(p: p3@Room, t: xf@Room>Room) -> p3@Room = inv(t) * (t * p)
fn placed(p: p3@Room, yaw: f) -> p3@Room = place(p, yaw) * p
fn direction(basis: frame@Room) -> rgb = coords(basis.n)
"#, &mut next).unwrap(),
    ];
    let p = Prog::index(&modules).unwrap();
    let types = checked(&p);
    let out = lower_fn_module(&p, &types, &[p.fns["distance_at"], p.fns["mapped"], p.fns["moved"], p.fns["placed"], p.fns["direction"]]).unwrap();
    validate(&out);
    assert_eq!(out.module.functions.len(), 8);
    let xform = out.module.types.iter().find(|(_, t)| t.name.as_deref() == Some("LoftXform")).unwrap().1;
    let TypeInner::Struct { members, span } = &xform.inner else { panic!("expected a transform"); };
    assert_eq!((*span, members[1].offset), (64, 48));
}

#[test]
fn compute_binds_uniform_read_rows_and_integer_atomics() {
    let source = r#"
struct Input { weight: f, enabled: bool, direction: rgb, index: u }
struct Output { value: u }
kernel accumulate(src: [Input], dst: [Output], n: u) allow(atomics, workgroup) {
    let i = global_id(0)
    workgroup_barrier()
    if i < n && src[i].enabled {
        atomic_add(dst[i].value, src[i].index)
    }
}
"#;
    let modules = [parse(2, source, &mut 0).unwrap()];
    let p = Prog::index(&modules).unwrap();
    let types = checked(&p);
    let out = lower_compute_module(&p, &types, &p.kernels["accumulate"].f, Some([8, 1, 1]), &[("n", Literal::U32(64))]).unwrap();
    let info = validate(&out);
    assert_eq!(out.module.entry_points[0].workgroup_size, [8, 1, 1]);
    let mut bindings = Vec::new();
    for (_, global) in out.module.global_variables.iter() {
        let binding = global.binding.as_ref().unwrap();
        bindings.push((binding.group, binding.binding));
        if global.space == AddressSpace::Uniform {
            assert!(matches!(out.module.types[global.ty].inner, TypeInner::Struct { span: 256, .. }));
        } else if binding.group == 1 {
            let TypeInner::Array { base, stride: 32, size: naga::ArraySize::Dynamic } = out.module.types[global.ty].inner else {
                panic!("expected a dynamic array of 32-byte rows");
            };
            let TypeInner::Struct { members, .. } = &out.module.types[base].inner else { panic!("expected a storage row"); };
            assert_eq!(members.iter().map(|m| m.offset).collect::<Vec<_>>(), [0, 4, 16, 28]);
            assert_eq!(out.module.types[members[1].ty].inner, TypeInner::Scalar(naga::Scalar::U32));
        }
    }
    assert_eq!(bindings, [(0, 0), (1, 0), (2, 0)]);
    assert!(naga_ir::to_wgsl(&out.module, &info).unwrap().contains("atomicAdd"));
}

#[test]
fn compute_attribute_supplies_the_workgroup_size() {
    let modules = [parse(0, "fn pass() {}", &mut 0).unwrap()];
    let p = Prog::index(&modules).unwrap();
    let types = checked(&p);
    let mut entry = (*p.fns["pass"]).clone();
    // The current parser has no compute attribute syntax.
    let span = entry.name.span;
    let args = [4, 2, 1].map(|n| Expr {
        id: u32::MAX, span,
        kind: ExprKind::Num { value: f64::from(n), suffix: NumSuffix::None, text: n.to_string(), float: false },
    }).into();
    entry.attrs.push(Attr { name: Ident { name: "compute".into(), span }, args });
    let out = lower_compute_module(&p, &types, &entry, None, &[]).unwrap();
    validate(&out);
    assert_eq!(out.module.entry_points[0].workgroup_size, [4, 2, 1]);
}

#[test]
fn material_lobes_lower_to_typed_calls() {
    let modules = [parse(0, r#"
lobe base(c: rgb, n: rgb, v: rgb, l: rgb) { vec4f(c * max(dot(n, l), 0), 0.5) }
lobe glow(gain: f, n: rgb, v: rgb, l: rgb) { vec4f(vec3f(gain), 1) }
"#, &mut 0).unwrap()];
    let p = Prog::index(&modules).unwrap();
    let types = checked(&p);
    let out = lower_bsdf_module(&p, &types, &[MaterialLobe::Scattering(p.fns["base"]), MaterialLobe::Emission(p.fns["glow"])]).unwrap();
    validate(&out);
    let (_, eval) = out.module.functions.iter().last().unwrap();
    assert_eq!(eval.name.as_deref(), Some("eval_bsdf"));
    assert_eq!(eval.body.iter().filter(|s| matches!(s, Statement::Call { .. })).count(), 2);
    let TypeInner::Struct { members, span } = &out.module.types[eval.arguments[0].ty].inner else {
        panic!("expected a material record");
    };
    assert_eq!((*span, members[1].offset), (16, 12));
}

#[test]
fn unproved_geometry_lowers_its_value_block() {
    let modules = [parse(0, r#"
lobe matte(c: rgb, n: rgb, v: rgb, l: rgb) { vec4f(c, 0.0) }
fn bend(x: f) -> f = x * x
kind Sample @World (radius: f) {
    trace(p) = unproved(0.5) {
        let x = p.x
        diff(bend, x)(x) - radius
    }
    material(p, n) = matte(rgb(1))
}
"#, &mut 0).unwrap()];
    let p = Prog::index(&modules).unwrap();
    let types = checked(&p);
    let trace = p.kinds["Sample"].query(QueryKind::Trace).unwrap();
    let out = lower_fn_module(&p, &types, &[trace]).unwrap();
    validate(&out);
    let f = out.module.functions.iter().last().unwrap().1;
    let block = f.body.iter().find_map(|s| {
        if let Statement::Block(block) = s { Some(block) } else { None }
    }).unwrap();
    assert_eq!(block.iter().filter(|s| matches!(s, Statement::Call { .. })).count(), 2);
}
