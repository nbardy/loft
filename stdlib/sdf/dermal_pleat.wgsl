// Positive distance cuts into the surface. Centre four valleys on the joint.
fn flexionPleat(x:f32,spacing:f32,depth:f32)->f32 {
    let u=x/spacing;
    let c=.5-.5*cos(6.2831853*u);
    return depth*(c*c*c*c-.22)*(1.-smoothstep(1.57,2.19,abs(u)));
}

// The roll sits just above its valley. Widen the two outside intervals
// and let the lips merge into taut skin before they cross the extensor.
fn gatheredHide(u:f32, spacing:f32, depth:f32)->f32 {
    let x=u/spacing;
    let phase=6.2831853*(x-.032*x*min(abs(x),2.));
    let valley=.5-.5*cos(phase);
    let lip=.5-.5*cos(phase-1.82);
    return depth*(valley*valley*valley-.52*lip*lip)*(1.-smoothstep(1.44,2.15,abs(x)));
}

// Single asymmetric fold. Signed distance increases towards the raised lip.
// The trough and its rolled shoulder can taper together along any authored path.
fn rolledPleat(u:f32,width:f32,depth:f32)->f32 {
    let x=u/width;
    let trench=1.-smoothstep(0.,1.,abs(x));
    let lip=1.-smoothstep(0.,1.86,abs(x-1.18));
    return depth*(trench-.76*lip);
}
