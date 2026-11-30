fn canopy_gap(mu:f32,lai:f32,clumping:f32)->f32 {
    return exp(-0.5*clumping*max(lai,0.0)/max(mu,0.025));
}
fn canopy_sky(w:vec3f,zenith:vec3f)->vec3f { return zenith*(1+2*saturate(w.y))/3; }
// One directional quadrature sample, weighted by dOmega/pi. Visibility is
// measured in this direction; repeated scattering is spectrally selective.
fn canopy_light_field(n:vec3f,w:vec3f,sky:vec3f,gap:f32,omega:vec3f,domega:f32)->vec3f {
    let scattered=0.16*omega+0.10*omega*omega+0.065*omega*omega*omega;
    return sky*(gap+(1-gap)*scattered)*max(0.0,dot(n,w))*domega/3.141593;
}
fn canopy_mist(ray:vec3f,incoming:vec3f,gap:f32,tau:f32,incident:vec3f)->vec3f {
    let g=0.78;
    let phase=(1-g*g)/(12.56637*pow(max(0.001,1+g*g-2*g*dot(ray,incoming)),1.5));
    return incident*gap*phase*(1-exp(-max(0.0,tau)));
}
