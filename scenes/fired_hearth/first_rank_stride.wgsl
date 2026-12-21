{{FIELD}}
struct BodyVolume { a:vec4f, b:vec4f }
@group(1) @binding(0) var<storage,read> RagdollState:array<vec4f>;
@group(1) @binding(1) var<storage,read_write> RagdollColliders:array<BodyVolume>;

fn endpoint(local:vec3f, r:f32)->vec4f {
    let q=local+travel();
    return vec4f(q.z+{{LATERAL}}(),q.y,-q.x,r);
}
@compute @workgroup_size(2) fn foreleg(@builtin(global_invocation_id) i:vec3u){
    let k=i.x;
    let clock={{CLOCK}}();
    let t=select(frame.eye.w,clock,clock>=0.);
    let last=RagdollState[0].x-1.;
    // A restart starts at the new pose. Never sweep across a seek.
    let reset=last<0. || t<last || t-last>.25;
    stridePhase=strideAt(select(last,t,k==1u || reset));
    let j=legPose(true,legPhase(vec3f(0,0,1),true),true);
    RagdollColliders[k]=BodyVolume(endpoint(j.elbow,.666),endpoint(j.wrist,.453));
    RagdollColliders[k+2u]=BodyVolume(endpoint(j.wrist,.451),endpoint(j.heel,.363));
    // Join heel to toe along the sole. Two bands across it left a
    // groove between opposing slopes. A boot could enter as the foot
    // came down and stay trapped between the two surfaces and the floor.
    // At rest the whole lower edge touches y=0. At the back it extends
    // .113 + .443 = .556 m from the ankle, in line with the visible heel.
    let r=.443;
    let pad=j.heel+tilt(vec3f(.113,r-.499,0),-j.roll);
    // The lifted nails roll under a much thinner front wall. Carrying
    // the planted radius into the swing hit a sword hand 8 solver
    // steps before the visible foot reached it. Fit the two sections
    // separately. Both still end on the heel plane when planted.
    let lift=j.lift;
    let arch=lift*lift*lift;
    let ballRadius=r-.15*arch;
    let ball=j.heel+tilt(vec3f(-.335+.117*arch,ballRadius-.499,0),-j.roll);
    let curl=lift*(1.-.4*(1.-lift));
    let toeRadius=r-.191*curl;
    let toe=j.heel+tilt(vec3f(-.335-.055*curl,toeRadius-.499,0),-j.roll);
    let nails=vec3f(0,0,.152+.019*curl);
    RagdollColliders[k+4u]=BodyVolume(endpoint(pad,r),endpoint(ball,ballRadius));
    RagdollColliders[k+6u]=BodyVolume(endpoint(toe-nails,toeRadius),endpoint(toe+nails,toeRadius));
}
