//! A prepared device pass. All handles are retained until the pass is recorded.
use crate::{Result, RunnerError, attachments::Canvas};
use loft_ir::{DispatchExtent, ModuleId, TableId, execution::{BlendMode, CullMode}};
use std::{ops::Range, time::Duration};
use wgpu::*;

#[derive(Clone, Copy)]
pub struct Stamps<'a> {
    pub set: &'a QuerySet,
    pub start: Option<u32>,
    pub end: Option<u32>,
}

pub enum Work {
    Direct([u32; 3]),
    Indirect(Buffer, u64),
}

impl Work {
    pub fn resolve<'a>(
        extent: &DispatchExtent,
        limit: u32,
        rows: impl Fn(TableId) -> u32,
        bytes: impl Fn(TableId) -> Result<&'a Buffer>,
    ) -> Result<Work> {
        let work = match *extent {
            DispatchExtent::Fixed(size) => Work::Direct(size),
            DispatchExtent::FromRowCount { table, workgroup_x } => {
                Work::Direct([rows(table).div_ceil(workgroup_x), 1, 1])
            }
            DispatchExtent::Indirect { buf, offset_bytes } => {
                let buf = bytes(buf)?;
                if !buf.usage().contains(BufferUsages::INDIRECT) || u64::from(offset_bytes) + 12 > buf.size()
                {
                    return Err(RunnerError::Capacity);
                }
                Work::Indirect(buf.clone(), offset_bytes.into())
            }
        };
        if matches!(work, Work::Direct(size) if size.into_iter().any(|n| n > limit)) {
            return Err(RunnerError::Capacity);
        }
        Ok(work)
    }
}

pub fn compute_pipeline(
    device: &Device, layout: &PipelineLayout, module: &ShaderModule, entry: &str, cache: Option<&PipelineCache>,
) -> ComputePipeline {
    device.create_compute_pipeline(&ComputePipelineDescriptor {
        label: None, layout: Some(layout), module, entry_point: Some(entry), compilation_options: Default::default(), cache,
    })
}

pub struct Dispatch {
    pub pipeline: ComputePipeline,
    pub groups: Vec<BindGroup>,
    pub work: Work,
}

pub use crate::attachments::{Color, Depth};

pub enum DrawSource<'a> {
    Direct { vertices: Range<u32>, instances: Range<u32> },
    Indirect { args: &'a Buffer, offset: u64 },
    Indexed { args: &'a Buffer, offset: u64, indices: &'a Buffer, format: IndexFormat },
}

pub struct Draw<'a> {
    pub pipeline: &'a RenderPipeline,
    pub groups: Vec<&'a BindGroup>,
    pub vertex: Option<&'a Buffer>,
    pub source: DrawSource<'a>,
}

#[derive(Clone)]
pub enum Raster {
    Bundle { bundle: RenderBundle, draws: u32 },
    Scissored { pipeline: RenderPipeline, groups: Vec<BindGroup>, vertex: Option<Buffer>, args: Buffer, size: [u32; 2], side: u32 },
}

impl Raster {
    pub fn prepare<'a>(
        device: &Device, desc: &RenderBundleEncoderDescriptor<'_>, fixed: &[&BindGroup],
        draws: impl IntoIterator<Item = Draw<'a>>,
    ) -> Self {
        Self::prepare_sized(device, desc, fixed, draws.into_iter().map(|draw| (draw, None)))
    }

    pub(crate) fn prepare_sized<'a>(
        device: &Device, desc: &RenderBundleEncoderDescriptor<'_>, fixed: &[&BindGroup],
        draws: impl IntoIterator<Item = (Draw<'a>, Option<u64>)>,
    ) -> Self {
        let mut enc = device.create_render_bundle_encoder(desc);
        for (i, group) in fixed.iter().enumerate() {
            enc.set_bind_group(i as u32, *group, &[]);
        }
        let mut count = 0;
        for (draw, index_size) in draws {
            enc.set_pipeline(draw.pipeline);
            if let Some(vertex) = draw.vertex {
                enc.set_vertex_buffer(0, vertex.slice(..));
            }
            for (i, group) in draw.groups.iter().enumerate() {
                enc.set_bind_group((fixed.len() + i) as u32, *group, &[]);
            }
            match draw.source {
                DrawSource::Direct { vertices, instances } => enc.draw(vertices, instances),
                DrawSource::Indirect { args, offset } => enc.draw_indirect(args, offset),
                DrawSource::Indexed { args, offset, indices, format } => {
                    let slice = index_size.map_or_else(|| indices.slice(..), |size| indices.slice(..size));
                    enc.set_index_buffer(slice, format);
                    enc.draw_indexed_indirect(args, offset);
                }
            }
            count += 1;
        }
        let bundle = enc.finish(&RenderBundleDescriptor { label: desc.label });
        Self::Bundle { bundle, draws: count }
    }

    pub fn attach(&self, colors: Vec<Color>, depth: Option<Depth>) -> Pass {
        Pass::Render { colors, depth, rasters: vec![self.clone()] }
    }
}

