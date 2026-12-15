//! Supply the CLI camera templates to the compiler's portable bundle lowering.
use loft_ir::Bundle;
use loft_passes::{Compiled, bundle::{self, Prepared}, program::Program};

pub fn lower(program: &Program, compiled: &Compiled) -> Result<Bundle, String> {
    Ok(prepare(program, compiled, (1280, 800))?.bundle)
}

pub fn prepare(program: &Program, compiled: &Compiled, size: (u32, u32)) -> Result<Prepared, String> {
    let params = bundle::parameters(program, compiled)?;
    bundle::lower_program(program, params, size, Default::default(), |sun, alternate| {
        let alternate =
            alternate.map(|(lo, hi, side)| crate::native::sun_camera(program.sun, lo, hi, side));
        crate::native::frame_bytes(program.camera, program.sun, size, 0., sun, alternate)
    })
}
