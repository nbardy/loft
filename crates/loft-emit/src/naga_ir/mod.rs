//! Direct emission from checked Loft types and syntax to Naga.
mod bsdf;
mod builder;
mod column;
mod lower;
mod types;

pub use bsdf::{MaterialLobe, lower_bsdf_module};
pub use builder::SpanTable;
pub use types::{acceleration_structure, image, sampled_image, sampler, storage_image, struct_layout};

use loft_check::Prog;
use loft_ir::{Code, Diag, Res, Span};
use loft_parse::ast::{BakeDecl, FnDecl, Ty};
use naga::valid::{Capabilities, ModuleInfo, ValidationError, ValidationFlags, Validator};

#[derive(Debug)]
pub struct LoweredNaga { pub module: naga::Module, pub spans: SpanTable }

/// Lower the roots and their transitive callees from a checked program.
pub fn lower_fn_module(p: &Prog<'_>, types: &[Ty], roots: &[&FnDecl]) -> Res<LoweredNaga> {
    let mut l = lower::ModuleLowerer::new(p, types, roots)?;
    for f in roots { l.function(f)?; }
    Ok(l.out)
}

/// Lower a checked compute body.
pub fn lower_compute_module(
    p: &Prog<'_>, types: &[Ty], entry: &FnDecl, workgroup: Option<[u32; 3]>, constants: &[(&str, naga::Literal)],
) -> Res<LoweredNaga> {
    let mut l = lower::ModuleLowerer::new(p, types, &[entry])?;
    l.compute(entry, workgroup, constants)?;
    Ok(l.out)
}

/// Lower a checked `@vertex` and `@fragment` entry-point pair into one Naga module.
pub fn lower_vertex_fragment_module(p: &Prog<'_>, types: &[Ty], vs: &FnDecl, fs: &FnDecl) -> Res<LoweredNaga> {
    let mut l = lower::ModuleLowerer::new(p, types, &[vs, fs])?;
    l.vertex_fragment(vs, fs)?;
    Ok(l.out)
}

/// Lower a checked `bake_tex` declaration to a compute entry writing a storage image.
pub fn lower_bake_module(p: &Prog<'_>, types: &[Ty], decl: &BakeDecl) -> Res<LoweredNaga> {
    lower_bake(p, types, decl).map(|(_, _, out)| out)
}

/// Lower the bake together with its scheduling clock and rows per invocation.
pub fn lower_bake(p: &Prog<'_>, types: &[Ty], decl: &BakeDecl) -> Res<(crate::bake_tex::Clock, u32, LoweredNaga)> {
    let clock = crate::bake_tex::clock(p, &decl.clock)?;
    let mut l = lower::ModuleLowerer::new(p, types, &[&decl.texel])?;
    Ok((clock, l.bake(decl)?, l.out))
}

#[allow(clippy::result_large_err)]
pub fn validate_with_caps(
    module: &naga::Module,
    caps: Capabilities,
) -> Result<ModuleInfo, naga::WithSpan<ValidationError>> {
    Validator::new(ValidationFlags::all(), caps).validate(module)
}

#[allow(clippy::result_large_err)]
pub fn validate(module: &naga::Module) -> Result<ModuleInfo, naga::WithSpan<ValidationError>> {
    validate_with_caps(module, Capabilities::empty())
}

pub fn to_wgsl(module: &naga::Module, info: &ModuleInfo) -> Result<String, naga::back::wgsl::Error> {
    naga::back::wgsl::write_string(module, info, naga::back::wgsl::WriterFlags::empty())
}

fn error(at: Span, message: impl Into<String>) -> Diag {
    Diag::new(Code::E701, at, message, "use a construct supported by direct shader lowering")
}
