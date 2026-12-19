// The lab's own drawing, built after ember.wgsl (the film's dot) and ../embers/looks.wgsl (the looks).
// The simulation is not here: it is the Loft plan. This file only reads what the plan wrote (Vessel, Sprites)
// and draws it from any camera, plus the recorder that feeds the strip.
//
// Cam rows (vec4f), written by lab.js every frame:
//  0 eye.xyz, tan(half vertical field)   1 right.xyz, aspect   2 up.xyz, pixel scale (height/520)
//  3 forward.xyz, presentation lag s     4 width, height, film seconds, wall seconds
//  5 look, side view (0/1), ember size, ember gain   6 depth cue, strike gain, gas, gas locality
//  7 haze, arm opening, depth of the bulb middle, guide brightness
//  8 solo view: 0 both, 1 clock flashes only, 2 wave ignition only
//  9 fizzle look: amount, rate, sparks, cooling speed
struct Sprite { posGlow:vec4f, velocityEscape:vec4f, clock:vec4f, strike:vec4f, wave:vec4f }
@group(0) @binding(0) var<storage,read> Cam:array<vec4f>;
@group(0) @binding(1) var<storage,read> Vessel:array<f32>;
@group(0) @binding(2) var<storage,read> Sprites:array<Sprite>;
@group(0) @binding(3) var<storage,read> ArmV:array<vec4f>;
@group(0) @binding(4) var Depth:texture_depth_2d;
@group(0) @binding(5) var Hdr:texture_2d<f32>;

const NEAR=.02;
const FAR=100.;
// Vessel word offsets (ChamberState): 4 tick, 6 alignment, 7 light, 8 opening, 9 heat, 11 pressure,
// 12..19 sectors, 36..39 rings.
fn project(p:vec3f)->vec4f {
    let v=p-Cam[0].xyz;
    let z=dot(v,Cam[3].xyz);
    return vec4f(dot(v,Cam[1].xyz)/(Cam[0].w*Cam[1].w),dot(v,Cam[2].xyz)/Cam[0].w,FAR/(FAR-NEAR)*(z-NEAR),z);
}
fn occluded(pos:vec4f)->bool {
    return pos.z>textureLoad(Depth,vec2i(pos.xy),0)+1.e-6;
}
fn wallAt(z:f32)->f32 {
    // Glass radius at hull z (the swarm's own law: swarm.wgsl locate).
    let u=saturate((-z-1.354)/.845);
    return .433-.075*u-.264*u*u;
}

