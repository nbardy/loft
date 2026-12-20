struct VertexLamp { position:vec4f, axis:vec4f, albedo:vec4f, source:vec4f }
struct FirstField { sky:vec4f, body:vec4f, ground:vec4f }
@group(1) @binding(1) var<storage,read> VertexLamps:array<VertexLamp>;
@group(1) @binding(2) var<storage,read> QuadBvh:array<vec4u>;
fn bvhRow(i:u32)->vec4u {return QuadBvh[i];}
fn hit_vertices(h:MeshHit)->vec3u {
    return vec3u(bvhRow(h.tri).w,bvhRow(h.tri+1u).w,bvhRow(h.tri+2u).w);
}
fn hit_weights(h:MeshHit)->vec3f {return vec3f(1.-h.uv.x-h.uv.y,h.uv);}
fn emitting(v:vec3u,w:vec3f,d:vec3f)->bool {
    let n=w.x*VertexLamps[v.x].axis.xyz+w.y*VertexLamps[v.y].axis.xyz+w.z*VertexLamps[v.z].axis.xyz;
    return dot(n,d)<0.;
}
fn cosine_sample(basis:mat3x3f,rotation:f32,k:u32,count:u32)->vec3f {
    let z=sqrt(1.-(f32(k)+.5)/f32(count));
    return basis*disk_point(rotation,k,z);
}
