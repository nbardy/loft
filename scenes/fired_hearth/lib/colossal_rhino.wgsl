fn localDir(w:vec3f)->vec3f {return vec3f(-w.z,w.y,w.x);}
// The peak acceleration of a fixed swing curve scales as length/time².
// Give a longer step more time. Both ends of a sweep and the photographed
// pose must agree, while the defenders keep the real simulation clock.
fn strideAt(seconds:f32)->f32 {return saturate(seconds/sqrt({{ADVANCE}}()/1.94));}
// Body travels toward -X. Keep directions translation-free for normals and light rays.
fn travel()->vec3f {return vec3f({{ADVANCE}}()*(.35-controls().x),0,0);}
fn localPoint(w:vec3f)->vec3f {return localDir(w)-travel();}
fn unite(a:f32,b:f32,k:f32)->f32 {
    let h=max(0.,1.-abs(a-b)/k);
    return min(a,b)-k*h*h*h/6.;
}
fn egg(p:vec3f,r:vec3f)->f32 {
    let u=p/r;
    return length(u)*(length(u)-1.)/max(.0001,length(u/r));
}
fn block(p:vec3f,r:vec3f,k:f32)->f32 {
    let q=abs(p)-r+k;
    return length(max(q,vec3f(0)))+min(0.,max(q.x,max(q.y,q.z)))-k;
}
fn sweep(p:vec3f,a:vec3f,b:vec3f,r:f32,s:f32)->f32 {
    let v=b-a;
    // The nearest sphere shifts towards the wider end of a conical sweep.
    let u=dot(p-a,v)/dot(v,v);
    let dr=s-r;
    let t=saturate(u+dr*length(p-a-v*u)/sqrt(max(.00001,dot(v,v)-dr*dr)));
    return length(p-a-v*t)-mix(r,s,t);
}
fn tilt(p:vec3f,a:f32)->vec3f {
    return vec3f(p.x*cos(a)+p.y*sin(a),p.y*cos(a)-p.x*sin(a),p.z);
}
fn addPart(h:vec2f,d:f32,id:f32)->vec2f {return select(h,vec2f(d,id),d<h.x);}
// Both shape and fibre coordinates use the same curved centreline.
fn hornBend(reach:f32,rise:f32)->vec3f {
    return vec3f(.282*rise+.184*abs(reach),.13*rise,0.);
}
fn secondHorn()->f32 {return mix(-.298,.463,smoothstep(.22,1.31,controls().w));}
fn arcHorn(q:vec3f,r:f32,reach:f32,rise:f32)->f32 {
    // The minimum of |C(t)-q|²-R(t)² has the same zero surface as the
    // continuous union of spheres. Solve its stationary point instead
    // of joining a row of cones, whose normals left bands on the horn.
    let end=vec3f(-reach,rise,0.);
    let a=hornBend(reach,rise);
    let b=end-a;
    let dr=r-.038;
    var t=saturate(dot(q,end)/dot(end,end));
    for(var i=0;i<4;i++){
        let v=(a*t+b)*t-q;
        let u=2.*t*a+b;
        let radius=.038+dr*(1.-t)*(1.-.428*t);
        let slope=dr*(.856*t-1.428);
        let g=dot(v,u)-radius*slope;
        let h=dot(u,u)+2.*dot(v,a)-slope*slope-.856*radius*dr;
        t=saturate(t-g/max(.1,h));
    }
    let shaft=length((a*t+b)*t-q)-(.038+dr*(1.-t)*(1.-.428*t));
    return min(shaft,min(length(q)-r,length(q-end)-.038));
}
fn headAction()->vec4f {return {{HEAD_ACTION}}(carriesRider,controls().x,0.);}
fn headPitch()->f32 {return headAction().x;}
fn wirePull(side:f32)->f32 {return {{HEAD_ACTION}}(carriesRider,controls().x,side).y;}
const neckPivot=vec3f(-2.69,4.13,0);
fn headFrame(q:vec3f,a:f32)->vec3f {
    let v=tilt((q-neckPivot).xzy,-headAction().z).xzy;
    return neckPivot+tilt(v,a);
}
// Undo the rotations in reverse order. The two irons must occupy
// the same point in the skull field and at the end of each wire.
fn fromHead(q:vec3f)->vec3f {
    let v=tilt(q-neckPivot,-headPitch());
    return neckPivot+tilt(v.xzy,headAction().z).xzy;
}
fn pairedHead(q:vec3f,a:f32)->vec3f {
    let v=headFrame(q,a);
    return vec3f(v.xy,abs(v.z));
}
fn head(p:vec3f,body:vec2f)->vec2f {
    var d=egg(tilt(p-vec3f(-4.07,3.94,0),.46),vec3f(1.86,1.32,1.13));
    d=unite(d,egg(tilt(p-vec3f(-4.85,3.24,0),.33),vec3f(1.52,.96,.91)),.65);
    d=unite(d,egg(tilt(p-vec3f(-4.83,2.871,0),.29),vec3f(1.512,.735,.954)),.439);
    // V9's flexible upper lip wraps around the boxy grazing muzzle. A
    // separate chin pad carries its weight below the mouth corners.
    let sn=p-vec3f(-5.682,2.913,0);
    d=unite(d,block(tilt(sn,.126),vec3f(.776,.646,.921),.426),.326);
    d=unite(d,egg(sn-vec3f(.051,-.494,0),vec3f(.704,.318,.824)),.16);
    d=unite(d,egg(p-vec3f(-5.746,3.683,0),vec3f(.806,.72,.826)),.229);
    let nostril=tilt(sn-vec3f(-.381,.151,.856),.201);
    let inlet=nostril-vec3f(-.134,-.079,.134);
    let form=vec3f(inlet.x,inlet.y+.032*sin(8.96*inlet.x)+.11*inlet.x*inlet.x,inlet.z);
    let rim=length(vec2f(.737*form.x,form.y));
    d=unite(d,egg(nostril,vec3f(.458,.353,.309)),.142);
    d-=.044*(1.-smoothstep(0.,.101,abs(rim-.223)))*(1.-smoothstep(.017,.273,abs(inlet.z)));
    d=-unite(-d,egg(form,vec3f(.286,.183,.411)),.056);
    d=unite(d,egg(form-vec3f(.119,-.114,-.037),vec3f(.153,.096,.183)),.046);
    d=unite(d,egg(tilt(sn-vec3f(-.434,.276,.292),.33),vec3f(.329,.398,.456)),.271);
    let skinDrift=grain3(p*7.61)-.5;
    let bridge=sn.y-.462-.247*sn.x+.104*sin(3.37*sn.z+1.38*sn.x)+.036*skinDrift;
    let nasal=1.-smoothstep(.171,.898,abs(sn.x+.366));
    d={{FOLD}}(d,bridge,.071,nasal,.488);
    d+=nasal*rolledPleat(bridge-.154+.046*sin(7.42*sn.z),.088,.022);
    let hook=(1.-smoothstep(.04,.665,sn.z))*smoothstep(.056,.723,-sn.x);
    let lip=sn.y+.341+.153*hook-.086*sn.x+.041*sin(sn.x*6.39)+.016*sin(11.*sn.z+2.81*sn.x)+.019*skinDrift;
    let corner=1.-smoothstep(.034,.449,abs(sn.x-.342));
    let front=1.-smoothstep(.163,.643,sn.x);
    d-=front*(.118*(1.-smoothstep(.006,.281,abs(lip-.121)))
        +.047*(1.-smoothstep(0.,.152,abs(lip+.123))));
    d={{FOLD}}(d,-lip-.143,.074,corner,.62);
    // The cheek bunches above the corner and rolls into the nostril.
    let pad=sn.y+.039-.262*sn.x+.03*sin(7.41*sn.x+1.65*sn.z)+.037*skinDrift;
    d={{FOLD}}(d,pad,.095,(1.-smoothstep(.04,.54,abs(sn.x-.134)))*smoothstep(.55,.89,sn.z),.618);
    let slit=length(vec2f(lip,max(sn.x-.481,0.)))-.019-.018*corner;
    // Bound the cut from the outside so the mouth cannot open into
    // the far cheek, even when the nose is lowered.
    d=-unite(-d,max(slit,-d-.106-.04*corner),.041);
    let cfg=expressionSettings();
    let eye=tilt((p-vec3f(-4.74,3.75,1.014)).xzy,.158).xzy;
    if length(eye)<.85 {d=orbitSkin(eye,d,cfg.x);}
    // In forward stance the digits enter the head query region. Keep the
    // winning body material when the face and ear are farther away.
    let ear=pinna(p,cfg.y);
    let mainHorn=arcHorn(p-vec3f(-5.91,3.96,0),.657,controls().w,2.221);
    let smallHorn=arcHorn(p-vec3f(-5.04,4.34,0),.457,secondHorn(),1.114);
    let horn=min(mainHorn,smallHorn);
    if abs(horn)<.46 && p.y>3.17 && p.y<5.13 {
        let scuff=grain3(p*12.72)-.5;
        let rimY=mix(4.214,4.612,smoothstep(-5.67,-5.31,p.x))+.081*skinDrift+.067*scuff;
        let boss=-unite(.044+.021*skinDrift-horn,rimY-p.y,.08);
        d=unite(d,boss,.104);
    }
    let tag=select(0.,body.y,body.x<min(d,ear));
    d=unite(unite(body.x,d,.69),ear,.173);
    var hit=addPart(vec2f(d,tag),length(eye)-.164,2.);
    return addPart(hit,horn,1.);
}
// Start with one flared weight-bearing pad. Grassland's three keratin
// walls pass under it. The roots share flesh all the way across the foot.
fn foot(f:vec3f,shank:f32,load:f32)->vec2f {
    let width=.58+.066*load;
    let flare=1.-smoothstep(-.457,.178,f.y);
    let plan=vec2f(f.x+.094*flare,(1.012+.156*(1.-flare)*abs(f.z))*f.z);
    let wall=length(plan)-width+.205*(1.-flare)+.029*smoothstep(.02,.43,f.x);
    let heelPad=egg(f-vec3f(.218,-.231,0),vec3f(.339,.276,width*.807));
    let sole=abs(f.y+.137)-.493+.111*smoothstep(.147,.53,f.x);
    var d=unite(shank,unite(-unite(-wall,-sole,.238),heelPad,.156),.237);
    var nails=10.;
    for(var i=0;i<2;i++){
        let j=f32(i);
        let q=vec3f(f.xy,abs(f.z));
        let toe=q-vec3f(-.487+.151*j,-.419-.011*j,j*(width-.275));
        let u=tilt(toe.xzy,-.741*j).xzy;
        let bulb=egg(u,vec3f(.286-.037*j,.294-.031*j,.27-.047*j));
        d=unite(d,bulb,.137);
        // Fractures and worn top corners break the transverse highlight.
        let z=select(f.z,u.z,i==1);
        let crown=u.y+1.316*z*z+.013*sin(34.7*z+4.61*u.x+j)+.006*sin(58.*z-6.21*u.x);
        let nick=.016*smoothstep(.072,.21,abs(z))+.012*sin(14.2*z-2.99*u.x);
        let hoof=vec3f(u.x-.279*u.y+.347*z*z,crown+nick,z);
        let nail=block(hoof,vec3f(.333-.019*j,.172-.011*j,.226-.032*j),.098);
        nails=min(nails,nail);
    }
    return vec2f(bevel(min(d,nails),-f.y-.505),select(0.,3.,nails<d));
}

