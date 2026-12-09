// SPDX-License-Identifier: Apache-2.0
// The stock archetypes: an upright shield-bearer (faction CROWD_CITADEL) and a
// hunched raider (CROWD_VANGUARD), four kinds each. Copy this file to author
// other units. See crowd_rig.wgsl for the contract.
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

// The surface of material `mat` at rig-local point q. Faction palettes: the
// citadel reads pale and the vanguard dark at any size.
fn crowd_paint(fig: CrowdFig, mat: u32, q: vec3f, tier: u32) -> CrowdPaint {
    let citadel = fig.faction == CROWD_CITADEL;
    var bump = vec3f(0);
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
        if metal > 0.0 { rough *= 0.6 + 0.8 * grain; bump = 0.10 * (vec3f(grain, crowd_noise3(q * 46.0 + 7.1), crowd_noise3(q * 46.0 + 3.7)) - 0.5); }
        else { albedo *= 0.82 + 0.36 * grain; }
    }
    // Mud climbs the legs.
    albedo = mix(albedo, vec3f(0.05, 0.04, 0.03), 0.8 * (1.0 - smoothstep(0.05, 0.55, q.y)));
    return CrowdPaint(albedo, rough, metal, emissive, bump);
}
