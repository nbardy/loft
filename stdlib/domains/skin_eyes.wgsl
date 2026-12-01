// Integral of 2*pi*r*Burley's normalized profile from radius to infinity.
// The RGB mean free paths are in the ratio 4 : 1.8 : 1.
fn skin_diffusion_tail(radius_m:f32, blue_m:f32)->vec3f {
    let x=max(radius_m,0.)/(max(blue_m,1e-9)*vec3f(4.,1.8,1.));
    return .25*exp(-x)+.75*exp(-x/3.);
}
fn skin_specular(v:vec3f,l:vec3f,roughness:f32)->vec3f {
    let r=clamp(roughness,.15,.85);
    let a=vec2f(r*r);
    let f0=vec3f(.028);
    let broad=eval_multiscatter_ggx(v,l,a,f0,vec3f(1));
    let wet=eval_multiscatter_ggx(v,l,max(.18*a,vec2f(.012)),f0,vec3f(1));
    return mix(broad,wet,.13);
}
fn corneal_offset(v:vec3f,n:vec3f,depth:f32)->vec2f {
    let t=refract(-v,n,1./1.376);
    return t.xy*(depth/max(-t.z,1e-4));
}
// Zeltner LTC directional albedo for an approximately uniform environment.
fn peach_fuzz(nv:f32,roughness:f32,coverage:f32)->f32 {
    return saturate(coverage)*op_zeltner_albedo(saturate(nv),clamp(roughness,.05,1.));
}
