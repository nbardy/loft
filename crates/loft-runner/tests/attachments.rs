use loft_ir::*;
use loft_runner::{Result, RunnerError, bindings};
use std::collections::BTreeMap;
use wgpu::ShaderStages;

fn check_targets(passes: &[PassDecl]) -> Result<()> {
    let mut ids = std::collections::BTreeSet::new();
    for pass in passes {
        if let PassRun::RenderBundle {
            color_targets, depth, ..
        } = &pass.run
        {
            ids.extend(color_targets.iter().map(|t| t.table));
            ids.extend(depth.iter().map(|t| t.table));
        }
    }
    let bundle = Bundle {
        tables: ids
            .into_iter()
            .map(|id| TableDecl {
                id,
                format: ElemFormat::U32,
                lifetime: TableLifetime::External,
                capacity: 0,
                stride_bytes: 4,
                initial: Box::default(),
            })
            .collect(),
        passes: passes.to_vec(),
        ..Bundle::default()
    };
    loft_std::bundle::Resources::new(&bundle)?;
    Ok(())
}

fn pass(id: u32, run: PassRun) -> PassDecl {
    PassDecl {
        id: PassId(id),
        wave: 0,
        queue: QueueClass::Graphics,
        bindings: Box::default(),
        run,
    }
}

fn render(color: u32, depth: u32) -> PassRun {
    PassRun::RenderBundle {
        draws: Box::default(),
        color_targets: [TargetDesc { table: TableId(color) }].into(),
        depth: Some(DepthDesc {
            table: TableId(depth),
            write: true,
        }),
        msaa: 1,
    }
}

#[test]
fn distinct_logical_targets_cannot_alias_the_host_views() {
    let passes = [pass(0, render(1, 2)), pass(1, render(1, 2))];
    check_targets(&passes).unwrap();
    for next in [render(3, 2), render(1, 3)] {
        assert!(matches!(
            check_targets(&[passes[0].clone(), pass(1, next)]),
            Err(RunnerError::Unsupported(_))
        ));
    }
    assert_eq!(check_targets(&[pass(0, render(1, 1))]), Err(RunnerError::AbiMismatch));
}

#[test]
fn render_shader_validates_and_reflects_storage_in_both_stages() {
    use bindings::merge_bindings;
    let (shader, info) = loft_format::wgsl::validate(
        r#"
        @group(1) @binding(5) var<storage, read> data: array<vec4f>;
        @vertex fn vs(@builtin(vertex_index) i: u32) -> @builtin(position) vec4f {
            return data[i];
        }
        @fragment fn fs() -> @location(0) vec4f {
            return data[3];
        }
    "#,
        &mut naga::valid::Validator::new(naga::valid::ValidationFlags::all(), naga::valid::Capabilities::empty()),
    )
    .unwrap();
    let mut decl = pass(1, render(2, 3));
    decl.bindings = [PassBinding {
        group: 1,
        slot: 5,
        resource: TableId(1),
        access: BindAccess::ReadStorage,
    }]
    .into();
    let mut reflected = BTreeMap::new();
    for (i, stage) in [ShaderStages::VERTEX, ShaderStages::FRAGMENT].into_iter().enumerate() {
        let entries = bindings::reflect(&shader, info.get_entry_point(i), &decl).unwrap();
        merge_bindings(&mut reflected, entries, stage).unwrap();
    }
    assert_eq!(reflected[&(1, 5)].visibility, ShaderStages::VERTEX_FRAGMENT);
}

#[cfg(not(target_arch = "wasm32"))]
#[test]
fn host_color_and_depth_are_preserved_and_occlude_in_both_directions() {
    use loft_runner::attachments::{Attachments, Target};
    use wgpu::{CompareFunction, LoadOp, Operations, StoreOp, TextureFormat};

    // CPU twin of the attachment load and depth test on one covered pixel.
    fn load<T: Copy>(ops: Operations<T>, old: T) -> T {
        assert_eq!(ops.store, StoreOp::Store);
        assert!(matches!(ops.load, LoadOp::Load));
        old
    }

    let instance = wgpu::Instance::new(wgpu::InstanceDescriptor::new_without_display_handle_from_env());
    let adapter = pollster::block_on(instance.request_adapter(&Default::default())).unwrap();
    let (device, _) = pollster::block_on(adapter.request_device(&Default::default())).unwrap();
    let view = |format, sample_count| {
        device.create_texture(&wgpu::TextureDescriptor {
            label: None,
            size: wgpu::Extent3d { width: 1, height: 1, depth_or_array_layers: 1 },
            mip_level_count: 1,
            sample_count,
            dimension: wgpu::TextureDimension::D2,
            format,
            usage: wgpu::TextureUsages::RENDER_ATTACHMENT,
            view_formats: &[],
        }).create_view(&Default::default())
    };

    let host_color = wgpu::Color::GREEN;
    for samples in [1u8, 4] {
        let color = view(TextureFormat::Rgba8Unorm, u32::from(samples));
        let depth = view(TextureFormat::Depth32Float, u32::from(samples));
        for (convention, near, far) in [
            (DepthConvention::StandardZeroToOne, 0.25, 0.75),
            (DepthConvention::ReverseOneToZero, 0.75, 0.25),
        ] {
            let target = Target {
                color: &color,
                depth: Some(&depth),
                caps: HostCaps { depth_convention: convention, msaa_samples: samples, features: GpuFeatures::empty() },
            };
            for depth_write in [false, true] {
                let attachments = Attachments {
                    colors: [TargetDesc { table: TableId(0) }].into(),
                    depth: Some(DepthDesc { table: TableId(1), write: depth_write }),
                    samples,
                };
                let canvas = attachments.canvas(&target, |_| None).unwrap();
                let (colors, depth) = attachments.views(&target, |_| None, &mut Default::default());
                let depth_ops = depth.unwrap().ops;
                let state = canvas.depth_state().unwrap();
                let layout = canvas.depth_layout().unwrap();
                assert_eq!(layout.depth_read_only, !depth_write);
                assert!(layout.stencil_read_only);
                assert_eq!(state.depth_write_enabled, Some(depth_write));
                assert_eq!(depth_ops.is_some(), depth_write);
                let compare = state.depth_compare.unwrap();
                assert!(matches!(compare, CompareFunction::Less | CompareFunction::Greater));
                for (z, visible) in [(near, true), (far, false), (0.5, false)] {
                    let old_z = depth_ops.map_or(0.5, |ops| load(ops, 0.5));
                    let passes = (compare == CompareFunction::Less && z < old_z)
                        || (compare == CompareFunction::Greater && z > old_z);
                    let old_color = load(colors[0].ops, host_color);
                    let color = if passes { wgpu::Color::RED } else { old_color };
                    let depth = if passes && depth_write { z } else { old_z };
                    assert_eq!(color, if visible { wgpu::Color::RED } else { host_color });
                    assert_eq!(depth, if visible && depth_write { near } else { 0.5 });
                }
            }
        }
    }
}
