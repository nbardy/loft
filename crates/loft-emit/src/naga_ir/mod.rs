//! Direct emission from checked Loft types and syntax to Naga.
mod bsdf;
mod builder;
mod lower;
mod types;

pub use bsdf::{MaterialLobe, lower_bsdf_module};
pub use builder::SpanTable;

use loft_check::Prog;
use loft_ir::{Code, Diag, Res, Span};
use loft_parse::ast::{FnDecl, Ty};
use naga::valid::{Capabilities, ModuleInfo, ValidationError, ValidationFlags, Validator};

#[derive(Debug)]
pub struct LoweredNaga {
    pub module: naga::Module,
    pub spans: SpanTable,
}

/// Lower the roots and their transitive callees from a checked program.
pub fn lower_fn_module(p: &Prog<'_>, types: &[Ty], roots: &[&FnDecl]) -> Res<LoweredNaga> {
    let mut lower = lower::ModuleLowerer::new(p, types);
    for f in roots {
        lower.function(f)?;
    }
    Ok(lower.out)
}

/// Lower a checked compute body. Supply a workgroup size for a legacy kernel,
/// or use the entry's checked `@compute(x, y, z)` attribute.
/// Non-table parameters receive named, already evaluated scalar arguments.
pub fn lower_compute_module(
    p: &Prog<'_>, types: &[Ty], entry: &FnDecl, workgroup: Option<[u32; 3]>,
    constants: &[(&str, naga::Literal)],
) -> Res<LoweredNaga> {
    let mut lower = lower::ModuleLowerer::new(p, types);
    lower.compute(entry, workgroup, constants)?;
    Ok(lower.out)
}

#[allow(clippy::result_large_err)]
pub fn validate(module: &naga::Module) -> Result<ModuleInfo, naga::WithSpan<ValidationError>> {
    Validator::new(ValidationFlags::all(), Capabilities::empty()).validate(module)
}

pub fn to_wgsl(module: &naga::Module, info: &ModuleInfo) -> Result<String, naga::back::wgsl::Error> {
    naga::back::wgsl::write_string(module, info, naga::back::wgsl::WriterFlags::empty())
}

fn error(at: Span, message: impl Into<String>) -> Diag {
    Diag::new(Code::E701, at, message, "use a construct supported by direct shader lowering")
}
