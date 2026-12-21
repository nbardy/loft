// Coverage of a repeating stripe centred at phase 1/2. Slopes are cycles
// per pixel along the two image axes. All lengths below are in cycles.
fn screen_cdf(x:f32,a:f32,b:f32)->f32 {
    let c=abs(x);
    let edge=max(0.,.5*(a+b)-c);
    let wing=.5-.5*(edge/a)*(edge/max(b,1.e-12));
    return .5+sign(x)*select(wing,c/a,c<=.5*(a-b));
}
fn screen_integral(t:f32,w:f32)->f32 {
    let u=fract(t);
    return clamp(u-.5+.5*w,0.,w)-w*u;
}
fn screen_second(t:f32,w:f32)->f32 {
    let u=fract(t);
    let lo=max(0.,u-.5+.5*w);
    let hi=max(0.,u-.5-.5*w);
    return .5*(lo*lo-hi*hi-w*u*u);
}
fn line_screen(phase:f32,slope:vec2f,ink:f32)->f32 {
    let w=saturate(ink);
    let p=fract(phase);
    let r=abs(slope);
    let a=max(1.e-7,max(r.x,r.y));
    let b=min(r.x,r.y);
    if a<.5 {
        // The large-footprint second difference would lose most of
        // its digits here. At most one other stripe reaches the pixel.
        let d=abs(p-.5);
        let v=screen_cdf(.5*w-d,a,b)-screen_cdf(-.5*w-d,a,b);
        return saturate(v+screen_cdf(.5*w-1.+d,a,b));
    }
    if b<.0004 {
        return saturate(w+(screen_integral(p+.5*a,w)-screen_integral(p-.5*a,w))/a);
    }
    let far_corner=.5*(a+b);
    let near_corner=.5*(a-b);
    let long_axis=screen_second(p+far_corner,w)+screen_second(p-far_corner,w);
    let short_axis=screen_second(p+near_corner,w)+screen_second(p-near_corner,w);
    return saturate(w+(long_axis-short_axis)/(a*b));
}
