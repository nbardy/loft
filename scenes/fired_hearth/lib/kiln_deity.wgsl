fn offeringCentre()->vec3f {
    let pose=offeringPose();
    return vec3f(.823,1.698-pose.x,.273+pose.y);
}

// Ease the radius at both ends. A linear taper leaves a visible ring
// where the projected centreline clamps to the joint.
fn armSegment(p:vec3f,a:vec3f,b:vec3f,r:f32,s:f32)->f32 {
    let v=b-a;
    let t=saturate(dot(p-a,v)/dot(v,v));
    return length(p-a-t*v)-mix(r,s,smoothstep(0.,1.,t));
}

// The elbow pit follows the angle bisector. Offset the muscle bellies
// toward the inside of the bend and leave the point of the elbow hard.
fn kilnArm(p:vec3f,root:vec3f,hinge:vec3f,wrist:vec3f,size:f32)->f32 {
    let u=normalize(root-hinge);
    let v=normalize(wrist-hinge);
    let inner=normalize(u+v);
    let m=offeringPose().z;
    let hi=mix(root,hinge,.43);
    let lo=mix(hinge,wrist,.31);
    var upper=armSegment(p,root,hinge,.109*size,.058*size);
    upper=fuse(upper,armSegment(p,root,hi,.136*size,.082*size),.066);
    upper=fuse(upper,armSegment(p,hi+.023*inner, mix(root,hinge,.72)+.024*inner,
        (.062+.029*m)*size,.064*size),.044);
    upper=fuse(upper,armSegment(p,hi-.036*inner,hinge-.016*inner,.069*size,.051*size),.054);
    var fore=armSegment(p,hinge,wrist,.071*size,.049*size);
    fore=fuse(fore,armSegment(p,lo+.013*inner,mix(hinge,wrist,.68),
        (.055+.029*m)*size,.056*size),.054);
    let pit=smoothstep(.004,.076,dot(p-hinge,inner));
    return elbowFold(upper,fore,pit);
}

// Palm, opposing thumb and three segments per finger. Fingertips tuck
// beneath the paraboloid at its local radius rather than a common plane.
fn cupHand(b:vec3f)->f32 {
    var hand=egg(b-vec3f(0,-.056,-.018),vec3f(.108,.047,.119));
    hand=fuse(hand,limb(b,vec3f(-.066,-.061,-.047),vec3f(-.135,-.01,-.016),.041,.027),.027);
    hand=fuse(hand,limb(b,vec3f(-.135,-.01,-.016),vec3f(-.151,.039,.028),.027,.019),.012);
    for(var i=0;i<4;i++){
        let f=f32(i)-1.5;
        let start=vec3f(.042*f,-.055,.032);
        let knuckle=vec3f(.051*f,-.034+.004*f,.108-.011*f*f);
        let bend=vec3f(.054*f,.008+.003*f,.156-.013*f*f);
        let tipXZ=vec2f(.05*f,.159-.015*f*f-.005*f);
        let tip=vec3f(tipXZ.x,2.5714*dot(tipXZ,tipXZ)-.025,tipXZ.y);
        var d=limb(b,start,knuckle,.029,.023);
        d=fuse(d,limb(b,knuckle,bend,.023,.019),.009);
        d=fuse(d,limb(b,bend,tip,.019,.015),.008);
        hand=fuse(hand,d,.013);
    }
    return hand;
}

