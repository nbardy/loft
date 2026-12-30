// SPDX-License-Identifier: Apache-2.0
//@import "common_abi.wgsl"
//@import "../../stdlib/post/portrait_camera.wgsl"
@group(3) @binding(0) var LitPlate: texture_2d<f32>;
@group(3) @binding(1) var Bloom: texture_2d<f32>;
@group(3) @binding(2) var Linear: sampler;

// Small separable lens spread. Blur before the shoulder, in scene light.
fn ur_glow(src: texture_2d<f32>, uv: vec2f, step_uv: vec2f) -> vec3f {
    var rgb = .227027*textureSampleLevel(src,Linear,uv,0.).rgb;
    for (var i=0u;i<2u;i++) {
        let d = step_uv*select(-1.,1.,i==1u);
        rgb += .316216*textureSampleLevel(src,Linear,uv+1.384615*d,0.).rgb;
        rgb += .070270*textureSampleLevel(src,Linear,uv+3.230769*d,0.).rgb;
    }
    return rgb;
}

@fragment fn ur_glow_fs(@builtin(position) px: vec4f) -> @location(0) vec4f {
    return vec4f(ur_glow(LitPlate,px.xy/512.,vec2f(.0028,0)),1);
}

@fragment fn ur_finish_fs(@builtin(position) px: vec4f) -> @location(0) vec4f {
    let size = textureDimensions(LitPlate);
    let uv = px.xy/vec2f(size);
    let color = textureLoad(LitPlate,vec2i(px.xy),0).rgb;
    if ur_clay() { return vec4f(vec3f(color.x),1); }
    let halo = ur_glow(Bloom,uv,vec2f(0,.0028));
    let falloff = plens_vignette((uv-.5)*vec2f(1.23,1.85)+.5,2.8);
    let scene = pcam_mix_bloom(color,halo)*falloff;
    // Gentle photographic film toe (~1.33x max) preserves deep 35mm black anchors
    // and Amon Hen sunlit drama while keeping shadow-cheek hide detail readable.
    let exposed = scene*array<f32,3>(1.08,1.18,1.18)[ur_light()];
    let lum = dot(exposed,PCAM_LUMA);
    let gain = pow(clamp(.11/max(lum,.006),1.,18.),.10);
    let srgb = pcam_tonemap_srgb(exposed*gain);
    let c = pcam_film_grain(srgb,vec2u(px.xy),size.y,897u,.71);
    return vec4f(select(pow((c+.055)/1.055,vec3f(2.4)),c/12.92,c<=vec3f(.04045)),1);
}
