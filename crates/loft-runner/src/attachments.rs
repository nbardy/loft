use crate::{Result, RunnerError};
use loft_ir::*;
use std::collections::{BTreeMap, BTreeSet};
use wgpu::{CompareFunction, LoadOp, Operations, RenderBundleDepthStencil, StoreOp, TextureFormat, TextureView};

pub struct Color { pub view: TextureView, pub resolve_target: Option<TextureView>, pub ops: Operations<wgpu::Color> }
impl Color {
    pub fn stored(view: TextureView, ops: Operations<wgpu::Color>) -> Self { Self { view, resolve_target: None, ops } }
    pub fn with_resolve(view: TextureView, resolve_target: Option<TextureView>, ops: Operations<wgpu::Color>) -> Self {
        Self { view, resolve_target, ops }
    }
}

pub struct Depth { pub view: TextureView, pub ops: Option<Operations<f32>>, pub stencil_ops: Option<Operations<u32>> }
impl Depth {
    pub fn new(view: TextureView, ops: Option<Operations<f32>>, stencil_ops: Option<Operations<u32>>) -> Self {
        Self { view, ops, stencil_ops }
    }
}

pub struct Target<'a> { pub color: &'a TextureView, pub depth: Option<&'a TextureView>, pub caps: HostCaps }

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Canvas {
    pub colors: Vec<TextureFormat>, depth: Option<TextureFormat>, pub samples: u32,
    comparison: CompareFunction, depth_write: bool, stencil_read_only: bool,
    depth_bias_constant: i32, depth_bias_slope_bits: u32, depth_bias_clamp_bits: u32,
}

impl Canvas {
    pub fn with_depth_compare(mut self, compare: CompareFunction) -> Self { self.comparison = compare; self }
    pub fn with_depth_bias(mut self, constant: i32, slope_scale: f32, clamp: f32) -> Self {
        self.depth_bias_constant = constant;
        self.depth_bias_slope_bits = slope_scale.to_bits();
        self.depth_bias_clamp_bits = clamp.to_bits();
        self
    }
    pub fn with_stencil_write(mut self, write: bool) -> Self { self.stencil_read_only = !write; self }
    pub fn depth_state(&self) -> Option<wgpu::DepthStencilState> {
        self.depth.map(|format| wgpu::DepthStencilState {
            format, depth_write_enabled: Some(self.depth_write), depth_compare: Some(self.comparison), stencil: Default::default(),
            bias: wgpu::DepthBiasState {
                constant: self.depth_bias_constant,
                slope_scale: f32::from_bits(self.depth_bias_slope_bits),
                clamp: f32::from_bits(self.depth_bias_clamp_bits),
            },
        })
    }
    pub fn depth_layout(&self) -> Option<RenderBundleDepthStencil> {
        self.depth.map(|format| RenderBundleDepthStencil {
            format, depth_read_only: !self.depth_write, stencil_read_only: self.stencil_read_only,
        })
    }
}

fn comparison(c: DepthConvention) -> CompareFunction {
    match c { DepthConvention::StandardZeroToOne => CompareFunction::Less, DepthConvention::ReverseOneToZero => CompareFunction::Greater }
}

pub struct Attachments { pub colors: Box<[TargetDesc]>, pub depth: Option<DepthDesc>, pub samples: u8 }

impl Attachments {
    pub fn canvas<'a>(&self, target: &Target<'_>, internal: impl Fn(TableId) -> Option<(&'a TextureView, TextureDecl)>) -> Result<Canvas> {
        let samples = u32::from(self.samples);
        let check = |view: &TextureView, depth: bool| {
            let (tex, fmt) = (view.texture(), view.texture().format());
            if tex.sample_count() != samples || tex.dimension() != wgpu::TextureDimension::D2
                || !tex.usage().contains(wgpu::TextureUsages::RENDER_ATTACHMENT)
                || if depth { !fmt.has_depth_aspect() } else { fmt.is_depth_stencil_format() }
            { return Err(RunnerError::AbiMismatch); }
            Ok(fmt)
        };
        let mut uses_host_color = false;
        let colors = self.colors.iter().map(|t| {
            let view = internal(t.table).map(|(v, _)| v).unwrap_or_else(|| { uses_host_color = true; target.color });
            check(view, false)
        }).collect::<Result<Vec<_>>>()?;
        let comparison = comparison(target.caps.depth_convention);
        let depth = if let Some(d) = &self.depth {
            let view = match internal(d.table) {
                Some((v, _)) => v,
                None => target.depth.ok_or(RunnerError::AbiMismatch)?,
            };
            Some(check(view, true)?)
        } else { None };
        if uses_host_color && self.samples != target.caps.msaa_samples { return Err(RunnerError::AbiMismatch); }
        Ok(Canvas {
            colors, depth, samples, comparison, depth_write: self.depth.as_ref().is_some_and(|t| t.write),
            stencil_read_only: true, depth_bias_constant: 0, depth_bias_slope_bits: 0, depth_bias_clamp_bits: 0,
        })
    }

