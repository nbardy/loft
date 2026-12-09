// SPDX-License-Identifier: Apache-2.0
// Rasterized crowd tiers. Near and mid soldiers are real triangles generated
// from the same rig the ray-traced path uses: every primitive becomes a closed
// tube or box (geometry/prim_mesh.wgsl). The far tier is one quad per soldier
// that looks up an 8x8 hemi-octahedral atlas baked from that rig at load
// (mesh_crowd_bake.wgsl). No fragment here writes depth, and only the far quad
// discards, so the depth test runs before shading.
//
// v1.0.1's draw() takes a vertex count and nothing else. Each pass therefore
// runs the vertex shader for its whole capacity every frame and collapses the
// unused slots: size near_cap and mid_cap to the shot, not to the worst case.
{{ROWS}}
{{FIELD}}
{{RIGGING}}
{{RIG}}
{{PRIMS}}

const SLOT_BASE: u32 = {{SLOT_BASE}}u;
const RIG_PRIMS: u32 = {{RIG_PRIMS}}u;
const SIDES: u32 = {{SIDES}}u;
const ARCHETYPES: u32 = {{ARCHETYPES}}u;
const TILE: u32 = {{TILE}}u;
const LOW_TILE: u32 = TILE / 4u;

struct CrowdArgs { verts: u32, count: u32, first_vertex: u32, base_vertex: i32, first_slot: u32 }
// Albedo (gamma 2) and roughness-or-zero-for-empty, then the octahedral normal in the low 16 bits.
struct ImpostorTexel { albedo_alpha: u32, normal_depth: u32 }
@group(1) @binding(0) var<storage, read> AgentsB: array<AgentRow>;
@group(1) @binding(1) var<storage, read> CrowdDrawArgs: array<CrowdArgs>;
@group(1) @binding(2) var<storage, read> CrowdVisible: array<u32>;
@group(1) @binding(3) var<storage, read> CrowdImpostor: array<ImpostorTexel>;
@group(1) @binding(4) var<storage, read> CrowdImpostorLow: array<ImpostorTexel>;

fn mesh_tier(slot: u32) -> u32 {
    return u32(slot >= CROWD_T0_CAP) + u32(slot >= CROWD_T0_CAP + CROWD_T1_CAP) + u32(slot >= CROWD_NEAR_SLOTS);
}

struct MeshVary {
    @builtin(position) clip: vec4f,
    @location(0) world: vec3f,
    @location(1) normal: vec3f,
    @location(2) local: vec3f,
    @location(3) @interpolate(flat) pose_a: vec4f,
    @location(4) @interpolate(flat) pose_b: vec4f,
    @location(5) @interpolate(flat) bits: vec4u,
    @location(6) @interpolate(flat) yaw: f32,
}
fn mesh_no_vertex() -> MeshVary {
    return MeshVary(vec4f(2, 2, 2, 1), vec3f(0), vec3f(0), vec3f(0), vec4f(0), vec4f(0), vec4u(0), 0.0);
}

@vertex fn mesh_vs(@builtin(vertex_index) vi: u32) -> MeshVary {
    let per_prim = 12u * SIDES;
    let per_soldier = RIG_PRIMS * per_prim;
    let slot = SLOT_BASE + vi / per_soldier;
    let tier = mesh_tier(slot);
    let args = CrowdDrawArgs[tier];
    if slot - args.first_slot >= args.count { return mesh_no_vertex(); }
    let a = AgentsB[CrowdVisible[slot] & ~CROWD_BLOB];
    let V = crowd_view();
    let pos = a.pos_yaw.xyz;
    let z_mid = max(dot(pos + vec3f(0, 1, 0) - V.eye, V.fwd), V.near);
    let fig = crowd_fig(a, tier, 0.35 * crowd_pixel_m(V, z_mid));
    var prims: array<CrowdPrim, 24>;
    let n = crowd_rig(fig, &prims);
    let which = (vi % per_soldier) / per_prim;
    if which >= n { return mesh_no_vertex(); }
    let prim = prims[which];
    let wide = prim.side * max(1.0, fig.min_r / max(length(prim.side), 1e-5));
    let v = prim_vertex(prim.shape, prim.a, prim.b, max(prim.r, fig.min_r), wide, vi % per_prim, SIDES);
    let world = pos + crowd_rot_y(v.pos, a.pos_yaw.w);
    return MeshVary(crowd_clip(V, world), world, crowd_rot_y(v.normal, a.pos_yaw.w), v.pos,
        vec4f(fig.stride, fig.reach, fig.guard, fig.lean), vec4f(fig.fall, fig.range, fig.seed, fig.min_r),
        vec4u(fig.faction | (fig.kind << 8u) | (tier << 16u) | (prim.mat << 24u), fig.state, fig.flags, a.sf.w), a.pos_yaw.w);
}

