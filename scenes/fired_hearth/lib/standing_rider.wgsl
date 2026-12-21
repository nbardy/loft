// A metre chart on the sprung saddle. X goes to the near side, Z towards
// the horns. The hooks stay with the skull as the platform rolls.
const commanderScale = 1.135;
fn riderSpace(p:vec3f)->vec3f {
    let q=onDeck(p);
    return vec3f(q.z,q.y,-q.x)/commanderScale;
}
fn expression()->vec4f {return vec4f(1.08,-.041,-.009,.034);}
fn pickNear(a:vec2f,d:f32,id:f32)->vec2f {return addPart(a,d,id);}
fn oval(p:vec3f,r:vec3f)->f32 {return egg(p,r);}
fn blendD(a:f32,b:f32,k:f32)->f32 {return unite(a,b,k);}
fn tube(p:vec3f,a:vec3f,b:vec3f,r:f32,s:f32)->f32 {return sweep(p,a,b,r,s);}
{{LOCKS}}
{{MANE}}
{{SKULL}}
{{PAWS}}
{{HANDS}}

struct Ride {
    pelvis:vec3f, spine:mat3x3f, skull:mat3x3f, crown:vec3f, load:f32, wave:f32,
}
fn ridingPose()->Ride {
    // The forefeet land half a cycle apart. Downward seat travel peaks
    // just after support changes. The head looks through the turn.
    let wave=6.2831853*(controls().x+.21);
    let sink=.5+.5*cos(2.*wave-.78);
    let pull=headAction().y;
    let weight=vec3f(.047+.117*pull+.021*sin(wave-.77),.936-.078*sink,-.012-.036*pull);
    // Keep the hips over planted feet. Full load tips the spine 37 degrees
    // from vertical. The slack pose and the independent line draws stay put.
    let up=normalize(vec3f(.099+.34*pull,1.,-.127-.485*pull));
    let across=normalize(cross(up,vec3f(.19+.09*pull,0,1)));
    let front=cross(across,up);
    let gaze=normalize(vec3f(.38+.092*sin(wave-.51),-.175+.038*cos(2.*wave-1.),1.));
    let ear=normalize(cross(mix(vec3f(0,1,0),up,.31),gaze));
    let lift=cross(gaze,ear);
    let centre=weight+.663*up+.169*lift+.065*front;
    return Ride(weight,mat3x3f(across,up,front),mat3x3f(ear,lift,gaze),centre,pull,wave);
}
fn faceChart(q:vec3f,k:Ride)->vec3f {
    return transpose(k.skull)*(q-k.crown)/1.122+vec3f(0,1.793,.055);
}
fn foothold(side:f32)->vec3f {
    return vec3f(.335*side,.072,select(-.475,.414,side>0.));
}
fn segmentCoordinates(p:vec3f,a:vec3f,b:vec3f)->vec2f {
    let chord=b-a;
    let u=dot(p-a,chord)/dot(chord,chord);
    return vec2f(length(p-a-u*chord),u);
}
fn plantedLeg(p:vec3f,k:Ride,side:f32,base:vec2f)->vec2f {
    let pin=foothold(side);
    let ankle=pin+vec3f(0,.112,-.014);
    let hip=k.pelvis+vec3f(.127*side,0,0);
    let knee={{BEND}}(hip,ankle,.497,.482,normalize(vec3f(.35*side,.08,1.)));
    let boot=turn(p-pin,.24*side);
    var h=base;
    // The flats and paw soles use the same pins in both maps. A low lip
    // beyond the claw tips takes the forward shear.
    h=addPart(h,block(boot-vec3f(0,-.04,.085),vec3f(.144,.04,.225),.019),9.);
    h=addPart(h,block(boot-vec3f(0,-.048,.091),vec3f(.16,.016,.245),.009),8.);
    h=addPart(h,block(boot-vec3f(0,.01,.274),vec3f(.132,.026,.014),.009),8.);
    let footBound=length(boot-vec3f(0,.058,.077))-.237;
    if footBound<.038 {
        let paw=plantedPaw(boot,.047);
        h=addPart(h,paw.x,paw.y);
    } else {h.x=min(h.x,footBound);}
    let leg=segmentCoordinates(p,ankle,knee);
    let u=leg.y;
    let striation=sin(49.*u+15.*p.z+1.2*sin(17.*p.x+15.*u));
    let r=mix(.073,.101,smoothstep(.08,.77,u));
    let wrap=leg.x-r-.01*striation;
    h=addPart(h,sweep(p,ankle,knee,.071,.096),9.);
    h=addPart(h,max(wrap,abs(u-.44)*.473-.215),9.);
    let puttee=fract(u*4.9+side*.34*p.z);
    let belt=max(leg.x-r-.012,max(.057-u,u-.818)*.48);
    h=addPart(h,max(belt,(abs(puttee-.57)-.14)*.09),7.);
    let band=min(abs(u-.117),abs(u-.773))*.482;
    h=addPart(h,max(leg.x-r-.017,band-.021),9.);
    h=addPart(h,max(leg.x-r-.019,abs(band-.018)-.003),8.);
    let crease=sin(67.*p.y+11.*p.z+.95*sin(28.*p.x));
    h=addPart(h,sweep(p,knee,hip,.115,.132)-.01*crease,6.);
    let cap=p-knee-vec3f(.025*side,0,.055);
    h=addPart(h,egg(cap,vec3f(.108,.103,.081)),7.);
    return addPart(h,max(egg(cap,vec3f(.111,.114,.084)),abs(cap.y+.039)-.007),8.);
}

