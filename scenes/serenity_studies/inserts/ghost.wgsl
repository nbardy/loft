// Inserts study: the throttle lever and the ghost hand of the cockpit shot.
// One full-screen pass per exposure, after the motes. Both are signed
// distance fields in hull coordinates, ray marched from the lens and cut
// against the exposure's multisampled depth. Rows (written by inserts.cjs):
//   Lens[11].x  mode bits: 1 sign lighting, 2 this pass
//   Lens[12]    glow around the toys, flicker on the T. rex, phase (s), hand opacity (0 hides the hand)
//   Lens[13]    palm centre xyz, finger curl (radians at the first joint)
//   Lens[14]    finger axis xyz (wrist to fingertips), hand length
//   Lens[15]    palm normal xyz (the way the palm faces), lever angle
//   Lens[16]    lever pivot xyz, lever length (0 hides the lever)
{{VIEW}}
@group(3) @binding(0) var {{Z}}:texture_depth_multisampled_2d;

fn sat1(x:f32)->f32 {return clamp(x,0.,1.);}
fn smin(a:f32,b:f32,k:f32)->f32 {
    let h=sat1(.5+.5*(b-a)/k);
    return mix(b,a,h)-k*h*(1.-h);
}
fn capsule(p:vec3f,a:vec3f,b:vec3f,ra:f32,rb:f32)->f32 {
    let pa=p-a; let ba=b-a;
    let h=sat1(dot(pa,ba)/dot(ba,ba));
    return length(pa-ba*h)-mix(ra,rb,h);
}
fn roundBox(p:vec3f,b:vec3f,r:f32)->f32 {
    let q=abs(p)-b;
    return length(max(q,vec3f(0.)))+min(max(q.x,max(q.y,q.z)),0.)-r;
}
// Rotate v about the local x axis (toward +z) by angle a.
fn bendX(v:vec3f,a:f32)->vec3f {
    return vec3f(v.x,v.y*cos(a)-v.z*sin(a),v.y*sin(a)+v.z*cos(a));
}

// The hand in its own frame, in units of hand length: x toward the thumb,
// y toward the fingertips, z the way the palm faces. A right hand.
fn handLocal(q:vec3f,curl:f32,wrist:vec3f)->f32 {
    let watch=(u32(Lens[11].x)&16u)!=0u;
    var d=roundBox(q-vec3f(0.,.02,-.01),vec3f(.16,.19,.012),.045);
    if watch {
        // Fan the metacarpals from the heel into four distinct knuckles.
        let arch=q.z-.43*q.x*q.x;
        d=length(vec3f(.44*q.x,.34*(q.y+.005),arch))-.072;
    }
    var xs=array<f32,4>(.15,.05,-.05,-.145);
    var ls=array<f32,4>(.36,.40,.37,.29);
    var rs=array<f32,4>(.046,.048,.045,.039);
    for(var i=0;i<4;i++){
        // Fingers curl toward the palm side; the outer fingers a bit more.
        let c=curl*(1.+.12*abs(f32(i)-1.5));
        var a=vec3f(xs[i]*(1.-.06*f32(i==3)),.2,-.004);
        var dir=normalize(vec3f(.07*xs[i],1.,0.));
        var parts=array<f32,3>(.46,.30,.24);
        var bends=array<f32,3>(.55,.85,.6);
        var r=rs[i];
        if watch {
            d=smin(d,capsule(q,vec3f(.57*a.x,-.12,.007),a,.043,r*1.09),.025);
        }
        for(var j=0;j<3;j++){
            dir=bendX(dir,c*bends[j]);
            let b=a+dir*ls[i]*parts[j];
            d=smin(d,capsule(q,a,b,r,r*.9),.022);
            a=b; r*=.9;
        }
    }
    // Thumb: from the heel of the palm, out and forward, folding in.
    var a=vec3f(.12,-.1,.0);
    var dir=normalize(vec3f(.72,.62,.12+.3*curl));
    var r=.052;
    for(var j=0;j<2;j++){
        let b=a+dir*select(.17,.15,j==1);
        d=smin(d,capsule(q,a,b,r,r*.88),.03);
        a=b; r*=.88;
        dir=normalize(dir+vec3f(-.25,.05,.35*curl));
    }
    // Wrist and a forearm that the shading fades out.
    if watch {
        let joint=vec3f(0.,-.24,.005);
        // The carpus flares into the heel. Share its tangent with the
        // distal forearm so there is no hinge in the luminous silhouette.
        let carpus=joint+.115*wrist;
        d=smin(d,capsule(q,vec3f(0.,-.105,.007),carpus,.093,.089),.054);
        d=smin(d,capsule(q,carpus,joint+wrist,.089,.143),.052);
    } else {
        d=smin(d,capsule(q,vec3f(0.,-.16,-.01),vec3f(0.,-1.25,-.06),.085,.12),.05);
    }
    return d;
}

