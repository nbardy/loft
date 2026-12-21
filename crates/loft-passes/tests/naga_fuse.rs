use loft_ir::{ImageFormat, Sources, Span, execution::{BlendMode, PassTrigger}};
use loft_parse::ast::{Determinism, TargetExtent};
use loft_passes::naga_fuse::{
    FuseBarrier, FuseCostBudget, FuseDomain, FuseNode, FusePolicy, FuseStageKind,
    FusedDispatchKind, fuse_dag, partition_dag, verify_pointwise_stage,
};
use loft_passes::naga_link::LinkInput;

fn parse(src: &str) -> naga::Module {
    naga::front::wgsl::parse_str(src).unwrap_or_else(|e| panic!("WGSL parse failed:\n{}", e.emit_to_string(src)))
}

fn link_input<'a>(prefix: &'a str, module: &'a naga::Module) -> LinkInput<'a> {
    LinkInput { prefix, module, file_id: Some(0), span_table: None, call_site: None, pinned_structs: Vec::new() }
}

fn node(id: &str, inputs: &[&str], output: &str, kind: FuseStageKind, module_index: usize) -> FuseNode {
    FuseNode {
        id: id.into(),
        inputs: inputs.iter().map(|s| (*s).to_owned()).collect(),
        output: output.into(),
        output_persistent: false,
        output_format: ImageFormat::Rgba16Float,
        is_swapchain: false,
        policy: FusePolicy::Auto,
        domain: FuseDomain::default(),
        kind,
        module_index,
        call_site: Span::NONE,
    }
}

const POST_LIB: &str = r#"
struct PixelCtx {
    coord: vec2<u32>,
    uv: vec2<f32>,
    dims: vec2<u32>,
    time: f32,
}

fn grade(p: vec4<f32>) -> vec4<f32> {
    return vec4<f32>(p.rgb * 1.1 + 0.02, p.a);
}

fn curve(p: vec4<f32>) -> vec4<f32> {
    let c = max(p.rgb, vec3<f32>(0.0));
    return vec4<f32>(c / (c + vec3<f32>(0.5)), p.a);
}

fn lut_apply(p: vec4<f32>) -> vec4<f32> {
    let v = clamp(p.rgb, vec3<f32>(0.0), vec3<f32>(1.0));
    return vec4<f32>(pow(v, vec3<f32>(0.95)), p.a);
}

fn opendrt(p: vec4<f32>, ctx: PixelCtx) -> vec4<f32> {
    let vig = 1.0 - dot(ctx.uv - vec2<f32>(0.5), ctx.uv - vec2<f32>(0.5)) * 0.1;
    return vec4<f32>(p.rgb * vig, 1.0);
}
"#;

#[test]
fn linear_three_stage_pointwise_fuses_to_single_compute() {
    let m = parse(POST_LIB);
    let mods = [link_input("post", &m)];
    let nodes = vec![
        node("n_grade", &["Beauty"], "t1", FuseStageKind::Pointwise { fn_name: "grade".into() }, 0),
        node("n_lut", &["t1"], "t2", FuseStageKind::Pointwise { fn_name: "lut_apply".into() }, 0),
        node("n_drt", &["t2"], "HdrOut", FuseStageKind::Pointwise { fn_name: "opendrt".into() }, 0),
    ];
    let plan = fuse_dag(&nodes, &mods, &Sources::default(), FusePolicy::Auto, &FuseCostBudget::default()).unwrap();
    assert!(plan.unfused_nodes.is_empty());
    assert_eq!(plan.groups.len(), 1);
    let g = &plan.groups[0];
    assert_eq!(g.node_ids, vec!["n_grade", "n_lut", "n_drt"]);
    assert_eq!(g.external_inputs, vec!["Beauty"]);
    assert_eq!(g.output, "HdrOut");
    assert!(matches!(g.dispatch, FusedDispatchKind::Compute { ref entry, workgroup_size: [8, 8, 1] } if entry == "loft_fused_cs"));
    assert!(g.linked.wgsl.contains("textureStore"));
    assert!(g.linked.wgsl.contains("grade("));
    assert!(g.linked.wgsl.contains("lut_apply("));
    assert!(g.linked.wgsl.contains("opendrt("));
}

