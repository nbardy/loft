// A returning hood inside the high valve. Both shaders sample the same
// periodic rest coordinates so the blush stays on the moving fold.
struct Rugae { hood:f32, pad:f32, ridge:f32, sulcus:f32 }
fn rugae(a:f32,s:f32,depth:f32)->Rugae {
    let q=a-valve_settings().z;
    let dome=pow(saturate(.5+.5*cos(q+.09)),11.);
    let line=depth-(2.04+1.23*sin(q+.38)+.18*sin(6.*a+.56));
    let hood=dome*(exp(-2.13*line*line)+.43*exp(-11.*(line-.62)*(line-.62)));
    let valley=sin(1.5*q+.072*sin(.61*s)+.015*s);
    let pad=exp(-1.9*valley*valley-.042*(s-4.)*(s-4.));
    let f=.88*sin(4.*a+.27*s)+.46*sin(11.*a+.31*s)+.24*sin(6.*a-1.2*s);
    let phase=4.36*s+1.9*cos(2.*a-.39*s)+f+.61*sin(.52*s+.7);
    let ligament=sin(23.*a+.48*s+1.26*sin(6.*a-.3*s));
    let ridge=.5+.5*cos(phase+.31*sin(phase)+.22*ligament);
    let sulcus=smoothstep(.63,.99,.5-.5*cos(phase-.28+ligament*.63))*(.57+.43*ligament);
    return Rugae(hood,pad,ridge,sulcus);
}
fn scar(a:f32,s:f32)->f32 {
    let u=a+.011*s;
    let seam=exp(-93.*(1.-cos(u+2.29)))+.62*exp(-157.*(1.-cos(u-.12)))
        +.49*exp(-173.*(1.-cos(u-2.07)));
    let nick=pow(saturate(.5+.5*sin(13.*u-.14*s+1.51*sin(4.*u))),10.);
    return seam*(.81+.24*sin(39.*u+.55*s))+.51*nick;
}
