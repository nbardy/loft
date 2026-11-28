#![cfg(not(target_arch = "wasm32"))]

use loft_ir::*;
use loft_runner::{Runner, RunnerError, interop::buffer_usage, read_texture, schedule};
use std::sync::Arc;
use wgpu::{BufferUsages as B, IndexFormat, TextureUsages as T, util::DeviceExt};

const ARGS: TableId = TableId(0);
const INDICES: TableId = TableId(1);
const VERTICES: TableId = TableId(2);
const COLOR: TableId = TableId(3);
const CULL: PassId = PassId(0);
const DRAW: PassId = PassId(1);
const MODULE: ModuleId = ModuleId(0);

const SOURCE: &[u8] = br"
struct IndirectDrawArgs {
    index_count: u32,
    instance_count: u32,
    first_index: u32,
    base_vertex: i32,
    first_instance: u32,
}
struct Commands {
    padding: u32,
    draw: IndirectDrawArgs,
}
@group(2) @binding(0) var<storage, read_write> commands: Commands;
@group(1) @binding(0) var<storage, read> positions: array<vec2f>;

@compute @workgroup_size(1)
fn cull() {
    commands.draw = IndirectDrawArgs(3u, 1u, 1u, -1, 0u);
}

@vertex
fn pulled(@builtin(vertex_index) vertex: u32) -> @builtin(position) vec4f {
    return vec4f(positions[vertex], 0.0, 1.0);
}

@vertex
fn attributes(@location(0) position: vec2f) -> @builtin(position) vec4f {
    return vec4f(position, 0.0, 1.0);
}

@fragment
fn color() -> @location(0) vec4f {
    return vec4f(1.0, 0.0, 0.0, 1.0);
}
";

fn cases() -> impl Iterator<Item = (ElemFormat, IndexFormat, bool)> {
    [(ElemFormat::U16, IndexFormat::Uint16), (ElemFormat::U32, IndexFormat::Uint32)]
        .into_iter()
        .flat_map(|(format, gpu)| [false, true].map(|attributes| (format, gpu, attributes)))
}

fn bundle(format: ElemFormat, attributes: bool) -> Bundle {
    let positions = [[-1.0_f32, -1.0], [3.0, -1.0], [-1.0, 3.0], [3.0, -1.0]];
    let render_bindings = if attributes {
        Box::default()
    } else {
        [PassBinding { group: 1, slot: 0, resource: VERTICES, access: BindAccess::ReadStorage }].into()
    };
    Bundle {
        modules: vec![ModuleBlob {
            id: MODULE,
            target: ShaderTarget::Wgsl,
            hash: *blake3::hash(SOURCE).as_bytes(),
            bytes: SOURCE.into(),
        }],
        tables: vec![
            TableDecl {
                id: ARGS, format: ElemFormat::U32, lifetime: TableLifetime::DynamicArena { max_rows: 6 },
                stride_bytes: 4, capacity: 6, initial: Box::default(),
            },
            TableDecl {
                id: INDICES, format, lifetime: TableLifetime::External, stride_bytes: 4,
                capacity: if format == ElemFormat::U16 { 2 } else { 4 },
                initial: Box::default(),
            },
            TableDecl {
                id: VERTICES, format: ElemFormat::F32, lifetime: TableLifetime::Static,
                stride_bytes: 8, capacity: positions.len() as u32,
                initial: positions.into_iter().flatten().flat_map(f32::to_le_bytes).collect(),
            },
        ],
        resources: Resources { resets: vec![ARGS], ..Default::default() },
        passes: vec![
            PassDecl {
                id: CULL, wave: 0, queue: QueueClass::AsyncCompute,
                bindings: [PassBinding { group: 2, slot: 0, resource: ARGS, access: BindAccess::ReadWriteStorage }].into(),
                run: PassRun::Compute {
                    module: MODULE, entry: "cull".into(),
                    dispatch: DispatchExtent::FromRowCount { table: ARGS, workgroup_x: 1 },
                },
            },
            PassDecl {
                id: DRAW, wave: 0, queue: QueueClass::Graphics, bindings: render_bindings,
                run: PassRun::RenderBundle {
                    draws: [IndirectDraw {
                        module: MODULE, vertex_entry: if attributes { "attributes" } else { "pulled" }.into(),
                        fragment_entry: "color".into(), args: ARGS, offset_bytes: 4,
                        vertex: attributes.then_some(VERTICES), index: Some(INDICES),
                    }].into(),
                    color_targets: [TargetDesc { table: COLOR }].into(), depth: None, msaa: 1,
                },
            },
        ],
        ..Default::default()
    }
}

