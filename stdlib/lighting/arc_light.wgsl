// A uniform emitter on a great circle. Resolve the unit surface normal
// along the centre direction and a perpendicular tangent on that circle.
// The radius on the unit sphere is in radians, 0 < half_angle < pi/2.
// 'mean' is the positive projected cosine averaged over the whole arc.
struct ArcLight {
    axis:vec2f,
    begin:f32,
    span:f32,
    mean:f32,
}
fn arc_light(normal:vec2f,half_angle:f32)->ArcLight {
    let h=half_angle;
    let r=length(normal);
    let s=sin(h);
    let c=cos(h);
    let a=normal.x;
    let b=normal.y;
    let first=a*c-abs(b)*s;
    let last=a*c+abs(b)*s;
    if last<=0. || r<1.e-12 {return ArcLight(vec2f(1.,0.),0.,0.,0.);}
    // F(u) = a sin u - b cos u. Inside the bright part F is
    // monotone. F/r spans an interval in the sine of the local angle.
    if first>=0. {
        return ArcLight(normal/r,(-a*s-b*c)/r,2.*a*s/r,a*s/h);
    }
    // Only one end is lit. At the terminator, F/r reaches -1 or 1.
    // Subtracting two almost equal end values loses a grazing source.
    let m=abs(b)*c-a*s;
    let flux=select(r-m,last*last/max(1.e-12,r+m),m>0.);
    let span=flux/r;
    return ArcLight(normal/r,select(1.-span,-1.,b>0.),span,flux/(2.*h));
}
// A fraction of the total incident flux, with 0 < t < 1. The result
// gives the coefficients of the centre and tangent for a shadow ray.
fn arc_sample(q:ArcLight,t:f32)->vec2f {
    let s=clamp(q.begin+t*q.span,-1.,1.);
    let c=sqrt(max(0.,1.-s*s));
    return q.axis*c+vec2f(-q.axis.y,q.axis.x)*s;
}
