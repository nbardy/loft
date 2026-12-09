// SPDX-License-Identifier: Apache-2.0
// Opaque crowd draws. Every soldier is a rig of capsules, spheres and slabs,
// intersected analytically along the true camera ray inside a screen rectangle
// that bounds the rig. The tier only sets how many primitives the rig has
// (24, 14 or 6) and a minimum radius of about half a pixel, so the far tier is
// an analytic impostor of the same figure and no atlas is baked.
//
// The authored draw() has no instance or indirect argument in v1.0.1, so the
// vertex shader pulls slot = vertex_index / 6 from CrowdVisible and collapses
// slots past the count the cull pass wrote into CrowdDrawArgs.
// Ray/capsule and ray/box intersections after Quilez (iquilezles.org/articles/intersectors).
{{ROWS}}
{{FIELD}}

const AGENTS: u32 = {{AGENTS}}u;
const SLOT_BASE: u32 = {{SLOT_BASE}}u;
const CHUNKS: u32 = {{CHUNKS}}u;

struct CrowdArgs { verts: u32, count: u32, first_vertex: u32, base_vertex: i32, first_slot: u32 }
@group(1) @binding(0) var<storage, read> AgentsB: array<AgentRow>;
@group(1) @binding(1) var<storage, read> CrowdDrawArgs: array<CrowdArgs>;
@group(1) @binding(2) var<storage, read> CrowdVisible: array<u32>;
@group(1) @binding(3) var<storage, read> WallChunks: array<WallChunkRow>;

const MAT_PLATE: u32 = 0u;
const MAT_CLOTH: u32 = 1u;
const MAT_SKIN: u32 = 2u;
const MAT_BLADE: u32 = 3u;
const MAT_SHIELD: u32 = 4u;
const MAT_FLAME: u32 = 5u;
const MAT_WOOD: u32 = 6u;
const MAT_BANNER: u32 = 7u;
const MAT_TRIM: u32 = 8u;
const MAT_DARK: u32 = 9u;
const MAT_HIDE: u32 = 10u;
const MAT_BLOB: u32 = 11u;

// shape 0: capsule a..b of radius r. 1: slab with axis a..b, half-width vector
// side and half-thickness r. 2: sphere at a.
struct CrowdPrim { a: vec3f, r: f32, b: vec3f, shape: u32, side: vec3f, mat: u32 }
fn crowd_cap(a: vec3f, b: vec3f, r: f32, mat: u32) -> CrowdPrim { return CrowdPrim(a, r, b, 0u, vec3f(0), mat); }
fn crowd_slab(a: vec3f, b: vec3f, side: vec3f, r: f32, mat: u32) -> CrowdPrim { return CrowdPrim(a, r, b, 1u, side, mat); }
fn crowd_ball(c: vec3f, r: f32, mat: u32) -> CrowdPrim { return CrowdPrim(c, r, c, 2u, vec3f(0), mat); }

struct CrowdFig {
    faction: u32, kind: u32, flags: u32, state: u32, tier: u32,
    stride: f32, reach: f32, guard: f32, lean: f32,
    fall: f32, range: f32, seed: f32, min_r: f32,
}

// Weapon extension over a duel cycle: wind back, meet the foe's blade at CROWD_IMPACT, recover.
fn crowd_reach(state: u32, f: f32) -> f32 {
    if state == CROWD_STRIKE {
        return mix(-0.5 * smoothstep(0.0, 0.3, f), 1.0, smoothstep(0.35, CROWD_IMPACT, f));
    }
    if state == CROWD_PARRY { return 0.85 * smoothstep(0.25, CROWD_IMPACT, f); }
    if state == CROWD_ENGAGE { return mix(0.9, 0.15, smoothstep(0.6, 0.85, f)); }
    if state == CROWD_SURGE { return -0.35; }
    if state == CROWD_STAGGER || state == CROWD_FALLEN { return -0.3; }
    return 0.0;
}
fn crowd_guard(state: u32, f: f32) -> f32 {
    if state == CROWD_PARRY { return smoothstep(0.2, 0.4, f); }
    if state == CROWD_ENGAGE { return 0.5; }
    if state == CROWD_HOLD { return 0.3; }
    if state == CROWD_STRIKE { return 0.2; }
    return 0.0;
}

fn crowd_fig(a: AgentRow, tier: u32, min_r: f32) -> CrowdFig {
    let t = crowd_time();
    let state = a.sm.y;
    let f = f32(a.sm.z & 0xffffu) / 65535.0;
    let seed = crowd_unit(a.sf.x);
    let speed = length(a.vel_hp.xy);
    let stun = a.vel_hp.w;
    let stride = sin(6.2831853 * seed + 9.0 * t) * saturate(speed / 1.2 + 0.08);
    var lean = 0.03 * sin(1.3 * t + 40.0 * seed);
    if state == CROWD_SURGE { lean += 0.35; }
    if state == CROWD_STAGGER { lean -= 0.6 * stun; }
    if state == CROWD_STRIKE { lean += 0.25 * smoothstep(0.3, CROWD_IMPACT, f); }
    if state == CROWD_ADVANCE { lean += 0.06; }
    var fall = 0.0;
    if state == CROWD_FALLEN { fall = stun; }
    if state == CROWD_STAGGER { fall = 0.25 * stun; }
    return CrowdFig(a.sm.x & 0xffu, (a.sm.x >> 8u) & 0xffu, a.sf.y, state, tier,
        stride, crowd_reach(state, f), crowd_guard(state, f), lean,
        fall, f32(a.sm.z >> 16u) / 1000.0, seed, min_r);
}

