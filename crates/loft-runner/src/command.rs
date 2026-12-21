//! A prepared device pass. All handles are retained until the pass is recorded.
use crate::{Result, RunnerError, attachments::Canvas};
use loft_ir::{DispatchExtent, ModuleId, TableId, execution::{BlendMode, CullMode, STEP_UNIFORM_STRIDE}};
use std::{ops::Range, sync::Arc, time::Duration};
use wgpu::*;

#[derive(Clone, Copy)]
pub struct Stamps<'a> { pub set: &'a QuerySet, pub start: Option<u32>, pub end: Option<u32> }

#[derive(Clone)]
pub enum Work { Direct([u32; 3]), Indirect(Buffer, u64) }

impl Work {
    pub fn resolve<'a>(extent: &DispatchExtent, limit: u32, rows: impl Fn(TableId) -> u32, bytes: impl Fn(TableId) -> Result<&'a Buffer>) -> Result<Work> {
        let work = match *extent {
            DispatchExtent::Fixed(size) => Work::Direct(size),
            DispatchExtent::FromRowCount { table, workgroup_x } => Work::Direct([rows(table).div_ceil(workgroup_x), 1, 1]),
            DispatchExtent::Indirect { buf, offset_bytes } => {
                let buf = bytes(buf)?;
                if !buf.usage().contains(BufferUsages::INDIRECT) || u64::from(offset_bytes) + 12 > buf.size() { return Err(RunnerError::Capacity); }
                Work::Indirect(buf.clone(), offset_bytes.into())
            }
        };
        if matches!(work, Work::Direct(size) if size.into_iter().any(|n| n > limit)) { return Err(RunnerError::Capacity); }
        Ok(work)
    }
    pub fn is_non_empty(&self) -> bool { match self { Work::Direct(sz) => !sz.contains(&0), Work::Indirect(..) => true } }
}

pub fn compute_pipeline(device: &Device, layout: &PipelineLayout, module: &ShaderModule, entry: &str, cache: Option<&PipelineCache>) -> ComputePipeline {
    device.create_compute_pipeline(&ComputePipelineDescriptor {
        label: None, layout: Some(layout), module, entry_point: Some(entry), compilation_options: Default::default(), cache,
    })
}

pub struct Dispatch { pub pipeline: ComputePipeline, pub groups: Vec<BindGroup>, pub work: Work }
pub struct StepDispatch { pub dispatch: Dispatch, pub step_offset: u32 }
pub struct LoopGroup { pub variants: Vec<BindGroup>, pub parity_bits: Vec<u8> }
pub struct LoopStep { pub pipeline: ComputePipeline, pub groups: Vec<LoopGroup>, pub write_mask: u64, pub work: Work }
pub struct LoopSeq { pub fixed: BindGroup, pub steps: Vec<LoopStep>, pub ping_pong_tables: Vec<TableId> }
pub struct LoopRun { pub seq: Arc<LoopSeq>, pub iters: u32, pub step_base_offset: u32, pub initial_parity: u64 }

impl LoopRun {
    pub fn final_parity(&self) -> u64 {
        if self.iters & 1 == 0 { self.initial_parity }
        else { self.initial_parity ^ self.seq.steps.iter().fold(0u64, |a, s| a ^ s.write_mask) }
    }
}

pub use crate::attachments::{Color, Depth};

pub enum DrawSource<'a> {
    Direct { vertices: Range<u32>, instances: Range<u32> },
    Indirect { args: &'a Buffer, offset: u64 },
    Indexed { args: &'a Buffer, offset: u64, indices: &'a Buffer, format: IndexFormat },
}
pub struct Draw<'a> { pub pipeline: &'a RenderPipeline, pub groups: Vec<&'a BindGroup>, pub vertex: Option<&'a Buffer>, pub source: DrawSource<'a> }

#[derive(Clone)]
pub enum OwnedDrawSource {
    Indirect { args: Buffer, offset: u64 },
    Indexed { args: Buffer, offset: u64, indices: Buffer, format: IndexFormat, index_size: Option<u64> },
}
#[derive(Clone)]
pub struct DirectDraw { pub pipeline: RenderPipeline, pub groups: Vec<BindGroup>, pub vertex: Option<Buffer>, pub source: OwnedDrawSource }

