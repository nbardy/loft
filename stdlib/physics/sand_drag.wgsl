// A grain locked into a ballistic clod keeps its carrier speed at
// separation. release = (age in seconds, relaxation time in seconds).
// A zero relaxation time leaves the carrier intact for the whole flight.
fn sand_flight(p:vec3f,v:vec3f,age:f32,wind:vec3f,release:vec2f)->vec3f {
    if release.y<=0. || age<=release.x {
        return ballistic_grain(p,v,age)+wind*wind_time(age);
    }
    let b=release.x;
    let tau=release.y;
    let s=age-b;
    let start=ballistic_grain(p,v,b)+wind*wind_time(b);
    let inherited=v+wind*(1.-exp(-b/1.6))-vec3f(0,9.81*b,0);
    let terminal=wind-vec3f(0,9.81*tau,0);
    // Use the local expansion for nearly coincident shutter samples.
    // 1-exp(-x) rounds to zero long before a small displacement does.
    let x=s/tau;
    let interval=select(tau*(1.-exp(-x)),s*(1.-x*(.5-x/6.)),x<.003);
    return start+terminal*s+(inherited-terminal)*interval;
}