// ---- embers and strikes ---------------------------------------------------------
struct Mote {
    @builtin(position) clip:vec4f,
    @location(0) offset:vec2f,
    @location(1) @interpolate(flat) chamber:vec4f, // radius, identity, strike age or -1, time
    @location(2) @interpolate(flat) axes:vec4f,
    @location(3) @interpolate(flat) jet:vec4f,
    @location(4) @interpolate(flat) state:vec4f,  // glow, flash age, elapsed, coal strike age
    @location(5) @interpolate(flat) motion:vec4f, // screen velocity px/s, look, gain
}
fn moteQuad(index:u32,corner:u32,contact:bool)->Mote {
    var quad:Mote;
    quad.clip=vec4f(0.,0.,-1.,1.);
    let fly=Sprites[index];
    let lag=Cam[3].w;
    let dims=Cam[4].xy;
    let scale=Cam[2].w;
    let instant=Cam[4].z;
    let look=u32(Cam[5].x);
    let side=Cam[5].y>.5;
    let id=fly.clock.y;
    var age=fly.strike.w-lag;
    var p=fly.posGlow.xyz-fly.velocityEscape.xyz*lag;
    if contact {
        if fly.strike.w<0. || age<0. || age>=.5 {return quad;}
        p=fly.strike.xyz;
    }else if fly.posGlow.w<=0. {return quad;}
    // Solo view (drawing only): the clock flash's share of the glow, or the wave ignition's.
    let solo=u32(Cam[8].x);
    var share=1.;
    if solo==1u {share=1.-fly.wave.x;}
    if solo==2u {share=fly.wave.x;}
    if !contact && share<=.003 {return quad;}
    let center=project(p);
    if center.w<=.05 {return quad;}
    let zoom=dims.y/(2.*Cam[0].w*center.w);
    var axis=coalAxis(id,instant);
    var innerAxis=axis;
    var glow=fly.posGlow.w*select(1.,share,!contact);
    var radius=coalRadius(zoom,id,scale);
    var gain=1.;
    // Side views only: nearer than the bulb's middle is larger and brighter (the camera study's round 2).
    let cue=select(1.,pow(Cam[7].z/max(.02,center.w),Cam[6].x),side);
    let sizeKnob=select(1.,Cam[5].z*cue,side);
    let ahead=project(p+fly.velocityEscape.xyz/48.);
    let velocity=48.*(ahead.xy/max(.00001,ahead.w)-center.xy/center.w)*dims*vec2f(.5,-.5);
    let shape=labShape(look);
    var reach=5.*radius;
    if contact {
        glow=0.;
        age=max(0.,age);
        let fade=1.-2.*age;
        radius=strikeSize(zoom,scale);
        axis=normalize(p.xy);
        let slope=(.075+.528*(-p.z-1.354)/.845)/.845;
        let tip=project(p+.04*vec3f(axis,-slope));
        let delta=(tip.xy/max(.00001,tip.w)-center.xy/max(.00001,center.w))*dims*vec2f(.5,-.5);
        innerAxis=normalize(delta+vec2f(.00001,0.));
        if side {
            // Only marks on the near side of the glass, scaled as one.
            if dot(vec3f(axis,-slope),Cam[0].xyz-p)<=0. {return quad;}
            radius*=sqrt(Cam[6].y);
            gain=Cam[6].y;
        }
        reach=8.61*radius;
    }else{
        quad.jet=combustion(id,instant,glow);
        gain=select(1.,Cam[5].w*cue,side);
        if look!=0u {
            radius=clamp(.0045*zoom*shape.x*(.68+.7*fract(.75487766*id))*sizeKnob,1.55*scale,shape.y*scale*sizeKnob);
            reach=shape.z*radius+min(length(velocity)*shape.w,7.*radius);
        }else{
            radius=min(radius*sizeKnob,12.*scale);
            reach=5.*radius;
        }
    }
    let corners=array(vec2f(-1,-1),vec2f(-1,1),vec2f(1,-1),vec2f(1,-1),vec2f(-1,1),vec2f(1,1));
    let offset=corners[corner]*reach;
    quad.clip=vec4f(center.xy+offset*vec2f(2.,-2.)*center.w/dims,center.zw);
    quad.offset=offset;
    quad.chamber=vec4f(radius,id,select(-1.,age,contact),instant);
    quad.axes=vec4f(axis,innerAxis);
    quad.state=vec4f(glow,fly.clock.z,fly.clock.w,fly.strike.w);
    quad.motion=vec4f(velocity,select(f32(look),0.,contact),gain);
    return quad;
}
@vertex fn mote(@builtin(instance_index) i:u32,@builtin(vertex_index) c:u32)->Mote {return moteQuad(i,c,false);}
@vertex fn strike(@builtin(instance_index) i:u32,@builtin(vertex_index) c:u32)->Mote {return moteQuad(i,c,true);}

fn moteLocal(d:vec2f,axis:vec2f)->vec2f {return vec2f(dot(d,axis),dot(d,vec2f(-axis.y,axis.x)));}
fn moteEmber(m:Mote,r:f32,heat:f32,inside:f32)->Ember {
    return Ember(m.offset,r,heat,m.state.x,m.state.y,m.state.z,m.state.w,
                 fract(.618034*m.chamber.y),m.chamber.w,m.axes.xy,m.motion.xy,inside);
}
fn chamberMote(m:Mote)->vec3f {
    let radius=m.chamber.x;
    let look=u32(m.motion.z);
    if m.chamber.z<0. && look==18u {return fizzle(moteEmber(m,radius,m.jet.w,1.));}
    if m.chamber.z<0. && look!=0u {return lookColor(look,moteEmber(m,radius,m.jet.w,1.));}
    let q=moteLocal(m.offset/radius,m.axes.zw);
    if m.chamber.z<0. {return coalColor(q,radius,m.jet,true);}
    if q.x< -3. || q.x>7. || abs(q.y)>5. {return vec3f(0.);}
    return glassColor(q,radius,m.chamber.z,m.chamber.y);
}
@fragment fn emberLight(m:Mote)->@location(0) vec4f {
    if occluded(m.clip) {discard;}
    return vec4f(chamberMote(m)*m.motion.w,0.);
}