#[derive(Clone)]
pub enum Raster {
    Bundle { bundle: RenderBundle, draws: u32 },
    Direct { draws: Vec<DirectDraw>, step_offset: u32 },
    Scissored { pipeline: RenderPipeline, groups: Vec<BindGroup>, vertex: Option<Buffer>, args: Buffer, size: [u32; 2], side: u32, step_offset: u32 },
}

impl Raster {
    pub fn prepare<'a>(device: &Device, desc: &RenderBundleEncoderDescriptor<'_>, fixed: &[&BindGroup], draws: impl IntoIterator<Item = Draw<'a>>) -> Self {
        Self::prepare_sized(device, desc, fixed, draws.into_iter().map(|d| (d, None)), None)
    }

    pub(crate) fn prepare_sized<'a>(
        device: &Device, desc: &RenderBundleEncoderDescriptor<'_>, fixed: &[&BindGroup],
        draws: impl IntoIterator<Item = (Draw<'a>, Option<u64>)>, group0_offset: Option<u32>,
    ) -> Self {
        let mut enc = device.create_render_bundle_encoder(desc);
        for (i, g) in fixed.iter().enumerate() {
            if i == 0 && let Some(off) = group0_offset { enc.set_bind_group(0, *g, &[off]); } else { enc.set_bind_group(i as u32, *g, &[]); }
        }
        let mut count = 0;
        for (draw, index_size) in draws {
            enc.set_pipeline(draw.pipeline);
            if let Some(v) = draw.vertex { enc.set_vertex_buffer(0, v.slice(..)); }
            for (i, g) in draw.groups.iter().enumerate() { enc.set_bind_group((fixed.len() + i) as u32, *g, &[]); }
            match draw.source {
                DrawSource::Direct { vertices, instances } => enc.draw(vertices, instances),
                DrawSource::Indirect { args, offset } => enc.draw_indirect(args, offset),
                DrawSource::Indexed { args, offset, indices, format } => {
                    enc.set_index_buffer(index_size.map_or_else(|| indices.slice(..), |s| indices.slice(..s)), format);
                    enc.draw_indexed_indirect(args, offset);
                }
            }
            count += 1;
        }
        Self::Bundle { bundle: enc.finish(&RenderBundleDescriptor { label: desc.label }), draws: count }
    }

    pub fn attach(&self, colors: Vec<Color>, depth: Option<Depth>) -> Pass { Pass::Render { colors, depth, rasters: vec![self.clone()] } }
}

pub enum Pass {
    Compute(Vec<Dispatch>),
    ComputeStep(Vec<StepDispatch>),
    ComputeLoop(LoopRun),
    Render { colors: Vec<Color>, depth: Option<Depth>, rasters: Vec<Raster> },
}

impl Pass {
    #[allow(clippy::result_large_err)]
    pub fn append(&mut self, next: Self) -> std::result::Result<(), Self> {
        match (self, next) {
            (Self::Compute(a), Self::Compute(b)) => a.extend(b),
            (Self::ComputeStep(a), Self::ComputeStep(b)) => a.extend(b),
            (Self::Render { colors: a, depth: x, rasters: r }, Self::Render { colors: b, depth: y, rasters: s })
                if a.iter().map(|c| (&c.view, c.resolve_target.as_ref())).eq(b.iter().map(|c| (&c.view, c.resolve_target.as_ref())))
                    && x.as_ref().map(|d| &d.view) == y.as_ref().map(|d| &d.view) => r.extend(s),
            (_, next) => return Err(next),
        }
        Ok(())
    }

    pub fn timestamp_required(&self) -> bool {
        match self {
            Self::Compute(k) => k.iter().any(|k| k.work.is_non_empty()),
            Self::ComputeStep(k) => k.iter().any(|k| k.dispatch.work.is_non_empty()),
            Self::ComputeLoop(r) => r.iters > 0 && r.seq.steps.iter().any(|s| s.work.is_non_empty()),
            Self::Render { .. } => true,
        }
    }

    pub fn record(&self, encoder: &mut CommandEncoder, stamps: Option<Stamps<'_>>) -> u32 {
        self.record_with_dispatch_stamps(encoder, stamps, false)
    }

