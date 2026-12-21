use loft_check::{Prog, check::check};
use loft_emit::naga_ir::{self, LoweredNaga, lower_bake, lower_bake_module, lower_compute_module, lower_fn_module};
use loft_ir::Span;
use loft_parse::{ast::{QueryKind, Ty}, parse};
use naga::{AddressSpace, Binding, BuiltIn, Expression, ImageClass, ImageDimension, Literal, MathFunction, ScalarKind, Statement, StorageAccess, StorageFormat, TypeInner, valid::{Capabilities, ValidationFlags, Validator}};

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
    let modules = [parse(0, r#"
struct Record { weight: f, enabled: bool }
@compute(4, 2, 1) fn pass(rows: [Record], n: u) {
    let i = global_id(0)
    if i < n {
        let enabled = rows[i].enabled
    }
}
"#, &mut 0).unwrap()];
    let p = Prog::index(&modules).unwrap();
    let types = checked(&p);
    let out = lower_compute_module(&p, &types, p.fns["pass"], None, &[("n", Literal::U32(64))]).unwrap();
    let info = validate(&out);
    let ep = &out.module.entry_points[0];
    assert_eq!(ep.workgroup_size, [4, 2, 1]);
    assert_eq!(ep.function.arguments[0].binding, Some(Binding::BuiltIn(BuiltIn::GlobalInvocationId)));
    let (handle, rows) = out.module.global_variables.iter().find(|(_, g)| g.name.as_deref() == Some("rows")).unwrap();
    assert_eq!(rows.binding, Some(naga::ResourceBinding { group: 1, binding: 0 }));
    assert!(info.get_entry_point(0)[handle].contains(naga::valid::GlobalUse::READ));
    let wgsl = naga_ir::to_wgsl(&out.module, &info).unwrap();
    assert!(wgsl.contains("@workgroup_size(4, 2, 1)"));
}

#[test]
fn storage_layout_uses_padded_array_stride_and_nested_members() {
    let source = r#"
struct Inner { weight: f, direction: rgb, enabled: bool }
struct Outer { stamp: u, pair: array[Inner, 2], done: bool }
"#;
    let modules = [parse(0, source, &mut 0).unwrap()];
    let p = Prog::index(&modules).unwrap();
    checked(&p);
    let inner = naga_ir::struct_layout(&p, "Inner", Span::NONE).unwrap();
    assert_eq!(inner.stride_bytes, 32);
    assert_eq!(&*inner.offsets, &[0, 16, 28]);
    let outer = naga_ir::struct_layout(&p, "Outer", Span::NONE).unwrap();
    assert_eq!(outer.stride_bytes, 96);
    assert_eq!(&*outer.offsets, &[0, 16, 80]);
}

#[test]
fn storage_layout_rejects_recursive_records() {
    let modules = [parse(0, "struct Link { next: array[Link, 1] }", &mut 0).unwrap()];
    let p = Prog::index(&modules).unwrap();
    assert!(naga_ir::struct_layout(&p, "Link", Span::NONE).is_err());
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

#[test]
fn compute_kernel_reads_baked_texture_via_image_load_and_query() {
    let source = r#"
bake_tex Probe 8x8 r16float on load mips(true) (uv: v2) { uv.x }
struct Cell { value: u }
kernel read_bake(dst: [Cell], n: u) allow(atomics) {
    let i = global_id(0)
    if i < n {
        let v = sample_lod(Probe, vec2f(f32(i) / f32(n), 0.5), 1.0)
        atomic_add(dst[i].value, u32(v * 255.0))
    }
}
"#;
    let modules = [parse(0, source, &mut 0).unwrap()];
    let p = Prog::index(&modules).unwrap();
    let types = checked(&p);
    let out = lower_compute_module(&p, &types, &p.kernels["read_bake"].f, Some([8, 1, 1]), &[("n", Literal::U32(8))]).unwrap();
    let info = naga_ir::validate(&out.module).unwrap();
    let wgsl = naga_ir::to_wgsl(&out.module, &info).unwrap();

    let ep = &out.module.entry_points[0];
    assert!(ep.function.expressions.iter().any(|(_, x)| matches!(x, Expression::ImageQuery { .. })));
    assert!(ep.function.expressions.iter().any(|(_, x)| matches!(x, Expression::ImageLoad { .. })));
    assert!(out.module.global_variables.iter().any(|(_, g)| {
        g.space == AddressSpace::Handle && matches!(
            out.module.types[g.ty].inner,
            TypeInner::Image { dim: ImageDimension::D2, arrayed: false, class: ImageClass::Sampled { kind: ScalarKind::Float, multi: false } }
        )
    }));
    assert!(wgsl.contains("textureLoad") && wgsl.contains("textureDimensions"));
}

#[test]
fn texture_bakes_link_only_reachable_wgsl_helpers_and_keep_both_span_spaces() {
    let source = r#"
fn quantize(v: v2) -> v2 = wgsl(v: v2) -> v2 {
    return round(v * 255.0) / 255.0;
}
fn channels(uv: v2) -> v4 = vec4f(quantize(uv), 0.0, 1.0)
fn uses_frame(v: f) -> f = wgsl(v: f) -> f { return v + frame.time; }
bake_tex Paint 8x8 rgba8unorm on load mips(false) (uv: v2) { channels(uv) }
bake_tex Bad 8x8 r16float on load mips(false) (uv: v2) { uses_frame(uv.x) }
"#;
    let modules = [parse(0, source, &mut 0).unwrap()];
    let p = Prog::index(&modules).unwrap();
    let types = checked(&p);
    let out = lower_bake_module(&p, &types, p.bakes["Paint"]).unwrap();
    let wgsl = naga_ir::to_wgsl(&out.module, &validate(&out)).unwrap();
    assert!(wgsl.contains("round(") && !wgsl.contains("uses_frame"));
    // The parser lifts a WGSL expression into a hidden function located
    // at the 'wgsl' token. Its enclosing declaration is a typed caller.
    let raw = p.fns.values().find(|f| f.raw.is_some() && f.name.span.lo == source.find("wgsl").unwrap() as u32).unwrap();
    for function in [*raw, p.fns["quantize"], p.fns["channels"]] {
        let symbol = loft_check::references::fn_symbol(&function.name.name);
        let (id, _) = out.module.functions.iter().find(|(_, f)| f.name.as_ref() == Some(&symbol)).unwrap();
        assert_eq!(out.spans.origin(out.module.functions.get_span(id)), Some(function.name.span));
    }
    let bad = lower_bake_module(&p, &types, p.bakes["Bad"]).unwrap_err();
    let lo = source.rfind("wgsl").unwrap() as u32;
    assert_eq!(bad.span, Span { file: 0, lo, hi: lo + 4 });
    assert!(bad.msg.contains("frame"));
}

#[test]
fn bake_module_writes_storage_image_and_resource_type_helpers() {
    let source = r#"
bake_tex Mask 8x8 rgba8unorm on load mips(false) (uv: v2) { vec4f(uv, 0.0, 1.0) }
bake_tex Volume 4x4x4 r16float on load mips(false) (p: v3) { p.x + p.y + p.z }
"#;
    let modules = [parse(0, source, &mut 0).unwrap()];
    let p = Prog::index(&modules).unwrap();
    let types = checked(&p);
    for name in ["Mask", "Volume"] {
        let out = lower_bake_module(&p, &types, p.bakes[name]).unwrap();
        let info = naga_ir::validate(&out.module).unwrap();
        let wgsl = naga_ir::to_wgsl(&out.module, &info).unwrap();
        assert!(out.module.entry_points[0].function.body.iter().any(|s| matches!(s, Statement::ImageStore { .. })));
        assert!(wgsl.contains("textureStore"));
    }

    let mut module = naga::Module::default();
    let img = naga_ir::image(&mut module, ImageDimension::D2, false, ImageClass::Depth { multi: false });
    let sampled = naga_ir::sampled_image(&mut module, ImageDimension::Cube, false, ScalarKind::Float, false);
    let storage = naga_ir::storage_image(&mut module, ImageDimension::D3, false, StorageFormat::Rgba16Float, StorageAccess::STORE);
    let samp = naga_ir::sampler(&mut module, true);
    let accel = naga_ir::acceleration_structure(&mut module, false);
    assert!(matches!(module.types[img].inner, TypeInner::Image { dim: ImageDimension::D2, class: ImageClass::Depth { multi: false }, .. }));
    assert!(matches!(module.types[sampled].inner, TypeInner::Image { dim: ImageDimension::Cube, .. }));
    assert!(matches!(module.types[storage].inner, TypeInner::Image { class: ImageClass::Storage { format: StorageFormat::Rgba16Float, .. }, .. }));
    assert_eq!(module.types[samp].inner, TypeInner::Sampler { comparison: true });
    assert_eq!(module.types[accel].inner, TypeInner::AccelerationStructure { vertex_return: false });
}

#[test]
fn bake_dispatch_keeps_column_reuse_cube_layers_and_live_parameter_abi() {
    use loft_emit::bake_tex::Clock;

    let source = r#"
space World
param density: f = 2.0
bake_tex Columns 9x65 r16float on load mips(false) (uv: v2) {
    let q = uv * 2.0 - [1.0, 1.0]
    abs(q.y - sin(q.x)) * 0.5
}
bake_tex Cube cube 8x8 rgba16float on load mips(false) (dir: d3@World) {
    vec4f(dir.xyz, 1.0)
}
bake_tex Dirty 9x5x3 r8unorm on dirty(density) mips(false) (p: v3) {
    clamp(p.z * density, 0.0, 1.0)
}
bake_tex Source 8x8 r32float on load mips(false) (uv: v2) { uv.x }
bake_tex Copy 8x8 rgba8unorm on load mips(false) (uv: v2) {
    vec4f(sample(Source, uv), sample(Columns, uv), 0.0, 1.0)
}
"#;
    let modules = [parse(0, source, &mut 0).unwrap()];
    let p = Prog::index(&modules).unwrap();
    let types = checked(&p);
    for (name, dim, format, workgroup, rows) in [
        ("Columns", ImageDimension::D2, StorageFormat::R16Float, [8, 8, 1], 4),
        ("Cube", ImageDimension::D2, StorageFormat::Rgba16Float, [8, 8, 6], 1),
        ("Dirty", ImageDimension::D3, StorageFormat::R8Unorm, [4, 4, 4], 1),
        ("Source", ImageDimension::D2, StorageFormat::R32Float, [8, 8, 1], 1),
        ("Copy", ImageDimension::D2, StorageFormat::Rgba8Unorm, [8, 8, 1], 1),
    ] {
        let (clock, actual_rows, out) = lower_bake(&p, &types, p.bakes[name]).unwrap();
        let info = validate(&out);
        assert_eq!(actual_rows, rows);
        let ep = &out.module.entry_points[0];
        assert_eq!(ep.name, "bake");
        assert_eq!(ep.workgroup_size, workgroup);
        let (_, output) = out.module.global_variables.iter().next().unwrap();
        assert_eq!(output.binding, Some(naga::ResourceBinding { group: 3, binding: 0 }));
        assert_eq!(out.module.types[output.ty].inner, TypeInner::Image {
            dim, arrayed: name == "Cube", class: ImageClass::Storage { format, access: StorageAccess::STORE },
        });
        let wgsl = naga_ir::to_wgsl(&out.module, &info).unwrap();
        match name {
            "Columns" => {
                assert!(matches!(clock, Clock::Load));
                assert!(ep.function.body.iter().any(|s| matches!(s, Statement::Loop { .. })));
                assert_eq!(wgsl.matches("sin(").count(), 1);
            }
            "Cube" => {
                assert!(ep.function.body.iter().any(|s| matches!(s, Statement::Switch { cases, .. } if cases.len() == 6)));
                assert!(ep.function.body.iter().any(|s| matches!(s, Statement::ImageStore { array_index: Some(_), .. })));
            }
            "Dirty" => {
                assert!(matches!(clock, Clock::Dirty(words) if words == [12]));
                let (handle, params) = out.module.global_variables.iter().find(|(_, g)| g.name.as_deref() == Some("loft_params")).unwrap();
                assert_eq!(params.binding, Some(naga::ResourceBinding { group: 0, binding: 2 }));
                assert!(info.get_entry_point(0)[handle].contains(naga::valid::GlobalUse::READ));
            }
            "Copy" => assert!(wgsl.contains("textureLoad") && wgsl.contains("textureSampleLevel")),
            _ => {}
        }
    }
}
