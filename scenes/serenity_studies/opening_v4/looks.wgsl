// Five ember looks for the study. Each handler draws one coal from its
// sprite state: heat (sqrt glow, flutters), the age of its own flash, its
// life, the age of its last glass strike and its screen velocity. Every
// detail is drawn in units of the sprite radius r with a one-pixel edge, and
// fades to the mean of that detail below about four pixels (no shimmer).
struct Ember {
    d:vec2f,      // pixel offset from the coal, y down
    r:f32,        // look radius in pixels
    heat:f32,     // sqrt(glow), about 0..1
    glow:f32,
    flash:f32,    // seconds since its own clock flash
    life:f32,     // seconds since birth
    strike:f32,   // seconds since it last struck the glass (1 if never)
    seed:f32,
    t:f32,        // film seconds
    axis:vec2f,   // slowly turning identity axis
    vel:vec2f,    // screen velocity, pixels per second
    inside:f32,   // 1 in the chamber, 0 for the exterior trail
}

// (world size gain, largest radius in 520-line pixels, quad reach in radii,
// streak shutter in seconds). Look 0 is the original and is never drawn here.
fn lookShape(look:u32)->vec4f {
    switch look {
        case 0u: {return vec4f(1.,4.8,5.,0.);}
        case 1u: {return vec4f(1.9,10.,3.2,0.);}     // char flake
        case 2u: {return vec4f(1.7,8.,9.,.045);}     // spitting spark
        case 3u: {return vec4f(2.1,10.,6.5,0.);}      // burning filament
        case 4u: {return vec4f(1.7,9.,3.,.012);}     // cracked droplet
        case 5u: {return vec4f(1.4,7.,6.,0.);}       // smoky coal
        case 6u: {return vec4f(1.7,9.,12.,.045);}    // comet: the wake reaches 3 sigma past the tail
        case 7u: {return vec4f(1.7,9.,9.,.045);}     // life cycle: bead, spit, smoke in turn
        case 8u: {return vec4f(1.6,8.5,9.,.045);}    // mixed swarm: one of the three by id
        case 9u: {return vec4f(1.7,9.,11.,.045);}    // comet, small move
        case 10u: {return vec4f(1.7,9.,12.,.045);}   // comet, bold
        case 11u: {return vec4f(1.7,9.,9.,.045);}    // lifecycle, small move
        case 12u: {return vec4f(1.7,9.,9.,.045);}    // lifecycle, bold
        case 13u: {return vec4f(1.8,10.,9.,.045);}   // smolder: burn front
        case 14u: {return vec4f(1.8,10.,9.,.045);}   // smolder: veined char
        case 15u: {return vec4f(1.8,10.,9.,.045);}   // smolder: ash crust
        case 16u: {return vec4f(1.8,10.,9.,.045);}   // smolder: tumbling lump
        case 17u: {return vec4f(1.8,10.,11.,.045);}  // smolder comet
        case 18u: {return vec4f(1.7,9.,8.,.03);}     // fizzle (one-flash red-hot burn)
        default: {return vec4f(1.,4.8,5.,0.);}
    }
}

// One thin dispatcher. An unknown look draws loud magenta, never a default.
fn lookColor(look:u32,e:Ember)->vec3f {
    switch look {
        case 1u: {return flake(e);}
        case 2u: {return spitter(e);}
        case 3u: {return filament(e);}
        case 4u: {return droplet(e);}
        case 5u: {return smoky(e);}
        case 6u: {return comet(e);}
        case 7u: {return lifecycle(e);}
        case 8u: {return mixed(e);}
        case 9u: {return cometTuned(e,vec4f(.8,.04,.3,.6),vec4f(.45,.8,.15,0.));}
        case 10u: {return cometTuned(e,vec4f(1.05,.07,.15,.2),vec4f(.3,1.,0.,1.));}
        case 11u: {return lifecycleTuned(e,vec4f(.8,.55,.9,0.));}
        case 12u: {return lifecycleTuned(e,vec4f(.8,.25,.55,.7));}
        case 13u: {return burnFront(e);}
        case 14u: {return veinedChar(e);}
        case 15u: {return ashCrust(e);}
        case 16u: {return tumblingLump(e);}
        case 17u: {return smolderComet(e);}
        case 18u: {return fizzleEmber(e);}
        default: {return vec3f(4.,0.,4.)*step(length(e.d),e.r);}
    }
}

// Incandescence: red grows with temperature, gold with its square, white
// with its cube, like the original coal.
fn fire(x:f32)->vec3f {
    let k=max(0.,x);
    return vec3f(1.15*k,.62*k*k,.2*k*k*k);
}
fn rotate2(d:vec2f,a:vec2f)->vec2f {return vec2f(dot(d,a),dot(d,vec2f(-a.y,a.x)));}
fn hash1(x:f32)->f32 {return fract(sin(x*127.1+311.7)*43758.5453);}
fn noise2(p:vec2f)->f32 {
    let i=floor(p);
    let f=p-i;
    let u=f*f*(3.-2.*f);
    let a=hash1(i.x+57.*i.y);
    let b=hash1(i.x+1.+57.*i.y);
    let c=hash1(i.x+57.*(i.y+1.));
    let d=hash1(i.x+1.+57.*(i.y+1.));
    return mix(mix(a,b,u.x),mix(c,d,u.x),u.y);
}
// Recent flash and strike kicks, 1 at the event and 0 after.
fn flashKick(e:Ember)->f32 {return exp(-6.*e.flash);}
fn strikeKick(e:Ember)->f32 {let s=saturate(1.-2.*e.strike); return s*s;}
// Below four pixels the structure averages out.
fn detail(e:Ember)->f32 {return smoothstep(2.2,5.,e.r);}
fn segment(p:vec2f,a:vec2f,b:vec2f)->vec2f {
    let ab=b-a;
    let h=saturate(dot(p-a,ab)/max(dot(ab,ab),1.e-6));
    return vec2f(length(p-a-ab*h),h);
}

