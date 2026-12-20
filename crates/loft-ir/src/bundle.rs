//! Layer 0/1 contract. Groups 1–3 come exclusively from each pass declaration.
use std::collections::BTreeMap;

macro_rules! ids {
    ($($name:ident),+ $(,)?) => {$(
        #[derive(Clone, Copy, Debug, Hash, PartialEq, Eq, PartialOrd, Ord)]
        pub struct $name(pub u32);
    )+};
}
ids!(InstanceId);

macro_rules! record {
    ($(#[$attr:meta])* $name:ident {
        $($(#[$doc:meta])* $field:ident: $ty:ty),+ $(,)?
    } $($guard:ident)? $(/ $bulk:ident: $blob:ty)?) => {
        $(#[$attr])*
        pub struct $name {
            $($(#[$doc])* pub $field: $ty,)+
            $(pub $bulk: $blob,)?
        }
    };
}
macro_rules! sum {
    ($(#[$attr:meta])* $name:ident {
        $($tag:literal => $variant:ident $({$($field:ident: $ty:ty),+ $(,)?})? $(($value:ident: $item:ty))?),+ $(,)?
    }) => {
        $(#[$attr])*
        pub enum $name { $($variant $({$($field: $ty),+})? $(($item))?),+ }
    };
}

crate::bundle_schema!(ids, record, sum);

bitflags::bitflags! {
    #[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Hash)]
    pub struct GpuFeatures: u32 {
        const TIMESTAMPS = 1 << 0;
        const PIPELINE_CACHE = 1 << 1;
        const SUBGROUPS = 1 << 2;
        const F16 = 1 << 3;
        const INT_ATOMICS = 1 << 4;
        const MULTI_DRAW_INDIRECT = 1 << 5;
        const BINDLESS_TEXTURES = 1 << 6;
        const RAY_QUERY = 1 << 7;
        const PACKED_INT8_DOT = 1 << 8;
        const COOP_MATRIX = 1 << 9;
        const FLOAT32_ATOMICS = 1 << 10;
    }
}

impl GpuFeatures {
    /// Hardware features that can break cross-device bitwise determinism and are rejected in `Det` passes (`E504`).
    pub const NONDET_FEATURES: Self = Self::F16
        .union(Self::COOP_MATRIX)
        .union(Self::FLOAT32_ATOMICS)
        .union(Self::RAY_QUERY);

    /// Subset of `self` that requires an explicit `nondet(...)` tolerance contract.
    pub const fn nondet_subset(self) -> Self {
        self.intersection(Self::NONDET_FEATURES)
    }

    /// True if any feature in `self` is disallowed in exact-hash `Det` passes.
    pub const fn requires_nondet(self) -> bool {
        !self.nondet_subset().is_empty()
    }
}

impl TableLifetime {
    pub const fn is_static(self) -> bool {
        matches!(self, Self::Static)
    }

    pub const fn is_transient(self) -> bool {
        matches!(self, Self::Transient)
    }

    pub const fn is_ping_pong(self) -> bool {
        matches!(self, Self::PingPong)
    }

    pub const fn is_external(self) -> bool {
        matches!(self, Self::External)
    }

    /// Number of backing GPU resource slots required for this lifetime (`2` for `PingPong`, `1` otherwise).
    pub const fn slot_count(self) -> usize {
        match self {
            Self::PingPong => 2,
            Self::Static | Self::DynamicArena { .. } | Self::Transient | Self::External => 1,
        }
    }

    /// Whether backing contents persist across frames by default.
    pub const fn persists_across_frames(self) -> bool {
        match self {
            Self::Static | Self::DynamicArena { .. } | Self::PingPong | Self::External => true,
            Self::Transient => false,
        }
    }
}

impl DispatchExtent {
    pub const fn fixed(x: u32, y: u32, z: u32) -> Self {
        Self::Fixed([x, y, z])
    }

    pub const fn indirect(buf: TableId, offset_bytes: u32) -> Self {
        Self::Indirect { buf, offset_bytes }
    }

    pub const fn is_indirect(&self) -> bool {
        matches!(self, Self::Indirect { .. })
    }

    pub const fn indirect_source(&self) -> Option<(TableId, u32)> {
        match *self {
            Self::Indirect { buf, offset_bytes } => Some((buf, offset_bytes)),
            Self::Fixed(_) | Self::FromRowCount { .. } => None,
        }
    }
}
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub enum DepthConvention {
    StandardZeroToOne,
    ReverseOneToZero,
}

#[derive(Clone, Copy, Debug)]
pub struct HostCaps {
    pub depth_convention: DepthConvention,
    pub msaa_samples: u8,
    pub features: GpuFeatures,
}

impl BindAccess {
    pub fn group(self) -> u8 {
        match self {
            Self::ReadStorage => 1,
            Self::ReadWriteStorage => 2,
            Self::SampledTex | Self::StorageTex | Self::BindlessTexArray | Self::Sampler | Self::AccelerationStructure => 3,
        }
    }
}
#[repr(C)]
#[derive(Clone, Copy, Debug)]
pub struct OutboxHeader {
    pub write_count: u32,
    pub capacity: u32,
    pub dropped: u32,
    pub frame_idx: u32,
}
#[repr(C, align(16))]
#[derive(Clone, Copy, Debug)]
pub struct OutboxEvent {
    pub tag: u32,
    pub instance_id: u32,
    pub site_id: u32,
    pub tick: u32,
    pub payload: [f32; 4],
}
#[repr(C)]
#[derive(Clone, Copy, Debug)]
pub struct PickResult {
    pub hit: bool,
    pub kind_id: u32,
    pub row_id: u32,
    pub payload: u32,
    pub depth_ndc: f32,
    pub world_pos: [f32; 3],
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct InputId(pub u32);
pub enum InputValue<'a> {
    Level(&'a [f32]),
    Event { seq: u64, payload: &'a [f32] },
    PosePacket { tick: u64, data: &'a [f32] },
}

impl Resources {
    pub fn is_empty(&self) -> bool {
        self.inputs.is_empty()
            && self.textures.is_empty()
            && self.comparison_samplers.is_empty()
            && self.resets.is_empty()
            && self.cull_front.is_empty()
            && self.frame.is_none()
    }
}

#[derive(Clone, Debug, Default)]
pub struct Bundle {
    pub resources: Resources,
    pub modules: Vec<ModuleBlob>,
    pub tables: Vec<TableDecl>,
    pub struct_layouts: Vec<StructLayout>,
    pub rows: BTreeMap<KindId, TableId>,
    pub state: Option<StateStoreDecl>,
    pub params: Vec<ParamMeta>,
    pub passes: Vec<PassDecl>,
}
