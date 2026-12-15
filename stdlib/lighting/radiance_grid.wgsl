// A stack of object-space light volumes. Each large cell spans two
// smaller cells on every axis. Grid origins snap to the coarsest level
// so sliding a volume never rephases its mip lattice.
const RG_SIZE = vec3u(160,112,224);
const RG_WORDS = 4586400u;
const RG_OFFSETS = array<u32,4>(0u,4014080u,4515840u,4578560u);

fn rgSize(level:u32)->vec3u {return RG_SIZE>>vec3u(level);}
fn rgBase(grid:u32,level:u32)->u32 {return grid*RG_WORDS+RG_OFFSETS[level];}
fn rgOrigin(focus:vec3f,pitch:f32)->vec3f {
    return round(focus*(pitch/8.))*8.-.5*vec3f(RG_SIZE);
}
fn rgIndex(size:vec3u,p:vec3u)->u32 {return p.x+size.x*(p.y+size.y*p.z);}

// Store linear premultiplied radiance in sqrt HDR.
fn rgEncode(v:vec4f)->u32 {
    return pack4x8unorm(vec4f(sqrt(clamp(v.rgb*.125,vec3f(0.),vec3f(1.))),v.a));
}
fn rgDecode(word:u32)->vec4f {
    let v=unpack4x8unorm(word);
    return vec4f(v.rgb*v.rgb*8.,v.a);
}
