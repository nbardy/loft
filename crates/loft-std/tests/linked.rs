//! `link` is the one structural reader both hosts build on (metaengine §4). These cases pin what it accepts, the
//! clock tag it decodes, and that each refusal names its cause rather than collapsing to one mismatch.
use loft_ir::execution::{BufferView, Clock, Execution, Initializer};
use loft_ir::*;
use loft_std::linked::{LinkError, Stage, Step, Work, link, project_web};

fn table(id: u32, format: ElemFormat) -> TableDecl {
    TableDecl { id: TableId(id), format, lifetime: TableLifetime::Static, stride_bytes: 4, capacity: 16,
        initial: Box::new([]) }
}

fn compute(id: u32, bindings: &[(u8, u32, u32, BindAccess)]) -> PassDecl {
    PassDecl {
        id: PassId(id), wave: 0, queue: QueueClass::Graphics,
        bindings: bindings.iter().map(|&(group, slot, t, access)| PassBinding { group, slot, resource: TableId(t), access })
            .collect(),
        run: PassRun::Compute { module: ModuleId(0), entry: "main".into(), dispatch: DispatchExtent::Fixed([1, 1, 1]) },
    }
}

/// A tick-clocked solver pass, a frame loop whose pass has a buffer view, and an indexed raster pass.
fn bundle() -> Bundle {
    let exec = Execution {
        initializers: vec![Initializer { name: "solver".into(), passes: vec![PassId(0)], clock: Clock::Tick, image: None }],
        additive: vec![PassId(3)],
        ranges: vec![BufferView { pass: PassId(2), group: 2, slot: 0, offset: 16, size: 32 }],
    };
    let draw = IndirectDraw { module: ModuleId(0), vertex_entry: "vs".into(), fragment_entry: "fs".into(),
        args: TableId(2), offset_bytes: 0, vertex: None, index: Some(TableId(3)) };
    Bundle {
        modules: vec![ModuleBlob { id: ModuleId(0), hash: [0; 32], target: ShaderTarget::Wgsl, bytes: Box::new([]) }],
        tables: vec![table(1, ElemFormat::F32), table(2, ElemFormat::U32), table(3, ElemFormat::U16),
            exec.table().expect("a non-empty descriptor")],
        passes: vec![
            compute(0, &[(2, 0, 1, BindAccess::ReadWriteStorage)]),
            PassDecl { id: PassId(1), wave: 0, queue: QueueClass::Graphics, bindings: Box::new([]),
                run: PassRun::PassLoop { max_iters: 4, cond_buf: None,
                    body: Box::new([compute(2, &[(2, 0, 1, BindAccess::ReadWriteStorage)])]) } },
            PassDecl { id: PassId(3), wave: 0, queue: QueueClass::Graphics,
                bindings: Box::new([PassBinding { group: 1, slot: 0, resource: TableId(1), access: BindAccess::ReadStorage }]),
                run: PassRun::RenderBundle { draws: Box::new([draw]), color_targets: Box::new([TargetDesc { table: TableId(1) }]),
                    depth: None, msaa: 1 } },
        ],
        ..Bundle::default()
    }
}

#[test]
fn links_steps_stages_views_and_draws() {
    let b = bundle();
    let linked = link(&b).expect("a valid bundle links");
    assert_eq!(linked.steps, vec![Step::Run(PassId(0)), Step::Repeat(4, vec![Step::Run(PassId(2))]), Step::Run(PassId(3))]);
    assert_eq!(linked.passes[&PassId(0)].stage, Stage::Tick, "clock tag 2 round-trips through the descriptor");
    assert_eq!(linked.passes[&PassId(2)].stage, Stage::Frame);
    assert_eq!(linked.passes[&PassId(2)].slots[0].view, Some((16, 32)));
    assert!(linked.passes[&PassId(3)].additive);
    assert!(matches!(&linked.passes[&PassId(3)].work, Work::Draws { index, .. } if index == &[Some(loft_std::linked::IndexWidth::U16)]));
}

/// The same bundle with one initializer that names the loop (pass 1) instead of a single pass.
fn looped(clock: Clock) -> Bundle {
    let mut b = bundle();
    let exec = Execution {
        initializers: vec![Initializer { name: "solver".into(), passes: vec![PassId(1)], clock, image: None }],
        additive: vec![],
        ranges: vec![],
    };
    b.tables[3] = exec.table().expect("a non-empty descriptor");
    b
}

/// `repeat(n) on tick { … }` stages every pass inside the loop. Catches a link that stages only top-level passes,
/// which refuses the design's own solver example. A load initializer still cannot name a loop.
#[test]
fn a_tick_initializer_stages_a_whole_loop() {
    let b = looped(Clock::Tick);
    let linked = link(&b).expect("a tick loop links");
    assert_eq!(linked.passes[&PassId(2)].stage, Stage::Tick);
    assert_eq!(linked.passes[&PassId(0)].stage, Stage::Frame);
    assert_eq!(link(&looped(Clock::Load)).err(), Some(LinkError::Initializer("solver".into())));
}

#[test]
fn each_refusal_names_its_cause() {
    let cases: [(fn(&mut Bundle), LinkError); 6] = [
        (|b| b.passes[2].id = PassId(0), LinkError::DuplicatePass(PassId(0))),
        (|b| b.passes[0] = compute(0, &[(1, 0, 1, BindAccess::ReadWriteStorage)]),
            LinkError::BindingGroup { pass: PassId(0), group: 1, binding: 0 }),
        (|b| b.passes[0] = compute(0, &[(2, 0, 9, BindAccess::ReadWriteStorage)]),
            LinkError::UnknownTable { pass: PassId(0), table: TableId(9) }),
        (|b| b.tables[2].format = ElemFormat::F32, LinkError::IndexFormat { pass: PassId(3), table: TableId(3) }),
        (|b| if let PassRun::RenderBundle { msaa, .. } = &mut b.passes[2].run { *msaa = 2 }, LinkError::Targets(PassId(3))),
        (|b| b.modules[0].target = ShaderTarget::Msl, LinkError::ModuleTarget(ModuleId(0))),
    ];
    for (mutate, expected) in cases {
        let mut b = bundle();
        mutate(&mut b);
        assert_eq!(link(&b).err(), Some(expected));
    }
}

/// The browser baseline: the runner's group 0 takes two of the 8 storage buffers a stage may bind, and there is no ray
/// query. The valid bundle projects; one pass with 7 storage slots, and one with an acceleration structure, do not.
#[test]
fn the_web_baseline_refuses_what_the_browser_cannot_bind() {
    project_web(&link(&bundle()).unwrap()).expect("the plain bundle projects");
    let many: Vec<_> = (0..7).map(|slot| (1, slot, 1, BindAccess::ReadStorage)).collect();
    let cases = [(compute(0, &many), "more than 6 storage buffers in a stage"),
        (compute(0, &[(3, 0, 1, BindAccess::AccelerationStructure)]), "ray query")];
    for (pass, what) in cases {
        let mut b = bundle();
        b.passes[0] = pass;
        assert_eq!(project_web(&link(&b).unwrap()), Err(LinkError::WebBaseline { pass: PassId(0), what }));
    }
}
