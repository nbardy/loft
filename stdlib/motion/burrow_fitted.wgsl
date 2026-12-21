struct BurrowStation { origin:vec4f, axis:vec4f, across:vec4f }
struct BurrowDrive { curve:vec4f, base:vec4f, twist:vec4f }
@group(1) @binding(0) var<storage,read_write> BurrowSpine:array<BurrowStation>;
@group(1) @binding(1) var<storage,read> BurrowPlan:array<BurrowDrive>;
{{STEP}}
@compute @workgroup_size(32) fn transport(@builtin(global_invocation_id) id:vec3u){
    let i=id.x;
    if i>=314u {return;}
    let d=BurrowPlan[i];
    let arc=d.curve;
    let yaw=d.base.w;
    let t=select((f32(i)-1.)/24.,frame.eye.w,i==0u);
    let lift=vec3f(sin(yaw)*sin(arc.w),cos(arc.w),cos(yaw)*sin(arc.w));
    let right=vec3f(cos(yaw),0,-sin(yaw));
    let axis=sin(arc.y)*right+cos(arc.y)*lift;
    let side=cos(arc.y)*right-sin(arc.y)*lift;
    var link=BurrowStation(vec4f(d.base.xyz,0),vec4f(axis,0),vec4f(side,0));
    var previous={{BEND}}(0.,t,arc,d.twist);
    let base=i*321u;
    BurrowSpine[base]=link;
    for(var j=1u;j<=320u;j++){
        let q=.25*f32(j);
        let next={{BEND}}(q,t,arc,d.twist);
        link=burrow_step(link,next-previous,q);
        previous=next;
        var output=link;
        if d.twist.x!=0. {
            // Mixing the rolled frame into the next turn changes the
            // path itself. Twist only the copy used to attach the skin.
            let phase=d.twist.x*smoothstep(0.,max(.25,arc.x),q);
            let direction=cos(phase)*link.across.xyz+sin(phase)*cross(link.across.xyz,link.axis.xyz);
            output.across=vec4f(direction,link.across.w);
        }
        BurrowSpine[base+j]=output;
    }
    BurrowSpine[100794u+i]=BurrowStation(arc,d.base,d.twist);
}