// Three square galleries share the same taper. The base sinks into the
// crest, leaving the upper bays open through both principal sight lines.
fn shrine(p:vec3f)->vec2f {
    let q=abs(p.xz);
    let r=max(q.x,q.y);
    let bound=max(r-.209,abs(p.y-2.35)-.16);
    if bound>.023 {return vec2f(bound,1.);}
    let shape=roofShape();
    var a=vec2f(max(r-.092,abs(p.y-2.241)-.021)-.004,1.);
    for(var i=0;i<3;i++){
        let k=f32(i);
        let scale=1.-.196*k;
        let span=shape.x*scale;
        let y=p.y-2.268-.067*k;
        let roof=pagoda_roof(vec3f(p.x,y,p.z),span,shape.z,shape.y*scale);
        a=join(a,roof.x,8.);
        a=join(a,roof.y,3.);
        let pier=length(q-.51*span);
        a=join(a,max(pier-.010*scale,abs(y+.017)-.037),1.);
        a=join(a,max(pier-.018*scale,abs(y+.011)-.004),3.);
        a=join(a,max(pier-.015*scale,abs(y+.044)-.004),3.);
        let beam=max(abs(r-.51*span)-.007,abs(y+.004)-.006);
        a=join(a,beam,8.);
        // A gold lip below the cobalt beam leaves the central bays open.
        a=join(a,max(abs(r-.51*span)-.009,abs(y+.01)-.002),3.);
        let tip=vec3f(q.x-span,y-shape.y*scale,q.y-span);
        a=join(a,limb(tip,vec3f(0),vec3f(.011,.018,.011)*scale,.006,.002),3.);
    }
    a=join(a,limb(p,vec3f(0,2.429,0),vec3f(0,2.497,0),.011,.003),3.);
    a=join(a,length(p-vec3f(0,2.46,0))-.013,3.);
    a=join(a,max(length(q)-.021,abs(p.y-2.444)-.004),3.);
    return a;
}

