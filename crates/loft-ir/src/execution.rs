//! Extension declarations stored in the bundle's DATA section.
//! A reserved table with a byte stride is rejected by readers that do not know the extension.
use crate::{ElemFormat, GpuFeatures, InstanceId, ModuleId, PassId, TableDecl, TableId, TableLifetime};

pub const DESCRIPTOR: TableId = TableId(u32::MAX);
pub const VERSION: u32 = 4;

/// Dynamic uniform buffer stride for the static `StepUniform` ring (`@group(0) @binding(3)`).
pub const STEP_UNIFORM_STRIDE: u32 = 256;
/// Binding slot in `@group(0)` reserved for the dynamic-offset `StepUniform` ring.
pub const STEP_UNIFORM_BINDING: u32 = 3;

/// Frame flag bit: camera discontinuity / scene cut (resets `reset_on_cut` persistent targets).
pub const CAM_FLAG_CUT: u32 = 1 << 0;
/// Frame flag bit: viewport resized since the previous frame.
pub const VIEWPORT_RESIZED: u32 = 1 << 1;
/// Frame flag bit: one or more live parameters changed since the previous frame.
pub const PARAMS_DIRTY: u32 = 1 << 2;
/// Frame flag bit: first rendered frame after load or reset.
pub const FIRST_FRAME: u32 = 1 << 3;

/// Dirty trigger flag bit (`PassTrigger::Dirty::flags`): re-run on viewport resize.
pub const DIRTY_FLAG_VIEWPORT: u8 = 1 << 0;
/// Dirty trigger flag bit (`PassTrigger::Dirty::flags`): re-run on camera change.
pub const DIRTY_FLAG_CAMERA: u8 = 1 << 1;
/// Dirty trigger flag bit (`PassTrigger::Dirty::flags`): re-run on camera cut (`CAM_FLAG_CUT`).
pub const DIRTY_FLAG_CUT: u8 = 1 << 2;
/// Dirty trigger flag bit (`PassTrigger::Dirty::flags`): re-run on first frame (`FIRST_FRAME`).
pub const DIRTY_FLAG_FIRST_FRAME: u8 = 1 << 3;

/// Baseline WebGPU portable ceiling for `var<workgroup>` storage (`tier default` contract).
pub const PORTABLE_MAX_WORKGROUP_STORAGE: u32 = 16 * 1024;
/// Baseline WebGPU portable ceiling for a single storage buffer binding (`tier default` contract).
pub const PORTABLE_MAX_STORAGE_BINDING: u64 = 128 * 1024 * 1024;

/// Per-iteration uniform payload uploaded once at load into the `StepUniform` dynamic ring.
#[repr(C)]
#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct StepUniform {
    pub iter: u32,
    pub count: u32,
    pub parity: u32,
    pub t_norm: f32,
    pub inv_count: f32,
    pub _pad: [u32; 3],
}

impl StepUniform {
    pub const fn for_step(iter: u32, count: u32) -> Self {
        let inv_count = if count > 0 { 1.0 / (count as f32) } else { 0.0 };
        let t_norm = if count > 1 { (iter as f32) / ((count - 1) as f32) } else { 0.0 };
        Self { iter, count, parity: iter & 1, t_norm, inv_count, _pad: [0; 3] }
    }

    /// Serialize this entry into a `STEP_UNIFORM_STRIDE`-byte (256 B) aligned dynamic-offset slot.
    pub fn to_slot_bytes(self) -> [u8; STEP_UNIFORM_STRIDE as usize] {
        let mut out = [0u8; STEP_UNIFORM_STRIDE as usize];
        out[0..4].copy_from_slice(&self.iter.to_le_bytes());
        out[4..8].copy_from_slice(&self.count.to_le_bytes());
        out[8..12].copy_from_slice(&self.parity.to_le_bytes());
        out[12..16].copy_from_slice(&self.t_norm.to_le_bytes());
        out[16..20].copy_from_slice(&self.inv_count.to_le_bytes());
        out
    }

