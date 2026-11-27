use crate::{Result, RunnerError};
use loft_ir::*;
use wgpu::{CompareFunction, LoadOp, Operations, RenderBundleDepthStencil, StoreOp, TextureFormat, TextureView};

pub struct Color {
    pub view: TextureView,
    pub ops: Operations<wgpu::Color>,
}

pub struct Depth {
    pub view: TextureView,
    pub ops: Option<Operations<f32>>,
}

pub struct Target<'a> {
    pub color: &'a TextureView,
    pub depth: Option<&'a TextureView>,
    pub caps: HostCaps,
}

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
            format,
            depth_write_enabled: Some(self.depth_write),
            depth_compare: Some(self.comparison),
            stencil: Default::default(),
            bias: Default::default(),
        })
    }

    pub fn depth_layout(&self) -> Option<RenderBundleDepthStencil> {
        self.depth.map(|format| RenderBundleDepthStencil {
            format,
            depth_read_only: !self.depth_write,
            stencil_read_only: true,
        })
    }
}

fn comparison(convention: DepthConvention) -> CompareFunction {
    match convention {
        DepthConvention::StandardZeroToOne => CompareFunction::Less,
        DepthConvention::ReverseOneToZero => CompareFunction::Greater,
    }
}

pub struct Attachments {
    pub colors: Box<[TargetDesc]>,
    pub depth: Option<DepthDesc>,
    pub samples: u8,
}

impl Attachments {
    pub fn canvas<'a>(
        &self,
        target: &Target<'_>,
        internal: impl Fn(TableId) -> Option<(&'a TextureView, TextureDecl)>,
    ) -> Result<Canvas> {
        let samples = u32::from(self.samples);
        let attachment = |view: &TextureView, depth: bool| {
            let texture = view.texture();
            let format = texture.format();
            if texture.sample_count() != samples
                || texture.dimension() != wgpu::TextureDimension::D2
                || !texture.usage().contains(wgpu::TextureUsages::RENDER_ATTACHMENT)
                || if depth {
                    !format.has_depth_aspect()
                } else {
                    format.is_depth_stencil_format()
                }
            {
                return Err(RunnerError::AbiMismatch);
            }
            Ok(format)
        };
        let colors = self
            .colors
            .iter()
            .map(|t| {
                let view = internal(t.table).map_or(target.color, |(view, _)| view);
                attachment(view, false)
            })
            .collect::<Result<Vec<_>>>()?;
        let depth_view = self
            .depth
            .as_ref()
            .map(|t| {
                internal(t.table)
                    .map(|(view, _)| view)
                    .or(target.depth)
                    .ok_or(RunnerError::AbiMismatch)
            })
            .transpose()?;
        let compare = if self.depth.as_ref().is_some_and(|t| internal(t.table).is_some()) {
            CompareFunction::Less
        } else {
            comparison(target.caps.depth_convention)
        };
        if self.colors.iter().any(|t| internal(t.table).is_none()) && self.samples != target.caps.msaa_samples {
            return Err(RunnerError::AbiMismatch);
        }
        Ok(Canvas {
            colors,
            depth: depth_view.map(|view| attachment(view, true)).transpose()?,
            samples,
            comparison: compare,
            depth_write: self.depth.as_ref().is_some_and(|t| t.write),
        })
    }

    pub fn views<'a>(
        &self,
        target: &Target<'_>,
        internal: impl Fn(TableId) -> Option<(&'a TextureView, TextureDecl)>,
        written: &mut std::collections::BTreeSet<TableId>,
    ) -> (Vec<Color>, Option<Depth>) {
        // Internal targets are cleared on their first writer each frame. Caller targets always load.
        let colors: Vec<_> = self
            .colors
            .iter()
            .map(|t| {
                let (view, clear) =
                    internal(t.table).map_or((target.color, None), |(view, decl)| (view, decl.clear));
                let load = match clear.filter(|_| written.insert(t.table)) {
                    Some([r, g, b, a]) => LoadOp::Clear(wgpu::Color { r, g, b, a }),
                    None => LoadOp::Load,
                };
                Color {
                    view: view.clone(),
                    ops: Operations {
                        load,
                        store: StoreOp::Store,
                    },
                }
            })
            .collect();
        let depth = self.depth.as_ref().map(|t| {
            let (view, clear) = match internal(t.table) {
                Some((view, decl)) => (view, decl.clear),
                None => (target.depth.expect("validated host depth"), None),
            };
            let depth_ops = t.write.then(|| Operations {
                load: clear
                    .filter(|_| written.insert(t.table))
                    .map_or(LoadOp::Load, |c| LoadOp::Clear(c[0] as f32)),
                store: StoreOp::Store,
            });
            Depth {
                view: view.clone(),
                ops: depth_ops,
            }
        });
        (colors, depth)
    }
}
