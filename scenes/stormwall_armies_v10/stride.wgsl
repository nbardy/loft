// Positive Z is the camera side at profile. Rear swing leads the
// ipsilateral forefoot by just over a quarter cycle.
fn footfall(side:f32,front:f32)->vec3f {
    let cycle=walk().x+.113+.25*(1.-side);
    let rise=walk().y;
    return mix(stanceSwing(cycle+.295,.36,.89,.70*rise),
               stanceSwing(cycle,.36,.89,rise),front);
}

fn trunk(p:vec3f)->vec3f {
    let cycle=phase();
    let side=2.*smoothstep(-.39,.39,p.z)-1.;
    let neck=smoothstep(.97,2.26,-p.x);
    let rib=groove(p.x-.12,1.02)*groove(p.y-1.18,.87);
    let shoulder=groove(p.x+.79,.89)*groove(p.y-1.18,.85);
    let hip=groove(p.x-1.19,.95)*groove(p.y-1.12,.86);
    let rollChest=cycle.x*side;
    let rollHip=side*(.38*cycle.x-.925*cycle.y);
    let breath=cycle.y*cycle.x*2.;
    let sag=(.016+.015*breath)*rib*(1.-smoothstep(.64,1.05,p.y));
    let delta=vec3f(-.102*shoulder*rollChest+.108*hip*rollHip,
        -.046*shoulder*rollChest+.035*hip*rollHip+.084*neck*cycle.y+sag+.014*breath,
        .115*neck*cycle.y-.032*side*rib*breath+.039*cycle.x);
    return p+smoothstep(.37,.86,p.y)*delta;
}

// The ankle and wrist share a rigid chart during recovery. Carry the
// wrist forward as the toes tip down, compensating for sole clearance.
struct ForePose {
    pad: vec3f,
    wrist: vec3f,
    elbow: vec3f,
    angle: f32,
    flex: f32,
}
fn forePose(side:f32)->ForePose {
    let step=footfall(side,1.);
    let angle=.83*step.z;
    let pivot=vec3f(-.773+.035*side+step.x,.175+step.y+.071*step.z,.401);
    let wrist=pivot+roll(vec3f(-.005-.016*side,.367,.014),-angle)
        -vec3f(.45*step.x*(1.-step.z),0,0);
    // A weight-bearing elbow follows the carpus until the shoulder
    // limits its reach. Recovery frees it to swing back under the apron.
    let loaded=clamp(wrist.x+walk().w,-.81,-.57);
    let elbow=vec3f(mix(loaded,-.554,step.z),.873+.031*step.z,.423+.013*step.z);
    return ForePose(pivot,wrist,elbow,angle,step.z);
}
fn padSpace(p:vec3f,pose:ForePose)->vec3f {
    return roll(p-pose.pad,pose.angle)+vec3f(0,.175,0);
}

fn rest(p:vec3f)->vec3f {
    let base=trunk(p);
    if p.y>1.18 {return base;}
    if p.x<-.06 {
        let side=select(-1.,1.,p.z>0.);
        let pose=forePose(side);
        let local=padSpace(vec3f(p.xy,abs(p.z)),pose);
        let foot=vec3f(local.x-.773+.035*side,local.y,p.z);
        let wristOffset=vec3f(-.778+.019*side,.542,.415)-pose.wrist;
        let elbowOffset=vec3f(-.658,.873,.423)-pose.elbow;
        let arm=p+mix(wristOffset,elbowOffset,smoothstep(pose.wrist.y,pose.elbow.y,p.y));
        let joint=mix(foot,arm,smoothstep(.27,.555,local.y));
        let socket=mix(pose.wrist.x,pose.elbow.x,smoothstep(pose.wrist.y,pose.elbow.y,p.y));
        let span=mix(abs(local.x),abs(p.x-socket),smoothstep(.27,.55,local.y));
        let weight=(1.-smoothstep(.18,.36,span))*(1.-smoothstep(.71,1.02,p.y))
            *smoothstep(.07,.16,abs(p.z));
        return mix(base,joint,weight);
    }
    let side=2.*smoothstep(-.12,.12,p.z)-1.;
    let step=mix(footfall(-1.,0.),footfall(1.,0.),.5+.5*side);
    let anchor=1.28-.065*side;
    // The two feet never enter the central strip. Keep the leg driver
    // out of the girths and bib, especially when a hoof passes the belly.
    let distal=1.-smoothstep(.24,.62,p.y);
    let socket=1.18;
    let span=abs(p.x-mix(socket,anchor+step.x,distal));
    // Keep the trailing hock inside the translation field as it clears the rump.
    let hock=groove(p.y-.56,.45)*smoothstep(1.14,1.46,p.x);
    let mask=1.-smoothstep(.172+.18*distal,.412+.23*distal,span-.26*hock);
    let weight=mask*smoothstep(.115,.19,abs(p.z));
    let height=p.y-weight*step.y*(1.-smoothstep(.285,1.015,p.y));
    let follow=1.-smoothstep(.12,1.05,height);
    let flex=groove(height-.516,.432)*step.z;
    let shift=step.x*follow+.019*flex;
    let q=vec3f(p.x-anchor-weight*shift,height-.135,p.z);
    let tilt=weight*step.z*(-.102)*(1.-smoothstep(.11,.365,height));
    let r=roll(q,tilt)-q;
    return base+vec3f(-weight*shift+r.x,height-p.y+r.y,0.);
}

// Use the trunk contribution to the inverse Jacobian so swinging feet
// cannot induce false compression in the belly. Tangents follow ribs.
fn foldLoad(world:vec3f)->vec2f {
    let h=vec3f(.018,0,0);
    let m=trunk(world);
    let jx=(trunk(world+h)-m)/h.x;
    let jy=(trunk(world+h.yxz)-m)/h.x;
    let strain=stripStrain(jx,jy);
    return walk().z*clamp(vec2f(5.2*strain.x,3.6*strain.y),vec2f(-1),vec2f(1));
}
