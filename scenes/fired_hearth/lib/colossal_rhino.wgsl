fn localDir(w:vec3f)->vec3f {return vec3f(-w.z,w.y,w.x);}
// Body travels toward -X. Keep directions translation-free for normals and light rays.
fn travel()->vec3f {return vec3f(1.94*(.35-controls().x),0,0);}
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
fn arcHorn(q:vec3f,r:f32,reach:f32,rise:f32)->f32 {
    // Quadratic sweep, with a wide sloping root and upright tip.
    var d=100.;
    var a=vec3f(0);
    var s=r;
    for(var i=1;i<=14;i++){
        let t=f32(i)/14.;
        let b=vec3f(-reach*t*(1.73-.73*t),rise*t*(.65+.35*t),0);
        let e=.023+(r-.023)*(1.-t)*(1.-.62*t);
        d=unite(d,sweep(q,a,b,s,e),.014);
        a=b; s=e;
    }
    return d;
}
fn head(p:vec3f,body:vec2f)->vec2f {
    var d=egg(tilt(p-vec3f(-4.07,3.94,0),.46),vec3f(1.86,1.32,1.13));
    d=unite(d,egg(tilt(p-vec3f(-4.85,3.24,0),.33),vec3f(1.52,.96,.91)),.65);
    d=unite(d,block(tilt(p-vec3f(-5.57,2.92,0),.16),vec3f(.74,.64,.85),.41),.38);
    d=unite(d,egg(p-vec3f(-5.72,3.63,0),vec3f(.74,.7,.78)),.28);
    let nostril=tilt(p-vec3f(-6.044,2.978,.753),.576);
    let nares=vec3f(nostril.x,nostril.y+.74*nostril.x*nostril.x,nostril.z);
    d=unite(d,egg(nares,vec3f(.393,.266,.216)),.176);
    let inlet=nares-vec3f(-.057,-.027,.151);
    d=-unite(-d,egg(inlet,vec3f(.241,.133-.043*tanh(7.*inlet.x),.243)),.054);
    // The nasal arch gathers above the high end of the nostril, then fans
    // into the cheek. Each branch loses height before it reaches the strap.
    let muzzle=p.x+5.92;
    let bridge=p.y-3.24+.52*muzzle*muzzle-.195*muzzle+.074*(p.z-.67);
    let nasal=(1.-smoothstep(.176,.664,abs(muzzle)))*smoothstep(.06,.46,p.z);
    let arch=bridge+.014*sin(11.*muzzle+2.*p.z);
    let split=bridge-.088-.17*muzzle+.106*muzzle*muzzle;
    d+=nasal*(rolledPleat(arch,.058,.027)
        +rolledPleat(split,.039,.017)*smoothstep(-.41,.14,muzzle)
        +rolledPleat(bridge-.19+.244*muzzle,.048,.012)*(1.-smoothstep(-.27,.21,muzzle)));
    let lip=p.y-2.575-.011*muzzle-.027*sin(5.*muzzle)+.037*smoothstep(.44,1.12,muzzle);
    let corner=smoothstep(-5.62,-4.846,p.x);
    let inside=min(5.99+p.x,.657+.236*corner-p.z);
    let slit=-unite(-abs(lip)+.024-.019*corner,-inside,.064);
    d=-unite(-d,-unite(-slit,-p.x-4.822,.126),.048);
    d-=.044*(1.-smoothstep(.0,.119,abs(lip-.09)))*(1.-corner);
    let cfg=expressionSettings();
    let eye=tilt((p-vec3f(-4.74,3.75,1.014)).xzy,.158).xzy;
    if length(eye)<.85 {d=orbitSkin(eye,d,cfg.x);}
    // In forward stance the digits enter the head query region. Keep the
    // winning body material when the face and ear are farther away.
    let ear=pinna(p,cfg.y);
    let tag=select(0.,body.y,body.x<min(d,ear));
    d=unite(unite(body.x,d,.69),ear,.173);
    var hit=addPart(vec2f(d,tag),length(eye)-.164,2.);
    hit=addPart(hit,arcHorn(p-vec3f(-5.91,3.96,0),.61,controls().w,2.25),1.);
    return addPart(hit,arcHorn(p-vec3f(-5.04,4.34,0),.46,.56,1.01),1.);
}
fn foot(f:vec3f,shank:f32,load:f32)->vec2f {
    let width=.5+.047*load;
    let sole=f-vec3f(-.048,-.298,0);
    let pad=egg(sole,vec3f(.576,.374,width));
    var d=unite(shank,pad,.245);
    var nails=10.;
    for(var i=-1;i<=1;i++){
        let j=f32(i);
        let side=abs(j);
        let z=j*(width-.18);
        let toe=f-vec3f(-.496+.139*side,-.34,z);
        // Swing the outside digits away from the central nail.
        let u=vec3f(toe.x-.57*j*toe.z, toe.y, toe.z+.59*j*toe.x);
        d=unite(d,egg(u,vec3f(.237,.217,.218)),.098);
        let cap=u-vec3f(-.137,-.013,0);
        let flare=vec3f(cap.x-.28*cap.y,cap.y,cap.z*(1.+.71*clamp(cap.y,-.18,.18)));
        nails=min(nails,block(flare,vec3f(.148,.198,.181-.018*side),.137));
    }
    // The same sole plane trims all three nails in the rolled foot frame.
    return vec2f(bevel(min(d,nails),-f.y-.505),select(0.,3.,nails<d));
}

