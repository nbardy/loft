//@import "../../stdlib/motion/swept_volume.wgsl" as volume
struct Node { pos:vec4f, uv:vec4f }
struct RingLoad { centre:vec4f, slice:vec4f }
@group(1) @binding(0) var<storage,read_write> Swept:array<vec4f>;
@group(1) @binding(1) var<storage,read> Shell:array<Node>;
@group(1) @binding(2) var<storage,read> Girth:array<RingLoad>;
var<workgroup> polynomial:array<vec3f,128>;
@compute @workgroup_size(128) fn sweep(@builtin(local_invocation_index) lane:u32,@builtin(workgroup_id) id:vec3u){
    let row=id.x;
    let lower=Girth[row].centre;
    let upper=Girth[row+1u].centre;
    var sum=vec3f(0);
    if lower.w!=0. || upper.w!=0. {
        for(var i=lane;i<240u;i+=128u){
            let j=241u*row+i;
            let a=Shell[j].pos.xyz;
            let b=Shell[j+1u].pos.xyz;
            let c=Shell[j+241u].pos.xyz;
            let d=Shell[j+242u].pos.xyz;
            let u=(a-lower.xyz)*lower.w;
            let v=(b-lower.xyz)*lower.w;
            let w=(c-upper.xyz)*upper.w;
            let z=(d-upper.xyz)*upper.w;
            // Keep the same B-C diagonal as the raster and ray passes.
            sum+=volume::swept_face(c-a,b-a,u,w,v)+volume::swept_face(b-d,c-d,z,v,w);
            if row==0u {sum+=volume::swept_face(a-lower.xyz,b-lower.xyz,vec3f(0),u,v);}
        }
    }
    polynomial[lane]=sum;
    workgroupBarrier();
    for(var stride=64u;stride>0u;stride>>=1u){
        if lane<stride {polynomial[lane]+=polynomial[lane+stride];}
        workgroupBarrier();
    }
    if lane==0u {Swept[row]=vec4f(polynomial[0],Girth[row].slice.w);}
}
