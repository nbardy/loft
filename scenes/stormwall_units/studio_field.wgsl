// SPDX-License-Identifier: Apache-2.0
// The unit sheet's crowd field: 24 soldiers on a grey studio floor, the eight
// archetypes in eight columns (citadel left, vanguard right) at three depths
// from one fixed camera. Each depth is sized so the crowd's own cull puts the
// row in one tier: 215 px tall (near, 24 primitives), 100 px (mid, 14) and
// 34 px (far, the baked impostor) on a 1080-line frame. silhouette_twin.py
// (studio_slot, predict_slot) ports this layout and predicts every box.
fn crowd_time() -> f32 { return {{CLOCK}}(); }

const STUDIO_TAN_Y: f32 = 0.1;
const STUDIO_EYE: vec3f = vec3f(0.0, 8.0, 0.0);
// Radians the figures turn from facing the camera: a three-quarter view.
const STUDIO_TURN: f32 = 0.55;

// Pitched down by atan(tan_y), so the horizon lies on the frame's top edge.
fn studio_fwd() -> vec3f { return normalize(vec3f(0.0, -STUDIO_TAN_Y, 1.0)); }
fn crowd_view() -> CrowdView { return crowd_look(STUDIO_EYE, STUDIO_EYE + studio_fwd(), STUDIO_TAN_Y); }

// No blast, no breach, and a grid far off: nobody is gridded, so nobody is shoved.
fn crowd_field() -> CrowdField {
    return CrowdField(vec2f(-1000.0, -1000.0), 2.0, 1e9, vec3f(0), 1.0, 1.0, 343.0, 1.0, 1.0,
        vec2f(0), vec2f(0), 1.0, 10.0, vec3f(0), vec3f(1), vec3u(1u, 1u, 1u), 1.0);
}
fn crowd_terrain(p: vec2f, t: f32) -> CrowdTerrain { return CrowdTerrain(vec2f(0), 0.0); }
fn crowd_haze(V: CrowdView, p: vec3f) -> f32 { return 1.0; }

// Soldier id: row id / 8 (near, mid, far), column id % 8. Every soldier is
// scripted into CROWD_ENGAGE at phase 0.9: reach 0.15 and guard 0.5, exactly
// the impostor's pose 3, so all three representations show one pose. The
// bannerman carries CROWD_BANNER as Stormwall's do, so the cull keeps him mid tier.
fn crowd_muster(id: u32, t: f32) -> CrowdMuster {
    var m = CrowdMuster(vec3f(0), 0.0, vec2f(0, 1), CROWD_VANGUARD, 0u, CROWD_SCRIPTED, CROWD_ENGAGE, 0.9, CROWD_NONE, -1.0, 0u);
    let row = min(id / 8u, 2u);
    let col = id % 8u;
    m.faction = select(CROWD_VANGUARD, CROWD_CITADEL, col < 4u);
    m.kind = col % 4u;
    if m.faction == CROWD_CITADEL && m.kind == 3u { m.flags |= CROWD_BANNER; }
    // Forward depth of the point 1.2 m up that crowd_cull_bin measures.
    let pitch = atan(STUDIO_TAN_Y);
    // Height in pixels of a 1080-line frame each row is sized to.
    let row_px = select(select(34.0, 100.0, row == 1u), 215.0, row == 0u);
    let z = CROWD_HEIGHT * 540.0 / (STUDIO_TAN_Y * row_px);
    let gz = (z + (STUDIO_EYE.y - 1.2) * sin(pitch)) / cos(pitch);
    let sx = -1.0 + (f32(col) + 0.5) * 0.25;
    let z_mid = (STUDIO_EYE.y - 1.0) * sin(pitch) + gz * cos(pitch);
    let aspect = f32(frame.size.x) / f32(frame.size.y);
    m.pos = vec3f(sx * STUDIO_TAN_Y * aspect * z_mid, 0.0, gz);
    // A clock past 500 s takes everyone off stage, behind the camera: the
    // capture script's empty plate, against which it measures each figure.
    if t > 500.0 { m.pos.z = -100.0; }
    let to_eye = STUDIO_EYE.xz - m.pos.xz;
    let yaw = atan2(to_eye.x, to_eye.y) + STUDIO_TURN;
    m.front = vec2f(sin(yaw), cos(yaw));
    return m;
}

// A neutral dome, one key and one fill. The dome also feeds the specular, so a
// metal of albedo A reads about A: value does not depend on metalness, and the
// far tier (baked with metal 0) agrees with the meshes.
const STUDIO_KEY: vec3f = vec3f(-0.4472, 0.7155, -0.5367);
const STUDIO_FILL: vec3f = vec3f(0.7328, 0.2617, -0.6281);
const STUDIO_EXPOSURE: f32 = 1.3;
fn crowd_lit(s: CrowdSurface) -> vec3f {
    let dome = (0.55 + 0.15 * s.n.y) * s.ao;
    let key = saturate(dot(s.n, STUDIO_KEY));
    let fill = saturate(dot(s.n, STUDIO_FILL));
    let light = dome + 1.15 * key + 0.25 * fill;
    let h = normalize(STUDIO_KEY + s.v);
    let r = max(s.rough, 0.15);
    let gloss = pow(saturate(dot(s.n, h)), 2.0 / (r * r)) * (1.0 - r) * key;
    let f0 = mix(vec3f(0.04), s.albedo, s.metal);
    return STUDIO_EXPOSURE * (s.albedo * (1.0 - s.metal) * light + f0 * (dome + 0.7 * key + 0.25 * fill + 3.0 * gloss)) + s.emissive;
}
