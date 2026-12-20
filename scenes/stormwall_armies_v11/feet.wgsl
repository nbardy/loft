// Broad central digit and two oblique side digits. Keep each wall buried
// in a separate bulb before joining the bulbs to the shared heel.
fn foot(p:vec3f,load:f32)->vec2f {
    let cfg=footControls();
    let spread=cfg.x*(.97+.03*load);
    let flare=1.-smoothstep(.018,.249,p.y);
    let sole=length(vec2f(p.x+.012*flare,p.z*1.045))-.149-.061*flare;
    var d=max(sole,p.y-.297);
    // Higher cuticle at the centre, turning down at the two nail corners.
    let crown=.004*sin(39.*p.z+.3)+.002*sin(84.*p.z);
    let middle=loadedDigit(p+vec3f(.192,crown,.004),vec3f(.114,.105,.098*spread),cfg.y);
    let outer=vec3f(p.x+.119-.039*p.z,p.y,abs(p.z)-.138);
    var q=roll(outer.xzy,-.82).xzy;
    q.y+=.12*q.z+.0025*sin(57.*q.z);
    let side=loadedDigit(q,vec3f(.102,.091+.023*p.z,.084*spread),cfg.y);
    let toes=join(middle.x,side.x,.025);
    d=join(d,toes,.057);
    let wall=min(middle.y,side.y);
    // The tag must follow the winning distance through the sole rounding.
    return vec2f(hangingHem(min(d,wall),-.006-p.y,.022),select(0.,3.,wall<d));
}

fn anklePads(p:vec3f,load:f32)->f32 {
    let h=p.y+.19*p.x-.13*p.z+.011*sin(20.*p.z+7.*p.x);
    let gain=.011*load-.007;
    let lower=egg(vec3f(p.x+.044,h-.201,p.z-.019),vec3f(.14+gain,.068,.15));
    let top=egg(vec3f(p.x+.037,h-.279+.16*p.z,p.z+.027),vec3f(.13+gain,.067,.14));
    let side=egg(vec3f(p.x-.025,p.y-.307-.28*p.x,p.z-.076),vec3f(.127,.073,.087+gain));
    return join(join(lower,top,.03),side,.044);
}

// Signed plan distance to the pad and splayed digits, in the same
// inverse-pose coordinates as the skin. A lifted foot stops pushing soil.
fn track(g:vec3f)->vec2f {
    let p=rest(vec3f(g.x,0,g.z));
    let c=select(vec2f(-.773+.035*sign(p.z),.401),vec2f(1.28-.065*sign(p.z),.397),p.x>0.);
    let q=vec2f(p.x,abs(p.z))-c;
    let heel=length(q+vec2f(.012,0))-.209;
    let toe=length(q+vec2f(.192,.004))-.108;
    let side=length(vec2f(q.x+.119-.039*q.y,abs(q.y)-.138))-.097;
    return vec2f(join(heel,min(toe,side),.061),1.-smoothstep(.005,.068,-p.y));
}

// Build the triceps and extensor as a tapered plane before blending the
// shoulder. Clipping the compound arm later would also shave the wrist.
fn forearm(w:vec3f,p:vec3f,pose:ForePose)->f32 {
    let elbow=pose.elbow;
    let e=w-elbow;
    let j=w-pose.wrist;
    let cap=egg(roll(e,.30),vec3f(.206,.161,.223));
    let shaft=limb(w,pose.wrist,elbow,.181,.212);
    let plane=e.z-.194-.058*e.y+.096*e.x;
    let upper=hangingHem(join(cap,shaft,.092),plane,.057);
    var arm=egg(roll(p-vec3f(-.687,1.303,.376),-.16),vec3f(.388,.555,.294));
    arm=join(arm,upper,.119);
    arm=join(arm,limb(w,pose.pad,pose.wrist,.161,.18),.09);
    arm=join(arm,egg(roll(j,.23),vec3f(.195,.179,.182)),.086);

    // Measure actual hinge closure. With straight links dot=1 and the
    // lips lie inside the extensor. They fan out on the posterior side.
    let up=normalize(elbow-pose.wrist);
    let down=normalize(pose.wrist-pose.pad);
    let closing=saturate(walk().z*smoothstep(.07,.79,1.-dot(up,down)));
    let q=roll(j,.52*pose.angle);
    let crease=q.y-.18*q.x+.12*q.z+.011*sin(24.*q.x+7.*q.z);
    // Sink the pads completely in extension. A shrinking radius alone
    // left the tips visible as a pair of isolated marks in support.
    let relax=1.-closing;
    let pad=egg(vec3f(q.x-.097,crease+.046,q.z-.135+.051*relax),vec3f(.127,.052,.064));
    let branch=egg(vec3f(q.x-.119,crease+.139-.39*q.z+.15*q.x,q.z-.127+.054*relax),vec3f(.087,.039,.061));
    let folds=join(pad,branch,.026)+.063*relax;
    let skin=join(arm,folds,.039);
    if abs(skin)<.021 {
        let flexion=groove(q.y+.044,.196)*smoothstep(.075,.18,q.z);
        return skin-.31*bosses(q,flexion);
    }
    return skin;
}
