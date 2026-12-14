// Rest-space fibre bundles. Feed transverse coordinates in xz and length in y.
// Requires value3 and hair_marschner. Return pigment variation and cross slope.
fn coat_band(p:vec3f, pitch:f32, spacing:f32, aspect:f32)->vec2f {
    let coverage=1.-smoothstep(.42,1.16,pitch/spacing);
    if coverage<=0. {return vec2f(0);}
    let q=p*vec3f(1.,1./aspect,1.)/spacing;
    let grain=grain3(q);
    return coverage*vec2f(2.*grain-1.,grain3(q+vec3f(.56,0,.31))-grain);
}
fn coat_fibers(p:vec3f,pitch:f32,aspect:f32)->vec2f {
    let wave=grain3(p*vec3f(77.,42.,79.))-.5;
    let q=p+wave*vec3f(.0022,0,.0017);
    return .38*coat_band(q,pitch,.006,aspect*.6)
          +.62*coat_band(q,pitch,.0022,aspect)
          +.77*coat_band(q,pitch,.00091,aspect*1.4)
          +.55*coat_band(q,pitch,.00048,aspect*1.9);
}
fn coat_scatter(color:vec3f,flow:vec3f,v:vec3f,l:vec3f)->vec3f {
    let h=HairParams(hair_sigma_from_reflectance(color,.49),.46,.49,1.55,.042,.23);
    // Cancel the projected cosine denominator of the single-fibre BSDF.
    let t=normalize(flow);
    let n=v-t*dot(t,v);
    let cosine=abs(dot(n,l))/max(.0001,length(n));
    return min(vec3f(.6),hair_eval_world(h,t,v,l)*cosine);
}
