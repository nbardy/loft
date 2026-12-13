{{NOISE_SRC}}
@vertex fn screen(@builtin(vertex_index) i:u32) -> @builtin(position) vec4f {
    return vec4f(array(vec2f(-1,-1),vec2f(3,-1),vec2f(-1,3))[i],0,1);
}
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
// The front horn sweeps forward from a wide boss, then curls back at the tip.
fn shaft(p:vec3f,h:f32)->vec3f {
    let t=saturate(p.y/h);
    let bend=select(.10,-.34,h>.5);
    return vec3f(p.x-h*t*(bend+.24*t*t),p.y-h*t,p.z+.015*t*t);
}
fn horn(p:vec3f,h:f32,r:f32)->f32 {
    let t=saturate(p.y/h);
    let q=shaft(p,h);
    return length(q*vec3f(.94,1,1))-(r*pow(1.-t,1.32)+.017);
}
// Square front wall, rounded corners and a lip of skin above each nail.
fn nail(q:vec3f,r:vec3f)->f32 {
    let crown=q.y+3.9*q.z*q.z+.004*sin(103.*q.z+q.x*14.);
    let v=abs(vec3f(q.x-.35*q.y,crown,q.z))-r+.038;
    return length(max(v,vec3f(0)))+min(max(v.x,max(v.y,v.z)),0.)-.038;
}
fn foot(p:vec3f)->vec2f {
    let q=vec3f(p.xy,abs(p.z));
    let flare=1.-smoothstep(.018,.235,p.y);
    let a=vec2f(p.x+.034*flare,p.z*1.04);
    let sole=length(a)-.15-.067*flare;
    var d=max(sole,p.y-.31);
    let lateral=roll((q-vec3f(-.116,.025,.121)).xzy,-.74).xzy;
    let center=q-vec3f(-.166,.028,0);
    let flesh=min(egg(center,vec3f(.096,.099,.09)),egg(lateral,vec3f(.084,.087,.074)));
    d=join(d,flesh,.038);
    let keratin=min(nail(center,vec3f(.108,.059,.076)),nail(lateral,vec3f(.101,.054,.062)));
    return vec2f(cut(min(d,keratin),p.y+.009,.024),select(0.,3.,keratin<d));
}
fn pleat(x:f32,w:f32)->f32 {
    return groove(x,w*.42)-.59*groove(x+w*.67,w)-.19*groove(x-w*.55,w*.72);
}
fn collar(p:vec3f)->f32 {
    return p.x+1.084+.38*(p.y-1.2)-.093*sin(5.4*(p.y-1.15))+.009*sin(p.y*22.+p.z*9.);
}
fn animal(pos:vec3f)->vec2f {
    var p=vec3f(pos.xy,sqrt(pos.z*pos.z+.000001));
    // Lift the nose a little, leaving the throat attached to the chest.
    if p.y>.014 && p.y<2.25 && abs(p.z)<.84 && abs(p.x)<2.81 {
        let k=smoothstep(.014,.14,p.y);
        let w=grain3(pos*vec3f(7.,11.,8.))-.5;
        let r=grain3(pos*vec3f(36.,43.,38.))-.5;
        p+=k*vec3f(.014*w+.002*r,.009*w+.002*r,.013*w+.003*r);
    }
    p.y-=.104*smoothstep(1.24,2.51,-pos.x);
    var d=egg(p-vec3f(.22,1.183,0),vec3f(1.375,.758,.694));
    d=join(d,egg(p-vec3f(1.025,1.29,0),vec3f(.782,.705,.63)),.37);
    d=join(d,egg(roll(p-vec3f(-.615,1.38,0),.16),vec3f(.693,.735,.608)),.32);
    d=join(d,egg(roll(p-vec3f(-1.045,1.36,0),.53),vec3f(.702,.542,.493)),.32);
    var mat=0.;
    var keratinWeight=0.;
    let side=select(-1.,1.,pos.z>0.);
    if p.y<2.54 {
        let f=vec3f(-.773+.083*side,0,.401);
        let b=vec3f(1.28-.134*side,0,.397);
        let knee=vec3f(-.756+.084*side,.542,.415);
        let heel=vec3f(1.345-.123*side,.505,.396);
        var fore=egg(roll(p-vec3f(-.674,1.217,.376),-.16),vec3f(.406,.649,.309));
        fore=join(fore,limb(p,knee,vec3f(-.581,.96,.392),.165,.236),.184);
        fore=join(fore,limb(p,knee,f+vec3f(0,.183,0),.16,.145),.066);
        fore=join(fore,egg(p-knee,vec3f(.182,.165,.171)),.062);
        var hind=egg(roll(p-vec3f(1.12,1.236,.367),-.22),vec3f(.489,.64,.327));
        hind=join(hind,limb(p,heel,vec3f(.936,.885,.383),.166,.258),.19);
        hind=join(hind,limb(p,heel,b+vec3f(0,.175,0),.146,.139),.071);
        hind=join(hind,egg(p-heel,vec3f(.171,.163,.156)),.085);
        d=join(d,min(fore,hind),.226);
        if p.y<.53 {
            let paw=select(foot(p-f),foot(p-b),p.x>0.);
            d=join(d,paw.x,.042);
            mat=paw.y;
            let band=p.y+.026*sin(p.x*13.+p.z*6.)+.009*sin(31.*p.z-22.*p.x);
            d+=.006*pleat(band-.236,.023)+.004*pleat(band-.19+.023*sin(p.x*16.),.018)+.003*pleat(band-.29,.022);
        }
    }
    // The collar follows the scapula, opening out into the brisket.
    let u=collar(p)+.006*sin(25.*p.y+7.*p.z);
    let hip=p.x-.735+.18*sin(3.7*(p.y-.69))+.014*sin(15.*p.y)+.008*sin(22.*p.y+7.*p.z);
    let elbow=p.x+.327-.096*cos(6.*(p.y-.67))+.047*sin(7.*p.y);
    d-=.033*groove(p.x+.72-.16*sin(4.*p.y),.34)*groove(p.y-1.17,.48)*smoothstep(.3,.59,p.z);
    d+=.011*pleat(p.y-.85+.117*sin(5.4*p.x+.09)+.019*sin(p.x*13.),.112)*groove(p.x+.66,.26)*smoothstep(.42,.61,p.z);
    d+=smoothstep(.56,.93,p.y)*smoothstep(.22,.48,p.z)*(
        // Tension straightens the neck creases within the loaded ribbon.
        mix(.045,1.,smoothstep(.052,.148,abs(throat(pos))))*(.03*pleat(u,.112)+.023*pleat(u+.117+.042*sin(5.*p.y),.057)
       +.009*pleat(u-.116+.042*sin(9.*p.y),.05)*groove(p.y-1.32,.57))
       +mix(.05,1.,smoothstep(.058,.148,abs(waist(pos))))*(.033*pleat(hip,.089)*groove(p.y-.88,.82)
       + .019*pleat(hip+.111,.042)*groove(p.y-.83,.39)
       +.028*pleat(elbow,.075)*groove(p.y-.835,.56)
       +.01*pleat(elbow-.085+.032*sin(p.y*7.),.042)*groove(p.y-.88,.39)));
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
    if p.x<-.49 {
        var head=egg(roll(p-vec3f(-1.641,1.156,0),.408),vec3f(.615,.478,.408));
        head=join(head,egg(roll(p-vec3f(-1.94,1.041,0),.31),vec3f(.581,.334,.323)),.18);
        head=join(head,egg(roll(p-vec3f(-1.832,.852,0),.29),vec3f(.593,.237,.309)),.139);
        let sn=p-vec3f(-2.338,.84,0);
        let box=abs(roll(sn,.12))-vec3f(.107,.064,.169);
        head=join(head,length(max(box,vec3f(0)))+min(0.,max(box.x,max(box.y,box.z)))-.152,.11);
        head=join(head,egg(sn+vec3f(-.037,.175,0),vec3f(.239,.104,.287)),.048);
        let hook=groove(sn.z,.218)*smoothstep(.04,.23,-sn.x);
        let lip=sn.y+.11+.047*hook-.144*sn.x+.013*sin(sn.x*19.)+.005*sin(33.*sn.z+8.*sn.x);
        let corner=groove(sn.x-.129,.134);
        head-=(.039*groove(lip-.042,.094)+.013*groove(lip+.041,.054))*(1.-smoothstep(.052,.205,sn.x));
        head+=.011*pleat(lip+.046,.043)*groove(sn.x-.07,.25);
        head+=.017*pleat(lip-.02,.049)*corner;
        let seam=length(vec2f(lip,max(sn.x-.15,0.)))-.002-.006*corner;
        head=cut(head,max(seam,-head-.017-.012*corner),.016);
        let nose=roll(sn-vec3f(-.119,.058,.294),.21);
        head=join(head,egg(nose,vec3f(.153,.117,.099)),.036);
        let nares=nose-vec3f(-.043,-.026,.053);
        let edge=length(vec2f(nares.x*.74,nares.y+.011*sin(26.*nares.x)));
        head-=.014*groove(edge-.075,.031)*groove(nares.z,.084);
        head=cut(head,egg(nares,vec3f(.093,.06,.149)),.022);
        head=join(head,egg(nares-vec3f(.042,-.038,-.039),vec3f(.044,.032,.068)),.018);
        head=join(head,egg(roll(sn-vec3f(-.145,.091,.087),.31),vec3f(.103,.133,.152)),.092);
        let bridge=sn.y-.155-.24*sn.x+.036*sin(10.*sn.z+sn.x*4.);
        head+=groove(sn.x+.123,.297)*(.008*pleat(bridge,.041)+.005*pleat(bridge-.049,.032));
        head+=groove(sn.x-.076,.174)*.011*pleat(sn.y+.018-.33*sn.x,.038);
        let eye=p-vec3f(-1.91,1.226,.346);
        head=cut(head,egg(eye,vec3f(.158,.094,.024)),.054);
        head=join(head,egg(roll(eye-vec3f(.018,.061,-.019),.24),vec3f(.15,.057,.069)),.065);
        head=join(head,egg(eye+vec3f(0,.016,.01),vec3f(.117,.063,.049)),.073);
        head=cut(head,egg(roll(eye,.12)-vec3f(0,0,.039),vec3f(.059,.023,.05)),.01);
        let orbit=length(vec2f(eye.x*.75,eye.y+.005));
        head+=smoothstep(-.028,.06,-eye.y)*(.0035*pleat(orbit-.081,.032)+.003*pleat(orbit-.115+.014*sin(22.*eye.x),.028));
        head=join(head,egg(p-vec3f(-2.352,1.05,0),vec3f(.256,.205,.247)),.097);
        d=join(d,head,.14);
        let iris=length(eye-vec3f(0,0,-.008))-.048;
        if iris<d {mat=2.;d=iris;}
        // Hollow, flared pinnae, tilted out from the crown.
        let ear=roll((p-vec3f(-1.402,1.655,.333)).zyx,.99);
        let e=vec3f(ear.x,ear.y+.017*sin(19.*ear.x),ear.z-.38*ear.x+.034*sin(12.*ear.x)+.014*sin(23.*ear.y));
        var shell=egg(e,vec3f(.236,.117+.097*clamp(e.x,-.23,.23),.087));
        shell=cut(shell,egg(e-vec3f(.043,0,-.067),vec3f(.185,.087+.095*clamp(e.x,-.23,.23),.104)),.017);
        let fray=grain3(vec3f(e.x*53.,e.y*207.,e.z*184.));
        shell-=.005*fray*smoothstep(.107,.216,e.x);
        d=join(d,shell,.062);
        let frontHorn=horn(p-vec3f(-2.345,1.087,0),.795,.219);
        let rearHorn=horn(p-vec3f(-2.067,1.322,0),.43,.149);
        let h=min(frontHorn,rearHorn);
        // Project fibres from the winning horn even where the bases overlap.
        if h<d+.066 {
            mat=select(1.,5.,rearHorn<frontHorn);
            keratinWeight=smoothstep(-.066,.071,d-h);
        }
        d=join(d,h,.144);
    }
    return vec2f(d,mat+keratinWeight*.25);
}
// Rest-space fittings. All lengths in metres.
fn rest(p:vec3f)->vec3f {
    let angle={{SHOT}}().y*2.0943951;
    let a=sin(angle-.60459979*sin(angle));
    let side=sin(2.9*p.z);
    let flex=1.-smoothstep(.16,1.29,p.y);
    let neck=smoothstep(.92,2.52,-p.x);
    let breath=groove(p.x-.1,1.04)*groove(p.y-1.14,.92);
    return p+a*vec3f(.139*flex*side*cos(2.8*p.x)+.042*side*neck,
       .114*neck+.027*breath*side,.148*neck-.025*breath*side+.19*smoothstep(1.55,1.85,p.x)*flex);
}
fn waist(p:vec3f)->f32 {return abs(p.x-.155)-.26;}
fn throat(p:vec3f)->f32 {return p.x+1.257-.30*(p.y-1.4);}
fn pinch(p:vec3f)->f32 {
    let u=min(abs(waist(p)),abs(throat(p)));
    return smoothstep(.31,.51,p.y)*(.012*groove(u,.08)-.008*groove(u-.073,.039));
}
fn plate(d:f32,trim:f32,offset:f32,w:f32,b:f32)->f32 {
    let wall=abs(d-offset-w*.5)-w*.5;
    return max(max(trim,wall),.7071*(wall+trim+b));
}
fn rect(q:vec2f,r:vec2f,b:f32)->f32 {
    let a=abs(q)-r+b;
    return length(max(a,vec2f(0)))+min(max(a.x,a.y),0.)-b;
}
fn nearer(a:vec2f,d:f32,id:f32)->vec2f {return select(a,vec2f(d,id),d<a.x);}
fn hem(p:vec3f)->f32 {return p.y-1.164+.074*p.x+.013*cos(19.*p.x)+.004*sin(49.*p.x);}
fn quilt(p:vec3f)->f32 {
    let y=p.y-.45*abs(p.z);
    return max(abs(cos(19.*p.x+14.*y)),abs(cos(19.*p.x-14.*y)));
}
fn brow(p:vec3f)->f32 {return p.y-1.395-.23*(p.x+1.92);}
fn drumSpace(p:vec3f)->vec3f {return p-vec3f(.155,2.332,0);}
fn rig(p:vec3f)->vec2f {
    let q=drumSpace(p);
    let rail=vec2f(q.y+.259,abs(q.z)-.138);
    let wood=max(rect(rail,vec2f(.054,.049),.018),abs(q.x)-.407);
    let coil=abs(abs(waist(p))-.022)-.011;
    let wrap=length(vec2f(coil,rect(rail,vec2f(.062,.057),.026)))-.011;
    var a=nearer(vec2f(wood,11),wrap,12.);
    let r=length(q.yz);
    let x=abs(q.x);
    let barrel=rect(vec2f(x,r),vec2f(.339,.228),.009);
    a=nearer(a,barrel,select(13.,14.,x>.331));
    let hoop=x-.32;
    a=nearer(a,length(vec2f(hoop,r-.229))-.016,8.);
    // Reflect eight sectors. Two counter-wound helices meet at each stud.
    let twist=.6135923*(q.x+.32);
    let v=abs(q.yz);
    let phi=atan2(min(v.x,v.y),max(v.x,v.y)+.000001);
    let line=length(vec2f((min(phi, .785398-phi)-twist)*.241,r-.241));
    a=nearer(a,max(line-.009,hoop),12.);
    return nearer(a,length(vec2f(line,hoop))-.020,8.);
}
fn scene(world:vec3f)->vec2f {
    let p=rest(world);
    var a=animal(p);
    let d=a.x+pinch(p);
    a.x=d;
    if p.x<-.78 {
        // Round both the span and its transition into skin. A smooth
        // minimum can only increase the collar's clearance.
        let arc=.681+.32*(cosh(min(abs(p.z),.49)/.32)-1.)-p.y;
        let span=-join(join(-arc,1.12-p.y,.14),.365-abs(p.z),.118);
        let bridge=mix(d,join(d,span,.124),.93);
        a=nearer(a,plate(bridge,abs(throat(p))-.052,.002,.024,.005),7.);
        let trim=max(max(abs(p.x+1.821)-.227,-brow(p)),.236-length(vec2f(p.x+2.071,p.z)));
        a=nearer(a,plate(d,trim,.002,.024,.006),9.);
        let studs=length(vec2f(abs(abs(p.x+1.821)-.141)-.034,brow(p)-.035))-.013;
        a=nearer(a,plate(d,max(studs,trim+.006),.026,.011,.005),8.);
        let ring=max(abs(p.y-1.514)-.021,max(p.x+2.269,abs(p.z)-.19));
        a=nearer(a,plate(d,ring,.001,.018,.005),10.);
    }
    if p.x>-.78 && p.x<1.12 {
        let trim=max(abs(p.x-.155)-.479-.082*smoothstep(1.45,1.94,p.y),-hem(p)+.0023*sin(661.*p.x)*groove(hem(p),.012));
        let loft=.034-.006*pow(quilt(p),9.);
        a=nearer(a,plate(d,trim,.001,loft,.004),6.);
        // Ramp over the bound hem so the girths never acquire a vertical step.
        let seat=max(1.89-p.y,max(p.y-2.025,rect(vec2f(p.x-.155,p.z),vec2f(.377,.214),.046)));
        a=nearer(a,max(seat,.037-d),15.);
        let support=min(d-.036*smoothstep(-.083,0.,hem(p)),seat);
        let strap=max(max(abs(waist(p))-.049,.29-p.y),min(p.y-1.971,.17-abs(p.z)));
        a=nearer(a,plate(support,strap,.002,.021,.004),7.);
        let b=vec2f(waist(p),p.y-1.483);
        let frameD=max(rect(b,vec2f(.073,.075),.022),-rect(b,vec2f(.056,.057),.012));
        let pin=rect(b,vec2f(.007,.063),.004);
        a=nearer(a,plate(support,min(frameD,pin),.023,.019,.005),8.);
        let rack=rig(p);
        a=nearer(a,max(rack.x,.001-d),rack.y);
    }
    return a;
}
fn dist(p:vec3f)->f32 {return scene(p).x;}
fn normalAt(p:vec3f)->vec3f {
    let h=vec2f(.0014,0);
    return normalize(vec3f(dist(p+h.xyy)-dist(p-h.xyy),dist(p+h.yxy)-dist(p-h.yxy),dist(p+h.yyx)-dist(p-h.yyx)));
}
fn shadow(p:vec3f,l:vec3f)->f32 {
    var t=.006;
    var a=1.;
    for(var j=0;j<38;j++){
        let d=dist(p+t*l);
        a=min(a,14.*d/t);
        t+=clamp(d,.004,.26);
        if a<.008 || t>3.7 {break;}
    }
    return smoothstep(0.,1.,a);
}
// Nearest two jittered nuclei in the deformed skin volume. The bisector
// distance controls both fissure occlusion and the slope of its banks.
fn cells(q:vec3f)->vec3f {
    let i=vec3i(floor(q));
    let f=fract(q);
    var a=10.; var b=10.; var seed=0.;
    for(var z=-1;z<=1;z++){
        for(var y=-1;y<=1;y++){
            for(var x=-1;x<=1;x++){
                let o=vec3i(x,y,z);
                let k=i+o;
                let h=bitcast<u32>(k.x)*0x8da6b343u ^ bitcast<u32>(k.y)*0xd8163841u ^ bitcast<u32>(k.z)*0xcb1ab31fu;
                let u=hash_u(h);
                let jitter=vec3f(vec3u(u,u>>10u,u>>20u)&vec3u(1023))*(.86/1023.)+.07;
                let d=vec3f(o)+jitter-f;
                let r=dot(d,d);
                if r<a {b=a;a=r;seed=rnd(u);} else {b=min(b,r);}
            }
        }
    }
    return vec3f(sqrt(b)-sqrt(a),sqrt(a),seed);
}
fn facial(p:vec3f)->vec3f {
    return vec3f(p.x,p.y-.104*smoothstep(1.24,2.51,-p.x),abs(p.z));
}
// x = height in metres, y = cavity visibility, z = remaining clay, w = fibre tint
fn finish(pos:vec3f,id:f32,pitch:f32)->vec4f {
    let p=facial(pos);
    let g=grain3(pos*9.);
    let micro=mix(.5,grain3(pos*187.),1.-smoothstep(.002,.005,pitch));
    let fine=mix(.5,grain3(pos*418.),1.-smoothstep(.001,.003,pitch));
    let see=1.-smoothstep(.0015,.0045,pitch);
    if id==1. || id==5. || id==3. {
        let second=id==5.;
        let h=select(.795,.43,second);
        let base=select(1.087,1.322,second);
        let local=p-vec3f(select(-2.345,-2.067,second),base,0.);
        let shaftP=shaft(local,h);
        var q=vec3f(shaftP.x,p.y*.097,shaftP.z);
        if id==3. {q=vec3f(p.x+.28*p.y,p.y*.077,p.z);}
        let v=grain3(103.*q);
        let fibre=grain3(q*338.);
        let axis=select(atan2(shaftP.z,shaftP.x+.000001)*.16,p.z+.55*p.x,id==3.)+.0025*(micro-.5)+.007*(g-.5);
        let linear=grain3(vec3f(axis*136.,p.y*3.,1.2));
        let split=smoothstep(.76,.885,linear)*smoothstep(.33,.59,grain3(q*23.));
        let stria=mix(.5,grain3(vec3f(axis*417.,p.y*16.,11.)),see);
        let wear=select(smoothstep(.06,.42,local.y),.2,id==3.);
        let height=.0014*v+.0013*stria-.0024*split+.00122*micro+.00052*see*fine+.00028*fine*see;
        return vec4f(height*(1.-.47*wear),1.-.76*split,.0,.21*v+.18*fibre+.34*stria+.27*micro);
    }
    let eye=p.xy-vec2f(-1.91,1.226);
    let orbit=length(eye*vec2f(.78,1.));
    let leg=1.-smoothstep(.36,.84,p.y);
    let face=1.-smoothstep(-1.88,-1.45,p.x);
    let neck=groove(collar(p),.39);
    let cheek=groove(orbit,.302);
    let drift=vec3f(g,grain3(pos*11.+3.1),grain3(pos*13.-4.6))-.5;
    let bend=grain3(pos*47.)-.5;
    let q=pos+.024*drift+.0042*bend+.0017*micro;
    let s=cells((q+.008*drift+.0012*fine)*vec3f(66.,98.,71.));
    let c=cells((q+.002*micro)*vec3f(23.,26.,21.));
    let split=mix(.29,1.-smoothstep(.009,.157,s.x),1.-smoothstep(.002,.007,pitch));
    let clay=grain3(pos*3.8)*.38+g*.21+grain3(pos*26.)*.15+.1*micro+.16*c.z;
    let mud=smoothstep(.566,.643,clay+.046*(p.y-1.1)+.097*(grain3(pos*1.91)-.5))*(1.-cheek);
    let flake=mud*smoothstep(.021,.129,c.x+.075*(micro-.5));
    // Compression lines run around the orbit, down the neck and across joints.
    let ank=p.y+.022*sin(15.*p.x+11.*p.z)+.022*drift.y;
    let radial=orbit+.023*drift.x+.006*bend+.011*sin(eye.x*24.+eye.y*16.);
    let wrinkle=leg*groove(sin(ank*93.+2.4*g),.4)+
        cheek*groove(sin(radial*137.+4.*g),.43)*(.3+.7*smoothstep(.2,.8,g))+neck*groove(sin(91.*collar(q)+3.*g),.47);
    let furrow=groove(grain3(q*vec3f(11.,58.,27.))-.49,.097)*(.28+leg+.44*face);
    let crack=split*(.23+.68*smoothstep(.29,.69,g))*(1.-.7*cheek);
    let crease=abs(grain3(vec3f(q.x*39.,q.y*6.,q.z*21.))-.5);
    let leather=-.0017*groove(crease,.079)*(neck+.42*leg)+.0033*g+.0034*bend+.00152*micro+.0009*fine*see-.0013*crack-.0012*s.y-.0017*wrinkle-.0015*furrow;
    let height=leather*(1.-.52*cheek)+flake*(.0031+.0021*c.z-.0017*c.y);
    return vec4f(height,clamp(1.-.37*crack-.25*wrinkle-.21*furrow-.28*mud*(1.-flake),.21,1.),flake,s.z);
}
// Material tags 6–15 share the same sun, occlusion and reflected sky as skin.
fn gear(p:vec3f,id:f32,n:vec3f,v:vec3f,l:vec3f,fp:f32,ao:f32,sh:f32)->vec3f {
    let q=drumSpace(p);
    let f=1.-smoothstep(.0016,.0048,fp);
    let pores=mix(.5,grain3(173.*p),f);
    let g=.56*grain3(24.*p)+.44*grain3(69.*p);
    let wear=smoothstep(.49,.77,g+.28*(pores-.5));
    var dye=vec3f(.083,.028,.012)*(.44+g);
    var metal=0.;
    var rough=.74;
    var bump=.08;
    switch i32(id) {
        case 6: {
            let y=p.y-.45*abs(p.z);
            let weave=sin(824.*p.x+g)*sin(761.*y+pores)*f;
            let seam=pow(quilt(p),28.);
            let edge=hem(p)+.012*(pores-.5)+.006*f*sin(758.*p.x);
            let braid=max(1.-smoothstep(.016,.026,edge),groove(edge-.042,.005+fp));
            let wool=vec3f(.016,.052,.126)*(.36+.81*g+.42*pores+.26*weave)*(1.-.34*seam);
            dye=mix(wool,vec3f(.39,.21,.055)*(.19+g+.52*pores),braid);
            dye=mix(dye,vec3f(.227,.16,.096),.53*wear*groove(edge,.14));
        }
        case 7: {
            let edge=min(abs(waist(p)),abs(throat(p)));
            let seam=abs(edge-.036);
            let grain=grain3(p*vec3f(83.,14.,56.));
            let scuff=max(smoothstep(.039,.05,edge+.009*(pores-.5)),smoothstep(.66,.88,grain+.38*(pores-.5)));
            let dash=cos(339.*(p.y-.69*abs(p.z))+grain);
            let stitch=groove(seam,.0034+fp*.46)*mix(.54,smoothstep(-.57,.03,dash),f);
            dye=mix(vec3f(.058,.018,.009),vec3f(.23,.091,.034),scuff)*(.21+grain+.53*pores);
            dye=mix(dye*(1.-.61*groove(seam,.006)),vec3f(.58,.361,.152),stitch);
            rough=.54+.14*pores;
        }
        case 8,9,10: {
            let oxide=smoothstep(.439,.677,g+.31*(pores-.5))*select(1.,.42,id==9.);
            let steel=mix(vec3f(.096,.122,.146),vec3f(.456,.432,.361),groove(brow(p),.014));
            let brass=mix(vec3f(.287,.124,.028),vec3f(.69,.402,.114),g);
            dye=mix(select(brass,steel,id==9.),vec3f(.029,.064,.049),oxide);
            rough=.285+.372*oxide;
            metal=.94-.69*oxide;
            bump=.093+.072*oxide;
        }
        case 11,13: {
            let a=atan2(q.y,q.z+.00001);
            let wood=.7*grain3(q*vec3f(5.,47.,57.))+.3*grain3(q*vec3f(13.,168.,183.));
            dye=mix(vec3f(.038,.012,.005),vec3f(.346,.153,.054),smoothstep(.12,.87,wood));
            if id==13. {dye*=vec3f(1.12,.64,.48)*(1.-.69*smoothstep(.937,.999,cos(a*20.)));}
        }
        case 12: {
            let twist=sin(571.*p.x+347.*p.y+329.*p.z+g);
            dye=vec3f(.495,.316,.143)*(.36+.64*g+.61*pores+.18*twist*f);
        }
        case 14: {
            let r=length(q.yz);
            let stitch=groove(r-.198,.004)*smoothstep(-.42,.04,cos(72.*atan2(q.y,q.z+.00001)));
            dye=mix(vec3f(.54,.359,.167),vec3f(.099,.044,.018),max(stitch,.64*smoothstep(.16,.231,r)))*(.24+g+.48*pores);
        }
        default: {}
    }
    let noise=vec3f(pores,grain3(p*87.),grain3(p*73.))-.5;
    let m=normalize(n+bump*noise*(.41+.59*f));
    let r=reflect(-v,m);
    let sky=vec3f(.235,.309,.465)*(.75+.52*m.y)+vec3f(.25,.147,.085)*max(0.,.37-m.y);
    let sun=vec3f(2.78,2.21,1.62)*sh;
    let env=mix(vec3f(.17,.096,.047),vec3f(.85,1.07,1.35),smoothstep(-.38,.45,r.y));
    let alpha=sqrt(pow(rough,4.)+.012*(1.-f));
    let spec=pow(saturate(dot(m,normalize(v+l))),2./(alpha*alpha))/(alpha*alpha*5.);
    let fres=mix(vec3f(.04),dye,metal);
    return (dye*(1.-metal)*(sky*ao+sun*saturate(dot(m,l)))+fres*(sun*spec+env*ao))*sqrt(ao);
}
// Dust separates three ridgelines from the flat crowns of distant acacias.
fn scrub(v:vec2f)->vec3f {
    let q=vec3f(v,2.);
    var col=mix(vec3f(1.29,.923,.533),vec3f(.276,.495,.792),smoothstep(-.21,1.48,v.y+.18*grain3(q*2.)));
    let fleck=.61*grain3(q*53.)+.39*grain3(q*107.);
    for(var i=0;i<3;i++){
        let j=f32(i);
        let x=vec3f(v.x*.86,3.51*j,1.);
        let h=.143-.155*j+.51*grain3(x)+.146*grain3(x*3.7)+.046*grain3(x*13.)+.032*fleck+.027*grain3(x*32.);
        col=mix(col,mix(vec3f(.63,.544,.441),vec3f(.194,.191,.158),j*.44),1.-smoothstep(h-.017,h+.014,v.y));
    }
    let k=floor(v.x*.54+.5);
    let x=v.x-k/.54;
    let y=v.y+.312;
    let seed=grain3(vec3f(k*7.7,5.,2.));
    let trunk=x-.038*sin(y*7.+k)-.016*(fleck-.5);
    let height=.21+.58*seed;
    let bark=min(abs(trunk),abs(abs(trunk)-max(0.,y-.46*height)*.69));
    let crown=length(vec2f(x*.43,y-height+.078*grain3(q*6.)))+.105*(grain3(q*15.)-.5)+.058*(fleck-.5);
    let leaves=1.-smoothstep(.137,.19,crown);
    let forest=.54*grain3(q*3.)+.25*grain3(q*13.)+.21*fleck;
    let dark=mix(vec3f(.033,.042,.033),vec3f(.214,.186,.084),forest)*(.62+.76*fleck);
    col=mix(col,dark,max(leaves,(1.-smoothstep(.003,.024,bark))*(1.-smoothstep(.77*height,height+.004,y))));
    col=mix(col,dark,1.-smoothstep(.11,.18,y-.44*forest));
    return mix(col,vec3f(.52,.328,.151)*(.27+forest+.33*grain3(q*vec3f(97.,39.,1.))),1.-smoothstep(-.04,.161,y+.23*(forest-.5)));
}
fn tread(g:vec3f)->f32 {
    let c=vec2f(select(-.773+.083*sign(g.z),1.28-.134*sign(g.z),g.x>0.),.40);
    return length(vec2f(g.x+.037,abs(g.z))-c);
}
fn pebble(g:vec3f)->f32 {
    let q=vec2f(.87*g.x+.49*g.z,.87*g.z-.49*g.x)*3.35+.19*sin(g.zx*5.);
    let bits=hash_u(bitcast<u32>(i32(floor(q.x))*391+i32(floor(q.y))));
    let seed=rnd(bits);
    let a=fract(q)-.5-.53*(vec2f(rnd(bits+39u),rnd(bits+89u))-.5);
    let radii=vec2f(4.6,5.2)+vec2f(5.6,6.7)*vec2f(rnd(bits+6u),rnd(bits+1u));
    let r=length(a*radii);
    return smoothstep(.62,.94,seed)*max(0.,1.-r*r)*smoothstep(.25,.33,tread(g));
}
fn dirt(g:vec3f)->f32 {
    let q=g*vec3f(1.,1.,1.42);
    return .033*pebble(g)+.013*groove(tread(g)-.241,.047)-.007*groove(tread(g),.239)+.022*grain3(q*4.)+.013*grain3(17.*q)+.021*pow(grain3(q*31.),3.)+
      .005*grain3(79.*q)+.002*grain3(196.*q);
}
fn plain(ro:vec3f,rd:vec3f,l:vec3f,back:vec3f,side:vec3f,uv:vec2f)->vec3f {
    let far=scrub(vec2f(dot(rd,side)*5.8+back.x*2.4,rd.y*5.8+.29));
    if rd.y>=-.012 {return far;}
    var g=ro-rd*(ro.y/rd.y);
    let z=dot(g,back);
    let fade=smoothstep(2.1,6.7,-z);
    if fade>.998 {return far;}
    let jitter=rnd(bitcast<u32>(uv.x+uv.y*.754));
    let blur=smoothstep(.83,4.6,abs(z));
    g+=vec3f(cos(jitter*6.28),0,sin(jitter*6.28))*.016*blur;
    // First intersection with the shallow layer of clods near the focal plane.
    if blur<.94 {
        let start=g-rd*(.066/-rd.y);
        for(var i=0;i<48;i++){
            let u=start+rd*(.081*f32(i)/(47.*-rd.y));
            if u.y<dirt(u)-.016 {
                var lo=u-rd*(.081/(47.*-rd.y));
                var hi=u;
                for(var j=0;j<5;j++){
                    let mid=.5*(lo+hi);
                    if mid.y<dirt(mid)-.016 {hi=mid;} else {lo=mid;}
                }
                g=hi;
                break;
            }
        }
    }
    let a=vec3f(.0023,0,0);
    let h=dirt(g);
    let normal=normalize(vec3f(h-dirt(g+a),.0012,h-dirt(g+a.zyx)));
    let dust=grain3(1.22*g)*.45+.34*grain3(g*8.)+.21*grain3(g*58.);
    let rock=grain3(34.*g);
    let earth=mix(vec3f(.151,.092,.054),vec3f(.493,.32,.183),smoothstep(.22,.78,dust));
    let gravel=cells(g*vec3f(19.,1.,19.)+vec3f(0,.47,0));
    let stone=smoothstep(.54,.81,gravel.z)*(1.-smoothstep(.12,.22,gravel.y));
    let base=mix(earth,vec3f(.098,.069,.047),max(smoothstep(.57,.91,rock),.78*smoothstep(.01,.18,pebble(g))));
    let contact=dist(vec3f(g.x,.05,g.z));
    let ao=saturate((contact+.001)*3.65);
    let sun=shadow(g,l)*(1.-smoothstep(.03,.34,pebble(g+.047*l)-pebble(g)))*smoothstep(-.009,.031,contact)*smoothstep(-.012,.004,h-dirt(g+.012*l));
    let shade=vec3f(.236,.285,.357)*(.54+.46*normal.y)+vec3f(1.56,1.32,.997)*max(0.,dot(normal,l))*sun;
    var col=base*shade*(.093+.907*pow(ao,.63))*(.47+grain3(g*127.)*.74+.32*jitter);
    col=mix(col,earth*vec3f(1.38,1.24,1.05)*(.3+.7*sun),blur*.83);
    col=mix(col,vec3f(.22,.158,.091)*(.12+1.32*sun)*(.42+normal.y),stone*(1.-blur)*ao);
    return mix(col,far,fade);
}
// Project scattered fans of sun-dried grass onto a belt behind the wallow.
fn stems(c:vec3f,back:vec3f,side:vec3f,ro:vec3f,rd:vec3f)->vec3f {
    let q=ro+rd*((-3.8-dot(ro,back))/dot(rd,back));
    let h=q.y+.08*sin(3.*q.x+q.z);
    if h<0. || h>.65 {return c;}
    let x=dot(q,side);
    var col=c;
    for(var i=-2;i<=2;i++){
        let j=floor(7.*x)+f32(i);
        let k=hash_u(bitcast<u32>(i32(j)));
        let height=.047+.56*rnd(k)*rnd(k+4u);
        let offset=(j+rnd(k+5u))*.142857;
        let t=h/height;
        for(var m=0u;m<8u;m++){
            let lean=(rnd(k+m*23u)-.5)*1.7;
            let s=abs(x-offset-h*lean*(.46+.67*t)-.046*sin(6.*h+lean));
            let w=(1.-smoothstep(.0,.014,s))*(1.-smoothstep(.24+.43*rnd(k+2u*m),1.,t));
            let tint=mix(vec3f(.113,.073,.028),vec3f(.843,.569,.203),rnd(k+m*31u));
            col=mix(col,tint,w*.36);
        }
    }
    return col;
}
fn render(uv:vec2f)->vec3f {
    let c={{VIEW_SETTINGS}}();
    let aim={{FOCUS_SETTINGS}}();
    let side=vec3f(cos(c.x),0,-sin(c.x));
    let back=vec3f(sin(c.x)*cos(c.y),sin(c.y),cos(c.x)*cos(c.y));
    let up=cross(back,side);
    let range={{SHOT}}().x;
    let ro=vec3f(aim.xy,{{DEPTH_SETTING}}())+back*range;
    let rd=normalize(c.z*(uv.x*side+uv.y*up)-range*back);
    let l=normalize(vec3f(-.728,.771,.373));
    var t=max(.001,range-4.);
    var id=0.;
    var hit=false;
    for(var i=0;i<384;i++){
        let q=ro+rd*t;
        let a=scene(q);
        // Grazing rays can spend most of their steps skimming the belly before reaching a far leg.
        if a.x<.00048 {hit=true;id=a.y;break;}
        t+=a.x*.53;
        if t>range+4. || q.y<0. {break;}
    }
    if !hit && aim.z>.5 {
        if rd.y>=0. {return vec3f(.32,.34,.36);}
        let floorP=ro-rd*(ro.y/rd.y);
        return vec3f(.32,.34,.36)*(.43+.57*shadow(floorP,l))*smoothstep(-.06,.24,dist(floorP));
    }
    if !hit {return stems(plain(ro,rd,l,back,side,uv),back,side,ro,rd);}
    // The fractional tag carries the SDF blend through to the shading pass.
    let weight=4.*fract(id);
    id=floor(id);
    let world=ro+rd*t;
    let p=rest(world);
    if aim.z<.5 && p.y<.023 && p.y<dirt(vec3f(p.x,0,p.z))-.015 {return plain(ro,rd,l,back,side,uv);}
    let ng=normalAt(world);
    let pitch=c.z*t/(range*f32(frame.size.y));
    let q=facial(p);
    let ao=saturate(.09+.24*dist(world+.018*ng)/.018+.24*dist(world+.08*ng)/.08+.23*dist(world+.22*ng)/.22+.2*dist(world+.58*ng)/.58);
    let sh=shadow(world+ng*.004,l);
    if id>=6. && aim.z<.5 {return gear(p,id,ng,-rd,l,pitch,ao,sh);}
    let refl=reflect(rd,ng);
    if id==2. && aim.z<.5 {
        let iris=length(q.xy-vec2f(-1.91,1.226));
        let gleam=smoothstep(.965,.999,dot(refl,normalize(vec3f(-.62,.52,.56))));
        let glint=vec3f(1.17)*gleam+vec3f(.139,.197,.295)*smoothstep(.24,.51,refl.y+.27*grain3(7.*refl))*(.32+.68*grain3(14.*refl));
        return vec3f(.005,.003,.002)+vec3f(.048,.019,.006)*groove(iris-.027,.009)*(grain3(256.*q)+.44)*ao+glint*ao;
    }
    var n=ng;
    var base=vec3f(.32,.261,.21);
    var cavity=1.;
    if aim.z<.5 {
        let a=max(.00062,pitch*.62);
        let tu=normalize(cross(ng,select(vec3f(0,1,0),vec3f(1,0,0),abs(ng.y)>.86)));
        let tv=cross(ng,tu);
        var m=finish(p,id,pitch);
        var dx=finish(p+a*tu,id,pitch).x-m.x;
        var dy=finish(p+a*tv,id,pitch).x-m.x;
        if (id==1. || id==5.) && weight<1. {
            let skinSample=finish(p,0.,pitch);
            dx=mix(finish(p+a*tu,0.,pitch).x-skinSample.x,dx,weight);
            dy=mix(finish(p+a*tv,0.,pitch).x-skinSample.x,dy,weight);
            m=mix(skinSample,m,weight);
        }
        n=normalize(ng-.68*(tu*dx+tv*dy)/a);
        cavity=m.y;
        let g=.45*grain3(4.*p)+.28*grain3(18.*p)+.16*grain3(68.*p)+.11*grain3(232.*p);
        let dust=saturate(.34-.48*q.y+.72*g);
        let skin=mix(vec3f(.147,.145,.145),vec3f(.278,.201,.143),dust)*(.43+g+.14*m.w);
        let silt=vec3f(.365,.316,.252)*(.52+g);
        let socket=groove(length(q.xy-vec2f(-1.91,1.226)),.134);
        let snout=groove(length(q.xy-vec2f(-2.478,.89)),.2);
        base=mix(skin,silt,m.z*.56)*(1.-.61*socket-.55*snout);
        if id==1. || id==5. {
            let y=q.y-select(1.087,1.322,id==5.);
            let root=1.-smoothstep(.04,.185,y+.19*(g-.5)+.067*(grain3(p*57.)-.5));
            let torn=finish(p,0.,pitch);
            cavity=mix(cavity,torn.y,root);
            base=mix(base,mix(skin,silt,torn.z*.4),weight);
            let tint=mix(vec3f(.174,.145,.113),vec3f(.411,.32,.205),smoothstep(.09,.57,y));
            base=mix(base,tint*(.23+.86*m.w+.4*g+.18*grain3(p*107.)),(1.-root)*weight);
        }
        if id==3. {base=vec3f(.122,.099,.076)*(.29+.8*m.w+.47*g+.29*grain3(155.*p))*(.6+.4*smoothstep(.002,.05,p.y));}
        if id==4. {base=vec3f(.054,.036,.021)*(.22+1.35*grain3(p*vec3f(155.,8.,141.)));}
    }
    let key=max(0.,dot(n,l));
    let sky=vec3f(.215,.293,.415)*(.69+.52*n.y);
    let bounce=vec3f(.249,.159,.083)*max(0.,.43-n.y);
    let direct=vec3f(2.79,2.286,1.739)*key*sh;
    // Add the unresolved slope variance to the fourth power of roughness.
    let variance=.093*smoothstep(.001,.006,pitch);
    let exponent=2./(.125+variance);
    let soft=pow(saturate(dot(n,normalize(l-rd))),exponent)*(exponent+2.)/18.;
    let edge=pow(1.-saturate(dot(n,-rd)),4.);
    let spec=.047*soft*sh+.064*edge*max(0.,n.y+.18);
    return (base*((sky+bounce)*ao+direct)*sqrt(ao)+vec3f(spec)*ao)*cavity*smoothstep(-.048,.123,p.y);
}
@fragment fn portrait(@builtin(position) px:vec4f)->@location(0) vec4f {
    let size=vec2f(frame.size.xy);
    let uv=(px.xy-.5*size)*vec2f(1,-1)/size.y;
    let offsets=array(vec2f(.375,.125),vec2f(-.125,.375),vec2f(-.375,-.125),vec2f(.125,-.375));
    var col=vec3f(0);
    let count=select(i32({{SAMPLES}}()),16,{{SAMPLES}}()>4.);
    for(var i=0;i<count;i++){
        let quadrant=vec2f(f32((i/4)%2),f32(i/8))-.5;
        let offset=select(offsets[i%4],.5*(quadrant+offsets[i%4]),count>4);
        col+=render(uv+offset/size.y);
    }
    col*= (1.-.175*dot(uv,uv))/f32(count);
    let exposed=col*(1.+.17*col)/(.92+.693*col);
    let grain=rnd(u32(px.x)+u32(px.y)*u32(size.x))-.5;
    return vec4f(max(vec3f(0),exposed*(1.+grain*.043)-.004),1);
}