// 1. Char flake: a thin irregular plate tumbling about its own axis. Only
// its broken edge glows; the face is a dark crust lit by veins, which the
// clock flash ignites across the whole face. Edge-on, the rim concentrates.
fn flake(e:Ember)->vec3f {
    let s=e.seed;
    let theta=6.2832*s+(1.6+2.6*fract(7.13*s))*e.t;
    let fore=max(.14,abs(cos(theta)));
    var q=rotate2(e.d/e.r,e.axis);
    q.y/=fore;
    let len=length(q);
    let phi=atan2(q.y,q.x);
    let rho=1.+.22*sin(3.*phi+6.28*s)+.12*sin(5.*phi+17.*s)+.06*sin(9.*phi+3.*s);
    let sd=len-rho;
    // Distance in pixels, shortened along the foreshortened direction.
    let px=sd*e.r*mix(fore,1.,abs(q.x)/max(len,1.e-4));
    let cover=saturate(.5-px);
    let lod=detail(e);
    let fk=flashKick(e);
    let sk=strikeKick(e);
    // Only parts of the edge are still burning; they creep slowly.
    let burning=smoothstep(.35,.75,noise2(vec2f(2.2*phi+40.*s,.3*e.t+9.*s)));
    let edge=cover*exp(-max(0.,-sd)*mix(1.,7.,lod))*(.75+.9*(1.-fore));
    let rim=edge*mix(.6,.2+1.5*burning,lod);
    let spot=vec2f(cos(9.*s),sin(9.*s))*.65;
    let spots=exp(-9.*dot(q-spot,q-spot))*cover*lod*(.4+.6*burning);
    let vein=exp(-6.*abs(sin(7.*q.x+3.*sin(5.*q.y+11.*s)+9.*s)))*cover*lod;
    let crust=cover*(.12+.55*fk);
    let h=e.heat;
    let core=h*(rim*(1.+.8*sk)+spots+vein*(.25+.9*fk)*h+crust*h);
    let halo=.12*h*h/(1.+2.*dot(q,q)*fore);
    return fire(1.15*core)+vec3f(.5,.07,.01)*halo*(.4+.6*e.inside);
}

// 2. Spitting spark: a white-hot head that smears along its motion. Each
// clock flash or glass strike spits three short-lived daughters that fly
// off and burn out within a third of a second.
fn spitter(e:Ember)->vec3f {
    let speed=length(e.vel);
    let dir=select(e.axis,e.vel/max(speed,1.e-4),speed>1.);
    // Even a slow spark keeps a short tail, so it never reads as a dot.
    let tail=-dir*clamp(speed*lookShape(2u).w,1.8*e.r,7.*e.r);
    let h=e.heat;
    let w=max(.6,.45*e.r);
    let body=segment(e.d,tail,vec2f(0.));
    let taper=.35+.65*body.y;
    let core=exp(-body.x*body.x/(w*w*taper*taper));
    var light=fire(h*(.55+.75*body.y)*1.25)*core*(.45+.55*body.y);
    // Daughters from the last flash or strike, whichever is newer.
    let fromStrike=e.strike<e.flash;
    let a=min(e.flash,e.strike);
    let key=select(floor((e.life-e.flash)*24.),floor((e.life-e.strike)*24.)+500.,fromStrike)+97.*e.seed;
    if a<.36 {
        let fade=(1.-a/.36)*(1.-a/.36);
        for(var k=0;k<3;k++) {
            let g=hash1(key+13.7*f32(k));
            let ang=6.2832*g;
            let kd=vec2f(cos(ang),sin(ang));
            let reach=e.r*(3.+4.*hash1(key+5.1*f32(k)+.3))*(1.-exp(-7.*a));
            let head=kd*reach+tail*a*.8;
            let trail=head-kd*e.r*(.6+2.2*exp(-7.*a));
            let b=segment(e.d,trail,head);
            let wd=max(.55,.22*e.r);
            light+=fire(.95+.25*h)*exp(-b.x*b.x/(wd*wd))*(.3+.7*b.y)*fade*select(.6,1.,fromStrike)*(.35+.65*h);
        }
    }
    return light;
}

// 3. Burning filament: a curling thread several radii long. The burn
// point creeps along it over the coal's life and sits on the coal itself;
// ash behind it glows faintly, fresh fibre ahead is dark until a flash
// runs the flame along its whole length.
fn filament(e:Ember)->vec3f {
    let s=e.seed;
    let L=5.;
    let burnt=saturate(e.life/14.);
    let curl=(1.8+1.6*s)*select(1.,-1.,fract(3.7*s)<.5)+.35*sin(1.1*e.t+9.*s);
    let q=rotate2(e.d/e.r,e.axis);
    // Integrate the curve, then shift it so the burn point is at the coal.
    var pts:array<vec2f,11>;
    var p=vec2f(0.);
    var ang=0.;
    for(var k=0;k<11;k++) {
        pts[k]=p;
        let u=f32(k)/10.;
        ang=curl*(u-.5)+.9*sin(2.3*u+5.*s+.4*e.t)*(.4+.6*s);
        p+=vec2f(cos(ang),sin(ang))*(L/10.);
    }
    let fi=burnt*10.;
    let i0=u32(min(9.,floor(fi)));
    let at=mix(pts[i0],pts[i0+1u],fi-f32(i0));
    var best=vec2f(1.e9,0.);
    for(var k=0u;k<10u;k++) {
        let seg=segment(q+at,pts[k],pts[k+1u]);
        if seg.x<best.x {best=vec2f(seg.x,(f32(k)+seg.y)/10.);}
    }
    let px=best.x*e.r;
    let wpx=max(.7,.15*e.r);
    let line=exp(-px*px/(wpx*wpx));
    let u=best.y;
    let h=e.heat;
    let fk=flashKick(e);
    let sk=strikeKick(e);
    let ahead=max(0.,u-burnt)*L;
    let behind=max(0.,burnt-u)*L;
    let front=exp(-(u-burnt)*(u-burnt)*L*L/.09);
    let run=1.3*fk*exp(-ahead*.45)*step(burnt,u);
    let ash=.5*exp(-behind*.6)*step(u,burnt)*(.65+.35*sin(19.*u+3.*e.t+20.*s));
    let fibre=.16*step(burnt,u);
    let temp=h*(front*(1.25+.6*sk)+(run*1.1+ash+fibre)*mix(1.,.6,1.-detail(e)));
    let bead=exp(-dot(q,q)*3.)*h*.5;
    return fire(temp*line*1.2)+fire(bead*1.4);
}

