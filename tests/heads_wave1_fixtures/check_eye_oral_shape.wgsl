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
    let n = vec3f(0,0,1);
    let rest = vec3f(60.*p.x,220.+120.*p.y,112.);
    let shape = SHPM_Archetype(vec3f(0,1.14,3.94),vec3f(.19,-.01,.03),.8,1,1,.15,0,1);
    let planes = shpm_eval_mesoscale(rest,n,shape,age,SHPM_Expression());
    let guarded = shpm_globe_guard_mm(rest+planes.disp_mm*n,vec3f(30.839,303.164,98.915),
                                      14.6,8.98,7.242,SHPM_GLOBE_CLEAR_MM);
    let folds = shpm_eval_micro_folds(rest,normalize(n+planes.d_normal),shape,age,SHPM_Expression(),.11);
    let eye = WEYE_Iris(WEYE_HAZEL,huy_pupil_radius_mm(60000.0,age),age,91u);
    let iris = weye_iris_color((p-.5)*11.0,eye.pupil_mm,eye,.11);
    let tooth = oral_tooth_enamel(p*8.0,vec2f(7,10),age/100.0,.12);
    let relief = .5+.25*folds.d_normal.y+.03*(guarded.z-rest.z)-.15*folds.crease_sharpness;
    return relief*mix(iris,tooth.albedo,a.bone_proximity);
}

@fragment fn fs_features(@builtin(position) px: vec4f) -> @location(0) vec4f {
    return vec4f(probe_features(px.xy/64.0),1);
}
