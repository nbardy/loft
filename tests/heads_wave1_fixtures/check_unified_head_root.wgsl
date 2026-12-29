// SPDX-License-Identifier: Apache-2.0
//@import "../../stdlib/lighting/ltc_rect.wgsl"
//@import "../../stdlib/skin/km_lut.wgsl"
//@import "../../stdlib/post/portrait_camera.wgsl"
//@import "../../stdlib/post/stylized_portrait.wgsl"
//@import "../../stdlib/skin/micro_breakup.wgsl"
//@import "../../stdlib/materials/micro_cavity_transport.wgsl"
//@import "../../stdlib/materials/kac_rice_glints.wgsl"
//@import "../../stdlib/character/wet_eye_optics.wgsl"
//@import "../../stdlib/character/oral_aperture.wgsl"
//@import "../../stdlib/character/continuum_shape_macro.wgsl"
//@import "../../stdlib/character/portrait_lens.wgsl"
//@import "../../stdlib/character/living_huy.wgsl"
//@import "check_ltc_km_skin.wgsl"
//@import "check_micro_glints.wgsl"
//@import "check_eye_oral_shape.wgsl"
//@import "check_portrait_optics.wgsl"

@group(3) @binding(0) var HeadPlate: texture_2d<f32>;

@fragment fn fs_head_unified(@builtin(position) px: vec4f) -> @location(0) vec4f {
    let p = px.xy/64.0;
    return vec4f(probe_skin(p)+.08*probe_cavity(p)+.32*probe_features(p),1);
}

@fragment fn fs_head_finish(@builtin(position) px: vec4f) -> @location(0) vec4f {
    let q = min(vec2i(px.xy),vec2i(textureDimensions(HeadPlate))-1);
    let p = (vec2f(q)+.5)/64.0;
    let hdr = textureLoad(HeadPlate,q,0).rgb;
    // Keep both the photographic bypass and the cel path live after compaction.
    var layer: STYL_Inputs;
    layer.cel = styl_eval_eye(hdr,2.*p-1.,1.,.42,0.).rgb;
    let color = styl_apply_portrait(hdr,layer,styl_preset(u32(p.x>=.5)));
    return vec4f(probe_film(p,color),1);
}
