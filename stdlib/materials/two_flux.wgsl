// Finite Kubelka–Munk layer, thickness in metres and the two positive
// transport coefficients in 1/m. Includes light arriving from the back.
struct DiffuseLayer { reflectance:vec3f, transmittance:vec3f }
fn two_flux(absorption:vec3f,scattering:vec3f,thickness:f32)->DiffuseLayer {
    let a=max(vec3f(0.),absorption);
    let b=max(vec3f(0.),scattering);
    let d=max(0.,thickness);
    let q=sqrt(a*(a+2.*b));
    let x=q*d;
    let e=exp(-x);
    // Scale both hyperbolic functions by exp(-x) before dividing.
    // Near zero the series also gives d for a conservative scatterer.
    let u=select(d*(1.-x+(2./3.)*x*x),.5*(1.-e*e)/max(q,vec3f(1.e-20)),x>vec3f(.001));
    let den=.5*(1.+e*e)+(a+b)*u;
    return DiffuseLayer(b*u/den,e/den);
}

// Add one symmetric cover to a stack viewed from above. The result
// describes the front face only. Reverse the order of the individual
// layers to find the reflection seen by a source behind the stack.
fn two_flux_over(cover:DiffuseLayer,base:DiffuseLayer)->DiffuseLayer {
    let escape=1.-cover.reflectance*base.reflectance;
    // A pair of perfect reflectors admits no returning flux.
    let gain=cover.transmittance/max(escape,vec3f(1.e-20));
    return DiffuseLayer(cover.reflectance+cover.transmittance*base.reflectance*gain,
                        base.transmittance*gain);
}