// 4. Molten droplet: a round bead with a dark crust broken into plates.
// Cracks open into molten seams as it heats, close as it cools, and burst
// wide when it strikes the glass. It sags slightly along its motion.
fn droplet(e:Ember)->vec3f {
    let speed=length(e.vel);
    let dir=select(e.axis,e.vel/max(speed,1.e-4),speed>1.);
    let sag=1.+min(.45,speed*lookShape(4u).w/max(e.r,1.));
    let sk=strikeKick(e);
    var q=rotate2(e.d/e.r,dir);
    q=vec2f(q.x/sag,q.y*(1.+.25*sk));
    let len2=dot(q,q);
    let cover=saturate(.5+e.r*(1.-sqrt(len2)));
    let n=vec3f(q,sqrt(max(0.,1.-len2)));
    // Spin the sphere slowly so the plates drift across the face.
    let a=.7*e.t+6.28*e.seed;
    let c=cos(a);
    let sn=sin(a);
    let m=vec3f(n.x*c+n.z*sn,n.y,-n.x*sn+n.z*c);
    var d1=9.;
    var d2=9.;
    for(var k=0;k<7;k++) {
        let g=e.seed*31.+f32(k)*7.31;
        let z=2.*hash1(g)-1.;
        let t=6.2832*hash1(g+.5);
        let o=vec3f(sqrt(1.-z*z)*vec2f(cos(t),sin(t)),z);
        let dd=1.-dot(m,o);
        if dd<d1 {d2=d1; d1=dd;} else if dd<d2 {d2=dd;}
    }
    let h=e.heat;
    let fk=flashKick(e);
    let gap=d2-d1;
    let open=.03+.1*h*h+.2*fk*h+.25*sk;
    let aa=1.6/max(e.r,1.);
    let lod=detail(e);
    let seam=mix(open*6.,1.-smoothstep(open-aa*.5,open+aa,gap),lod);
    let limb=n.z;
    let crust=.16+.22*limb;
    let molten=saturate(seam+.6*fk*h);
    let temp=h*mix(crust,1.45,molten)*cover;
    let halo=.06*h*h/(1.+4.*len2);
    return fire(temp*1.2)+vec3f(.6,.12,.02)*halo;
}

// 5. Smoky coal: a small white core wrapped in its own smoke. The smoke is
// lit only by the core (inverse square), thickens as the coal cools,
// trails behind its motion and lights up like a lantern on each flash.
fn smoky(e:Ember)->vec3f {
    let q=e.d/e.r;
    let speed=length(e.vel);
    let dir=select(vec2f(0.),e.vel/max(speed,1.e-4),speed>1.);
    let lag=dir*min(1.6,speed/(e.r*12.+1.));
    let h=e.heat;
    let fk=flashKick(e);
    let core=saturate(.5+e.r*(.32-length(q)));
    let qc=q+lag;
    let swirl=rotate2(qc,vec2f(cos(.4*e.t+6.*e.seed),sin(.4*e.t+6.*e.seed)));
    // Ridged, domain-warped noise gives thin curling wisps.
    let warp=vec2f(noise2(swirl*.8+vec2f(.2*e.t,e.seed*23.)),noise2(swirl*.8+vec2f(e.seed*29.,.2*e.t+3.)));
    let f=noise2(swirl*1.3+2.2*warp+vec2f(e.seed*41.,.15*e.t));
    let ridge=1.-abs(2.*f-1.);
    let shape=exp(-dot(qc,qc)/(2.*1.8*1.8));
    let lod=detail(e);
    let thick=(.55+.6*(1.-h))*shape*mix(.45,ridge*ridge*ridge*1.8,lod);
    let lit=(h+1.6*fk*h)/(1.+1.1*dot(q,q));
    let haze=thick*lit;
    return fire(h*1.35*core)+vec3f(1.,.33,.07)*haze*1.1;
}

// ---- Merges of the spitter, the droplet and the smoky coal (looks 6-8) ----
// The parts below are the three round 1 looks taken apart, so a merge can
// place, scale and time each one. Looks 2, 4 and 5 above are left as they
// were, so the round 1 clips stay valid references.
//
// One rule all merges share: below about four pixels the crust and the smoke
// have no pixels to show, but a streak does, because its length is set by
// motion in pixels, not by the coal's radius. So where detail fades, each
// merge keeps the spitter's smear instead of falling back to a round dot.

