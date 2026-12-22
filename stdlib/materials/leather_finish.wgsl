// Satin vegetable-tanned hide. Include after continuum_leather and dfg_lut.
// Bind the same DfgLut in the study and in the object shader. The material
// owns no lighting, projection, thread, camera exposure or part numbers.
struct LeatherFinish {
    normal: vec3f,
    weights: vec3f,       // intact polished, intact dry, exposed nap
    body: vec3f,
    fibres: vec3f,
    tau: vec3f,           // one-way optical depth
    rough: vec2f,         // perceptual GGX roughness of the two intact areas
}
struct LeatherLight {
    body: vec3f,
    gloss: vec3f,
    nap: vec3f,
}
fn leather_sum(a: LeatherLight) -> vec3f { return a.body + a.gloss + a.nap; }

// History is leather_history(hints, controls). The chart stays in metres.
// A seam affects the local dye independently of the thread lying over it.
fn leather_finish(q:vec3f,n:vec3f,fp:MaterialFootprint,part:u32,hints:vec4f,
                  history:vec4f,ctl:vec4f,info:ContinuumState) -> LeatherFinish {
    let r=leather_recipe(u32(ctl.x));
    let age=smoothstep(.06,.96,ctl.z);
    let wear=vec4f(history.y,history.w,hints.zw);
    let relief=leather_relief(q,n,fp,ctl,part,wear,bitcast<f32>(info.gain_bits),
        bitcast<f32>(info.pitch0_bits),history.w);
    let tex=relief.texel;
    let mom=continuum_reconstruct_moments(tex);
    let crown=tex.pigment_phase.a;
    let valley=tex.second_mask.w;
    let w=fp.width_m;
    let dye=leather_vnoise3(q*vec3f(8.,4.9,8.))-.5;
    let pool=leather_vnoise3(q*vec3f(5.7,2.6,4.7)+3.4)-.5;
    let nap=leather_vnoise3(q*vec3f(43.,21.,51.))-.5;
    let fine=continuum_band_gain(w,64.,143.);
    let tuft=continuum_band_gain(w,143.,286.);
    // Oblique and warped so a single ring cannot cross adjacent pieces.
    let vein=leather_vnoise3(q*44.+.47*nap)-.5;
    let pores=vec3f(dot(q,vec3f(.8,.48,.36)),dot(q,vec3f(-.6,.64,.48)),
        dot(q,vec3f(0.,-.6,.8)))+vec3f(.019*dye,.013*nap+.006*vein,.017*nap);
    let tooth=(leather_vnoise3(pores*vec3f(146.,109.,117.))-.5)*fine;
    let dust=(leather_vnoise3(pores*267.+3.)-.5)*tuft;
    let fibre=(leather_vnoise3(pores*vec3f(97.,47.,113.)+vein*.6)-.5)*fine;
    let fold=(leather_vnoise3(pores.zxy*vec3f(56.,107.,61.)-vein*.93)-.5)*fine;
    let grain=.71*fibre+.5*fold+.51*tooth+.59*dust;
    let raw=saturate(history.z*(.26+.78*smoothstep(.18,.81,.41+nap*.43+.67*grain+.45*pool))
                     +relief.scuff*.83);
    let polish=saturate(history.x+.39*(crown-.48)-.38*valley+.16*nap+.19*grain-.19*hints.z);
    let weights=vec3f((1.-raw)*polish,(1.-raw)*(1.-polish),raw);
    let grease=saturate(.45*hints.z+.32*hints.w+.26*history.w+.13*pool);
    // The millimetre-scale fibres and folds are under the finish. Using
    // their full tint AND tilt on new hide made dark clouds at side light.
    // Keep follicle relief, dye pools and contact wear independent of this.
    let exposedGrain=mix(.18,.84,age);
    let stain=(1.+.37*pool+.29*dye+exposedGrain*.23*nap)*(1.-.51*grease)*(1.-.19*valley);
    let colour=(r.albedo_base+.53*tex.pigment_phase.rgb)*stain;
    let toothTint=clamp(1.+exposedGrain*(.26*grain+.15*tooth+.17*dust),.68,1.32);
    let body=saturate(colour*mix(vec3f(.90,.91,.96),vec3f(.65,.69,.75),age)*toothTint);
    let exposed=r.albedo_scuff*(.39+.14*nap+.13*grain+.12*pool)*(1.-.51*grease);
    // Displacing the oil changes both passages through the film. Leave the
    // substrate and boundary Fresnel alone when a bend opens up.
    let tau=vec3f(.07,.19,.32)*(1.-.70*history.y)*(.96+.37*pool+.28*grease);

    // Donor 1 already compresses slopes and Q. Include each unresolved
    // residual only once. Cubic value noise has variance ~.034 per axis.
    let extra=vec2f(.36*tooth+.27*fibre+.19*dust,.37*fold+.15*vein+.24*dust);
    let lost=.034*(.3394*(1.-fine*fine)+.0937*(1.-tuft*tuft));
    // Only the outer 42% of the pebble height prints through the soft
    // finish. Scale the second moment by the square of the same factor,
    // or a receding patch loses energy as steep crowns enter the mip.
    let printThrough=.42;
    let lift=.51*exposedGrain;
    let slope=printThrough*mom.mu+relief.micro+lift*extra;
    let normal=normalize(continuum_surface_frame(n)*vec3f(-slope,1.));
    let variance=printThrough*printThrough*(mom.covariance.x+mom.covariance.z)
        +relief.lost+lift*lift*lost;
    let dry=.685+.077*age+.044*valley+.026*nap;
    let wax=.503-.044*history.w+.031*age+.021*nap;
    let rough=vec2f(clamp(continuum_fold_residual_variance(wax,variance),.40,.58),
                    clamp(continuum_fold_residual_variance(dry,variance),.60,.84));
    return LeatherFinish(normal,weights,body,saturate(exposed),tau,rough);
}

