//! The lowered program: what the runner needs and nothing about the language.
pub use loft_check::program::{Dispatch, DispatchBinding, DispatchRead, DispatchResource, DispatchRows, Draw, Instance, KindTable, abi};
use loft_check::check::Target;
use loft_ir::execution::{BlendMode, CullMode};
use std::collections::BTreeMap;

#[derive(serde::Serialize)]
pub struct ExpressionOrigin { pub function: usize, pub expression: usize, pub span: (String, usize, usize) }

pub struct ShaderModule {
    pub origins: Vec<ExpressionOrigin>, pub name: String, pub wgsl: String,
    pub span: Option<(String, usize, usize)>, pub naga: naga::Module,
}

#[derive(Clone, Copy, Debug)]
pub struct Orbit { pub at: [f32; 3], pub radius: f32, pub height: f32, pub period: f32, pub fov: f32, pub fixed_eye: Option<[f32; 3]> }

impl Orbit {
    pub fn eye(&self, t: f32) -> [f32; 3] {
        if let Some(eye) = self.fixed_eye { return eye; }
        let a = std::f32::consts::TAU * t / self.period;
        [self.at[0] + self.radius * a.sin(), self.at[1] + self.height, self.at[2] + self.radius * a.cos()]
    }
}

/// The frame's passes in schedule order; one variant per pass kind, one handler each in the runner.
#[derive(Clone, PartialEq, serde::Serialize)]
pub enum Pass { Vis(Vec<u32>), Shadow(Vec<u32>), Shade(Vec<u32>), Authored(AuthoredPass), Path(usize) }

impl Pass {
    /// Whether the pass draws to the swapchain.
    pub fn presents(&self) -> bool {
        match self {
            Self::Path(_) => true,
            Self::Authored(a) => matches!(&a.run, AuthoredRun::FullScreen { targets, .. }
                if targets.as_ref().is_none_or(|t| t.colors.iter().any(|name| name == "Swapchain"))),
            Self::Vis(_) | Self::Shadow(_) | Self::Shade(_) => false,
        }
    }
}

// Reports and gate tables name passes by their Debug head; an authored pass is named by its schedule label.
impl std::fmt::Debug for Pass {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            Self::Vis(k) => f.debug_tuple("Vis").field(k).finish(),
            Self::Shadow(k) => f.debug_tuple("Shadow").field(k).finish(),
            Self::Shade(k) => f.debug_tuple("Shade").field(k).finish(),
            Self::Authored(a) => f.write_str(&a.label),
            Self::Path(m) => f.debug_tuple("Path").field(m).finish(),
        }
    }
}

#[derive(Clone, Debug, PartialEq, Eq, serde::Serialize, serde::Deserialize)]
pub struct ViewSpec {
    pub table: String,
    pub write: bool,
    pub offset: u64,
    pub size: u64,
}

#[derive(Clone, Debug, PartialEq)]
pub struct RepeatGroupInfo {
    pub id: u32,
    pub max_iters: u32,
    pub cond: Option<(String, u32)>,
    pub trigger: Option<loft_ir::execution::PassTrigger>,
    pub dirty_tables: Vec<String>,
}

#[derive(Clone, Debug, PartialEq)]
pub struct AuthoredTier {
    pub is_default: bool,
    pub module: usize,
    pub required_features: loft_ir::GpuFeatures,
    pub min_workgroup_storage: u32,
    pub min_storage_binding: u64,
    pub subgroup_size_range: [u32; 2],
    pub run: AuthoredRun,
    pub repeat: u32,
    pub bindings: Vec<(u32, u32, FrameView)>,
    pub named_bindings: Vec<(u32, u32, String)>,
}

#[derive(Clone, Debug, PartialEq, serde::Serialize, serde::Deserialize)]
pub struct AuthoredPass {
    pub label: String, pub module: usize, pub run: AuthoredRun, pub bindings: Vec<(u32, u32, FrameView)>,
    #[serde(default = "one", skip_serializing_if = "is_one")]
    pub repeat: u32,
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pub named_bindings: Vec<(u32, u32, String)>,
    #[serde(skip)]
    pub(crate) targets: BTreeMap<String, Target>,
    #[serde(skip)]
    pub(crate) views: Vec<ViewSpec>,
    #[serde(skip)]
    pub(crate) trigger: Option<loft_ir::execution::PassTrigger>,
    #[serde(skip)]
    pub(crate) dirty_tables: Vec<String>,
    #[serde(skip)]
    pub(crate) determinism: Option<loft_parse::ast::DeterminismSpec>,
    #[serde(skip)]
    pub(crate) tiers: Vec<AuthoredTier>,
    #[serde(skip)]
    pub(crate) repeat_group: Option<RepeatGroupInfo>,
}