// Lean the upper body forward about the hip.
fn crowd_bend(p: vec3f, hip: f32, lean: f32) -> vec3f {
    let s = sin(lean); let c = cos(lean); let y = p.y - hip;
    return vec3f(p.x, hip + y * c - p.z * s, y * s + p.z * c);
}

struct CrowdArm { hand: vec3f, dir: vec3f }
// The weapon hand and blade direction. At full reach the blade passes through
// the point where the foe's blade arrives, half the range ahead.
fn crowd_arm(shoulder: vec3f, rest: vec3f, back: vec3f, fig: CrowdFig) -> CrowdArm {
    let clash = vec3f(0.04, 1.45, 0.5 * fig.range);
    let wind = max(-fig.reach, 0.0);
    let ext = saturate(fig.reach);
    let hand = mix(shoulder + rest, clash + vec3f(0.16, -0.14, -0.42), ext) + back * wind;
    let dir = normalize(mix(normalize(vec3f(0.12, 0.92, 0.30)), normalize(clash - hand), ext) + vec3f(0.0, 0.25, -0.9) * wind);
    return CrowdArm(hand, dir);
}

fn crowd_rig_citadel(fig: CrowdFig, P: ptr<function, array<CrowdPrim, 24>>) -> u32 {
    let hip = 0.95; let L = fig.lean;
    let torch = (fig.flags & CROWD_TORCH) != 0u;
    (*P)[0] = crowd_slab(crowd_bend(vec3f(0, 0.98, 0), hip, L), crowd_bend(vec3f(0, 1.50, 0), hip, L), vec3f(0.20, 0, 0), 0.125, MAT_CLOTH);
    (*P)[1] = crowd_ball(crowd_bend(vec3f(0, 1.69, 0.01), hip, L), 0.125, MAT_PLATE);
    let foot_l = vec3f(-0.13, 0.09, 0.28 * fig.stride);
    let foot_r = vec3f(0.13, 0.09, -0.28 * fig.stride);
    let knee_l = vec3f(-0.12, 0.50, 0.5 * foot_l.z + 0.09);
    let knee_r = vec3f(0.12, 0.50, 0.5 * foot_r.z + 0.09);
    let far = fig.tier == 3u;
    (*P)[2] = crowd_cap(vec3f(-0.11, 0.93, 0), select(knee_l, foot_l, far), 0.085, MAT_PLATE);
    (*P)[3] = crowd_cap(vec3f(0.11, 0.93, 0), select(knee_r, foot_r, far), 0.085, MAT_PLATE);
    let sh = crowd_bend(vec3f(0.26, 1.46, 0), hip, L);
    let shl = crowd_bend(vec3f(-0.26, 1.46, 0), hip, L);
    let arm = crowd_arm(sh, vec3f(0.08, -0.28, 0.24), vec3f(0.10, 0.28, -0.30), fig);
    var hand = arm.hand;
    let edge = normalize(cross(vec3f(1, 0, 0), arm.dir) + vec3f(0, 1e-4, 0));
    var tip = hand + arm.dir * 1.02;
    var tip_dir = arm.dir;
    if fig.kind == 1u {
        // Spear: upright at rest, levelled at the foe when engaged.
        hand = crowd_bend(vec3f(0.27, 1.15, 0.15), hip, L);
        let level = max(0.9 * saturate(fig.reach), 0.25 * fig.guard);
        tip_dir = normalize(mix(vec3f(0, 1, 0.04), normalize(vec3f(0.04, 1.45, 0.5 * fig.range + 0.5) - hand), level));
        tip = hand + tip_dir * 1.75;
        (*P)[4] = crowd_cap(hand - tip_dir * 0.95, tip, 0.017, MAT_WOOD);
    } else if fig.kind == 2u {
        hand = crowd_bend(vec3f(0.30, 1.38, 0.32), hip, L);
        (*P)[4] = crowd_cap(hand + vec3f(0, -0.45, 0), hand + vec3f(0, 0.48, 0), 0.016, MAT_WOOD);
    } else if fig.kind == 3u {
        hand = crowd_bend(vec3f(0.27, 1.25, 0.05), hip, L);
        (*P)[4] = crowd_cap(vec3f(0.27, 0.05, 0.05), vec3f(0.27, 3.55, 0.05), 0.022, MAT_WOOD);
    } else {
        (*P)[4] = crowd_slab(hand + arm.dir * 0.10, tip, edge * 0.026, 0.006, MAT_BLADE);
    }
    let shield = crowd_bend(vec3f(-0.30, 1.14 + 0.24 * fig.guard, 0.19 + 0.10 * fig.guard), hip, L);
    var off_hand = shield;
    if fig.kind == 3u {
        let sway = 0.12 * sin(2.1 * crowd_time() + 30.0 * fig.seed);
        (*P)[5] = crowd_slab(vec3f(0.27, 3.45, 0.05), vec3f(0.27, 2.20, 0.05 + sway), vec3f(0.27, 0, 0), 0.012, MAT_BANNER);
    } else if fig.kind == 2u {
        (*P)[5] = crowd_cap(crowd_bend(vec3f(-0.12, 1.55, -0.16), hip, L), crowd_bend(vec3f(0.10, 1.05, -0.18), hip, L), 0.06, MAT_WOOD);
    } else {
        (*P)[5] = crowd_slab(shield + vec3f(0, 0.44, 0), shield - vec3f(0, 0.50, 0), vec3f(0.21, 0, -0.04), 0.022, MAT_SHIELD);
    }
    if far { return 6u; }
    if torch { off_hand = CROWD_TORCH_AT - vec3f(0, 0.45, 0); }
    (*P)[6] = crowd_cap(knee_l, foot_l, 0.07, MAT_PLATE);
    (*P)[7] = crowd_cap(knee_r, foot_r, 0.07, MAT_PLATE);
    (*P)[8] = crowd_cap(sh, hand, 0.055, MAT_PLATE);
    (*P)[9] = crowd_cap(shl, off_hand, 0.055, MAT_PLATE);
    (*P)[10] = crowd_ball(sh, 0.095, MAT_PLATE);
    (*P)[11] = crowd_ball(shl, 0.095, MAT_PLATE);
    (*P)[12] = crowd_slab(vec3f(0, 0.99, 0), vec3f(0, 0.60, 0.03 * fig.stride), vec3f(0.185, 0, 0), 0.10, MAT_CLOTH);
    if torch { (*P)[13] = crowd_ball(CROWD_TORCH_AT, 0.10, MAT_FLAME); }
    else { (*P)[13] = crowd_slab(crowd_bend(vec3f(0, 1.80, -0.09), hip, L), crowd_bend(vec3f(0, 1.87, 0.10), hip, L), vec3f(0.012, 0, 0), 0.035, MAT_TRIM); }
    if fig.tier == 2u { return 14u; }
    if fig.kind == 0u { (*P)[14] = crowd_cap(hand + arm.dir * 0.10 - edge * 0.11, hand + arm.dir * 0.10 + edge * 0.11, 0.014, MAT_BLADE); }
    else { (*P)[14] = crowd_cap(tip, tip + tip_dir * 0.22, 0.028, MAT_BLADE); }
    (*P)[15] = crowd_slab(crowd_bend(vec3f(-0.075, 1.705, 0.118), hip, L), crowd_bend(vec3f(0.075, 1.705, 0.118), hip, L), vec3f(0, 0.013, 0), 0.012, MAT_DARK);
    (*P)[16] = crowd_slab(vec3f(-0.205, 1.0, 0), vec3f(0.205, 1.0, 0), vec3f(0, 0.035, 0), 0.135, MAT_WOOD);
    (*P)[17] = crowd_cap(crowd_bend(vec3f(0, 1.50, 0), hip, L), crowd_bend(vec3f(0, 1.60, 0), hip, L), 0.075, MAT_PLATE);
    (*P)[18] = crowd_cap(foot_l, foot_l + vec3f(0, -0.02, 0.15), 0.07, MAT_PLATE);
    (*P)[19] = crowd_cap(foot_r, foot_r + vec3f(0, -0.02, 0.15), 0.07, MAT_PLATE);
    (*P)[20] = crowd_ball(hand, 0.062, MAT_PLATE);
    (*P)[21] = crowd_slab(crowd_bend(vec3f(0, 1.44, 0.128), hip, L), crowd_bend(vec3f(0, 1.05, 0.128), hip, L), vec3f(0.032, 0, 0), 0.006, MAT_TRIM);
    (*P)[22] = crowd_slab(crowd_bend(vec3f(-0.13, 1.30, 0.128), hip, L), crowd_bend(vec3f(0.13, 1.30, 0.128), hip, L), vec3f(0, 0.032, 0), 0.006, MAT_TRIM);
    if torch { (*P)[23] = crowd_cap(CROWD_TORCH_AT - vec3f(0, 0.5, 0), CROWD_TORCH_AT - vec3f(0, 0.08, 0), 0.02, MAT_WOOD); }
    else { (*P)[23] = crowd_ball(off_hand, 0.06, MAT_PLATE); }
    return 24u;
}

