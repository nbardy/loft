use super::*;
use crate::execution::{
    Clock, DIRTY_FLAG_CAMERA, DIRTY_FLAG_CUT, DIRTY_FLAG_FIRST_FRAME, DIRTY_FLAG_VIEWPORT,
    Dimension, Execution, FIRST_FRAME, Image, ImageStorage, LoadReport, PassTrigger, VariantPolicy,
    CAM_FLAG_CUT, VIEWPORT_RESIZED,
};
use crate::interop::{TextureBinding, TextureContract, storage_access};
use loft_std::bundle::passes;
use std::collections::BTreeSet;
use wgpu::{StorageTextureAccess, TextureDimension, TextureFormat as F, TextureUsages as T};

pub(super) struct TriggerGroup {
    pub name: Option<String>,
    pub passes: Vec<PassId>,
    pub state: TriggerState,
    pub load_bake_eligible: bool,
}

pub(super) enum TriggerState {
    Load { done: bool },
    Dirty {
        params: Vec<usize>,
        tables: Vec<TableId>,
        flags: u8,
        last_params: Option<Vec<u32>>,
        last_table_epochs: Vec<u64>,
    },
    Every { period: u32, phase: u32 },
}

impl TriggerState {
    pub fn from_trigger(trigger: &PassTrigger) -> Self {
        match trigger {
            PassTrigger::Load => Self::Load { done: false },
            PassTrigger::Dirty { params, tables, flags } => Self::Dirty {
                params: params.clone(),
                tables: tables.clone(),
                flags: *flags,
                last_params: None,
                last_table_epochs: Vec::new(),
            },
            PassTrigger::Every { period, phase } => Self::Every { period: *period, phase: *phase },
        }
    }

    pub fn is_due(
        &self,
        params: &[f32],
        tables: &BTreeMap<TableId, Table>,
        frame_flags: u32,
        camera_dirty: bool,
        frame_idx: u64,
    ) -> bool {
        match self {
            Self::Load { done } => !*done,
            Self::Dirty { params: watch_p, tables: watch_t, flags, last_params, last_table_epochs } => {
                let Some(prev_p) = last_params.as_ref() else { return true; };
                if watch_p.iter().zip(prev_p).any(|(&w, &old)| params[w].to_bits() != old) {
                    return true;
                }
                if watch_t.iter().zip(last_table_epochs).any(|(id, &old)| tables[id].content_epoch != old) {
                    return true;
                }
                (*flags & DIRTY_FLAG_VIEWPORT != 0 && frame_flags & VIEWPORT_RESIZED != 0)
                    || (*flags & DIRTY_FLAG_CUT != 0 && frame_flags & CAM_FLAG_CUT != 0)
                    || (*flags & DIRTY_FLAG_FIRST_FRAME != 0 && frame_flags & FIRST_FRAME != 0)
                    || (*flags & DIRTY_FLAG_CAMERA != 0 && camera_dirty)
            }
            Self::Every { period, phase } => *period > 0 && (frame_idx % u64::from(*period)) == u64::from(*phase % *period),
        }
    }

    pub fn complete(&mut self, params: &[f32], tables: &BTreeMap<TableId, Table>) {
        match self {
            Self::Load { done } => *done = true,
            Self::Dirty { params: watch_p, tables: watch_t, last_params, last_table_epochs, .. } => {
                *last_params = Some(watch_p.iter().map(|&i| params[i].to_bits()).collect());
                *last_table_epochs = watch_t.iter().map(|id| tables[id].content_epoch).collect();
            }
            Self::Every { .. } => {}
        }
    }
}