pub enum Pass {
    Compute(Vec<Dispatch>),
    Render { colors: Vec<Color>, depth: Option<Depth>, rasters: Vec<Raster> },
}

impl Pass {
    #[allow(clippy::result_large_err)]
    pub fn append(&mut self, next: Self) -> std::result::Result<(), Self> {
        match (self, next) {
            (Self::Compute(a), Self::Compute(b)) => a.extend(b),
            (Self::Render { colors: a, depth: x, rasters: r },
             Self::Render { colors: b, depth: y, rasters: s })
                if a.iter().map(|c| &c.view).eq(b.iter().map(|c| &c.view))
                    && x.as_ref().map(|d| &d.view) == y.as_ref().map(|d| &d.view) => r.extend(s),
            (_, next) => return Err(next),
        }
        Ok(())
    }

    /// Empty direct dispatches may produce no timestamp samples on Metal.
    /// Indirect work remains required: its GPU-resolved size is not known here.
    pub fn timestamp_required(&self) -> bool {
        match self {
            Self::Compute(kernels) => kernels.iter().any(|k| match &k.work {
                Work::Direct(size) => !size.contains(&0),
                Work::Indirect(..) => true,
            }),
            Self::Render { .. } => true,
        }
    }

    pub fn record(&self, encoder: &mut CommandEncoder, stamps: Option<Stamps<'_>>) -> u32 {
        match self {
            Self::Compute(kernels) => record_compute(encoder, kernels, stamps),
            Self::Render { colors, depth, rasters } => record_render(encoder, colors, depth.as_ref(), rasters, stamps),
        }
    }
}

fn record_compute(enc: &mut CommandEncoder, kernels: &[Dispatch], stamps: Option<Stamps<'_>>) -> u32 {
    let timestamp_writes = stamps.map(|s| ComputePassTimestampWrites {
        query_set: s.set, beginning_of_pass_write_index: s.start, end_of_pass_write_index: s.end,
    });
    let mut pass = enc.begin_compute_pass(&ComputePassDescriptor { label: None, timestamp_writes });
    for kernel in kernels {
        pass.set_pipeline(&kernel.pipeline);
        for (i, group) in kernel.groups.iter().enumerate() {
            pass.set_bind_group(i as u32, group, &[]);
        }
        match &kernel.work {
            Work::Direct([x, y, z]) => pass.dispatch_workgroups(*x, *y, *z),
            Work::Indirect(buffer, offset) => pass.dispatch_workgroups_indirect(buffer, *offset),
        }
    }
    kernels.len() as u32
}

fn record_render(enc: &mut CommandEncoder, colors: &[Color], depth: Option<&Depth>,
                 rasters: &[Raster], stamps: Option<Stamps<'_>>) -> u32 {
    let colors: Vec<_> = colors.iter().map(|c| Some(RenderPassColorAttachment {
        view: &c.view, ops: c.ops, resolve_target: None, depth_slice: None,
    })).collect();
    let depth_stencil_attachment = depth.map(|d| RenderPassDepthStencilAttachment {
        view: &d.view, depth_ops: d.ops, stencil_ops: None,
    });
    let timestamp_writes = stamps.map(|s| RenderPassTimestampWrites {
        query_set: s.set, beginning_of_pass_write_index: s.start, end_of_pass_write_index: s.end,
    });
    let mut pass = enc.begin_render_pass(&RenderPassDescriptor {
        color_attachments: &colors, depth_stencil_attachment, timestamp_writes, ..Default::default()
    });
    let mut commands = 0;
    for run in rasters.chunk_by(|a,b| matches!((a,b), (Raster::Bundle { .. }, Raster::Bundle { .. }))) {
        match &run[0] {
            Raster::Bundle { .. } => pass.execute_bundles(run.iter().filter_map(|r| {
                let Raster::Bundle { bundle, draws } = r else { return None; };
                commands += *draws;
                Some(bundle)
            })),
            Raster::Scissored { pipeline, groups, vertex, args, size, side } => {
                pass.set_pipeline(pipeline);
                if let Some(vertex) = vertex {
                    pass.set_vertex_buffer(0, vertex.slice(..));
                }
                for (slot, group) in groups.iter().enumerate() {
                    pass.set_bind_group(slot as u32, group, &[]);
                }
                let mut offset = 0;
                for y in (0..size[1]).step_by(*side as usize) {
                    for x in (0..size[0]).step_by(*side as usize) {
                        pass.set_scissor_rect(x, y, (*side).min(size[0] - x), (*side).min(size[1] - y));
                        pass.draw_indirect(args, offset);
                        offset += size_of::<util::DrawIndirectArgs>() as u64;
                        commands += 1;
                    }
                }
                // Later draws inherit the scissor, including a following cached bundle.
                pass.set_scissor_rect(0, 0, size[0], size[1]);
            }
        }
    }
    commands
}

