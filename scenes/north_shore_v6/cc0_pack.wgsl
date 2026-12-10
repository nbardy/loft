// Poly Haven CC0 scans (rock_pitted_mossy for boulders, bark_brown_02 for boles) arrive as
// graph tables in the stdlib pbr_pack layout: little-endian RGBA8 words, mip zero first, +V up.
// An unsupplied table has mip_count 0 and the bake keeps the procedural v6 specimen.
// Credits: Rock Pitted Mossy, Dimitrios Savva and Rico Cilliers; Bark Brown 02, Rob Tuytel (CC0 1.0).
struct Cc0Header {
    width:u32, height:u32, mip_count:u32, untile_enable:u32,
    tile_size_mm:f32, height_scale_mm:f32, thickness_scale_mm:f32, sss_weight:f32,
    sss_color:vec3f, sss_radius_mm:f32
}
struct Cc0Texel { a:u32, b:u32, c:u32, gaussian:u32 }
@group(1) @binding(1) var<storage,read> RockPackHeader:array<Cc0Header>;
@group(1) @binding(2) var<storage,read> RockPackTexels:array<Cc0Texel>;
@group(1) @binding(3) var<storage,read> BarkPackHeader:array<Cc0Header>;
@group(1) @binding(4) var<storage,read> BarkPackTexels:array<Cc0Texel>;

struct Cc0Sample { albedo:vec3f, slope:vec2f, height:f32, roughness4:f32, ao:f32 }

fn cc0_size(pack:u32)->vec2i {
    var h=RockPackHeader[0];var count=arrayLength(&RockPackTexels);
    if pack==1u {h=BarkPackHeader[0];count=arrayLength(&BarkPackTexels);}
    if h.mip_count==0u || h.width==0u || h.height==0u || h.width*h.height>count {return vec2i(0);}
    return vec2i(vec2u(h.width,h.height));
}
fn cc0_fetch(pack:u32,i:u32)->Cc0Texel {
    if pack==0u {return RockPackTexels[min(i,arrayLength(&RockPackTexels)-1u)];}
    return BarkPackTexels[min(i,arrayLength(&BarkPackTexels)-1u)];
}
fn cc0_linear(s:vec3f)->vec3f {
    return select(s/12.92,pow((s+.055)/1.055,vec3f(2.4)),s>vec3f(.04045));
}
// Periodic bilinear read of mip zero. Normal XY is blended before the Z
// reconstruction so the stored slope stays the slope of the filtered normal.
fn cc0_sample(pack:u32,uv:vec2f,size:vec2i)->Cc0Sample {
    let texel=fract(uv)*vec2f(size)-.5;
    let lo=vec2i(floor(texel));let w=fract(texel);
    var albedo=vec3f(0);var xy=vec2f(0);var h=0.;var r4=0.;var ao=0.;
    for(var j=0;j<4;j++){
        let o=vec2i(j&1,j>>1u);
        let q=((lo+o)%size+size)%size;
        let t=cc0_fetch(pack,u32(q.x+size.x*q.y));
        let wt=select(1.-w.x,w.x,o.x==1)*select(1.-w.y,w.y,o.y==1);
        let a=unpack4x8unorm(t.a);let b=unpack4x8unorm(t.b);let c=unpack4x8unorm(t.c);
        albedo+=wt*cc0_linear(a.rgb);
        xy+=wt*clamp((b.xy*255.-128.)/127.,vec2f(-1),vec2f(1));
        h+=wt*b.z;r4+=wt*b.w*b.w*b.w*b.w;ao+=wt*c.g;
    }
    let nz=sqrt(max(.04,1.-dot(xy,xy)));
    return Cc0Sample(albedo,xy/nz,h,r4,ao);
}
