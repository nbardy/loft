// Local X goes aft, Y up, Z across. The paired parts use the same half chart.
fn wheel(q:vec3f,r:f32,w:f32)->f32 {
    return length(vec2f(length(q.xy)-r,q.z))-w;
}
fn disk(q:vec3f,r:f32,w:f32)->f32 {
    return max(length(q.xy)-r,abs(q.z)-w);
}
fn turn(q:vec3f,a:f32)->vec3f {
    return tilt(q.xzy,a).xzy;
}
// One quadratic centreline for the bent timber, tapered ivory and cord sleeves.
fn bow(p:vec3f,a:vec3f,b:vec3f,c:vec3f,r:f32,s:f32)->f32 {
    var d=100.;
    var start=a;
    for(var i=1;i<=6;i++){
        let t=f32(i)/6.;
        let end=mix(mix(a,b,t),mix(b,c,t),t);
        d=min(d,sweep(p,start,end,mix(r,s,t-1./6.),mix(r,s,t)));
        start=end;
    }
    return d;
}
fn binding(p:vec3f,a:vec3f,b:vec3f,r:f32)->f32 {
    let axis=normalize(b-a);
    let t=dot(p-a,axis);
    let len=length(b-a);
    let step=len/5.;
    let ring=clamp(round(t/step),0.,5.)*step;
    return length(vec2f(length(p-a-axis*t)-r,t-ring))-.64*step;
}
fn sheave(p:vec3f,h:vec2f,r:f32)->vec2f {
    if carriesRider {
        // Bound rawhide rim over a timber cheek. Keep the metal cap
        // proud of the returning line, with the lacing tucked inside.
        var flange=addPart(h,wheel(p,r,.041),39.);
        flange=addPart(flange,disk(p,.914*r,.046),4.);
        flange=addPart(flange,wheel(p-vec3f(0,0,.047),.81*r,.009),15.);
        flange=addPart(flange,disk(p,.43*r,.083),15.);
        flange=addPart(flange,disk(p,.22*r,.101),4.);
        let angle=atan2(p.y,p.x+.000001);
        let spoke=round(1.27323954*angle)*.78539816;
        let tack=vec3f(.664*r*vec2f(cos(spoke),sin(spoke)),.046);
        return addPart(flange,length(p-tack)-.014,15.);
    }
    var hit=addPart(h,wheel(p,r,.066),7.);
    hit=addPart(hit,disk(p,.81*r,.055),4.);
    hit=addPart(hit,wheel(p-vec3f(0,0,.064),.67*r,.024),12.);
    return addPart(hit,disk(p,.30*r,.116),1.);
}

fn saddle(q:vec3f,base:vec2f,skin:f32)->vec2f {
    return {{SADDLE}}(q,base,skin,controls().x,rigShape(),carriesRider);
}

fn instruments(q:vec3f,base:vec2f)->vec2f {
    // Tilt the batter head towards the viewer and expose the tension ropes.
    // Drop the drum below the bearing surface so it cannot hide the leading paw.
    let centre=select(vec3f(.856,.332,1.146),vec3f(1.09,-.26,1.32),carriesRider);
    let drum=turn(tilt(q-centre,-.32),1.376);
    let r=length(drum.xy);
    let az=atan2(drum.y,drum.x+.000001);
    let z=abs(drum.z);
    let shell=.488-.33*drum.z*drum.z;
    var h=addPart(base,max(r-shell,z-.479),select(7.,13.,z>.45));
    h=addPart(h,length(vec2f(r-.441,z-.451))-.047,4.);
    h=addPart(h,length(vec2f(r-shell,z-.316))-.033,12.);
    let rope=abs(abs(fract(az*1.27324)-.5)-(.236+drum.z*.443))*.37;
    h=addPart(h,max(length(vec2f(rope,r-shell-.021))-.026,z-.46),12.);
    let support=vec3f(.8,-.191,1.247);
    h=addPart(h,sweep(q,support,vec3f(.88,-.062,.73),.111,.088),4.);
    h=addPart(h,sweep(q,support,vec3f(1.113,.031,1.284),.094,.089),7.);
    // Fold the trumpet outboard so the rider's tail can sweep over it.
    let horn=select(q-vec3f(1.15,.01,-.645),tilt(q-vec3f(.932,-.17,-.901),-1.20),carriesRider);
    if carriesRider {
        h=addPart(h,sweep(q,vec3f(.78,-.108,-.734),vec3f(1.17,-.294,-.899),.072,.047),7.);
    }
    let bell=vec3f(.48,1.243,.162);
    h=addPart(h,bow(horn,vec3f(-.26,-.26,0),vec3f(.419,.24,.13),bell,.061,.093),1.);
    let rim=tilt(horn-bell,-.08);
    h=addPart(h,max(abs(length(rim.xz)-.094-.39*rim.y)-.026,abs(rim.y-.12)-.133),4.);
    return addPart(h,binding(horn,vec3f(.292,.754,.14),vec3f(.413,.935,.16),.096),12.);
}