fn rideTorso(p:vec3f,k:Ride,base:vec2f)->vec2f {
    let b=transpose(k.spine)*(p-k.pelvis);
    let y=b.y;
    let x=abs(b.x);
    let arch=smoothstep(.16,.521,y);
    let r=length(b.xz*vec2f(.763,1.))-.155-.045*arch;
    let course=y+.035*b.x-.046*smoothstep(.113,.254,x);
    let uv=vec2f(.193*atan2(b.x,b.z+.00001),course);
    let cell=fract(uv/vec2f(.042,.083));
    let bevels=min(.042*min(cell.x,1.-cell.x),.083*min(cell.y,1.-cell.y));
    let edge=max(.239-course,course-.561);
    let vest=max(r-.013,abs(y-.333)-.293);
    var h=addPart(base,vest,6.);
    h=addPart(h,max(r-.029+.012*cell.y,max(edge,.0019-bevels)),7.);
    let rivet=length(vec3f((cell-vec2f(.5,.76))*vec2f(.042,.083),r-.022))-.0059;
    h=addPart(h,max(edge,rivet),8.);
    let belt=y-.171+.087*b.x;
    h=addPart(h,max(r-.038,abs(belt)-.073),9.);
    h=addPart(h,max(r-.041,abs(abs(belt)-.057)-.005),8.);
    let sash=abs(b.x+.82*(y-.36)+.021);
    h=addPart(h,max(max(r-.04,sash-.032),max(edge,-b.z)),9.);
    let clasp=b-vec3f(-.017,.175,.204);
    h=addPart(h,max(block(clasp,vec3f(.058,.04,.013),.008),-block(clasp,vec3f(.041,.026,.02),.004)),8.);
    // Split the tassets above each hip so neither thigh fights a rigid skirt.
    let hip=p-k.pelvis;
    let skirt=length(hip.xz*vec2f(.772,1.))-.204+.19*hip.y;
    let split=max(.099-abs(hip.x),-hip.z-.016);
    let hem=max(abs(hip.y+.023)-.157,split);
    let fold=fract((hip.y+.25+.087*hip.x)/.065);
    h=addPart(h,max(skirt,hem),6.);
    h=addPart(h,max(skirt-.012+.009*fold,max(hem+.018,abs(hip.x)-.304)),7.);
    let throat=b-vec3f(0,.622,.015);
    h=addPart(h,egg(throat,vec3f(.181,.201,.162)),2.);
    let collar=length(vec2f(.72*b.x,b.z))-.19;
    let collarY=y-.606+.153*b.x+.018*sin(13.*b.x+.66);
    h=addPart(h,max(collar-.012*sin(71.*collarY),abs(collarY)-.075),6.);
    return addPart(h,max(collar-.015,abs(collarY+.066)-.004),8.);
}
fn shoulderOn(k:Ride,side:f32)->vec3f {
    return k.pelvis+k.spine*vec3f(.271*side,.529,0);
}
fn badgeFrame(k:Ride,side:f32)->mat3x3f {
    let axis=normalize(k.spine*vec3f(.85*side,.43,.39));
    let u=normalize(cross(k.spine[1],axis));
    return mat3x3f(u,cross(axis,u),axis);
}

