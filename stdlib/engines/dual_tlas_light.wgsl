// SPDX-License-Identifier: Apache-2.0
const DUAL_TAU = 6.283185307;
const DUAL_INV_PI = .318309886;
const DUAL_SUN = vec3f(-0.48,0.8,0.36);
const DUAL_SUN_RADIANCE = vec3f(2.7,2.48,2.18);
const DUAL_SKY_MEAN = vec3f(.32,.38,.46);
const DUAL_SKY_SLOPE = vec3f(.22,.28,.38);

fn dual_sky(dir: vec3f) -> vec3f { return DUAL_SKY_MEAN+dir.y*DUAL_SKY_SLOPE; }
fn dual_sun_diffuse(n: vec3f) -> vec3f {
    return DUAL_SUN_RADIANCE*(DUAL_INV_PI*max(0.,dot(n,DUAL_SUN)));
}
@vertex fn dual_screen(@builtin(vertex_index) i: u32) -> @builtin(position) vec4f {
    return vec4f(array<vec2f,3>(vec2f(-1,-1),vec2f(3,-1),vec2f(-1,3))[i],0,1);
}
