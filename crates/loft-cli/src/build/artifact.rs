//! Supply the CLI camera templates to the compiler's portable bundle lowering.
use loft_ir::Bundle;
use loft_passes::{BuildTarget, Compiled, bundle::{self, Prepared}, program::Program};

pub fn lower(program: &Program, compiled: &Compiled) -> Result<Bundle, String> {
    Ok(prepare(program, compiled, (1280, 800))?.bundle)
}

pub fn prepare(program: &Program, compiled: &Compiled, size: (u32, u32)) -> Result<Prepared, String> {
    prepare_with_target(program, compiled, size, BuildTarget::Portable, false)
}

pub fn prepare_with_target(
    program: &Program,
    compiled: &Compiled,
    size: (u32, u32),
    target: BuildTarget,
    det_only: bool,
) -> Result<Prepared, String> {
    let params = bundle::parameters(program, compiled)?;
    let opts = bundle::Options { target, det_only, ..Default::default() };
    bundle::lower_program(program, params, size, opts, |sun, alternate| {
        let alternate =
            alternate.map(|(lo, hi, side)| crate::native::sun_camera(program.sun, lo, hi, side));
        crate::native::frame_bytes(program.camera, program.sun, size, 0., sun, alternate)
    })
}