    pub fn record_with_dispatch_stamps(&self, encoder: &mut CommandEncoder, stamps: Option<Stamps<'_>>, inside_pass: bool) -> u32 {
        match self {
            Self::Compute(k) => record_compute_iter(encoder, stamps, inside_pass, k.iter().map(|d| (d, None))),
            Self::ComputeStep(k) => record_compute_iter(encoder, stamps, inside_pass, k.iter().map(|d| (&d.dispatch, Some(d.step_offset)))),
            Self::ComputeLoop(run) => record_compute_loop(encoder, run, stamps),
            Self::Render { colors, depth, rasters } => record_render(encoder, colors, depth.as_ref(), rasters, stamps, None),
        }
    }
}

fn begin_compute<'a>(enc: &'a mut CommandEncoder, stamps: Option<Stamps<'a>>) -> ComputePass<'a> {
    let timestamp_writes = stamps.map(|s| ComputePassTimestampWrites { query_set: s.set, beginning_of_pass_write_index: s.start, end_of_pass_write_index: s.end });
    enc.begin_compute_pass(&ComputePassDescriptor { label: None, timestamp_writes })
}

fn record_compute_iter<'a>(
    enc: &mut CommandEncoder, stamps: Option<Stamps<'_>>, inside_pass: bool,
    items: impl ExactSizeIterator<Item = (&'a Dispatch, Option<u32>)>,
) -> u32 {
    let count = items.len() as u32;
    let inline = inside_pass && count > 0 && stamps.is_some_and(|s| s.start.is_some() && s.end.is_some());
    let mut pass = begin_compute(enc, (!inline).then_some(stamps).flatten());
    let per_dispatch = inline && stamps.is_some_and(|s| {
        let (Some(start), Some(end)) = (s.start, s.end) else { return false; };
        count.checked_mul(2).and_then(|n| start.checked_add(n)).is_some_and(|hi| hi <= end.saturating_add(1) && hi <= s.set.count())
    });
    for (idx, (k, step_off)) in items.enumerate() {
        let i = idx as u32;
        if inline && let Some(s) = stamps && let Some(start) = s.start {
            if per_dispatch { pass.write_timestamp(s.set, start + i * 2); }
            else if i == 0 { pass.write_timestamp(s.set, start); }
        }
        pass.set_pipeline(&k.pipeline);
        for (slot, g) in k.groups.iter().enumerate() {
            if slot == 0 && let Some(off) = step_off { pass.set_bind_group(0, g, &[off]); } else { pass.set_bind_group(slot as u32, g, &[]); }
        }
        dispatch_work(&mut pass, &k.work);
        if inline && let Some(s) = stamps {
            if per_dispatch && let Some(start) = s.start { pass.write_timestamp(s.set, start + i * 2 + 1); }
            else if i + 1 == count && let Some(end) = s.end { pass.write_timestamp(s.set, end); }
        }
    }
    count
}

fn record_compute_loop(enc: &mut CommandEncoder, run: &LoopRun, stamps: Option<Stamps<'_>>) -> u32 {
    let mut pass = begin_compute(enc, stamps);
    let mut parity = run.initial_parity;
    for iter in 0..run.iters {
        let dyn_offset = run.step_base_offset + iter * STEP_UNIFORM_STRIDE;
        for step in &run.seq.steps {
            pass.set_pipeline(&step.pipeline);
            pass.set_bind_group(0, &run.seq.fixed, &[dyn_offset]);
            for (slot, grp) in step.groups.iter().enumerate() {
                let mut idx = 0usize;
                for (pos, &bit) in grp.parity_bits.iter().enumerate() { idx |= (((parity >> bit) & 1) as usize) << pos; }
                pass.set_bind_group((slot + 1) as u32, &grp.variants[idx], &[]);
            }
            dispatch_work(&mut pass, &step.work);
            parity ^= step.write_mask;
        }
    }
    run.iters.saturating_mul(run.seq.steps.len() as u32)
}

#[inline]
fn dispatch_work(pass: &mut ComputePass<'_>, work: &Work) {
    match work { Work::Direct([x, y, z]) => pass.dispatch_workgroups(*x, *y, *z), Work::Indirect(b, o) => pass.dispatch_workgroups_indirect(b, *o) }
}

