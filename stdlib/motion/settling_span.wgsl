// Normal to a sloped support. Length, speed and acceleration are SI.
// The released end starts from rest. A critically damped stop accepts
// its incoming velocity, so even narrow shutter samples show the dent.
fn fraction(t:f32,height:f32,gravity:f32,rate:f32)->f32 {
    let duration=sqrt(2.*height/gravity);
    let dt=max(0.,t-duration);
    let free=clamp(t/duration,0.,1.);
    return free*free+2.*dt*exp(-dt*rate)/duration;
}

// Throw from a bonded toe to a bank of fixed height. A downstream
// pressure relief at the tapered end approaches a horizontal tangent
// at u=0. The two derivatives are with respect to arc length measured
// backwards from the fixed end. They must agree with the height law.
fn height(u:f32,span:f32,entrance:f32,level:f32,
          reduction:f32,fade:f32)->f32 {
    let x=saturate(u/span);
    let z=max(0.,u)/fade;
    return level*x*x*(3.-2.*x)+entrance*span*x*(1.-x)*(1.-x)
        -reduction*(1.-(1.+z)*exp(-z));
}
fn slope(u:f32,span:f32,entrance:f32,level:f32,
         reduction:f32,dr_du:f32,fade:f32)->f32 {
    let x=saturate(u/span);
    let z=max(0.,u)/fade;
    let gradient=level*6.*x*(1.-x)/span+entrance*(1.-4.*x+3.*x*x);
    return gradient-dr_du*(1.-(1.+z)*exp(-z))-reduction*z*exp(-z)/fade;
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