    /// Build the full static ring buffer bytes for `0..count` iterations (`count * 256` bytes).
    pub fn ring_bytes(count: u32) -> Vec<u8> {
        let mut out = Vec::with_capacity(count as usize * STEP_UNIFORM_STRIDE as usize);
        for iter in 0..count {
            out.extend_from_slice(&Self::for_step(iter, count).to_slot_bytes());
        }
        out
    }
}

#[derive(Clone, Debug, Default, PartialEq)]
pub struct Execution {
    pub initializers: Vec<Initializer>,
    pub additive: Vec<PassId>,
    pub ranges: Vec<BufferView>,
    pub raster: Vec<RasterState>,
    pub samplers: Vec<SamplerSpec>,
    /// Execution v4 (D1): general per-pass / per-loop triggers (`on load`, `on dirty`, `on every`).
    pub triggers: Vec<TriggerSpec>,
    /// Execution v4 (D1): viewport-scaled targets reallocated by `Runner::resize`.
    pub view_targets: Vec<ViewTarget>,
    /// Execution v4 (D1): viewport- or target-relative compute dispatch extents.
    pub dynamic_dispatches: Vec<DynamicDispatch>,
    /// Execution v4 (D2): per-module static hardware capability and limit requirements.
    pub module_caps: Vec<ModuleCaps>,
    /// Execution v4 (D2): pass-scoped ordered capability tiers ending in portable `tier default`.
    pub variant_groups: Vec<VariantGroup>,
    /// Execution v4 (D2): explicit determinism / bounded-tolerance contracts per pass.
    pub determinism: Vec<PassDeterminism>,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct RasterState {
    pub pass: PassId,
    pub cull: CullMode,
    pub blend: BlendMode,
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub enum CullMode {
    #[default]
    None,
    Front,
    Back,
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub enum BlendMode {
    #[default]
    Opaque,
    Additive,
    Alpha,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct SamplerSpec {
    pub table: TableId,
    pub nearest: bool,
    pub repeat: bool,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct BufferView {
    pub pass: PassId,
    pub group: u8,
    pub slot: u32,
    pub offset: u64,
    pub size: u64,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Initializer {
    pub name: String,
    pub passes: Vec<PassId>,
    pub clock: Clock,
    pub image: Option<Image>,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Clock {
    Load,
    Dirty(Vec<usize>),
}

/// Unified v4 pass trigger evaluated in-place during schedule traversal.
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum PassTrigger {
    /// Run once on load (and never again unless explicitly reset).
    Load,
    /// Re-run whenever any watched parameter word, table epoch, or `DIRTY_FLAG_*` bit changes.
    Dirty {
        params: Vec<usize>,
        tables: Vec<TableId>,
        flags: u8,
    },
    /// Run periodically when `frame_idx % period == phase` (`period >= 1`).
    Every {
        period: u32,
        phase: u32,
    },
}

impl From<Clock> for PassTrigger {
    fn from(clock: Clock) -> Self {
        match clock {
            Clock::Load => Self::Load,
            Clock::Dirty(params) => Self::Dirty { params, tables: Vec::new(), flags: 0 },
        }
    }
}

impl From<&Clock> for PassTrigger {
    fn from(clock: &Clock) -> Self {
        match clock {
            Clock::Load => Self::Load,
            Clock::Dirty(params) => Self::Dirty { params: params.clone(), tables: Vec::new(), flags: 0 },
        }
    }
}

impl PassTrigger {
    /// Lossless conversion back to legacy `Clock` when no tables, flags, or periodic cadence are used.
    pub fn as_legacy_clock(&self) -> Option<Clock> {
        match self {
            Self::Load => Some(Clock::Load),
            Self::Dirty { params, tables, flags } if tables.is_empty() && *flags == 0 => {
                Some(Clock::Dirty(params.clone()))
            }
            Self::Dirty { .. } | Self::Every { .. } => None,
        }
    }
}

/// Binds one `PassTrigger` to one or more scheduled passes (e.g. a pass, `repeat`, or schedule call).
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct TriggerSpec {
    pub passes: Vec<PassId>,
    pub trigger: PassTrigger,
}

/// Viewport-relative render/storage target resized by `Runner::resize`.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct ViewTarget {
    pub table: TableId,
    pub scale: f32,
    pub persistent: bool,
    pub reset_on_cut: bool,
}

impl ViewTarget {
    /// Compute scaled `[width, height]` in pixels (clamped to `>= 1`) for a host viewport.
    pub fn scaled_extent(self, width: u32, height: u32) -> [u32; 2] {
        let s = if self.scale.is_finite() && self.scale > 0.0 { self.scale } else { 1.0 };
        [
            ((width as f32 * s).round() as u32).max(1),
            ((height as f32 * s).round() as u32).max(1),
        ]
    }
}

/// Viewport- or target-relative compute dispatch sizing recomputed on resize.
#[derive(Clone, Copy, Debug, PartialEq)]
pub enum DynamicDispatch {
    /// Dispatch covering the viewport scaled by `scale`, divided by `workgroup` (`[wg_x, wg_y, wg_z]`).
    Pixels {
        pass: PassId,
        scale: f32,
        workgroup: [u32; 3],
    },
    /// Dispatch covering `table`'s current texture extent, divided by `workgroup` (`[wg_x, wg_y, wg_z]`).
    Target {
        pass: PassId,
        table: TableId,
        workgroup: [u32; 3],
    },
}

impl DynamicDispatch {
    pub const fn pass(self) -> PassId {
        match self {
            Self::Pixels { pass, .. } | Self::Target { pass, .. } => pass,
        }
    }

    /// Compute `[groups_x, groups_y, groups_z]` from a `[width, height, depth]` extent.
    pub fn groups_for_extent(self, extent: [u32; 3]) -> [u32; 3] {
        let (w, h, d, wg) = match self {
            Self::Pixels { scale, workgroup, .. } => {
                let s = if scale.is_finite() && scale > 0.0 { scale } else { 1.0 };
                (
                    ((extent[0] as f32 * s).round() as u32).max(1),
                    ((extent[1] as f32 * s).round() as u32).max(1),
                    extent[2].max(1),
                    workgroup,
                )
            }
            Self::Target { workgroup, .. } => {
                (extent[0].max(1), extent[1].max(1), extent[2].max(1), workgroup)
            }
        };
        [
            w.div_ceil(wg[0].max(1)),
            h.div_ceil(wg[1].max(1)),
            d.div_ceil(wg[2].max(1)),
        ]
    }
}

/// Static hardware capabilities and limits required by a shader module.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct ModuleCaps {
    pub module: ModuleId,
    pub required_features: GpuFeatures,
    pub min_workgroup_storage: u32,
    pub min_storage_binding: u64,
    /// `[min, max]` supported subgroup size (`[0, 0]` means unconstrained).
    pub subgroup_size_range: [u32; 2],
}

impl ModuleCaps {
    pub const fn portable(module: ModuleId) -> Self {
        Self {
            module,
            required_features: GpuFeatures::empty(),
            min_workgroup_storage: 0,
            min_storage_binding: 0,
            subgroup_size_range: [0, 0],
        }
    }

    pub const fn satisfied_by(
        self,
        features: GpuFeatures,
        max_workgroup_storage: u32,
        max_storage_binding: u64,
    ) -> bool {
        features.contains(self.required_features)
            && max_workgroup_storage >= self.min_workgroup_storage
            && max_storage_binding >= self.min_storage_binding
    }
}

/// One ordered capability tier inside a `VariantGroup`.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct VariantChoice {
    pub required_features: GpuFeatures,
    pub min_workgroup_storage: u32,
    pub min_storage_binding: u64,
    pub passes: Vec<PassId>,
}

impl VariantChoice {
    pub const fn is_portable(&self) -> bool {
        self.required_features.is_empty()
            && self.min_workgroup_storage <= PORTABLE_MAX_WORKGROUP_STORAGE
            && self.min_storage_binding <= PORTABLE_MAX_STORAGE_BINDING
    }

    pub const fn satisfied_by(
        &self,
        features: GpuFeatures,
        max_workgroup_storage: u32,
        max_storage_binding: u64,
    ) -> bool {
        features.contains(self.required_features)
            && max_workgroup_storage >= self.min_workgroup_storage
            && max_storage_binding >= self.min_storage_binding
    }
}

/// Pass-scoped ordered capability tier group. Exactly one choice is activated at load time.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct VariantGroup {
    pub group_id: u32,
    pub choices: Vec<VariantChoice>,
}

impl VariantGroup {
    /// Select the active choice in this group under `(features, limits, policy)`.
    pub fn select_choice(
        &self,
        features: GpuFeatures,
        max_workgroup_storage: u32,
        max_storage_binding: u64,
        policy: VariantPolicy,
        is_pass_det: impl Fn(PassId) -> bool,
    ) -> Option<(usize, &VariantChoice)> {
        match policy {
            VariantPolicy::Fastest => self.choices.iter().enumerate().find(|(_, c)| {
                c.satisfied_by(features, max_workgroup_storage, max_storage_binding)
            }),
            VariantPolicy::ForcePortable => self.choices.iter().enumerate().rev().find(|(_, c)| {
                c.is_portable() && c.satisfied_by(features, max_workgroup_storage, max_storage_binding)
            }),
            VariantPolicy::StrictDetOnly => self.choices.iter().enumerate().find(|(_, c)| {
                c.satisfied_by(features, max_workgroup_storage, max_storage_binding)
                    && !c.required_features.requires_nondet()
                    && c.passes.iter().all(|&p| is_pass_det(p))
            }),
        }
    }
}

/// Determinism contract for one pass (`det = true` for exact-hash `Det`, `det = false` for `NonDet`).
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct PassDeterminism {
    pub pass: PassId,
    pub det: bool,
    pub max_abs: f32,
    pub max_rel: f32,
    pub psnr_min: f32,
}

impl PassDeterminism {
    pub const fn exact(pass: PassId) -> Self {
        Self { pass, det: true, max_abs: 0.0, max_rel: 0.0, psnr_min: f32::INFINITY }
    }

    pub const fn nondet(pass: PassId, max_abs: f32, max_rel: f32, psnr_min: f32) -> Self {
        Self { pass, det: false, max_abs, max_rel, psnr_min }
    }
}

/// Runtime policy controlling how `VariantGroup` tiers are selected at bundle load time.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Hash, serde::Serialize)]
pub enum VariantPolicy {
    /// Select the first (highest-capability) tier supported by the host device.
    #[default]
    Fastest,
    /// Always select the mandatory portable fallback (`tier default`).
    ForcePortable,
    /// Reject any `NonDet` pass or tier; required by exact-hash gates and checkpoint rollback.
    StrictDetOnly,
}

/// Active tier selected for one `VariantGroup`, recorded in `LoadReport`.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct SelectedVariant {
    pub group_id: u32,
    pub choice_index: usize,
    pub required_features: GpuFeatures,
    pub min_workgroup_storage: u32,
    pub min_storage_binding: u64,
    pub active_passes: Vec<PassId>,
}

/// Summary returned when loading a bundle under a `VariantPolicy`.
#[derive(Clone, Debug, PartialEq)]
pub struct LoadReport {
    pub instance: InstanceId,
    pub policy: VariantPolicy,
    pub selected_variants: Vec<SelectedVariant>,
    pub active_features: GpuFeatures,
    pub all_deterministic: bool,
    pub nondet_passes: Vec<PassDeterminism>,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Image {
    pub table: TableId,
    pub dimension: Dimension,
    pub extent: [u32; 3],
    pub levels: u32,
    pub format: ImageStorage,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Dimension {
    Plane,
    Volume,
    Cube,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum ImageStorage {
    LegacyReflect,
    R8Unorm,
    R16Float,
    R32Float,
    Rgba8Unorm,
    Rgba16Float,
}

impl ImageStorage {
    fn encode(self) -> u32 {
        match self {
            Self::LegacyReflect => 0, Self::R8Unorm => 1, Self::R16Float => 2,
            Self::R32Float => 3, Self::Rgba8Unorm => 4, Self::Rgba16Float => 5,
        }
    }

    fn decode(word: u32) -> Option<Self> {
        Some(match word {
            0 => Self::LegacyReflect, 1 => Self::R8Unorm, 2 => Self::R16Float,
            3 => Self::R32Float, 4 => Self::Rgba8Unorm, 5 => Self::Rgba16Float,
            _ => return None,
        })
    }
}

impl Execution {
    /// Decode the optional `DESCRIPTOR` table from a bundle's table list.
    /// Returns `Ok(Execution::default())` if no descriptor exists, or `Err(())` if malformed or duplicated.
    pub fn from_tables(tables: &[TableDecl]) -> Result<Self, ()> {
        let mut descriptors = tables.iter().filter(|t| t.id == DESCRIPTOR);
        let Some(table) = descriptors.next() else { return Ok(Self::default()); };
        if descriptors.next().is_some() { return Err(()); }
        Self::read(table).ok_or(())
    }

    pub fn module_caps(&self, module: ModuleId) -> Option<&ModuleCaps> {
        self.module_caps.iter().find(|c| c.module == module)
    }

    pub fn view_target(&self, table: TableId) -> Option<&ViewTarget> {
        self.view_targets.iter().find(|t| t.table == table)
    }

    pub fn dynamic_dispatch(&self, pass: PassId) -> Option<&DynamicDispatch> {
        self.dynamic_dispatches.iter().find(|d| d.pass() == pass)
    }

    pub fn pass_determinism(&self, pass: PassId) -> Option<&PassDeterminism> {
        self.determinism.iter().find(|d| d.pass == pass)
    }

    pub fn is_pass_det(&self, pass: PassId) -> bool {
        self.pass_determinism(pass).is_none_or(|d| d.det)
    }

    pub fn trigger_for(&self, pass: PassId) -> Option<PassTrigger> {
        if let Some(spec) = self.triggers.iter().find(|t| t.passes.contains(&pass)) {
            return Some(spec.trigger.clone());
        }
        self.initializers.iter().find(|i| i.passes.contains(&pass)).map(|i| PassTrigger::from(&i.clock))
    }

    /// Resolve all `variant_groups` under `(features, max_workgroup_storage, max_storage_binding, policy)`.
    /// Returns `(selected_variants, inactive_passes)`, or `None` if any group cannot be satisfied
    /// (or if `StrictDetOnly` encounters an active `NonDet` pass).
    pub fn resolve_variants(
        &self,
        features: GpuFeatures,
        max_workgroup_storage: u32,
        max_storage_binding: u64,
        policy: VariantPolicy,
    ) -> Option<(Vec<SelectedVariant>, Vec<PassId>)> {
        let mut selected = Vec::with_capacity(self.variant_groups.len());
        let mut inactive = Vec::new();
        for group in &self.variant_groups {
            let (choice_index, choice) = group.select_choice(
                features,
                max_workgroup_storage,
                max_storage_binding,
                policy,
                |p| self.is_pass_det(p),
            )?;
            selected.push(SelectedVariant {
                group_id: group.group_id,
                choice_index,
                required_features: choice.required_features,
                min_workgroup_storage: choice.min_workgroup_storage,
                min_storage_binding: choice.min_storage_binding,
                active_passes: choice.passes.clone(),
            });
            for (idx, c) in group.choices.iter().enumerate() {
                if idx != choice_index {
                    inactive.extend(c.passes.iter().copied());
                }
            }
        }
        if policy == VariantPolicy::StrictDetOnly
            && self.determinism.iter().any(|d| !d.det && !inactive.contains(&d.pass))
        {
            return None;
        }
        Some((selected, inactive))
    }

    #[allow(dead_code)]
    pub fn table(&self) -> Option<TableDecl> {
        let has_v4 = !self.triggers.is_empty()
            || !self.view_targets.is_empty()
            || !self.dynamic_dispatches.is_empty()
            || !self.module_caps.is_empty()
            || !self.variant_groups.is_empty()
            || !self.determinism.is_empty();
        let has_v3 = !self.raster.is_empty() || !self.samplers.is_empty();
        if self.initializers.is_empty() && self.additive.is_empty() && self.ranges.is_empty() && !has_v3 && !has_v4 {
            return None;
        }
        // Keep the minimal descriptor version so v2/v3 bundles preserve identical bytes.
        let version = if has_v4 { VERSION } else if has_v3 { 3 } else { 2 };
        let mut bytes = version.to_le_bytes().to_vec();
        let put = |bytes: &mut Vec<u8>, word: u32| bytes.extend(word.to_le_bytes());
        put(&mut bytes, self.initializers.len() as u32);
        for init in &self.initializers {
            put(&mut bytes, init.name.len() as u32);
            bytes.extend(init.name.as_bytes());
            put(&mut bytes, init.passes.len() as u32);
            for id in &init.passes { put(&mut bytes, id.0); }
            match &init.clock {
                Clock::Load => put(&mut bytes, 0),
                Clock::Dirty(words) => {
                    put(&mut bytes, 1);
                    put(&mut bytes, words.len() as u32);
                    for &word in words { put(&mut bytes, word as u32); }
                }
            }
            match &init.image {
                None => put(&mut bytes, 0),
                Some(image) => {
                    put(&mut bytes, match image.dimension { Dimension::Plane => 1, Dimension::Volume => 2, Dimension::Cube => 3 });
                    put(&mut bytes, image.table.0);
                    for n in image.extent { put(&mut bytes, n); }
                    put(&mut bytes, image.levels);
                    put(&mut bytes, image.format.encode());
                }
            }
        }
        put(&mut bytes, self.additive.len() as u32);
        for id in &self.additive { put(&mut bytes, id.0); }
        put(&mut bytes, self.ranges.len() as u32);
        for range in &self.ranges {
            put(&mut bytes, range.pass.0);
            put(&mut bytes, u32::from(range.group));
            put(&mut bytes, range.slot);
            bytes.extend(range.offset.to_le_bytes());
            bytes.extend(range.size.to_le_bytes());
        }
        if version >= 3 {
            put(&mut bytes, self.raster.len() as u32);
            for state in &self.raster {
                put(&mut bytes, state.pass.0);
                put(&mut bytes, match state.cull { CullMode::None => 0, CullMode::Front => 1, CullMode::Back => 2 });
                put(&mut bytes, match state.blend { BlendMode::Opaque => 0, BlendMode::Additive => 1, BlendMode::Alpha => 2 });
            }
            put(&mut bytes, self.samplers.len() as u32);
            for sampler in &self.samplers {
                put(&mut bytes, sampler.table.0);
                put(&mut bytes, u32::from(sampler.nearest) | (u32::from(sampler.repeat) << 1));
            }
        }
        if version >= 4 {
            put(&mut bytes, self.triggers.len() as u32);
            for spec in &self.triggers {
                put(&mut bytes, spec.passes.len() as u32);
                for id in &spec.passes { put(&mut bytes, id.0); }
                match &spec.trigger {
                    PassTrigger::Load => put(&mut bytes, 0),
                    PassTrigger::Dirty { params, tables, flags } => {
                        put(&mut bytes, 1);
                        put(&mut bytes, params.len() as u32);
                        for &word in params { put(&mut bytes, word as u32); }
                        put(&mut bytes, tables.len() as u32);
                        for &id in tables { put(&mut bytes, id.0); }
                        put(&mut bytes, u32::from(*flags));
                    }
                    PassTrigger::Every { period, phase } => {
                        put(&mut bytes, 2);
                        put(&mut bytes, *period);
                        put(&mut bytes, *phase);
                    }
                }
            }
            put(&mut bytes, self.view_targets.len() as u32);
            for target in &self.view_targets {
                put(&mut bytes, target.table.0);
                put(&mut bytes, target.scale.to_bits());
                put(&mut bytes, u32::from(target.persistent) | (u32::from(target.reset_on_cut) << 1));
            }
            put(&mut bytes, self.dynamic_dispatches.len() as u32);
            for dispatch in &self.dynamic_dispatches {
                match *dispatch {
                    DynamicDispatch::Pixels { pass, scale, workgroup } => {
                        put(&mut bytes, 0);
                        put(&mut bytes, pass.0);
                        put(&mut bytes, scale.to_bits());
                        for n in workgroup { put(&mut bytes, n); }
                    }
                    DynamicDispatch::Target { pass, table, workgroup } => {
                        put(&mut bytes, 1);
                        put(&mut bytes, pass.0);
                        put(&mut bytes, table.0);
                        for n in workgroup { put(&mut bytes, n); }
                    }
                }
            }
            put(&mut bytes, self.module_caps.len() as u32);
            for caps in &self.module_caps {
                put(&mut bytes, caps.module.0);
                put(&mut bytes, caps.required_features.bits());
                put(&mut bytes, caps.min_workgroup_storage);
                bytes.extend(caps.min_storage_binding.to_le_bytes());
                put(&mut bytes, caps.subgroup_size_range[0]);
                put(&mut bytes, caps.subgroup_size_range[1]);
            }
            put(&mut bytes, self.variant_groups.len() as u32);
            for group in &self.variant_groups {
                put(&mut bytes, group.group_id);
                put(&mut bytes, group.choices.len() as u32);
                for choice in &group.choices {
                    put(&mut bytes, choice.required_features.bits());
                    put(&mut bytes, choice.min_workgroup_storage);
                    bytes.extend(choice.min_storage_binding.to_le_bytes());
                    put(&mut bytes, choice.passes.len() as u32);
                    for id in &choice.passes { put(&mut bytes, id.0); }
                }
            }
            put(&mut bytes, self.determinism.len() as u32);
            for det in &self.determinism {
                put(&mut bytes, det.pass.0);
                put(&mut bytes, u32::from(det.det));
                put(&mut bytes, det.max_abs.to_bits());
                put(&mut bytes, det.max_rel.to_bits());
                put(&mut bytes, det.psnr_min.to_bits());
            }
        }
        Some(TableDecl {
            id: DESCRIPTOR,
            format: ElemFormat::U8,
            lifetime: TableLifetime::Static,
            stride_bytes: 1,
            capacity: bytes.len() as u32,
            initial: bytes.into(),
        })
    }

    #[allow(dead_code)]
    pub fn read(table: &TableDecl) -> Option<Self> {
        struct Reader<'a>(&'a [u8]);
        impl<'a> Reader<'a> {
            fn take(&mut self, count: usize) -> Option<&'a [u8]> {
                let (bytes, rest) = self.0.split_at_checked(count)?;
                self.0 = rest;
                Some(bytes)
            }
            fn word(&mut self) -> Option<u32> { Some(u32::from_le_bytes(self.take(4)?.try_into().ok()?)) }
            fn long(&mut self) -> Option<u64> { Some(u64::from_le_bytes(self.take(8)?.try_into().ok()?)) }
            fn float(&mut self) -> Option<f32> { Some(f32::from_bits(self.word()?)) }
            fn list<T>(&mut self, mut item: impl FnMut(&mut Self) -> Option<T>) -> Option<Vec<T>> {
                let count = self.word()? as usize;
                if count > self.0.len() / 4 { return None; }
                (0..count).map(|_| item(self)).collect()
            }
        }
        if table.stride_bytes != 1 || table.capacity as usize != table.initial.len()
            || table.format != ElemFormat::U8 || table.lifetime != TableLifetime::Static { return None; }
        let mut rd = Reader(&table.initial);
        let version = rd.word()?;
        if !(1..=VERSION).contains(&version) { return None; }
        let legacy = version == 1;
        let initializers = rd.list(|r| {
            let len = r.word()? as usize;
            let name = std::str::from_utf8(r.take(len)?).ok()?.to_owned();
            let passes = r.list(|r| Some(PassId(r.word()?)))?;
            let clock = match r.word()? {
                0 => Clock::Load,
                1 => Clock::Dirty(r.list(|r| Some(r.word()? as usize))?),
                _ => return None,
            };
            let dim = match r.word()? {
                0 => None,
                1 => Some(Dimension::Plane),
                2 => Some(Dimension::Volume),
                3 => Some(Dimension::Cube),
                _ => return None,
            };
            let image = if let Some(dimension) = dim {
                Some(Image {
                    table: TableId(r.word()?),
                    dimension,
                    extent: [r.word()?, r.word()?, r.word()?],
                    levels: r.word()?,
                    format: if legacy { ImageStorage::LegacyReflect } else { ImageStorage::decode(r.word()?)? },
                })
            } else { None };
            Some(Initializer { name, passes, clock, image })
        })?;
        let additive = rd.list(|r| Some(PassId(r.word()?)))?;
        let ranges = if legacy { vec![] } else { rd.list(|r| Some(BufferView {
            pass: PassId(r.word()?),
            group: r.word()?.try_into().ok()?,
            slot: r.word()?,
            offset: r.long()?,
            size: r.long()?,
        }))? };
        let (raster, samplers) = if version >= 3 {
            let raster = rd.list(|r| {
                let pass = PassId(r.word()?);
                let cull = match r.word()? {
                    0 => CullMode::None, 1 => CullMode::Front, 2 => CullMode::Back, _ => return None,
                };
                let blend = match r.word()? {
                    0 => BlendMode::Opaque, 1 => BlendMode::Additive, 2 => BlendMode::Alpha, _ => return None,
                };
                Some(RasterState { pass, cull, blend })
            })?;
            let samplers = rd.list(|r| {
                let table = TableId(r.word()?);
                let flags = r.word()?;
                (flags <= 3).then_some(SamplerSpec { table, nearest: flags & 1 != 0, repeat: flags & 2 != 0 })
            })?;
            (raster, samplers)
        } else {
            (vec![], vec![])
        };
        let (triggers, view_targets, dynamic_dispatches, module_caps, variant_groups, determinism) = if version >= 4 {
            let triggers = rd.list(|r| {
                let passes = r.list(|r| Some(PassId(r.word()?)))?;
                let trigger = match r.word()? {
                    0 => PassTrigger::Load,
                    1 => {
                        let params = r.list(|r| Some(r.word()? as usize))?;
                        let tables = r.list(|r| Some(TableId(r.word()?)))?;
                        let flags = u8::try_from(r.word()?).ok()?;
                        PassTrigger::Dirty { params, tables, flags }
                    }
                    2 => {
                        let period = r.word()?;
                        let phase = r.word()?;
                        if period == 0 { return None; }
                        PassTrigger::Every { period, phase }
                    }
                    _ => return None,
                };
                Some(TriggerSpec { passes, trigger })
            })?;
            let view_targets = rd.list(|r| {
                let table = TableId(r.word()?);
                let scale = r.float()?;
                let flags = r.word()?;
                (flags <= 3).then_some(ViewTarget {
                    table,
                    scale,
                    persistent: flags & 1 != 0,
                    reset_on_cut: flags & 2 != 0,
                })
            })?;
            let dynamic_dispatches = rd.list(|r| match r.word()? {
                0 => Some(DynamicDispatch::Pixels {
                    pass: PassId(r.word()?),
                    scale: r.float()?,
                    workgroup: [r.word()?, r.word()?, r.word()?],
                }),
                1 => Some(DynamicDispatch::Target {
                    pass: PassId(r.word()?),
                    table: TableId(r.word()?),
                    workgroup: [r.word()?, r.word()?, r.word()?],
                }),
                _ => None,
            })?;
            let module_caps = rd.list(|r| Some(ModuleCaps {
                module: ModuleId(r.word()?),
                required_features: GpuFeatures::from_bits(r.word()?)?,
                min_workgroup_storage: r.word()?,
                min_storage_binding: r.long()?,
                subgroup_size_range: [r.word()?, r.word()?],
            }))?;
            let variant_groups = rd.list(|r| {
                let group_id = r.word()?;
                let choices = r.list(|r| Some(VariantChoice {
                    required_features: GpuFeatures::from_bits(r.word()?)?,
                    min_workgroup_storage: r.word()?,
                    min_storage_binding: r.long()?,
                    passes: r.list(|r| Some(PassId(r.word()?)))?,
                }))?;
                Some(VariantGroup { group_id, choices })
            })?;
            let determinism = rd.list(|r| {
                let pass = PassId(r.word()?);
                let det = match r.word()? { 0 => false, 1 => true, _ => return None };
                let max_abs = r.float()?;
                let max_rel = r.float()?;
                let psnr_min = r.float()?;
                Some(PassDeterminism { pass, det, max_abs, max_rel, psnr_min })
            })?;
            (triggers, view_targets, dynamic_dispatches, module_caps, variant_groups, determinism)
        } else {
            (vec![], vec![], vec![], vec![], vec![], vec![])
        };
        rd.0.is_empty().then_some(Self {
            initializers,
            additive,
            ranges,
            raster,
            samplers,
            triggers,
            view_targets,
            dynamic_dispatches,
            module_caps,
            variant_groups,
            determinism,
        })
    }
}
