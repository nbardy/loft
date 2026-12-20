// A returning hood inside the high valve. Both shaders sample the same
// periodic rest coordinates so the blush stays on the moving fold.
struct Rugae { hood:f32, pad:f32, ridge:f32, sulcus:f32 }
fn rugae(a:f32,s:f32,depth:f32,roll:f32)->Rugae {
    let q=a-roll;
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

// The first component follows the high valve. Viewed from the portrait
// camera the second is the upright lip and the third catches the flow.
fn tongues(q:f32)->vec3f {
    let w=saturate((vec3f(1.)+2.*cos(vec3f(q,q-2.0943951,q+2.0943951)))/3.);
    return w*w;
}
struct Crescent { band:f32, ridge:f32, groove:f32, cuts:f32 }
fn crescent(a:f32,s:f32,d:f32,roll:f32)->Crescent {
    let q=a-roll;
    let band=pow(saturate(.5+.5*cos(q+.094)),9.);
    let width=pow(saturate(.5+.5*cos(3.*q+.38)),1.32);
    let top=1.14+2.26*width+.32*sin(2.*q+.8)+.074*sin(13.*a);
    let line=d-top;
    let crest=exp(-1.74*line*line);
    let groove=exp(-3.7*(line-.94)*(line-.94));
    let crease=8.46*s+2.6*sin(2.*q-.34*s)+.48*sin(17.*a+.23*s)+.42*sin(5.*a+1.4*s);
    let nib=.29*cos(34.*a+1.4*s)+.34*sin(.81*s+7.*a);
    let cuts=smoothstep(.57,.995,.5+.5*cos(crease+nib))*(.69+.3*cos(13.*a+.9*s));
    let ramp=band*smoothstep(.09,1.2,d);
    return Crescent(band,crest*ramp,groove*ramp,cuts*band);
}

// All coordinates belong to the same returned edge, including the
// compacted layer above the light. The centre of the new edge is a
// distance in metres below the lip, limited by the local free length.
struct Hood {
    back:f32, shelf:f32, edge:f32, shade:f32, pad:f32, cut:f32, seam:f32, line:f32, fall:f32
}
fn hood_at(a:f32,s:f32,d:f32,roll:f32,settings:vec4f)->Hood {
    let q=a-roll;
    let gate=smoothstep(.49,.89,cos(q+.046));
    let wing=pow(saturate(.5+.5*cos(q+.064)),4.7);
    let fall=gate*wing*smoothstep(.2,1.32,d);
    let length_m=max(.44,s+d);
    let arc=min(.52*length_m,settings.z*(.86+.14*cos(3.*q+.24))+.41*sin(3.*q+.37));
    let line=d-arc-.069*sin(11.*a+.6)-.15*sin(5.*a-.12*s);
    let crest=fall*exp(-3.96*line*line);
    let shelf=fall*exp(-.87*(line+.42)*(line+.42));
    let roof=fall*(1.-smoothstep(-.48,.85,line));
    let shade=fall*exp(-2.65*(line-.99)*(line-.99));
    let pad=fall*smoothstep(.11,1.74,line)*(1.-smoothstep(5.4,8.6,line));
    // Near the corners the short slashes shallower than an enamel
    // crown dissolve into the main furrows.
    let slope=s+.893*sin(2.*q+.29*s)+.37*cos(3.*a-.12*s)+.213*sin(4.*a+.4*s);
    let rough=.41*sin(13.*a+.83*s)+.17*cos(27.*a-.42*s);
    let phase=5.26*slope+.91*cos(.83*s+3.*a)+rough;
    let slash=.5+.5*cos(31.*a+.56*s+2.8*sin(7.*a-.71*s));
    let notch=smoothstep(.51,.994,.5+.5*cos(phase+.42*slash));
    let weight=.65+.234*sin(.82*s+7.*a)+.114*cos(9.*a-.78*s);
    let cut=pad*notch*weight;
    let seam=roof*pow(slash,5.)*smoothstep(.03,.92,.5+.5*cos(9.*a-.84*s));
    return Hood(roof,shelf,crest,shade,pad,cut,seam,line,fall);
}
