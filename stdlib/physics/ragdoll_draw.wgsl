// SPDX-License-Identifier: Apache-2.0
// Draws each ragdoll as its 11 bones and a head: closed 6-sided tubes generated
// from the vertex index (geometry/prim_mesh.wgsl). Ordinary opaque triangles.
{{SHARED_A}}
{{SHARED_B}}

const RAG_NODES: u32 = 12u;
const RAG_BONE_A = array<u32, 11>(0u, 1u, 1u, 3u, 1u, 5u, 0u, 7u, 0u, 9u, 6u);
const RAG_BONE_B = array<u32, 11>(1u, 2u, 3u, 4u, 5u, 6u, 7u, 8u, 9u, 10u, 11u);
const RAG_BONE_R = array<f32, 11>(0.14, 0.09, 0.06, 0.05, 0.06, 0.05, 0.08, 0.06, 0.08, 0.06, 0.02);
const RAG_STAND = array<vec3f, 12>(
    vec3f(0.0, 0.95, 0.0), vec3f(0.0, 1.45, 0.0), vec3f(0.0, 1.74, 0.02),
    vec3f(-0.30, 1.18, 0.05), vec3f(-0.34, 0.92, 0.20), vec3f(0.30, 1.18, 0.05), vec3f(0.34, 0.95, 0.22),
    vec3f(-0.12, 0.50, 0.04), vec3f(-0.13, 0.06, 0.0), vec3f(0.12, 0.50, 0.04), vec3f(0.13, 0.06, 0.0),
    vec3f(0.40, 1.78, 0.62));
struct RagdollSpawn { root: vec3f, yaw: f32, wake: f32, impulse: vec3f, struck: u32, tint: vec3f }
fn ragdoll_stand(spawn: RagdollSpawn, node: u32) -> vec3f {
    var stand = RAG_STAND;
    let p = stand[node];
    let s = sin(spawn.yaw);
    let c = cos(spawn.yaw);
    return spawn.root + vec3f(c * p.x + s * p.z, p.y, c * p.z - s * p.x);
}

{{BODY}}
{{PRIMS}}

const BODIES: u32 = {{BODIES}}u;
struct RagdollNode { pos_w: vec4f, vel_r: vec4f }
@group(1) @binding(0) var<storage, read> RagdollNodes: array<RagdollNode>;

struct RagdollVary {
    @builtin(position) clip: vec4f,
    @location(0) world: vec3f,
    @location(1) normal: vec3f,
    @location(2) @interpolate(flat) tint_steel: vec4f,
}

// 12 primitives of 72 vertices a body: the bones, then the head.
@vertex fn ragdoll_vs(@builtin(vertex_index) vi: u32) -> RagdollVary {
    let r = vi / 864u;
    let prim = (vi % 864u) / 72u;
    var bone_a = RAG_BONE_A; var bone_b = RAG_BONE_B; var bone_r = RAG_BONE_R;
    var a = RagdollNodes[r * RAG_NODES + 2u].pos_w.xyz;
    var b = a;
    var radius = 0.11;
    if prim < 11u {
        a = RagdollNodes[r * RAG_NODES + bone_a[prim]].pos_w.xyz;
        b = RagdollNodes[r * RAG_NODES + bone_b[prim]].pos_w.xyz;
        radius = bone_r[prim];
    }
    let v = prim_capsule_vertex(a, b, radius, vi % 72u, 6u);
    let spawn = ragdoll_spawn(r, ragdoll_time());
    return RagdollVary(ragdoll_clip(v.pos), v.pos, v.normal, vec4f(spawn.tint, f32(prim == 10u)));
}

@fragment fn ragdoll_fs(v: RagdollVary) -> @location(0) vec4f {
    let steel = v.tint_steel.w > 0.5;
    let albedo = select(v.tint_steel.rgb, vec3f(0.62, 0.64, 0.67), steel);
    return vec4f(ragdoll_lit(v.world, normalize(v.normal), normalize(ragdoll_eye() - v.world), albedo, select(0.6, 0.22, steel), f32(steel)), 1.0);
}
