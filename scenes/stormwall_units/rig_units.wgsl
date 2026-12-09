// SPDX-License-Identifier: Apache-2.0
// Eight unit archetypes for stdlib/crowd, faction * 4 + kind:
//   citadel   0 sword and kite shield  1 spear  2 archer     3 bannerman
//   vanguard  0 cleaver                1 pike   2 berserker  3 shield-brute
// The `rig` fragment of crowd_draw and mesh_crowd (contract in stdlib/crowd/crowd_rig.wgsl).
// The factions separate by value first and shape second: the citadel pale,
// upright and rectangular; the vanguard dark, hunched and diagonal under one
// oversized spiked pauldron. Each tier is a prefix of the next: primitives 0..5
// carry the silhouette, 6..13 the limbs and the kind's second part, 14..23 detail.
// scenes/stormwall_units/silhouette_twin.py is a line-for-line numpy port and
// asserts the value ratio, the aspect ratios, the counts, the draw bounds, the
// torch and the impostor frame. Change the two together.

// A direction turned with the upper body by crowd_bend.
fn unit_tilt(v: vec3f, lean: f32) -> vec3f {
    let s = sin(lean); let c = cos(lean);
    return vec3f(v.x, v.y * c - v.z * s, v.y * s + v.z * c);
}

fn unit_rig_citadel(fig: CrowdFig, P: ptr<function, array<CrowdPrim, 24>>) -> u32 {
    let hip = 0.95; let L = fig.lean;
    let torch = (fig.flags & CROWD_TORCH) != 0u;
    let far = fig.tier == 3u;
    let k = fig.kind;
    // A falling man stops walking: his feet would otherwise swing through the ground.
    let stride = fig.stride * (1.0 - fig.fall);
    (*P)[0] = crowd_slab(crowd_bend(vec3f(0, 0.97, 0), hip, L), crowd_bend(vec3f(0, 1.50, 0), hip, L), vec3f(0.20, 0, 0), 0.13, MAT_PLATE);
    (*P)[1] = crowd_cap(crowd_bend(vec3f(0, 1.63, 0.01), hip, L), crowd_bend(vec3f(0, 1.75, 0.01), hip, L), 0.118, MAT_PLATE);
    let foot_l = vec3f(-0.12, 0.09, 0.28 * stride);
    let foot_r = vec3f(0.12, 0.09, -0.28 * stride);
    let knee_l = vec3f(-0.115, 0.50, 0.5 * foot_l.z + 0.08);
    let knee_r = vec3f(0.115, 0.50, 0.5 * foot_r.z + 0.08);
    (*P)[2] = crowd_cap(vec3f(-0.11, 0.93, 0), select(knee_l, foot_l, far), 0.088, MAT_PLATE);
    (*P)[3] = crowd_cap(vec3f(0.11, 0.93, 0), select(knee_r, foot_r, far), 0.088, MAT_PLATE);
    let sh = crowd_bend(vec3f(0.27, 1.45, 0), hip, L);
    let shl = crowd_bend(vec3f(-0.27, 1.45, 0), hip, L);
    var hand = vec3f(0);
    var off = vec3f(0);
    var detail_a: CrowdPrim;
    var detail_b: CrowdPrim;
    if k == 0u {
        // Sword and kite shield: a vertical blade beside a tall pale shield.
        let arm = crowd_arm(sh, vec3f(0.06, -0.27, 0.24), vec3f(0.10, 0.28, -0.30), fig);
        hand = arm.hand;
        let d = arm.dir;
        let edge = normalize(cross(vec3f(1, 0, 0), d) + vec3f(0, 1e-4, 0));
        (*P)[4] = crowd_slab(hand + d * 0.10, hand + d * 0.97, edge * 0.028, 0.007, MAT_BLADE);
        let c = crowd_bend(vec3f(-0.27, 1.10 + 0.24 * fig.guard, 0.20 + 0.10 * fig.guard), hip, L);
        (*P)[5] = crowd_slab(c + vec3f(0, 0.46, 0), c - vec3f(0, 0.40, 0), vec3f(0.20, 0, 0), 0.024, MAT_SHIELD);
        off = c - vec3f(0, 0, 0.06);
        detail_a = crowd_cap(hand + d * 0.10 - edge * 0.12, hand + d * 0.10 + edge * 0.12, 0.016, MAT_BLADE);
        // The kite's point: a square turned 45 degrees under the shield.
        let tip = c - vec3f(0, 0.40, 0);
        detail_b = crowd_slab(tip - vec3f(0.1, 0.1, 0), tip + vec3f(0.1, 0.1, 0), vec3f(-0.1, 0.1, 0), 0.024, MAT_SHIELD);
    } else if k == 1u {
        // Spear: a 1.95 m shaft, upright at rest and levelled at the foe as he
        // reaches. The hand draws back and slides up the shaft as it levels, so
        // the butt stays inside crowd_draw's far box and the head inside the
        // impostor frame.
        let level = max(0.9 * saturate(fig.reach), 0.25 * fig.guard);
        hand = crowd_bend(vec3f(0.27, 1.12, 0.12 - 0.08 * level), hip, L);
        let aim = normalize(vec3f(0.04, 1.45, 0.5 * fig.range + 0.5) - hand);
        let d = normalize(mix(vec3f(0, 1, 0.04), aim, level));
        let grip = 0.95 - 0.50 * level;
        let top = hand + d * (1.95 - grip);
        (*P)[4] = crowd_cap(hand - d * grip, top, 0.019, MAT_WOOD);
        let c = crowd_bend(vec3f(-0.29, 1.12 + 0.22 * fig.guard, 0.17 + 0.10 * fig.guard), hip, L);
        (*P)[5] = crowd_slab(c + vec3f(0, 0.30, 0), c - vec3f(0, 0.30, 0), vec3f(0.15, 0, 0), 0.022, MAT_SHIELD);
        off = c - vec3f(0, 0, 0.06);
        let leaf = normalize(cross(d, vec3f(0, 0, 1)) + vec3f(1e-3, 0, 0));
        detail_a = crowd_slab(top, top + d * 0.22, leaf * 0.035, 0.008, MAT_BLADE);
        detail_b = crowd_cap(top - leaf * 0.06, top + leaf * 0.06, 0.012, MAT_PLATE);
    } else if k == 2u {
        // Archer: a bow held at the left side, drawn to the cheek at full reach.
        let pull = saturate(fig.reach);
        let bow = mix(crowd_bend(vec3f(-0.33, 1.22, 0.16), hip, L), crowd_bend(vec3f(-0.10, 1.46, 0.62), hip, L), pull);
        hand = mix(crowd_bend(vec3f(0.25, 1.10, 0.18), hip, L), crowd_bend(vec3f(-0.02, 1.56, 0.06), hip, L), pull);
        let top = bow + vec3f(0, 0.64, 0);
        let bottom = bow - vec3f(0, 0.62, 0);
        (*P)[4] = crowd_cap(bottom, top, 0.02, MAT_WOOD);
        // Kettle hat: a flat square brim.
        (*P)[5] = crowd_slab(crowd_bend(vec3f(-0.20, 1.765, 0.01), hip, L), crowd_bend(vec3f(0.20, 1.765, 0.01), hip, L),
            unit_tilt(vec3f(0, 0, 0.20), L), 0.012, MAT_PLATE);
        off = bow;
        let nock = mix(bow - vec3f(0, 0, 0.10), hand, pull);
        detail_a = crowd_cap(top, nock, 0.006, MAT_CLOTH);
        detail_b = crowd_cap(nock, bottom, 0.006, MAT_CLOTH);
    } else {
        // Bannerman: a pole taller than any spear with a hanging standard.
        hand = vec3f(0.27, 1.25, 0.05);
        let sway = 0.10 * sin(2.1 * crowd_time() + 30.0 * fig.seed);
        (*P)[4] = crowd_cap(vec3f(0.27, 0.05, 0.05), vec3f(0.27, 3.50, 0.05), 0.024, MAT_WOOD);
        (*P)[5] = crowd_slab(vec3f(0.27, 3.40, 0.05), vec3f(0.27, 2.12, 0.05 + sway), vec3f(0.28, 0, 0), 0.012, MAT_BANNER);
        off = crowd_bend(vec3f(-0.26, 1.0, 0.10), hip, L);
        detail_a = crowd_cap(vec3f(-0.03, 3.42, 0.05), vec3f(0.57, 3.42, 0.05), 0.018, MAT_WOOD);
        detail_b = crowd_ball(vec3f(0.27, 3.555, 0.05), 0.045, MAT_TRIM);
    }
    if far { return 6u; }
    if torch { off = CROWD_TORCH_AT - vec3f(0, 0.45, 0); }
    (*P)[6] = crowd_cap(knee_l, foot_l, 0.072, MAT_PLATE);
    (*P)[7] = crowd_cap(knee_r, foot_r, 0.072, MAT_PLATE);
    (*P)[8] = crowd_cap(sh, hand, 0.056, MAT_PLATE);
    (*P)[9] = crowd_cap(shl, off, 0.056, MAT_PLATE);
    // Square pauldrons.
    let depth = unit_tilt(vec3f(0, 0, 0.13), L);
    (*P)[10] = crowd_slab(crowd_bend(vec3f(0.15, 1.50, 0), hip, L), crowd_bend(vec3f(0.37, 1.46, 0), hip, L), depth, 0.06, MAT_PLATE);
    (*P)[11] = crowd_slab(crowd_bend(vec3f(-0.15, 1.50, 0), hip, L), crowd_bend(vec3f(-0.37, 1.46, 0), hip, L), depth, 0.06, MAT_PLATE);
    (*P)[12] = crowd_slab(vec3f(0, 0.99, 0), vec3f(0, 0.58, 0.03 * stride), vec3f(0.19, 0, 0), 0.105, MAT_CLOTH);
    if torch {
        (*P)[13] = crowd_ball(CROWD_TORCH_AT, 0.10, MAT_FLAME);
    } else if k == 2u {
        (*P)[13] = crowd_cap(crowd_bend(vec3f(0.10, 0.98, -0.17), hip, L), crowd_bend(vec3f(-0.04, 1.66, -0.20), hip, L), 0.05, MAT_HIDE);
    } else {
        (*P)[13] = crowd_slab(crowd_bend(vec3f(0, 1.86, -0.10), hip, L), crowd_bend(vec3f(0, 1.90, 0.09), hip, L), vec3f(0.014, 0, 0), 0.035, MAT_TRIM);
    }
    if fig.tier == 2u { return 14u; }
    (*P)[14] = detail_a;
    (*P)[15] = crowd_slab(crowd_bend(vec3f(-0.07, 1.70, 0.118), hip, L), crowd_bend(vec3f(0.07, 1.70, 0.118), hip, L),
        unit_tilt(vec3f(0, 0.012, 0), L), 0.012, MAT_DARK);
    (*P)[16] = crowd_slab(vec3f(-0.205, 1.0, 0), vec3f(0.205, 1.0, 0), vec3f(0, 0.035, 0), 0.137, MAT_HIDE);
    (*P)[17] = crowd_cap(crowd_bend(vec3f(0, 1.50, 0), hip, L), crowd_bend(vec3f(0, 1.60, 0), hip, L), 0.075, MAT_PLATE);
    (*P)[18] = crowd_cap(foot_l, foot_l + vec3f(0, -0.02, 0.15), 0.072, MAT_PLATE);
    (*P)[19] = crowd_cap(foot_r, foot_r + vec3f(0, -0.02, 0.15), 0.072, MAT_PLATE);
    (*P)[20] = crowd_ball(hand, 0.06, MAT_PLATE);
    (*P)[21] = crowd_slab(vec3f(0, 0.97, 0.108), vec3f(0, 0.60, 0.108 + 0.03 * stride), vec3f(0.055, 0, 0), 0.006, MAT_TRIM);
    (*P)[22] = detail_b;
    if torch { (*P)[23] = crowd_cap(CROWD_TORCH_AT - vec3f(0, 0.5, 0), CROWD_TORCH_AT - vec3f(0, 0.08, 0), 0.02, MAT_WOOD); }
    else { (*P)[23] = crowd_ball(off, 0.058, MAT_PLATE); }
    return 24u;
}

