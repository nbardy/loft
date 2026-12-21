// A descending-slope parabola y(x)=b*x-k*x*x/2 in its vertical plane.
// b is the launch slope, k=g/vx². The independent coordinate on the
// moving material is arc length, not time or horizontal distance.
fn primitive(m:f32)->f32 {
    return .5*(m*sqrt(1.+m*m)+asinh(m));
}
fn arc(x:f32,b:f32,k:f32)->f32 {
    if abs(k*x)<.0001 {return x*length(vec2f(1.,b-.5*k*x));}
    return (primitive(b)-primitive(b-k*x))/k;
}
// Return point.xy and a unit tangent.zw. Positive k, nonnegative s.
// Newton's method on the monotone primitive has derivative >= 1.
fn sample_arc(s:f32,b:f32,k:f32)->vec4f {
    let goal=primitive(b)-s*k;
    var m=sign(goal)*sqrt(2.*abs(goal));
    for(var j=0u;j<5u;j++){
        m-=(primitive(m)-goal)*inverseSqrt(1.+m*m);
    }
    let x=select((b-m)/max(k,1.e-7),s*inverseSqrt(1.+b*b),s*k<.0001);
    return vec4f(x,x*(b-.5*k*x),normalize(vec2f(1.,m)));
}
// A C1 approach below the origin. Stop turning at the specified slope.
fn entry(s:f32,b:f32,curvature:f32,limit_rad:f32)->vec4f {
    let a=atan(b);
    let d=min(-s,max(0.,limit_rad-a)/curvature);
    let angle=a+curvature*d;
    let t=vec2f(cos(angle),sin(angle));
    let rad=.5*curvature*d;
    let sinc=select(sin(rad)/max(1.e-8,rad),1.-rad*rad/6.,rad<.001);
    let p= -d*sinc*vec2f(cos(a+rad),sin(a+rad))+(s+d)*t;
    return vec4f(p,t);
}
