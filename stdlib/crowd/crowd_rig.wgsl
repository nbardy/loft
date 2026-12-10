// SPDX-License-Identifier: Apache-2.0
// Rig machinery shared by every crowd renderer: the primitive a figure is made
// of, the pose a soldier's row implies, and the helpers an archetype uses to
// place limbs. Include after crowd_rows.wgsl and the scene's field fragment,
// and before an archetype fragment.
//
// An archetype fragment (the `rig` argument of crowd_draw and mesh_crowd, by
// default rig_soldiers.wgsl) defines two functions:
//   crowd_rig(fig, &prims) -> u32                 the figure, most important primitives first:
//                                                 6 when fig.tier is 3, 14 when 2, else up to 24
//   crowd_paint(fig, mat, q, tier) -> CrowdPaint  the surface of material `mat` at rig-local q
// Rig space is metres, feet at the origin, +Y up, +Z the way the soldier faces.
//
// A rig must fit the boxes its renderers draw in, in every pose:
//   crowd_draw, tiers 0..2   x within 0.9, y -0.15..2.3, z -0.85..1.5
//   crowd_draw, far tier     x within 0.8, y -0.10..2.3, z -0.50..1.5
//   kind 1 (a long weapon)   y to 3.0 and z to 2.25 in both; the citadel's kind 3 (a banner) y to 3.7
//   mesh_crowd's atlas       a 3 m cube centred on (0, 1.35, 0.15): a taller unit
//                            sets CROWD_BANNER and stays in the mid tier
// mesh_crowd's triangles have no box. A falling rig may reach back to z = -(top + 0.3).
// A carried torch's flame is a sphere at CROWD_TORCH_AT, where the glow pass draws its halo.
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
    if state == CROWD_SWING { return mix(-0.5, 1.0, f); }
    if state == CROWD_PARRY { return 0.85 * smoothstep(0.25, CROWD_IMPACT, f); }
    if state == CROWD_ENGAGE { return mix(0.9, 0.15, smoothstep(0.6, 0.85, f)); }
    if state == CROWD_SURGE { return -0.35; }
    if state == CROWD_STAGGER || state == CROWD_FALLEN { return -0.3; }
    return 0.0;
}
fn crowd_guard(state: u32, f: f32) -> f32 {
    if state == CROWD_PARRY { return smoothstep(0.2, 0.4, f); }
    if state == CROWD_ENGAGE || state == CROWD_SWING { return 0.5; }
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

// Tip the whole rig onto its back about the heels.
fn crowd_topple(p: vec3f, fall: f32) -> vec3f {
    let s = sin(1.45 * fall); let c = cos(1.45 * fall);
    return vec3f(p.x, p.y * c + p.z * s + 0.14 * fall, p.z * c - p.y * s);
}
fn crowd_topple_dir(p: vec3f, fall: f32) -> vec3f {
    let s = sin(1.45 * fall); let c = cos(1.45 * fall);
    return vec3f(p.x, p.y * c + p.z * s, p.z * c - p.y * s);
}

struct CrowdPaint { albedo: vec3f, rough: f32, metal: f32, emissive: vec3f, bump: vec3f }

// ---- Analytic intersection of one primitive, after Quilez (iquilezles.org/articles/intersectors).
// min_r is a floor on every radius, about half a pixel, so thin parts never alias away.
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

// ---- Impostor frames. A baked view looks along -d at a square of half-size
// CROWD_IMPOSTOR_R centred on crowd_impostor_center(pose), in rig space.
const CROWD_IMPOSTOR_R: f32 = 1.5;
// Poses: 0 and 1 the two halves of a stride, 2 weapon extended, 3 on guard, 4 fallen.
const CROWD_IMPOSTOR_POSES: u32 = 5u;
fn crowd_impostor_center(pose: u32) -> vec3f {
    return select(vec3f(0.0, 1.35, 0.15), vec3f(0.0, 0.35, -0.95), pose == 4u);
}
fn crowd_impostor_fig(arch: u32, pose: u32, min_r: f32) -> CrowdFig {
    var fig = CrowdFig(arch / 4u, arch % 4u, 0u, CROWD_HOLD, 1u, 0.0, 0.0, 0.3, 0.0, 0.0, 1.4, 0.37, min_r);
    if pose == 0u { fig.stride = 1.0; fig.lean = 0.06; }
    if pose == 1u { fig.stride = -1.0; fig.lean = 0.06; }
    if pose == 2u { fig.state = CROWD_STRIKE; fig.reach = 1.0; fig.guard = 0.2; fig.lean = 0.25; }
    if pose == 3u { fig.state = CROWD_ENGAGE; fig.reach = 0.15; fig.guard = 0.5; }
    if pose == 4u { fig.state = CROWD_FALLEN; fig.reach = -0.3; fig.fall = 1.0; }
    return fig;
}
// The pose a live figure is nearest to.
fn crowd_impostor_pose(fig: CrowdFig) -> u32 {
    if fig.fall > 0.5 { return 4u; }
    if fig.reach > 0.55 { return 2u; }
    if abs(fig.stride) > 0.25 { return u32(fig.stride < 0.0); }
    return 3u;
}
struct CrowdImpostorFrame { d: vec3f, right: vec3f, up: vec3f }
fn crowd_impostor_frame(d: vec3f) -> CrowdImpostorFrame {
    let helper = select(vec3f(0, 1, 0), vec3f(0, 0, 1), abs(d.y) > 0.99);
    let right = normalize(cross(helper, d));
    return CrowdImpostorFrame(d, right, cross(d, right));
}
