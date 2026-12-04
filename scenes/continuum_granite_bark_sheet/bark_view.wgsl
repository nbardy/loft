fn specimen_material(p: vec3f, ng: vec3f, fp: MaterialFootprint, shape: u32, period: f32) -> StudioSurface {
    var chart = BarkChart(p.xy,period,mat3x3f(vec3f(1,0,0),vec3f(0,1,0),vec3f(0,0,1)),1.);
    if shape == 3u { chart = continuum_bark_cylinder(p,.229); }
    if shape == 1u {
        let r = length(p.xz);
        let u = atan2(p.x,p.z)*.284;
        // A spherical display has physical parallel lengths. Supply the
        // material frame on the trunk and use the sphere as a separate study.
        let tx = select(vec3f(1,0,0),vec3f(ng.z,0,-ng.x)/max(length(ng.xz),.001),r > .00028);
        chart = BarkChart(vec2f(u,atan2(p.y,r)*.284),6.28318530718*.284,
            mat3x3f(tx,cross(ng,tx),ng),.284/max(.009,r));
    }
    let s = continuum_bark_surface(chart,fp,ContinuumStatus[0],{{CONTROLS}}());
    return StudioSurface(s.albedo,s.normal,s.roughness,s.normal,0.);
}
fn specimen_phase(uv: vec2f) -> vec3f { return vec3f(0); }
fn specimen_direct(s: StudioSurface, v: vec3f, l: vec3f) -> vec3f {
    let frame = transpose(continuum_surface_frame(s.normal));
    return continuum_fast_far_brdf(frame*v,frame*l,s.color,s.roughness,vec3f(.043))*max(0.,dot(s.normal,l));
}
