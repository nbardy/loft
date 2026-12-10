// SPDX-License-Identifier: Apache-2.0
// The smallest complete stdlib/crowd field: two blocks of 2,048 soldiers, 64
// files by 32 ranks, closing on a flat plain under one key light. Shared by
// smoke_mesh_crowd.loft and smoke_clash_physics.loft.
fn crowd_time() -> f32 {
    let s = {{CLOCK}}();
    if s < 0.0 { return frame.eye.w; }
    return s;
}
fn crowd_view() -> CrowdView {
    let around = 0.12 * crowd_time() + 0.6;
    return crowd_look(vec3f(26.0 * sin(around), 9.0, -26.0 * cos(around)), vec3f(0.0, 1.0, 0.0), 0.30);
}
// No blast and no breach: the blast time is never reached.
fn crowd_field() -> CrowdField {
    return CrowdField(vec2f(-64.0, -64.0), 2.0, 1e9, vec3f(0), 1.0, 1.0, 343.0, 1.0, 1.0,
        vec2f(0), vec2f(0), 1.0, 10.0, vec3f(0), vec3f(1), vec3u(1u, 1u, 1u), 1.0);
}
fn crowd_terrain(p: vec2f, t: f32) -> CrowdTerrain { return CrowdTerrain(vec2f(0), 0.0); }

// Ids 0..2047 hold the north (citadel), 2048..4095 come from the south. The
// lines close from 3.4 m to 1.4 m in the first two seconds. The first four
// ranks of each side are flagged for a stateful overlay.
fn crowd_muster(id: u32, t: f32) -> CrowdMuster {
    var m = CrowdMuster(vec3f(0), 0.0, vec2f(0, 1), CROWD_VANGUARD, 0u, 0u, CROWD_NONE, 0.0, CROWD_NONE, -1.0, 0u);
    let citadel = id < 2048u;
    let slot = id % 2048u;
    let file = slot % 64u;
    let rank = slot / 64u;
    let closing = 1.0 - min(0.5 * t, 1.0);
    let depth = 0.7 + closing + 1.3 * f32(rank) + (crowd_rand(id, 2u) - 0.5) * 0.2;
    m.pos = vec3f((f32(file) - 31.5) * 1.1 + (crowd_rand(id, 1u) - 0.5) * 0.2, 0.0, select(-depth, depth, citadel));
    m.depth = depth - 0.7;
    m.front = vec2f(0.0, select(1.0, -1.0, citadel));
    m.faction = select(CROWD_VANGUARD, CROWD_CITADEL, citadel);
    m.kind = u32(crowd_rand(id, 4u) * 3.0) % 3u * u32(rank > 0u);
    if rank < 4u { m.flags |= CROWD_STATEFUL; }
    if rank == 6u && file % 8u == 0u { m.flags |= CROWD_TORCH; }
    return m;
}
// Members of the melee: 256 a side, the four front ranks.
fn clash_member(slot: u32) -> u32 { return select(2048u + slot - 256u, slot, slot < 256u); }

fn crowd_lit(s: CrowdSurface) -> vec3f {
    let key = normalize(vec3f(-0.4, 0.8, -0.45));
    let sky = mix(vec3f(0.05, 0.05, 0.06), vec3f(0.22, 0.26, 0.34), 0.5 * s.n.y + 0.5) * s.ao;
    let direct = vec3f(1.0, 0.94, 0.85) * saturate(dot(s.n, key));
    let half_way = normalize(key + s.v);
    let gloss = pow(saturate(dot(s.n, half_way)), 2.0 / crowd_sq(max(s.rough, 0.15))) * (1.0 - s.rough);
    return s.albedo * (1.0 - s.metal) * (sky + direct + vec3f(1.0, 0.42, 0.12) * s.torch)
         + mix(vec3f(0.04), s.albedo, s.metal) * (gloss * 4.0 + 0.5 * sky) + s.emissive;
}
fn crowd_haze(V: CrowdView, p: vec3f) -> f32 { return 1.0; }
