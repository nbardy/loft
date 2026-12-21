{{STRATUS}}
fn high_beam(p:vec3f)->f32 {
    return stratus_beam(p,key(),{{DECK}}(),{{DRIFT}}(frame.eye.w));
}
