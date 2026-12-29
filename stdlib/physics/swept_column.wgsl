// Integrate motion through a closing section. One linear segment of
// a vertical column, in metres. Each endpoint carries axial clearance
// before and after the step and two signed radial misses. Negative
// axial clearance alone says nothing about *when* the material entered.
fn positive_part(a:f32,b:f32)->vec2f {
    if min(a,b)>0. {return vec2f(0.,1.);}
    if max(a,b)<=0. {return vec2f(1.,0.);}
    let cut=saturate(a/(a-b));
    return select(vec2f(cut,1.),vec2f(0.,cut),a>0.);
}
// Output integrals of 1, height and crossing time fraction. The old
// unsupported interval is air. The edge is a box-filtered half-plane.
fn swept_slice(a:vec4f,b:vec4f,base:f32,width:f32,void_edge:vec2f,footprint:f32)->vec3f {
    let before=positive_part(a.x,b.x);
    let behind=positive_part(-a.y,-b.y);
    let lo=max(before.x,behind.x);
    let hi=min(before.y,behind.y);
    if hi<=lo {return vec3f(0.);}
    let p=mix(a,b,.5*(lo+hi));
    let tau=saturate(p.x/max(1e-7,p.x-p.y));
    let weight=saturate(.5-mix(p.z,p.w,tau)/footprint);
    let u=base+width*lo;
    let v=base+width*hi;
    // Integrate solid remnants directly. Subtracting the moments
    // of two almost coincident intervals sent empty cuts below bed.
    let lower=clamp(void_edge.x,u,v)-u;
    let upper=v-clamp(void_edge.y,u,v);
    let take=lower+upper;
    let moment=.5*(lower*(2.*u+lower)+upper*(2.*v-upper));
    return weight*vec3f(take,moment,tau*take);
}