struct LegPose {
    hip:vec3f, elbow:vec3f, wrist:vec3f, heel:vec3f, lift:f32, roll:f32,
}
fn legPose(fore:bool,phase:f32,near:bool)->LegPose {
    let settings=strideSettings();
    let x=select(4.09,-1.34,fore);
    // Stance lasts 62% of a cycle. The heel advances in body coordinates
    // exactly as fast as the trunk retreats, including through phase wrap.
    let u=saturate((phase-.62)/.38);
    let lift=16.*u*u*(1.-u)*(1.-u);
    let metres={{ADVANCE}}();
    let reach=smoothstep(1.94,3.26,metres);
    let sweepX=metres*(phase-.31-smoothstep(0.,1.,u));
    let drag=select(-.08,.31,fore)*lift;
    let heel=vec3f(x+select(.12,-.14,fore)+sweepX+drag,
                   .499+select(.49,.72,fore)*lift,1.24);
    let hip=vec3f(x+(.16+.066*reach)*sweepX,3.87+.058*lift,1.05);
    // The stifle drops as the hind foot drives back. At long reach
    // let the elbow follow the planted forefoot before bending the wrist.
    // This keeps the two circles intersecting through the full extension.
    let shin=select(.994,.996,fore);
    let upper=select(1.31,1.106,fore);
    let joint=x+select(-.418,.19,fore)+(.48+reach*select(.127,.153,fore))*sweepX
        +select(-.298,.065,fore)*lift;
    let height=2.54+select(.31,.17,fore)*lift;
    let dx=heel.x-joint;
    let lengthLimit=shin+upper-.013;
    let top=heel.y+sqrt(max(.0001,lengthLimit*lengthLimit-dx*dx));
    let eased=unite(height,top,.191);
    // The measured short walk is also the source of the recorded contacts.
    let elbow=vec3f(joint,mix(height,eased,select(1.,reach,fore)),1.21);
    let chord=heel.xy-elbow.xy;
    let span=length(chord);
    let axis=chord/span;
    let pole=vec2f(axis.y,-axis.x)*select(-1.,1.,fore);
    let along=.5*(span+(upper*upper-shin*shin)/span);
    let arc=sqrt(max(.0064,upper*upper-along*along));
    let wrist=vec3f(elbow.xy+axis*along+pole*arc*select(1.,settings.x/.84,fore),1.24);
    let roll=select(.29+.147*reach,settings.y,fore)*lift*(1.03-.58*u);
    let straight=LegPose(hip,elbow,wrist,heel,lift,roll);
    if !fore || !near {return straight;}
    let offset=headAction().w;
    if offset==0. {return straight;}

    // Rotate both segments about the forward axis through the heel.
    // Fix the elbow's lateral position and let it lower to keep the
    // foot flat. One rotation preserves both lengths and the bend.
    let a=elbow.yz-heel.yz;
    let height2=dot(a,a);
    let lateral=a.y-offset;
    let b=vec2f(sqrt(max(0.,height2-lateral*lateral)),lateral);
    let c=dot(a,b)/height2;
    let s=(a.x*b.y-a.y*b.x)/height2;
    let v=wrist.yz-heel.yz;
    let pad=heel+vec3f(0,0,offset);
    let hand=vec3f(wrist.x,pad.yz+c*v+s*vec2f(-v.y,v.x));
    let upperJoint=vec3f(elbow.x,heel.y+b.x,elbow.z);
    return LegPose(hip,upperJoint,hand,pad,lift,roll);
}
fn leg(p:vec3f,fore:bool,phase:f32,relief:f32,near:bool)->vec2f {
    let joints=legPose(fore,phase,near);
    let settings=strideSettings();
    let hip=joints.hip;
    let elbow=joints.elbow;
    let wrist=joints.wrist;
    let heel=joints.heel;
    let lift=joints.lift;
    let flex=select(-1.,1.,fore);
    let v=p-wrist;
    let inside=smoothstep(-.158,.409,flex*v.x+.091*v.y-.151*abs(v.z));
    let nearJoint=1.-smoothstep(.48,.87,length(v.xy));
    let bulk={{ANATOMY}}().x;
    let forearm=sweep(p,elbow,wrist,.666,.453);
    var lower=sweep(p,wrist,heel,.464,.409);
    let up=normalize(elbow-wrist);
    let down=normalize(wrist-heel);
    // Measure closure in the solved pose. The inside of a folded knee
    // bunches even when the foot has already begun its descent.
    let bendLoad=smoothstep(.036,.789,1.-dot(up,down));
    let release=1.-bendLoad;
    let gain=relief*settings.z;
    if !fore {
        // The lower leg narrows below the hock, then meets the broad pad.
        // Restrict the change to the span between the two joint centres.
        let shaft=heel-wrist;
        let at=saturate(dot(v,shaft)/dot(shaft,shaft));
        lower+=(.047-.013*bulk)*16.*at*at*(1.-at)*(1.-at);
    }
    var d=wristJoin(forearm,lower,inside*lift);
    if fore {
        // Sling the shoulder over the front of the planted column. The
        // lower lip rides with the elbow while the blade stays on the ribs.
        let blade=hip+vec3f(.245,.818,-.312);
        let chest=elbow+vec3f(-.544-.095*bulk,.533,-.189);
        let shoulder=sweep(p,blade,chest,1.054+.225*bulk,.786+.233*bulk);
        let triceps=sweep(p,hip+vec3f(.164,.18,-.075),elbow,1.007+.143*bulk,.685);
        d=unite(d,unite(shoulder,triceps,.54),.361);
        let bend=p-elbow;
        let variegation=grain3(bend*vec3f(3.24,4.41,3.39))-.5;
        let seam=bend.y-.246+.011*bend.x+.303*bend.x*bend.x+.062*bend.z
            +.033*sin(6.6*bend.z+3.7*bend.x)+.063*variegation;
        let cuff=(1.-smoothstep(.291,1.139,abs(bend.x+.065)))*smoothstep(.018,.586,bend.z);
        let slack=saturate(.52+.26*bendLoad+.22*cos(6.2831853*(phase-.052)));
        let radius=(.185+.056*variegation+.018*sin(5.3*bend.x))*gain;
        let branch=seam+.167+.161*bend.x+.068*sin(4.84*bend.x+.93)+.041*variegation;
        // A shared bank keeps the crossing from growing a pendant tip.
        let top={{FOLD}}(d,seam,radius,cuff,.543+.408*slack);
        let gather=cuff*smoothstep(-.723,.097,bend.x)*(1.-smoothstep(.106,.883,bend.x));
        let bottom={{FOLD}}(d,branch,.509*radius,gather,.305+.336*slack);
        d=min(top,bottom);
    } else {
        // Stifle in front, point of hock behind. Narrowing the transverse
        // radius leaves a long plane down the back without a second globe.
        let seat=hip+vec3f(.154,.236,-.424);
        let knee=elbow+vec3f(-.132,.151,-.121);
        let scale=vec3f(1.,1.,1.128);
        let thigh=sweep(scale*p,scale*seat,scale*knee,1.137+.273*bulk,.724+.141*bulk);
        let heelTop=wrist+vec3f(.166,.386,-.087);
        let ham=sweep(scale*p,scale*(seat+vec3f(.433,-.265,.193)),scale*heelTop,.794+.173*bulk,.224+.058*bulk);
        d=unite(d,unite(thigh,ham,.52),.42);
        // The outer head of the thigh spans the knee obliquely. Blending
        // a broad plane here leaves a hollow ahead of the Achilles.
        let outer=hip+vec3f(.183,.526,.094);
        let tip=elbow+vec3f(.086,.128,.181);
        d=unite(d,sweep(p,outer,tip,.686+.176*bulk,.393+.083*bulk),.499);
        let gaskin=sweep(p,elbow+vec3f(.063,.123,-.058),wrist+vec3f(-.132,.21,0),.672+.081*bulk,.363);
        d=unite(d,gaskin,.256);
        // The broad, weight-bearing face of the thigh meets the cord on
        // the rear plane. The cord ends at the hock, above the ankle.
        let crest=hip+vec3f(.517,.178,.249);
        let hollow=wrist+vec3f(.139,.425,.134);
        let cord=sweep(p,crest,hollow,.53+.111*bulk,.201);
        d=unite(d,cord,.363);
        let cap=egg(tilt(p-knee-vec3f(-.369,-.041,.443),.354),vec3f(.459,.432,.365));
        d=unite(d,cap,.262);
        // A sloping point of hock and a long Achilles share one heel.
        // Let the calf fill out above the hock as the knee closes.
        let head=elbow+vec3f(.18,.363,.327);
        let insertion=wrist+vec3f(-.153,.41,.237);
        let calf=sweep(p,head,insertion,.336+.048*bulk,.209+.033*bendLoad);
        d=unite(d,calf,.31);
        let calcaneus=wrist+vec3f(.411,.234,-.043);
        let tendon=sweep(p,calcaneus,heel+vec3f(.146,.199,0),.214,.129);
        d=unite(d,tendon,.151);
    }
    // Extensor ridge runs down the outer face and disappears into the carpus.
    let line=normalize(elbow.xy-wrist.xy);
    let across=dot(v.xy,vec2f(line.y,-line.x));
    let along=dot(v.xy,line);
    let tendon=across+.18*flex-.07*along;
    d-=.044*exp(-52.*tendon*tendon)*smoothstep(.16,.41,v.z)
        *smoothstep(-.25,.17,along)*(1.-smoothstep(.72,1.47,along));
    let wrinkle=grain3(v*vec3f(4.2,6.67,4.79))-.5;
    let crease=v.y-.191*v.x*flex*lift+.203*v.z*v.z+.047*sin(6.*v.x+3.*v.z)+.056*wrinkle;
    let squeeze=(.057+.943*inside)*nearJoint;
    let swelling=(.074+.023*wrinkle+.019*sin(6.71*v.z+.4))*gain;
    d={{FOLD}}(d,crease,swelling,squeeze,.196+.761*bendLoad);
    let offshoot=crease+.157+.195*flex*v.x+.047*sin(5.3*v.z)+.024*wrinkle;
    d={{FOLD}}(d,offshoot,.677*swelling,squeeze*inside,.279+.61*bendLoad);
    let f=tilt(p-heel,joints.roll);
    var hit=foot(f,d,1.-lift);
    // Fold the joined pad and the shank together. Folding only the
    // shank buried the lower ridges under the loaded foot.
    if hit.y==0. && abs(f.y-.2)<.665 {
        let aLoad=saturate(.65*release+.35*(1.-lift));
        let ripple=grain3(vec3f(f.x*7.1,f.y*14.3,f.z*7.7))-.5;
        let ankle=f.y-.18+.104*f.x+.129*f.z*f.z+.032*sin(4.15*f.z+2.77*f.x)
            +.011*sin(9.8*f.z-6.23*f.x)+.026*ripple;
        let wrap=(1.-smoothstep(.32,.57,f.x))*(1.-smoothstep(.41,.633,abs(f.y-.2)));
        let grain=grain3(f*vec3f(16.1,13.4,17.86)+3.74)-.5;
        let knot=grain3(f*vec3f(3.2,4.9,5.123)-4.52)-.5;
        let radius=gain*(.039+.009*wrinkle+.012*ripple+.018*knot);
        let gathered=saturate(.811+.178*cos(5.58*f.z+1.08+3.62*f.x)+.301*knot);
        // The three rolls sit on one pad. Applying them in succession
        // made a flared cuff where the oblique paths crossed.
        let lowerLip=ankle+.11-.063*f.z+.032*sin(6.63*f.x+1.4)+.029*ripple+.015*grain;
        let upperLip=ankle-.129-.072*f.z-.041*sin(7.33*f.z-3.18*f.x)+.028*knot-.01*grain;
        let mid={{FOLD}}(hit.x,ankle+.013*grain+.032*knot,radius,wrap*gathered,.214+.387*aLoad);
        let side=wrap*(1.-smoothstep(.137,.593,f.z+.117*knot));
        let bottom={{FOLD}}(hit.x,lowerLip,.991*radius,side*(1.406-.489*gathered),.262+.321*aLoad);
        let high={{FOLD}}(hit.x,upperLip,.708*radius,wrap*(1.-smoothstep(.092,.591,abs(f.z+.221))),.253+.32*aLoad);
        let fork=lowerLip+.078-.23*f.z+.032*knot-.017*grain;
        let toeEdge=wrap*smoothstep(-.153,.234,f.z)*(1.-smoothstep(.36,.566,f.z));
        let tip={{FOLD}}(hit.x,fork,.689*radius,toeEdge,.198+.316*aLoad);
        hit.x=min(min(tip,mid),min(bottom,high));
    }
    // Keep a continuous compressed skirt under the irregular crest. Vary
    // the runout more than the height so the toes never sit on a plinth.
    // Fade at the old pin before moving the footprint to the next pin.
    // A vertical subtraction left isolated grains chasing the raised sole.
    let pin={{ADVANCE}}()*(phase-.31-select(0.,1.,phase>.81));
    let base=vec2f(select(4.21,-1.48,fore)+pin,heel.z);
    let a=p.xz-base+vec2f(.101,0);
    let radial=length(a*vec2f(.873,1.));
    let front=smoothstep(-.13,.6,-a.x);
    let bankBound=length(vec2f(.72*(radial-.65),p.y+.19*lift))-.49;
    if bankBound>.08 {return vec2f(min(hit.x,bankBound),hit.y);}
    let soil=vec3f(p.x+.101,p.y+.499,p.z)+travel();
    let lump=grain3(soil*6.2);
    let chip=grain3(soil*22.);
    let grit=grain3(soil*53.);
    let edge=radial-.601+.116*(lump-.5)+.039*(chip-.5);
    let height=processionSettings().z*(.57+.31*front+.49*lump);
    let crest=height+.048*(chip-.5)+.018*(grit-.5);
    let spread=.163+.234*lump+.137*front;
    let slope=select(.225,spread,edge>0.);
    let falloff=1.-smoothstep(.0,slope,abs(edge));
    let ridge=p.y+.012+.12*lift-crest*falloff*(1.-smoothstep(.0,.24,lift));
    let bank=max(ridge,abs(edge)-slope);
    return addPart(hit,bank,8.);
}
fn restPoint(q:vec3f)->vec3f {
    let gait=cos(6.2831853*controls().x);
    let flank=smoothstep(1.95,3.24,q.y)*(1.-smoothstep(4.85,6.1,q.y));
    let shift=.19*gait*flank*tanh(q.z)*sin(1.32*q.x)*(1.-smoothstep(2.,4.,abs(q.x)));
    return q+vec3f(shift,0,0);
}
fn legPhase(q:vec3f,fore:bool)->f32 {
    return fract(controls().x+select(.49,.21,fore)+select(.5,0.,q.z>0.));
}
fn shoulderLoad(phase:f32)->f32 {return .5+.5*cos(6.2831853*(phase-.051));}
fn restingCheek(p:vec3f)->vec3f {return {{SKIN_REST}}(p);}

