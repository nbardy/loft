// SPDX-License-Identifier: Apache-2.0
const DUAL_MORTON_MIN = vec3f(-2,-.1,-2);
const DUAL_MORTON_MAX = vec3f(2,1.5,2);
const UV = array<vec2f,4>(vec2f(0),vec2f(1,0),vec2f(1),vec2f(0,1));

fn panel(a: vec3f, b: vec3f, c: vec3f, d: vec3f, material: u32) -> DualPatch {
    let n = normalize(cross(b-a,c-a));
    return dual_quad(array<vec3f,4>(a,b,c,d),array<vec3f,4>(n,n,n,n),UV,material);
}
fn dual_patch_at(i: u32) -> DualPatch {
    if i==0u {
        return panel(vec3f(-2,0,2),vec3f(2,0,2),vec3f(2,0,-2),vec3f(-2,0,-2),0u);
    }
    if i<3u {
        let x = f32(i)*1.2-1.8;
        let a = f32(i)*.85;
        let axes = mat3x3f(vec3f(cos(a),0,sin(a)),vec3f(0,1,0),vec3f(-sin(a),0,cos(a)));
        return dual_instance(vec3f(x,0,0),axes,0u);
    }
    return dual_empty_patch();
}
fn dual_leaf_at(prototype: u32, i: u32) -> DualPatch {
    if i==0u {
        return panel(vec3f(-.45,0,0),vec3f(.45,0,0),vec3f(.32,1.2,0),vec3f(-.32,1.2,0),1u);
    }
    return panel(vec3f(0,0,.45),vec3f(0,0,-.45),vec3f(0,1.2,-.32),vec3f(0,1.2,.32),2u);
}
fn dual_material(h: DualHit, view: vec3f) -> DualSurface {
    let colors = array<vec3f,3>(vec3f(.42,.44,.46),vec3f(.72,.14,.045),vec3f(.04,.35,.55));
    let cells = vec2u(floor(h.uv*8.));
    let checker = f32((cells.x+cells.y)&1u);
    return DualSurface(colors[h.material]*(.78+.22*checker),vec3f(0));
}
