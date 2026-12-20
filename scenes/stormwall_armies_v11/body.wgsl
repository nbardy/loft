fn join(a:f32,b:f32,k:f32)->f32 {
    let h=max(k-abs(a-b),0.)/k;
    return min(a,b)-k*h*h*h/6.;
}
fn cut(a:f32,b:f32,k:f32)->f32 {return -join(-a,b,k);}
fn egg(p:vec3f,r:vec3f)->f32 {
    let q=p/r;
    return length(q)*(length(q)-1.)/max(.0001,length(q/r));
}
fn roll(p:vec3f,a:f32)->vec3f {
    return vec3f(p.x*cos(a)+p.y*sin(a),p.y*cos(a)-p.x*sin(a),p.z);
}
fn limb(p:vec3f,a:vec3f,b:vec3f,r:f32,s:f32)->f32 {
    let v=b-a;
    let t=saturate(dot(p-a,v)/dot(v,v));
    return length(p-a-v*t)-mix(r,s,t);
}
fn groove(x:f32,w:f32)->f32 {return 1.-smoothstep(0.,w,abs(x));}
fn collar(p:vec3f)->f32 {
    return p.x+1.084+.38*(p.y-1.2)-.093*sin(5.4*(p.y-1.15))+.009*sin(p.y*22.+p.z*9.);
}
fn animal(pos:vec3f,world:vec3f,withAprons:bool)->vec2f {
    // The rigid foot chart must never pull down the belly, tack or dewlap.
    let torso=select(pos,trunk(world),world.x<-.06);
    var p=vec3f(torso.xy,sqrt(torso.z*torso.z+.000001));
    // Fade beyond the widest shield. A hard cutoff through the lip tears its normals.
    if p.y>.014 && p.y<2.25 && p.z<1.12 && abs(p.x)<3.1 {
        let k=smoothstep(.014,.14,p.y)*(1.-smoothstep(.96,1.12,p.z))
             *(1.-smoothstep(2.09,2.25,p.y))*(1.-smoothstep(2.76,3.1,abs(p.x)));
        let w=grain3(pos*vec3f(7.,11.,8.))-.5;
        let r=grain3(pos*vec3f(36.,43.,38.))-.5;
        p+=k*vec3f(.014*w+.002*r,.009*w+.002*r,.013*w+.003*r);
    }
    p.y-=.104*smoothstep(1.24,2.51,-pos.x);
    var d=egg(p-vec3f(.22,1.183,0),vec3f(1.375,.758,.694));
    d=join(d,egg(roll(p-vec3f(1.012,1.322,0),-.21),vec3f(.795,.773,.612)),.26);
    d=join(d,egg(roll(p-vec3f(-.615,1.38,0),.16),vec3f(.693,.796,.608)),.32);
    d=join(d,egg(roll(p-vec3f(-1.045,1.36,0),.53),vec3f(.702,.542,.493)),.32);
    var mat=0.;
    var keratinWeight=0.;
    let side=select(-1.,1.,pos.z>0.);
    if p.y<2.54 {
        let b=vec3f(1.28-.065*side,0,.397);
        let heel=vec3f(1.345-.068*side,.505,.396);
        let pose=forePose(side);
        let w=vec3f(world.xy,abs(world.z));
        let ankle=padSpace(w,pose);
        let fore=forearm(w,p,pose);
        var hind=egg(roll(p-vec3f(1.12,1.236,.344),-.22),vec3f(.474,.641,.296));
        hind=join(hind,limb(p,heel,vec3f(.936,.885,.383),.166,.258),.19);
        hind=join(hind,limb(p,heel,b+vec3f(0,.175,0),.146,.139),.071);
        hind=join(hind,egg(p-heel,vec3f(.171,.163,.156)),.085);
        let joint=p-heel;
        hind=join(hind,flexPad(roll(joint-vec3f(.034,-.015,.081),.32),vec3f(.136,.112,.112)),.063);
        d=join(d,min(fore,hind),.169);
        let front=world.x<0.;
        let sole=select(p-b,ankle,front);
        if sole.y<.53 {
            let load=1.-smoothstep(.002,.068,footfall(side,select(0.,1.,front)).y);
            let paw=foot(sole,load);
            d=join(join(d,paw.x,.045),anklePads(sole,load),.055);
            if paw.x<=d+.001 {mat=paw.y;}
            if abs(d)<.018 && mat==0. {
                d-=.34*bosses(sole,groove(sole.y-.27,.241)*smoothstep(.03,.16,length(sole.xz)));
            }
        }
    }
    if withAprons {d=mantle(p,foldLoad(world),d);}
    if p.x>1.04 {
        let q=pos-vec3f(1.697+.171*sin(clamp(1.69-pos.y,0.,.9)*2.7),0,.24*(1.68-pos.y));
        let ridge=.0016*sin(138.*q.y+6.*grain3(q*18.));
        let tail=ridge+limb(q,vec3f(0,1.68,0),vec3f(0,.717,0),.061,.024);
        d=join(d,tail,.055);
        let brush=roll(q-vec3f(0,.655,0),.23);
        let fibre=vec3f(brush.x*153.+sin(23.*brush.y),brush.y*8.,brush.z*157.);
        let tuft=egg(brush,vec3f(.043,.157,.05))+.035*(grain3(fibre)-.48);
        if tuft<d {mat=4.;d=tuft;}
    }
    return skull(p,d,mat,keratinWeight,torso.z);
}
