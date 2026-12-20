//! Numeric width is decided by the compiler from each value's role. The author's only control is `Precision::F32`.
use crate::{GpuFeatures, ImageFormat};

pub const DEFAULT: Precision = Precision::Decided;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Precision { Decided, F32 }
impl Default for Precision { fn default() -> Self { DEFAULT } }

/// What a build actually ran with, reported next to the frame so a missing feature is never silent.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Resolved { Half, HalfStorage, F32 }

impl Precision {
    pub fn resolve(self, features: GpuFeatures) -> Resolved {
        match self {
            Precision::F32 => Resolved::F32,
            Precision::Decided if features.contains(GpuFeatures::F16) => Resolved::Half,
            Precision::Decided => Resolved::HalfStorage,
        }
    }
}

impl Resolved {
    pub fn name(self) -> &'static str {
        match self {
            Resolved::Half => "half",
            Resolved::HalfStorage => "half-storage (adapter lacks SHADER_F16)",
            Resolved::F32 => "f32 (requested)",
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Role { Radiance, Integer, Depth }

impl Role {
    pub fn format(self, precision: Resolved) -> ImageFormat {
        match (self, precision) {
            (Role::Radiance, Resolved::F32) => ImageFormat::Rgba32Float,
            (Role::Radiance, Resolved::Half | Resolved::HalfStorage) => ImageFormat::Rgba16Float,
            (Role::Integer, _) => ImageFormat::Rg32Uint,
            (Role::Depth, _) => ImageFormat::Depth32Float,
        }
    }
}