#[test]
fn intra_cluster_dag_skip_connection_keeps_base_in_ssa() {
    let m = parse(POST_LIB);
    let mods = [link_input("post", &m)];
    let nodes = vec![
        node("n_base", &["Beauty"], "base", FuseStageKind::Pointwise { fn_name: "grade".into() }, 0),
        node("n_lift", &["base"], "lift", FuseStageKind::Pointwise { fn_name: "curve".into() }, 0),
        node("n_add", &["base", "lift"], "sum", FuseStageKind::CombineAdd, 0),
        node("n_drt", &["sum"], "HdrOut", FuseStageKind::Pointwise { fn_name: "opendrt".into() }, 0),
    ];
    let plan = fuse_dag(&nodes, &mods, &Sources::default(), FusePolicy::Auto, &FuseCostBudget::default()).unwrap();
    assert!(plan.unfused_nodes.is_empty());
    assert_eq!(plan.groups.len(), 1);
    assert_eq!(plan.groups[0].node_ids, vec!["n_base", "n_lift", "n_add", "n_drt"]);
    assert_eq!(plan.groups[0].external_inputs, vec!["Beauty"]);
    assert!(plan.groups[0].barriers_after.is_empty());
}

#[test]
fn cross_barrier_dag_skip_materializes_base_and_fuses_tail_as_fragment() {
    let m = parse(POST_LIB);
    let mods = [link_input("post", &m)];
    let mut drt = node("n_drt", &["t_lut"], "Swapchain", FuseStageKind::Pointwise { fn_name: "opendrt".into() }, 0);
    drt.is_swapchain = true;
    let nodes = vec![
        node("n_base", &["Beauty"], "base", FuseStageKind::Pointwise { fn_name: "grade".into() }, 0),
        node("n_halo", &["base"], "halo", FuseStageKind::OpaquePass, 0),
        node("n_add", &["base", "halo"], "sum", FuseStageKind::CombineAdd, 0),
        node("n_lut", &["sum"], "t_lut", FuseStageKind::Pointwise { fn_name: "lut_apply".into() }, 0),
        drt,
    ];
    let plan = fuse_dag(&nodes, &mods, &Sources::default(), FusePolicy::Auto, &FuseCostBudget::default()).unwrap();
    assert_eq!(plan.unfused_nodes.len(), 1);
    assert_eq!(plan.unfused_nodes[0].0, "n_halo");
    assert_eq!(plan.groups.len(), 2);
    assert_eq!(plan.groups[0].node_ids, vec!["n_base"]);
    assert!(plan.groups[0].barriers_after.iter().any(|b| matches!(b, FuseBarrier::FanOut { target, consumers: 2 } if target == "base")));
    let tail = &plan.groups[1];
    assert_eq!(tail.node_ids, vec!["n_add", "n_lut", "n_drt"]);
    assert_eq!(tail.external_inputs, vec!["base", "halo"]);
    assert!(matches!(tail.dispatch, FusedDispatchKind::Fragment { .. }));
    assert!(tail.linked.wgsl.contains("@vertex"));
    assert!(tail.linked.wgsl.contains("@fragment"));
}

