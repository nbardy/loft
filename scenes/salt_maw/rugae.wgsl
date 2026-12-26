// Shared by the moving support and the material it carries. One turn
// moves each succession through the three rows at the same azimuth.
fn tooth_phase(row:f32,number:f32,cycle:f32)->vec2f {
    let age=fract(cycle+.618033989*number+.311*sin(number*.734)+row/3.);
    let deployed=smoothstep(.041,.35,age)*(1.-smoothstep(.71,.987,age));
    return vec2f(age,deployed);
}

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
// Smoothly seat a continuous arch inside a worn rim. At a short
// cleft the exposed length takes precedence over the return width.
fn bridge_depth(a:f32,edge:f32,recess:f32,tilt:f32,bias:f32)->f32 {
    let span=rest_valves().y*(1.+bias);
    let station=1.2+span*(1.-1.81*(1.-cos(a)))-recess-tilt*sin(a);
    let d=edge-station;
    let low=min(1.32,.42*edge);
    let high=.56*edge;
    let r=min(.28,.08*edge);
    // A rounded corner with linear tails avoids transferring tiny
    // edge defects to the middle of the bridge.
    let bottom=max(d,low)+.25*pow(max(0.,r-abs(d-low)),2.)/r;
    return min(bottom,high)-.25*pow(max(0.,r-abs(bottom-high)),2.)/r;
}
fn hood_at(a:f32,s:f32,d:f32,roll:f32,settings:vec4f)->Hood {
    let q=a-roll;
    var gate=smoothstep(.49,.89,cos(q+.046));
    var wing=pow(saturate(.5+.5*cos(q+.064)),4.7);
    let length_m=max(.44,s+d);
    let arc=min(.52*length_m,settings.z*(.86+.14*cos(3.*q+.24))+.41*sin(3.*q+.37));
    var line=d-arc-.069*sin(11.*a+.6)-.15*sin(5.*a-.12*s);
    let support={{ARCH_SUPPORT}}();
    if support.x>0. {
        let spread=cos(q-.097);
        gate=mix(gate,smoothstep(.54,.83,spread),support.x);
        wing=mix(wing,pow(saturate(.5+.5*spread),1.49),support.x);
        let drop=bridge_depth(q,length_m,settings.z,support.y,support.w);
        line=mix(line,d-drop,support.x);
    }
    let fall=gate*wing*smoothstep(.2,1.32,d);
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

// Four properties of growing horn share the same support. Only the
// circumference wraps. Wrapping s would stamp the same break four times
// down the back. Use the Continuum integer mixer on all four corners.
fn horn_stock(turn:f32,row:f32,count:u32)->vec4f {
    let p=vec2f(fract(turn)*f32(count),row);
    let x=u32(p.x)%count;
    let y=bitcast<u32>(i32(floor(row)));
    let next=(x+1u)%count;
    var h=vec4u(x,next,x,next)+vec4u(y,y,y+1u,y+1u)*count+vec4u(count*0x9e3779b9u);
    h=(h^(h>>vec4u(16u)))*0x7feb352du;
    h=(h^(h>>vec4u(15u)))*0x846ca68bu;
    h^=h>>vec4u(16u);
    let f=fract(p);
    let w=f*f*(3.-2.*f);
    let lo=mix(unpack4x8unorm(h.x),unpack4x8unorm(h.y),w.x);
    let hi=mix(unpack4x8unorm(h.z),unpack4x8unorm(h.w),w.x);
    return 2.*mix(lo,hi,w.y)-1.;
}

// Metres of relief, exposed crown, phase in turns and blend into the
// neck. Geometry, Continuum and the grip forecast use the same lands.
fn screw_ridge(a:f32,s:f32)->vec4f {
    let shell={{HELIX}}();
    if shell.x<=0. || s>=-1.6 {return vec4f(0);}
    let shape={{THREAD_SHAPE}}();
    let n=round(shell.z);
    let turns=s/shell.y-n*a*.1591549431+shape.w;
    // Warp the inlet very slightly in the material chart. Never blend
    // angles or multiply the start count by the neck taper. Either
    // would leave a vertical step at the back of the animal.
    var ridge=turns+.015*sin(3.*a+.18*s)+.006*cos(7.*a-.42*s);
    let wear={{SHELL_WEAR}}();
    let turn=a*.1591549431;
    var bank=vec4f(0.);
    if wear>0. {
        bank=horn_stock(turn+.17,s/21.+.39*sin(a+.31),5u);
        // Even the 84 m thread advances. Total axial drift is bounded
        // by .015*.18 + .006*.42 + .043*3/21 < 1/84 turn per metre.
        ridge+=wear*.043*bank.x;
    }
    let d=fract(ridge+.5)-.5;
    let asym=shape.x*select(1.,-1.,d>0.);
    let flank=clamp(shell.w*(.5+.223*asym)*(1.+wear*.38*bank.y),.097,.499);
    let top=1.-smoothstep(.055,1.,abs(d)/flank);
    let groove=fract(ridge+.5+.32)-.5;
    let lip=1.-smoothstep(.01,.105+.086*shell.w,abs(groove));
    let rib=mix(top,max(.81*top,.89*lip),shape.z);
    let scar=sin(11.*a+.11*s+.52*sin(4.*a-.52*s));
    let slots=smoothstep(.12,.82,scar+.13*cos(21.*a+.46*s));
    let blade=rib*(1.-shape.y*(.87*slots+.085*(1.+cos(31.*a-.37*s))));
    let weight=(1.-smoothstep(-10.6,-1.6,s))*smoothstep(0.,.16,shell.x);
    var worn=clamp(blade,0.,1.);
    if wear>0. {
        // A high bank of horn follows the dorsal meridian in the rest
        // chart. Grow it into the windings instead of stacking two crests.
        let scute=horn_stock(turn+.021*bank.x,s/4.7+.42*sin(2.*a)+.28*bank.z,13u);
        let chip=horn_stock(turn+.0035*s+.008*scute.z,s/1.72+.27*scute.y,37u);
        let track=a-1.23+.28*bank.y+.095*scute.w;
        let back=1.-smoothstep(.004,.21,1.-cos(track));
        let stock=smoothstep(-.62,.62,bank.z+.35*scute.z);
        let keel=back*(.32+.48*stock+.28*scute.y);
        let high=rib*(.78+.48*stock);
        let joint=max(high,keel)+.27*min(high,keel);
        // Old joints open right across a raised land. Smaller losses
        // eat into the exposed margin, leaving the low bed continuous.
        let split=smoothstep(.14,.72,scute.x+.23*bank.w+.24*chip.y);
        let edge=smoothstep(.08,.74,chip.x+.34*scute.x);
        let loss=(.44+.34*shape.y)*split+.19*edge+.24*shape.y*slots;
        let raised=joint*(1.-min(.87,loss))+.053*chip.z*smoothstep(.13,.62,joint);
        worn=mix(worn,clamp(raised,0.,1.38),wear);
    }
    // Seat the root in the carapace so the dark valley has material
    // on both sides. Relief is in metres at the crest before wear.
    let radial=shell.x*(worn-.34*shell.w*(1.-.32*shape.y));
    return vec4f(radial,min(worn,1.),ridge,weight);
}
// Phase, angle, pitch and surviving relief. The surface profile,
// overhang and optical finish must all locate the same growth front.
fn growth_front(a:f32,s:f32,settings:vec4f,plating:f32,bands:vec2f)->vec4f {
    let seam=.057*sin(2.7*s+.82*sin(7.*a))+.085*cos(.77*s+4.*a)+.027*sin(13.*a-1.8*s);
    let armour=max(0.,plating);
    let shield=pow(.5+.5*cos(5.*a+.21*sin(s*.3)-.1),4.);
    let kink=armour*(.14*shield+.081*sin(3.*a+.22*s))*(1.-smoothstep(0.,10.,s));
    let bias=-2.47*cos(a+.31)+.68*sin(2.*a-.053*s)+.28*cos(3.*a+.092*s);
    let buckle=.32*sin(.29*s+1.2*sin(a))+.13*sin(.56*s+2.*a);
    let sweep=settings.w*(bias+buckle);
    let coarse=s+settings.x*seam+.37*sin(2.*a+.19*s)+.22*sin(a-.11*s)+.07*sin(5.*a+.45*s)+.29*sin(.34*s)+kink+sweep;
    let long_arc=s+.44*sin(2.*a+.081*s)-.211*sin(a+.019*s)+.134*sin(.46*s)+.093*sin(3.*a-.21*s);
    let station=mix(coarse,long_arc+.18*seam,settings.z)+bands.y*cos(a-.31);
    let u=tanh(station/8.5);
    var phase=(station+8.5*bands.x*u)/settings.y;
    var pitch=settings.y/(1.+bands.x*(1.-u*u));
    var relief=1.;
    let wear={{SHELL_WEAR}}();
    if wear>0. && s< -1.6 {
        // Integrate the change of spacing from the collar. Scaling the
        // accumulated phase there would crowd the first few plates.
        let x= -1.6-s;
        let t=min(1.,x/6.);
        let ramp=t*t*(3.-2.*t);
        let length_m=6.*t*t*t*(1.-.5*t)+max(0.,x-6.);
        let turn=a*.1591549431;
        let root=horn_stock(turn+.09,s/8.7+.31*cos(a),9u);
        let flake=horn_stock(turn+.016*root.y+.004*s,s/2.7+.27*root.z,23u);
        phase+=wear*(.41*length_m+ramp*(.68*root.x+.18*flake.y))/settings.y;
        pitch=settings.y/(1.+bands.x*(1.-u*u)-.41*wear*ramp);
        relief=mix(1.,.13+1.86*smoothstep(-.51,.65,root.w+.76*flake.x),wear*ramp);
    }
    return vec4f(phase,6.28318530718*phase+settings.x*.52,pitch,relief);
}

// Paired muscle banks sweep inward from each of the three valves.
// x is the buttress, y the shingled fringe, z the channel between them.
fn palatal_fan(q:f32,s:f32,d:f32)->vec3f {
    let u=3.*q+.25*sin(.31*s)+.061*s;
    let flank=1.-cos(u);
    let reach=smoothstep(.65,2.7,d)*(1.-smoothstep(11.,18.,d));
    let bank=exp(-4.8*(flank-.53)*(flank-.53));
    let groove=exp(-12.*flank);
    let wave=.5+.5*cos(2.37*s+2.9*flank+.31*sin(8.*q+.52*s));
    let vane=wave*wave*(.31+.69*bank);
    return reach*vec3f(bank,vane,groove);
}