impl Instance {
    pub(super) fn new(
        runner: &Runner,
        id: InstanceId,
        decl: &Bundle,
        target: Option<&attachments::Target<'_>>,
        mut modules: BTreeMap<ModuleId, naga::Module>,
        policy: VariantPolicy,
    ) -> Result<(Self, LoadReport)> {
        let (device, queue, adapter) = (&*runner.device, &*runner.queue, runner.adapter.as_ref());
        let mut exec = schedule::descriptor(decl)?;
        let mut decl = decl.clone();
        // Initializers allocate IDs from the ordinary tables. Keep the descriptor out of that space
        // and pass the decoded execution to both allocation and linking.
        decl.tables.retain(|t| t.id != execution::DESCRIPTOR);

        let gpu_features = schedule::device_gpu_features(device);
        let limits = device.limits();
        let (selected_variants, inactive_passes) = schedule::resolve_and_prune(
            &mut decl,
            &mut exec,
            gpu_features,
            &limits,
            policy,
            &mut modules,
        )?;

        let mut viewport = target.map_or([0, 0], |t| [t.color.texture().width(), t.color.texture().height()]);
        if viewport[0] > 0 && viewport[1] > 0 && !exec.view_targets.is_empty() {
            for vt in &exec.view_targets {
                if let Some(tex) = decl.resources.textures.iter_mut().find(|t| t.table == vt.table) {
                    let [tw, th] = vt.scaled_extent(viewport[0], viewport[1]);
                    tex.extent = [tw, th, 1];
                }
            }
        } else if !exec.view_targets.is_empty() {
            for vt in &exec.view_targets {
                if let Some(tex) = decl.resources.textures.iter().find(|t| t.table == vt.table)
                    && tex.extent[0] > 0 && tex.extent[1] > 0
                {
                    let inv = if vt.scale.is_finite() && vt.scale > 0.0 { 1.0 / vt.scale } else { 1.0 };
                    viewport = [
                        ((tex.extent[0] as f32 * inv).round() as u32).max(1),
                        ((tex.extent[1] as f32 * inv).round() as u32).max(1),
                    ];
                    break;
                }
            }
        }

        let mut tables = storage::allocations_with_execution(&decl, &limits, &exec)?.into_iter().map(|(t, active, alloc)| {
            let resource = storage::create(device, queue, t, alloc, interop::buffer_usage(&decl, t.id),
                decl.resources.comparison_samplers.contains(&t.id))?;
            Ok((t.id, Table { decl: t.clone(), resource, active, epoch: 0, content_epoch: 0, parity: 0 }))
        }).collect::<Result<BTreeMap<_, _>>>()?;
        let checkpoints = if let Some(s) = &decl.state {
            let table = tables.get(&s.table).ok_or(RunnerError::UnknownResource)?;
            let size = table.bytes()?.size();
            (0..s.checkpoint_slots).map(|_| storage::allocate(device, size, wgpu::BufferUsages::COPY_SRC | wgpu::BufferUsages::COPY_DST)).collect()
        } else {
            Vec::new()
        };
        let initializers = Initializers::prepare(&exec, &mut decl, &mut tables, device, adapter)?;
        let compute = encode::ComputeCache::prepare(
            device, &decl, &exec, adapter, runner.pipeline_cache.as_ref(),
            target.map(|target| (target, &tables)), runner.pipeline_clock, modules, &inactive_passes,
        )?;
        initializers.check_params(compute.params.bytes().len() / 4, &tables)?;

        let mut active_features = GpuFeatures::empty();
        for v in &selected_variants { active_features |= v.required_features; }
        for c in &exec.module_caps { active_features |= c.required_features; }
        let nondet_passes: Vec<_> = exec.determinism.iter().copied().filter(|d| !d.det).collect();
        let all_deterministic = nondet_passes.is_empty() && !active_features.requires_nondet();
        let report = LoadReport {
            instance: id,
            policy,
            selected_variants,
            active_features,
            all_deterministic,
            nondet_passes,
        };
        let inst = Self {
            tables,
            decl,
            execution: exec,
            compute,
            initializers,
            checkpoints,
            resource_epoch: 0,
            viewport,
            pending_flags: FIRST_FRAME,
            frame_idx: 0,
            last_camera_bytes: None,
            load_report: report.clone(),
            inactive_passes,
            uploads: wgpu::util::StagingBelt::new(device.clone(), 4096),
            history: Default::default(),
            outbox: None,
            pick_source: None,
        };
        Ok((inst, report))
    }
}

