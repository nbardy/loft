use loft_format::bundle::{BundleError, decode, encode, validate_wgsl};
use loft_ir::*;
use std::collections::BTreeMap;

#[test]
fn container_rejects_corruption() {
    let module = b"@compute @workgroup_size(1) fn main() {}";
    let bundle = Bundle {
        modules: vec![ModuleBlob {
            id: ModuleId(4),
            hash: *blake3::hash(module).as_bytes(),
            target: ShaderTarget::Wgsl,
            bytes: module.as_slice().into(),
        }],
        tables: vec![TableDecl {
            id: TableId(7),
            format: ElemFormat::F32,
            lifetime: TableLifetime::DynamicArena { max_rows: 5 },
            stride_bytes: 4,
            capacity: 2,
            initial: [0x00, 0x00, 0x00, 0x80].as_slice().into(),
        }],
        rows: BTreeMap::from([(KindId(3), TableId(7))]),
        passes: vec![PassDecl {
            id: PassId(2),
            wave: 1,
            queue: QueueClass::Graphics,
            bindings: Box::new([]),
            run: PassRun::Compute {
                module: ModuleId(4),
                entry: "main".into(),
                dispatch: DispatchExtent::Fixed([1, 1, 1]),
            },
        }],
        ..Bundle::default()
    };
    let mut encoded = encode(&bundle);
    let decoded = decode(&encoded).unwrap();
    validate_wgsl(&decoded).unwrap();
    assert_eq!(encode(&decoded), encoded);
    assert_eq!(decoded.tables[0].initial.as_ref(), &[0, 0, 0, 0x80]);
    assert_eq!(
        decode(&encoded[..encoded.len() - 1]).unwrap_err(),
        BundleError::Truncated
    );
    *encoded.last_mut().unwrap() ^= 1;
    assert_eq!(decode(&encoded).unwrap_err(), BundleError::Hash);
}

#[test]
fn pass_tree_preserves_the_wire_depth_limit() {
    let pass = |run| PassDecl {
        id: PassId(0),
        wave: 0,
        queue: QueueClass::Graphics,
        bindings: Box::new([]),
        run,
    };
    let mut nested = pass(PassRun::GenerateMips {
        texture: TableId(1),
    });
    for depth in 1..=33 {
        let bundle = Bundle {
            passes: vec![nested.clone()],
            ..Bundle::default()
        };
        let bytes = encode(&bundle);
        if depth <= 32 {
            assert_eq!(encode(&decode(&bytes).unwrap()), bytes);
        } else {
            assert_eq!(decode(&bytes).unwrap_err(), BundleError::Encoding);
        }
        nested = pass(PassRun::PassLoop {
            max_iters: 2,
            cond_buf: None,
            body: Box::new([nested]),
        });
    }
}

#[test]
fn validate_wgsl_enforces_per_module_caps_on_fat_bundles() {
    use loft_ir::execution::{Execution, ModuleCaps};

    let portable_src = "@compute @workgroup_size(1) fn main() {}";
    let f16_src = "enable f16; @compute @workgroup_size(1) fn main() { let x: f16 = 1.0h; }";
    let subgroup_src = "@compute @workgroup_size(1) fn main() { let s = subgroupAdd(1u); }";
    let atomic_f32_src = "@group(0) @binding(0) var<storage, read_write> acc: atomic<f32>;
        @compute @workgroup_size(1) fn main() { atomicAdd(&acc, 1.0); }";
    let coop_src = "enable wgpu_cooperative_matrix; @compute @workgroup_size(1) fn main() {}";
    let dot_src = "@compute @workgroup_size(1) fn main() { let d = dot4I8Packed(1u, 2u); }";
    let rq_src = "enable wgpu_ray_query;
        @group(0) @binding(0) var scene: acceleration_structure;
        @compute @workgroup_size(1) fn main() {
            var q: ray_query;
            rayQueryInitialize(&q, scene, RayDesc(0u, 255u, 0.0, 1.0, vec3f(0.0), vec3f(0.0, 0.0, 1.0)));
            let hit = rayQueryProceed(&q);
        }";

    let blob = |id: u32, src: &str| ModuleBlob {
        id: ModuleId(id),
        hash: *blake3::hash(src.as_bytes()).as_bytes(),
        target: ShaderTarget::Wgsl,
        bytes: src.as_bytes().into(),
    };

    let exec = Execution {
        module_caps: vec![
            ModuleCaps::portable(ModuleId(0)),
            ModuleCaps { required_features: GpuFeatures::F16, ..ModuleCaps::portable(ModuleId(1)) },
            ModuleCaps { required_features: GpuFeatures::SUBGROUPS, ..ModuleCaps::portable(ModuleId(2)) },
            ModuleCaps { required_features: GpuFeatures::FLOAT32_ATOMICS, ..ModuleCaps::portable(ModuleId(3)) },
            ModuleCaps { required_features: GpuFeatures::COOP_MATRIX, ..ModuleCaps::portable(ModuleId(4)) },
            ModuleCaps { required_features: GpuFeatures::PACKED_INT8_DOT, ..ModuleCaps::portable(ModuleId(5)) },
            ModuleCaps { required_features: GpuFeatures::RAY_QUERY, ..ModuleCaps::portable(ModuleId(6)) },
        ],
        ..Execution::default()
    };

    let bundle = Bundle {
        modules: vec![
            blob(0, portable_src),
            blob(1, f16_src),
            blob(2, subgroup_src),
            blob(3, atomic_f32_src),
            blob(4, coop_src),
            blob(5, dot_src),
            blob(6, rq_src),
        ],
        tables: exec.table().into_iter().collect(),
        ..Bundle::default()
    };
    let encoded = encode(&bundle);
    let decoded = decode(&encoded).unwrap();
    validate_wgsl(&decoded).unwrap();

    // A module claiming portable caps must fail offline validation if it uses `enable f16;`.
    let bad_exec = Execution {
        module_caps: vec![ModuleCaps::portable(ModuleId(0))],
        ..Execution::default()
    };
    let bad_bundle = Bundle {
        modules: vec![blob(0, f16_src)],
        tables: bad_exec.table().into_iter().collect(),
        ..Bundle::default()
    };
    assert!(matches!(validate_wgsl(&bad_bundle), Err(BundleError::Shader(ModuleId(0), _))));
}

#[test]
fn validates_wgsl_with_legacy_loft_capabilities() {
    for source in [
        "@compute @workgroup_size(1) fn main() { let sum = subgroupAdd(1u); }",
        "enable f16; @compute @workgroup_size(1) fn main() { let value = 1.0h; }",
        "@group(0) @binding(0) var<storage, read_write> sum: atomic<f32>;
         @compute @workgroup_size(1) fn main() { atomicAdd(&sum, 1.0); }",
        "enable wgpu_ray_query;
         @group(0) @binding(0) var scene: acceleration_structure;
         @compute @workgroup_size(1) fn main() {
             var query: ray_query;
             rayQueryInitialize(&query, scene, RayDesc(0u, 255u, 0.0, 1.0, vec3f(0.0), vec3f(0.0, 0.0, 1.0)));
             let hit = rayQueryProceed(&query);
         }",
    ] {
        let bundle = Bundle {
            modules: vec![ModuleBlob {
                id: ModuleId(0),
                hash: *blake3::hash(source.as_bytes()).as_bytes(),
                target: ShaderTarget::Wgsl,
                bytes: source.as_bytes().into(),
            }],
            ..Bundle::default()
        };
        validate_wgsl(&bundle).unwrap_or_else(|err| panic!("{source}\n{err:?}"));
    }
}
