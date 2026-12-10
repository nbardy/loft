// SPDX-License-Identifier: Apache-2.0
// Ragdolls inside a crowd scene: the body fragment leans on the crowd's rows
// and field (passed as shared_a and shared_b), so bodies share its clock,
// camera and light. Four bodies stand between the lines and are shoved over.
fn ragdoll_time() -> f32 { return crowd_time(); }
fn ragdoll_spawn(r: u32, t: f32) -> RagdollSpawn {
    let k = f32(r);
    return RagdollSpawn(vec3f(-39.0 + 1.2 * k, 0.0, 0.0), 1.5708, 2.0 + 0.4 * k, vec3f(4.0, 1.5, 3.0 - 2.0 * k), 1u, vec3f(0.5, 0.3, 0.1));
}
fn ragdoll_pose(r: u32, node: u32, t: f32) -> vec3f { return ragdoll_stand(ragdoll_spawn(r, t), node); }
fn ragdoll_clip(p: vec3f) -> vec4f { return crowd_clip(crowd_view(), p); }
fn ragdoll_eye() -> vec3f { return crowd_view().eye; }
fn ragdoll_lit(p: vec3f, n: vec3f, v: vec3f, albedo: vec3f, rough: f32, metal: f32) -> vec3f {
    return crowd_lit(CrowdSurface(p, n, v, albedo, rough, metal, vec3f(0), 1.0, 0.0, 1.0, 0u));
}