fn bind_render(pass: &mut RenderPass<'_>, pipeline: &RenderPipeline, vertex: Option<&Buffer>, groups: &[BindGroup], step_offset: u32) {
    pass.set_pipeline(pipeline);
    if let Some(v) = vertex { pass.set_vertex_buffer(0, v.slice(..)); }
    for (slot, g) in groups.iter().enumerate() {
        if slot == 0 { pass.set_bind_group(0, g, &[step_offset]); } else { pass.set_bind_group(slot as u32, g, &[]); }
    }
}

pub(crate) fn record_render(enc: &mut CommandEncoder, colors: &[Color], depth: Option<&Depth>, rasters: &[Raster], stamps: Option<Stamps<'_>>, band: Option<[u32; 3]>) -> u32 {
    let colors: Vec<_> = colors.iter().map(|c| Some(RenderPassColorAttachment {
        view: &c.view, ops: c.ops, resolve_target: c.resolve_target.as_ref(), depth_slice: None,
    })).collect();
    let depth_stencil_attachment = depth.map(|d| RenderPassDepthStencilAttachment { view: &d.view, depth_ops: d.ops, stencil_ops: d.stencil_ops });
    let timestamp_writes = stamps.map(|s| RenderPassTimestampWrites { query_set: s.set, beginning_of_pass_write_index: s.start, end_of_pass_write_index: s.end });
    let mut pass = enc.begin_render_pass(&RenderPassDescriptor { color_attachments: &colors, depth_stencil_attachment, timestamp_writes, ..Default::default() });
    if let Some([width, y, rows]) = band { pass.set_scissor_rect(0, y, width, rows); }
    let mut commands = 0;
    for run in rasters.chunk_by(|a, b| matches!((a, b), (Raster::Bundle { .. }, Raster::Bundle { .. }))) {
        match &run[0] {
            Raster::Bundle { .. } => pass.execute_bundles(run.iter().filter_map(|r| {
                let Raster::Bundle { bundle, draws } = r else { return None; };
                commands += *draws;
                Some(bundle)
            })),
            Raster::Direct { .. } => for raster in run {
                let Raster::Direct { draws, step_offset } = raster else { continue; };
                for draw in draws {
                    bind_render(&mut pass, &draw.pipeline, draw.vertex.as_ref(), &draw.groups, *step_offset);
                    match &draw.source {
                        OwnedDrawSource::Indirect { args, offset } => pass.draw_indirect(args, *offset),
                        OwnedDrawSource::Indexed { args, offset, indices, format, index_size } => {
                            pass.set_index_buffer(index_size.map_or_else(|| indices.slice(..), |s| indices.slice(..s)), *format);
                            pass.draw_indexed_indirect(args, *offset);
                        }
                    }
                    commands += 1;
                }
            },
            Raster::Scissored { .. } => for raster in run {
                let Raster::Scissored { pipeline, groups, vertex, args, size, side, step_offset } = raster else { continue; };
                bind_render(&mut pass, pipeline, vertex.as_ref(), groups, *step_offset);
                let mut offset = 0;
                for y in (0..size[1]).step_by(*side as usize) {
                    for x in (0..size[0]).step_by(*side as usize) {
                        pass.set_scissor_rect(x, y, (*side).min(size[0] - x), (*side).min(size[1] - y));
                        pass.draw_indirect(args, offset);
                        offset += size_of::<util::DrawIndirectArgs>() as u64;
                        commands += 1;
                    }
                }
                pass.set_scissor_rect(0, 0, size[0], size[1]);
            },
        }
    }
    commands
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum ExtendedBlend { Opaque, Alpha, Additive, PremultipliedAlpha, Multiply, Min, Max }

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct TargetState { pub blend: ExtendedBlend, pub write_mask: ColorWrites }

fn blend_state(mode: ExtendedBlend) -> Option<BlendState> {
    let op = |operation| {
        let c = BlendComponent { src_factor: BlendFactor::One, dst_factor: BlendFactor::One, operation };
        Some(BlendState { color: c, alpha: c })
    };
    match mode {
        ExtendedBlend::Opaque => None,
        ExtendedBlend::Alpha => Some(BlendState::ALPHA_BLENDING),
        ExtendedBlend::Additive => op(BlendOperation::Add),
        ExtendedBlend::PremultipliedAlpha => Some(BlendState::PREMULTIPLIED_ALPHA_BLENDING),
        ExtendedBlend::Multiply => Some(BlendState {
            color: BlendComponent { src_factor: BlendFactor::Dst, dst_factor: BlendFactor::Zero, operation: BlendOperation::Add },
            alpha: BlendComponent { src_factor: BlendFactor::DstAlpha, dst_factor: BlendFactor::Zero, operation: BlendOperation::Add },
        }),
        ExtendedBlend::Min => op(BlendOperation::Min),
        ExtendedBlend::Max => op(BlendOperation::Max),
    }
}

#[derive(Clone, PartialEq, Eq)]
pub struct RasterRecipe {
    canvas: Canvas, layout: PipelineLayout, vertex: String, vertex_layout: Option<(u64, Vec<VertexAttribute>)>,
    fragment: String, cull: CullMode, blend: BlendMode, module: ModuleId, target_states: Vec<TargetState>,
}
impl RasterRecipe {
    pub fn new(canvas: &Canvas, layout: &PipelineLayout, draw: &crate::schedule::Draw, cull: bool, additive: bool) -> Self {
        let (cull, blend) = draw.state.map_or_else(
            || (if cull { CullMode::Front } else { CullMode::None }, if additive { BlendMode::Additive } else { BlendMode::Opaque }),
            |s| (s.cull, s.blend),
        );
        Self { canvas: canvas.clone(), layout: layout.clone(), vertex: draw.decl.vertex_entry.clone(),
            vertex_layout: draw.vertex_layout.clone(), fragment: draw.decl.fragment_entry.clone(), cull, blend, module: draw.decl.module, target_states: Vec::new() }
    }

    pub fn with_target_states(mut self, states: Vec<TargetState>) -> Self { self.target_states = states; self }

    pub fn create(&self, device: &Device, shader: &ShaderModule, cache: Option<&PipelineCache>) -> RenderPipeline {
        let default_blend = match self.blend {
            BlendMode::Opaque => ExtendedBlend::Opaque,
            BlendMode::Alpha => ExtendedBlend::Alpha,
            BlendMode::Additive => ExtendedBlend::Additive,
        };
        let cull_mode = match self.cull { CullMode::None => None, CullMode::Front => Some(Face::Front), CullMode::Back => Some(Face::Back) };
        let targets: Vec<_> = self.canvas.colors.iter().enumerate().map(|(i, &format)| {
            let st = self.target_states.get(i).copied().unwrap_or(TargetState { blend: default_blend, write_mask: ColorWrites::ALL });
            Some(ColorTargetState { format, blend: blend_state(st.blend), write_mask: st.write_mask })
        }).collect();
        let vertex_layout = self.vertex_layout.as_ref().map(|(stride, attributes)| Some(VertexBufferLayout { array_stride: *stride, step_mode: VertexStepMode::Vertex, attributes }));
        device.create_render_pipeline(&RenderPipelineDescriptor {
            label: None, layout: Some(&self.layout),
            vertex: VertexState { module: shader, entry_point: Some(&self.vertex), buffers: vertex_layout.as_slice(), compilation_options: Default::default() },
            primitive: PrimitiveState { cull_mode, ..Default::default() },
            depth_stencil: self.canvas.depth_state(),
            multisample: MultisampleState { count: self.canvas.samples, ..Default::default() },
            fragment: (!self.fragment.is_empty()).then_some(FragmentState { module: shader, entry_point: Some(&self.fragment), targets: &targets, compilation_options: Default::default() }),
            multiview_mask: None, cache,
        })
    }

    pub fn name(&self) -> String { format!("{} {} {}", self.module.0, self.vertex, self.fragment) }
}

pub(crate) fn timed<T>(clock: Option<fn() -> Duration>, create: impl FnOnce() -> T) -> (T, f64) {
    let start = clock.map(|now| now());
    let value = create();
    (value, clock.zip(start).map_or(f64::NAN, |(now, s)| (now() - s).as_secs_f64() * 1e3))
}
