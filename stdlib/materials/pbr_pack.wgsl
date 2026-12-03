// Table words are little-endian RGBA8; mip zero comes first, with +V up.
// The inverse color histograms follow the mip chain, 256 rows per mip.
struct PbrPackHeader {
    width: u32, height: u32, mip_count: u32, untile_enable: u32,
    tile_size_mm: f32, height_scale_mm: f32, thickness_scale_mm: f32, sss_weight: f32,
    sss_color: vec3f, sss_radius_mm: f32
}
struct PbrPackTexel { a: u32, b: u32, c: u32, gaussian: u32 }
@group(1) @binding(4) var<storage, read> PbrPackHeaderTable: array<PbrPackHeader>;
@group(1) @binding(5) var<storage, read> PbrPackTexels: array<PbrPackTexel>;

{{UNTILE_SRC}}

struct PbrPackSample {
    a: vec4f, normal: vec3f, height: f32, roughness4: f32, c: vec4f, gaussian: vec3f
}
fn pbr_pack_linear(s: vec3f) -> vec3f {
    return select(s / 12.92, pow((s + .055) / 1.055, vec3f(2.4)), s > vec3f(.04045));
}
fn pbr_pack_read(index: u32) -> PbrPackSample {
    let row = PbrPackTexels[index];
    let a = unpack4x8unorm(row.a);
    let b = unpack4x8unorm(row.b);
    // Signed XY uses byte 128 as exact zero.
    let xy = clamp((b.xy * 255. - 128.) / 127., vec2f(-1), vec2f(1));
    let normal = normalize(vec3f(xy, sqrt(max(0., 1. - dot(xy, xy)))));
    return PbrPackSample(vec4f(pbr_pack_linear(a.rgb), a.a), normal, b.z,
        b.w*b.w*b.w*b.w, unpack4x8unorm(row.c), unpack4x8unorm(row.gaussian).rgb * 6. - 3.);
}
fn pbr_pack_mix(a: PbrPackSample, b: PbrPackSample, t: f32) -> PbrPackSample {
    return PbrPackSample(mix(a.a,b.a,t), mix(a.normal,b.normal,t), mix(a.height,b.height,t),
        mix(a.roughness4,b.roughness4,t), mix(a.c,b.c,t), mix(a.gaussian,b.gaussian,t));
}
fn pbr_pack_count(size: vec2u, levels: u32) -> u32 {
    var count = 0u;
    for (var i=0u; i<levels; i++) {
        let dim = max(vec2u(1),size >> vec2u(i));
        count += dim.x*dim.y;
    }
    return count;
}
fn pbr_pack_index(p: vec2i, size: vec2i, start: u32) -> u32 {
    let cell = (p % size + size) % size;
    return start + u32(cell.x + size.x*cell.y);
}
fn pbr_pack_bilinear(uv: vec2f, size: vec2i, start: u32) -> PbrPackSample {
    let texel = fract(uv)*vec2f(size)-.5;
    let lo = vec2i(floor(texel));
    let w = fract(texel);
    return pbr_pack_mix(
        pbr_pack_mix(pbr_pack_read(pbr_pack_index(lo,size,start)),
                     pbr_pack_read(pbr_pack_index(lo+vec2i(1,0),size,start)),w.x),
        pbr_pack_mix(pbr_pack_read(pbr_pack_index(lo+vec2i(0,1),size,start)),
                     pbr_pack_read(pbr_pack_index(lo+vec2i(1,1),size,start)),w.x),w.y);
}
fn pbr_pack_inverse(z: vec3f, start: u32) -> vec3f {
    let x = saturate(z/6.+.5)*255.;
    let lo = vec3u(x);
    let hi = min(lo+1u,vec3u(255));
    let a = vec3f(unpack4x8unorm(PbrPackTexels[start+lo.x].gaussian).r,
                  unpack4x8unorm(PbrPackTexels[start+lo.y].gaussian).g,
                  unpack4x8unorm(PbrPackTexels[start+lo.z].gaussian).b);
    let b = vec3f(unpack4x8unorm(PbrPackTexels[start+hi.x].gaussian).r,
                  unpack4x8unorm(PbrPackTexels[start+hi.y].gaussian).g,
                  unpack4x8unorm(PbrPackTexels[start+hi.z].gaussian).b);
    return mix(pbr_pack_linear(a),pbr_pack_linear(b),fract(x));
}
fn pbr_pack_level(uv: vec2f, full: vec2u, level: u32, lut_base: u32, untile: bool) -> PbrPackSample {
    let size = vec2i(max(vec2u(1),full >> vec2u(level)));
    let start = pbr_pack_count(full,level);
    if !untile { return pbr_pack_bilinear(uv,size,start); }

    let cell = vec2i(floor(uv));
    let w = untile_weights(uv);
    let a = pbr_pack_bilinear(uv+untile_offset(cell),size,start);
    let b = pbr_pack_bilinear(uv+untile_offset(cell+vec2i(1,0)),size,start);
    let c = pbr_pack_bilinear(uv+untile_offset(cell+vec2i(0,1)),size,start);
    let d = pbr_pack_bilinear(uv+untile_offset(cell+vec2i(1,1)),size,start);
    // Every map uses the same offset and footprint. The shared vertices and
    // smoothstep weights keep the value and first derivative continuous.
    var result = pbr_pack_mix(pbr_pack_mix(a,b,w.y+w.w),pbr_pack_mix(c,d,w.y+w.w),w.z+w.w);
    let z = vec3f(hp_blend(vec4f(a.gaussian.r,b.gaussian.r,c.gaussian.r,d.gaussian.r),w),
                  hp_blend(vec4f(a.gaussian.g,b.gaussian.g,c.gaussian.g,d.gaussian.g),w),
                  hp_blend(vec4f(a.gaussian.b,b.gaussian.b,c.gaussian.b,d.gaussian.b),w));
    result.a = vec4f(pbr_pack_inverse(z,lut_base+256u*level),result.a.a);
    return result;
}
fn pbr_pack_sample(uv: vec2f, footprint_uv: f32, untile: bool) -> PbrPackSample {
    let h = PbrPackHeaderTable[0];
    // An unuploaded table is a neutral preview and must never index texels.
    if h.mip_count == 0u {
        return PbrPackSample(vec4f(.45,.45,.45,1),vec3f(0,0,1),.5,.0625,vec4f(0,1,0,0),vec3f(0));
    }
    let size = vec2u(h.width,h.height);
    let lod = clamp(log2(max(1.,footprint_uv*f32(max(size.x,size.y)))),0.,f32(h.mip_count-1u));
    let lo = u32(lod);
    let lut_base = pbr_pack_count(size,h.mip_count);
    let a = pbr_pack_level(uv,size,lo,lut_base,untile);
    if fract(lod) == 0. { return a; }
    return pbr_pack_mix(a,pbr_pack_level(uv,size,lo+1u,lut_base,untile),fract(lod));
}
fn pbr_pack_sample_raw(uv: vec2f, footprint_uv: f32) -> PbrPackSample {
    return pbr_pack_sample(uv,footprint_uv,false);
}
fn pbr_pack_sample_untiled(uv: vec2f, footprint_uv: f32) -> PbrPackSample {
    return pbr_pack_sample(uv,footprint_uv,true);
}
fn pbr_pack_surface(uv: vec2f, footprint_uv: f32, basis: mat3x3f, untile: bool) -> MicroSurface {
    let h = PbrPackHeaderTable[0];
    let p = pbr_pack_sample(uv,footprint_uv,untile);
    let r = max(length(p.normal),.0001);
    var s = micro_surface_default(p.a.rgb,normalize(basis*p.normal));
    s.tangent = basis[0];
    s.height_m = (p.height-.5)*h.height_scale_mm*.001;
    // Fold the extra normal variance from subtexel, trilinear and tile blending.
    s.roughness = sqrt(sqrt(saturate(p.roughness4+2.*max(0.,1.-r)/r)));
    s.metallic = p.c.r;
    s.micro_ao = p.c.g;
    s.thickness_mm = p.c.b*h.thickness_scale_mm;
    s.coat = p.c.a;
    s.sss_weight = h.sss_weight;
    s.sss_color = h.sss_color;
    s.sss_radius_mm = h.sss_radius_mm;
    return s;
}
fn pbr_pack_chart(p_m: vec3f, n: vec3f, untile: f32, pitch_m: f32) -> MicroSurface {
    let h = PbrPackHeaderTable[0];
    let scale = 1000./select(1.,h.tile_size_mm,h.tile_size_mm>0.);
    let t = normalize(vec3f(1,0,0)-n*n.x);
    return pbr_pack_surface(p_m.xy*scale, pitch_m*scale, mat3x3f(t,cross(n,t),n),
        select(h.untile_enable != 0u,untile > .5,untile >= 0.));
}
