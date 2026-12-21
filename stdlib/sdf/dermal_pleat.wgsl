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

// Fold a finite thickness of skin back over a softer bank. u grows from
// the free edge toward the root, d is the supporting surface distance.
// In compression a normal through the lip crosses both lining and crown.
// Only the root has a broad fillet. Extension sinks the lip into the bank.
fn overlapFold(d:f32,u:f32,radius:f32,pressure:f32)->f32 {
    if radius<.00001 || d>3.6*radius || d< -radius || abs(u)>4.4*radius {return d;}
    let c=saturate(pressure);
    let v=vec2f(u,d)-radius*vec2f(1.04,mix(-.816,.216,c));
    let across=dot(v,vec2f(.8660254,-.5));
    let above=dot(v,vec2f(.5,.8660254));
    let lip=length(vec2f(.443*across,above))-.625*radius;
    let bank=1.-smoothstep(0.,1.71*radius,abs(u+.98*radius));
    let under=d-.32*radius*c*bank;
    let root=smoothstep(.37*radius,1.84*radius,u);
    // Relax the fillet with the load. A tight root on a nearly flat
    // fold leaves a hard groove across the stretched side of a joint.
    let k=radius*mix(.118+.483*(1.-c)*(1.-c),1.058,root);
    let h=max(k-abs(lip-under),0.)/k;
    let folded=min(under,lip)-.25*k*h*h;
    // Another lip may use this field as its bed. Even far above this lip
    // a hard cutoff used to put a step in the surface of the next one.
    // Leave the crown and root intact and match d at all four limits.
    let edge=max(max(d,-3.6*d),1.3*abs(u)-2.12*radius);
    return mix(folded,d,smoothstep(1.52*radius,3.6*radius,edge));
}
