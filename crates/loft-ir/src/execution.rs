//! Extension declarations stored in the bundle's DATA section.
//! A reserved table with a byte stride is rejected by readers that do not know the extension.
use crate::{ElemFormat, GpuFeatures, InstanceId, ModuleId, PassId, TableDecl, TableId, TableLifetime};

pub const DESCRIPTOR: TableId = TableId(u32::MAX);
pub const VERSION: u32 = 4;

pub const STEP_UNIFORM_STRIDE: u32 = 256;
pub const STEP_UNIFORM_BINDING: u32 = 3;

pub const CAM_FLAG_CUT: u32 = 1 << 0;
pub const VIEWPORT_RESIZED: u32 = 1 << 1;
pub const PARAMS_DIRTY: u32 = 1 << 2;
pub const FIRST_FRAME: u32 = 1 << 3;

pub const DIRTY_FLAG_VIEWPORT: u8 = 1 << 0;
pub const DIRTY_FLAG_CAMERA: u8 = 1 << 1;
pub const DIRTY_FLAG_CUT: u8 = 1 << 2;
pub const DIRTY_FLAG_FIRST_FRAME: u8 = 1 << 3;

pub const PORTABLE_MAX_WORKGROUP_STORAGE: u32 = 16 * 1024;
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

    pub fn to_slot_bytes(self) -> [u8; STEP_UNIFORM_STRIDE as usize] {
        let mut out = [0u8; STEP_UNIFORM_STRIDE as usize];
        let words = [self.iter, self.count, self.parity, self.t_norm.to_bits(), self.inv_count.to_bits()];
        for (i, w) in words.into_iter().enumerate() { out[i * 4..i * 4 + 4].copy_from_slice(&w.to_le_bytes()); }
        out
    }

    pub fn ring_bytes(count: u32) -> Vec<u8> {
        let mut out = Vec::with_capacity(count as usize * STEP_UNIFORM_STRIDE as usize);
        for iter in 0..count { out.extend_from_slice(&Self::for_step(iter, count).to_slot_bytes()); }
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
    pub triggers: Vec<TriggerSpec>,
    pub view_targets: Vec<ViewTarget>,
    pub dynamic_dispatches: Vec<DynamicDispatch>,
    pub module_caps: Vec<ModuleCaps>,
    pub variant_groups: Vec<VariantGroup>,
    pub determinism: Vec<PassDeterminism>,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct RasterState { pub pass: PassId, pub cull: CullMode, pub blend: BlendMode }
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub enum CullMode { #[default] None, Front, Back }
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub enum BlendMode { #[default] Opaque, Additive, Alpha }
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct SamplerSpec { pub table: TableId, pub nearest: bool, pub repeat: bool }
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct BufferView { pub pass: PassId, pub group: u8, pub slot: u32, pub offset: u64, pub size: u64 }
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Initializer { pub name: String, pub passes: Vec<PassId>, pub clock: Clock, pub image: Option<Image> }
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Clock { Load, Dirty(Vec<usize>) }

/// Unified v4 pass trigger evaluated in-place during schedule traversal.
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum PassTrigger {
    Load,
    Dirty { params: Vec<usize>, tables: Vec<TableId>, flags: u8 },
    Every { period: u32, phase: u32 },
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
    fn from(clock: &Clock) -> Self { Self::from(clock.clone()) }
}
impl PassTrigger {
    pub fn as_legacy_clock(&self) -> Option<Clock> {
        match self {
            Self::Load => Some(Clock::Load),
            Self::Dirty { params, tables, flags } if tables.is_empty() && *flags == 0 => Some(Clock::Dirty(params.clone())),
            Self::Dirty { .. } | Self::Every { .. } => None,
        }
    }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct TriggerSpec { pub passes: Vec<PassId>, pub trigger: PassTrigger }

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct ViewTarget { pub table: TableId, pub scale: f32, pub persistent: bool, pub reset_on_cut: bool }
impl ViewTarget {
    pub fn scaled_extent(self, width: u32, height: u32) -> [u32; 2] { scale_2d(self.scale, width, height) }
}

#[derive(Clone, Copy, Debug, PartialEq)]
pub enum DynamicDispatch {
    Pixels { pass: PassId, scale: f32, workgroup: [u32; 3] },
    Target { pass: PassId, table: TableId, workgroup: [u32; 3] },
}
impl DynamicDispatch {
    pub const fn pass(self) -> PassId {
        match self { Self::Pixels { pass, .. } | Self::Target { pass, .. } => pass }
    }
    pub fn groups_for_extent(self, extent: [u32; 3]) -> [u32; 3] {
        let ([w, h], d, wg) = match self {
            Self::Pixels { scale, workgroup, .. } => (scale_2d(scale, extent[0], extent[1]), extent[2].max(1), workgroup),
            Self::Target { workgroup, .. } => ([extent[0].max(1), extent[1].max(1)], extent[2].max(1), workgroup),
        };
        [w.div_ceil(wg[0].max(1)), h.div_ceil(wg[1].max(1)), d.div_ceil(wg[2].max(1))]
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct ModuleCaps {
    pub module: ModuleId,
    pub required_features: GpuFeatures,
    pub min_workgroup_storage: u32,
    pub min_storage_binding: u64,
    pub subgroup_size_range: [u32; 2],
}
impl ModuleCaps {
    pub const fn portable(module: ModuleId) -> Self {
        Self { module, required_features: GpuFeatures::empty(), min_workgroup_storage: 0, min_storage_binding: 0, subgroup_size_range: [0, 0] }
    }
    pub const fn satisfied_by(self, features: GpuFeatures, max_workgroup_storage: u32, max_storage_binding: u64) -> bool {
        caps_satisfied(self.required_features, self.min_workgroup_storage, self.min_storage_binding, features, max_workgroup_storage, max_storage_binding)
    }
    pub const fn satisfied_by_device(self, features: GpuFeatures, max_workgroup_storage: u32, max_storage_binding: u64, subgroup_size_range: [u32; 2]) -> bool {
        self.satisfied_by(features, max_workgroup_storage, max_storage_binding)
            && subgroup_size_satisfied(self.subgroup_size_range, subgroup_size_range)
    }
}

/// Check whether a device's `[min, max]` subgroup size range satisfies a required `[lo, hi]` range (`[0, 0]` = unconstrained).
pub const fn subgroup_size_satisfied(required: [u32; 2], device_range: [u32; 2]) -> bool {
    let [req_min, req_max] = required;
    if req_min == 0 && req_max == 0 { return true; }
    let [dev_min, dev_max] = device_range;
    dev_min > 0 && dev_max >= dev_min
        && (req_min == 0 || dev_min >= req_min)
        && (req_max == 0 || dev_max <= req_max)
}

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
    pub const fn satisfied_by(&self, features: GpuFeatures, max_workgroup_storage: u32, max_storage_binding: u64) -> bool {
        caps_satisfied(self.required_features, self.min_workgroup_storage, self.min_storage_binding, features, max_workgroup_storage, max_storage_binding)
    }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct VariantGroup { pub group_id: u32, pub choices: Vec<VariantChoice> }
impl VariantGroup {
    pub fn select_choice(
        &self, features: GpuFeatures, max_workgroup_storage: u32, max_storage_binding: u64,
        policy: VariantPolicy, is_pass_det: impl Fn(PassId) -> bool,
    ) -> Option<(usize, &VariantChoice)> {
        self.select_choice_where(features, max_workgroup_storage, max_storage_binding, policy, is_pass_det, |_| true)
    }

    pub fn select_choice_where(
        &self, features: GpuFeatures, max_workgroup_storage: u32, max_storage_binding: u64,
        policy: VariantPolicy, is_pass_det: impl Fn(PassId) -> bool, extra_fits: impl Fn(&VariantChoice) -> bool,
    ) -> Option<(usize, &VariantChoice)> {
        let fits = |c: &VariantChoice| c.satisfied_by(features, max_workgroup_storage, max_storage_binding) && extra_fits(c);
        match policy {
            VariantPolicy::Fastest => self.choices.iter().enumerate().find(|(_, c)| fits(c)),
            VariantPolicy::ForcePortable => self.choices.iter().enumerate().rev().find(|(_, c)| c.is_portable() && fits(c)),
            VariantPolicy::StrictDetOnly => self.choices.iter().enumerate().find(|(_, c)| {
                fits(c) && !c.required_features.requires_nondet() && c.passes.iter().all(|&p| is_pass_det(p))
            }),
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct PassDeterminism { pub pass: PassId, pub det: bool, pub max_abs: f32, pub max_rel: f32, pub psnr_min: f32 }
impl PassDeterminism {
    pub const fn exact(pass: PassId) -> Self { Self { pass, det: true, max_abs: 0.0, max_rel: 0.0, psnr_min: f32::INFINITY } }
    pub const fn nondet(pass: PassId, max_abs: f32, max_rel: f32, psnr_min: f32) -> Self { Self { pass, det: false, max_abs, max_rel, psnr_min } }
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Hash, serde::Serialize)]
pub enum VariantPolicy { #[default] Fastest, ForcePortable, StrictDetOnly }

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct SelectedVariant {
    pub group_id: u32,
    pub choice_index: usize,
    pub required_features: GpuFeatures,
    pub min_workgroup_storage: u32,
    pub min_storage_binding: u64,
    pub active_passes: Vec<PassId>,
}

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
pub struct Image { pub table: TableId, pub dimension: Dimension, pub extent: [u32; 3], pub levels: u32, pub format: ImageStorage }
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Dimension { Plane, Volume, Cube }
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum ImageStorage { LegacyReflect, R8Unorm, R16Float, R32Float, Rgba8Unorm, Rgba16Float }

impl ImageStorage {
    fn encode(self) -> u32 {
        match self { Self::LegacyReflect => 0, Self::R8Unorm => 1, Self::R16Float => 2, Self::R32Float => 3, Self::Rgba8Unorm => 4, Self::Rgba16Float => 5 }
    }
    fn decode(word: u32) -> Option<Self> {
        Some(match word { 0 => Self::LegacyReflect, 1 => Self::R8Unorm, 2 => Self::R16Float, 3 => Self::R32Float, 4 => Self::Rgba8Unorm, 5 => Self::Rgba16Float, _ => return None })
    }
}

fn scale_2d(scale: f32, width: u32, height: u32) -> [u32; 2] {
    let s = if scale.is_finite() && scale > 0.0 { scale } else { 1.0 };
    [((width as f32 * s).round() as u32).max(1), ((height as f32 * s).round() as u32).max(1)]
}

const fn caps_satisfied(
    req_f: GpuFeatures, min_wg: u32, min_bind: u64,
    have_f: GpuFeatures, max_wg: u32, max_bind: u64,
) -> bool {
    have_f.contains(req_f) && max_wg >= min_wg && max_bind >= min_bind
}

struct Writer(Vec<u8>);
impl Writer {
    fn word(&mut self, w: u32) { self.0.extend_from_slice(&w.to_le_bytes()); }
    fn words(&mut self, ws: &[u32]) { for &w in ws { self.word(w); } }
    fn long(&mut self, v: u64) { self.0.extend_from_slice(&v.to_le_bytes()); }
    fn list<T>(&mut self, items: &[T], mut put: impl FnMut(&mut Self, &T)) {
        self.word(items.len() as u32);
        for item in items { put(self, item); }
    }
    fn pass_ids(&mut self, ids: &[PassId]) { self.list(ids, |w, id| w.word(id.0)); }
}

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
    fn pass_ids(&mut self) -> Option<Vec<PassId>> { self.list(|r| Some(PassId(r.word()?))) }
    fn features(&mut self) -> Option<GpuFeatures> { GpuFeatures::from_bits(self.word()?) }
}

impl Execution {
    #[allow(clippy::result_unit_err)]
    pub fn from_tables(tables: &[TableDecl]) -> Result<Self, ()> {
        let mut descriptors = tables.iter().filter(|t| t.id == DESCRIPTOR);
        let Some(table) = descriptors.next() else { return Ok(Self::default()); };
        if descriptors.next().is_some() { return Err(()); }
        Self::read(table).ok_or(())
    }

    pub fn module_caps(&self, module: ModuleId) -> Option<&ModuleCaps> { self.module_caps.iter().find(|c| c.module == module) }
    pub fn view_target(&self, table: TableId) -> Option<&ViewTarget> { self.view_targets.iter().find(|t| t.table == table) }
    pub fn dynamic_dispatch(&self, pass: PassId) -> Option<&DynamicDispatch> { self.dynamic_dispatches.iter().find(|d| d.pass() == pass) }
    pub fn pass_determinism(&self, pass: PassId) -> Option<&PassDeterminism> { self.determinism.iter().find(|d| d.pass == pass) }
    pub fn is_pass_det(&self, pass: PassId) -> bool { self.pass_determinism(pass).is_none_or(|d| d.det) }

    pub fn trigger_for(&self, pass: PassId) -> Option<PassTrigger> {
        self.triggers.iter().find(|t| t.passes.contains(&pass)).map(|t| t.trigger.clone())
            .or_else(|| self.initializers.iter().find(|i| i.passes.contains(&pass)).map(|i| PassTrigger::from(&i.clock)))
    }

    pub fn resolve_variants(
        &self, features: GpuFeatures, max_workgroup_storage: u32, max_storage_binding: u64, policy: VariantPolicy,
    ) -> Option<(Vec<SelectedVariant>, Vec<PassId>)> {
        self.resolve_variants_where(features, max_workgroup_storage, max_storage_binding, policy, |_| true)
    }

    pub fn resolve_variants_where(
        &self, features: GpuFeatures, max_workgroup_storage: u32, max_storage_binding: u64,
        policy: VariantPolicy, extra_fits: impl Fn(&VariantChoice) -> bool,
    ) -> Option<(Vec<SelectedVariant>, Vec<PassId>)> {
        let (mut selected, mut inactive) = (Vec::with_capacity(self.variant_groups.len()), Vec::new());
        for group in &self.variant_groups {
            let (choice_index, c) = group.select_choice_where(features, max_workgroup_storage, max_storage_binding, policy, |p| self.is_pass_det(p), &extra_fits)?;
            selected.push(SelectedVariant {
                group_id: group.group_id, choice_index, required_features: c.required_features,
                min_workgroup_storage: c.min_workgroup_storage, min_storage_binding: c.min_storage_binding,
                active_passes: c.passes.clone(),
            });
            for (idx, other) in group.choices.iter().enumerate() {
                if idx != choice_index { inactive.extend(other.passes.iter().copied()); }
            }
        }
        if policy == VariantPolicy::StrictDetOnly && self.determinism.iter().any(|d| !d.det && !inactive.contains(&d.pass)) {
            return None;
        }
        Some((selected, inactive))
    }

    pub fn table(&self) -> Option<TableDecl> {
        let has_v4 = !self.triggers.is_empty() || !self.view_targets.is_empty() || !self.dynamic_dispatches.is_empty()
            || !self.module_caps.is_empty() || !self.variant_groups.is_empty() || !self.determinism.is_empty();
        let has_v3 = !self.raster.is_empty() || !self.samplers.is_empty();
        if self.initializers.is_empty() && self.additive.is_empty() && self.ranges.is_empty() && !has_v3 && !has_v4 {
            return None;
        }
        let version = if has_v4 { VERSION } else if has_v3 { 3 } else { 2 };
        let mut w = Writer(version.to_le_bytes().to_vec());
        let flags2 = |a: bool, b: bool| u32::from(a) | (u32::from(b) << 1);
        w.list(&self.initializers, |w, init| {
            w.word(init.name.len() as u32);
            w.0.extend_from_slice(init.name.as_bytes());
            w.pass_ids(&init.passes);
            match &init.clock {
                Clock::Load => w.word(0),
                Clock::Dirty(words) => { w.word(1); w.list(words, |w, &x| w.word(x as u32)); }
            }
            match &init.image {
                None => w.word(0),
                Some(img) => {
                    let dim = match img.dimension { Dimension::Plane => 1, Dimension::Volume => 2, Dimension::Cube => 3 };
                    w.words(&[dim, img.table.0, img.extent[0], img.extent[1], img.extent[2], img.levels, img.format.encode()]);
                }
            }
        });
        w.pass_ids(&self.additive);
        w.list(&self.ranges, |w, r| { w.words(&[r.pass.0, u32::from(r.group), r.slot]); w.long(r.offset); w.long(r.size); });
        if version >= 3 {
            w.list(&self.raster, |w, s| {
                let cull = match s.cull { CullMode::None => 0, CullMode::Front => 1, CullMode::Back => 2 };
                let blend = match s.blend { BlendMode::Opaque => 0, BlendMode::Additive => 1, BlendMode::Alpha => 2 };
                w.words(&[s.pass.0, cull, blend]);
            });
            w.list(&self.samplers, |w, s| w.words(&[s.table.0, flags2(s.nearest, s.repeat)]));
        }
        if version >= 4 {
            w.list(&self.triggers, |w, spec| {
                w.pass_ids(&spec.passes);
                match &spec.trigger {
                    PassTrigger::Load => w.word(0),
                    PassTrigger::Dirty { params, tables, flags } => {
                        w.word(1);
                        w.list(params, |w, &x| w.word(x as u32));
                        w.list(tables, |w, id| w.word(id.0));
                        w.word(u32::from(*flags));
                    }
                    PassTrigger::Every { period, phase } => w.words(&[2, *period, *phase]),
                }
            });
            w.list(&self.view_targets, |w, t| w.words(&[t.table.0, t.scale.to_bits(), flags2(t.persistent, t.reset_on_cut)]));
            w.list(&self.dynamic_dispatches, |w, d| match *d {
                DynamicDispatch::Pixels { pass, scale, workgroup } => { w.words(&[0, pass.0, scale.to_bits()]); w.words(&workgroup); }
                DynamicDispatch::Target { pass, table, workgroup } => { w.words(&[1, pass.0, table.0]); w.words(&workgroup); }
            });
            w.list(&self.module_caps, |w, c| {
                w.words(&[c.module.0, c.required_features.bits(), c.min_workgroup_storage]);
                w.long(c.min_storage_binding);
                w.words(&c.subgroup_size_range);
            });
            w.list(&self.variant_groups, |w, g| {
                w.word(g.group_id);
                w.list(&g.choices, |w, c| {
                    w.words(&[c.required_features.bits(), c.min_workgroup_storage]);
                    w.long(c.min_storage_binding);
                    w.pass_ids(&c.passes);
                });
            });
            w.list(&self.determinism, |w, d| {
                w.words(&[d.pass.0, u32::from(d.det), d.max_abs.to_bits(), d.max_rel.to_bits(), d.psnr_min.to_bits()]);
            });
        }
        Some(TableDecl {
            id: DESCRIPTOR, format: ElemFormat::U8, lifetime: TableLifetime::Static,
            stride_bytes: 1, capacity: w.0.len() as u32, initial: w.0.into(),
        })
    }

    pub fn read(table: &TableDecl) -> Option<Self> {
        if table.stride_bytes != 1 || table.capacity as usize != table.initial.len()
            || table.format != ElemFormat::U8 || table.lifetime != TableLifetime::Static { return None; }
        let mut rd = Reader(&table.initial);
        let version = rd.word()?;
        if !(1..=VERSION).contains(&version) { return None; }
        let legacy = version == 1;
        let initializers = rd.list(|r| {
            let len = r.word()? as usize;
            let name = std::str::from_utf8(r.take(len)?).ok()?.to_owned();
            let passes = r.pass_ids()?;
            let clock = match r.word()? {
                0 => Clock::Load,
                1 => Clock::Dirty(r.list(|r| Some(r.word()? as usize))?),
                _ => return None,
            };
            let image = match r.word()? {
                0 => None,
                dim @ 1..=3 => Some(Image {
                    table: TableId(r.word()?),
                    dimension: [Dimension::Plane, Dimension::Volume, Dimension::Cube][dim as usize - 1],
                    extent: [r.word()?, r.word()?, r.word()?], levels: r.word()?,
                    format: if legacy { ImageStorage::LegacyReflect } else { ImageStorage::decode(r.word()?)? },
                }),
                _ => return None,
            };
            Some(Initializer { name, passes, clock, image })
        })?;
        let additive = rd.pass_ids()?;
        let ranges = if legacy { vec![] } else { rd.list(|r| Some(BufferView {
            pass: PassId(r.word()?), group: r.word()?.try_into().ok()?, slot: r.word()?, offset: r.long()?, size: r.long()?,
        }))? };
        let (raster, samplers) = if version >= 3 {
            let raster = rd.list(|r| {
                let pass = PassId(r.word()?);
                let cull = match r.word()? { 0 => CullMode::None, 1 => CullMode::Front, 2 => CullMode::Back, _ => return None };
                let blend = match r.word()? { 0 => BlendMode::Opaque, 1 => BlendMode::Additive, 2 => BlendMode::Alpha, _ => return None };
                Some(RasterState { pass, cull, blend })
            })?;
            let samplers = rd.list(|r| {
                let (table, flags) = (TableId(r.word()?), r.word()?);
                (flags <= 3).then_some(SamplerSpec { table, nearest: flags & 1 != 0, repeat: flags & 2 != 0 })
            })?;
            (raster, samplers)
        } else { (vec![], vec![]) };
        let (triggers, view_targets, dynamic_dispatches, module_caps, variant_groups, determinism) = if version >= 4 {
            let triggers = rd.list(|r| {
                let passes = r.pass_ids()?;
                let trigger = match r.word()? {
                    0 => PassTrigger::Load,
                    1 => PassTrigger::Dirty {
                        params: r.list(|r| Some(r.word()? as usize))?,
                        tables: r.list(|r| Some(TableId(r.word()?)))?,
                        flags: u8::try_from(r.word()?).ok()?,
                    },
                    2 => {
                        let (period, phase) = (r.word()?, r.word()?);
                        (period > 0).then_some(PassTrigger::Every { period, phase })?
                    }
                    _ => return None,
                };
                Some(TriggerSpec { passes, trigger })
            })?;
            let view_targets = rd.list(|r| {
                let (table, scale, flags) = (TableId(r.word()?), r.float()?, r.word()?);
                (flags <= 3).then_some(ViewTarget { table, scale, persistent: flags & 1 != 0, reset_on_cut: flags & 2 != 0 })
            })?;
            let dynamic_dispatches = rd.list(|r| match r.word()? {
                0 => Some(DynamicDispatch::Pixels { pass: PassId(r.word()?), scale: r.float()?, workgroup: [r.word()?, r.word()?, r.word()?] }),
                1 => Some(DynamicDispatch::Target { pass: PassId(r.word()?), table: TableId(r.word()?), workgroup: [r.word()?, r.word()?, r.word()?] }),
                _ => None,
            })?;
            let module_caps = rd.list(|r| Some(ModuleCaps {
                module: ModuleId(r.word()?), required_features: r.features()?,
                min_workgroup_storage: r.word()?, min_storage_binding: r.long()?, subgroup_size_range: [r.word()?, r.word()?],
            }))?;
            let variant_groups = rd.list(|r| Some(VariantGroup {
                group_id: r.word()?,
                choices: r.list(|r| Some(VariantChoice {
                    required_features: r.features()?, min_workgroup_storage: r.word()?,
                    min_storage_binding: r.long()?, passes: r.pass_ids()?,
                }))?,
            }))?;
            let determinism = rd.list(|r| {
                let pass = PassId(r.word()?);
                let det = match r.word()? { 0 => false, 1 => true, _ => return None };
                Some(PassDeterminism { pass, det, max_abs: r.float()?, max_rel: r.float()?, psnr_min: r.float()? })
            })?;
            (triggers, view_targets, dynamic_dispatches, module_caps, variant_groups, determinism)
        } else { (vec![], vec![], vec![], vec![], vec![], vec![]) };
        rd.0.is_empty().then_some(Self {
            initializers, additive, ranges, raster, samplers,
            triggers, view_targets, dynamic_dispatches, module_caps, variant_groups, determinism,
        })
    }
}