    pub fn views<'a>(&self, target: &Target<'_>, internal: impl Fn(TableId) -> Option<(&'a TextureView, TextureDecl)>, written: &mut BTreeSet<TableId>) -> (Vec<Color>, Option<Depth>) {
        let empty = BTreeSet::new();
        self.views_with_persistence(target, |id, _| internal(id), written, &empty, &empty)
    }

    pub fn views_with_persistence<'a>(
        &self, target: &Target<'_>, internal: impl Fn(TableId, bool) -> Option<(&'a TextureView, TextureDecl)>,
        written: &mut BTreeSet<TableId>, persistent: &BTreeSet<TableId>, force_clear: &BTreeSet<TableId>,
    ) -> (Vec<Color>, Option<Depth>) {
        let (empty_set, empty_resolves) = (BTreeSet::new(), BTreeMap::new());
        self.views_with_options(target, internal, written, persistent, force_clear, &empty_set, &empty_resolves, None)
    }

    #[allow(clippy::too_many_arguments)]
    pub fn views_with_options<'a>(
        &self, target: &Target<'_>, internal: impl Fn(TableId, bool) -> Option<(&'a TextureView, TextureDecl)>,
        written: &mut BTreeSet<TableId>, persistent: &BTreeSet<TableId>, force_clear: &BTreeSet<TableId>,
        discard: &BTreeSet<TableId>, resolves: &BTreeMap<TableId, TextureView>, stencil_ops: Option<Operations<u32>>,
    ) -> (Vec<Color>, Option<Depth>) {
        let mut clear = |id: TableId, color: Option<[f64; 4]>, fallback: [f64; 4]| {
            if !written.insert(id) { return None; }
            if persistent.contains(&id) { force_clear.contains(&id).then(|| color.unwrap_or(fallback)) } else { color }
        };
        let depth_clear = match target.caps.depth_convention {
            DepthConvention::StandardZeroToOne => 1.0,
            DepthConvention::ReverseOneToZero => 0.0,
        };
        let colors = self.colors.iter().map(|t| {
            let (view, op, is_internal) = match internal(t.table, true) {
                Some((v, d)) => (v, clear(t.table, d.clear, [0.0; 4]), true),
                None => (target.color, None, false),
            };
            let resolve_target = (self.samples > 1).then(|| resolves.get(&t.table).cloned()).flatten();
            Color {
                view: view.clone(),
                resolve_target,
                ops: ops_with_store(op.map(|[r, g, b, a]| wgpu::Color { r, g, b, a }), is_internal && discard.contains(&t.table)),
            }
        }).collect();
        let depth = self.depth.as_ref().map(|t| {
            let (view, op, is_internal) = match internal(t.table, t.write) {
                Some((v, d)) => (v, t.write.then(|| clear(t.table, d.clear, [depth_clear, 0.0, 0.0, 0.0])).flatten(), true),
                None => (target.depth.expect("validated host depth"), None, false),
            };
            Depth {
                view: view.clone(),
                ops: t.write.then(|| ops_with_store(op.map(|c| c[0] as f32), is_internal && discard.contains(&t.table))),
                stencil_ops: view.texture().format().has_stencil_aspect().then_some(stencil_ops).flatten(),
            }
        });
        (colors, depth)
    }
}

fn ops_with_store<T>(clear: Option<T>, discard: bool) -> Operations<T> {
    Operations { load: clear.map_or(LoadOp::Load, LoadOp::Clear), store: if discard { StoreOp::Discard } else { StoreOp::Store } }
}
