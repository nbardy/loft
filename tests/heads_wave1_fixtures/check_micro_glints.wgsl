// SPDX-License-Identifier: Apache-2.0
//@import "triangle.wgsl"
//@import "../../stdlib/materials/micro_cavity_transport.wgsl"
//@import "../../stdlib/materials/kac_rice_glints.wgsl"

fn probe_cavity(p: vec2f) -> vec3f {
    let basis = mct_build_pore_cavity(.35*p.y);
    let h = normalize(vec3f(p-.5,1));
    let glint = krg_eval_aniso_field(h,.06,vec2f(.47,.51),p*6.0,73u,12.0);
    return mct_eval_recolorable(basis,vec3f(.33,.21,.12),vec3f(glint),vec3f(1),.7);
}

@fragment fn fs_cavity(@builtin(position) px: vec4f) -> @location(0) vec4f {
    return vec4f(probe_cavity(px.xy/64.0),1);
}