fn crowd_rig_vanguard(fig: CrowdFig, P: ptr<function, array<CrowdPrim, 24>>) -> u32 {
    let hip = 0.80; let L = 0.40 + fig.lean;
    let torch = (fig.flags & CROWD_TORCH) != 0u;
    (*P)[0] = crowd_cap(crowd_bend(vec3f(0, 0.90, -0.02), hip, L), crowd_bend(vec3f(0, 1.28, 0), hip, L), 0.27, MAT_HIDE);
    let head = crowd_bend(vec3f(0, 1.50, 0.13), hip, L);
    (*P)[1] = crowd_ball(head, 0.14, MAT_SKIN);
    let foot_l = vec3f(-0.25, 0.10, 0.04 + 0.30 * fig.stride);
    let foot_r = vec3f(0.25, 0.10, 0.04 - 0.30 * fig.stride);
    let knee_l = vec3f(-0.27, 0.44, 0.20 + 0.5 * foot_l.z);
    let knee_r = vec3f(0.27, 0.44, 0.20 + 0.5 * foot_r.z);
    let far = fig.tier == 3u;
    (*P)[2] = crowd_cap(vec3f(-0.17, 0.80, 0), select(knee_l, foot_l, far), 0.105, MAT_HIDE);
    (*P)[3] = crowd_cap(vec3f(0.17, 0.80, 0), select(knee_r, foot_r, far), 0.105, MAT_HIDE);
    let sh = crowd_bend(vec3f(0.33, 1.30, 0.02), hip, L);
    let shl = crowd_bend(vec3f(-0.33, 1.30, 0.02), hip, L);
    let arm = crowd_arm(sh, vec3f(0.10, -0.38, 0.22), vec3f(0.12, 0.40, -0.35), fig);
    var hand = arm.hand;
    let edge = normalize(cross(vec3f(1, 0, 0), arm.dir) + vec3f(0, 1e-4, 0));
    if fig.kind == 1u {
        // Pike: carried leaning forward, lowered at the foe when engaged.
        hand = crowd_bend(vec3f(0.30, 1.05, 0.20), hip, L);
        let level = 0.8 * saturate(fig.reach);
        let dir = normalize(mix(vec3f(0, 0.82, 0.57), normalize(vec3f(0.04, 1.45, 0.5 * fig.range + 0.6) - hand), level));
        (*P)[4] = crowd_cap(hand - dir * 1.0, hand + dir * 1.9, 0.02, MAT_WOOD);
    } else {
        (*P)[4] = crowd_slab(hand + arm.dir * 0.14, hand + arm.dir * 0.80, edge * 0.085, 0.012, MAT_BLADE);
    }
    let pauldron = crowd_bend(vec3f(-0.36, 1.36, 0), hip, L);
    if fig.kind == 3u {
        let c = crowd_bend(vec3f(-0.40, 1.02 + 0.22 * fig.guard, 0.26), hip, L);
        (*P)[5] = crowd_slab(c + vec3f(0, 0.40, 0), c - vec3f(0, 0.40, 0), vec3f(0.40, 0, -0.06), 0.03, MAT_SHIELD);
    } else {
        (*P)[5] = crowd_ball(pauldron, 0.19, MAT_PLATE);
    }
    if far { return 6u; }
    var off_hand = crowd_bend(vec3f(-0.44, 0.78, 0.30), hip, L);
    if torch { off_hand = CROWD_TORCH_AT - vec3f(0, 0.45, 0); }
    (*P)[6] = crowd_cap(knee_l, foot_l, 0.09, MAT_HIDE);
    (*P)[7] = crowd_cap(knee_r, foot_r, 0.09, MAT_HIDE);
    (*P)[8] = crowd_cap(sh, hand, 0.08, MAT_SKIN);
    (*P)[9] = crowd_cap(shl, off_hand, 0.08, MAT_SKIN);
    (*P)[10] = crowd_cap(pauldron + vec3f(-0.04, 0.14, 0), pauldron + vec3f(-0.20, 0.50, -0.05), 0.034, MAT_PLATE);
    (*P)[11] = crowd_cap(pauldron + vec3f(-0.12, 0.06, 0.05), pauldron + vec3f(-0.42, 0.24, 0.10), 0.03, MAT_PLATE);
    (*P)[12] = crowd_slab(vec3f(0, 0.80, 0.10), vec3f(0, 0.40, 0.13), vec3f(0.17, 0, 0), 0.035, MAT_HIDE);
    if torch { (*P)[13] = crowd_ball(CROWD_TORCH_AT, 0.10, MAT_FLAME); }
    else { (*P)[13] = crowd_ball(sh + vec3f(0.02, 0.05, 0), 0.12, MAT_PLATE); }
    if fig.tier == 2u { return 14u; }
    (*P)[14] = crowd_ball(head + vec3f(0, -0.10, 0.07), 0.105, MAT_SKIN);
    (*P)[15] = crowd_ball(head + vec3f(0, 0.045, -0.025), 0.142, MAT_PLATE);
    (*P)[16] = crowd_cap(head + vec3f(0, 0.14, -0.03), head + vec3f(-0.05, 0.34, -0.12), 0.026, MAT_PLATE);
    (*P)[17] = crowd_ball(crowd_bend(vec3f(0, 0.98, 0.10), hip, L), 0.25, MAT_HIDE);
    (*P)[18] = crowd_cap(foot_l, foot_l + vec3f(0, -0.02, 0.18), 0.085, MAT_PLATE);
    (*P)[19] = crowd_cap(foot_r, foot_r + vec3f(0, -0.02, 0.18), 0.085, MAT_PLATE);
    (*P)[20] = crowd_ball(hand, 0.085, MAT_SKIN);
    (*P)[21] = crowd_slab(vec3f(-0.26, 0.86, 0.02), vec3f(0.26, 0.86, 0.02), vec3f(0, 0.05, 0), 0.23, MAT_WOOD);
    if fig.kind == 2u {
        let d2 = normalize(vec3f(-0.2, 0.3, 0.9));
        (*P)[22] = crowd_slab(off_hand + d2 * 0.10, off_hand + d2 * 0.70, normalize(cross(vec3f(1, 0, 0), d2)) * 0.08, 0.012, MAT_BLADE);
    } else {
        (*P)[22] = crowd_cap(knee_r, knee_r + vec3f(0.03, 0.02, 0.16), 0.03, MAT_PLATE);
    }
    if torch { (*P)[23] = crowd_cap(CROWD_TORCH_AT - vec3f(0, 0.5, 0), CROWD_TORCH_AT - vec3f(0, 0.08, 0), 0.02, MAT_WOOD); }
    else { (*P)[23] = crowd_ball(off_hand, 0.085, MAT_SKIN); }
    return 24u;
}