#[derive(Default)]
pub(super) struct Initializers {
    pub triggers: Vec<TriggerGroup>,
    pub pass_trigger: BTreeMap<PassId, usize>,
    pub images: BTreeMap<String, TableId>,
    pub dimensions: BTreeMap<TableId, mips::Dimension>,
    pub packed: BTreeMap<PassId, mips::Packed>,
}

impl Initializers {
    pub fn prepare(
        exec: &Execution, decl: &mut Bundle, tables: &mut BTreeMap<TableId, Table>,
        device: &wgpu::Device, adapter: Option<&wgpu::Adapter>,
    ) -> Result<Self> {
        let mut seen = BTreeSet::new();
        let mut out = Self::default();
        for init in &exec.initializers {
            if init.passes.is_empty() || init.passes.iter().any(|id| !seen.insert(*id)
                || !decl.passes.iter().any(|p| p.id == *id
                    && matches!(p.run, PassRun::Compute { .. } | PassRun::GenerateMips { .. }))) {
                return Err(RunnerError::AbiMismatch);
            }
            let trigger = PassTrigger::from(&init.clock);
            if let Some(image) = &init.image {
                let table = tables.get_mut(&image.table).ok_or(RunnerError::UnknownResource)?;
                if !matches!(table.resource, Resource::Texture(TextureBinding::Vacant))
                    || out.images.insert(init.name.clone(), image.table).is_some() {
                    return Err(RunnerError::AbiMismatch);
                }
                let mut desc = image_desc(image, &device.limits())?;
                let has_mips = passes(&decl.passes).any(|p| init.passes.contains(&p.id)
                    && matches!(p.run, PassRun::GenerateMips { texture } if texture == image.table));
                if has_mips != (image.levels > 1) { return Err(RunnerError::AbiMismatch); }
                let id = init.passes[0];
                let pass = decl.passes.iter_mut().find(|p| p.id == id).ok_or(RunnerError::AbiMismatch)?;
                let (module, slot, name, actual, workgroup) = bake_shader(&decl.modules, pass, image.table)?;
                if matches!(image.format, ImageStorage::LegacyReflect) { desc.format = actual; }
                if desc.format != actual { return Err(RunnerError::AbiMismatch); }
                let dim = match image.dimension {
                    Dimension::Plane => mips::Dimension::D2, Dimension::Volume => mips::Dimension::D3, Dimension::Cube => mips::Dimension::Cube,
                };
                out.dimensions.insert(image.table, dim);
                let packed = storage_access(device.features(), adapter, desc.format, StorageTextureAccess::WriteOnly).is_err();
                desc.label = Some(&init.name);
                if packed { desc.usage = T::TEXTURE_BINDING | T::COPY_DST | T::COPY_SRC; }
                let contract = TextureContract::from(&desc);
                let tex = Arc::new(device.create_texture(&desc));
                let group = dim.group(device.limits().max_compute_workgroup_size_z, device.limits().max_compute_invocations_per_workgroup);
                let split_cube = dim == mips::Dimension::Cube && workgroup == [8, 8, 6] && group != workgroup;
                if packed || split_cube {
                    let mut source = std::str::from_utf8(&decl.modules[module].bytes).map_err(|_| RunnerError::AbiMismatch)?.to_owned();
                    if split_cube {
                        source = source.replace("@workgroup_size(8, 8, 6)", &format!("@workgroup_size(8, 8, {})", group[2]));
                        let PassRun::Compute { dispatch: DispatchExtent::Fixed(size), .. } = &mut pass.run else {
                            return Err(RunnerError::AbiMismatch);
                        };
                        size[2] = image.extent[2].div_ceil(group[2]);
                    }
                    if packed {
                        let pack = mips::Packed::new(device, &tex, dim, 0)?;
                        let packed_slot = next_slot(pass, 2)?;
                        // The fallback keeps the original coordinates and dispatch. Only the terminal store changes.
                        source = pack.shader(&source, &name, 2, packed_slot)?;
                        let pack_table = TableId(tables.keys().map(|id| id.0).max().unwrap_or(0).checked_add(1).ok_or(RunnerError::Capacity)?);
                        let binding = PassBinding { group: 2, slot: packed_slot, resource: pack_table, access: BindAccess::ReadWriteStorage };
                        pass.bindings[slot] = binding;
                        let decl_table = TableDecl { id: pack_table, stride_bytes: 4,
                            capacity: (pack.buffer.size() / 4).try_into().map_err(|_| RunnerError::Capacity)?,
                            initial: Box::new([]), format: ElemFormat::U32, lifetime: TableLifetime::Transient };
                        tables.insert(pack_table, Table { decl: decl_table.clone(), resource: Resource::Buffer(Some(Arc::clone(&pack.buffer))), active: 0, epoch: 0, content_epoch: 0, parity: 0 });
                        decl.tables.push(decl_table);
                        out.packed.insert(id, pack);
                    }
                    let mut blob = decl.modules[module].clone();
                    blob.id = ModuleId(decl.modules.iter().map(|m| m.id.0).max().unwrap_or(0).checked_add(1).ok_or(RunnerError::Capacity)?);
                    blob.bytes = source.into_bytes().into_boxed_slice();
                    blob.hash = *blake3::hash(&blob.bytes).as_bytes();
                    let PassRun::Compute { module, .. } = &mut pass.run else { return Err(RunnerError::AbiMismatch); };
                    *module = blob.id;
                    decl.modules.push(blob);
                }
                tables.get_mut(&image.table).expect("validated image table").resource =
                    Resource::Texture(TextureBinding::Bound(contract, tex));
            }
            let idx = out.triggers.len();
            for &pid in &init.passes { out.pass_trigger.insert(pid, idx); }
            out.triggers.push(TriggerGroup {
                name: Some(init.name.clone()),
                passes: init.passes.clone(),
                state: TriggerState::from_trigger(&trigger),
                load_bake_eligible: matches!(init.clock, Clock::Load),
            });
        }
        let all_pass_ids: BTreeSet<PassId> = passes(&decl.passes).map(|p| p.id).collect();
        for spec in &exec.triggers {
            if spec.passes.is_empty() || spec.passes.iter().any(|id| !all_pass_ids.contains(id)) {
                return Err(RunnerError::AbiMismatch);
            }
            if matches!(spec.trigger, PassTrigger::Every { period: 0, .. }) {
                return Err(RunnerError::AbiMismatch);
            }
            let fresh: Vec<PassId> = spec.passes.iter().copied().filter(|id| !seen.contains(id)).collect();
            if fresh.is_empty() { continue; }
            for &id in &fresh { seen.insert(id); }
            let idx = out.triggers.len();
            for &id in &fresh { out.pass_trigger.insert(id, idx); }
            out.triggers.push(TriggerGroup {
                name: None,
                passes: fresh,
                state: TriggerState::from_trigger(&spec.trigger),
                load_bake_eligible: false,
            });
        }
        Ok(out)
    }

