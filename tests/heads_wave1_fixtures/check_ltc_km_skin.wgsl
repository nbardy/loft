// SPDX-License-Identifier: Apache-2.0
//@import "triangle.wgsl"
//@import "../../stdlib/lighting/ltc_rect.wgsl"
//@import "../../stdlib/skin/km_lut.wgsl"
//@import "../../stdlib/skin/micro_breakup.wgsl"

fn probe_skin(p: vec2f) -> vec3f {
    let rect = LTC_Rect(vec3f(.2,.35,1), vec3f(.5,0,0), vec3f(0,.7,0));
    let n = normalize(vec3f(p-.5,1));
    let spot = sm_kb_portre(vec3f(p*32.0,1),vec3f(.25,0,0),vec3f(0,.25,0),51u);
    let rho = skm_sample_albedo(.022*exp(spot.log_mel_blood.x),.018,.08,1.0);
    // Keep the packed LTC atlas decoder live in portable builds.
    let spec = ltc_ggx(n,vec3f(0,0,1),.25,.04);
    return rho*ltc_softbox_two_zone(rect,ltc_lambert(n)) + ltc_softbox_two_zone(rect,spec);
}

@fragment fn fs_skin(@builtin(position) px: vec4f) -> @location(0) vec4f {
    return vec4f(probe_skin(px.xy/64.0),1);
}
