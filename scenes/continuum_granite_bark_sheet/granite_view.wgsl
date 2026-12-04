fn specimen_material(p: vec3f, ng: vec3f, fp: MaterialFootprint, shape: u32, period: f32) -> StudioSurface {
    let s = continuum_granite_surface(p,ng,vec3f(0,-1,0),fp,ContinuumStatus[0],{{CONTROLS}}().xy);
    return StudioSurface(s.albedo,s.normal,s.roughness,s.flake_normal,s.coverage);
}
fn specimen_phase(uv: vec2f) -> vec3f {
    let q = vec2u(clamp(floor(uv*256.),vec2f(0),vec2f(255)));
    let t = continuum_unpack_texel(continuum_load(q.x+256u*q.y),bitcast<f32>(ContinuumStatus[0].gain_bits));
    if t.pigment_phase.a>.5 { return vec3f(0,0,1); }
    if t.second_mask.w>.5 { return vec3f(0,1,0); }
    return vec3f(1,0,0);
}
fn specimen_direct(s: StudioSurface, v: vec3f, l: vec3f) -> vec3f {
    return continuum_granite_direct(GraniteSurface(s.color,s.normal,s.roughness,s.flake_normal,s.flake_coverage,0.),v,l);
}
