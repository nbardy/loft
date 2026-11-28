//! Cached raster pipelines and indirect draw bundles for the host's attachments.
use super::*;
use encode::Group;
use crate::{attachments::{Canvas, Target}, command::RasterRecipe, schedule::Raster};
use wgpu::*;

pub(super) struct Render {
    pub spec: Raster,
    pub shaders: Vec<ShaderModule>,
    pub layout: PipelineLayout,
    pub additive: bool,
    pub cached: Option<(Canvas, Vec<RenderPipeline>, u64, command::Raster)>,
}

impl Render {
    #[allow(clippy::too_many_arguments)]
    pub fn prepare(&mut self, device: &Device, target: &Target<'_>, fixed: &BindGroup,
                   groups: &[Group], tables: &BTreeMap<TableId, Table>, epoch: u64, pool: &[(RasterRecipe, RenderPipeline)]) -> super::Result<()> {
        let canvas = self.spec.targets.canvas(target, |id| tables.get(&id)?.attachment())?;
        if self.cached.as_ref().is_some_and(|(old, _, cached, _)| {
            let stamp = |id| tables[&id].epoch;
            *old == canvas
                && groups.iter().flat_map(|g| &g.slots).all(|(_, id)| stamp(*id) <= *cached)
                // Draw buffers are captured independently of shader bind groups.
                && self.spec.draws.iter().all(|draw| {
                    stamp(draw.decl.args) <= *cached
                        && !render_bundle_stale(std::slice::from_ref(&draw.decl), *cached, stamp)
                })
        }) { return Ok(()); }
        let sources = self.spec.draws.iter().map(|draw| {
            use command::DrawSource;
            let table = &tables[&draw.decl.args];
            let args = table.bytes()?;
            let offset = u64::from(draw.decl.offset_bytes);
            let (source, size, index_size) = if let Some((id, format)) = draw.index {
                let table = &tables[&id];
                let indices = table.bytes()?;
                let index_size = interop::logical_size(&table.decl);
                interop::check_buffer(indices.size(), indices.usage(), index_size, BufferUsages::INDEX)?;
                // Bind only the table's packed index words, even if an external buffer has padding.
                (DrawSource::Indexed { args, offset, indices, format }, size_of::<util::DrawIndexedIndirectArgs>(), Some(index_size))
            } else {
                (DrawSource::Indirect { args, offset }, size_of::<util::DrawIndirectArgs>(), None)
            };
            if !args.usage().contains(BufferUsages::INDIRECT) { return Err(RunnerError::AbiMismatch); }
            if offset + size as u64 > interop::logical_size(&table.decl).min(args.size()) { return Err(RunnerError::Capacity); }
            Ok((source, vertex_buffer(draw, tables)?, index_size))
        }).collect::<super::Result<Vec<_>>>()?;
        let pipelines = match self.cached.take() {
            Some((old, pipelines, _, _)) if old == canvas => pipelines,
            Some(_) | None => self.spec.draws.iter().map(|draw| {
                let recipe = self.draw_recipe(&canvas, draw);
                pool.iter().find(|(r, _)| r == &recipe).expect("prepared raster recipe").1.clone()
            }).collect(),
        };
        let formats: Vec<_> = canvas.colors.iter().copied().map(Some).collect();
        let fixed = encode::bound_groups(fixed, groups).collect::<Vec<_>>();
        let draws = sources.into_iter().zip(&pipelines).map(|((source, vertex, size), pipeline)| {
            (command::Draw { pipeline, groups: Vec::new(), source, vertex }, size)
        });
        let raster = command::Raster::prepare_sized(device, &RenderBundleEncoderDescriptor {
            color_formats: &formats, depth_stencil: canvas.depth_layout(), sample_count: canvas.samples, ..Default::default()
        }, &fixed, draws);
        self.cached = Some((canvas, pipelines, epoch, raster));
        Ok(())
    }

    pub fn pass(&self, target: &Target<'_>, tables: &BTreeMap<TableId, Table>, written: &mut std::collections::BTreeSet<TableId>,
                fixed: &BindGroup, groups: &[Group], scissors: impl FnOnce(ModuleId) -> Option<([u32; 2], u32)>) -> super::Result<command::Pass> {
        let (colors, depth) = self.spec.targets.views(target, |id| tables.get(&id)?.attachment(), written);
        let (_, pipelines, _, bundle) = self.cached.as_ref().expect("prepared raster pass");
        // `scissors` answering Some marks this module's draw as a tile draw: its bundle holds only tile 0's row list,
        // so no ordinary draw can stand in for it. A tile draw that cannot be scissored is an error, never a picture
        // that silently shows one tile's rows across the screen. A host that sets `Options::segment_tiles` must pass
        // `FrameOptions::scissors`; the bundle carries no tile mark the runner could check without it.
        if let Some((size, side)) = self.spec.draws.first().and_then(|draw| scissors(draw.decl.module)) {
            let [draw] = self.spec.draws.as_slice() else {
                return Err(RunnerError::Unsupported("a tile draw must be the only draw of its pass"));
            };
            if draw.index.is_some() { return Err(RunnerError::Unsupported("a tile draw cannot be indexed")); }
            if side == 0 || size.contains(&0) { return Err(RunnerError::Capacity); }
            let args = &tables[&draw.decl.args];
            let count = u64::from(size[0].div_ceil(side)) * u64::from(size[1].div_ceil(side));
            if draw.decl.offset_bytes != 0 || count > interop::logical_size(&args.decl).min(args.bytes()?.size()) / size_of::<util::DrawIndirectArgs>() as u64 {
                return Err(RunnerError::Capacity);
            }
            let raster = command::Raster::Scissored {
                pipeline: pipelines[0].clone(),
                groups: encode::bound_groups(fixed, groups).cloned().collect(),
                vertex: vertex_buffer(draw, tables)?.cloned(),
                args: args.bytes()?.clone(), size, side,
            };
            return Ok(command::Pass::Render { colors, depth, rasters: vec![raster] });
        }
        Ok(bundle.attach(colors, depth))
    }
}

fn vertex_buffer<'a>(draw: &schedule::Draw, tables: &'a BTreeMap<TableId, Table>) -> super::Result<Option<&'a Buffer>> {
    if draw.vertex_layout.is_none() { return Ok(None); }
    let id = draw.decl.vertex.ok_or(RunnerError::AbiMismatch)?;
    let buffer = tables[&id].bytes()?;
    interop::check_buffer(buffer.size(), buffer.usage(), interop::logical_size(&tables[&id].decl), BufferUsages::VERTEX)?;
    Ok(Some(buffer))
}

impl Render {
    fn draw_recipe(&self, canvas: &Canvas, draw: &schedule::Draw) -> RasterRecipe {
        RasterRecipe::new(canvas, &self.layout, draw, self.spec.cull_front, self.additive)
    }

    pub fn misses<'a>(&self, target: &Target<'_>, attachment: impl Fn(TableId) -> Option<(&'a TextureView, TextureDecl)>,
        recipes: &mut Vec<(RasterRecipe, ShaderModule)>) -> super::Result<()> {
        let canvas = self.spec.targets.canvas(target, attachment)?;
        if self.cached.as_ref().is_some_and(|(old, _, _, _)| *old == canvas) { return Ok(()); }
        for (draw, shader) in self.spec.draws.iter().zip(&self.shaders) {
            let recipe = self.draw_recipe(&canvas, draw);
            if !recipes.iter().any(|(old, _)| *old == recipe) { recipes.push((recipe, shader.clone())); }
        }
        Ok(())
    }
}