struct Grip {
    shoulder:vec3f, elbow:vec3f, wrist:vec3f, hand:mat3x3f, centre:vec3f, knot:vec3f,
}
fn gripPose(k:Ride,side:f32)->Grip {
    let near=side>0.;
    let shoulder=shoulderOn(k,side);
    let force=wirePull(side);
    let draw=force-k.load;
    let handDir=select(vec3f(-.946,-.561+.092*force,1.),vec3f(.123,-.124+.86*force,1.),near)
        +vec3f(.19*side,.39,-.36)*draw;
    let reach=select(.441+.072*force,.482+.099*force,near)-.084*draw;
    let wrist=shoulder+reach*normalize(handDir);
    let elbow={{BEND}}(shoulder,wrist,.321,.292,normalize(vec3f(.605*side,-1.,-.14)));
    let fore=normalize(wrist-elbow);
    let vertical=-fore;
    let palm=side*normalize(cross(vec3f(0,1,.13),fore));
    let rod=cross(palm,vertical);
    let hand=mat3x3f(palm,vertical,rod);
    // Flexed digits close over a short spindle. The bit end, ferrule and
    // sinew all use its endpoint, including when the platform rolls.
    let grip=wrist+hand*vec3f(-.046,-.087,0);
    return Grip(shoulder,elbow,wrist,hand,grip,grip+rod*.091*side);
}
fn reinArm(p:vec3f,k:Ride,side:f32,arm:Grip,base:vec2f)->vec2f {
    let near=side>0.;
    let shoulder=arm.shoulder;
    let elbow=arm.elbow;
    let wrist=arm.wrist;
    let hand=arm.hand;
    let rod=hand[2];
    let grip=arm.centre;
    let end=arm.knot;
    var h=addPart(base,sweep(p,grip-.113*rod,grip+.113*rod,.022,.022),17.);
    h=addPart(h,length(p-end)-.038,8.);
    let handBox=length(p-wrist)-.238;
    if handBox<.04 {
        let paw=lionHand(transpose(hand)*(p-wrist),.99);
        // Keep the comb in wrist space while the fingers close. The
        // black claws still get their own keratin response.
        h=addPart(h,paw.x,select(paw.y,13.,paw.y==1.));
    } else {h.x=min(h.x,handBox);}
    let crease=segmentCoordinates(p,shoulder,elbow).y;
    let sleeve=sweep(p,shoulder,elbow,.109,.083)-.010*sin(22.*crease+9.*p.z);
    h=addPart(h,sleeve,6.);
    let sleeveEnd=segmentCoordinates(p,elbow,wrist);
    let v=sleeveEnd.y;
    let cuff=sleeveEnd.x-mix(.087,.056,saturate(v));
    h=addPart(h,sweep(p,elbow,wrist,.083,.054),17.);
    h=addPart(h,max(cuff-.005,abs(v-.516)*.292-.109),7.);
    h=addPart(h,max(cuff-.012,abs(abs(v-.54)-.36)*.292-.007),8.);
    let cap=transpose(badgeFrame(k,side))*(p-shoulder);
    let scales=fract((cap.y+.12-.24*cap.x)*16.);
    let socket=egg(cap,vec3f(.188,.184,.15));
    h=addPart(h,socket-.011*(1.-scales),7.);
    h=addPart(h,egg(cap-vec3f(0,0,.123),vec3f(.13,.121,.052)),8.);
    if near {
        h=addPart(h,egg(cap-vec3f(0,0,.138),vec3f(.114,.107,.048)),10.);
    }
    return h;
}