fn moveDir(e:Ember)->vec2f {
    let s=length(e.vel);
    return select(e.axis,e.vel/max(s,1.e-4),s>1.);
}
// The newer of the last flash and the last strike: its age, a key that is
// fixed for the whole event (so daughters keep their angles) and 1 for a
// strike.
fn spitEvent(e:Ember)->vec3f {
    let fromStrike=e.strike<e.flash;
    let a=min(e.flash,e.strike);
    let key=select(floor((e.life-e.flash)*24.),floor((e.life-e.strike)*24.)+500.,fromStrike)+97.*e.seed;
    return vec3f(a,key,select(0.,1.,fromStrike));
}
// The spitter's smeared head: a tapered line from tail to the coal, hottest
// and widest at the coal. Returns its light.
fn smear(e:Ember,tail:vec2f)->vec3f {
    let w=max(.6,.45*e.r);
    let body=segment(e.d,tail,vec2f(0.));
    let taper=.35+.65*body.y;
    let core=exp(-body.x*body.x/(w*w*taper*taper));
    return fire(e.heat*(.55+.75*body.y)*1.25)*core*(.45+.55*body.y);
}
// The spitter's three daughters from the newest flash or strike.
fn daughters(e:Ember,tail:vec2f)->vec3f {
    let ev=spitEvent(e);
    let a=ev.x;
    if a>=.36 {return vec3f(0.);}
    let fade=(1.-a/.36)*(1.-a/.36);
    var light=vec3f(0.);
    for(var k=0;k<3;k++) {
        let g=hash1(ev.y+13.7*f32(k));
        let ang=6.2832*g;
        let kd=vec2f(cos(ang),sin(ang));
        let reach=e.r*(3.+4.*hash1(ev.y+5.1*f32(k)+.3))*(1.-exp(-7.*a));
        let head=kd*reach+tail*a*.8;
        let trail=head-kd*e.r*(.6+2.2*exp(-7.*a));
        let b=segment(e.d,trail,head);
        let wd=max(.55,.22*e.r);
        light+=exp(-b.x*b.x/(wd*wd))*(.3+.7*b.y);
    }
    return fire(.95+.25*e.heat)*light*fade*select(.6,1.,ev.z>.5)*(.35+.65*e.heat);
}
// The same daughters from any event (age, key, 1 for a strike), so a look can
// spit on its own schedule. A copy, not a refactor of daughters: sharing one
// body changed one pixel of comet by 1/255 (float contraction), and the
// committed looks must reproduce exactly.
fn daughtersAt(e:Ember,tail:vec2f,ev:vec3f)->vec3f {
    let a=ev.x;
    if a>=.36 {return vec3f(0.);}
    let fade=(1.-a/.36)*(1.-a/.36);
    var light=vec3f(0.);
    for(var k=0;k<3;k++) {
        let g=hash1(ev.y+13.7*f32(k));
        let ang=6.2832*g;
        let kd=vec2f(cos(ang),sin(ang));
        let reach=e.r*(3.+4.*hash1(ev.y+5.1*f32(k)+.3))*(1.-exp(-7.*a));
        let head=kd*reach+tail*a*.8;
        let trail=head-kd*e.r*(.6+2.2*exp(-7.*a));
        let b=segment(e.d,trail,head);
        let wd=max(.55,.22*e.r);
        light+=exp(-b.x*b.x/(wd*wd))*(.3+.7*b.y);
    }
    return fire(.95+.25*e.heat)*light*fade*select(.6,1.,ev.z>.5)*(.35+.65*e.heat);
}
// The droplet's crusted bead at the coal, `size` coal radii across, sagging
// `sag` along dir; `burst` opens the cracks further. Returns (temperature,
// cover). Cracks need about four pixels of bead; below that they average.
fn bead(e:Ember,size:f32,dir:vec2f,sag:f32,burst:f32)->vec2f {
    let rp=e.r*size;
    let sk=strikeKick(e);
    var q=rotate2(e.d/rp,dir);
    q=vec2f(q.x/sag,q.y*(1.+.25*sk));
    let len2=dot(q,q);
    let cover=saturate(.5+rp*(1.-sqrt(len2)));
    if cover<=0. {return vec2f(0.);}
    let n=vec3f(q,sqrt(max(0.,1.-len2)));
    let a=.7*e.t+6.28*e.seed;
    let c=cos(a);
    let sn=sin(a);
    let m=vec3f(n.x*c+n.z*sn,n.y,-n.x*sn+n.z*c);
    var d1=9.;
    var d2=9.;
    for(var k=0;k<7;k++) {
        let g=e.seed*31.+f32(k)*7.31;
        let z=2.*hash1(g)-1.;
        let t=6.2832*hash1(g+.5);
        let o=vec3f(sqrt(1.-z*z)*vec2f(cos(t),sin(t)),z);
        let dd=1.-dot(m,o);
        if dd<d1 {d2=d1; d1=dd;} else if dd<d2 {d2=dd;}
    }
    let h=e.heat;
    let fk=flashKick(e);
    let open=.03+.1*h*h+.2*fk*h+.25*sk+burst;
    let aa=1.6/max(rp,1.);
    let lod=smoothstep(2.2,5.,rp);
    let seam=mix(open*6.,1.-smoothstep(open-aa*.5,open+aa,d2-d1),lod);
    let crust=.16+.22*n.z;
    let molten=saturate(seam+.6*fk*h);
    return vec2f(h*mix(crust,1.45,molten)*cover,cover);
}
// A copy of bead with `dark` scaling the plates (1 is the droplet's); a copy
// for the same reason as daughtersAt.
fn beadCrust(e:Ember,size:f32,dir:vec2f,sag:f32,burst:f32,dark:f32)->vec2f {
    let rp=e.r*size;
    let sk=strikeKick(e);
    var q=rotate2(e.d/rp,dir);
    q=vec2f(q.x/sag,q.y*(1.+.25*sk));
    let len2=dot(q,q);
    let cover=saturate(.5+rp*(1.-sqrt(len2)));
    if cover<=0. {return vec2f(0.);}
    let n=vec3f(q,sqrt(max(0.,1.-len2)));
    let a=.7*e.t+6.28*e.seed;
    let c=cos(a);
    let sn=sin(a);
    let m=vec3f(n.x*c+n.z*sn,n.y,-n.x*sn+n.z*c);
    var d1=9.;
    var d2=9.;
    for(var k=0;k<7;k++) {
        let g=e.seed*31.+f32(k)*7.31;
        let z=2.*hash1(g)-1.;
        let t=6.2832*hash1(g+.5);
        let o=vec3f(sqrt(1.-z*z)*vec2f(cos(t),sin(t)),z);
        let dd=1.-dot(m,o);
        if dd<d1 {d2=d1; d1=dd;} else if dd<d2 {d2=dd;}
    }
    let h=e.heat;
    let fk=flashKick(e);
    let open=.03+.1*h*h+.2*fk*h+.25*sk+burst;
    let aa=1.6/max(rp,1.);
    let lod=smoothstep(2.2,5.,rp);
    let seam=mix(open*6.,1.-smoothstep(open-aa*.5,open+aa,d2-d1),lod);
    let crust=(.16+.22*n.z)*dark;
    let molten=saturate(seam+.6*fk*h);
    return vec2f(h*mix(crust,1.45,molten)*cover,cover);
}
// The smoky coal's wisps at qc (coal radii from the smoke's centre), inside
// an envelope `shape`, `thick` thick, lit by the core at the coal like a
// lantern (inverse square, brighter on a flash). Below four pixels the
// wisps average to a thin haze.
fn smokeLight(e:Ember,qc:vec2f,shape:f32,thick:f32)->vec3f {
    // Most of the quad is outside the envelope: skip the three noise taps.
    if shape*thick<.003 {return vec3f(0.);}
    let swirl=rotate2(qc,vec2f(cos(.4*e.t+6.*e.seed),sin(.4*e.t+6.*e.seed)));
    let warp=vec2f(noise2(swirl*.8+vec2f(.2*e.t,e.seed*23.)),noise2(swirl*.8+vec2f(e.seed*29.,.2*e.t+3.)));
    let f=noise2(swirl*1.3+2.2*warp+vec2f(e.seed*41.,.15*e.t));
    let ridge=1.-abs(2.*f-1.);
    let body=thick*shape*mix(.45,ridge*ridge*ridge*1.8,detail(e));
    let q=e.d/e.r;
    let lit=e.heat*(1.+1.6*flashKick(e))/(1.+1.1*dot(q,q));
    return vec3f(1.,.33,.07)*body*lit*1.1;
}

