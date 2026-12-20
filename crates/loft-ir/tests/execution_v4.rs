use loft_ir::{
    execution::{
        CAM_FLAG_CUT, Clock, DIRTY_FLAG_CAMERA, DIRTY_FLAG_VIEWPORT, DynamicDispatch, Execution,
        FIRST_FRAME, ModuleCaps, PARAMS_DIRTY, PORTABLE_MAX_STORAGE_BINDING,
        PORTABLE_MAX_WORKGROUP_STORAGE, PassDeterminism, PassTrigger, STEP_UNIFORM_BINDING,
        STEP_UNIFORM_STRIDE, StepUniform, TriggerSpec, VERSION, VIEWPORT_RESIZED, VariantChoice,
        VariantGroup, VariantPolicy, ViewTarget,
    },
    *,
};

#[test]
fn execution_v4_round_trip_and_helpers() {
    assert_eq!(VERSION, 4);
    assert_eq!(STEP_UNIFORM_STRIDE, 256);
    assert_eq!(STEP_UNIFORM_BINDING, 3);
    assert_eq!(CAM_FLAG_CUT, 1);
    assert_eq!(VIEWPORT_RESIZED, 2);
    assert_eq!(PARAMS_DIRTY, 4);
    assert_eq!(FIRST_FRAME, 8);

    let ring = StepUniform::ring_bytes(4);
    assert_eq!(ring.len(), 4 * STEP_UNIFORM_STRIDE as usize);
    let step2 = StepUniform::for_step(2, 4);
    assert_eq!(step2.iter, 2);
    assert_eq!(step2.count, 4);
    assert_eq!(step2.parity, 0);
    assert!((step2.inv_count - 0.25).abs() < 1e-6);
    assert!((step2.t_norm - (2.0 / 3.0)).abs() < 1e-6);

    assert_eq!(TableLifetime::PingPong.slot_count(), 2);
    assert_eq!(TableLifetime::Static.slot_count(), 1);
    assert!(TableLifetime::PingPong.is_ping_pong());
    assert!(TableLifetime::External.is_external());
    assert!(!TableLifetime::Transient.persists_across_frames());
    assert!(DispatchExtent::indirect(TableId(9), 16).is_indirect());
    assert_eq!(DispatchExtent::indirect(TableId(9), 16).indirect_source(), Some((TableId(9), 16)));

    let legacy_dirty = Clock::Dirty(vec![4, 8]);
    let trig = PassTrigger::from(&legacy_dirty);
    assert_eq!(trig.as_legacy_clock(), Some(legacy_dirty));

    let exec = Execution {
        triggers: vec![
            TriggerSpec { passes: vec![PassId(0)], trigger: PassTrigger::Load },
            TriggerSpec {
                passes: vec![PassId(1)],
                trigger: PassTrigger::Dirty {
                    params: vec![12],
                    tables: vec![TableId(3)],
                    flags: DIRTY_FLAG_VIEWPORT | DIRTY_FLAG_CAMERA,
                },
            },
            TriggerSpec {
                passes: vec![PassId(2)],
                trigger: PassTrigger::Every { period: 4, phase: 1 },
            },
        ],
        view_targets: vec![ViewTarget {
            table: TableId(5),
            scale: 0.5,
            persistent: true,
            reset_on_cut: true,
        }],
        dynamic_dispatches: vec![
            DynamicDispatch::Pixels { pass: PassId(1), scale: 1.0, workgroup: [8, 8, 1] },
            DynamicDispatch::Target { pass: PassId(2), table: TableId(5), workgroup: [16, 8, 1] },
        ],
        module_caps: vec![
            ModuleCaps {
                module: ModuleId(0),
                required_features: GpuFeatures::F16 | GpuFeatures::SUBGROUPS | GpuFeatures::FLOAT32_ATOMICS,
                min_workgroup_storage: 32 * 1024,
                min_storage_binding: PORTABLE_MAX_STORAGE_BINDING,
                subgroup_size_range: [16, 64],
            },
            ModuleCaps::portable(ModuleId(1)),
        ],
        variant_groups: vec![VariantGroup {
            group_id: 0,
            choices: vec![
                VariantChoice {
                    required_features: GpuFeatures::F16 | GpuFeatures::SUBGROUPS,
                    min_workgroup_storage: 32 * 1024,
                    min_storage_binding: PORTABLE_MAX_STORAGE_BINDING,
                    passes: vec![PassId(10)],
                },
                VariantChoice {
                    required_features: GpuFeatures::empty(),
                    min_workgroup_storage: PORTABLE_MAX_WORKGROUP_STORAGE,
                    min_storage_binding: PORTABLE_MAX_STORAGE_BINDING,
                    passes: vec![PassId(11)],
                },
            ],
        }],
        determinism: vec![
            PassDeterminism::nondet(PassId(10), 1e-3, 2e-2, 38.0),
            PassDeterminism::exact(PassId(11)),
        ],
        ..Execution::default()
    };

    let table = exec.table().unwrap();
    assert_eq!(&table.initial[..4], &VERSION.to_le_bytes());
    let decoded = Execution::read(&table).unwrap();
    assert_eq!(decoded, exec);
    assert_eq!(decoded.table().unwrap().initial, table.initial);

    // Variant resolution across all 3 policies
    let (fastest, inactive_fast) = decoded
        .resolve_variants(
            GpuFeatures::F16 | GpuFeatures::SUBGROUPS,
            48 * 1024,
            PORTABLE_MAX_STORAGE_BINDING,
            VariantPolicy::Fastest,
        )
        .unwrap();
    assert_eq!(fastest[0].choice_index, 0);
    assert_eq!(inactive_fast, vec![PassId(11)]);

    let (portable, inactive_port) = decoded
        .resolve_variants(
            GpuFeatures::F16 | GpuFeatures::SUBGROUPS,
            48 * 1024,
            PORTABLE_MAX_STORAGE_BINDING,
            VariantPolicy::ForcePortable,
        )
        .unwrap();
    assert_eq!(portable[0].choice_index, 1);
    assert_eq!(inactive_port, vec![PassId(10)]);

    let (strict, inactive_strict) = decoded
        .resolve_variants(
            GpuFeatures::F16 | GpuFeatures::SUBGROUPS,
            48 * 1024,
            PORTABLE_MAX_STORAGE_BINDING,
            VariantPolicy::StrictDetOnly,
        )
        .unwrap();
    assert_eq!(strict[0].choice_index, 1);
    assert_eq!(inactive_strict, vec![PassId(10)]);
}