// Tip the whole rig onto its back about the heels.
fn crowd_topple(p: vec3f, fall: f32) -> vec3f {
    let s = sin(1.45 * fall); let c = cos(1.45 * fall);
    return vec3f(p.x, p.y * c + p.z * s + 0.14 * fall, p.z * c - p.y * s);
}
fn crowd_topple_dir(p: vec3f, fall: f32) -> vec3f {
    let s = sin(1.45 * fall); let c = cos(1.45 * fall);
    return vec3f(p.x, p.y * c + p.z * s, p.z * c - p.y * s);
}

fn crowd_rig(fig: CrowdFig, P: ptr<function, array<CrowdPrim, 24>>) -> u32 {
    var n = 0u;
    if fig.faction == CROWD_CITADEL { n = crowd_rig_citadel(fig, P); } else { n = crowd_rig_vanguard(fig, P); }
    if fig.fall > 0.001 {
        for (var i = 0u; i < n; i++) {
            (*P)[i].a = crowd_topple((*P)[i].a, fig.fall);
            (*P)[i].b = crowd_topple((*P)[i].b, fig.fall);
            (*P)[i].side = crowd_topple_dir((*P)[i].side, fig.fall);
        }
    }
    return n;
}

fn crowd_ray_sphere(ro: vec3f, rd: vec3f, c: vec3f, r: f32) -> f32 {
    let oc = ro - c; let b = dot(oc, rd); let h = b * b - dot(oc, oc) + r * r;
    if h < 0.0 { return -1.0; }
    return -b - sqrt(h);
}
fn crowd_ray_capsule(ro: vec3f, rd: vec3f, pa: vec3f, pb: vec3f, r: f32) -> f32 {
    let ba = pb - pa; let oa = ro - pa;
    let baba = dot(ba, ba); let bard = dot(ba, rd); let baoa = dot(ba, oa);
    let rdoa = dot(rd, oa); let oaoa = dot(oa, oa);
    let a = baba - bard * bard;
    let b = baba * rdoa - baoa * bard;
    let c = baba * oaoa - baoa * baoa - r * r * baba;
    let h = b * b - a * c;
    // A ray along the axis has a = 0 and can only meet the end caps.
    if h >= 0.0 && a > 1e-7 {
        let t = (-b - sqrt(h)) / a;
        let y = baoa + t * bard;
        if y > 0.0 && y < baba { return t; }
    }
    // Off the cylinder's span the nearer end sphere is the surface.
    let ta = crowd_ray_sphere(ro, rd, pa, r);
    let tb = crowd_ray_sphere(ro, rd, pb, r);
    if ta > 0.0 && (tb <= 0.0 || ta < tb) { return ta; }
    return tb;
}
struct CrowdBox { c: vec3f, u: vec3f, s: vec3f, w: vec3f, half: vec3f }
fn crowd_box(p: CrowdPrim, min_r: f32) -> CrowdBox {
    let ax = p.b - p.a;
    let len = max(length(ax), 1e-5);
    let u = ax / len;
    let side_len = max(length(p.side), 1e-5);
    let s = normalize(p.side - u * dot(p.side, u) + vec3f(1e-6, 0, 0));
    return CrowdBox(0.5 * (p.a + p.b), u, s, cross(u, s), vec3f(0.5 * len, max(side_len, min_r), max(p.r, min_r)));
}
fn crowd_ray_box(ro: vec3f, rd: vec3f, bx: CrowdBox) -> f32 {
    let oc = ro - bx.c;
    let o = vec3f(dot(oc, bx.u), dot(oc, bx.s), dot(oc, bx.w));
    var d = vec3f(dot(rd, bx.u), dot(rd, bx.s), dot(rd, bx.w));
    d = select(d, vec3f(1e-6), abs(d) < vec3f(1e-6));
    let m = 1.0 / d;
    let k = abs(m) * bx.half;
    let t1 = -m * o - k;
    let t2 = -m * o + k;
    let tn = max(max(t1.x, t1.y), t1.z);
    let tf = min(min(t2.x, t2.y), t2.z);
    if tn > tf || tf < 0.0 { return -1.0; }
    return tn;
}
fn crowd_hit(p: CrowdPrim, ro: vec3f, rd: vec3f, min_r: f32) -> f32 {
    if p.shape == 1u { return crowd_ray_box(ro, rd, crowd_box(p, min_r)); }
    if p.shape == 2u { return crowd_ray_sphere(ro, rd, p.a, max(p.r, min_r)); }
    return crowd_ray_capsule(ro, rd, p.a, p.b, max(p.r, min_r));
}
fn crowd_normal(p: CrowdPrim, q: vec3f, min_r: f32) -> vec3f {
    if p.shape == 1u {
        let bx = crowd_box(p, min_r);
        let d = q - bx.c;
        let l = vec3f(dot(d, bx.u), dot(d, bx.s), dot(d, bx.w)) / bx.half;
        let m = abs(l);
        if m.x > m.y && m.x > m.z { return bx.u * sign(l.x); }
        if m.y > m.z { return bx.s * sign(l.y); }
        return bx.w * sign(l.z);
    }
    let ba = p.b - p.a;
    let h = clamp(dot(q - p.a, ba) / max(dot(ba, ba), 1e-8), 0.0, 1.0);
    return normalize(q - p.a - ba * h);
}

