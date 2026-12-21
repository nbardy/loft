// Dissipated fraction of the initial energy of a critically damped
// oscillator driven by one impulse. With x=v0*t*exp(-w*t), the sum
// of kinetic and elastic energy is E0*exp(-2u)*(1-2u+2u²), u=w*t.
fn spent(seconds:f32,rate:f32)->f32 {
    let u=max(0.,seconds*rate);
    return 1.-exp(-2.*u)*(1.-2.*u+2.*u*u);
}
fn impulse_volume(mass:f32,speed:f32,density:f32,eject_mps:f32,share:f32)->f32 {
    let ratio=speed/max(.01,eject_mps);
    return mass*ratio*ratio*saturate(share)/max(.01,density);
}