// 6. Comet (layered): every coal is all three at once. A crusted bead is
// the head; molten metal smears off behind it along its motion like the
// spitter's tail; the smear ends in a ribbon of its own smoke, lit from the
// head; a flash or strike bursts the cracks and throws three daughters.
fn comet(e:Ember)->vec3f {
    let speed=length(e.vel);
    let dir=moveDir(e);
    let lod=detail(e);
    let fk=flashKick(e);
    // Slow chamber coals would get the spitter's 1.8 r minimum, which the
    // bead hides; a comet needs a tail longer than its head at any speed.
    let tail=-dir*clamp(speed*lookShape(6u).w,3.5*e.r,8.*e.r);
    let b=bead(e,.6,dir,1.,.3*fk);
    // The bead's dark crust sits over the smear's hot end; the smear shows
    // only where the bead does not, unless the bead is too small for crust.
    let tailLight=smear(e,tail)*(1.-b.y*lod);
    // Smoke: an ellipse along the motion that starts at the tail's end.
    let L=length(tail)/e.r;
    let qm=rotate2(e.d/e.r,dir);
    let along=qm.x+L+1.;
    let sa=.6*L+1.;
    // The wake widens as it trails off, like a plume.
    let wide=1.+.25*max(0.,-qm.x);
    let shape=exp(-along*along/(2.*sa*sa)-qm.y*qm.y/(2.*wide*wide));
    // Thinner than smoky's: every coal has a wake, and they pile up on the axis.
    let haze=smokeLight(e,qm+vec2f(L,0.),shape,.35+.35*(1.-e.heat));
    return fire(b.x*1.2)+tailLight+haze+daughters(e,tail);
}

// 7. Life cycle: one coal that is each of the three in turn. Between
// flashes it is a sealed crusted bead in thickening smoke. Its flash (or a
// glass strike) ruptures it: the bead shrinks into a white smeared head and
// spits daughters, and the blast thins the smoke. As it cools the cracks
// close and the smoke comes back. So a passing wave reads as a band of
// spitting sparks with smoking beads ahead of it and behind.
fn lifecycle(e:Ember)->vec3f {
    let speed=length(e.vel);
    let dir=moveDir(e);
    let lod=detail(e);
    let ev=spitEvent(e);
    let spit=exp(-ev.x/.35);
    // Small coals always streak (the shared rule); large ones only spit.
    let streak=max(spit,1.-lod);
    // Round 3, first pass: a .5 r bead over a 3.5 r tail read as a hot
    // blob, not a spark. The ruptured bead must be smaller than the smear
    // is wide, and the smear longer than the sealed bead.
    let tail=-dir*clamp(speed*lookShape(7u).w,mix(1.8,5.,spit)*e.r,7.*e.r)*(.3+.7*streak);
    let b=bead(e,mix(1.,.35,spit),dir,1.+.6*spit,.35*spit);
    let tailLight=smear(e,tail)*streak*(1.+.6*spit)*(1.-b.y*lod*(1.-spit));
    let q=e.d/e.r;
    let lag=dir*min(1.6,speed/(e.r*12.+1.));
    let qc=q+lag;
    let shape=exp(-dot(qc,qc)/(2.*1.7*1.7));
    let haze=smokeLight(e,qc,shape,(.2+.65*(1.-e.heat))*(1.-.7*spit));
    return fire(b.x*1.2)+tailLight+haze+daughters(e,tail);
}

// 8. Mixed swarm: each coal is one of the three round 1 looks, chosen by
// its identity (a third each, independent of its size). Where a coal is too
// small for crust or smoke it becomes a spitter, by the shared rule.
fn mixed(e:Ember)->vec3f {
    let kind=min(2u,u32(3.*hash1(91.*e.seed+.37)));
    switch kind {
        case 0u: {return spitter(e);}
        case 1u: {return mix(spitter(e),droplet(e),detail(e));}
        default: {return mix(spitter(e),smoky(e),detail(e));}
    }
}

// ---- Round 4: comet and lifecycle tuned on the even spread (looks 9-12) ----

// Comet with its head and smoke as knobs. head: (bead size in coal radii,
// extra crack opening, wake thickness, crust darkness). tail: (wake length
// per tail length, wake width in radii, wake widening, strand: 0 a soft
// wake, 1 one thin curling strand).
// Round 3's comet: a .6 r head was too small for its crust to read, and the
// wakes piled into haze where coals crowd.
fn cometTuned(e:Ember,head:vec4f,tail:vec4f)->vec3f {
    let speed=length(e.vel);
    let dir=moveDir(e);
    let lod=detail(e);
    let fk=flashKick(e);
    let t=-dir*clamp(speed*lookShape(6u).w,3.5*e.r,8.*e.r);
    // The crust needs a dark face and wide seams to read: open the cracks
    // further and darken the plates between them.
    let b=beadCrust(e,head.x,dir,1.,head.y+.3*fk,head.w);
    // A bigger head would hide the smear; start the smear at its edge.
    let tailLight=smear(e,t)*(1.-b.y*lod);
    let L=length(t)/e.r;
    let qm=rotate2(e.d/e.r,dir);
    var haze=vec3f(0.);
    if tail.w<.5 {
        let along=qm.x+L*(.5+tail.x)+.8;
        let sa=tail.x*L+.8;
        let wide=tail.y*(1.+tail.z*max(0.,-qm.x));
        let shape=exp(-along*along/(2.*sa*sa)-qm.y*qm.y/(2.*wide*wide));
        haze=smokeLight(e,qm+vec2f(L,0.),shape,head.z+head.z*(1.-e.heat));
    } else {
        // One strand: a thin line that leaves the tail's end and curls with
        // a slow wave fixed to the coal, lit by the head.
        let x=-qm.x-L;
        let curl=.8*sin(.9*x+3.*e.t*.25+6.28*e.seed)*smoothstep(0.,3.,x);
        let off=qm.y-curl;
        let w=max(.6/e.r,tail.y*(.4+.15*max(0.,x)));
        // Gone (under 6%) before the quad's edge at 12 radii plus the streak.
        let along=exp(-max(0.,x)/(.35*L+1.2))*smoothstep(-1.,.5,x);
        let strand=exp(-off*off/(w*w))*along;
        let q=e.d/e.r;
        let lit=e.heat*(1.+1.6*fk)/(1.+.25*dot(q,q));
        haze=vec3f(1.,.33,.07)*strand*lit*(.35+.4*(1.-e.heat))*4.;
    }
    return fire(b.x*1.2)+tailLight+haze+daughters(e,t);
}

