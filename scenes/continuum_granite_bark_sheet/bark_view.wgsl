fn wood_specimen_chart(p: vec3f,ng: vec3f,shape: u32,period: f32) -> BarkChart {
    if shape == 0u {
        return BarkChart(p.xy,period,mat3x3f(vec3f(1,0,0),vec3f(0,1,0),ng),1.);
    }
    if shape == 3u && abs(ng.y)<.02 {
        return continuum_bark_cylinder(p,.105);
    }
    let sphere = shape==4u || (shape==1u && p.x<0.);
    if sphere && length(ng.xz)>.008 {
        let r = .105;
        let tx = normalize(vec3f(ng.z,0,-ng.x));
        return BarkChart(vec2f(atan2(ng.x,ng.z),asin(clamp(ng.y,-1.,1.)))*r,6.2831853*r,
            mat3x3f(tx,cross(ng,tx),ng),1./length(ng.xz));
    }
    // A slanted cut through the stem keeps a continuous axial grain on all six faces.
    let t = openpbr_frame(ng,vec3f(1,0,.58));
    return BarkChart(vec2f(p.x+.58*p.z,p.y-.16*p.z),0.,t,1.);
}
fn specimen_material(p: vec3f,ng: vec3f,fp: MaterialFootprint,shape: u32,period: f32) -> StudioSurface {
    let chart = wood_specimen_chart(p,ng,shape,period);
    let ctl = {{CONTROLS}}();
    if {{PROVENANCE}}().x>.5 {
        let o = study_bark_texel(chart.uv,fp.width_m,u32(round(ctl.w)));
        let n = normalize(chart.frame_ws*vec3f(-o.slope*vec2f(chart.u_per_m,1),1));
        return StudioSurface(o.color,n,clamp(sqrt(sqrt(o.r4)),.04,1.),n,0.,.043);
    }
    let s = continuum_bark_surface(chart,fp,ContinuumStatus[0],ctl.xyz);
    return StudioSurface(s.albedo,s.normal,s.roughness,s.normal,0.,.043);
}
fn specimen_phase(uv: vec2f) -> vec3f { return vec3f(0); }
