fn specimen_material(p: vec3f,ng: vec3f,fp: MaterialFootprint,shape: u32,period: f32) -> StudioSurface {
    let ctl = {{CONTROLS}}();
    let s = continuum_obsidian(p+glass_anchor(u32(ctl.x)),ng,fp,ctl);
    return StudioSurface(s.albedo,s.normal,s.roughness,s.normal,0.,OBSIDIAN_F0);
}
fn specimen_phase(uv: vec2f) -> vec3f { return vec3f(0); }
