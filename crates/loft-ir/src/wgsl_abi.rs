//! Lightweight, Naga-free reflected WGSL module ABI summaries shared between `loft-check` and `loft-passes`.
use crate::GpuFeatures;

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash, serde::Serialize, serde::Deserialize)]
pub enum WgslPurity { Pure, ReadsBindings, SideEffecting }

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash, serde::Serialize, serde::Deserialize)]
pub enum WgslAdClass { SmoothC1, PiecewiseC0, NonDiff }

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash, serde::Serialize, serde::Deserialize)]
pub struct WgslFnSummaryProfile {
    pub purity: WgslPurity,
    pub det: bool,
    pub ad: WgslAdClass,
    pub reads_frame_clock: bool,
    #[serde(skip)]
    pub features: GpuFeatures,
}

#[derive(Clone, Debug, PartialEq, Eq, Hash, serde::Serialize, serde::Deserialize)]
pub enum WgslScalarTy {
    Bool, F32, U32, I32, Vec2F, Vec3F, Vec4F,
    Array(Box<WgslScalarTy>, u32),
    Struct(String),
}

#[derive(Clone, Debug, PartialEq, Eq, serde::Serialize, serde::Deserialize)]
pub struct WgslFnSig {
    pub name: String,
    pub params: Vec<(String, WgslScalarTy)>,
    pub ret: Option<WgslScalarTy>,
    pub profile: WgslFnSummaryProfile,
}

#[derive(Clone, Debug, Default, PartialEq, Eq, serde::Serialize, serde::Deserialize)]
pub struct WgslModuleAbi {
    pub functions: Vec<WgslFnSig>,
    pub skipped_functions: Vec<(String, String)>,
    pub entry_points: Vec<String>,
    pub overrides: Vec<String>,
}