#[test]
fn execution_v3_and_v2_backward_compat_decode() {
    let put = |bytes: &mut Vec<u8>, word: u32| bytes.extend(word.to_le_bytes());

    // Build a raw Execution v3 descriptor payload by hand (header word = 3).
    let mut v3 = Vec::new();
    put(&mut v3, 3); // version = 3
    put(&mut v3, 1); // 1 initializer
    let name = b"bake_env";
    put(&mut v3, name.len() as u32);
    v3.extend_from_slice(name);
    put(&mut v3, 1); // 1 pass
    put(&mut v3, 7); // PassId(7)
    put(&mut v3, 0); // Clock::Load
    put(&mut v3, 0); // image = None
    put(&mut v3, 1); // 1 additive pass
    put(&mut v3, 2); // PassId(2)
    put(&mut v3, 1); // 1 buffer range
    put(&mut v3, 4); // PassId(4)
    put(&mut v3, 1); // group = 1
    put(&mut v3, 0); // slot = 0
    v3.extend(64u64.to_le_bytes()); // offset
    v3.extend(128u64.to_le_bytes()); // size
    put(&mut v3, 1); // 1 raster state
    put(&mut v3, 2); // PassId(2)
    put(&mut v3, 2); // CullMode::Back
    put(&mut v3, 1); // BlendMode::Additive
    put(&mut v3, 1); // 1 sampler
    put(&mut v3, 9); // TableId(9)
    put(&mut v3, 3); // nearest=true, repeat=true

    let v3_table = TableDecl {
        id: loft_ir::execution::DESCRIPTOR,
        format: ElemFormat::U8,
        lifetime: TableLifetime::Static,
        stride_bytes: 1,
        capacity: v3.len() as u32,
        initial: v3.clone().into_boxed_slice(),
    };
    let decoded = Execution::read(&v3_table).expect("v3 descriptor must decode");
    assert_eq!(decoded.initializers.len(), 1);
    assert_eq!(decoded.initializers[0].name, "bake_env");
    assert_eq!(decoded.additive, vec![PassId(2)]);
    assert_eq!(decoded.ranges.len(), 1);
    assert_eq!(decoded.ranges[0].offset, 64);
    assert_eq!(decoded.ranges[0].size, 128);
    assert_eq!(decoded.raster.len(), 1);
    assert_eq!(decoded.raster[0].cull, loft_ir::execution::CullMode::Back);
    assert_eq!(decoded.raster[0].blend, loft_ir::execution::BlendMode::Additive);
    assert_eq!(decoded.samplers.len(), 1);
    assert!(decoded.samplers[0].nearest && decoded.samplers[0].repeat);
    // All v4 fields default empty on v3 decode.
    assert!(decoded.triggers.is_empty());
    assert!(decoded.view_targets.is_empty());
    assert!(decoded.dynamic_dispatches.is_empty());
    assert!(decoded.module_caps.is_empty());
    assert!(decoded.variant_groups.is_empty());
    assert!(decoded.determinism.is_empty());
    // Re-encoding a v3-only Execution preserves exact v3 bytes!
    let reencoded = decoded.table().unwrap();
    assert_eq!(&reencoded.initial[..], v3.as_slice());

    // Build a raw Execution v2 payload (no raster/samplers).
    let mut v2 = Vec::new();
    put(&mut v2, 2); // version = 2
    put(&mut v2, 0); // initializers
    put(&mut v2, 1); // additive
    put(&mut v2, 3); // PassId(3)
    put(&mut v2, 0); // ranges
    let v2_table = TableDecl {
        id: loft_ir::execution::DESCRIPTOR,
        format: ElemFormat::U8,
        lifetime: TableLifetime::Static,
        stride_bytes: 1,
        capacity: v2.len() as u32,
        initial: v2.clone().into_boxed_slice(),
    };
    let decoded_v2 = Execution::read(&v2_table).expect("v2 descriptor must decode");
    assert_eq!(decoded_v2.additive, vec![PassId(3)]);
    assert!(decoded_v2.raster.is_empty() && decoded_v2.triggers.is_empty());
    assert_eq!(&decoded_v2.table().unwrap().initial[..], v2.as_slice());
}