fn unit_rig_vanguard(fig: CrowdFig, P: ptr<function, array<CrowdPrim, 24>>) -> u32 {
    let hip = 0.80; let L = 0.40 + fig.lean;
    let torch = (fig.flags & CROWD_TORCH) != 0u;
    let far = fig.tier == 3u;
    let k = fig.kind;
    let brute = k == 3u;
    (*P)[0] = crowd_cap(crowd_bend(vec3f(0, 0.90, -0.02), hip, L), crowd_bend(vec3f(0, 1.28, 0), hip, L),
        select(0.27, 0.31, brute), select(MAT_HIDE, MAT_SKIN, k == 2u));
    let head = crowd_bend(vec3f(0, 1.50, 0.13), hip, L);
    (*P)[1] = crowd_ball(head, 0.14, MAT_SKIN);
    let stride = fig.stride * (1.0 - fig.fall);
    let foot_l = vec3f(-0.25, 0.10, 0.04 + 0.30 * stride);
    let foot_r = vec3f(0.25, 0.10, 0.04 - 0.30 * stride);
    let knee_l = vec3f(-0.27, 0.44, 0.20 + 0.5 * foot_l.z);
    let knee_r = vec3f(0.27, 0.44, 0.20 + 0.5 * foot_r.z);
    (*P)[2] = crowd_cap(vec3f(-0.17, 0.80, 0), select(knee_l, foot_l, far), 0.105, MAT_HIDE);
    (*P)[3] = crowd_cap(vec3f(0.17, 0.80, 0), select(knee_r, foot_r, far), 0.105, MAT_HIDE);
    let sh = crowd_bend(vec3f(0.33, 1.30, 0.02), hip, L);
    let shl = crowd_bend(vec3f(-0.33, 1.30, 0.02), hip, L);
    let pauldron = crowd_bend(vec3f(-0.37, 1.37, 0), hip, L);
    let ext = saturate(fig.reach);
    let arm = crowd_arm(sh, vec3f(select(0.10, 0.02, k == 0u), -0.38, 0.22), vec3f(0.12, 0.40, -0.35), fig);
    var hand = arm.hand;
    // Weapons are carried flared out: diagonal at rest, on the foe at full reach.
    // The berserker flings his arms wider than the rest.
    var d = normalize(arm.dir + vec3f(select(0.18, 0.32, k == 2u) * (1.0 - ext), 0, 0));
    let flat = vec3f(-d.y, d.x, 1e-4);
    let spike = crowd_cap(pauldron + vec3f(0.02, 0.12, -0.12), pauldron + vec3f(-0.12, 0.40, -0.34), 0.028, MAT_PLATE);
    var off = crowd_bend(vec3f(-0.44, 0.78, 0.30), hip, L);
    var second: CrowdPrim;
    var detail = spike;
    if k == 0u {
        // Cleaver: one broad blade held out over the right side.
        (*P)[4] = crowd_slab(hand + d * 0.12, hand + d * 0.80, flat * 0.12, 0.012, MAT_BLADE);
        second = crowd_ball(sh + vec3f(0.02, 0.05, 0), 0.12, MAT_PLATE);
    } else if k == 1u {
        // Pike: two-handed, leaning forward and out; lowered at the foe as he reaches.
        // A 1.9 m shaft; the grip slides as it lowers, as the spear's does.
        let level = 0.8 * ext;
        hand = crowd_bend(vec3f(0.18, 1.00, 0.18 - 0.15 * level), hip, L);
        let aim = normalize(vec3f(0.04, 1.45, 0.5 * fig.range + 0.6) - hand);
        d = normalize(mix(normalize(vec3f(0.26, 0.80, 0.54)), aim, level));
        let grip = 0.80 - 0.45 * level;
        let tip = hand + d * (1.9 - grip);
        (*P)[4] = crowd_cap(hand - d * grip, tip, 0.021, MAT_WOOD);
        off = hand + d * 0.42;
        second = crowd_slab(tip, tip + d * 0.20, normalize(cross(d, vec3f(0, 0, 1)) + vec3f(1e-3, 0, 0)) * 0.04, 0.01, MAT_BLADE);
    } else if k == 2u {
        // Berserker: a blade in each hand, arms flung wide.
        (*P)[4] = crowd_slab(hand + d * 0.10, hand + d * 0.62, flat * 0.06, 0.010, MAT_BLADE);
        off = crowd_bend(vec3f(-0.46, 1.22 + 0.20 * fig.guard, 0.18), hip, L);
        let d2 = normalize(vec3f(-0.45, 0.85, 0.12));
        second = crowd_slab(off + d2 * 0.10, off + d2 * 0.66, vec3f(-d2.y, d2.x, 1e-4) * 0.065, 0.010, MAT_BLADE);
    } else {
        // Shield-brute: a broad diamond shield and a club.
        let c = crowd_bend(vec3f(-0.22, 1.00 + 0.22 * fig.guard, 0.40), hip, L);
        let u = vec3f(0.7071, 0.7071, 0);
        (*P)[4] = crowd_slab(c - u * 0.40, c + u * 0.40, vec3f(-0.7071, 0.7071, 0) * 0.40, 0.03, MAT_SHIELD);
        off = c - vec3f(0, 0, 0.08);
        second = crowd_cap(hand + d * 0.04, hand + d * 0.62, 0.04, MAT_WOOD);
        detail = crowd_ball(hand + d * 0.70, 0.10, MAT_PLATE);
    }
    // The oversized spiked pauldron, on the left shoulder only.
    (*P)[5] = crowd_ball(pauldron, 0.21, MAT_PLATE);
    if far { return 6u; }
    if torch { off = CROWD_TORCH_AT - vec3f(0, 0.45, 0); }
    (*P)[6] = crowd_cap(knee_l, foot_l, 0.09, MAT_HIDE);
    (*P)[7] = crowd_cap(knee_r, foot_r, 0.09, MAT_HIDE);
    (*P)[8] = crowd_cap(sh, hand, 0.08, MAT_SKIN);
    (*P)[9] = crowd_cap(shl, off, 0.08, MAT_SKIN);
    (*P)[10] = crowd_cap(pauldron + vec3f(-0.04, 0.15, 0), pauldron + vec3f(-0.22, 0.52, -0.05), 0.034, MAT_PLATE);
    (*P)[11] = crowd_cap(pauldron + vec3f(-0.13, 0.06, 0.05), pauldron + vec3f(-0.46, 0.24, 0.10), 0.03, MAT_PLATE);
    (*P)[12] = crowd_slab(vec3f(0, 0.80, 0.10), vec3f(0, 0.40, 0.13), vec3f(0.17, 0, 0), 0.035, MAT_HIDE);
    if torch { (*P)[13] = crowd_ball(CROWD_TORCH_AT, 0.10, MAT_FLAME); } else { (*P)[13] = second; }
    if fig.tier == 2u { return 14u; }
    (*P)[14] = crowd_ball(head + vec3f(0, -0.10, 0.07), 0.105, MAT_SKIN);
    if k == 2u {
        // Bare head: a crest of dark hair and one spike.
        (*P)[15] = crowd_slab(head + vec3f(0, 0.09, -0.13), head + vec3f(0, 0.15, 0.08), vec3f(0.012, 0, 0), 0.04, MAT_DARK);
    } else {
        (*P)[15] = crowd_ball(head + vec3f(0, 0.045, -0.025), 0.142, MAT_PLATE);
    }
    (*P)[16] = crowd_cap(head + vec3f(0, 0.14, -0.03), head + vec3f(-0.05, 0.34, -0.12), 0.026, MAT_PLATE);
    (*P)[17] = crowd_ball(crowd_bend(vec3f(0, 0.98, 0.10), hip, L), select(0.25, 0.29, brute), MAT_HIDE);
    (*P)[18] = crowd_cap(foot_l, foot_l + vec3f(0, -0.02, 0.18), 0.085, MAT_PLATE);
    (*P)[19] = crowd_cap(foot_r, foot_r + vec3f(0, -0.02, 0.18), 0.085, MAT_PLATE);
    (*P)[20] = crowd_ball(hand, 0.085, MAT_SKIN);
    (*P)[21] = crowd_slab(vec3f(-0.26, 0.86, 0.02), vec3f(0.26, 0.86, 0.02), vec3f(0, 0.05, 0), select(0.23, 0.27, brute), MAT_WOOD);
    (*P)[22] = detail;
    if torch { (*P)[23] = crowd_cap(CROWD_TORCH_AT - vec3f(0, 0.5, 0), CROWD_TORCH_AT - vec3f(0, 0.08, 0), 0.02, MAT_WOOD); }
    else { (*P)[23] = crowd_ball(off, 0.085, MAT_SKIN); }
    return 24u;
}

