use crate::{Result, RunnerError};
use loft_ir::*;
use std::collections::BTreeSet;
use wgpu::{CompareFunction, LoadOp, Operations, RenderBundleDepthStencil, StoreOp, TextureFormat, TextureView};

pub struct Color { pub view: TextureView, pub ops: Operations<wgpu::Color> }
pub struct Depth { pub view: TextureView, pub ops: Option<Operations<f32>> }
pub struct Target<'a> { pub color: &'a TextureView, pub depth: Option<&'a TextureView>, pub caps: HostCaps }

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Canvas { pub colors: Vec<TextureFormat>, depth: Option<TextureFormat>, pub samples: u32, comparison: CompareFunction, depth_write: bool }

impl Canvas {
    pub fn depth_state(&self) -> Option<wgpu::DepthStencilState> {
        self.depth.map(|format| wgpu::DepthStencilState {
            format, depth_write_enabled: Some(self.depth_write), depth_compare: Some(self.comparison), stencil: Default::default(), bias: Default::default(),
        })
    }
    pub fn depth_layout(&self) -> Option<RenderBundleDepthStencil> {
        self.depth.map(|format| RenderBundleDepthStencil { format, depth_read_only: !self.depth_write, stencil_read_only: true })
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
        let (depth, comparison) = if let Some(d) = &self.depth {
            let (view, cmp) = match internal(d.table) {
                Some((v, _)) => (v, CompareFunction::Less),
                None => (target.depth.ok_or(RunnerError::AbiMismatch)?, comparison(target.caps.depth_convention)),
            };
            (Some(check(view, true)?), cmp)
        } else { (None, comparison(target.caps.depth_convention)) };
        if uses_host_color && self.samples != target.caps.msaa_samples { return Err(RunnerError::AbiMismatch); }
        Ok(Canvas { colors, depth, samples, comparison, depth_write: self.depth.as_ref().is_some_and(|t| t.write) })
    }

    pub fn views<'a>(&self, target: &Target<'_>, internal: impl Fn(TableId) -> Option<(&'a TextureView, TextureDecl)>, written: &mut BTreeSet<TableId>) -> (Vec<Color>, Option<Depth>) {
        let empty = BTreeSet::new();
        self.views_with_persistence(target, |id, _| internal(id), written, &empty, &empty)
    }

    pub fn views_with_persistence<'a>(
        &self, target: &Target<'_>, internal: impl Fn(TableId, bool) -> Option<(&'a TextureView, TextureDecl)>,
        written: &mut BTreeSet<TableId>, persistent: &BTreeSet<TableId>, force_clear: &BTreeSet<TableId>,
    ) -> (Vec<Color>, Option<Depth>) {
        let mut clear = |id: TableId, color: Option<[f64; 4]>, fallback: [f64; 4]| {
            if !written.insert(id) { return None; }
            if persistent.contains(&id) { force_clear.contains(&id).then(|| color.unwrap_or(fallback)) } else { color }
        };
        let colors = self.colors.iter().map(|t| {
            let (view, op) = match internal(t.table, true) {
                Some((v, d)) => (v, clear(t.table, d.clear, [0.0; 4])),
                None => (target.color, None),
            };
            Color { view: view.clone(), ops: stored(op.map(|[r, g, b, a]| wgpu::Color { r, g, b, a })) }
        }).collect();
        let depth = self.depth.as_ref().map(|t| {
            let (view, op) = match internal(t.table, t.write) {
                Some((v, d)) => (v, t.write.then(|| clear(t.table, d.clear, [1.0, 0.0, 0.0, 0.0])).flatten()),
                None => (target.depth.expect("validated host depth"), None),
            };
            Depth { view: view.clone(), ops: t.write.then(|| stored(op.map(|c| c[0] as f32))) }
        });
        (colors, depth)
    }
}

fn stored<T>(clear: Option<T>) -> Operations<T> { Operations { load: clear.map_or(LoadOp::Load, LoadOp::Clear), store: StoreOp::Store } }
