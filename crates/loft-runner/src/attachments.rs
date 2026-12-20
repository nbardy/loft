use crate::{Result, RunnerError};
use loft_ir::*;
use std::collections::BTreeSet;
use wgpu::{CompareFunction, LoadOp, Operations, RenderBundleDepthStencil, StoreOp, TextureFormat, TextureView};

pub struct Color { pub view: TextureView, pub ops: Operations<wgpu::Color> }
pub struct Depth { pub view: TextureView, pub ops: Option<Operations<f32>> }
pub struct Target<'a> { pub color: &'a TextureView, pub depth: Option<&'a TextureView>, pub caps: HostCaps }

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Canvas {
    pub colors: Vec<TextureFormat>,
    depth: Option<TextureFormat>,
    pub samples: u32,
    comparison: CompareFunction,
    depth_write: bool,
}

impl Canvas {
    pub fn depth_state(&self) -> Option<wgpu::DepthStencilState> {
        self.depth.map(|format| wgpu::DepthStencilState {
            format, depth_write_enabled: Some(self.depth_write), depth_compare: Some(self.comparison),
            stencil: Default::default(), bias: Default::default(),
        })
    }

    pub fn depth_layout(&self) -> Option<RenderBundleDepthStencil> {
        self.depth.map(|format| RenderBundleDepthStencil { format, depth_read_only: !self.depth_write, stencil_read_only: true })
    }
}

fn comparison(convention: DepthConvention) -> CompareFunction {
    match convention {
        DepthConvention::StandardZeroToOne => CompareFunction::Less,
        DepthConvention::ReverseOneToZero => CompareFunction::Greater,
    }
}

pub struct Attachments { pub colors: Box<[TargetDesc]>, pub depth: Option<DepthDesc>, pub samples: u8 }

impl Attachments {
    pub fn canvas<'a>(
        &self, target: &Target<'_>, internal: impl Fn(TableId) -> Option<(&'a TextureView, TextureDecl)>,
    ) -> Result<Canvas> {
        let samples = u32::from(self.samples);
        let attachment = |view: &TextureView, depth: bool| {
            let texture = view.texture();
            let format = texture.format();
            if texture.sample_count() != samples || texture.dimension() != wgpu::TextureDimension::D2
                || !texture.usage().contains(wgpu::TextureUsages::RENDER_ATTACHMENT)
                || if depth { !format.has_depth_aspect() } else { format.is_depth_stencil_format() }
            {
                return Err(RunnerError::AbiMismatch);
            }
            Ok(format)
        };
        let mut uses_host_color = false;
        let colors = self.colors.iter().map(|t| {
            let view = internal(t.table).map(|(view, _)| view).unwrap_or_else(|| { uses_host_color = true; target.color });
            attachment(view, false)
        }).collect::<Result<Vec<_>>>()?;
        let (depth, comparison) = if let Some(depth) = &self.depth {
            let (view, compare) = match internal(depth.table) {
                Some((view, _)) => (view, CompareFunction::Less),
                None => (target.depth.ok_or(RunnerError::AbiMismatch)?, comparison(target.caps.depth_convention)),
            };
            (Some(attachment(view, true)?), compare)
        } else {
            (None, comparison(target.caps.depth_convention))
        };
        if uses_host_color && self.samples != target.caps.msaa_samples { return Err(RunnerError::AbiMismatch); }
        Ok(Canvas { colors, depth, samples, comparison, depth_write: self.depth.as_ref().is_some_and(|t| t.write) })
    }

    pub fn views<'a>(
        &self, target: &Target<'_>, internal: impl Fn(TableId) -> Option<(&'a TextureView, TextureDecl)>,
        written: &mut BTreeSet<TableId>,
    ) -> (Vec<Color>, Option<Depth>) {
        let empty = BTreeSet::new();
        self.views_with_persistence(target, internal, written, &empty, &empty)
    }

    pub fn views_with_persistence<'a>(
        &self,
        target: &Target<'_>,
        internal: impl Fn(TableId) -> Option<(&'a TextureView, TextureDecl)>,
        written: &mut BTreeSet<TableId>,
        persistent: &BTreeSet<TableId>,
        force_clear: &BTreeSet<TableId>,
    ) -> (Vec<Color>, Option<Depth>) {
        // Internal non-persistent targets clear on their first writer each frame.
        // Persistent targets use LoadOp::Load unless in `force_clear` (first frame / resize / reset_on_cut).
        // Caller targets always load.
        let mut clear = |id: TableId, color: Option<[f64; 4]>, default_clear: [f64; 4]| {
            if !written.insert(id) {
                return None;
            }
            if persistent.contains(&id) {
                if force_clear.contains(&id) {
                    Some(color.unwrap_or(default_clear))
                } else {
                    None
                }
            } else {
                color
            }
        };
        let colors = self.colors.iter().map(|t| {
            let (view, color) = internal(t.table).map_or((target.color, None), |(view, decl)| (view, decl.clear));
            let op_clear = if internal(t.table).is_some() {
                clear(t.table, color, [0.0, 0.0, 0.0, 0.0])
            } else {
                None
            };
            Color { view: view.clone(), ops: stored(op_clear.map(|[r, g, b, a]| wgpu::Color { r, g, b, a })) }
        }).collect();
        let depth = self.depth.as_ref().map(|t| {
            let (view, value, is_internal) = match internal(t.table) {
                Some((view, decl)) => (view, decl.clear, true),
                None => (target.depth.expect("validated host depth"), None, false),
            };
            let op_clear = if is_internal {
                clear(t.table, value, [1.0, 0.0, 0.0, 0.0])
            } else {
                None
            };
            Depth { view: view.clone(), ops: t.write.then(|| stored(op_clear.map(|c| c[0] as f32))) }
        });
        (colors, depth)
    }
}

fn stored<T>(clear: Option<T>) -> Operations<T> {
    Operations { load: clear.map_or(LoadOp::Load, LoadOp::Clear), store: StoreOp::Store }
}