// Lifecycle with the spit stage as knobs: (spit time constant in seconds,
// heat at which a coal spits on its own, heat at which it is fully spitting,
// period in seconds of further spits while hot; 0 = only on events).
// Round 3's lifecycle spat for .35 s of a 5 s cycle and read as droplets.
fn lifecycleTuned(e:Ember,k:vec4f)->vec3f {
    let speed=length(e.vel);
    let dir=moveDir(e);
    let lod=detail(e);
    let ev=spitEvent(e);
    let spit=max(exp(-ev.x/k.x),smoothstep(k.y,k.z,e.heat));
    let streak=max(spit,1.-lod);
    let tail=-dir*clamp(speed*lookShape(7u).w,mix(1.8,5.,spit)*e.r,7.*e.r)*(.3+.7*streak);
    let b=bead(e,mix(1.,.35,spit),dir,1.+.6*spit,.35*spit);
    let tailLight=smear(e,tail)*streak*(1.+.6*spit)*(1.-b.y*lod*(1.-spit));
    let q=e.d/e.r;
    let lag=dir*min(1.6,speed/(e.r*12.+1.));
    let qc=q+lag;
    let shape=exp(-dot(qc,qc)/(2.*1.7*1.7));
    let haze=smokeLight(e,qc,shape,(.2+.65*(1.-e.heat))*(1.-.7*spit));
    var light=fire(b.x*1.2)+tailLight+haze+daughters(e,tail);
    if k.w>0. {
        // While hot it keeps spitting on its own clock, offset per coal so
        // the swarm does not spit in step. Each spit is its own event.
        let u=(e.life+e.seed*k.w)/k.w;
        let rest=smoothstep(.5,.9,spit)*step(.36,ev.x);
        light+=daughtersAt(e,tail,vec3f(fract(u)*k.w,floor(u)*3.1+1000.+97.*e.seed,0.))*rest;
    }
    return light;
}

// ---- Round 5: smoldering surfaces (looks 13-17) ----
// Round 4's crust read as a basketball: seams are the borders of a 7-site
// spherical Voronoi diagram (great-circle arcs of constant width that close
// into panels), the outline is an exact disc, every plate has the same
// brightness and the ball spins rigidly. Here the surface is a field of
// gradient noise that grows and dies over the ember's life, and the outline
// is noise too.

// 3D simplex noise (gradient noise on a simplex lattice; Ashima/McEwan, the
// .5-radius kernel without seams). About -1..1.
fn mod289v3(x:vec3f)->vec3f {return x-floor(x*(1./289.))*289.;}
fn mod289v4(x:vec4f)->vec4f {return x-floor(x*(1./289.))*289.;}
fn permute4(x:vec4f)->vec4f {return mod289v4(((x*34.)+10.)*x);}
fn snoise3(v:vec3f)->f32 {
    let C=vec2f(1./6.,1./3.);
    var i=floor(v+dot(v,C.yyy));
    let x0=v-i+dot(i,C.xxx);
    let g=step(x0.yzx,x0.xyz);
    let l=1.-g;
    let i1=min(g.xyz,l.zxy);
    let i2=max(g.xyz,l.zxy);
    let x1=x0-i1+C.xxx;
    let x2=x0-i2+C.yyy;
    let x3=x0-.5;
    i=mod289v3(i);
    let p=permute4(permute4(permute4(i.z+vec4f(0.,i1.z,i2.z,1.))+i.y+vec4f(0.,i1.y,i2.y,1.))+i.x+vec4f(0.,i1.x,i2.x,1.));
    let ns=vec3f(2./7.,-13./14.,1./7.);
    let j=p-49.*floor(p*ns.z*ns.z);
    let xa=floor(j*ns.z);
    let ya=floor(j-7.*xa);
    let x=xa*ns.x+ns.yyyy;
    let y=ya*ns.x+ns.yyyy;
    let h=1.-abs(x)-abs(y);
    let b0=vec4f(x.xy,y.xy);
    let b1=vec4f(x.zw,y.zw);
    let s0=floor(b0)*2.+1.;
    let s1=floor(b1)*2.+1.;
    let sh=-step(h,vec4f(0.));
    let a0=b0.xzyw+s0.xzyw*sh.xxyy;
    let a1=b1.xzyw+s1.xzyw*sh.zzww;
    let g0=normalize(vec3f(a0.xy,h.x));
    let g1=normalize(vec3f(a0.zw,h.y));
    let g2=normalize(vec3f(a1.xy,h.z));
    let g3=normalize(vec3f(a1.zw,h.w));
    var m=max(.5-vec4f(dot(x0,x0),dot(x1,x1),dot(x2,x2),dot(x3,x3)),vec4f(0.));
    m=m*m;
    return 105.*dot(m*m,vec4f(dot(g0,x0),dot(g1,x1),dot(g2,x2),dot(g3,x3)));
}
// Octaves are rotated by an irrational rotation so no lattice axis lines up.
const OCTAVE=mat3x3f(vec3f(0.,.8,.6),vec3f(-.8,.36,-.48),vec3f(-.6,-.48,.64));
// Band-limited FBM: octave k runs at f0*2.03^k cycles per ember radius and
// fades out as its wavelength in pixels (rpx/f) falls from 6 to 3.
// `ridged` 1 gives ridged-multifractal veins (1-|n|), 0 plain FBM.
fn fbm3(p:vec3f,f0:f32,rpx:f32,octaves:i32,ridged:f32)->f32 {
    var q=p*f0;
    var f=f0;
    var a=.5;
    var sum=0.;
    var norm=0.;
    for(var k=0;k<octaves;k++) {
        // First pass faded from 4 to 2 px and read as grain: keep 3 px or more.
        let w=smoothstep(3.,6.,rpx/f);
        if w<=0. {break;}
        let n=snoise3(q);
        sum+=a*w*mix(n,1.-2.*abs(n),ridged);
        norm+=a;
        q=OCTAVE*q*2.03;
        f*=2.03;
        a*=.5;
    }
    return sum/max(norm,1.e-4);
}