#[derive(Clone, Debug, PartialEq, Eq, serde::Serialize, serde::Deserialize)]
pub enum AuthoredRun {
    Compute { entry: String, extent: Extent },
    FullScreen { vertex: String, fragment: String, #[serde(skip_serializing_if = "Option::is_none")] targets: Option<DrawTargets> },
}

fn one() -> u32 { 1 }
fn is_one(n: &u32) -> bool { *n == one() }

#[derive(Clone, Debug, PartialEq, Eq, serde::Serialize, serde::Deserialize)]
pub struct DrawTargets {
    pub colors: Vec<String>,
    pub depth: Option<String>,
    #[serde(skip)]
    pub raster: Option<(CullMode, BlendMode)>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub vertices: Option<u32>,
}

#[derive(Clone, Debug, PartialEq, Eq, serde::Serialize, serde::Deserialize)]
pub enum Extent {
    Groups([u32; 3]),
    Instances { width: u32 },
    Pixels { tile: [u32; 2] },
    Target { name: String, tile: [u32; 2] },
    Indirect { table: String, offset_bytes: u32 },
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, serde::Serialize, serde::Deserialize)]
pub enum FrameView { Instances, KindBases, DrawArgs, Visible, Visibility, HdrStore, HdrSample, ShadeArgs, Tiles, ShadowMap, ShadowSampler }

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum ViewStore { Kinds, Named(&'static str) }

impl FrameView {
    /// The view a WGSL global of this name binds, its store, and whether binding it writes the store.
    pub fn stock(name: &str) -> Option<(Self, ViewStore, bool)> {
        use ViewStore::{Kinds, Named};
        Some(match name {
            "insts" => (Self::Instances, Kinds, false),
            "bases" => (Self::KindBases, Kinds, false),
            "draw_args" => (Self::DrawArgs, Named("IndirectBuf"), true),
            "visible" => (Self::Visible, Named("IndirectBuf"), true),
            "vis_tex" => (Self::Visibility, Named("Vis64"), false),
            "hdr" => (Self::HdrStore, Named("ColorHdr"), true),
            "hdr_tex" => (Self::HdrSample, Named("ColorHdr"), false),
            "shade_args" => (Self::ShadeArgs, Named("TileLists"), true),
            "tiles" => (Self::Tiles, Named("TileLists"), true),
            "shadow_tex" => (Self::ShadowMap, Named("ShadowMap"), false),
            "shadow_smp" => (Self::ShadowSampler, Named("ShadowMap"), false),
            _ => return None,
        })
    }
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub enum StepClock { #[default] Dirty, Load }

#[derive(Debug)]
/// Each field contains its packed words in row order, with integer bits stored verbatim.
pub struct MotionSample { pub kind: String, pub fields: Vec<(String, Vec<f32>)>, pub checks: Vec<(String, Vec<[f32; 2]>)> }

/// Compiler-owned endpoint balls in world space, indexed by the native kind module.
pub type SegmentRows = BTreeMap<u32, Vec<[[f32; 4]; 2]>>;

pub struct Program {
    pub segments: SegmentRows, pub bakes: Vec<crate::bake_tex::Bake>, pub path: Option<crate::emit::paths::PathTrace>,
    pub dispatches: Vec<Dispatch>, pub modules: Vec<ShaderModule>, pub kinds: Vec<KindTable>,
    pub instances: Vec<Instance>, pub camera: Orbit, pub sun: [f32; 3], pub params: Vec<f32>,
    pub param_ranges: Vec<(String, Option<[f32; 2]>)>, pub shadow_size: u32, pub luts: Vec<f32>,
    pub passes: Vec<Pass>, pub shadow_clock: StepClock, pub shadow_trigger: Option<loft_ir::execution::PassTrigger>,
    pub module_caps: BTreeMap<usize, loft_ir::execution::ModuleCaps>, pub compute: crate::AuthoredCompute,
}

impl Program {
    /// The four words shared by culling, drawing and the GPU twin for each kind.
    pub fn kind_words(&self) -> impl Iterator<Item = [u32; 4]> + '_ {
        self.kinds.iter().enumerate().scan(0, |base, (id, kind)| { let start = *base; *base += kind.n_rows; Some([id as u32, start, kind.n_rows, 0]) })
    }
    pub fn module_named(&self, name: &str) -> Option<usize> { self.modules.iter().position(|m| m.name == name) }
}