// One pivot in body coordinates. The line runs to this point in either light pass.
fn tiller() -> vec3f {return vec3f(-.901,6.93,.769);}
fn tillerBend()->vec3f {return tiller()+vec3f(-.829*rigShape().z,.136,.141);}
fn tillerTip()->vec3f {return tiller()+vec3f(-1.05*rigShape().z,.647,.12);}
// Hold the cord clear of the long fold. Use the local surface distance
// as a stop where a lip projects past the smooth span. A straight chord
// disappeared into the cheek as soon as the stretched side compressed.
fn jawLine(p:vec3f,skin:f32,a:vec3f,b:vec3f,ySag:f32,bowOut:f32,r:f32)->f32 {
    let t=saturate((p.x-a.x)/(b.x-a.x));
    let q=mix(a,b,t)+4.*t*(1.-t)*vec3f(0,ySag,bowOut);
    let outside=unite(p.z-q.z,skin-r-.009,.049);
    return length(vec3f(p.xy-q.xy,outside))-r;
}

fn steering(p:vec3f,base:vec2f,skin:f32,load:f32,side:f32)->vec2f {
    let cheek=vec3f(-4.76,3.04,1.134);
    let collar=vec3f(-5.48,4.09,.749);
    // The thick outer head of the shoulder passes under the struts
    // during recovery. Widen the frame with the animal, keeping the
    // pulleys, bindings and the line endpoints on the same frame.
    let offset=.248*{{ANATOMY}}().x;
    let lower=vec3f(-1.48,3.39,2.245+offset);
    let pivot=vec3f(-.81,5.53,2.041+offset);
    let guide=vec3f(-1.57,4.648,2.205+offset);
    let grip=tiller();
    var h=base;
    // The old tillers belong to the unmounted procession.
    if !carriesRider {
        h=addPart(h,bow(p,pivot,vec3f(-.22,6.545,1.34),grip,.145,.092),4.);
        h=addPart(h,binding(p,grip,grip+vec3f(-.288,.078,.033),.113),12.);
        h=addPart(h,binding(p,grip+vec3f(.125,-.194,.12),grip+vec3f(.244,-.386,.242),.123),12.);
        h=addPart(h,bow(p,grip,tillerBend(),tillerTip(),.114,.019),1.);
    }
    h=addPart(h,bow(p,pivot,vec3f(-.96,4.71,2.42),guide,.128,.107),4.);
    h=addPart(h,bow(p,guide,vec3f(-2.47,4.28,2.16),vec3f(-2.93,4.83,1.93),.112,.013),1.);
    h=addPart(h,binding(p,guide,guide+vec3f(-.239,-.081,-.029),.111),12.);
    let casing=select(7.,39.,carriesRider);
    h=addPart(h,bow(p,lower,vec3f(-.29,3.51,2.706+offset),pivot,.088,.136),casing);
    let basePin=vec3f(-.23,4.152,2.446+offset);
    h=addPart(h,bow(p,lower,vec3f(-.95,3.32,2.54+offset),basePin,.074,.106),4.);
    h=addPart(h,binding(p,lower+vec3f(.122,0,.052),lower+vec3f(.344,.026,.137),.086),12.);
    h=addPart(h,sweep(p,basePin,pivot,.122,.099),casing);
    if carriesRider {
        h=addPart(h,binding(p,mix(basePin,pivot,.57),mix(basePin,pivot,.676),.113),12.);
    }
    h=addPart(h,sweep(p,lower,guide,.039,.045),4.);
    h=addPart(h,sweep(p,pivot,vec3f(-.28,5.71,1.63),.12,.155),4.);
    h=sheave(p-pivot,h,.262);
    h=sheave(p-lower,h,.188);
    h=sheave(p-guide,h,.162);
    // Two tensioned jaw lines and a split return over the shoulder.
    // Invert the skin transform for the ring in the body frame.
    // The far ends of the two jaw lines stay on their shoulder sheaves.
    let pitch=headPitch();
    let muzzle=pairedHead(vec3f(p.xy,p.z*side),pitch);
    let pin=fromHead(vec3f(cheek.xy+vec2f(.112,0),side*(cheek.z+.029)));
    let anchor=vec3f(pin.xy,side*pin.z);
    let height=neckDepth(strideSettings().z);
    let top=.028+.541*height*smoothstep(.338,1.,load);
    let belly=.071+.821*height*smoothstep(.474,.986,load);
    h=addPart(h,jawLine(p,skin,anchor,guide,0.,top,.036),12.);
    let sag=.5*(2.814-.93*pitch)-.25*(anchor.y+lower.y);
    for(var i=0;i<2;i++){
        let delta=vec3f(0,-.067*f32(i),.018*f32(i));
        h=addPart(h,jawLine(p,skin,anchor+delta,lower+delta,sag,belly,.031),12.);
    }
    if carriesRider {
        // The contact patch moves with both cheeks. Keep the old
        // procession's silhouette and its material numbers independent.
        let wrap={{NOSEBAND}}(muzzle,skin);
        h=addPart(h,wrap.x,wrap.y);
    } else {
        h=addPart(h,bow(muzzle,cheek,vec3f(-5.13,3.808,1.152),collar,.092,.079),7.);
        h=addPart(h,sweep(muzzle,collar,vec3f(-5.48,4.33,0),.079,.085),7.);
        h=addPart(h,bow(muzzle,cheek,vec3f(-4.48,2.183,1.086),vec3f(-4.37,2.19,0),.089,.066),7.);
        h=addPart(h,wheel(muzzle-cheek,.149,.041),12.);
        h=addPart(h,disk(muzzle-cheek,.069,.077),4.);
    }
    let joint=vec3f(-.248,4.398,2.551+offset);
    h=addPart(h,sweep(p,joint,pivot,.058,.079),casing);
    h=addPart(h,sweep(p,joint,basePin,.076,.089),4.);
    h=sheave(p-joint,h,.144);
    h=addPart(h,sweep(p,joint,joint-vec3f(.066,.746,0),.035,.04),12.);
    let plumb=tilt(p-joint+vec3f(.066,.898,0),.22);
    h=addPart(h,egg(plumb,vec3f(.174,.313,.135)),4.);
    return addPart(h,wheel(plumb.xzy,.138,.034),12.);
}
const carriesRider = {{RIDDEN}}u == 1u;
// Inverse rigid frame for the wooden platform. The padded blanket absorbs
// the small lift below it. The two hooks move in the skull frame.
fn onDeck(p:vec3f)->vec3f {
    if !carriesRider {return p-mount();}
    let phase=6.2831853*(controls().x+.21);
    let q=p-mount()-vec3f(0,.031*cos(2.*phase-.57),.046*sin(phase));
    let roll=tilt(q.zyx,.048*sin(phase+.18)).zyx;
    return tilt(roll,.029*sin(2.*phase-.71));
}
fn hookEye(side:f32,pull:f32)->vec3f {
    return fromHead({{ANCHOR}}(side,pull));
}
fn harness(world:vec3f,skin:f32)->vec2f {
    let p=vec3f(world.xy,abs(world.z));
    let station=onDeck(world);
    let q=vec3f(station.xy,abs(station.z));
    var h=vec2f(10.,0.);
    let pitch=headPitch();
    let skull=headFrame(world,pitch);
    let muzzle=block(skull-vec3f(-6.66,3.93,0),vec3f(1.36,1.94,1.5),.04);
    if muzzle<.14 {
        let band={{HORN_BAND}}(skull,skin,controls().w,pitch,carriesRider,controls().x);
        h=addPart(h,band.x,band.y);
    } else {h.x=min(h.x,muzzle);}
    if carriesRider {
        let forehead=block(skull-vec3f(-4.31,5.36,0),vec3f(1.05,1.02,1.04),.06);
        if forehead<.12 {
            let side=select(-1.,1.,skull.z>0.);
            let hook={{HOOK}}(skull,side,wirePull(side),skin);
            h=addPart(h,hook.x,hook.y);
        } else {h.x=min(h.x,forehead);}
    }
    // Include the distance to each bound before skipping its contents.
    let gear=block(q,vec3f(2.81,5.07,3.18),.01);
    if gear<.22 { h=saddle(q,h,skin); }
    else { h.x=min(h.x,gear); }
    let reach=select(1.11,1.85,carriesRider);
    let music=block(station-vec3f(.95,.42,0),vec3f(reach,1.32,2.12),.01);
    if music<.2 { h=instruments(station,h); }
    else { h.x=min(h.x,music); }
    let lines=block(p-vec3f(-2.79,4.91,1.418),vec3f(3.17,3.12,1.76),.01);
    // The left and right cable spans meet different shoulders. Read
    // the phase before reflecting the hardware across the sagittal plane.
    if lines<.18 { h=steering(p,h,skin,shoulderLoad(legPhase(world,true)+.046),select(-1.,1.,world.z>0.)); }
    else { h.x=min(h.x,lines); }
    return h;
}
fn rhinoField(q:vec3f)->vec2f {return dressedField(q,animal(q));}
fn dressedField(q:vec3f,body:vec2f)->vec2f {
    let gear=harness(q,body.x);
    var h=addPart(body,gear.x,gear.y);
    if controls().y>.5 {h=marcher(q,h);}
    return h;
}

{{RIDER}}
fn inspectionMode()->f32 {return {{INSPECTION}}();}
fn scene(q:vec3f)->vec2f {
    // Exclude the saddle in both passes. Its shadow can look like a crease.
    if inspectionMode()>3.5 {return animal(q);}
    return {{FIELD}}(q);
}