struct HandFrame { c:vec3f, s:vec3f, f:vec3f, n:vec3f, size:f32, curl:f32, wrist:vec3f }
fn handFrame()->HandFrame {
    let f=normalize(Lens[14].xyz);
    let n0=normalize(Lens[15].xyz);
    let n=normalize(n0-f*dot(n0,f));
    // x points to the thumb: a right hand, palm down, fingers ahead.
    let s=cross(f,n);
    // Aim toward the seated elbow in the moving palm frame. The old
    // world-space tether bent almost square at wind-up. Saturate the
    // lateral slope smoothly at tan(20°), including during the reach.
    let elbow=vec3f(-.134,.388,1.89)-Lens[13].xyz;
    let lateral=vec2f(dot(elbow,s),dot(elbow,n));
    let reach=max(.015,-dot(elbow,f));
    let lean=lateral*inverseSqrt(reach*reach+7.55*dot(lateral,lateral));
    let arm=normalize(vec3f(lean.x,-1.,lean.y));
    return HandFrame(Lens[13].xyz,s,f,n,Lens[14].w,Lens[13].w,arm);
}
fn toHand(h:HandFrame,p:vec3f)->vec3f {
    let d=(p-h.c)/h.size;
    return vec3f(dot(d,h.s),dot(d,h.f),dot(d,h.n));
}
fn handField(h:HandFrame,p:vec3f)->f32 {return handLocal(toHand(h,p),h.curl,h.wrist)*h.size;}

// The lever swings in the hull's y-z plane about its pivot, forward (+z)
// for positive angles: a tapered handle in a dark gate, and a ball knob.
fn leverTop()->vec3f {
    let a=Lens[15].w;
    return Lens[16].xyz+Lens[16].w*vec3f(0.,cos(a),sin(a));
}
struct LeverHit { d:f32, part:u32 }
fn leverField(p:vec3f)->LeverHit {
    let o=Lens[16].xyz; let L=Lens[16].w;
    let top=leverTop();
    let gate=roundBox(p-(o-vec3f(0.,.0012,0.)),vec3f(.0018,.0006,.012),.0007);
    // A tapered handle a fist can close round, under a ball knob.
    let stem=capsule(p,o,top,.0015,.0028);
    let grip=length(p-top)-.0038;
    var hit=LeverHit(gate,0u);
    if stem<hit.d {hit=LeverHit(stem,1u);}
    if grip<hit.d {hit=LeverHit(grip,2u);}
    return hit;
}