fn crowd_rig(fig: CrowdFig, P: ptr<function, array<CrowdPrim, 24>>) -> u32 {
    var n = 0u;
    if fig.faction == CROWD_CITADEL { n = unit_rig_citadel(fig, P); } else { n = unit_rig_vanguard(fig, P); }
    if fig.fall > 0.001 {
        for (var i = 0u; i < n; i++) {
            (*P)[i].a = crowd_topple((*P)[i].a, fig.fall);
            (*P)[i].b = crowd_topple((*P)[i].b, fig.fall);
            (*P)[i].side = crowd_topple_dir((*P)[i].side, fig.fall);
        }
    }
    return n;
}

const UNIT_COBALT: vec3f = vec3f(0.04, 0.13, 0.60);
const UNIT_BONE: vec3f = vec3f(0.74, 0.70, 0.60);

// The surface of material `mat` at rig-local q. The citadel's mean albedo
// luminance is about 7 times the vanguard's (the twin measures it), so the
// factions part by value before any shape is resolved.
fn crowd_paint(fig: CrowdFig, mat: u32, q: vec3f, tier: u32) -> CrowdPaint {
    let citadel = fig.faction == CROWD_CITADEL;
    var albedo = vec3f(0.3);
    var rough = 0.6;
    var metal = 0.0;
    var emissive = vec3f(0);
    var bump = vec3f(0);
    if citadel {
        if mat == MAT_PLATE { albedo = vec3f(0.62, 0.64, 0.66); rough = 0.32; metal = 0.6; }
        else if mat == MAT_CLOTH { albedo = UNIT_BONE; rough = 0.85; }
        else if mat == MAT_SKIN { albedo = vec3f(0.55, 0.42, 0.36); }
        else if mat == MAT_BLADE { albedo = vec3f(0.72, 0.74, 0.77); rough = 0.22; metal = 1.0; }
        else if mat == MAT_SHIELD {
            // A cobalt stripe down the shield's middle.
            albedo = select(vec3f(0.72, 0.68, 0.58), UNIT_COBALT, abs(q.x - select(-0.29, -0.27, fig.kind == 0u)) < 0.045);
        }
        else if mat == MAT_WOOD { albedo = vec3f(0.45, 0.38, 0.28); rough = 0.8; }
        else if mat == MAT_TRIM { albedo = UNIT_COBALT; rough = 0.8; }
        else if mat == MAT_HIDE { albedo = vec3f(0.30, 0.22, 0.15); rough = 0.8; }
        else if mat == MAT_BANNER { albedo = select(UNIT_BONE, UNIT_COBALT, abs(q.x - 0.27) < 0.10); rough = 0.8; }
    } else {
        if mat == MAT_PLATE { albedo = vec3f(0.035, 0.035, 0.04); rough = 0.5; metal = 0.8; }
        else if mat == MAT_CLOTH { albedo = vec3f(0.05, 0.045, 0.04); rough = 0.85; }
        else if mat == MAT_SKIN { albedo = vec3f(0.085, 0.095, 0.06); }
        else if mat == MAT_BLADE { albedo = vec3f(0.10, 0.10, 0.11); rough = 0.3; metal = 1.0; }
        else if mat == MAT_SHIELD { albedo = vec3f(0.06, 0.045, 0.03); rough = 0.7; }
        else if mat == MAT_WOOD { albedo = vec3f(0.07, 0.05, 0.035); rough = 0.8; }
        else if mat == MAT_TRIM || mat == MAT_BANNER { albedo = vec3f(0.35, 0.16, 0.05); rough = 0.8; }
        else if mat == MAT_HIDE { albedo = vec3f(0.06, 0.045, 0.035); rough = 0.8; }
        if mat == MAT_SKIN || mat == MAT_HIDE || mat == MAT_PLATE {
            // Rust-ochre warpaint in diagonal bands on the upper body.
            let band = smoothstep(0.80, 0.90, sin(23.0 * q.y + 9.0 * q.x + 40.0 * fig.seed));
            albedo = mix(albedo, vec3f(0.50, 0.24, 0.07), band * smoothstep(0.7, 1.0, q.y));
        }
    }
    if mat == MAT_DARK { albedo = vec3f(0.005); rough = 0.9; }
    if mat == MAT_FLAME {
        let flicker = 0.75 + 0.25 * sin(17.0 * crowd_time() + 40.0 * fig.seed);
        emissive = vec3f(28.0, 10.0, 1.6) * flicker; albedo = vec3f(0);
    }
    if mat == MAT_BLOB {
        // Each faction's area-weighted mean albedo, measured by the twin.
        albedo = select(vec3f(0.097, 0.070, 0.047), vec3f(0.541, 0.545, 0.578), citadel); rough = 0.7;
    }
    if tier <= 1u {
        // Hammered plate and woven cloth on the two closest tiers. Both average to one,
        // so the value the twin measures without them holds.
        let grain = crowd_noise3(q * 46.0 + 13.0 * fig.seed);
        if metal > 0.0 { rough *= 0.6 + 0.8 * grain; bump = 0.10 * (vec3f(grain, crowd_noise3(q * 46.0 + 7.1), crowd_noise3(q * 46.0 + 3.7)) - 0.5); }
        else { albedo *= 0.82 + 0.36 * grain; }
    }
    // Wet mud on the boots.
    albedo = mix(albedo, vec3f(0.10, 0.085, 0.07), 0.6 * (1.0 - smoothstep(0.04, 0.35, q.y)));
    return CrowdPaint(albedo, rough, metal, emissive, bump);
}