@fragment fn mesh_fs(v: MeshVary) -> @location(0) vec4f {
    let tier = (v.bits.x >> 16u) & 0xffu;
    let fig = CrowdFig(v.bits.x & 0xffu, (v.bits.x >> 8u) & 0xffu, v.bits.z, v.bits.y, tier,
        v.pose_a.x, v.pose_a.y, v.pose_a.z, v.pose_a.w, v.pose_b.x, v.pose_b.y, v.pose_b.z, v.pose_b.w);
    let paint = crowd_paint(fig, v.bits.x >> 24u, v.local, tier);
    let V = crowd_view();
    let n = normalize(normalize(v.normal) + crowd_rot_y(paint.bump, v.yaw));
    let s = CrowdSurface(v.world, n, normalize(V.eye - v.world), paint.albedo, paint.rough, paint.metal, paint.emissive,
        mix(0.45, 1.0, saturate(v.local.y / 1.5)), f32(v.bits.w & 0xffu) / 255.0,
        mix(f32((v.bits.w >> 8u) & 0xffu) / 255.0, 1.0, smoothstep(1.2, 1.7, v.local.y)), tier);
    return vec4f(crowd_lit(s), 1.0);
}

struct FarVary {
    @builtin(position) clip: vec4f,
    @location(0) world: vec3f,
    @location(1) @interpolate(flat) pos_yaw: vec4f,
    // Atlas index, 1 when the low atlas serves, light word, state.
    @location(2) @interpolate(flat) bits: vec4u,
    @location(3) @interpolate(flat) centre: vec3f,
}

@vertex fn far_vs(@builtin(vertex_index) vi: u32) -> FarVary {
    let slot = SLOT_BASE + vi / 6u;
    let args = CrowdDrawArgs[3];
    if slot - args.first_slot >= args.count { return FarVary(vec4f(2, 2, 2, 1), vec3f(0), vec4f(0), vec4u(0), vec3f(0)); }
    let a = AgentsB[CrowdVisible[slot] & ~CROWD_BLOB];
    let V = crowd_view();
    let fig = crowd_fig(a, 3u, 0.0);
    let pose = crowd_impostor_pose(fig);
    let arch = min(fig.faction * 4u + fig.kind, ARCHETYPES - 1u);
    let centre = a.pos_yaw.xyz + crowd_rot_y(crowd_impostor_center(pose), a.pos_yaw.w);
    let corner = PRIM_QUAD[vi % 6u] * 2.0 - 1.0;
    let world = centre + (V.right * corner.x + V.up * corner.y) * CROWD_IMPOSTOR_R;
    // The 8 px atlas serves once a 32 px texel would cover less than half a pixel.
    let z = max(dot(centre - V.eye, V.fwd), V.near);
    let texels_per_pixel = f32(TILE) * crowd_pixel_m(V, z) / (2.0 * CROWD_IMPOSTOR_R);
    return FarVary(crowd_clip(V, world), world, a.pos_yaw,
        vec4u(arch * CROWD_IMPOSTOR_POSES + pose, u32(texels_per_pixel > 2.0), a.sf.w, fig.state), centre);
}

