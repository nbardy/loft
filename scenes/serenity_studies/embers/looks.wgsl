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
