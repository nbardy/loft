// Seekable walk in a body-following frame. Travel is toward -X. During
// stance dx/dcycle = stride, cancelling the advancing root exactly.
// Quintic recovery matches velocity and acceleration at release and strike.
// Returns fore-aft displacement, sole rise, normalized swing envelope.
fn stanceSwing(cycle:f32,swingFraction:f32,stride:f32,rise:f32)->vec3f {
    let t=fract(cycle);
    let u=saturate(t/swingFraction);
    let recovery=u*u*u*(10.+u*(6.*u-15.));
    let lift=16.*u*u*(1.-u)*(1.-u);
    return vec3f(stride*(t+.5*(1.-swingFraction)-recovery),rise*lift,lift);
}

// Signed compression of a material strip measured on the current chart.
// The inverse differential maps a unit current tangent to its rest length.
// Positive values indicate shortening. Second component is thickness gain
// from inverse area for an incompressible lamina.
fn stripStrain(jt:vec3f,jb:vec3f)->vec2f {
    return vec2f(1.-inverseSqrt(max(dot(jt,jt),1.e-6)),length(cross(jt,jb))-1.);
}
