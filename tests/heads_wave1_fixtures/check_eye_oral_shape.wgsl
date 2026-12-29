// SPDX-License-Identifier: Apache-2.0
//@import "triangle.wgsl"
//@import "../../stdlib/character/wet_eye_optics.wgsl"
//@import "../../stdlib/character/oral_aperture.wgsl"
//@import "../../stdlib/character/continuum_shape_macro.wgsl"
//@import "../../stdlib/character/living_huy.wgsl"

fn probe_features(p: vec2f) -> vec3f {
    let age = 8.0+82.0*p.x;
    let a = shpm_eval_macro_anatomy(vec3f(31,270.0+50.0*p.y,109),vec3f(0,0,1),
                                   SHPM_Archetype(),age,SHPM_Expression());
    let eye = WEYE_Iris(WEYE_HAZEL,huy_pupil_radius_mm(60000.0,age),age,91u);
    let iris = weye_iris_color((p-.5)*11.0,eye.pupil_mm,eye,.11);
    let tooth = oral_tooth_enamel(p*8.0,vec2f(7,10),age/100.0,.12);
    return mix(iris,tooth.albedo,a.bone_proximity);
}

@fragment fn fs_features(@builtin(position) px: vec4f) -> @location(0) vec4f {
    return vec4f(probe_features(px.xy/64.0),1);
}