// Preserve the torso inverse warp above the elbow. Use the very same
// centres and foot rotation as the distance evaluator below it.
fn hideChart(pos:vec3f)->vec3f {
    let p=restingCheek(pos);
    var trunk=restPoint(p);
    // At full reach a toe crosses the old head cutoff. Finish the
    // limb chart first, then blend toward the jaw ahead of the toes.
    let face=headFrame(trunk,headPitch());
    // A travelling stride can put the toe below the throat.
    let lower=1.-smoothstep(1.39,2.67,p.y);
    let blend=smoothstep(-3.54,-3.014,p.x+.836*lower);
    // At the middle of the neck, the lip moves out by about one fold
    // radius. Carry the cells out with it instead of sampling a new
    // slice of noise on every frame. The inner bank moves less.
    if p.x > -3.54 && p.x < -1.31 && p.y>2.1 && p.y<5.77 {
        let y=trunk.y-3.91;
        let u=trunk.x+2.654-.156*y+.17*y*y;
        let release=1.-shoulderLoad(legPhase(p,true));
        let zone=(1.-smoothstep(.04,1.13,abs(u)))*smoothstep(.44,1.341,abs(p.z))
            *(1.-smoothstep(.29,1.788,abs(y)))*smoothstep(-3.54,-3.11,p.x)
            *(1.-smoothstep(-1.82,-1.31,p.x));
        let drift=release*zone*neckDepth(strideSettings().z);
        trunk+=vec3f(.037-.094*u,0.,sign(p.z)*(.389+.132*u))*drift;
    }
    if p.y>3.83 || blend==0. {return mix(face,trunk,blend);}
    let fore=p.x<1.4;
    let j=legPose(fore,legPhase(p,fore),p.z>0.);
    let r=legPose(fore,.31,false);
    let a=restSegment(p.xy,j.hip.xy,j.elbow.xy,r.hip.xy,r.elbow.xy);
    let b=restSegment(p.xy,j.elbow.xy,j.wrist.xy,r.elbow.xy,r.wrist.xy);
    let c=restSegment(p.xy,j.wrist.xy,j.heel.xy,r.wrist.xy,r.heel.xy);
    let footUV=tilt(p-j.heel,j.roll);
    let bisect=normalize(normalize(j.wrist.xy-j.heel.xy)+normalize(j.elbow.xy-j.wrist.xy));
    let wrist=smoothstep(-.34,.34,dot(p.xy-j.wrist.xy,bisect));
    let upper=mix(b,a,smoothstep(-.4,.4,p.y-j.elbow.y));
    let legUV=mix(footUV.xy+r.heel.xy,mix(c,upper,wrist),smoothstep(.015,.43,footUV.y));
    let near=1.-smoothstep(.84,1.52,abs(p.x-j.elbow.x));
    let limbWeight=mix(1.,near,smoothstep(1.48,2.53,p.y))*(1.-smoothstep(2.53,3.83,p.y));
    // Carry the deposited sand with the changing foot placement.
    let dz=mix(j.heel.z-r.heel.z,j.wrist.z-r.wrist.z,smoothstep(j.heel.y,j.wrist.y,p.y));
    let chartZ=p.z-dz*(1.-smoothstep(j.wrist.y,j.elbow.y,p.y));
    return mix(face,mix(trunk,vec3f(legUV,chartZ),limbWeight),blend);
}

