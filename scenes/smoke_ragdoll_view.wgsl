// SPDX-License-Identifier: Apache-2.0
// Clock, camera and light for smoke_ragdoll.loft, shared by its ground pass and
// the ragdoll schedules.
fn ragdoll_time() -> f32 {
    let s = {{CLOCK}}();
    if s < 0.0 { return frame.eye.w; }
    return s;
}
const VIEW_EYE: vec3f = vec3f(3.4, 1.9, -5.2);
const VIEW_AT: vec3f = vec3f(0.0, 0.9, 0.4);
const VIEW_TAN: f32 = 0.36;
struct SmokeView { right: vec3f, up: vec3f, fwd: vec3f }
fn smoke_view() -> SmokeView {
    let fwd = normalize(VIEW_AT - VIEW_EYE);
    let right = normalize(cross(vec3f(0, 1, 0), fwd));
    return SmokeView(right, cross(fwd, right), fwd);
}
fn ragdoll_eye() -> vec3f { return VIEW_EYE; }
// Depth is standard zero to one with near 0.1 m and far 200 m.
fn ragdoll_clip(p: vec3f) -> vec4f {
    let V = smoke_view();
    let d = p - VIEW_EYE;
    let z = dot(d, V.fwd);
    let aspect = f32(frame.size.x) / f32(frame.size.y);
    return vec4f(dot(d, V.right) / (VIEW_TAN * aspect), dot(d, V.up) / VIEW_TAN, (z - 0.1) * 200.0 / 199.9, z);
}
fn ragdoll_lit(p: vec3f, n: vec3f, v: vec3f, albedo: vec3f, rough: f32, metal: f32) -> vec3f {
    let key = normalize(vec3f(0.5, 0.8, -0.4));
    let sky = mix(vec3f(0.05, 0.05, 0.06), vec3f(0.22, 0.26, 0.34), 0.5 * n.y + 0.5);
    let gloss = pow(max(dot(n, normalize(key + v)), 0.0), 2.0 / max(rough * rough, 0.02)) * (1.0 - rough);
    return albedo * (1.0 - metal) * (sky + vec3f(1.0, 0.94, 0.85) * max(dot(n, key), 0.0))
         + mix(vec3f(0.04), albedo, metal) * (4.0 * gloss + 0.5 * sky);
}