// x/y are Schlick GGX at IOR 1.46 and 1.42. z is Charlie/Neubelt.
const LEATHER_F0=vec2f(.03496596,.03012089);
fn leather_reflection(s:LeatherFinish,mu:f32) -> vec3f {
    let a=dfg_lookup(DfgLut,mu,s.rough.x);
    let b=dfg_lookup(DfgLut,mu,s.rough.y);
    return saturate(vec3f(dot(a.xy,vec2f(LEATHER_F0.x,1.)),
                         dot(b.xy,vec2f(LEATHER_F0.y,1.)),.12*dfg_lookup(DfgLut,mu,.68).z));
}
// Quadratic fits to 2 integral R(x)x dx over the bounded roughness ranges
// above. These are means of the actual lobes, not a second Fresnel lobe.
fn leather_mean(s:LeatherFinish) -> vec3f {
    let a=s.rough.x-.49;
    let b=s.rough.y-.72;
    return vec3f(.04977-.0906*a+.043*a*a,.02839-.0615*b+.054*b*b,.027058);
}
fn leather_transmission(tau:vec3f,mu:f32) -> vec3f {
    return exp(-tau*inverseSqrt(1.-(1.-mu*mu)/(1.46*1.46)));
}
fn leather_body(s:LeatherFinish,passage:vec3f,transmission:vec3f) -> vec3f {
    let mean=leather_mean(s);
    let a=s.weights*passage;
    return a.x*s.body*transmission/(1.-s.body*mean.x*exp(-2.*s.tau))
         + a.y*s.body/(1.-s.body*mean.y)+a.z*s.fibres/(1.-s.fibres*mean.z);
}
// Unit directions in the shading frame. All three terms are BRDFs in
// sr^-1. Lamp, cosine and visibility belong to the caller.
fn leather_eval(s:LeatherFinish,v:vec3f,l:vec3f) -> LeatherLight {
    var dark:LeatherLight;
    if min(v.z,l.z)<=0. { return dark; }
    let passage=(1.-leather_reflection(s,v.z))*(1.-leather_reflection(s,l.z));
    let tr=leather_transmission(s.tau,v.z)*leather_transmission(s.tau,l.z);
    let h=normalize(v+l);
    let sheen=.12*(2.+1./.68)*pow(max(0.,1.-h.z*h.z),.5/.68)
        /(8.*3.14159265*(l.z+v.z-l.z*v.z));
    // Evaluate both GGX widths together. For unit vectors, |v+l|/2 is
    // v.H and l.H. Using it avoids divergent Fresnel at grazing incidence
    // when rounding dot(v,H) after swapping lamp and eye.
    let f=mix(LEATHER_F0,vec2f(1.),pow(saturate(1.-.5*length(v+l)),5.));
    let alpha=s.rough*s.rough;
    let a2=alpha*alpha;
    let d=dot(h.xy,h.xy)+a2*h.z*h.z;
    let viewRoot=sqrt(a2*dot(v.xy,v.xy)+v.z*v.z);
    let lightRoot=sqrt(a2*dot(l.xy,l.xy)+l.z*l.z);
    let ggx=f*a2/(6.28318531*d*d*(l.z*viewRoot+v.z*lightRoot));
    return LeatherLight(leather_body(s,passage,tr)/3.14159265,
        vec3f(dot(s.weights.xy,ggx)),vec3f(s.weights.z*sheen));
}
// Broad field approximation. Diffuse and nap see integrated fill, polished
// areas see the aperture in the reflected direction. 1.16 is the mean
// internal secant at this IOR, valid for the shallow stain used here.
fn leather_environment(s:LeatherFinish,nv:f32,fill:vec3f,reflected:vec3f) -> LeatherLight {
    let r=leather_reflection(s,nv);
    let escape=(1.-r)*(1.-leather_mean(s));
    let tr=leather_transmission(s.tau,nv)*exp(-1.16*s.tau);
    let a=s.weights*r;
    return LeatherLight(fill*leather_body(s,escape,tr),
        a.x*reflected+a.y*mix(reflected,fill,.73),a.z*fill);
}