// Both the traced shell and its pigment use the same attached deposit.
// Large islands collect above the ribs and splashed mud dries from the toes up.
fn mudBank(x:vec3f)->vec2f {
    let shin=(1.-smoothstep(.32,1.47,x.y))*smoothstep(.025,.204,x.y);
    let back=smoothstep(4.16,5.71,x.y)*smoothstep(-3.62,-1.86,x.x);
    let ribs=smoothstep(1.39,1.93,abs(x.z))*smoothstep(2.57,3.62,x.y);
    let trail=x.y-4.423-.41*(x.x+4.19)+.137*sin(5.4*x.x);
    let temple=(1.-smoothstep(.064,.559,abs(trail)))
        *(1.-smoothstep(.19,.76,abs(x.x+4.13)))*smoothstep(.43,.946,abs(x.z));
    let boss=1.-smoothstep(.123,.696,length((x.xy-vec2f(-6.15,3.996))*vec2f(.67,1.)));
    let exposure=max(max(shin,max(back,.74*ribs)),max(temple,boss));
    let mass=grain3(x*vec3f(1.46,2.31,1.79)+vec3f(3.73,1.1,8.4));
    let flake=grain3(x*7.9+.26*sin(9.*x.zxy));
    let fragment=grain3(x*21.5);
    let edge=.61*mass+.26*flake+.13*fragment+.225*exposure;
    let coverage=smoothstep(.681,.814,edge)*smoothstep(.08,.61,exposure);
    return vec2f(coverage,exposure);
}
fn animal(q:vec3f)->vec2f {return bodyField(q,1.);}
fn bodyField(pos:vec3f,relief:f32)->vec2f {
    let q=restingCheek(pos);
    let rest=restPoint(q);
    let p=vec3f(rest.xy,abs(q.z));
    let phase=legPhase(q,true);
    let bulk={{ANATOMY}}().x;
    // Lift the belly only behind the last girth. The deck and its two
    // straps must keep their seat on the cylindrical part of the rib cage.
    let tuck=(.659-.415*bulk)*smoothstep(1.62,3.63,p.x)*(1.-smoothstep(1.96,3.84,p.y));
    let ribcage=tilt(p-vec3f(1.58,3.85+tuck,0),.047);
    var d=egg(ribcage,vec3f(3.89,2.13,2.016));
    // A sloping sacrum, a high turn over the hip, then a flatter
    // descending plane. Blend a fourth-power section into the ellipsoid.
    let dx=p.x-3.457;
    let dy=p.y-3.946;
    let pelvis=vec3f((dx-.186*dy+.057*p.z*p.z)/(1.84+.163*bulk),
                     (dy+.337*dx+.045*dx*dx)/(1.836+.231*bulk),
                     p.z/(1.518+.271*bulk));
    let v=pelvis*pelvis;
    let rump=mix(length(pelvis),sqrt(sqrt(dot(v,v))),.596-.18*bulk);
    d=unite(d,(rump-1.)*1.51,.68);
    // Two oblique pelvic planes lead into a flatter haunch and the tail
    // socket. Blend only the trunk so the hamstring can slide beneath it.
    let slope=(p.x+.958*(p.y-4.83)-5.134-.185*bulk+.085*p.z*p.z)*.719;
    let stern=p.x-5.312-.18*bulk-.092*(p.y-4.23)+.122*p.z*p.z;
    d=-unite(-d,-slope,.496);
    d=-unite(-d,-stern,.358);
    d=unite(d,egg(tilt(p-vec3f(-1.16,4.24,0),.18),vec3f(2.06,2.09,1.766)),.78);
    d=unite(d,egg(tilt(p-vec3f(-1.92,4.96,0),-.17),vec3f(1.72,controls().z-4.98,1.39)),.5);
    let pitch=headPitch();
    d=unite(d,egg(tilt(p-vec3f(-2.74,4.16,0),.49+.49*pitch),vec3f(1.79,1.6,1.32)),.52);
    let hind=legPhase(q,false);
    // Keep the side signed until both the phase and the foot are known.
    let fore=p.x<1.4;
    let limb=leg(vec3f(q.xy,p.z),fore,select(hind,phase,fore),relief,q.z>0.);
    d=unite(d,limb.x,.61);
    // Carry the long plane of the thigh into the rump *after* the leg
    // joins the trunk. The old hamstring swelled past the pelvic planes
    // on every push-off. Only the upper part follows the point of hip.
    let backLeg=legPose(false,hind,false);
    if p.x>2.07 && p.y>1.82 {
        let slide=backLeg.hip.x-4.09;
        let y=p.y-4.06;
        let rear=p.x-4.78-.239*bulk-.712*slide;
        let taper=.141*y+.126*max(y,0.)*max(y,0.)-.793*min(y+.421,0.)*min(y+.421,0.);
        let flat=.622*rear+.783*(p.z-1.574-.204*bulk)+taper;
        let turn=.926*rear+.378*(p.z-2.133-.198*bulk)+.067*y-.58*min(y,0.)*min(y,0.);
        let flankCut=-unite(-flat,-turn,.349);
        // The muscle sweeps forward to the knee. Follow its solved angle
        // for the break of light. Terminate above the exposed lower limb.
        let run=backLeg.hip.xy-backLeg.elbow.xy;
        let along=saturate(dot(p.xy-backLeg.elbow.xy,run)/dot(run,run));
        let track=mix(backLeg.elbow.x,backLeg.hip.x,along)+.141+.138*along;
        let curve=p.x-track+.168*sin(2.74*along-.186)+.063*(p.z-1.63);
        let span=smoothstep(2.27,2.993,p.y)*(1.-smoothstep(4.038,4.887,p.y));
        let belly=span*smoothstep(1.229,1.851,p.z);
        let mark=(.068+.049*backLeg.lift)*exp(-3.766*curve*curve)
            -.083*exp(-7.127*(curve-.524)*(curve-.524));
        let plane=-unite(-d,-flankCut,.356)-belly*mark;
        // The centre line has one sacrum and two different hip phases.
        d=mix(d,plane,smoothstep(.133,.841,p.z)*smoothstep(2.24,3.07,p.y));
    }
    var h=vec2f(d,limb.y);
    if p.x < -2.04 { h=head(pairedHead(rest,pitch),h); }
    let gain=relief*strideSettings().z;
    // The throat and cheek sit one on the other. A fixed 1.12 m
    // evaluation band let a ray jump past both at high compression.
    let depth=neckDepth(gain);
    let band=max(1.12,1.48*depth);
    if h.y==0. && gain>0. && h.x<max(1.15,band) && q.y>1.79 {
        let compression=shoulderLoad(phase);
        if h.x<band {
            h.x=neckSkin(pairedHead(rest,.56*pitch),compression,depth,h.x);
        }
        let rise=p.y-3.72;
        // The leading stifle crowds the flank. Use the solved excursion
        // rather than making the far and near seams open together.
        let knee=backLeg.elbow;
        let push=1.-smoothstep(3.365,3.947,knee.x);
        let drift=grain3(rest*vec3f(2.29,3.792,2.413))-.5;
        let bump=grain3(rest*8.31)-.5;
        let seam=p.x-3.008-.218*rise-.048*rise*rise+.287*push+.068*sin(3.237*rise+.44)
            -.24*(knee.x-3.672)*(1.-smoothstep(-.39,1.08,rise))
            +.074*drift+.029*bump;
        let flank=smoothstep(.865,1.659,p.z)*smoothstep(1.869,3.134,p.y)*(1.-smoothstep(3.449,5.393,p.y));
        let skirt=(.254+.07*drift+.029*sin(4.38*rise+1.93))*gain;
        let fold=seam-.108*sin(1.831*rise+.092)-.042*sin(3.262*rise+2.41*push);
        let frontThigh={{FOLD}}(h.x,fold,skirt,flank,.371+.584*push);
        let split=seam+.332-.221*rise+.091*cos(4.*rise)+.03*bump;
        h.x=min(frontThigh,{{FOLD}}(h.x,split,skirt*.489,flank*smoothstep(-.493,.736,rise),.184+.367*push));
        let axilla=p.x+.383-.419*rise+.088*sin(4.31*rise-.43)+.192*compression+.094*drift+.029*bump;
        let arm=smoothstep(-1.032,-.26,rise)*(1.-smoothstep(.317,1.556,rise))
            *smoothstep(1.121,1.894,p.z);
        let apron=gain*(.261+.088*drift+.046*sin(3.29*rise+.52));
        let side={{FOLD}}(h.x,-axilla,apron,arm,.797-.29*compression);
        let returnLip=-axilla-.387+.305*rise+.076*sin(5.*rise+.37)+.037*bump;
        let inner={{FOLD}}(h.x,returnLip,.544*apron,arm*(1.-smoothstep(-.213,.436,rise)),.482-.243*compression);
        h.x=min(side,inner);
    }
    // Keep the attached residue thin enough to preserve the muscle planes.
    if h.y==0. && abs(h.x)<.12 && (q.y<1.61 || q.y>2.48) {
        let x=hideChart(pos);
        let deposit=mudBank(x);
        h.x-=relief*deposit.x*(.004+.006*grain3(x*14.7))*(1.-smoothstep(.06,.12,abs(h.x)));
    }
    // Sample the tail once on the centreline. Using the half-body
    // phase here would switch the tail pose as a ray crossed the spine.
    let cycle=6.2831853*controls().x;
    let swing=sin(cycle+.394);
    let follow=sin(cycle-.417);
    let root=vec3f(4.692+.093*bulk,4.772,0);
    let dock=vec3f(5.389+.183*bulk,4.192,-.071*swing);
    let bend=vec3f(5.646+.19*bulk,3.244,-.221*swing);
    let tip=vec3f(5.69+.181*bulk+.102*cos(cycle+.116),2.432+.084*follow*follow,-.474*follow);
    let tail=unite(sweep(q,root,dock,.214,.151),sweep(q,dock,bend,.147,.091),.168);
    h.x=unite(h.x,unite(tail,sweep(q,bend,tip,.093,.062),.09),.097);
    // A narrow hanging switch splits late into unequal, wind-bent hairs.
    // They share a root. The outer ends travel past the shaft on reversal.
    let brush=tip+vec3f(.046*cos(cycle-.186)-.022,-.159,-.066*follow);
    let envelope=length(q-brush)-.629;
    if envelope>=h.x {return h;}
    let trail=sin(cycle-.856);
    let stem=brush+vec3f(.041*cos(cycle-.617)-.021,-.14,-.074*trail);
    var tuft=sweep(q,tip,stem,.057,.082);
    for(var i=-3;i<=3;i++){
        let t=f32(i)/3.;
        let seed=sin(18.82*t+3.73*t*t);
        let part=stem+vec3f(.057*t,.046*seed,.052*sin(14.1*t+.56));
        let end=part+vec3f(.051*t+.032*seed-.061+.061*cos(cycle-1.021),
                           -.276+.083*t*t+.048*sin(19.*t+.74),
                           -.107*trail+.056*seed);
        let strand=min(sweep(q,brush,part,.039,.046),sweep(q,part,end,.044,.006));
        tuft=unite(tuft,strand,.028);
    }
    // Slot four belongs to the timber deck and receives its grain.
    return addPart(h,tuft,14.);
}
