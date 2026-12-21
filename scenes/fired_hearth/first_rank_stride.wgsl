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
    stridePhase=saturate(select(last,t,k==1u || reset));
    let j=legPose(true,legPhase(vec3f(0,0,1),true));
    RagdollColliders[k]=BodyVolume(endpoint(j.elbow,.666),endpoint(j.wrist,.453));
    RagdollColliders[k+2u]=BodyVolume(endpoint(j.wrist,.451),endpoint(j.heel,.363));
    // The pad and three nails are represented by two short capsules.
    let heel=j.heel+tilt(vec3f(-.048,-.298,0),-j.roll);
    let axis=tilt(vec3f(.202,0,0),-j.roll);
    RagdollColliders[k+4u]=BodyVolume(endpoint(heel-axis,.374),endpoint(heel+axis,.374));
    let toe=j.heel+tilt(vec3f(-.464,-.34,0),-j.roll);
    let width=vec3f(0,0,.32+.047*(1.-j.lift));
    RagdollColliders[k+6u]=BodyVolume(endpoint(toe-width,.215),endpoint(toe+width,.215));
}
