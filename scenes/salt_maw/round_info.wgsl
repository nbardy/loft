// Loft binds one 32-byte dynamic uniform for every trip around repeat.
// The live count invalidates only the first run after a model change.
struct StepUniform {
    iter:u32, count:u32, parity:u32, t_norm:f32,
    inv_count:f32, pad0:u32, pad1:u32, pad2:u32,
}
@group(0) @binding(3) var<uniform> step_u:StepUniform;
fn update_bank()->bool {
    return FlightStamp[9].x>.5 && f32(step_u.iter)<FlightStamp[23].y;
}
