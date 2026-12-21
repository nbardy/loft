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

fn cedar_trunk(p: vec3f,ng: vec3f,fp: MaterialFootprint,controls: vec3f) -> BarkSurface {
    let state = ContinuumStatus[0];
    let cap = smoothstep(.22,.87,abs(ng.y));
    var bark: BarkSurface;
    if cap < 1. {
        var chart = continuum_bark_cylinder(p,.105);
        chart.u_per_m = .105/max(.05,length(p.xz));
        bark = continuum_bark_surface(chart,fp,state,controls);
        // Carry the axial bark up the rounded lip in the hit tangent plane.
        let radial = chart.frame_ws[2];
        let g = bark.normal/max(.02,dot(bark.normal,radial))-radial;
        bark.normal = normalize(ng+g-ng*dot(ng,g));
    }
    if cap > 0. {
        // The saw crosses the axial fibres. Uneven growth shifts the centre
        // of successive rings, leaving narrow latewood on the transverse cut.
        let q = (p.xz+vec2f(.016,-.011))*vec2f(1.,1.10);
        let age = length(q);
        let drift = bark_field(p.xz,0.,vec2f(.050,.063),state.seed ^ 0x4a2d1b55u).x;
        let phase = (age+.012*(drift-.5))/.0047;
        let annual = smoothstep(.45,.96,.5+.5*cos(6.2831853*phase));
        let keep = 1.-smoothstep(.0011,.0024,fp.width_m);
        let heart = vec3f(.139,.067,.039);
        let sap = vec3f(.227,.151,.093);
        let color = mix(heart,sap,smoothstep(.061,.109,age+.007*(drift-.5)))
            *(.91+.17*drift-.20*keep*(annual-.35));
        bark.albedo = mix(bark.albedo,color,cap);
        bark.normal = normalize(mix(bark.normal,ng,cap));
        bark.roughness = mix(bark.roughness,.79,cap);
        bark.height_m *= 1.-cap;
    }
    return bark;
}

fn specimen_material(p: vec3f,ng: vec3f,fp: MaterialFootprint,shape: u32,period: f32) -> StudioSurface {
    let ctl = {{CONTROLS}}();
    if {{PROVENANCE}}().x>.5 {
        let chart = wood_specimen_chart(p,ng,shape,period);
        let o = study_bark_texel(chart.uv,fp.width_m,u32(round(ctl.w)));
        let n = normalize(chart.frame_ws*vec3f(-o.slope*vec2f(chart.u_per_m,1),1));
        return StudioSurface(o.color,n,clamp(sqrt(sqrt(o.r4)),.04,1.),n,0.,.043);
    }
    if shape==3u && ctl.w<.5 {
        let s = cedar_trunk(p,ng,fp,ctl.xyz);
        return StudioSurface(s.albedo,s.normal,s.roughness,s.normal,0.,.043);
    }
    let chart = wood_specimen_chart(p,ng,shape,period);
    // A flat hand-lens study can recover the original residual in its
    // registered centre. Curved surfaces keep only the baked optics.
    let s = bark_cut_surface(chart,fp,ContinuumStatus[0],ctl.xyz,false,shape==0u);
    return StudioSurface(s.albedo,s.normal,s.roughness,s.normal,0.,.043);
}
fn specimen_phase(uv: vec2f) -> vec3f { return vec3f(0); }
