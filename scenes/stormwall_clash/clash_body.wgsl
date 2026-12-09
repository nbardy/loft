// SPDX-License-Identifier: Apache-2.0
// Ten ragdolls in the pocket the fight has opened in the front rank, sharing
// the crowd's clock, camera and light (crowd_rows.wgsl and clash_field.wgsl are
// included before this as shared_a and shared_b).
//
// Body r stands at file 50 + r / 2 of the front rank: even r citadel, odd r
// vanguard, 1.6 m apart across the seam. Each follows its stand pose and its
// scripted cuts until it wakes, and from then on falls as physics. Body 0 has
// no wake time: body 1's lunging cut at 6.35 s is what knocks it down, as body
// 0's own cut reaches body 1. Every other body wakes at the instant a cut aimed
// at it arrives, shoved along that cut. Files 51 to 54 fall first, and the
// last exchanges are mutual, so all ten fall:
//   1.9 v4 cuts c4   2.7 c3 cuts v4   3.6 v1 cuts c1   4.5 c2 cuts v1
//   6.35 v0's blade fells c0, and c0's cut fells v0 at 6.4
//   6.9 c2 and v2 trade cuts          7.5 c3 and v3 trade cuts

const RD_FIRST_FILE: u32 = 50u;
const RD_KILLER: u32 = 1u;
const RD_KILL_T: f32 = 6.35;
// Seconds. 1e9: only a blade wakes this body.
const RD_WAKE = array<f32, 10>(1e9, 6.4, 3.6, 4.5, 6.9, 6.9, 7.5, 7.5, 1.9, 2.7);
// Who cut each body down.
const RD_STRUCK_BY = array<u32, 10>(1u, 0u, 3u, 4u, 5u, 4u, 7u, 6u, 9u, 6u);
// Each body's cuts: the instant each arrives (negative for none).
const RD_CUT_T = array<vec2f, 10>(vec2f(6.4, -9.0), vec2f(6.35, -9.0), vec2f(-9.0), vec2f(3.6, -9.0), vec2f(4.5, 6.9),
    vec2f(6.9, -9.0), vec2f(2.7, 7.5), vec2f(7.5, -9.0), vec2f(-9.0), vec2f(1.9, -9.0));
// The cut's turn toward the striker's right, radians: +-0.49 aims at the next file across the seam.
const RD_CUT_AIM = array<vec2f, 10>(vec2f(0.0), vec2f(0.0), vec2f(0.0), vec2f(0.0), vec2f(0.49, 0.0),
    vec2f(0.0), vec2f(-0.49, 0.0), vec2f(0.0), vec2f(0.0), vec2f(0.0));

fn ragdoll_time() -> f32 { return crowd_time(); }

// Seconds since the body's nearest cut arrived, and that cut's aim.
fn rd_cut(r: u32, t: f32) -> vec2f {
    var times = RD_CUT_T;
    var aims = RD_CUT_AIM;
    let k = u32(abs(t - times[r].y) < abs(t - times[r].x));
    return vec2f(t - times[r][k], aims[r][k]);
}
// The killer steps 0.45 m into his cut and back.
fn rd_lunge(s: f32) -> f32 { return 0.45 * smoothstep(-0.3, 0.0, s) * (1.0 - smoothstep(0.35, 0.9, s)); }

fn rd_root(r: u32, t: f32) -> vec3f {
    let toward = select(-1.0, 1.0, (r & 1u) == 0u);
    var z = toward * (cs_front(t) + 0.05);
    if r == RD_KILLER { z += rd_lunge(t - RD_KILL_T); }
    return vec3f(cs_file_x(RD_FIRST_FILE + r / 2u), 0.0, z);
}

fn ragdoll_spawn(r: u32, t: f32) -> RagdollSpawn {
    var wake = RD_WAKE;
    var by = RD_STRUCK_BY;
    let citadel = (r & 1u) == 0u;
    let root = rd_root(r, t);
    let away = normalize(root.xz - rd_root(by[r], t).xz);
    return RagdollSpawn(root, select(0.0, 3.14159265, citadel), wake[r], vec3f(3.4 * away.x, 0.5, 3.4 * away.y), 1u,
        select(vec3f(0.05, 0.045, 0.04), vec3f(0.56, 0.58, 0.60), citadel));
}

// The sword arm in body space during a cut s seconds from its arrival: wound
// back over the shoulder, then 0.28 s down through the foe's line, then back
// to guard. The elbow leaves the stand pose as the arm winds up.
struct RdArm { elbow: vec3f, hand: vec3f, tip: vec3f }
fn rd_arm(s: f32, aim: f32, deep: bool) -> RdArm {
    let chest = RAG_STAND[1];
    let guard_hand = RAG_STAND[6];
    let up = smoothstep(-0.45, -0.15, s);
    let cut = smoothstep(-0.15, 0.13, s);
    let back = smoothstep(0.13, 0.6, s);
    let end_hand = select(vec3f(0.14, 1.05, 0.48), vec3f(0.06, 1.0, 0.52), deep);
    let hand = mix(mix(mix(guard_hand, vec3f(0.22, 1.70, 0.02), up), end_hand, cut), guard_hand, back);
    // Blade angle from straight up toward the front: guard 0.448, wound back -0.8, through to 2.25.
    let theta = mix(mix(mix(0.448, -0.8, up), 2.25, cut), 0.448, back);
    let turn = aim * up * (1.0 - back);
    let h = chest + crowd_rot_y(hand - chest, turn);
    let dir = crowd_rot_y(normalize(vec3f(0.07, cos(theta), sin(theta))), turn);
    // Two-bone reach from the chest, the elbow out to the right and down.
    let upper = distance(RAG_STAND[1], RAG_STAND[5]);
    let fore = distance(RAG_STAND[5], RAG_STAND[6]);
    let to = h - chest;
    let d = clamp(length(to), abs(upper - fore) + 1e-3, upper + fore - 1e-3);
    let u = normalize(to);
    let a = (upper * upper - fore * fore + d * d) / (2.0 * d);
    let pole = normalize(vec3f(1.0, -0.5, -0.4) - u * dot(vec3f(1.0, -0.5, -0.4), u));
    let elbow = mix(RAG_STAND[5], chest + u * a + pole * sqrt(max(upper * upper - a * a, 0.0)), up * (1.0 - back));
    return RdArm(elbow, h, h + dir * distance(RAG_STAND[6], RAG_STAND[11]));
}

fn ragdoll_pose(r: u32, node: u32, t: f32) -> vec3f {
    let spawn = ragdoll_spawn(r, t);
    let cut = rd_cut(r, t);
    if (node != 5u && node != 6u && node != 11u) || cut.x < -0.45 || cut.x > 0.6 { return ragdoll_stand(spawn, node); }
    let arm = rd_arm(cut.x, cut.y, r == RD_KILLER);
    let local = select(select(arm.tip, arm.hand, node == 6u), arm.elbow, node == 5u);
    return spawn.root + crowd_rot_y(local, spawn.yaw);
}

fn ragdoll_clip(p: vec3f) -> vec4f { return crowd_clip(crowd_view(), p); }
fn ragdoll_eye() -> vec3f { return crowd_view().eye; }
fn ragdoll_lit(p: vec3f, n: vec3f, v: vec3f, albedo: vec3f, rough: f32, metal: f32) -> vec3f {
    return crowd_lit(CrowdSurface(p, n, v, albedo, rough, metal, vec3f(0), 1.0, 0.0, 1.0, 1u));
}