struct CrowdVary {
    @builtin(position) clip: vec4f,
    @location(0) ray: vec3f,
    @location(1) @interpolate(flat) eye_min: vec4f,
    @location(2) @interpolate(flat) pos_yaw: vec4f,
    @location(3) @interpolate(flat) pose_a: vec4f,
    @location(4) @interpolate(flat) pose_b: vec4f,
    @location(5) @interpolate(flat) bits: vec4u,
    @location(6) @interpolate(flat) fwd: vec4f,
}
fn crowd_no_vertex() -> CrowdVary {
    return CrowdVary(vec4f(2, 2, 2, 1), vec3f(0), vec4f(0), vec4f(0), vec4f(0), vec4f(0), vec4u(0), vec4f(0));
}

@vertex fn crowd_vs(@builtin(vertex_index) vi: u32) -> CrowdVary {
    let slot = SLOT_BASE + vi / 6u;
    let tier = u32(slot >= CROWD_T0_CAP) + u32(slot >= CROWD_T0_CAP + CROWD_T1_CAP) + u32(slot >= CROWD_NEAR_SLOTS);
    let args = CrowdDrawArgs[tier];
    let cap = array(CROWD_T0_CAP, CROWD_T1_CAP, CROWD_T2_CAP, AGENTS)[tier];
    if slot - args.first_slot >= min(args.count, cap) { return crowd_no_vertex(); }
    let visible = CrowdVisible[slot];
    let blob = (visible & CROWD_BLOB) != 0u;
    let a = AgentsB[visible & ~CROWD_BLOB];
    let V = crowd_view();
    let pos = a.pos_yaw.xyz;
    let z_mid = max(dot(pos + vec3f(0, 1, 0) - V.eye, V.fwd), V.near);
    let fig = crowd_fig(a, tier, crowd_pixel_m(V, z_mid) * select(0.35, 0.6, tier == 3u));

    // Local bounds of the rig for this kind and pose.
    var lo = vec3f(-0.9, -0.15, -0.85);
    var hi = vec3f(0.9, 2.3, 1.5);
    if fig.kind == 1u { hi = vec3f(0.9, 3.0, 2.25); }
    if fig.kind == 3u && fig.faction == CROWD_CITADEL { hi.y = 3.7; }
    if tier == 3u { lo = vec3f(-0.8, -0.1, -0.5); hi.x = 0.8; }
    if blob { lo = vec3f(-0.42, -0.05, -0.42); hi = vec3f(0.42, 2.0, 0.7); }
    if fig.fall > 0.001 { lo.z = -hi.y - 0.3; }
    var ndc_lo = vec2f(1e9);
    var ndc_hi = vec2f(-1e9);
    var z_far = -1e9;
    for (var k = 0u; k < 8u; k++) {
        let corner = vec3f(select(lo.x, hi.x, (k & 1u) != 0u), select(lo.y, hi.y, (k & 2u) != 0u), select(lo.z, hi.z, (k & 4u) != 0u));
        let clip = crowd_clip(V, pos + crowd_rot_y(corner, a.pos_yaw.w));
        let ndc = clip.xy / max(clip.w, V.near);
        ndc_lo = min(ndc_lo, ndc); ndc_hi = max(ndc_hi, ndc); z_far = max(z_far, clip.w);
    }
    if z_far < V.near { return crowd_no_vertex(); }
    let pad = 3.0 / vec2f(frame.size.xy) + fig.min_r / (z_mid * V.tan_y);
    ndc_lo = clamp(ndc_lo - pad, vec2f(-1), vec2f(1));
    ndc_hi = clamp(ndc_hi + pad, vec2f(-1), vec2f(1));
    let uv = array(vec2f(0, 0), vec2f(1, 0), vec2f(0, 1), vec2f(0, 1), vec2f(1, 0), vec2f(1, 1))[vi % 6u];
    let ndc = mix(ndc_lo, ndc_hi, uv);
    return CrowdVary(vec4f(ndc, 0.5, 1.0), crowd_ray_ndc(V, ndc), vec4f(V.eye, fig.min_r), a.pos_yaw,
        vec4f(fig.stride, fig.reach, fig.guard, fig.lean), vec4f(fig.fall, fig.range, fig.seed, 0.0),
        vec4u(fig.faction | (fig.kind << 8u) | (tier << 16u) | (u32(blob) << 24u), fig.state, fig.flags, a.sf.w), vec4f(V.fwd, 0.0));
}