struct ImpostorTap { albedo: vec3f, alpha: f32, normal: vec3f, rough: f32 }
fn impostor_unpack(texel: ImpostorTexel) -> ImpostorTap {
    let c = vec4f(vec4u(texel.albedo_alpha, texel.albedo_alpha >> 8u, texel.albedo_alpha >> 16u, texel.albedo_alpha >> 24u) & vec4u(255u)) / 255.0;
    let f = vec2f(vec2u(texel.normal_depth, texel.normal_depth >> 8u) & vec2u(255u)) / 127.5 - 1.0;
    var n = vec3f(f.x, 1.0 - abs(f.x) - abs(f.y), f.y);
    if n.y < 0.0 {
        let fold = (1.0 - abs(n.zx)) * select(vec2f(-1.0), vec2f(1.0), n.xz >= vec2f(0.0));
        n = vec3f(fold.x, n.y, fold.y);
    }
    return ImpostorTap(c.rgb * c.rgb, f32(c.a > 0.0), normalize(n), c.a);
}
// One baked view: where the ray meets the plane that view was captured on.
fn impostor_view(atlas: u32, cell: vec2f, ro: vec3f, rd: vec3f, low: bool) -> ImpostorTap {
    let frame_k = crowd_impostor_frame({{FRAME_DIR}}(u32(cell.x), u32(cell.y), 8u));
    let hit = ro + rd * (-dot(ro, frame_k.d) / min(dot(rd, frame_k.d), -1e-4));
    let uv = vec2f(dot(hit, frame_k.right), -dot(hit, frame_k.up)) / (2.0 * CROWD_IMPOSTOR_R) + 0.5;
    if any(uv < vec2f(0.0)) || any(uv >= vec2f(1.0)) { return ImpostorTap(vec3f(0), 0.0, vec3f(0, 1, 0), 1.0); }
    let tile = atlas * 64u + u32(cell.y) * 8u + u32(cell.x);
    if low {
        let p = vec2u(uv * f32(LOW_TILE));
        // The low atlas stores coverage in the albedo word's top byte and averaged roughness nowhere.
        let texel = CrowdImpostorLow[tile * LOW_TILE * LOW_TILE + p.y * LOW_TILE + p.x];
        var tap = impostor_unpack(texel);
        tap.alpha = f32(texel.albedo_alpha >> 24u) / 255.0;
        tap.rough = 0.7;
        return tap;
    }
    let p = vec2u(uv * f32(TILE));
    return impostor_unpack(CrowdImpostor[tile * TILE * TILE + p.y * TILE + p.x]);
}

@fragment fn far_fs(v: FarVary) -> @location(0) vec4f {
    let V = crowd_view();
    let yaw = v.pos_yaw.w;
    // The ray in the frame of the baked box: rig space, origin at the box centre.
    let ro = crowd_rot_y(V.eye - v.centre, -yaw);
    let rd = crowd_rot_y(normalize(v.world - V.eye), -yaw);
    let toward = normalize(ro);
    let cf = {{CELL}}({{ENCODE}}(toward), 8.0);
    let w = {{BARY}}(cf.zw);
    let second = {{SECOND}}(cf.zw);
    let low = v.bits.y != 0u;
    let t0 = impostor_view(v.bits.x, cf.xy, ro, rd, low);
    let t1 = impostor_view(v.bits.x, cf.xy + second, ro, rd, low);
    let t2 = impostor_view(v.bits.x, cf.xy + vec2f(1.0), ro, rd, low);
    let cover = vec3f(t0.alpha, t1.alpha, t2.alpha) * w;
    let alpha = cover.x + cover.y + cover.z;
    if alpha < 0.45 { discard; }
    let albedo = (t0.albedo * cover.x + t1.albedo * cover.y + t2.albedo * cover.z) / alpha;
    let normal = normalize(t0.normal * cover.x + t1.normal * cover.y + t2.normal * cover.z + vec3f(0, 1e-4, 0));
    let rough = (t0.rough * cover.x + t1.rough * cover.y + t2.rough * cover.z) / alpha;
    let height = v.world.y - v.pos_yaw.y;
    let s = CrowdSurface(v.world, crowd_rot_y(normal, yaw), normalize(V.eye - v.world), albedo, max(rough, 0.2), 0.0, vec3f(0),
        mix(0.45, 1.0, saturate(height / 1.5)), f32(v.bits.z & 0xffu) / 255.0,
        mix(f32((v.bits.z >> 8u) & 0xffu) / 255.0, 1.0, smoothstep(1.2, 1.7, height)), 3u);
    return vec4f(crowd_lit(s), 1.0);
}
