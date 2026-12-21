// Normal to a sloped support. Length, speed and acceleration are SI.
// The released end starts from rest. A critically damped stop accepts
// its incoming velocity, so even narrow shutter samples show the dent.
fn fraction(t:f32,height:f32,gravity:f32,rate:f32)->f32 {
    let duration=sqrt(2.*height/gravity);
    let dt=max(0.,t-duration);
    let free=clamp(t/duration,0.,1.);
    return free*free+2.*dt*exp(-dt*rate)/duration;
}

// End of a flexible line approaching a supporting plane. Prescribe the
// entrance tangent, then zero slope at the supported end. Return the
// derivative of signed height with respect to material length measured
// back from the entrance. The taper fades where the line disappears.
fn slope(u:f32,span:f32,entrance:f32,level:f32,
         reduction:f32,dr_du:f32,fade:f32)->f32 {
    let z=saturate(u/span);
    let gradient=level*6.*z*(1.-z)/span+entrance*(1.-4.*z+3.*z*z);
    let w=saturate(u/fade);
    return gradient-dr_du*w*w*(3.-2.*w)-reduction*6.*w*(1.-w)/fade;
}

// Changing a Cartesian height independently would lengthen the chain.
// Keep the normal component and recover the other from the unit circle.
// 'back' is the direction uphill. Return the forward tangent.
fn tangent(original:vec2f,back:vec2f,dh:f32,amount:f32)->vec2f {
    if amount<=0. {return original;}
    let n=vec2f(back.y,-back.x);
    let h=clamp(mix(-dot(n,original),dh,amount),-.995,.995);
    return -back*sqrt(1.-h*h)-n*h;
}