struct CrowdFrag { @location(0) color: vec4f, @builtin(frag_depth) depth: f32 }

@fragment fn crowd_fs(v: CrowdVary) -> CrowdFrag {
    let tier = (v.bits.x >> 16u) & 0xffu;
    let blob = (v.bits.x >> 24u) != 0u;
    let fig = CrowdFig(v.bits.x & 0xffu, (v.bits.x >> 8u) & 0xffu, v.bits.z, v.bits.y, tier,
        v.pose_a.x, v.pose_a.y, v.pose_a.z, v.pose_a.w, v.pose_b.x, v.pose_b.y, v.pose_b.z, v.eye_min.w);
    let rd = normalize(v.ray);
    let yaw = v.pos_yaw.w;
    let ro_l = crowd_rot_y(v.eye_min.xyz - v.pos_yaw.xyz, -yaw);
    let rd_l = crowd_rot_y(rd, -yaw);
    let citadel = fig.faction == CROWD_CITADEL;
    var best = 1e9;
    var nl = vec3f(0, 1, 0);
    var mat = MAT_BLOB;
    if blob {
        // Upright for the citadel, hunched for the vanguard.
        let body = crowd_cap(vec3f(0, 0.34, 0), select(vec3f(0, 1.50, 0.26), vec3f(0, 1.55, 0.05), citadel),
                             select(0.33, 0.27, citadel), MAT_BLOB);
        let t = crowd_hit(body, ro_l, rd_l, fig.min_r);
        if t > 0.0 { best = t; nl = crowd_normal(body, ro_l + rd_l * t, fig.min_r); }
    } else {
        var prims: array<CrowdPrim, 24>;
        let n = crowd_rig(fig, &prims);
        var which = 0u;
        for (var i = 0u; i < n; i++) {
            let t = crowd_hit(prims[i], ro_l, rd_l, fig.min_r);
            if t > 0.0 && t < best { best = t; which = i; }
        }
        if best < 1e8 { mat = prims[which].mat; nl = crowd_normal(prims[which], ro_l + rd_l * best, fig.min_r); }
    }
    if best > 1e8 { discard; }
    let q = ro_l + rd_l * best;

    // Faction palettes. The citadel reads pale and the vanguard dark at any size.
    var albedo = vec3f(0.3);
    var rough = 0.6;
    var metal = 0.0;
    var emissive = vec3f(0);
    if mat == MAT_PLATE {
        albedo = select(vec3f(0.035, 0.035, 0.04), vec3f(0.56, 0.58, 0.60), citadel);
        rough = select(0.5, 0.32, citadel); metal = select(0.8, 0.6, citadel);
    } else if mat == MAT_CLOTH {
        albedo = vec3f(0.70, 0.66, 0.56);
        if q.y < 0.70 { albedo = vec3f(0.02, 0.10, 0.55); }
        rough = 0.85;
    } else if mat == MAT_SKIN {
        albedo = vec3f(0.10, 0.12, 0.08); rough = 0.6;
    } else if mat == MAT_BLADE {
        albedo = select(vec3f(0.10, 0.10, 0.11), vec3f(0.62, 0.64, 0.67), citadel);
        rough = 0.22; metal = 1.0;
    } else if mat == MAT_SHIELD {
        albedo = select(vec3f(0.06, 0.045, 0.03), vec3f(0.68, 0.64, 0.55), citadel);
        if citadel && abs(q.y - 1.2) < 0.09 { albedo = vec3f(0.02, 0.10, 0.55); }
        rough = 0.6;
    } else if mat == MAT_FLAME {
        let flicker = 0.75 + 0.25 * sin(17.0 * crowd_time() + 40.0 * fig.seed);
        emissive = vec3f(28.0, 10.0, 1.6) * flicker; albedo = vec3f(0);
    } else if mat == MAT_WOOD {
        albedo = vec3f(0.10, 0.07, 0.04); rough = 0.8;
    } else if mat == MAT_BANNER || mat == MAT_TRIM {
        albedo = vec3f(0.02, 0.10, 0.55); rough = 0.8;
    } else if mat == MAT_DARK {
        albedo = vec3f(0.005); rough = 0.9;
    } else if mat == MAT_BLOB {
        // The area-weighted mean of each faction's rig.
        albedo = select(vec3f(0.045, 0.040, 0.040), vec3f(0.56, 0.55, 0.52), citadel); rough = 0.7;
    } else {
        albedo = vec3f(0.06, 0.045, 0.035); rough = 0.8;
    }
    if !citadel && (mat == MAT_SKIN || mat == MAT_HIDE || mat == MAT_PLATE) {
        // Rust-ochre warpaint in diagonal bands.
        let band = smoothstep(0.72, 0.86, sin(23.0 * q.y + 9.0 * q.x + 40.0 * fig.seed));
        albedo = mix(albedo, vec3f(0.50, 0.24, 0.07), band * smoothstep(0.7, 1.0, q.y));
    }
    if tier <= 1u {
        // Hammered, rain-beaded plate and woven cloth on the two closest tiers.
        let grain = crowd_noise3(q * 46.0 + 13.0 * fig.seed);
        if metal > 0.0 { rough *= 0.6 + 0.8 * grain; nl = normalize(nl + 0.10 * (vec3f(grain, crowd_noise3(q * 46.0 + 7.1), crowd_noise3(q * 46.0 + 3.7)) - 0.5)); }
        else { albedo *= 0.82 + 0.36 * grain; }
    }
    // Mud climbs the legs.
    albedo = mix(albedo, vec3f(0.05, 0.04, 0.03), 0.8 * (1.0 - smoothstep(0.05, 0.55, q.y)));

    let p = v.eye_min.xyz + rd * best;
    let s = CrowdSurface(p, crowd_rot_y(nl, yaw), -rd, albedo, rough, metal, emissive,
        mix(0.45, 1.0, saturate(q.y / 1.5)), f32(v.bits.w & 0xffu) / 255.0,
        // Heads and raised weapons catch the blast over the ranks in front.
        mix(f32((v.bits.w >> 8u) & 0xffu) / 255.0, 1.0, smoothstep(1.2, 1.7, q.y)), tier);
    let z = dot(p - v.eye_min.xyz, v.fwd.xyz);
    return CrowdFrag(vec4f(crowd_lit(s), 1.0), (z - CROWD_NEAR) * CROWD_FAR / ((CROWD_FAR - CROWD_NEAR) * z));
}