// ---- look 18, fizzle: one flash, drawn as a red-hot burn that sputters out --------------------------------------
// Colour and texture follow the time since the flash (e.flash), not just the brightness: a white-gold strike, a red-hot
// burn cooling through orange to deep red, patchy sputtering as it dies, and a few fine sparks thrown in the first
// quarter second. The sputter depends on the ember's own seed and flash age only, so it is a character of each
// ember's dying light, not a shimmer over the swarm; it fades out below about 4 px.
fn labShape(look:u32)->vec4f {
    if look==18u {return vec4f(1.7,9.,8.,.03);}
    return lookShape(look);
}
fn fizzle(e:Ember)->vec3f {
    let amt=Cam[9].x;
    let rate=Cam[9].y;
    let spk=Cam[9].z;
    let cool=Cam[9].w;
    let tau=min(e.flash,3.);
    let heat=saturate(e.heat);
    let r=e.r;
    let len=length(e.d);
    // Temperature of the burn: above 1 is white-gold, .5 orange, .2 deep red.
    let T=1.25*exp(-tau/(.38*cool));
    // Sputter: irregular dips whose rate and depth fall with the glow.
    let ph=tau*(5.+20.*heat)*rate+e.seed*61.;
    let n=.6*noise2(vec2f(ph,e.seed*7.))+.4*noise2(vec2f(ph*2.7+9.1,e.seed*3.+1.));
    let depth=amt*smoothstep(.04,.25,tau)*saturate(1.6*heat);
    let flick=1.-depth*smoothstep(.2,.8,1.-n);
    // An irregular burning head that shrinks and mottles as it dies.
    let ang=atan2(e.d.y,e.d.x);
    let edge=noise2(vec2f(cos(ang),sin(ang))*1.6+vec2f(e.seed*13.,e.seed*5.));
    let rr=r*(.5+.32*heat)*(1.+.5*(edge-.5));
    let body=1.-smoothstep(rr-1.,rr+1.,len);
    let m=noise2(e.d/r*3.2+vec2f(e.seed*17.,e.seed*5.));
    let mottle=mix(1.,.45+1.1*m,(1.-heat)*detail(e));
    let q=e.d-e.axis*.18*r;
    let core=exp(-dot(q,q)/(.2*r*r))*smoothstep(.6,1.1,T);
    let halo=exp(-dot(e.d,e.d)/(5.8*r*r));
    let life=smoothstep(0.,.1,heat);
    var light=fire(T)*(body*mottle*flick*(.5+.9*heat)+.28*halo*heat)*life;
    light+=vec3f(1.,.88,.55)*core*1.2*heat*life;
    // Fine sparks thrown early, each its own direction, reach and life.
    for(var k=0;k<5;k++) {
        if f32(k)+.5>spk*5. {continue;}
        let hk=hash1(e.seed*91.7+f32(k)*13.3);
        let hk2=hash1(hk*7.7+3.1);
        let life2=.1+.16*hk2;
        if tau>=life2 {continue;}
        let u=tau/life2;
        let a=6.2831853*hk;
        let at=vec2f(cos(a),sin(a))*r*(1.3+4.2*hk2)*(1.-exp(-6.*u));
        let d=e.d-at;
        light+=vec3f(1.2,.85-.45*u,.4-.35*u)*exp(-dot(d,d)/1.1)*pow(1.-u,1.5)*(.5+.5*spk)*1.3;
    }
    return light;
}

