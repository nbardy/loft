// Given a desired chord in metres and a total change of tangent in
// radians, choose length and departure angle for a linear curvature.
// The tangent turns by turn*u + 4*bias*u*(1-u) at fractional station u.
// The output angle is relative to the chord, not to the vertical.
fn fit_chord(span:f32,turn:f32,bias:f32,step_m:f32)->vec2f {
    // Symmetry pairs positive and negative Gauss nodes about the
    // middle tangent. These are weights on the unit interval per pair.
    let x=vec4f(.1834346425,.5255324099,.7966664774,.9602898565);
    let weights=vec4f(.3626837834,.3137066459,.2223810345,.1012285363);
    let projection=weights*cos(.5*turn*x);
    let swing=bias*(1.-x*x);
    let a=vec2f(dot(projection,cos(swing)),dot(projection,sin(swing)));
    let arc=span/length(a);
    // Linear transport between stations undershoots a positive
    // quadratic bow. Restore its mean area before rotating the chord.
    let h=step_m/arc;
    return vec2f(arc,-.5*turn-atan2(a.y,a.x)+(2./3.)*bias*h*h);
}