@fragment fn ghost(@builtin(position) pos:vec4f)->@location(0) vec4f {
    let mode=u32(Lens[11].x);
    let watch=(mode&16u)!=0u;
    if (mode&2u)==0u {discard;}
    camera();
    if channel!=0 {discard;}
    let rd=normalize(boreRay(pos.xy,{{SIGN}}));
    // Distance along this ray to the scene, from the first depth sample.
    let z=textureLoad({{Z}},vec2i(pos.xy),0);
    let depth=depthAB.y/max(1.e-7,depthAB.x-z);
    let tScene=select(depth/max(1.e-4,dot(rd,forwardAxis)),1.e9,z>=1.);
    let pixel=2.*extent.y/dims.y;

    var colour=vec3f(0.);
    var alpha=0.;
    var tLever=1.e9;

    // The lever: opaque, simply lit by the cabin's warm overhead and the hand.
    let L=Lens[16].w;
    if L>0. {
        let mid=Lens[16].xyz+vec3f(0.,.5*L,0.);
        let reach=1.2*L+.014;
        let oc=mid-eye; let b=dot(oc,rd);
        let h2=reach*reach-(dot(oc,oc)-b*b);
        if h2>0. {
            var t=max(0.,b-sqrt(h2));
            let t1=min(tScene,b+sqrt(h2));
            var cover=0.;
            var part=0u;
            for(var k=0;k<96 && t<t1;k++){
                let hit=leverField(eye+rd*t);
                let foot=pixel*t;
                cover=max(cover,sat1(.5-hit.d/foot));
                if hit.d<.25*foot {part=hit.part; tLever=t; break;}
                t+=max(hit.d*.9,.1*foot);
            }
            if cover>0. {
                let p=eye+rd*min(tLever,t);
                let e=.00004;
                let n=normalize(vec3f(
                    leverField(p+vec3f(e,0.,0.)).d-leverField(p-vec3f(e,0.,0.)).d,
                    leverField(p+vec3f(0.,e,0.)).d-leverField(p-vec3f(0.,e,0.)).d,
                    leverField(p+vec3f(0.,0.,e)).d-leverField(p-vec3f(0.,0.,e)).d));
                let base=select(select(vec3f(.018,.019,.02),vec3f(.25,.24,.21),part==1u),vec3f(.62,.12,.05),part==2u);
                let key=normalize(vec3f(.2,1.,-.45));
                let warm=vec3f(1.,.78,.55);
                let hv=normalize(key-rd);
                let shine=select(.35,.8,part==1u);
                var c=base*(.06+.9*sat1(dot(n,key)))*warm*1.4
                    +warm*shine*pow(sat1(dot(n,hv)),48.)*.9
                    +vec3f(.04,.05,.06)*pow(1.-sat1(dot(n,-rd)),3.);
                // Light from the ghost on the grip.
                if Lens[12].w>0. {
                    let toPalm=Lens[13].xyz-p;
                    let near=1./(1.+dot(toPalm,toPalm)/(.25*Lens[14].w*Lens[14].w));
                    c+=vec3f(.35,.6,.9)*Lens[12].w*.5*near*(.3+.7*sat1(dot(n,normalize(toPalm))));
                }
                colour=c*cover; alpha=cover;
            }
        }
    }

    // The presence arriving: a pale glow gathering round the three toys on
    // the glareshield, and a few frames where the T. rex itself lights up.
    // Boxes from the toys' vertices (miniatures.js), in hull coordinates.
    let gather=Lens[12].x;
    let flicker=Lens[12].y;
    if gather>0. || flicker>0. {
        let tint=vec3f(.55,.82,1.);
        var centres=array<vec3f,3>(vec3f(.033,.399,2.023),vec3f(.0635,.399,2.023),vec3f(.0865,.395,2.023));
        var radii=array<vec3f,3>(vec3f(.016,.013,.009),vec3f(.018,.013,.009),vec3f(.013,.010,.009));
        var halo=0.;
        let phase=Lens[12].z;
        for(var i=0;i<3;i++){
            let tc=clamp(dot(centres[i]-eye,rd),0.,tScene);
            let q=(eye+rd*tc-centres[i])/(1.7*radii[i]);
            let shimmer=.8+.2*sin(phase*9.+f32(i)*2.1)*sin(phase*4.3+f32(i));
            halo+=exp(-3.*dot(q,q))*shimmer;
        }
        var glow=tint*.3*gather*halo;
        var a=.08*gather*min(halo,1.);
        if watch {
            // The vinyl itself emits in watchLight. Only the surrounding
            // column belongs here, or the flash obscures the other toys.
            glow=vec3f(.11,.63,1.)*(.035*gather+.054*flicker)*halo;
            a=.018*gather*min(halo,1.);
        }else if flicker>0. && z<1. {
            let p=eye+rd*tScene;
            let rex=abs(p-vec3f(.0635,.3995,2.023))-vec3f(.0155,.0095,.0055);
            if max(rex.x,max(rex.y,rex.z))<0. {
                glow+=tint*1.1*flicker;
                a=max(a,.55*flicker);
            }
        }
        if a>0. {
            colour=glow+colour*(1.-a);
            alpha=a+alpha*(1.-a);
        }
    }

    // The ghost: a soft translucent body with a bright rim and a halo.
    let opacity=Lens[12].w;
    if opacity>0. {
        let hand=handFrame();
        let reach=1.45*hand.size;
        let oc=hand.c-eye; let b=dot(oc,rd);
        let h2=reach*reach-(dot(oc,oc)-b*b);
        if h2>0. {
            let tEnd=min(min(tScene,tLever),b+sqrt(h2));
            var t=max(0.,b-sqrt(h2));
            var closest=1.e9;
            var near=eye;
            var hit=false;
            for(var k=0;k<96 && t<tEnd;k++){
                let d=handField(hand,eye+rd*t);
                if d<closest {closest=d; near=eye+rd*t;}
                if d<.0004*hand.size {hit=true; break;}
                t+=max(d*.85,.002*hand.size);
            }
            let tint=vec3f(.55,.82,1.);
            var glow=vec3f(0.);
            var a=0.;
            if hit {
                let p=eye+rd*t;
                let e=.002*hand.size;
                let n=normalize(vec3f(
                    handField(hand,p+vec3f(e,0.,0.))-handField(hand,p-vec3f(e,0.,0.)),
                    handField(hand,p+vec3f(0.,e,0.))-handField(hand,p-vec3f(0.,e,0.)),
                    handField(hand,p+vec3f(0.,0.,e))-handField(hand,p-vec3f(0.,0.,e))));
                // Thickness along the ray inside the body, to the scene.
                var inside=0.;
                let step=.035*hand.size;
                for(var j=1;j<=8;j++){
                    let s=t+step*f32(j);
                    if s>tEnd {break;}
                    let sd=handField(hand,eye+rd*s);
                    inside+=step*select(f32(sd<0.),sat1(.5-sd/step),watch);
                }
                let rim=pow(1.-abs(dot(n,rd)),2.2);
                // The forearm dissolves toward the elbow.
                let arm=smoothstep(-.7,-.12,toHand(hand,p).y);
                let body=sat1(inside/(.25*hand.size));
                glow=tint*(.08+.45*body+1.15*rim)*arm;
                a=(.10+.22*body+.30*rim)*arm;
                if watch {
                    let q=toHand(hand,p);
                    let dissolve=1.-smoothstep(.26,.92,length(q+vec3f(0.,.12,0.)));
                    let light=sat1(dot(n,normalize(vec3f(-.4,.6,1.))));
                    let mass=vec3f(.13,.69,1.)*(.045+.34*body+.22*light);
                    glow=(mass+vec3f(.85,1.1,1.22)*rim)*dissolve;
                    a=(.11+.25*body+.32*rim)*dissolve;
                }
            }else if closest<1.e8 {
                // The halo fades along the forearm with the body, so the
                // arm's end does not leave a dark gap inside the glow.
                glow=tint*.22*exp(-closest/(.05*hand.size))*smoothstep(-.7,-.12,toHand(hand,near).y);
                if watch {
                    let q=toHand(hand,near);
                    glow=vec3f(.045,.16,.26)*exp(-closest/(.054*hand.size))*
                        (1.-smoothstep(.26,.92,length(q+vec3f(0.,.12,0.))));
                }
            }
            glow*=opacity; a*=opacity;
            // A halo has almost no coverage of its own. Give it a sliver
            // proportional to its light so src-alpha blending can carry it.
            a=max(a,.1*dot(glow,vec3f(.3333)));
            colour=glow+colour*(1.-a);
            alpha=a+alpha*(1.-a);
        }
    }
    if alpha<=0. {discard;}
    return vec4f(colour/alpha,alpha);
}