// ---- guide rings: the glass's lathe, the throat and its spokes -------------------------
struct Line { @builtin(position) clip:vec4f, @location(0) tone:f32 }
const HOOPS=14u;
const SEGS=48u;
const MERID=16u;
const MSEG=14u;
fn bulbZ(k:u32,count:u32)->f32 {return -1.354-.773*f32(k)/f32(count);}
@vertex fn guide(@builtin(vertex_index) v:u32)->Line {
    var p=vec3f(0.);
    var tone=1.;
    let hoopVerts=HOOPS*SEGS*2u;
    let meridVerts=MERID*MSEG*2u;
    if v<hoopVerts {
        let k=v/(SEGS*2u);
        let j=(v/2u)%SEGS+(v&1u);
        let a=6.2831853*f32(j)/f32(SEGS);
        let z=bulbZ(k,HOOPS-1u);
        p=vec3f(wallAt(z)*vec2f(cos(a),sin(a)),z);
        tone=select(.55,1.,k==0u);
    }else if v<hoopVerts+meridVerts {
        let w=v-hoopVerts;
        let m=w/(MSEG*2u);
        let s=(w/2u)%MSEG+(w&1u);
        let a=6.2831853*f32(m)/f32(MERID);
        let z=bulbZ(s,MSEG);
        p=vec3f(wallAt(z)*vec2f(cos(a),sin(a)),z);
        tone=.4;
    }else{
        let w=v-hoopVerts-meridVerts;
        let a=6.2831853*f32(w/2u)/8.;
        p=vec3f(select(.05,.433,(w&1u)==1u)*vec2f(cos(a),sin(a)),-1.354);
        tone=.5;
    }
    var o:Line;
    o.clip=project(p);
    if o.clip.w<=NEAR {o.clip=vec4f(0.,0.,-1.,1.);}
    o.tone=tone;
    return o;
}
@fragment fn guideLight(l:Line)->@location(0) vec4f {
    if occluded(l.clip) {discard;}
    return vec4f(vec3f(.07,.1,.16)*l.tone*Cam[7].w,0.);
}

// ---- the eight arms: vertex pulled from the baked mesh, posed as fitted-mesh.wgsl poses them ----
struct ArmOut { @builtin(position) clip:vec4f, @location(0) world:vec3f }
fn armBend(z:f32)->f32 {
    if z<=1.354 || z>=2.194 {return 0.;}
    return .1*Vessel[11]*sin((z-1.354)*3.14159265/.84);
}
@vertex fn arm(@builtin(vertex_index) i:u32)->ArmOut {
    let a=ArmV[2u*i];
    let cs=vec2f(a.w,ArmV[2u*i+1u].x);
    let q=a.xyz+vec3f(armBend(a.z)-.472,0.,-1.354);
    let angle=.79*Cam[7].y;
    let r=q.x*cos(angle)+q.z*sin(angle);
    let world=vec3f(r*cs+q.y*vec2f(-cs.y,cs.x)+.472*cs,q.x*sin(angle)-q.z*cos(angle)-1.354);
    var o:ArmOut;
    o.clip=project(world);
    o.world=world;
    return o;
}
@fragment fn armColor(o:ArmOut)->@location(0) vec4f {
    let n0=normalize(cross(dpdx(o.world),dpdy(o.world)));
    let view=normalize(Cam[0].xyz-o.world);
    let n=select(-n0,n0,dot(n0,view)>=0.);
    let key=max(0.,dot(n,normalize(vec3f(-.3,.8,.5))));
    // The swarm lights the arms from inside: faces that look at the axis catch the fire.
    let toAxis=-normalize(vec3f(o.world.xy,0.)+vec3f(.0001,0.,0.));
    let fire=max(0.,dot(n,toAxis))*(.5*Vessel[7]+.9*Vessel[9]);
    let rim=pow(1.-saturate(dot(n,view)),4.);
    let metal=vec3f(.035,.037,.043)*(.35+key)+vec3f(.05,.06,.08)*rim;
    return vec4f(metal+vec3f(1.,.36,.09)*fire*.18,1.);
}