// The ember's body: an irregular, tumbling lump. Its outline is noise on the
// circle of directions, seeded by id and drifting slowly; its surface point
// is the normal of a sphere fitted to that outline, turned by a per-ember
// tumble, so the field rotates with the lump instead of sliding.
struct Lump {
    q:vec2f,     // offset in lump radii
    cover:f32,   // anti-aliased coverage
    edge:f32,    // pixels inside the outline
    n:vec3f,     // surface normal
    p:vec3f,     // surface point in the noise field (tumbled, seeded)
    rpx:f32,     // lump radius in pixels
    lod:f32,     // detail weight, 0 below about four pixels
}
fn seedVec(s:f32)->vec3f {return vec3f(37.1,17.3,23.9)*fract(s*vec3f(1.,7.31,13.17))+vec3f(3.,11.,5.);}
fn tumble(v:vec3f,e:Ember,rate:f32)->vec3f {
    let s=e.seed;
    let ax=normalize(vec3f(hash1(s*41.)-.5,hash1(s*43.)-.5,hash1(s*47.)-.5)+vec3f(.01,0.,0.));
    let ang=6.2832*s+rate*(.6+.8*fract(5.3*s))*e.t;
    let c=cos(ang);
    let sn=sin(ang);
    return v*c+cross(ax,v)*sn+ax*dot(ax,v)*(1.-c);
}
fn lump(e:Ember,size:f32,rough:f32,rate:f32)->Lump {
    var L:Lump;
    L.rpx=e.r*size;
    L.lod=detail(Ember(e.d,L.rpx,e.heat,e.glow,e.flash,e.life,e.strike,e.seed,e.t,e.axis,e.vel,e.inside));
    L.q=e.d/L.rpx;
    let len=length(L.q);
    let dir=L.q/max(len,1.e-4);
    // Two octaves of outline; the second only where it has pixels.
    let o=seedVec(e.seed)+vec3f(0.,0.,.05*rate*e.t);
    // .75 and 1.6 cycles round the outline: 2 to 4 lobes. 1.1 and 2.6 gave
    // 5 to 7 even lobes, which read as leaves.
    let lobe=snoise3(vec3f(dir*.75,0.)+o)+.35*smoothstep(4.,9.,L.rpx)*snoise3(vec3f(dir*1.6,1.7)+o);
    let R=1.+rough*L.lod*lobe;
    L.edge=L.rpx*(R-len);
    L.cover=saturate(.5+L.edge);
    let u=min(1.,len/R);
    L.n=vec3f(dir*u,sqrt(max(0.,1.-u*u)));
    L.p=tumble(L.n,e,rate)+seedVec(e.seed);
    return L;
}
// Below four pixels every look keeps the spitter's smear (the shared rule).
fn smallStreak(e:Ember,lod:f32)->vec3f {
    if lod>=1. {return vec3f(0.);}
    let speed=length(e.vel);
    let tail=-moveDir(e)*clamp(speed*.045,1.8*e.r,7.*e.r);
    return smear(e,tail)*(1.-lod);
}

// 13. Burn front. A warped FBM "fuel" field; the part above a threshold is
// alight. Heat and the flash lower the threshold, so glow starts at the
// field's peaks (seeds), spreads, and retreats as the ember cools, leaving
// dark char. The front is a thin bright rim; just behind it the burn is
// orange and fades inward to dull red. The field itself creeps over life.
fn burnSurface(e:Ember,L:Lump)->f32 {
    let life=.07*e.life;
    let w=vec3f(snoise3(L.p*.6+vec3f(0.,0.,life)),snoise3(L.p*.6+vec3f(5.2,1.3,life)),snoise3(L.p*.6+vec3f(2.7,8.1,life)));
    let F=fbm3(L.p+.9*w,.75,L.rpx,3,0.);
    let fk=flashKick(e);
    let sk=strikeKick(e);
    // Threshold: cold .45 (a few seeds), hot -.35 (most of the face).
    let th=mix(.45,-.35,saturate(1.15*e.heat+.6*fk+.4*sk));
    let g=F-th;
    // Front width in field units: about one pixel at the field's slope.
    let aa=max(.04,1.3/L.rpx);
    let rim=exp(-g*g/(aa*aa));
    let lit=step(0.,g);
    let behind=lit*(.35+.65*exp(-g/.22));
    let mean=saturate(.5-th);  // what the face averages to without pixels
    return mix(mean*.9,1.5*rim+.8*behind+.05,L.lod);
}
fn burnFront(e:Ember)->vec3f {
    let L=lump(e,.95,.22,.5);
    var light=smallStreak(e,L.lod)+daughters(e,-moveDir(e)*1.8*e.r);
    if L.cover<=0. {return light;}
    let shade=.75+.25*L.n.z;
    return light+fire(e.heat*burnSurface(e,L)*shade*1.15)*L.cover;
}

// 14. Veined char. Dark char laced with ridged-noise veins that glow dull
// red, flare white-hot on a flash and fade back over half a second, plus a
// few hot specks. The veins drift slowly as the char cracks further.
fn veinedChar(e:Ember)->vec3f {
    let L=lump(e,.95,.2,.6);
    var light=smallStreak(e,L.lod)+daughters(e,-moveDir(e)*1.8*e.r);
    if L.cover<=0. {return light;}
    let life=.05*e.life;
    let w=vec3f(snoise3(L.p*.6+vec3f(0.,life,0.)),snoise3(L.p*.6+vec3f(4.1,life,2.2)),0.);
    let v=fbm3(L.p+.6*w,.9,L.rpx,3,1.);
    let fk=flashKick(e);
    let sharp=mix(2.,5.,L.lod);
    let vein=pow(saturate(v),sharp);
    let speck=smoothstep(.5,.7,snoise3(L.p*3.+vec3f(0.,0.,.15*e.life)))*smoothstep(6.,12.,L.rpx);
    let char=.08+.06*L.n.z;
    let t=e.heat*(char+vein*(1.+1.3*fk)+speck*(.7+.6*fk));
    let mean=e.heat*(.25+.3*fk);
    return light+fire(mix(mean,t,L.lod)*1.2)*L.cover;
}

// 15. Ash crust. Pale grey ash over a glowing core. A flash or a strike
// flakes the ash off in ragged patches, exposing orange beneath, and throws
// grey flakes; over a second and a half the ash grows back. The ash edge
// is lit from below.
fn ashCrust(e:Ember)->vec3f {
    let L=lump(e,.95,.16,.4);
    let tail=-moveDir(e)*1.8*e.r;
    let flakes=daughters(e,tail);
    var light=smallStreak(e,L.lod)+vec3f(dot(flakes,vec3f(.3,.5,.2)))*vec3f(.7,.66,.62)*.6;
    if L.cover<=0. {return light;}
    let life=.04*e.life;
    let A=fbm3(L.p+vec3f(0.,0.,life),1.,L.rpx,3,0.);
    let ev=spitEvent(e);
    // Exposure: high just after a flash or strike, then the ash returns.
    let bare=exp(-ev.x/.9)*select(.8,1.,ev.z>.5);
    let th=mix(-.3,.45,bare)+.1*(1.-e.heat);
    let g=A-th;
    let aa=max(.04,1.3/L.rpx);
    let ash=smoothstep(-aa,aa,g);
    let lip=exp(-g*g/(aa*aa*2.25));
    let core=fire(e.heat*(.95+.35*fbm3(L.p*1.7,2.,L.rpx,2,0.)));
    let grey=vec3f(.5,.47,.44)*(.3+.35*e.heat)*(.55+.45*L.n.z);
    let surf=core*(1.-ash)+grey*ash+fire(1.1*e.heat)*lip*.8;
    let mean=core*(1.-saturate(.5-th))+grey*saturate(.5-th);
    return light+mix(mean,surf,L.lod)*L.cover;
}