struct LegPose {
    hip:vec3f, elbow:vec3f, wrist:vec3f, heel:vec3f, lift:f32, roll:f32,
}
fn legPose(fore:bool,phase:f32)->LegPose {
    let settings=strideSettings();
    let x=select(4.09,-1.34,fore);
    // Stance lasts 62% of a cycle. The heel advances in body coordinates
    // exactly as fast as the trunk retreats, including through phase wrap.
    let u=saturate((phase-.62)/.38);
    let lift=16.*u*u*(1.-u)*(1.-u);
    let sweepX=1.94*(phase-.31-smoothstep(0.,1.,u));
    let drag=select(-.08,.31,fore)*lift;
    let heel=vec3f(x+select(.12,-.14,fore)+sweepX+drag,
                   .499+select(.49,.72,fore)*lift,1.24);
    let hip=vec3f(x+.16*sweepX,3.87+.058*lift,1.05);
    let elbow=vec3f(x+select(-.43,.19,fore)+.48*sweepX+select(-.23,.065,fore)*lift,
                    2.54+select(.31,.17,fore)*lift,1.21);
    // Circle intersection on the flexion side of the chord. A hind stifle
    // rises with the foot so the Achilles stays long through recovery.
    let chord=heel.xy-elbow.xy;
    let span=length(chord);
    let axis=chord/span;
    let pole=vec2f(axis.y,-axis.x)*select(-1.,1.,fore);
    let shin=select(1.032,.996,fore);
    let upper=select(1.365,1.106,fore);
    let along=.5*(span+(upper*upper-shin*shin)/span);
    let arc=sqrt(max(.0064,upper*upper-along*along));
    let wrist=vec3f(elbow.xy+axis*along+pole*arc*select(1.,settings.x/.84,fore),1.24);
    let roll=select(.27,settings.y,fore)*lift*(1.03-.58*u);
    return LegPose(hip,elbow,wrist,heel,lift,roll);
}
fn leg(p:vec3f,fore:bool,phase:f32,relief:f32)->vec2f {
    let joints=legPose(fore,phase);
    let settings=strideSettings();
    let hip=joints.hip;
    let elbow=joints.elbow;
    let wrist=joints.wrist;
    let heel=joints.heel;
    let lift=joints.lift;
    let flex=select(-1.,1.,fore);
    let v=p-wrist;
    let inside=smoothstep(-.24,.41,flex*v.x+.08*v.y);
    let nearJoint=1.-smoothstep(.48,.87,length(v.xy));
    let upper=sweep(p,hip,elbow,1.013,.691);
    let forearm=sweep(p,elbow,wrist,.666,.453);
    let lower=sweep(p,wrist,heel,.451,.363);
    var d=wristJoin(forearm,lower,inside*lift);
    d=unite(d,upper,.425);
    // Extensor ridge runs down the outer face and disappears into the carpus.
    let line=normalize(elbow.xy-wrist.xy);
    let across=dot(v.xy,vec2f(line.y,-line.x));
    let along=dot(v.xy,line);
    let tendon=across+.18*flex-.07*along;
    d-=.044*exp(-52.*tendon*tendon)*smoothstep(.16,.41,v.z)
        *smoothstep(-.25,.17,along)*(1.-smoothstep(.72,1.47,along));
    let crease=v.y-.19*v.x*flex*lift+.24*v.z*v.z+.014*sin(8.*v.x+4.*v.z);
    let fan=.017*sin(5.*v.z+8.*v.y)+.012*sin(7.*v.x);
    d+=relief*gatheredHide(crease,.107+fan,settings.z*(.003+select(.019,.031,fore)*lift)*inside*nearJoint);
    let f=tilt(p-heel,joints.roll);
    let ankle=f.y-.215+.15*f.x+.23*f.z*f.z+.017*sin(8.*f.z+3.*f.x);
    d+=relief*gatheredHide(ankle,.084+.01*sin(9.*f.x+6.*f.z),settings.z*(.008+.009*lift)*(1.-smoothstep(-.2,.36,f.x))*(1.-smoothstep(.42,.72,length(f.xy))));
    let hit=foot(f,d,1.-lift);
    // Keep a continuous compressed skirt under the irregular crest. Vary
    // the runout more than the height so the toes never sit on a plinth.
    // Fade at the old pin before moving the footprint to the next pin.
    // A vertical subtraction left isolated grains chasing the raised sole.
    let pin=1.94*(phase-.31-select(0.,1.,phase>.81));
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
// Preserve the torso inverse warp above the elbow. Use the very same
// centres and foot rotation as the distance evaluator below it.
fn hideChart(p:vec3f)->vec3f {
    let trunk=restPoint(p);
    if p.y>3.83 || p.x < -3.65 {return trunk;}
    let fore=p.x<1.4;
    let j=legPose(fore,legPhase(p,fore));
    let r=legPose(fore,.31);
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
    return mix(trunk,vec3f(legUV,p.z),limbWeight);
}

// Both the traced shell and its pigment use the same attached deposit.
// Large islands collect above the ribs and splashed mud dries from the toes up.
fn mudBank(x:vec3f)->vec2f {
    let shin=(1.-smoothstep(.32,1.47,x.y))*smoothstep(.025,.204,x.y);
    let back=smoothstep(4.16,5.71,x.y)*smoothstep(-3.62,-1.86,x.x);
    let ribs=smoothstep(1.39,1.93,abs(x.z))*smoothstep(2.57,3.62,x.y);
    let exposure=max(shin,max(back,.74*ribs));
    let mass=grain3(x*vec3f(1.46,2.31,1.79)+vec3f(3.73,1.1,8.4));
    let flake=grain3(x*7.9+.26*sin(9.*x.zxy));
    let fragment=grain3(x*21.5);
    let edge=.61*mass+.26*flake+.13*fragment+.225*exposure;
    let coverage=smoothstep(.681,.814,edge)*smoothstep(.08,.61,exposure);
    return vec2f(coverage,exposure);
}
fn animal(q:vec3f)->vec2f {return bodyField(q,1.);}
fn bodyField(q:vec3f,relief:f32)->vec2f {
    let rest=restPoint(q);
    let p=vec3f(rest.xy,abs(q.z));
    let phase=legPhase(q,true);
    var d=egg(tilt(p-vec3f(1.68,3.85,0),.047),vec3f(3.98,2.13,2.016));
    d=unite(d,egg(p-vec3f(4.04,3.96,0),vec3f(1.92,1.89,1.71)),.79);
    d=unite(d,egg(tilt(p-vec3f(-1.16,4.24,0),.18),vec3f(2.06,2.09,1.766)),.78);
    d=unite(d,egg(tilt(p-vec3f(-1.92,4.96,0),-.17),vec3f(1.72,controls().z-4.98,1.39)),.5);
    d=unite(d,egg(tilt(p-vec3f(-2.74,4.16,0),.49),vec3f(1.79,1.6,1.32)),.52);
    let hind=legPhase(q,false);
    let limb=leg(vec3f(q.xy,p.z),p.x<1.4,select(hind,phase,p.x<1.4),relief);
    d=unite(d,limb.x,.54);
    var h=vec2f(d,limb.y);
    if p.x < -2.1 { h=head(p,h); }
    let compression=cos(6.2831853*(phase-.81));
    h.x+=relief*neckSkin(p,compression);
    let rise=p.y-3.78;
    let rib=p.x-2.87-.31*rise-.125*rise*rise+.091*sin(2.36*rise+.28);
    let side=smoothstep(.78,1.34,p.z)*smoothstep(2.36,3.26,p.y)*(1.-smoothstep(5.,6.16,p.y));
    let leading=rolledPleat(rib,.147+.027*sin(3.*rise),.107);
    let branch=rolledPleat(rib-.29-.224*rise+.086*sin(3.43*rise),.091,.052)
        *smoothstep(-.54,.47,rise)*(1.-smoothstep(1.17,1.83,rise));
    let echo=rolledPleat(rib+.352-.16*rise+.069*sin(3.*rise),.081,.039)
        *(1.-smoothstep(.23,1.06,abs(rise+.25)));
    h.x+=relief*side*(leading+branch+echo)*(1.+.31*compression);
    // The largest offset is 34 mm. Evaluate beyond that band so marching
    // can approach the crust from outside without losing thin patches.
    if h.y==0. && abs(h.x)<.12 && (q.y<1.61 || (q.x > -3.7 && q.y>2.48)) {
        let x=hideChart(q);
        let deposit=mudBank(x);
        h.x-=relief*deposit.x*(.016+.018*grain3(x*14.7))*(1.-smoothstep(.06,.12,abs(h.x)));
    }
    let tail=sweep(q,vec3f(5.63,4.53,0),vec3f(6.12,2.04,.34),.166,.059);
    h=addPart(h,tail,0.);
    return addPart(h,egg(q-vec3f(6.13,1.88,.35),vec3f(.115,.31,.112)),4.);
}