// ---- gas: a ray march through the bulb, standing in for the film's hotChamber ----------
@vertex fn full(@builtin(vertex_index) i:u32)->@builtin(position) vec4f {
    return vec4f(f32(i&1u)*4.-1.,f32(i&2u)*2.-1.,0.,1.);
}
fn hash3(p:vec3f)->f32 {
    var x=fract(p*.1031);
    x+=dot(x,x.yzx+33.33);
    return fract((x.x+x.y)*x.z);
}
fn vnoise(p:vec3f)->f32 {
    let i=floor(p);
    var f=fract(p);
    f=f*f*(3.-2.*f);
    let a=mix(mix(hash3(i),hash3(i+vec3f(1,0,0)),f.x),mix(hash3(i+vec3f(0,1,0)),hash3(i+vec3f(1,1,0)),f.x),f.y);
    let b=mix(mix(hash3(i+vec3f(0,0,1)),hash3(i+vec3f(1,0,1)),f.x),mix(hash3(i+vec3f(0,1,1)),hash3(i+vec3f(1,1,1)),f.x),f.y);
    return mix(a,b,f.z);
}
@fragment fn gas(@builtin(position) pos:vec4f)->@location(0) vec4f {
    let amount=Cam[6].z;
    if amount<=0. {return vec4f(0.);}
    let dims=Cam[4].xy;
    let ndc=(pos.xy/dims*2.-1.)*vec2f(1.,-1.);
    let f=Cam[3].xyz;
    let dir=normalize(f+ndc.x*Cam[1].w*Cam[0].w*Cam[1].xyz+ndc.y*Cam[0].w*Cam[2].xyz);
    let o=Cam[0].xyz;
    var lo=0.;
    var hi=8.;
    if abs(dir.z)<1.e-5 {
        if o.z< -2.127 || o.z> -1.354 {return vec4f(0.);}
    }else{
        let t1=(-2.127-o.z)/dir.z;
        let t2=(-1.354-o.z)/dir.z;
        lo=max(lo,min(t1,t2));
        hi=min(hi,max(t1,t2));
    }
    let a=dot(dir.xy,dir.xy);
    let b=dot(o.xy,dir.xy);
    let c=dot(o.xy,o.xy)-.433*.433;
    if a<1.e-8 {
        if c>0. {return vec4f(0.);}
    }else{
        let disc=b*b-a*c;
        if disc<=0. {return vec4f(0.);}
        let s=sqrt(disc);
        lo=max(lo,(-b-s)/a);
        hi=min(hi,(-b+s)/a);
    }
    // An arm in front of the gas cuts the ray at its own depth.
    let armDepth=textureLoad(Depth,vec2i(pos.xy),0);
    if armDepth<1. {
        let zView=NEAR/(1.-armDepth*(FAR-NEAR)/FAR);
        hi=min(hi,zView/max(.001,dot(dir,f)));
    }
    if hi<=lo {return vec4f(0.);}
    let steps=24;
    let ds=(hi-lo)/f32(steps);
    let jitter=fract(52.9829189*fract(dot(pos.xy,vec2f(.06711056,.00583715))));
    let heat=Vessel[9];
    let light=Vessel[7];
    let local=Cam[6].w;
    let wall=Cam[4].w;
    var sum=0.;
    for(var k=0;k<steps;k++) {
        let t=lo+(f32(k)+jitter)*ds;
        let p=o+dir*t;
        let r=length(p.xy);
        if r>=wallAt(p.z) {continue;}
        // Rolling convection: slow sheets with dark windows between them.
        let n=.65*vnoise(vec3f(p.xy*7.,p.z*5.-wall*.35))+.35*vnoise(vec3f(p.xy*15.,p.z*10.+wall*.5));
        let az=fract(atan2(p.y,p.x)/6.2831853+1.)*8.;
        let j=u32(az)&7u;
        let sector=mix(Vessel[12u+j],Vessel[12u+((j+1u)&7u)],fract(az));
        let ring=Vessel[36u+min(3u,u32(r*11.))];
        let cluster=sector*(.4+ring);
        let ambient=(.5*heat+.9*light)*(.55+.9*n);
        sum+=(ambient*(1.-local)+Cam[7].x*cluster*(.35+.9*n)*select(.45,1.,local>0.))*ds;
    }
    return vec4f(vec3f(1.,.3,.055)*sum*amount*.9,0.);
}

// ---- present: the film's display is a clamp and the sRGB encode ---------------------------
@fragment fn present(@builtin(position) pos:vec4f)->@location(0) vec4f {
    let c=saturate(textureLoad(Hdr,vec2i(pos.xy),0).rgb);
    return vec4f(select(c*12.92,1.055*pow(c,vec3f(1./2.4))-.055,c>vec3f(.0031308)),1.);
}
