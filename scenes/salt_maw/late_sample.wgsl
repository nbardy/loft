fn overburden(xz:vec2f)->vec2f {
    let t=clamp((frame.eye.w-13.)*8.,0.,320.);
    if t<=0. || {{CAPTURE}}().y<=0. || diving() || stage_settings().x<.5 {return vec2f(0);}
    let grid=patch_domain();
    let u=(xz-grid.xy)/grid.z+vec2f(31.5,23.5);
    let p=vec2i(floor(u));
    let f=fract(u);
    let a=min(319u,u32(t));
    var h=vec2f(0.);
    for(var j=0u;j<4u;j++){
        let offset=vec2i(i32(j%2u),i32(j/2u));
        let q=p+offset;
        if any(q<vec2i(0)) || any(q>=vec2i(64,48)) {continue;}
        let i=u32(q.x+64*q.y)+3072u*a;
        let w=select(1.-f,f,offset==vec2i(1));
        h+=w.x*w.y*mix(LateBed[i],LateBed[i+3072u],t-f32(a));
    }
    return bed_mix()*h;
}