    pub fn check_params(&self, words: usize, tables: &BTreeMap<TableId, Table>) -> Result<()> {
        for group in &self.triggers {
            if let TriggerState::Dirty { params, tables: watch_t, .. } = &group.state {
                if params.iter().any(|&w| w >= words) || watch_t.iter().any(|id| !tables.contains_key(id)) {
                    return Err(RunnerError::AbiMismatch);
                }
            }
        }
        Ok(())
    }
}

fn next_slot(pass: &PassDecl, group: u8) -> Result<u32> {
    pass.bindings.iter().filter(|b| b.group == group).map(|b| b.slot).max()
        .map_or(Ok(0), |slot| slot.checked_add(1).ok_or(RunnerError::Capacity))
}

fn bake_shader(modules: &[ModuleBlob], pass: &PassDecl, table: TableId) -> Result<(usize, usize, String, F, [u32; 3])> {
    let PassRun::Compute { module, entry, .. } = &pass.run else { return Err(RunnerError::AbiMismatch); };
    let index = modules.iter().position(|m| m.id == *module).ok_or(RunnerError::UnknownResource)?;
    if modules[index].target == ShaderTarget::NagaIr {
        return Err(RunnerError::Unsupported("image initializer requires WGSL"));
    }
    let (slot, binding) = pass.bindings.iter().enumerate().find(|(_, b)| b.resource == table && b.access == BindAccess::StorageTex)
        .ok_or(RunnerError::AbiMismatch)?;
    let source = std::str::from_utf8(&modules[index].bytes).map_err(|_| RunnerError::AbiMismatch)?;
    let ir = naga::front::wgsl::parse_str(source).map_err(|e| RunnerError::InvalidShader(e.to_string()))?;
    let workgroup = ir.entry_points.iter().find(|ep| ep.name == *entry && ep.stage == naga::ShaderStage::Compute)
        .ok_or(RunnerError::AbiMismatch)?.workgroup_size;
    let address = Some(naga::ResourceBinding { group: u32::from(binding.group), binding: binding.slot });
    let (variable, format) = ir.global_variables.iter().find_map(|(_, var)| {
        let naga::TypeInner::Image { class: naga::ImageClass::Storage { format, access }, .. } = ir.types[var.ty].inner
            else { return None; };
        (var.binding == address && access == naga::StorageAccess::STORE).then_some((var, format))
    }).ok_or(RunnerError::AbiMismatch)?;
    use naga::StorageFormat as S;
    if !matches!(format, S::R8Unorm | S::R16Float | S::R32Float | S::Rgba8Unorm | S::Rgba16Float) {
        return Err(RunnerError::Unsupported("bake storage format"));
    }
    let name = variable.name.clone().ok_or(RunnerError::AbiMismatch)?;
    Ok((index, slot, name, wgpu_naga_bridge::map_storage_format_from_naga(format), workgroup))
}

