fn specimen_material(p: vec3f,ng: vec3f,fp: MaterialFootprint,shape: u32,period: f32) -> StudioSurface {
    let ctl = {{CONTROLS}}();
    if {{PROVENANCE}}().x>.5 {
        let axis = select(select(0u,1u,abs(ng.y)>abs(ng.x)),2u,abs(ng.z)>=max(abs(ng.x),abs(ng.y)));
        let b = continuum_box_basis(axis,ng);
        let o = study_granite_texel((transpose(b)*p).xy,fp.width_m,u32(round(ctl.w)));
        let grad = b*vec3f(o.slope,0);
        let n = normalize(ng - (grad-ng*dot(ng,grad)));
        return StudioSurface(o.color,n,clamp(sqrt(sqrt(o.r4)),.04,1.),n,0.,.043);
    }
    let s = continuum_granite_surface(p,ng,vec3f(0,-1,0),fp,ContinuumStatus[0],ctl.xy);
    return StudioSurface(s.albedo,s.normal,s.roughness,s.flake_normal,s.coverage,.043);
}
fn specimen_phase(uv: vec2f) -> vec3f {
    let q = vec2u(clamp(floor(uv*256.),vec2f(0),vec2f(255)));
    let t = continuum_unpack_texel(continuum_load(q.x+256u*q.y),bitcast<f32>(ContinuumStatus[0].gain_bits));
    if t.pigment_phase.a>.5 { return vec3f(0,0,1); }
    if t.second_mask.w>.5 { return vec3f(0,1,0); }
    return vec3f(1,0,0);
}
