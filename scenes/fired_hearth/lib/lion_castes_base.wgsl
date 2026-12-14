// Metres, +Z forward. Tags 1..7 are coats, 11..17 their manes.
fn localPoint(p:vec3f)->vec3f {return p;}
fn localDir(p:vec3f)->vec3f {return p;}
fn worldDir(p:vec3f)->vec3f {return p;}
fn put(a:vec2f,d:f32,id:f32)->vec2f {return select(a,vec2f(d,id),d<a.x);}
fn join(a:f32,b:f32,k:f32)->f32 {
    let h=max(k-abs(a-b),0.)/k;
    return min(a,b)-h*h*h*k/6.;
}
fn oval(p:vec3f,r:vec3f)->f32 {
    let q=p/r;
    return length(q)*(length(q)-1.)/max(.0001,length(q/r));
}
fn rod(p:vec3f,a:vec3f,b:vec3f,r:f32,s:f32)->f32 {
    let v=b-a;
    let t=saturate(dot(p-a,v)/dot(v,v));
    return length(p-a-t*v)-mix(r,s,t);
}
fn block(p:vec3f,r:vec3f,b:f32)->f32 {
    let q=abs(p)-r+b;
    return length(max(q,vec3f(0)))+min(0.,max(q.x,max(q.y,q.z)))-b;
}
fn band(p:vec3f,r:f32,w:f32)->f32 {return length(vec2f(length(p.xz)-r,p.y))-w;}
// Flatten the clump across its flow. A bent edge and a shallow flute
// break the highlight while the tapered tip remains part of the silhouette.
fn ruff(p:vec3f,k:i32)->vec4f {
    let size=array<f32,7>(.84,1.,1.12,.96,1.04,1.,1.)[k-1];
    let side=smoothstep(-.035,.035,p.x)*2.-1.;
    // Compress the elder's lower right locks underneath the diagonal stole.
    // Use the same coordinates for the groom chart and the distance query.
    let tuck=select(0.,.093*smoothstep(.004,.092,p.x)*(1.-smoothstep(-.187,-.082,p.y)),k==6);
    let q=vec3f(sqrt(p.x*p.x+.000002)/(castSettings().z*size),p.y,p.z+tuck);
    let drop=array<f32,7>(.66,1.,1.04,.87,.98,1.13,1.)[k-1];
    var d=oval(q-vec3f(0,-.047,-.076),vec3f(.184,.223,.141));
    // Preserve the winning clump chart for the beauty pass.
    var chart=vec3f(q.x,q.y,q.z);
    for(var i=0;i<14;i++){
        let f=f32(i%7);
        let back=f32(i/7);
        let phase=2.39*f+1.27*f32(k)+.77*side+back;
        let wave=sin(phase);
        let y0=.129-.046*f-.041*back+.012*wave;
        let y1=(-.103-.042*f+.049*wave)*drop-.021*back;
        let t=saturate((y0-q.y)/(y0-y1));
        let root=vec2f(.13-.0026*f*f,.027*f-.055-.11*back);
        let tip=vec2f(.243-.0059*f*f+.035*wave+.029*back,.031+.026*f-.148*back);
        let bend=sin(3.141593*t);
        let flow=mix(root,tip,t)+bend*vec2f(.027+.026*cos(5.*t+phase),.047+.019*wave);
        let axis=normalize(vec2f(.94-.132*f+.59*back,.21+.143*f));
        let v=q.xz-flow;
        let u=dot(v,vec2f(-axis.y,axis.x));
        let z=dot(v,axis);
        let width=.047+.011*wave;
        let taper=.0018+width*(1.-t)*(.92+1.16*t);
        let ridge=bend*(.004*cos(152.*u+phase+4.*t)+.002*cos(271.*u+phase-3.*t));
        let cap=max(q.y-y0,y1-q.y);
        let section=length(vec3f(.68*u,z+ridge,max(cap,0.)))-.59*taper;
        if .78*section<d {
            d=.78*section;
            chart=vec3f(u+.13*f32(i),t*.28,z);
        }
    }
    let primary=d;
    // Shorter coverts cross the roots of the longer layers.
    for(var j=0;j<5;j++){
        let f=f32(j);
        let phase=sin(4.81*f+side+f32(k));
        let root=vec3f(.151-.004*f*f,.079-.056*f,.02+.036*f);
        let tip=root+vec3f(.082-.013*f+.029*phase,(-.176+.036*phase)*drop,.043);
        d=min(d,cubic_lock(q,root,root+vec3f(.069,-.019,.028),
            tip+vec3f(-.042,.06,.039),tip,vec3f(.021,.027,.001),7));
    }
    // Crown locks sweep back over the skull, leaving the ear bowls open.
    for(var j=0;j<3;j++){
        let f=f32(j);
        let root=vec3f(.012+.036*f,.123-.009*f,.065-.011*f);
        let tip=vec3f(.1+.048*f,.113-.045*f,-.148);
        d=min(d,cubic_lock(q,root,root+vec3f(.026,.083,.011),
            tip+vec3f(-.018,.067+.011*side,.055),tip,vec3f(.024,.043,.003),8));
    }
    if d<primary {chart=vec3f(q.x-.34*q.z+.21*q.y,.13-q.y,q.z+.21*q.y);}
    return vec4f(d,chart);
}
fn headMass(p:vec3f,k:i32)->vec2f {
    let fur=f32(k);
    let controls=anatomySettings();
    let x=sqrt(p.x*p.x+.000002);
    let q=vec3f(x,p.yz);
    let depth=controls.w+select(0.,-.012,k==2);
    let snout=q-vec3f(0,0,depth*smoothstep(.048,.19,q.z));
    let dx=x-.061;
    let rise=select(.27,.15,k==6);
    let eye=vec3f(dx,q.y-.012-rise*dx,q.z-.116+.39*dx);
    let gap=controls.z*select(select(1.,.79,k==6),1.17,k==2);
    let r=clamp(dx/.032,-1.3,1.3);
    let arc=1.-r*r;
    let upper=eye.y-gap*arc;
    let lower=-eye.y-.8*gap*arc;
    let slit=max(abs(dx)-.032,max(upper,lower));
    var skull=oval(p,vec3f(.147,.153,.131));
    skull=join(skull,oval(q-vec3f(.081,-.027,.077),vec3f(.061,.071,.059)),.049);
    skull=join(skull,rod(q,vec3f(.016,.024,.113),vec3f(.112,.061,.076),.031,.033),.043);
    skull=join(skull,rod(snout,vec3f(0,.035,.111),vec3f(0,-.042,.176),.033,.048),.046);
    let jaw=rod(snout,vec3f(.051,-.066,.067),vec3f(.014,-.125,.139),.061,.047);
    let pad=oval(snout-vec3f(.039,-.079,.153),vec3f(.061,.048,.064));
    skull=join(join(skull,jaw,.055),pad,.04);
    skull=join(skull,oval(snout-vec3f(0,-.129,.146),vec3f(.073,.044,.051)),.033);
    // A rising lip line wraps around both whisker pads and stops at the cheek.
    let lip=snout.y+.111+.005*sin(min(1.,x/.083)*3.14159)-.006*smoothstep(.049,.092,x);
    let line=max(abs(lip)-.0028,max(.17-.45*x-snout.z,x-.089));
    skull=-join(-skull,line,.008);
    let philtrum=max(x-.0018,max(abs(snout.y+.089)-.022,.188-snout.z));
    skull=-join(-skull,philtrum,.005);
    let mask=snout.z>.138 && snout.y<-.047-.28*x && x<.098;
    // Carve the orbit, then roll its rim over a convex eye through an almond aperture.
    let shelf=oval(eye-vec3f(.004,-.018,-.011),vec3f(.048,.024,.027));
    skull=join(skull,shelf,.021);
    let socket=oval(eye-vec3f(0,0,.031),vec3f(.046,.028,.022));
    skull=-join(-skull,socket,.013);
    let upperRoll=length(vec2f(upper-.005,eye.z-.014))-.006;
    let lowerRoll=length(vec2f(lower-.006,eye.z-.009))-.007;
    let lids=max(min(upperRoll,lowerRoll),abs(dx)-.032);
    skull=join(skull,lids,.016);
    let opening=max(slit,max(.001-eye.z,eye.z-.03));
    skull=-join(-skull,opening,.003);
    var a=vec2f(skull,select(fur,20.,mask));
    let globe=oval(eye,vec3f(.036,.026,.016));
    let iris=length(eye.xy);
    let eyeTag=select(21.,22.,iris<.011 && iris>.005);
    a=put(a,max(globe,slit-.0006),eyeTag);
    a=put(a,max(x-.086,max(abs(lip)-.003,max(.166-.45*x-snout.z,snout.z-.184+.44*x))),21.);
    let nose=snout-vec3f(0,-.046,.206);
    let wing=clamp(.042+.59*nose.y,.018,.05);
    var leather=oval(nose,vec3f(wing,.024,.024));
    let nostril=oval(nose-vec3f(.028,.001,.018),vec3f(.01,.005,.009));
    leather=-join(-leather,nostril,.003);
    a.x=max(a.x,-nostril);
    a=put(a,leather,21.);
    let ear=q-vec3f(.139,.113,.004);
    a=put(a,max(oval(ear,vec3f(.049,.058,.033)),.039-length(ear-vec3f(0,0,.036))),fur);
    a=put(a,oval(ear-vec3f(0,0,.001),vec3f(.035,.043,.01)),24.);
    if k!=2 && k!=7 {a=put(a,ruff(p,k).x,fur+10.);}
    return a;
}
fn paw(p:vec3f,k:i32)->vec2f {
    // Local origin is on the ground. Compress the pad against a shared sole plane.
    let pad=oval(p-vec3f(0,.068,.044),vec3f(.104,.076,.133));
    let ankle=rod(p,vec3f(0,.151,-.026),vec3f(0,.076,.076),.063,.081);
    var d=join(pad,ankle,.044);
    let x=abs(p.x);
    let outer=x>.051;
    let toe=vec3f(x-select(.026,.076,outer),p.y-.046,p.z-select(.151,.122,outer));
    d=join(d,oval(toe,vec3f(.032,.052,.065)),.011);
    var a=vec2f(max(d,-p.y),f32(k));
    let claw=rod(toe,vec3f(0,.007,.051),vec3f(0,-.02,.083),.013,.001);
    return put(a,claw,20.);
}
// The four rays share a palm, but the middle knuckle leads and the little
// finger recedes. Keep keratin separate so a smooth union cannot bury its tip.
fn handMass(local:vec3f,k:i32,side:f32,arm:vec3f)->vec2f {
    let fur=f32(k);
    if length(local)>.235 {return vec2f(length(local)-.194,fur);}
    let cradle=k==6 && side>0.;
    let conjure=k==7 && side>0.;
    let lift=k==2;
    let scoop=cradle || conjure || lift;
    let rest=k==4 && side>0.;
    var p=local;
    if lift {p.z+=.563*side*p.x+select(.046,.003,side>0.);}
    if k==5 && side>0. {p=vec3f(-local.y,local.x,local.z);}
    if rest {p=vec3f(-local.y,local.z,-local.x);}
    // A slack sling, upright pole and resting fist close to different depths.
    let pressure=array<f32,7>(.78,1.06,.94,1.04,.86,.91,.98)[k-1];
    let curl=garment().z*select(pressure,.58,rest);
    let reach=garment().w;
    let palm=select(vec3f(.023,0,-.036),vec3f(0,-.01,.013),scoop);
    let volume=select(vec3f(.049,.075,.037),vec3f(.079,.04,.059),scoop);
    var skin=join(oval(p-palm,volume),rod(local,.073*arm,vec3f(0),.048,.041),.025);
    var nail=1.;
    for(var i=0;i<4;i++) {
        let j=f32(i)-1.5;
        let span=array<f32,4>(.74,.94,1.,.93)[i];
        let r=.019*span+.002;
        let y=.036*j;
        let bend=.006*j+.008*sin(1.7*f32(k)+j);
        var base=vec3f(.049*span,y,-.018);
        var joint=vec3f(.046*span,y+bend*.51,.039*span);
        var pad=vec3f(.032-.052*span*curl,y+bend-.014,.056*span);
        var tip=pad+vec3f(-.027,-.006,-.026*curl);
        var hook=vec3f(.004,-.003,-.028);
        if scoop {
            let x=.036*j;
            let arc=.012*j*j;
            base=vec3f(x,-.012,.022);
            joint=vec3f(x*1.09,.006,.078*span-arc*.38);
            pad=vec3f(x*1.16,.053*span,.105*span-arc*.63);
            tip=pad+vec3f(.003*j,.041*span*curl,.011-.023*(curl-1.));
            hook=vec3f(-.004*j,.023,-.017);
            if lift {
                let support=select(.009,.015,side<0.);
                joint=vec3f(x,.004,.057*span+support);
                pad=vec3f(x,.049*span,.065*span+support);
                tip=pad+vec3f(-.006*side,.034*span*curl,-.022*curl);
                hook=vec3f(0,.002,-.022);
            }
            if conjure {
                pad+=vec3f(.009*j,.002,-.027);
                tip=pad+vec3f(.012*j,.04*span,.024-.034*curl);
            }
        }
        let knuckle=rod(p,base,joint,r*1.16,r);
        let middle=rod(p,joint,pad,r,r*.88);
        let end=rod(p,pad,tip,r*.88,r*.71);
        let crest=length(p-joint)-r*1.095;
        let digit=join(join(min(knuckle,crest),middle,.011),end,.008);
        skin=join(skin,digit,.017);
        let clawRoot=tip+vec3f(0,0,.007);
        let apex=clawRoot+hook*.55+vec3f(-.006,.002,.004);
        nail=min(nail,min(rod(p,clawRoot,apex,.009,.006),rod(p,apex,clawRoot+hook,.006,.0008)));
    }
    var thenar=vec3f(-.009,.026,-.038);
    var hinge=vec3f(-.056,.066,.009);
    var thumb=vec3f(-.066+.039*reach,.039,.076);
    if scoop {
        thenar=vec3f(-.046,.001,-.019);
        hinge=vec3f(-.09,.035,-.007);
        thumb=vec3f(-.112,.086*reach,.023);
        if lift {thumb=vec3f(-.054,.09*reach,-.013);}
    }
    skin=join(skin,rod(p,thenar,hinge,.036,.026),.034);
    skin=join(skin,rod(p,hinge,thumb,.026,.02),.019);
    let point=select(vec3f(.031,-.019,-.003),vec3f(.008,.026,.006),scoop);
    nail=min(nail,rod(p,thumb,thumb+point,.013,.001));
    return put(vec2f(skin,fur),nail,20.);
}
fn tailMass(p:vec3f,k:i32,waist:f32,pose:f32)->vec2f {
    let fur=f32(k);
    let sweep=array<f32,7>(.14,.017,.08,-.023,.174,.058,.232)[k-1];
    let root=vec3f(0,waist,-.132);
    let low=vec3f(.29,.202+sweep,-.378);
    let flick=vec3f(.46,.344+sweep+.117*pose,-.187);
    let d=cubic_lock(p,root,vec3f(.054,waist-.146,-.49),low-vec3f(.168,0,.027),low,vec3f(.044,.023,.021),10);
    let hook=cubic_lock(p,low,low+vec3f(.168,0,.027),flick+vec3f(.069,-.124,-.074),flick,vec3f(.021,.019,.025),8);
    let tip=flick+vec3f(-.064,.124,.056);
    let tuft=cubic_lock(p,flick-vec3f(-.016,.037,.018),flick,flick+vec3f(-.089,.053,.039),tip,vec3f(.023,.071,.002),6);
    return put(vec2f(min(d,hook),fur),tuft,fur+10.);
}
fn grip(k:i32,s:f32)->vec3f {
    switch k {
        case 1: {return vec3f(.36*s,.646+.107*s,.257);}
        case 2: {return vec3f(.153*s,1.14,.303-.107*s);}
        case 4: {return select(vec3f(-.435,1.075,.212),vec3f(.366,.828,.146),s>0.);}
        case 5: {return select(vec3f(-.355,1.435,.183),vec3f(.113,1.319,.283),s>0.);}
        case 6: {return select(vec3f(-.395,1.128,.19),vec3f(.271,.95,.355),s>0.);}
        case 7: {return select(vec3f(-.365,1.346,.186),vec3f(.357,1.28,.32),s>0.);}
        default: {return select(vec3f(-.395,1.22,.19),vec3f(.338,.902,select(.114,.251,k==3)),s>0.);}
    }
}
fn faceOrigin(k:i32,h:f32)->vec3f {
    let pose=anatomySettings().x;
    let tilt=array<f32,7>(-.063,.051,-.039,.041,-.034,.043,-.048)[k-1]*pose;
    return vec3f(tilt*.61,h-select(.203,.17,k==2),.047+select(0.,.174+.072*pose,k==1));
}
fn living(p:vec3f,k:i32,h:f32,quilt:f32)->vec2f {
    let scout=k==1;
    let pose=anatomySettings().x;
    let lean=select(0.,.174+.072*pose,scout);
    let waist=h*.51-lean*.51;
    let broad=select(select(.263,.211,k==2||scout),.312,k==3);
    let chest=h-.416-select(0.,.085,scout);
    let cloth=array<f32,7>(27,32,23,24,27,27,31)[k-1];
    let mantle=select(cloth,25.,k==3||k==4);
    let q=vec3f(abs(p.x),p.yz);
    let s=select(-1.,1.,p.x>=0.);
    let stride=array<f32,7>(.101,-.117,.121,-.096,.076,-.064,.069)[k-1]*pose;
    let spread=array<f32,7>(.314,.158,.264,.236,.156,.171,.228)[k-1];
    let hip=vec3f(.116+.025*s*pose,waist,-.034);
    let knee=vec3f(.151+lean*.71+.038*s*pose,waist*.57+.033*s,.078+.86*lean+.69*stride*s);
    let heel=vec3f(mix(.181,spread,pose),.174,-.081+stride*s);
    let thigh=rod(q,hip,knee,.136,.092);
    let calf=rod(q,knee,heel,.088,.054);
    let back=smoothstep(-.044,.057,knee.z-q.z);
    let joint=flexJoin(thigh,calf,back);
    var a=vec2f(joint,select(cloth,24.,calf<thigh));
    let gastro=rod(q,mix(knee,heel,.21),mix(knee,heel,.81),.098,.061);
    let wrap=dot(q-knee,normalize(heel-knee));
    let cuff=.0035*cos(103.*wrap+10.*(q.z-knee.z))*smoothstep(.044,.13,wrap);
    a=put(a,gastro-cuff,select(31.,27.,scout));
    let patella=q-knee;
    a=put(a,oval(patella-vec3f(0,.016,.043),vec3f(.101,.103,.074)),cloth);
    // Carry the forward knee into long skirts. The garment owns the outer
    // surface here, so an unwrapped patella cannot punch through the fold.
    if k>=5 {
        a.x=max(a.x,p.y-.34);
    }
    let footSpace=q-vec3f(heel.x,0,heel.z+.034);
    let yaw=.145+.18*pose+.084*s;
    let foot=paw(vec3f(footSpace.x*cos(yaw)-footSpace.z*sin(yaw),footSpace.y,
        footSpace.z*cos(yaw)+footSpace.x*sin(yaw)),k);
    a=put(a,foot.x,foot.y);
    let t=saturate((p.y-waist)/(chest-waist));
    let tilt=array<f32,7>(-.063,.051,-.039,.041,-.034,.043,-.048)[k-1]*pose;
    let torso=vec3f(p.x-tilt*t,p.y-waist,p.z+.02-lean*t-.31*tilt*clamp(p.x/.14,-1.,1.)*t);
    let rib=oval(torso-vec3f(0,(chest-waist)*.56,0),vec3f(mix(.199,broad,t),.39,.164+.043*t));
    let pec=oval(vec3f(abs(torso.x)-broad*.36,torso.y-.415,torso.z-.094),vec3f(.59*broad,.138,.134));
    // Taper the padded yoke under the neck wraps, including the baldric.
    let neckWrap=select(0.,1.,k==2 || k==7);
    let tuck=neckWrap*smoothstep(.322,.5,torso.y)*smoothstep(.045,.18,torso.z);
    let trunk=join(rib,pec,.062)+.083*tuck;
    let fabric=garment();
    let strap=torso.x+.172-.65*torso.y;
    let clearance=max(abs(strap)-.032,max(-torso.z,abs(torso.y-.26)-.243));
    let slope=array<f32,7>(-.24,.21,.17,-.089,.32,-.29,.11)[k-1];
    let waistLine=torso.y+slope*torso.x-.013*sin(16.*torso.x);
    let uv=vec2f(.243*atan2(torso.x,torso.z),waistLine+.042*t);
    var tunic=trunk;
    if k==2 || k==3 {
        let grid=select(uv,vec2f(uv.x+uv.y,uv.y-uv.x)*.707,k==2);
        tunic-=quilt_relief(grid,vec2f(.07634,.073),min(clearance,waistLine-.056),quilt*(1.-tuck));
    } else {
        let pull=waistLine-.139-.21*abs(torso.x+.082);
        tunic=pleat(trunk,pull,.011*fabric.x);
        tunic=pleat(tunic,pull-.074+.22*torso.x,.008*fabric.x);
    }
    a=put(a,cinch(tunic,clearance),cloth);
    // A slung belt binds the skirt and the torso at the same waist.
    let girth=length(vec2f(torso.x,1.23*torso.z))-.241;
    let belt=max(girth,abs(waistLine)-.052);
    a=put(a,belt,24.);
    a=put(a,length(vec2f(girth,abs(waistLine)-.043))-.006,select(24.,25.,k>2));
    a=put(a,oval(torso,vec3f(.237,.132,.184)),24.);
    let knot=array<f32,7>(-.082,.059,.012,-.043,.076,-.095,.096)[k-1];
    let clasp=torso-vec3f(knot,-slope*knot,.218-.97*knot*knot);
    a=put(a,oval(clasp,vec3f(.071,.058,.023)),25.);
    a=put(a,band(vec3f(clasp.x,clasp.z-.013,1.19*clasp.y),.055,.007),25.);
    a=put(a,oval(clasp-vec3f(0,0,.021),vec3f(.032,.028,.009)),26.);
    let shoulder=vec3f(broad+s*tilt,chest-.045-.39*lean-.68*s*tilt,.52*lean+.31*tilt*s);
    let hand=grip(k,s);
    let wrist=vec3f(abs(hand.x),hand.yz);
    let flare=select(.026,.103,s<0. || k==2);
    var elbow=vec3f(broad+flare+.42*s*tilt,chest-.346-.37*lean-.034*s,
        mix(.019+.38*lean,wrist.z,.16)-pose*select(.098,.032,scout||k==2));
    if s>0. && k==5 {elbow=vec3f(.342,1.097,.123);}
    if s>0. && k==7 {elbow=vec3f(.388,1.09,.054);}
    if s<0. && k==5 {elbow=vec3f(.417,1.223,-.053);}
    let upper=rod(q,shoulder,elbow,.109,.072);
    let fore=rod(q,elbow,mix(elbow,wrist,.82),.086,.052);
    let inside=smoothstep(-.032,.071,q.z-elbow.z);
    a=put(a,flexJoin(upper,fore,inside),select(cloth,24.,fore<upper));
    let sleeve=rod(q,shoulder,mix(shoulder,elbow,.53),.134,.084);
    let edge=dot(q-mix(shoulder,elbow,.48),normalize(elbow-shoulder));
    let seamAngle=atan2(q.x-shoulder.x,q.z-shoulder.z);
    let sleeveGrid=vec2f(.121*seamAngle,edge+.014*sin(3.*seamAngle));
    let deltoid=plateFold(sleeve,edge)-select(0.,quilt_relief(sleeveGrid,vec2f(.076,.066),abs(edge),quilt),k==2);
    a=put(a,deltoid,mantle);
    let bracer=rod(q,mix(elbow,wrist,.19),mix(elbow,wrist,.71),.091,.06);
    let seam=dot(q-mix(elbow,wrist,.68),normalize(wrist-elbow));
    a=put(a,plateFold(bracer,seam),select(24.,25.,abs(seam)<.011 && k>2));
    let fingers=q-wrist;
    let digits=handMass(fingers,k,s,normalize(elbow-wrist));
    a=put(a,digits.x,digits.y);
    // Cross-body baldric follows the chest instead of bridging the armpit.
    if k!=4 && k!=6 && k!=7 {
        let chestShell=trunk-.009;
        a=put(a,max(clearance,abs(chestShell)-.012),24.);
        let piping=length(vec2f(abs(strap)-.025,chestShell-.012))-.003;
        a=put(a,max(piping,max(-torso.z,abs(torso.y-.26)-.235)),select(24.,25.,k>2));
        a=put(a,oval(torso-vec3f(.033,.311,.2),vec3f(.041,.041,.016)),25.);
    }
    if k==3 || k==4 {
        let pauldron=q-shoulder;
        for(var j=0;j<3;j++){
            let f=f32(j);
            let plate=pauldron+vec3f(-.019*f,.064*f,0);
            let lip=plate.y+.022+.24*plate.x+.008*cos(6.*seamAngle);
            let cap=oval(plate,vec3f(.165-.009*f,.152,.199-.009*f));
            let shell=plateFold(cap,lip-.021);
            a=put(a,max(-lip,shell),select(select(24.,25.,j==0),25.,lip<.014));
            let bead=length(vec2f(cap,lip-.006))-.008*fabric.x;
            a=put(a,bead,25.);
            // Convert the angular pitch to metres before rounding the studs.
            let rivet=.021*sin(8.*seamAngle);
            a=put(a,length(vec3f(cap,lip-.034,rivet))-.009,25.);
        }
    }
    if scout {
        let rag=torso+vec3f(.046,.133,-.199);
        let fringe=abs(rag.x)-.112+.15*abs(rag.y);
        let hem=rag.y+.199+.043*sin(74.*rag.x)+.017*sin(189.*rag.x);
        let pleats=rag.z+.025*sin(47.*rag.x+3.*rag.y)+.27*rag.y;
        a=put(a,max(abs(pleats)-.011,max(fringe,max(-hem,rag.y-.098))),27.);
    }
    let face=p-faceOrigin(k,h);
    a=put(a,rod(face,vec3f(0,-.24,-.089),vec3f(0,-.04,-.03),.157,.122),f32(k));
    if length(face)<.66 {
        let head=headMass(face,k);
        a=put(a,head.x,head.y);
    }
    if p.z<.066 && p.y<waist+.13 {
        let tail=tailMass(p,k,waist,pose);
        a=put(a,tail.x,tail.y);
    }
    return a;
}
