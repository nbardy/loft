struct BurrowStation { origin:vec4f, axis:vec4f, across:vec4f }
@group(1) @binding(0) var<storage,read_write> BurrowSpine:array<BurrowStation>;

{{STEP}}
// The moving basis is ordered across, axis, front. Rotate it through the
// bend without adding roll. The exact chord is ds * sinc(turn / 2).
fn integrate_spine(sec:f32,base:u32){
    let launch={{LAUNCH}}(sec);
    let lift=vec3f(0,cos(launch.w),sin(launch.w));
    let right=vec3f(1,0,0);
    let axis=sin(launch.z)*right+cos(launch.z)*lift;
    let side=cos(launch.z)*right-sin(launch.z)*lift;
    let p=vec3f(launch.x,{{LEVEL}}(sec),launch.y);
    var previous={{BEND}}(0.,sec);
    var link=BurrowStation(vec4f(p,0),vec4f(axis,0),vec4f(side,0));
    BurrowSpine[base]=link;
    for(var i=1u;i<=320u;i++){
        let q=.25*f32(i);
        let next={{BEND}}(q,sec);
        let delta=next-previous;
        previous=next;
        link=burrow_step(link,delta,q);
        BurrowSpine[base+i]=link;
    }
}
@compute @workgroup_size(1) fn transport(){
    integrate_spine(frame.eye.w,0u);
}
@compute @workgroup_size(32) fn record(@builtin(global_invocation_id) id:vec3u){
    let i=id.x;
    if i>=314u {return;}
    integrate_spine(select((f32(i)-1.)/24.,frame.eye.w,i==0u),321u*i);
}