fn deity(p:vec3f,detail:bool)->vec2f {
    let q=vec3f(abs(p.x),p.yz);
    var a=torso(p);
    if p.y>1.65 {
        let h=p-vec3f(0,2.053,.072);
        // Compress just the crest under the footing. The original swept locks
        // broke through the first roof at its front edge in three-quarter view.
        let press=.048*smoothstep(.096,.217,h.y)*(1.-smoothstep(.115,.186,q.x));
        let face=lion(h+vec3f(0,press,0),detail);
        a=join(a,face.x,face.y);
        // Keep the projected ring below the spire even at eye level.
        let ring=h+vec3f(0,.108,.341);
        a=join(a,band(ring,.423,.024,.012),3.);
        a=join(a,band(ring,.361,.009,.013),3.);
        let crown=shrine(p);
        a=join(a,crown.x,crown.y);
    }
    if p.y>1. {
        let pose=offeringPose();
        let centre=offeringCentre();
        let b=q-centre;
        let elbow=vec3f(.675,1.456-.61*pose.x,-.03+.52*pose.y);
        let wrist=centre+vec3f(-.025,-.067,-.081);
        var outer=kilnArm(q,vec3f(.393,1.766,-.065),elbow,wrist,1.);
        outer=fuse(outer,egg(b-vec3f(-.009,-.058,-.051),vec3f(.083,.048,.097)),.048);
        let low=vec3f(.476,1.349,.122);
        let inner=kilnArm(q,vec3f(.328,1.628,.087),low,vec3f(.144,1.221,.303),.865);
        let arms=min(outer,inner);
        let shoulder=smoothstep(1.46,1.68,p.y);
        let joined=fuse(a.x,arms,.001+.074*shoulder);
        a=vec2f(joined,select(a.y,0.,arms<a.x));
        if length(b)<.31 {
            let hand=cupHand(b);
            a=vec2f(fuse(a.x,hand,.025),select(a.y,1.,hand<a.x));
        }
        var palm=egg(q-vec3f(.103,1.212,.307),vec3f(.077,.054,.054));
        palm=fuse(palm,limb(q,vec3f(.123,1.247,.313),vec3f(.049,1.265,.343),.026,.016),.014);
        for(var i=0;i<4;i++){
            let f=f32(i);
            let y=1.172+.026*f;
            let mid=vec3f(.071,y+.006,.364);
            var finger=limb(q,vec3f(.129,y+.011,.335),mid,.016,.014);
            finger=fuse(finger,limb(q,mid,vec3f(.027+.006*abs(f-2.),y,.352),.014,.011),.008);
            palm=fuse(palm,finger,.01);
        }
        a=join(a,palm,1.);
        a=join(a,egg(q-vec3f(0,1.203,.35),vec3f(.042,.069,.026)),3.);
        a=join(a,egg(q-vec3f(.205,1.251,.258),vec3f(.051,.081,.077)),3.);
        let r=length(b.xz);
        let wall=b.y-.54*r*r/.21;
        a=join(a,max(abs(wall)-.016,r-.205),7.);
        a=join(a,length(vec2f(r-.204,b.y-.11))-.011,3.);
        // The bed stays below the lip. Offset clinker crowns break the skyline
        // in the camera and shadow passes, with the dark faces left exposed.
        let heap=length(b-vec3f(0,.121,0))-.207;
        if heap<.045 {
            var coal=egg(b-vec3f(0,.094,0),vec3f(.167,.032,.167));
            for(var j=0;j<10;j++){
                let k=f32(j);
                let rad=.041+.099*fract(.618*k);
                let angle=k*2.4+sign(p.x);
                let lump=b-vec3f(rad*cos(angle),.156-.28*rad+.011*sin(13.*k),rad*sin(angle));
                let size=.036+.014*cos(k*4.);
                let rock=max(length(lump)-size,dot(lump,vec3f(.46,.8,-.37))-.69*size);
                coal=min(coal,rock);
            }
            a=join(a,coal,6.);
        } else {a=join(a,heap,6.);}
    }
    let fold=drapery();
    let train=gathered_train(p,1.21,0.,vec2f(.326,.481),fold.y,-.041,fold.x,fold.z);
    a=join(a,train.x,train.y);
    // Three overlapping bias-cut wraps meet at the centre and sag at the hips.
    let r=length(p.xz*vec2f(.72,1.));
    // Continuous front-to-back fall avoids a slope break at the side seam.
    let side=.5-.5*p.z/max(.12,r);
    for(var i=0;i<3;i++){
        let k=f32(i);
        let seam=p.y-1.183+.081*k+(.029+.074*k)*side+
            .027*sin(9.*p.x+1.2*k)-.054*q.x;
        let roll=.253+.008*(2.-k)+fold.x*(.21*cos(27.*seam)+.13*sin(61.*seam));
        let wall=overhang(r-roll,seam+.044,fold.x*.22);
        let opening=.093-q.x-.13*max(0.,-p.z);
        let wrap=max(max(abs(seam)-.064,abs(wall)-.016),opening)-.007;
        a=join(a,wrap,select(2.,3.,seam< -.053 && k==2.));
    }
    // Gold cords descend from the two points where the apron meets the sash.
    let cordT=clamp(1.14-p.y,0.,.315+.042*sign(p.x));
    let anchor=vec3f(.124+.066*cordT+.012*sin(12.*cordT),1.14-cordT,.281+.025*sin(8.*cordT));
    a=join(a,length(q-anchor)-.007,3.);
    let knot=q-vec3f(.145,.825-.042*sign(p.x),.295);
    a=join(a,length(knot)-.019,3.);
    let fringe=knot+vec3f(0,.048,0);
    a=join(a,max(abs(fringe.y)-.031,length(fringe.xz)-.017+.19*fringe.y)-.004,3.);
    return a;
}
fn localPoint(p:vec3f)->vec3f {return p;}
fn localDir(p:vec3f)->vec3f {return p;}
fn assembly(p:vec3f,detail:bool)->vec2f {
    let a=king(p-vec3f(-1.65,0,1.75),detail);
    let b=deity((p-vec3f(.65,0,-.65))/2.6,detail);
    return join(a,b.x*2.6,b.y);
}
fn scene(p:vec3f)->vec2f {return assembly(p,true);}
