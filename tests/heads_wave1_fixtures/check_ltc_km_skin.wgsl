// SPDX-License-Identifier: Apache-2.0
//@import "triangle.wgsl"
//@import "../../stdlib/lighting/ltc_rect.wgsl"
//@import "../../stdlib/skin/km_lut.wgsl"
//@import "../../stdlib/skin/micro_breakup.wgsl"

fn probe_skin(p: vec2f) -> vec3f {
    let rect = LTC_Rect(vec3f(.2,.35,1), vec3f(.5,0,0), vec3f(0,.7,0));
    let n = normalize(vec3f(p-.5,1));
    let dp = mat2x3f(vec3f(.08,0,0),vec3f(.25*p.x,.08,0));
    let spot = sm_skin_detail(vec3f(p*32.0,1),sm_fp_major(dp),1.,51u);
    let mel = mix(.022,.265,p.y);
    let dark = sm_melanin_darkness(mel,.05);
    let rho = skm_sample_albedo(mel*exp(spot.log_mel_blood.x),.018,.08,1.0);
    let widths = sm_skin_alpha_spatial(vec2f(.3,.48),p.x,dark,spot.spec_mul);
    let f0 = .028*sm_tzone_f0_mul(1.08,p.x,dark);
    let view = normalize(vec3f(p.x,0,1.-p.x));
    // Keep the packed LTC atlas decoder live in portable builds.
    let spec = ltc_ggx(n,view,mix(widths.x,widths.y,p.y),f0);
    let sky = sm_ines_sidelight_sh(vec3f(1),vec3f(.065),p.x,dark);
    let gloss = sm_ines_rational_clip(vec3f(ltc_softbox_two_zone(rect,spec)),SM_INES_CLIP_K);
    return rho*(sky+ltc_softbox_two_zone(rect,ltc_lambert(n))) + sm_grazing_spec_rolloff(n,view,rho,dark)*gloss;
}

@fragment fn fs_skin(@builtin(position) px: vec4f) -> @location(0) vec4f {
    return vec4f(probe_skin(px.xy/64.0),1);
}