// 16. Tumbling lump. A strongly irregular silhouette, different for every
// ember and turning as it tumbles. It glows where it is thin: the edge
// burns brighter than the bulk, and patches of the face brighten where they
// are fed and dim again over a few seconds.
fn tumblingLump(e:Ember)->vec3f {
    let L=lump(e,.9,.32,1.1);
    var light=smallStreak(e,L.lod)+daughters(e,-moveDir(e)*1.8*e.r);
    if L.cover<=0. {return light;}
    let fed=fbm3(L.p+vec3f(0.,.09*e.life,0.),.8,L.rpx,3,0.);
    let fedPatch=smoothstep(-.1,.45,fed);
    let thin=exp(-max(0.,L.edge)/max(1.2,.18*L.rpx));
    let fk=flashKick(e);
    let t=e.heat*(.12+.7*fedPatch+.9*thin)*(1.+.8*fk);
    let mean=e.heat*(.45+.5*fk);
    return light+fire(mix(mean,t,L.lod)*1.15)*L.cover;
}

// 17. Smolder comet. The burn-front lump as comet's head, with comet-a's
// smear and short wake and daughters on a flash. The smear hides behind
// the head where the head has pixels.
fn smolderComet(e:Ember)->vec3f {
    let speed=length(e.vel);
    let dir=moveDir(e);
    let L=lump(e,.85,.16,.5);
    let t=-dir*clamp(speed*lookShape(6u).w,3.5*e.r,8.*e.r);
    let tailLight=smear(e,t)*(1.-L.cover*L.lod);
    let len=length(t)/e.r;
    let qm=rotate2(e.d/e.r,dir);
    let along=qm.x+len*.95+.8;
    let sa=.45*len+.8;
    let wide=.8*(1.+.15*max(0.,-qm.x));
    let shape=exp(-along*along/(2.*sa*sa)-qm.y*qm.y/(2.*wide*wide));
    let haze=smokeLight(e,qm+vec2f(len,0.),shape,.3+.3*(1.-e.heat));
    var light=tailLight+haze+daughters(e,t);
    if L.cover>0. {
        light+=fire(e.heat*burnSurface(e,L)*(.75+.25*L.n.z)*1.15)*L.cover;
    }
    return light;
}

// 18. Fizzle (opening v4 molten 3D upgrade): red-hot burn that cools through
// amber-orange to deep crimson with 3D spherical dome shading, incandescent
// mottled crust/core depth, dual-tier molten atmospheric bloom, and kinetic
// radially-streaked early sparks so flashes read as three-dimensional embers.
fn fizzleEmber(e:Ember)->vec3f {
    let amt=.6;
    let rate=1.;
    let spk=.68;
    let cool=1.;
    let tau=min(e.flash,3.);
    let heat=saturate(e.heat);
    let r=e.r;
    let len=length(e.d);
    let T=1.32*exp(-tau/(.40*cool));
    let ph=tau*(5.+20.*heat)*rate+e.seed*61.;
    let n=.6*noise2(vec2f(ph,e.seed*7.))+.4*noise2(vec2f(ph*2.7+9.1,e.seed*3.+1.));
    let depth=amt*smoothstep(.04,.25,tau)*saturate(1.6*heat);
    let flick=1.-depth*smoothstep(.2,.8,1.-n);
    let ang=atan2(e.d.y,e.d.x);
    let edge=noise2(vec2f(cos(ang),sin(ang))*1.6+vec2f(e.seed*13.,e.seed*5.));
    let rr=r*(.56+.38*heat)*(1.+.48*(edge-.5));
    let body=1.-smoothstep(rr-1.1,rr+1.1,len);
    // Spherical 3D dome profile: hot molten interior, slightly cooler crusted limb.
    let rn=min(1.,len/max(rr,.001));
    let dome=sqrt(max(0.,1.-rn*rn));
    let m=noise2(e.d/max(r,.5)*3.1+vec2f(e.seed*17.,e.seed*5.));
    let m2=noise2(e.d/max(r,.5)*6.2+vec2f(e.seed*31.,tau*2.4));
    let crust=mix(.38+.92*m,.55+.75*m2,.35);
    let mottle=mix(1.,crust,(.32+.68*(1.-heat))*detail(e));
    // Hot incandescent magma core offset along the tumbling axis: tight white-gold
    // pinpoint over a rich amber-to-crimson 3D dome gradient (never flat yellow).
    let q=e.d-e.axis*.15*r;
    let core=exp(-dot(q,q)/(.16*r*r))*smoothstep(.52,1.12,T);
    // Dual-tier 3D volumetric bloom: warm amber-orange corona + soft copper-crimson scatter veil.
    let d2n=dot(e.d,e.d)/max(r*r,.25);
    let innerHalo=exp(-d2n/4.6);
    let outerHalo=exp(-d2n/20.5);
    let life=smoothstep(0.,.08,heat);
    let surfaceHeat=T*(.44+.74*dome*dome);
    var light=fire(surfaceHeat)*(body*mottle*flick*(.58+.92*heat))*life;
    light+=vec3f(1.,.41,.085)*innerHalo*(.46*heat+.28*heat*heat)*life;
    light+=vec3f(.95,.22,.035)*outerHalo*(.26*heat*heat)*life;
    light+=vec3f(1.,.95,.82)*core*1.38*heat*life;
    // Kinetic early micro-sparks elongated slightly along their radial burst vector.
    for(var k=0;k<5;k++) {
        if f32(k)+.5>spk*5. {continue;}
        let hk=hash1(e.seed*91.7+f32(k)*13.3);
        let hk2=hash1(hk*7.7+3.1);
        let life2=.11+.18*hk2;
        if tau>=life2 {continue;}
        let u=tau/life2;
        let a=6.2831853*hk;
        let dir=vec2f(cos(a),sin(a));
        let reach=r*(1.4+4.5*hk2)*(1.-exp(-6.*u));
        let at=dir*reach;
        let d=e.d-at;
        let along=dot(d,dir);
        let across=dot(d,vec2f(-dir.y,dir.x));
        let streak=exp(-(along*along/(2.4+.8*(1.-u))+across*across/.85));
        light+=vec3f(1.32,.92-.48*u,.46-.38*u)*streak*pow(1.-u,1.45)*(.55+.45*spk)*1.38;
    }
    return light;
}
