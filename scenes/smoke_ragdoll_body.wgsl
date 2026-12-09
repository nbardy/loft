// SPDX-License-Identifier: Apache-2.0
// Six bodies for smoke_ragdoll.loft. Body 0 stays on its feet and swings its
// sword through body 1 once every 2.4 s: the blade, not a script, knocks body
// 1 down. Bodies 2..5 are shoved over on a timer, each from a different side.
fn ragdoll_spawn(r: u32, t: f32) -> RagdollSpawn {
    if r == 0u { return RagdollSpawn(vec3f(-0.2, 0.0, -0.9), 0.0, 1e9, vec3f(0), 1u, vec3f(0.60, 0.58, 0.52)); }
    if r == 1u { return RagdollSpawn(vec3f(0.0, 0.0, 0.5), 3.14159, 1e9, vec3f(0), 1u, vec3f(0.10, 0.09, 0.08)); }
    let k = f32(r - 2u);
    let side = 1.5708 * k + 0.4;
    return RagdollSpawn(vec3f(-2.4 + 1.6 * k, 0.0, 2.6), 3.14159 + 0.3 * sin(side), 0.6 + 0.5 * k,
        vec3f(5.0 * sin(side), 1.5, 5.0 * cos(side)), select(1u, 2u, r % 2u == 0u), vec3f(0.30, 0.16 + 0.08 * k, 0.10));
}
fn ragdoll_pose(r: u32, node: u32, t: f32) -> vec3f {
    let spawn = ragdoll_spawn(r, t);
    if r != 0u || (node != 6u && node != 11u) { return ragdoll_stand(spawn, node); }
    // The swing: the blade sweeps from the right shoulder across the front in 0.25 s.
    let beat = fract(t / 2.4) * 2.4;
    let sweep = 1.5 - 2.7 * smoothstep(0.80, 1.05, beat) + 2.7 * smoothstep(1.6, 2.3, beat);
    let hand = spawn.root + vec3f(0.30, 1.32, 0.38);
    if node == 6u { return hand; }
    return hand + vec3f(sin(sweep) * 0.90, 0.12, cos(sweep) * 0.90);
}