fn wakeCloth(p:vec3f,k:Ride,base:vec2f)->vec2f {
    // The wave takes time to run from the fastener to the torn hem.
    let clasp=k.pelvis+k.spine*vec3f(0,.597,-.103);
    let q=p-clasp;
    let t=saturate(-q.z/1.47);
    let shift=.153*t*sin(5.*t-k.wave-.45);
    let x=q.x+shift;
    let width=.267+.192*t;
    let lag=2.*k.wave-7.7*t+2.1*x;
    let y=q.y+.306*t+.174*sin(3.14159*t)-.095*t*sin(lag)-.045*sin(21.*x+3.1*t)-.014*sin(47.*x-lag);
    let tip=1.27+.21*sin(8.*x-.73)+.064*sin(43.*x)+.031*cos(116.*x);
    let tears=max(.017-abs(x-.192+.12*t),.011-abs(x+.19));
    let limit=max(max(q.z-.038,-q.z-tip),max(abs(x)-width,min(tears,t-.68)));
    let hem=max(abs(y)-.018,limit);
    var h=addPart(base,.54*hem,select(6.,8.,abs(x)>width-.013 && t<.8));
    let root=k.pelvis+vec3f(-.12,-.03,-.08);
    let end=root+vec3f(-.47-.18*sin(k.wave-.83),-.433+.09*cos(2.*k.wave-1.18),-1.12);
    h=addPart(h,bow(p,root,root+vec3f(-.57,-.58,-.39),end,.045,.028),1.);
    let tuft=length(p-end)-.255;
    if tuft<.037 {
        let along=normalize(end-root-vec3f(-.57,-.58,-.39));
        let across=normalize(cross(along,vec3f(0,1,0)));
        let brush=vec3f(dot(p-end,across),dot(p-end,-along),dot(p-end,cross(along,across)));
        h=addPart(h,tailBrush(brush,.08*sin(k.wave-.4)),2.);
    } else {h.x=min(h.x,tuft);}
    return h;
}
fn mountedField(q:vec3f)->vec2f {
    let body=animal(q);
    var h=dressedField(q,body);
    let p=riderSpace(q);
    // Evaluate the cables outside the rider box. A box around the hands
    // alone loses the forward two thirds of a line in both light passes.
    let bound=block(p-vec3f(0,.97,.13),vec3f(1.29,1.38,2.68),.02);
    let wires=block(p-vec3f(0,.38,2.63),vec3f(1.043,1.72,2.916),.04);
    let allParts=min(bound,wires);
    if allParts>.052 {h.x=min(h.x,allParts);return h;}
    let k=ridingPose();
    var a=vec2f(100.,6.);
    if bound<.052 {a=rideTorso(p,k,a);}
    for(var i=0;i<2;i++){
        let side=2.*f32(i)-1.;
        let arm=gripPose(k,side);
        if wires<.052 {
            let pull=wirePull(side);
            let eye=riderSpace(hookEye(side,pull));
            let cable={{LINE}}(p,eye,arm.knot,pull,side,body.x/commanderScale);
            h=addPart(h,cable.x*commanderScale,cable.y);
        }
        if bound<.052 {
            a=plantedLeg(p,k,side,a);
            a=reinArm(p,k,side,arm,a);
        }
    }
    if bound>=.052 {h.x=min(h.x,bound);return h;}
    if wires>=.052 {h.x=min(h.x,wires);}
    a=wakeCloth(p,k,a);
    let box=block(transpose(k.skull)*(p-k.crown)+vec3f(0,.141,.061),vec3f(.351,.536,.41),.033);
    if box<.033 {
        let hit=lionHead(faceChart(p,k),expression());
        a=addPart(a,hit.x*1.122,hit.y+20.);
    } else {a.x=min(a.x,box);}
    return addPart(h,a.x*commanderScale*.88,20.+a.y);
}
