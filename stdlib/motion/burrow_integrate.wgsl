struct BurrowStation { origin:vec4f, axis:vec4f, across:vec4f }
@group(1) @binding(0) var<storage,read_write> BurrowSpine:array<BurrowStation>;

// The moving basis is ordered across, axis, front. Rotate it through the
// bend without adding roll. The exact chord is ds * sinc(turn / 2).
fn integrate_spine(sec:f32,base:u32){
    let launch={{LAUNCH}}(sec);
    let lift=vec3f(0,cos(launch.w),sin(launch.w));
    let right=vec3f(1,0,0);
    var axis=sin(launch.z)*right+cos(launch.z)*lift;
    var side=cos(launch.z)*right-sin(launch.z)*lift;
    var p=vec3f(launch.x,{{LEVEL}}(sec),launch.y);
    var previous={{BEND}}(0.,sec);
    BurrowSpine[base]=BurrowStation(vec4f(p,0),vec4f(axis,0),vec4f(side,0));
    for(var i=1u;i<=320u;i++){
        let q=.25*f32(i);
        let next={{BEND}}(q,sec);
        let delta=next-previous;
        previous=next;
        let angle=length(delta);
        let normal=(delta.x*side+delta.y*cross(side,axis))/max(angle,.0000001);
        let a=.5*angle;
        let sinc=select(sin(a)/max(a,.0000001),1.-a*a/6.,a<.001);
        p+=.25*sinc*(cos(a)*axis+sin(a)*normal);
        let rotated=cos(angle)*normal-sin(angle)*axis;
        side+=dot(side,normal)*(rotated-normal);
        axis=normalize(cos(angle)*axis+sin(angle)*normal);
        side=normalize(side-dot(side,axis)*axis);
        BurrowSpine[base+i]=BurrowStation(vec4f(p,q),vec4f(axis,delta.x*4.),vec4f(side,delta.y*4.));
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