fn image_desc<'a>(image: &Image, limits: &wgpu::Limits) -> Result<wgpu::TextureDescriptor<'a>> {
    let [width, height, depth_or_array_layers] = image.extent;
    let (dimension, limit, layers_ok, max_side) = match image.dimension {
        Dimension::Plane => (TextureDimension::D2, limits.max_texture_dimension_2d, depth_or_array_layers == 1, width.max(height)),
        Dimension::Volume => (TextureDimension::D3, limits.max_texture_dimension_3d, true, width.max(height).max(depth_or_array_layers)),
        Dimension::Cube => (TextureDimension::D2, limits.max_texture_dimension_2d,
            depth_or_array_layers == 6 && limits.max_texture_array_layers >= 6 && width == height, width),
    };
    if image.extent.contains(&0) || max_side > limit || !layers_ok
        || image.levels == 0 || image.levels > u32::BITS - max_side.leading_zeros() {
        return Err(RunnerError::Capacity);
    }
    Ok(wgpu::TextureDescriptor {
        label: None, size: wgpu::Extent3d { width, height, depth_or_array_layers },
        mip_level_count: image.levels, sample_count: 1, dimension,
        format: match image.format {
            ImageStorage::LegacyReflect | ImageStorage::R8Unorm => F::R8Unorm,
            ImageStorage::R16Float => F::R16Float, ImageStorage::R32Float => F::R32Float,
            ImageStorage::Rgba8Unorm => F::Rgba8Unorm, ImageStorage::Rgba16Float => F::Rgba16Float,
        },
        usage: T::STORAGE_BINDING | T::TEXTURE_BINDING | T::COPY_SRC, view_formats: &[],
    })
}
