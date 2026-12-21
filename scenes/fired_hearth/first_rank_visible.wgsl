// One node table supplies the shadow, camera and animated-to-dynamic handoff.
// Keep the same figure on both sides of the wake, even at exact contact.
struct GuardPoint { pos_w:vec4f, vel_r:vec4f }
@group(1) @binding(0) var<storage,read> RagdollNodes:array<GuardPoint>;
const rankCount=3u;
fn controls()->vec4f {
    let t={{CLOCK}}();
    return vec4f(saturate(select(frame.eye.w,t,t>=0.)),1.,{{SHAPE}}().zw);
}
// Stationary guards never kick up the escort's marching plume. The
// animal's foot still displaces sand in front of and behind them.
fn rankDust(p:vec3f)->bool {return false;}
fn guardNode(i:u32,n:u32)->vec3f {return RagdollNodes[i*12u+n].pos_w.xyz;}
fn rankOrigin(i:u32)->vec3f {return localPoint(guardNode(i,0u));}

// A boot is narrower than the shadow filter. Use the projected solid
// angle of each physical sphere on the sand for the missing near contact.
// Distances returned by footGuard can instead be empty bounding volumes.
fn rankGroundLight(p:vec3f)->f32 {
    let q=p+travel();
    let floorPoint=vec3f(q.z,0,-q.x);
    var unblocked=1.;
    for(var i=0u;i<rankCount;i++){
        let offset=floorPoint.xz-guardNode(i,0u).xz;
        if dot(offset,offset)>4. {continue;}
        for(var j=0u;j<11u;j++){
            let node=RagdollNodes[i*12u+j];
            let d=node.pos_w.xyz-floorPoint;
            let r=node.vel_r.w;
            let d2=max(r*r,dot(d,d));
            let weight=r*r/d2*saturate(d.y*inverseSqrt(d2));
            unblocked*=1.-weight*(1.-smoothstep(.08,.48,d.y-r));
        }
    }
    return mix(.16,1.,unblocked);
}

fn footGuard(w:vec3f,i:u32,base:vec2f)->vec2f {
    let hip=guardNode(i,0u);
    let hand=guardNode(i,6u);
    let blade=guardNode(i,11u);
    let steel=normalize(blade-hand);
    var hit=addPart(base,sweep(w,hand,blade,.032,.009),6.);
    // The weapon reaches past the bound on the body. Trace it first.
    let bound=length(w-hip)-1.42;
    if bound>.048 {hit.x=min(hit.x,bound);return hit;}
    let chest=guardNode(i,1u);
    let up=normalize(chest-hip);
    // No twist coordinate is stored. Both pairs contribute to the rib frame
    // so the tunic stays oriented as one arm leaves the initial pose.
    let span=guardNode(i,5u)-guardNode(i,3u)+.74*(guardNode(i,9u)-guardNode(i,7u));
    let fwd=normalize(cross(span,up));
    let side=cross(up,fwd);
    let local=transpose(mat3x3f(side,up,fwd));
    let q=local*(w-hip);
    let cloth=array(7.,13.,5.)[i];
    let body=egg(q-vec3f(0,.296,0),vec3f(.231,.314,.162));
    let tunic=block(q-vec3f(0,.039,0),vec3f(.205,.185,.148),.069);
    hit=addPart(hit,min(body,tunic),cloth);
    let belt=block(q-vec3f(0,.117,0),vec3f(.218,.038,.174),.031);
    hit=addPart(hit,belt,4.);
    hit=addPart(hit,block(q-vec3f(0,.123,.173),vec3f(.05,.038,.012),.008),6.);
    let band=abs(q.y-.332+.81*q.x)-.037;
    hit=addPart(hit,max(body-.013,band),4.);
    hit=addPart(hit,sweep(w,chest,guardNode(i,2u),.11,.112),11.);
    let head=local*(w-guardNode(i,2u));
    hit=rankFace(vec3f(-head.z,head.y,head.x),i,hit);
    for(var j=0u;j<2u;j++){
        let signX=f32(j)*2.-1.;
        let shoulder=chest+.187*signX*side;
        let elbow=guardNode(i,3u+2u*j);
        let fist=guardNode(i,4u+2u*j);
        let thigh=hip+.103*signX*side;
        let knee=guardNode(i,7u+2u*j);
        let ankle=guardNode(i,8u+2u*j);
        hit=addPart(hit,sweep(w,shoulder,elbow,.104,.071),cloth);
        hit=addPart(hit,sweep(w,elbow,fist,.079,.052),4.);
        hit=addPart(hit,egg(local*(w-shoulder),vec3f(.119,.104,.124)),6.);
        hit=addPart(hit,length(w-fist)-.069,9.);
        hit=addPart(hit,sweep(w,thigh,knee,.117,.092),5.);
        hit=addPart(hit,sweep(w,knee,ankle,.089,.054),4.);
        hit=addPart(hit,sweep(w,ankle-.042*fwd,ankle+.116*fwd,.069,.059),4.);
        hit=addPart(hit,sweep(w,mix(knee,ankle,.12),mix(knee,ankle,.16),.099,.097),6.);
    }
    let grip=hand+.132*steel;
    hit=addPart(hit,sweep(w,grip-.087*side,grip+.087*side,.016,.016),6.);
    // The buckler follows the left forearm. It has no free rigid-body state.
    let arm=mix(guardNode(i,3u),guardNode(i,4u),.68);
    let z=normalize(fwd-.64*side);
    let shield=w-arm-.104*z;
    let depth=dot(shield,z);
    let ring=length(shield-depth*z);
    let arc=depth+.62*ring*ring;
    hit=addPart(hit,max(abs(arc)-.022,ring-.233),cloth);
    hit=addPart(hit,length(vec2f(arc,ring-.225))-.019,6.);
    hit=addPart(hit,length(shield-.018*z)-.061,6.);
    return hit;
}

fn marcher(p:vec3f,h:vec2f)->vec2f {
    let q=p+travel();
    let w=vec3f(q.z,q.y,-q.x);
    var hit=h;
    for(var i=0u;i<rankCount;i++){hit=footGuard(w,i,hit);}
    return hit;
}
