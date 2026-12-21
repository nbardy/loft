// A moving cross section of the wake. One PCG permutation supplies three
// signed ten-bit components per knot. The row can be negative before launch.
fn fibre_knot(i:i32,j:i32)->vec3f {
    let k=u32(i)*747796405u+bitcast<u32>(j)*2891336453u+277803737u;
    let v=((k>>((k>>28u)+4u))^k)*277803737u;
    let h=(v>>22u)^v;
    return vec3f(vec3u(h,h>>10u,h>>20u)&vec3u(1023u))*(2./1023.)-vec3f(1);
}

// Interpolate adjacent fibres around the rim. Wrap the knot index as
// well as the sample position so the last interval ends on the first.
fn fibre_row(x:f32,j:i32,n:i32)->vec3f {
    let i=i32(floor(x));
    let u=fract(x);
    return mix(fibre_knot(i%n,j),fibre_knot((i+1)%n,j),u*u*(3.-2.*u));
}

fn fibre_path(turn:f32,s:f32,n:i32)->vec3f {
    let x=fract(turn)*f32(n);
    let j=i32(floor(s));
    let u=fract(s);
    let a=fibre_row(x,j-1,n);
    let b=fibre_row(x,j,n);
    let c=fibre_row(x,j+1,n);
    // Integrate the linearly varying transverse velocity from b-a to
    // c-b. Differences telescope, so a long fibre cannot drift off the cone.
    return .5*(a+b)+u*(b-a)+(.5*u*u)*(c-2.*b+a);
}

fn fibre_sheet(turn:f32,h:f32,n:i32)->vec3f {
    let x=fract(turn)*f32(n);
    let j=i32(floor(h));
    let u=fract(h);
    return mix(fibre_row(x,j,n),fibre_row(x,j+1,n),u*u*(3.-2.*u));
}

fn fibre_wake(p:vec3f,t:f32)->vec4f {
    let r=length(p.xy);
    let axis=select(p.xy,vec2f(1,0),r<.00001);
    let normal=axis/max(r,.00001);
    let tangent=vec2f(-normal.y,normal.x);
    let turn=atan2(axis.y,axis.x)*.1591549431;
    let visible=smoothstep(.00001,.24,r);
    let z=clamp(p.z,0.,7.);
    let sigma=.24+.075*z;
    let h=(r-1.-.43*z)/sigma;
    let s=p.z-1.4*t;

    // Slip across the thickness of the sheet. Neighbouring filaments
    // bend together but the outer face lags as the curtain spreads.
    let sweep=fibre_path(turn+.013*h, .91*s+.19*h,11);
    let eddy=fibre_path(turn-.009*h+.057*sweep.y,2.24*s+.34*h+31.7,23);
    let drift=(.76*sweep+.24*eddy)*((.125+.059*z)*visible);
    let q=p-vec3f(normal*drift.x+tangent*drift.y,.37*drift.z);

    // Paint the inlet in turn and in local shell widths. Holding turn
    // fixed fans the strands out with radius, without imposing a spin.
    let a=turn-.1591549431*drift.y/max(.24,r);
    let depth=(length(q.xy)-1.-.43*q.z)/sigma;
    let cloud=fibre_sheet(a+.016*depth,.76*s+.14*depth+67.2,13);
    let cord=fibre_sheet(a+.018*cloud.y,1.32*depth+.52*cloud.z+107.3,39);
    let lint=fibre_sheet(a+.009*cord.y,2.91*depth+.67*cord.z+173.6,89);
    let ink=.77*cloud.x+.65*cord.x+.36*lint.x;
    let density=.08+2.62*smoothstep(-.39,.81,ink);
    return vec4f(q,mix(1.,density,visible));
}
