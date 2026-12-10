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
{{RIGGING}}
{{RIG}}

const AGENTS: u32 = {{AGENTS}}u;
const SLOT_BASE: u32 = {{SLOT_BASE}}u;
const CHUNKS: u32 = {{CHUNKS}}u;

struct CrowdArgs { verts: u32, count: u32, first_vertex: u32, base_vertex: i32, first_slot: u32 }
@group(1) @binding(0) var<storage, read> AgentsB: array<AgentRow>;
@group(1) @binding(1) var<storage, read> CrowdDrawArgs: array<CrowdArgs>;
@group(1) @binding(2) var<storage, read> CrowdVisible: array<u32>;
@group(1) @binding(3) var<storage, read> WallChunks: array<WallChunkRow>;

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
    let a = AgentsB[visible & ~CROWD_BLOB];
    // The cull chose the capsule before a stateful overlay had its say. A soldier it felled keeps his shape.
    let blob = (visible & CROWD_BLOB) != 0u && a.sm.y != CROWD_FALLEN;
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

    let paint = crowd_paint(fig, mat, q, tier);
    nl = normalize(nl + paint.bump);
    let p = v.eye_min.xyz + rd * best;
    let s = CrowdSurface(p, crowd_rot_y(nl, yaw), -rd, paint.albedo, paint.rough, paint.metal, paint.emissive,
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
    let rest_corner = crowd_rubble_point(F, vec3f(node) + jitter);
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