#[derive(Clone, PartialEq, Eq)]
pub struct RasterRecipe {
    canvas: Canvas,
    layout: PipelineLayout,
    vertex: String,
    vertex_layout: Option<(u64, Vec<VertexAttribute>)>,
    fragment: String,
    cull: CullMode,
    blend: BlendMode,
    module: ModuleId,
}
impl RasterRecipe {
    pub fn new(canvas: &Canvas, layout: &PipelineLayout, draw: &crate::schedule::Draw, cull: bool, additive: bool) -> Self {
        let (cull, blend) = draw.state.map_or_else(
            || (if cull { CullMode::Front } else { CullMode::None },
                if additive { BlendMode::Additive } else { BlendMode::Opaque }),
            |state| (state.cull, state.blend),
        );
        Self { canvas: canvas.clone(), layout: layout.clone(), vertex: draw.decl.vertex_entry.clone(),
            vertex_layout: draw.vertex_layout.clone(),
            fragment: draw.decl.fragment_entry.clone(), cull, blend, module: draw.decl.module }
    }

    pub fn create(&self, device: &Device, shader: &ShaderModule, cache: Option<&PipelineCache>) -> RenderPipeline {
        let blend = match self.blend {
            BlendMode::Opaque => None,
            BlendMode::Alpha => Some(BlendState::ALPHA_BLENDING),
            BlendMode::Additive => {
                let component = BlendComponent { src_factor: BlendFactor::One, dst_factor: BlendFactor::One, operation: BlendOperation::Add };
                Some(BlendState { color: component, alpha: component })
            }
        };
        let cull_mode = match self.cull {
            CullMode::None => None,
            CullMode::Front => Some(Face::Front),
            CullMode::Back => Some(Face::Back),
        };
        let targets = self.canvas.colors.iter().map(|&format| Some(ColorTargetState {
            format, blend, write_mask: ColorWrites::ALL,
        })).collect::<Vec<_>>();
        let vertex_layout = self.vertex_layout.as_ref().map(|(stride, attributes)| Some(VertexBufferLayout {
            array_stride: *stride, step_mode: VertexStepMode::Vertex, attributes,
        }));
        device.create_render_pipeline(&RenderPipelineDescriptor {
            label: None, layout: Some(&self.layout),
            vertex: VertexState { module: shader, entry_point: Some(&self.vertex),
                buffers: vertex_layout.as_slice(), compilation_options: Default::default() },
            primitive: PrimitiveState { cull_mode, ..Default::default() },
            depth_stencil: self.canvas.depth_state(),
            multisample: MultisampleState { count: self.canvas.samples, ..Default::default() },
            fragment: (!self.fragment.is_empty()).then_some(FragmentState {
                module: shader, entry_point: Some(&self.fragment), targets: &targets, compilation_options: Default::default()
            }), multiview_mask: None, cache,
        })
    }

    pub fn name(&self) -> String { format!("{} {} {}", self.module.0, self.vertex, self.fragment) }
}

pub(crate) fn timed<T>(clock: Option<fn() -> Duration>, create: impl FnOnce() -> T) -> (T, f64) {
    let start = clock.map(|now| now());
    let value = create();
    let ms = clock.zip(start).map_or(f64::NAN, |(now, start)| (now() - start).as_secs_f64() * 1e3);
    (value, ms)
}
