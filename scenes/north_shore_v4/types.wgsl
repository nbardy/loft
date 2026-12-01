// Macro patches occupy the prefix. Each moss record stores an affine frame
// and a prototype index; all camera, shadow and continuation rays share it.
const MACRO=147456u;
const SHOOTS=98304u;
const EMPTY=0xffffffffu;
const UP=vec3f(0,1,0);
struct Node { lo:vec3f, link:u32, hi:vec3f, id:u32 }
struct ProtoVertex { p:vec4f, n:vec4f }
fn sprout_basis(p:Patch)->mat3x3f {return mat3x3f(p.p[1].xyz,p.p[2].xyz,p.p[3].xyz);}
fn proto_point(p:Patch,v:ProtoVertex)->vec3f {
    return p.p[0].xyz+sprout_basis(p)*v.p.xyz*p.p[0].w;
}
fn morton_bits(x:u32)->u32 {
    var t=x&1023u; t=(t|(t<<16u))&0x030000ffu;t=(t|(t<<8u))&0x0300f00fu;
    t=(t|(t<<4u))&0x030c30c3u;return (t|(t<<2u))&0x09249249u;
}
fn morton(p:vec3f,lo:vec3f,ext:vec3f)->u32 {
    let q=vec3u(saturate((p-lo)/max(ext,vec3f(.00001)))*1023.);
    return morton_bits(q.x)|(morton_bits(q.y)<<1u)|(morton_bits(q.z)<<2u);
}
