// The compact profile 15/16 (1-x²)² on [-1,1] has variance 1/7.
// Average along the projected secant. Integrate about the midpoint
// of the clipped interval to retain precision at tiny shutter widths.
fn shutter_weight(xy:vec2f,half_length:f32)->f32 {
    let y=max(0.,1.-xy.y*xy.y);
    let x=abs(xy.x);
    let scale=.87890625*y*y;
    if half_length<.001 {
        let central=max(0.,1.-x*x);
        return scale*central*central;
    }
    let lo=max(-1.,x-half_length);
    let hi=min(1.,x+half_length);
    let m=.5*(lo+hi);
    let h=.5*max(0.,hi-lo);
    let w=1.-m*m;
    let value=w*w+h*h*(2.*m*m-.6666666667+.2*h*h);
    return scale*max(0.,value)*h/half_length;
}
