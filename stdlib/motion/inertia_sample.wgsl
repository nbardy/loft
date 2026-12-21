// Bind SpringLag as an array of SpringSample. Use at least two samples
// per track. Offsets are vectors in the target's original world space.
struct SpringSample { offset:vec4f, rate:vec4f }
fn spring_offset(track:u32,t:f32,hz:f32,count:u32)->vec3f {
    let clock=clamp(t*hz,0.,f32(count-1u));
    let j=min(count-2u,u32(clock));
    let u=clock-f32(j);
    let i=track*count+j;
    let a=SpringLag[i];
    let b=SpringLag[i+1u];
    return mix(a.offset.xyz,b.offset.xyz,u*u*(3.-2.*u))
        +(u*(1.-u)/hz)*((1.-u)*a.rate.xyz-u*b.rate.xyz);
}

// A strip with two fixed supports sharing one driving track. Each
// support transmits the motion at constant speed. The response to
// steady load is the normalised deflection of a clamped beam.
fn spring_span(track:u32,t:f32,hz:f32,count:u32,u:f32,travel_s:f32)->vec3f {
    if u<=0. || u>=1. {return vec3f(0);}
    let left=spring_offset(track,t-u*travel_s,hz,count);
    let right=spring_offset(track,t-(1.-u)*travel_s,hz,count);
    let a=4.*u*(1.-u);
    return (a*a)*mix(left,right,u);
}
