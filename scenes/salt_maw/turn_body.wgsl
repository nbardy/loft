//@import "../../stdlib/core/frame_uniform.wgsl" as clock
struct Station { origin:vec4f, axis:vec4f, across:vec4f }
@group(1) @binding(0) var<storage,read_write> BurrowSpine:array<Station>;
@group(1) @binding(1) var<storage,read> Shaft:array<vec4f>;
// One angular displacement for the whole shaft, including both buried
// ends. The tangent and origin do not move. A gradient of lag along s
// would wind up the last visible plate each time another turn completes.
@compute @workgroup_size(128) fn rotate(@builtin(global_invocation_id) id:vec3u){
    let i=id.x;
    if i>=100794u {return;}
    let row=i/321u;
    let t=select(f32(row)-1.,clamp(24.*clock::frame.eye.w,0.,312.),row==0u);
    let k=min(311u,u32(t));
    let angle=mix(Shaft[k].x,Shaft[k+1u].x,t-f32(k));
    if angle==0. {return;}
    let section=BurrowSpine[i];
    let x=section.across.xyz;
    let y=cross(x,section.axis.xyz);
    BurrowSpine[i].across=vec4f(x*cos(angle)+y*sin(angle),section.across.w);
}
