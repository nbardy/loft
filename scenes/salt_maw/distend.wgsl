struct Node { pos:vec4f, uv:vec4f }
struct RingLoad { centre:vec4f, slice:vec4f }
@group(1) @binding(0) var<storage,read_write> Shell:array<Node>;
@group(1) @binding(1) var<storage,read> Girth:array<RingLoad>;
@group(1) @binding(2) var<storage,read> Correction:array<vec4f>;
@compute @workgroup_size(128) fn distend(@builtin(global_invocation_id) gid:vec3u){
    let i=gid.x;
    let row=i/241u;
    if row>=258u {return;}
    let ring=Girth[row].centre;
    let u=ring.w*Correction[0].x;
    let shift=u*(Shell[i].pos.xyz-ring.xyz);
    if u!=0. {Shell[i].pos=vec4f(Shell[i].pos.xyz+shift,Shell[i].pos.w);}
    if {{MODE}}()==69. {Shell[i].uv.w=sign(u)*length(shift);}
}
