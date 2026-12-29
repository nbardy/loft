// SPDX-License-Identifier: Apache-2.0
//@import "common_abi.wgsl"
//@import "../../stdlib/core/frame_uniform.wgsl"
//@import "../../stdlib/character/portrait_lens.wgsl"
//@import "../../stdlib/post/portrait_camera.wgsl"

@group(3) @binding(0) var Plate: texture_2d<f32>;
@group(3) @binding(1) var SpecPlate: texture_2d<f32>;
@group(3) @binding(2) var WetPlate: texture_2d<f32>;
@group(3) @binding(3) var Z: texture_depth_2d;
@group(3) @binding(4) var Fibers: texture_2d<f32>;
@group(3) @binding(5) var Coils: texture_2d<f32>;
@group(3) @binding(6) var LitPlate: texture_2d<f32>;
@group(3) @binding(7) var BloomSrc: texture_2d<f32>;
@group(3) @binding(8) var Linear: sampler;

fn hh2_over(base: vec3f, layer: vec4f) -> vec3f {
    return layer.rgb+(1.-saturate(layer.a))*base;
}

@fragment fn hh2_composite_fs(@builtin(position) px: vec4f) -> @location(0) vec4f {
    let p = vec2i(px.xy);
    let bg = textureLoad(Z,p,0)>=1.;
    let diffuse = textureLoad(Plate,p,0).rgb;
    if hh2_clay() { return vec4f(vec3f(select(diffuse.x,.14,bg)),1); }
    let backdrop = array<vec3f,5>(vec3f(.032,.034,.038),vec3f(.024,.026,.030),
        vec3f(.028,.034,.036),vec3f(.020,.022,.020),vec3f(.036,.036,.040))[hh2_subject()];
    let body = select(diffuse+textureLoad(SpecPlate,p,0).rgb,backdrop,bg);
    let wet = hh2_over(body,textureLoad(WetPlate,p,0));
    let hair = hh2_over(wet,textureLoad(Coils,p,0));
    return vec4f(hh2_over(hair,textureLoad(Fibers,p,0)),1);
}

// Half resolution at the 1024² evaluation size. Bilinear samples at
// even pixel boundaries prefilter both axes before the Gaussian.
fn hh2_bloom(uv: vec2f, axis: vec2f) -> vec4f {
    var sum = vec3f(0);
    var mass = 0.;
    for (var i=-6;i<=6;i++) {
        let w = exp(-.125*f32(i*i));
        sum += w*textureSampleLevel(BloomSrc,Linear,uv+axis*f32(i),0.).rgb;
        mass += w;
    }
    return vec4f(sum/mass,1);
}
@fragment fn hh2_bloom_x(@builtin(position) px: vec4f) -> @location(0) vec4f {
    return hh2_bloom(px.xy/512.,vec2f(1./512.,0));
}
@fragment fn hh2_bloom_y(@builtin(position) px: vec4f) -> @location(0) vec4f {
    return hh2_bloom(px.xy/512.,vec2f(0,1./512.));
}

fn hh2_luma(p: vec2i, last: vec2i) -> f32 {
    return dot(textureLoad(LitPlate,clamp(p,vec2i(0),last),0).rgb,PCAM_LUMA);
}

@fragment fn hh2_finish_fs(@builtin(position) px: vec4f) -> @location(0) vec4f {
    let p = vec2i(px.xy);
    let color = textureLoad(LitPlate,p,0).rgb;
    if hh2_clay() { return vec4f(color,1); }
    let size = vec2f(frame.size.xy);
    let uv = px.xy/size;
    let sensor = (uv-.5)*vec2f(24./36.,1)+.5;
    let ev = array<f32,5>(0,0,-.04,.04,-.04)[hh2_subject()];
    let exposure = exp2(ev)*plens_vignette(sensor,2.8);
    let last = vec2i(size)-1;
    let ring = array<vec2i,8>(vec2i(1,0),vec2i(0,1),vec2i(-1,0),vec2i(0,-1),
                              vec2i(1,1),vec2i(-1,1),vec2i(1,-1),vec2i(-1,-1));
    var axial: vec4f;
    var diagonal: vec4f;
    for (var i=0u;i<4u;i++) {
        axial[i] = hh2_luma(p+ring[i],last);
        diagonal[i] = hh2_luma(p+ring[i+4u],last);
    }
    let bloom = textureSampleLevel(BloomSrc,Linear,uv,0.).rgb;
    let srgb = pcam_tonemap_srgb(exposure*pcam_mix_bloom(color,bloom));
    let developed = pcam_unsharp_luma(srgb,exposure*dot(color,PCAM_LUMA),exposure*axial,exposure*diagonal,.32);
    let c = saturate(pcam_film_grain(developed,vec2u(p),frame.size.y,271u,.85));
    // The sRGB attachment encodes again. Preserve the exact linear toe.
    return vec4f(select(pow((c+.055)/1.055,vec3f(2.4)),c/12.92,c<=vec3f(.04045)),1);
}