#[test]
fn hard_barriers_split_on_domain_samples_trigger_determinism_persistence_bindings_and_cost() {
    let m = parse(POST_LIB);
    let mods = [link_input("post", &m)];
    let budget = FuseCostBudget::default();

    // 1a. Extent mismatch
    let mut b = node("b", &["t1"], "t2", FuseStageKind::Pointwise { fn_name: "curve".into() }, 0);
    b.domain.extent = TargetExtent::View(0.5);
    let (cl, _) = partition_dag(&[node("a", &["Beauty"], "t1", FuseStageKind::Pointwise { fn_name: "grade".into() }, 0), b], &mods, FusePolicy::Auto, &budget);
    assert_eq!(cl.len(), 2);
    assert!(cl[0].1.contains(&FuseBarrier::DomainMismatch));

    // 1b. MSAA mismatch
    let mut b_msaa = node("b", &["t1"], "t2", FuseStageKind::Pointwise { fn_name: "curve".into() }, 0);
    b_msaa.domain.samples = 4;
    let (cl, _) = partition_dag(&[node("a", &["Beauty"], "t1", FuseStageKind::Pointwise { fn_name: "grade".into() }, 0), b_msaa], &mods, FusePolicy::Auto, &budget);
    assert_eq!(cl.len(), 2);
    assert!(cl[0].1.contains(&FuseBarrier::DomainMismatch));

    // 2. Persistent intermediate
    let mut p = node("a", &["Beauty"], "t1", FuseStageKind::Pointwise { fn_name: "grade".into() }, 0);
    p.output_persistent = true;
    let (cl, _) = partition_dag(&[p, node("b", &["t1"], "t2", FuseStageKind::Pointwise { fn_name: "curve".into() }, 0)], &mods, FusePolicy::Auto, &budget);
    assert_eq!(cl.len(), 2);
    assert!(cl[0].1.iter().any(|x| matches!(x, FuseBarrier::FanOut { target, .. } if target == "t1")));

    // 3. Binding limit
    let ssbo_mod = parse(r#"
        @group(1) @binding(0) var<storage, read> t0: array<vec4<f32>>;
        @group(1) @binding(1) var<storage, read> t1: array<vec4<f32>>;
        fn s1(p: vec4<f32>) -> vec4<f32> { return p + t0[0]; }
        fn s2(p: vec4<f32>) -> vec4<f32> { return p + t1[0]; }
    "#);
    let ssbo_mods = [link_input("s", &ssbo_mod)];
    let (cl, _) = partition_dag(
        &[node("a", &["Beauty"], "x", FuseStageKind::Pointwise { fn_name: "s1".into() }, 0), node("b", &["x"], "y", FuseStageKind::Pointwise { fn_name: "s2".into() }, 0)],
        &ssbo_mods, FusePolicy::Auto, &FuseCostBudget { max_storage_buffers: 1, ..budget },
    );
    assert_eq!(cl.len(), 2);
    assert!(cl[0].1.iter().any(|x| matches!(x, FuseBarrier::BindingLimit { storage_buffers: 2, .. })));

    // 3b. Storage texture limit
    let (cl, _) = partition_dag(
        &[node("a", &["Beauty"], "x", FuseStageKind::Pointwise { fn_name: "grade".into() }, 0), node("b", &["x"], "y", FuseStageKind::Pointwise { fn_name: "curve".into() }, 0)],
        &mods, FusePolicy::Auto, &FuseCostBudget { max_storage_textures: 0, ..budget },
    );
    assert_eq!(cl.len(), 2);
    assert!(cl[0].1.iter().any(|x| matches!(x, FuseBarrier::BindingLimit { .. })));

    // 4a. Trigger mismatch
    let mut tr = node("b", &["t1"], "t2", FuseStageKind::Pointwise { fn_name: "curve".into() }, 0);
    tr.domain.trigger = Some(PassTrigger::Dirty { params: vec![0], tables: vec![], flags: 0 });
    let (cl, _) = partition_dag(&[node("a", &["Beauty"], "t1", FuseStageKind::Pointwise { fn_name: "grade".into() }, 0), tr], &mods, FusePolicy::Auto, &budget);
    assert_eq!(cl.len(), 2);
    assert!(cl[0].1.contains(&FuseBarrier::TriggerOrContextMismatch));

    // 4b. Determinism mismatch
    let mut nd = node("b", &["t1"], "t2", FuseStageKind::Pointwise { fn_name: "curve".into() }, 0);
    nd.domain.determinism = Determinism::NonDet;
    let (cl, _) = partition_dag(&[node("a", &["Beauty"], "t1", FuseStageKind::Pointwise { fn_name: "grade".into() }, 0), nd], &mods, FusePolicy::Auto, &budget);
    assert_eq!(cl.len(), 2);
    assert!(cl[0].1.contains(&FuseBarrier::TriggerOrContextMismatch));

    // 5. Cost cap exceeded
    let (cl, _) = partition_dag(
        &[node("a", &["Beauty"], "t1", FuseStageKind::Pointwise { fn_name: "grade".into() }, 0), node("b", &["t1"], "t2", FuseStageKind::Pointwise { fn_name: "lut_apply".into() }, 0)],
        &mods, FusePolicy::Auto, &FuseCostBudget { max_alu_ops: 2, ..budget },
    );
    assert_eq!(cl.len(), 2);
    assert!(cl[0].1.iter().any(|x| matches!(x, FuseBarrier::CostCapExceeded { .. })));
}

#[test]
fn swapchain_sink_refuses_compute_and_uses_fragment_under_auto() {
    let m = parse(POST_LIB);
    let mods = [link_input("post", &m)];
    let mut sink = node("n_out", &["Beauty"], "Swapchain", FuseStageKind::Pointwise { fn_name: "grade".into() }, 0);
    sink.is_swapchain = true;
    sink.domain.blend = BlendMode::Alpha;

    let (cl_c, uf_c) = partition_dag(std::slice::from_ref(&sink), &mods, FusePolicy::Compute, &FuseCostBudget::default());
    assert!(cl_c.is_empty());
    assert_eq!(uf_c, vec![(0, vec![FuseBarrier::SwapchainFragmentSink])]);

    let plan = fuse_dag(&[sink], &mods, &Sources::default(), FusePolicy::Auto, &FuseCostBudget::default()).unwrap();
    assert_eq!(plan.groups.len(), 1);
    assert!(matches!(plan.groups[0].dispatch, FusedDispatchKind::Fragment { .. }));
}

#[test]
fn purity_checker_rejects_impure_constructs_and_gates_derivatives() {
    let m = parse(r#"
        var<workgroup> wg_buf: array<f32, 8>;
        var<private> priv_acc: f32;
        @group(2) @binding(0) var<storage, read_write> counter: atomic<u32>;
        @group(3) @binding(0) var src_tex: texture_2d<f32>;
        @group(3) @binding(1) var samp: sampler;

        fn bad_wg(p: vec4<f32>) -> vec4<f32> { return vec4<f32>(wg_buf[0], p.g, p.b, p.a); }
        fn bad_priv(p: vec4<f32>) -> vec4<f32> { priv_acc = p.r; return p; }
        fn bad_atomic(p: vec4<f32>) -> vec4<f32> { let _v = atomicAdd(&counter, 1u); return p; }
        fn bad_sample(p: vec4<f32>) -> vec4<f32> { return textureSample(src_tex, samp, p.xy); }
        fn bad_load(p: vec4<f32>) -> vec4<f32> { return textureLoad(src_tex, vec2<i32>(0, 0), 0) + p; }
        fn uses_deriv(p: vec4<f32>) -> vec4<f32> { return dpdx(p); }
    "#);
    assert!(!verify_pointwise_stage(&m, "bad_wg", true).pure);
    assert!(!verify_pointwise_stage(&m, "bad_priv", true).pure);
    assert!(!verify_pointwise_stage(&m, "bad_atomic", true).pure);
    assert!(!verify_pointwise_stage(&m, "bad_sample", true).pure);
    assert!(!verify_pointwise_stage(&m, "bad_load", true).pure);

    let d_cs = verify_pointwise_stage(&m, "uses_deriv", false);
    assert!(!d_cs.pure && d_cs.uses_derivatives);
    let d_fs = verify_pointwise_stage(&m, "uses_deriv", true);
    assert!(d_fs.pure && d_fs.uses_derivatives);
}

#[test]
fn policy_no_fuse_escape_hatch_and_provenance_spans() {
    let m = parse(POST_LIB);
    let mods = [link_input("post", &m)];
    let mut src = Sources::default();
    let file = src.add("scene.loft", "Beauty |> grade |> lut_apply");

    let mut n1 = node("n1", &["Beauty"], "t1", FuseStageKind::Pointwise { fn_name: "grade".into() }, 0);
    n1.call_site = Span { file, lo: 10, hi: 15 };
    let mut n2 = node("n2", &["t1"], "HdrOut", FuseStageKind::Pointwise { fn_name: "lut_apply".into() }, 0);
    n2.call_site = Span { file, lo: 19, hi: 28 };

    let plan_off = fuse_dag(&[n1.clone(), n2.clone()], &mods, &src, FusePolicy::NoFuse, &FuseCostBudget::default()).unwrap();
    assert!(plan_off.groups.is_empty());
    assert_eq!(plan_off.unfused_nodes.len(), 2);
    assert!(plan_off.unfused_nodes.iter().all(|(_, b)| b == &vec![FuseBarrier::PolicyNoFuse]));

    let mut n2_local = n2.clone();
    n2_local.policy = FusePolicy::NoFuse;
    let plan_local = fuse_dag(&[n1.clone(), n2_local], &mods, &src, FusePolicy::Auto, &FuseCostBudget::default()).unwrap();
    assert_eq!(plan_local.groups.len(), 1);
    assert_eq!(plan_local.unfused_nodes.len(), 1);
    assert_eq!(plan_local.unfused_nodes[0].0, "n2");

    let plan = fuse_dag(&[n1, n2], &mods, &src, FusePolicy::Auto, &FuseCostBudget::default()).unwrap();
    let spans = &plan.groups[0].linked.spans;
    assert!(spans.len() >= 2);
    let recorded: Vec<Span> = (1..=spans.len() as u32)
        .filter_map(|id| spans.origin(naga::Span::new(id, id + 1)).map(|o| o.span))
        .collect();
    assert!(recorded.contains(&Span { file, lo: 10, hi: 15 }));
    assert!(recorded.contains(&Span { file, lo: 19, hi: 28 }));
}
