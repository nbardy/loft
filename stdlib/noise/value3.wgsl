// Integer-hashed cubic value field. All positions use the caller’s coordinate system.
fn hash_u(x:u32)->u32 {
    var h=x^(x>>16u); h*=0x7feb352du; h^=h>>15u; h*=0x846ca68bu; return h^(h>>16u);
}
fn rnd(x:u32)->f32 { return f32(hash_u(x)>>8u)/16777216; }
// Isotropic lattice noise keeps a single projection from stretching into
// streaks on the front slope of a rock.
// WebGPU requires explicit grouping between arithmetic and bitwise XOR.
fn lattice(p:vec3i)->f32 {
    let h=bitcast<vec3u>(p)*vec3u(0x8da6b343u,0xd8163841u,0xcb1ab31fu);
    return rnd(h.x^h.y^h.z);
}
fn grain3(p:vec3f)->f32 {
    let i=vec3i(floor(p)); let s=fract(p); let f=s*s*(3-2*s);
    let a=mix(lattice(i),lattice(i+vec3i(1,0,0)),f.x);
    let b=mix(lattice(i+vec3i(0,1,0)),lattice(i+vec3i(1,1,0)),f.x);
    let c=mix(lattice(i+vec3i(0,0,1)),lattice(i+vec3i(1,0,1)),f.x);
    let d=mix(lattice(i+vec3i(0,1,1)),lattice(i+1),f.x);
    return mix(mix(a,b,f.y),mix(c,d,f.y),f.z);
}