struct DebrisVary {
    @builtin(position) clip: vec4f,
    @location(0) world: vec3f,
    @location(1) @interpolate(flat) heat_seed: vec2f,
}

// Each chunk is its lattice cell with jittered corners. Neighbours share the
// jitter of a common corner, so the section is watertight until it flies.
@vertex fn debris_vs(@builtin(vertex_index) vi: u32) -> DebrisVary {
    let i = vi / 36u;
    let chunk = WallChunks[i];
    if i >= CHUNKS || chunk.half_heat.x <= 0.0 { return DebrisVary(vec4f(2, 2, 2, 1), vec3f(0), vec2f(0)); }
    let F = crowd_field();
    let dims = F.rubble_dims;
    let lattice = vec3u(i % dims.x, (i / dims.x) % dims.y, i / (dims.x * dims.y));
    let size = (F.rubble_max - F.rubble_min) / vec3f(dims);
    let face = (vi % 36u) / 6u;
    let quad = array(vec2u(0, 0), vec2u(1, 0), vec2u(0, 1), vec2u(0, 1), vec2u(1, 0), vec2u(1, 1))[vi % 6u];
    let end = face & 1u;
    var bit = vec3u(end, quad.x, quad.y);
    if face / 2u == 1u { bit = vec3u(quad.x, end, quad.y); }
    if face / 2u == 2u { bit = vec3u(quad.x, quad.y, end); }
    let node = lattice + bit;
    let key = node.x + 131u * node.y + 17161u * node.z;
    var jitter = (vec3f(crowd_rand(key, 61u), crowd_rand(key, 62u), crowd_rand(key, 63u)) - 0.5) * 0.56;
    // Corners on the section's faces stay flush with the wall.
    jitter = select(jitter, vec3f(0), (node == vec3u(0)) | (node == dims));
    let rest_corner = F.rubble_min + (vec3f(node) + jitter) * size;
    let shrink = chunk.half_heat.xyz / (0.5 * size);
    let world = chunk.center_size.xyz + crowd_quat_rot(chunk.quat, (rest_corner - chunk.rest_seed.xyz) * shrink);
    return DebrisVary(crowd_clip(crowd_view(), world), world, vec2f(chunk.half_heat.w, chunk.rest_seed.w));
}

@fragment fn debris_fs(v: DebrisVary) -> @location(0) vec4f {
    let V = crowd_view();
    let view = normalize(V.eye - v.world);
    var n = normalize(cross(dpdx(v.world), dpdy(v.world)));
    if dot(n, view) < 0.0 { n = -n; }
    let tone = 0.7 + 0.6 * crowd_noise3(v.world * 1.7 + 31.0 * v.heat_seed.y);
    let glow = v.heat_seed.x * (0.4 + 0.6 * crowd_noise3(v.world * 0.9));
    let s = CrowdSurface(v.world, n, view, vec3f(0.20, 0.19, 0.18) * tone, 0.75, 0.0,
        vec3f(9.0, 2.6, 0.4) * glow, 1.0, 0.0, 1.0, 1u);
    return vec4f(crowd_lit(s), 1.0);
}