#[test]
fn cull_and_indexed_draw_link_in_order_with_combined_usage() {
    let link = |bundle: &Bundle| schedule::Schedule::new(bundle, wgpu::Features::empty());
    for (format, gpu_format, attributes) in cases() {
        let mut bundle = bundle(format, attributes);
        let schedule = link(&bundle).unwrap();
        let mut order = Vec::new();
        for item in &schedule.order {
            item.visit(&mut |id| order.push(id));
        }
        assert_eq!(order, [CULL, DRAW]);
        let schedule::Pass::Kernel { slots, .. } = &schedule.passes[&CULL] else {
            panic!("expected cull dispatch");
        };
        assert_eq!(slots[1][0].1, ARGS);
        let schedule::Pass::Draw(raster, _) = &schedule.passes[&DRAW] else {
            panic!("expected raster pass");
        };
        assert_eq!(raster.draws[0].index, Some((INDICES, gpu_format)));
        assert_eq!(raster.draws[0].vertex_layout.is_some(), attributes);
        assert!(buffer_usage(&bundle, ARGS).contains(B::STORAGE | B::INDIRECT | B::COPY_DST));
        assert!(buffer_usage(&bundle, INDICES).contains(B::INDEX));

        bundle.tables[1].format = ElemFormat::F32;
        assert!(matches!(link(&bundle), Err(RunnerError::AbiMismatch)));
        bundle.tables[1].format = format;
        bundle.tables[1].stride_bytes = 2;
        assert!(matches!(link(&bundle), Err(RunnerError::AbiMismatch)));
        bundle.tables[1].stride_bytes = 4;
        let PassRun::RenderBundle { draws, .. } = &mut bundle.passes[1].run else {
            unreachable!("fixture contains a raster pass");
        };
        draws[0].offset_bytes = 2;
        assert!(matches!(link(&bundle), Err(RunnerError::AbiMismatch)));
    }
}

#[test]
fn gpu_cull_drives_indexed_draws_for_both_vertex_paths() {
    let api = wgpu::Instance::new(wgpu::InstanceDescriptor::new_without_display_handle_from_env());
    let adapter = pollster::block_on(api.request_adapter(&Default::default())).unwrap();
    let (device, queue) = pollster::block_on(adapter.request_device(&Default::default())).unwrap();
    let (device, queue) = (Arc::new(device), Arc::new(queue));
    let mut runner = Runner::attach(Arc::clone(&device), Arc::clone(&queue), HostCaps {
        depth_convention: DepthConvention::StandardZeroToOne,
        msaa_samples: 1,
        features: GpuFeatures::empty(),
    }).with_adapter(adapter, None);
    let target = device.create_texture(&wgpu::TextureDescriptor {
        label: None, size: wgpu::Extent3d { width: 1, height: 1, depth_or_array_layers: 1 },
        mip_level_count: 1, sample_count: 1, dimension: wgpu::TextureDimension::D2,
        format: wgpu::TextureFormat::Rgba8Unorm, usage: T::RENDER_ATTACHMENT | T::COPY_SRC,
        view_formats: &[],
    });
    let view = target.create_view(&Default::default());
    let render = |runner: &mut Runner, id| {
        let mut encoder = device.create_command_encoder(&Default::default());
        drop(encoder.begin_render_pass(&wgpu::RenderPassDescriptor {
            color_attachments: &[Some(wgpu::RenderPassColorAttachment {
                view: &view, depth_slice: None, resolve_target: None,
                ops: wgpu::Operations { load: wgpu::LoadOp::Clear(wgpu::Color::BLUE), store: wgpu::StoreOp::Store },
            })],
            ..Default::default()
        }));
        let frame = runner.encode_into(id, &mut encoder, &view, None, 0.0, 1.0 / 120.0).unwrap();
        queue.submit([encoder.finish()]);
        (read_texture(&device, &queue, &target, 0).unwrap(), frame.resource_epoch)
    };

    for (format, _, attributes) in cases() {
        let id = runner.load_bundle(&bundle(format, attributes)).unwrap();
        // The draw skips the first index and subtracts one from the other three.
        let indices = [1, 3, 1, 2, 0, 0];
        let bytes: Vec<_> = if format == ElemFormat::U16 {
            indices.map(|i| i as u16).into_iter().flat_map(u16::to_le_bytes).collect()
        } else {
            indices.map(|i| i as u32).into_iter().flat_map(u32::to_le_bytes).collect()
        };
        let buffer = |usage| Arc::new(device.create_buffer_init(&wgpu::util::BufferInitDescriptor {
            label: None, contents: &bytes, usage,
        }));
        assert_eq!(runner.bind_external_buffer(id, INDICES, buffer(B::COPY_DST)), Err(RunnerError::AbiMismatch));
        let indices = buffer(B::INDEX | B::COPY_DST);
        runner.bind_external_buffer(id, INDICES, Arc::clone(&indices)).unwrap();
        assert_eq!(runner.set_table_active(id, ARGS, 7), Err(RunnerError::Capacity));

        runner.set_table_active(id, ARGS, 1).unwrap();
        let (pixel, epoch) = render(&mut runner, id);
        assert_eq!(pixel, [255, 0, 0, 255], "{format:?}, attributes={attributes}");

        runner.set_table_active(id, ARGS, 0).unwrap();
        assert_eq!(render(&mut runner, id), (vec![0, 0, 255, 255], epoch));

        runner.set_table_active(id, ARGS, 1).unwrap();
        let logical = if format == ElemFormat::U16 { 8 } else { 16 };
        assert_eq!(runner.write_table_bytes(id, INDICES, logical, &[0; 4]), Err(RunnerError::Capacity));
        assert_eq!(runner.write_table_bytes(id, INDICES, 2, &[0; 4]), Err(RunnerError::AbiMismatch));
        // Three copies of index 1 make a degenerate triangle.
        let degenerate: Vec<_> = if format == ElemFormat::U16 {
            [1u16; 4].into_iter().flat_map(u16::to_le_bytes).collect()
        } else {
            [1u32; 4].into_iter().flat_map(u32::to_le_bytes).collect()
        };
        runner.write_table_bytes(id, INDICES, 0, &degenerate).unwrap();
        assert!(Arc::ptr_eq(&indices, &runner.export_buffer(id, INDICES).unwrap()));
        assert_eq!(render(&mut runner, id), (vec![0, 0, 255, 255], epoch));
    }
}
