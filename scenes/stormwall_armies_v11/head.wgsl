fn faceShape()->vec3f {return {{FACIAL_CONTROLS}}();}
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
fn pleat(x:f32,w:f32)->f32 {
    return groove(x,w*.42)-.59*groove(x+w*.67,w)-.19*groove(x-w*.55,w*.72);
}
fn skull(p:vec3f,body:f32,tag:f32,blend:f32,side:f32)->vec2f {
    var d=body;
    var mat=tag;
    var keratinWeight=blend;
    if p.x<-.49 {
        var head=egg(roll(p-vec3f(-1.641,1.156,0),.408),vec3f(.615,.478,.408));
        head=join(head,egg(roll(p-vec3f(-1.94,1.041,0),.31),vec3f(.581,.334,.323)),.18);
        head=join(head,egg(roll(p-vec3f(-1.832,.852,0),.29),vec3f(.593,.237,.309)),.139);
        let shape=faceShape();
        let sn=p-vec3f(-2.338,.84,0);
        let box=abs(roll(sn,.12))-vec3f(.107,.064,.169);
        head=join(head,length(max(box,vec3f(0)))+min(0.,max(box.x,max(box.y,box.z)))-.152,.11);
        head=join(head,egg(sn+vec3f(-.037,.175,0),vec3f(.239,.104,.287)),.048);
        let hook=groove(sn.z,.218)*smoothstep(.04,.23,-sn.x);
        // A signed lateral offset lifts one commissure without splitting the midline.
        let curl=shape.y*side*groove(sn.x-.056,.265);
        let lip=sn.y-.048*curl+.11+.047*hook-.144*sn.x+.013*sin(sn.x*19.)+.005*sin(33.*sn.z+8.*sn.x);
        let corner=groove(sn.x-.129,.134);
        head-=(.039*groove(lip-.042,.094)+.013*groove(lip+.041,.054))*(1.-smoothstep(.052,.205,sn.x));
        let pad=groove(sn.x-.029,.192)*smoothstep(.12,.28,sn.z);
        head-=shape.y*pad*(.021*groove(lip-.036-.09*sn.x,.044)
            +.013*groove(lip+.044+.08*sn.x,.037));
        let seam=length(vec2f(lip,max(sn.x-.15,0.)))-.002-.006*corner;
        head=cut(head,max(seam,-head-.017-.012*corner),.016);
        let nose=roll(sn-vec3f(-.119,.058,.294),.21);
        head=join(head,egg(nose,vec3f(.153,.117,.099)),.036);
        let nares=nose-vec3f(-.043,-.026,.053);
        // Turn the alar wing over the opening, with a thicker rear return.
        let wing=nares.y+.014*sin(25.*nares.x)+.14*nares.x;
        let edge=length(vec2f(.71*nares.x,wing));
        let arch=smoothstep(-.046,.041,wing+.32*nares.x);
        head-=shape.y*(.009+.019*arch)*groove(edge-.078,.044)*groove(nares.z-.024,.112);
        // Lift the floor into the rear of the opening before cutting the airway.
        // A separate bulb here reads as a plug when viewed along the bore.
        let floorLift=.029*smoothstep(-.034,.064,nares.x)*(1.-smoothstep(-.046,.027,wing));
        let bore=vec3f(nares.x,wing-floorLift,nares.z+.24*nares.x);
        head=cut(head,egg(bore,vec3f(.095,.058,.156)),.024);
        head=join(head,egg(roll(sn-vec3f(-.145,.091,.087),.31),vec3f(.103,.133,.152)),.092);
        let bridge=sn.y-.155-.24*sn.x+.036*sin(10.*sn.z+sn.x*4.);
        head+=groove(sn.x+.123,.297)*(.008*pleat(bridge,.041)+.005*pleat(bridge-.049,.032));
        let smile=sn.y+.046-.33*sn.x+.011*sin(21.*sn.x);
        head-=groove(sn.x-.081,.162)*.014*groove(smile,.042)*smoothstep(.14,.29,sn.z);
        let eye=p-vec3f(-1.91,1.226,.346);
        // Sweep the malar plane down behind the orbit. The fold ends before the harness.
        let cheek=roll(eye-vec3f(.169,-.126,.009),.54);
        head=join(head,egg(cheek,vec3f(.191,.095,.066)),.087);
        let lid=roll(eye,.14);
        let u=clamp(lid.x/.091,-1.,1.);
        let arc=u*u;
        let opening=shape.x;
        head=join(head,egg(lid-vec3f(.023,.079,-.017),vec3f(.156,.061,.072)),.058);
        head=join(head,egg(lid-vec3f(0,-.036,-.012),vec3f(.135,.084,.066)),.051);
        // Both margins overlap the globe. Curve them back towards the canthi.
        let rim=vec3f(lid.xy,lid.z+.029*arc);
        head=join(head,egg(rim-vec3f(0,opening+.018-.029*arc,.036),vec3f(.104,.027,.029)),.018);
        head=join(head,egg(rim-vec3f(.005,-opening-.012+.021*arc,.032),vec3f(.096,.022,.026)),.016);
        let slit=vec3f(lid.x,lid.y+.006*arc-.003*u,lid.z-.05);
        head=cut(head,egg(slit,vec3f(.066,opening,.084)),.007);
        let bag=lid.y+.089-.035*arc+.013*u;
        head-=shape.z*groove(lid.x-.021,.144)*groove(lid.z-.026,.087)
            *(.015*groove(bag,.028)+.006*groove(bag+.046+.11*lid.x,.031));
        head=join(head,egg(p-vec3f(-2.352,1.05,0),vec3f(.256,.205,.247)),.097);
        d=join(d,head,.14);
        let iris=length(eye-vec3f(0,0,-.016))-.064;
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
