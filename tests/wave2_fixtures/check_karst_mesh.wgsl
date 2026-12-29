// SPDX-License-Identifier: Apache-2.0
//@import "../../stdlib/geometry/karst_mesh_bake.wgsl"

@group(2) @binding(0) var<storage, read_write> SpecsOut: array<KarstRockSpec>;

@compute @workgroup_size(1) fn init_t0() { init_specs(KMB_COARSE); }
@compute @workgroup_size(1) fn init_t1() { init_specs(0u); }
@compute @workgroup_size(1) fn init_t2() { init_specs(KMB_FINE); }

fn init_specs(flags: u32) {
    let s0 = KarstRockSpec(
        vec4f(-1.2, 0.4, -2.5, 0.35),
        vec4f(1.1, 0.75, 0.9, 1.0),
        vec4u(101u, KMB_FLAG_OVERHANG | flags, 1u, 0u),
        vec4f(0.45, 0.25, 1.8, 0.8),
    );
    let c0 = kmb_spec_vert_count(s0);
    let s1 = KarstRockSpec(
        vec4f(1.4, 0.6, -3.0, -0.4),
        vec4f(1.3, 1.0, 1.1, 2.0),
        vec4u(202u, KMB_FLAG_HERO | flags, 2u, c0),
        vec4f(0.0),
    );
    let c1 = kmb_spec_vert_count(s1);
    let s2 = KarstRockSpec(
        vec4f(0.0, 1.2, -5.0, 0.15),
        vec4f(2.2, 1.4, 1.6, 0.0),
        vec4u(303u, KMB_FLAG_BRIDGE, 3u, c0 + c1),
        vec4f(0.0),
    );
    SpecsOut[0u] = s0;
    SpecsOut[1u] = s1;
    SpecsOut[2u] = s2;
}

struct MeshOut {
    @builtin(position) clip: vec4f,
    @location(0) normal: vec3f,
    @location(1) joint: vec4f,
}

@vertex
fn vs_mesh(@builtin(vertex_index) vid: u32) -> MeshOut {
    let bounds = pv_default_bounds();
    let v = pv_unpack(KarstMeshRead[vid], bounds);
    let repacked = pv_unpack(pv_pack(v, bounds), bounds);
    let spec = KarstSpecs[0u];
    let a_pre = kmb_eval_anchor(spec, 0u, vec2f(0.4, 0.6));
    let a_post = kmb_anchor(spec, 0u, vec2f(0.4, 0.6));
    let n = normalize(repacked.n + 0.001 * (a_pre.n + a_post.n));
    let clip = vec4f(repacked.p.xy * 0.25, saturate(0.5 - repacked.p.z * 0.05), 1.0);
    return MeshOut(clip, n, 0.5 * (a_pre.joint + a_post.joint));
}

@fragment
fn fs_mesh(in: MeshOut) -> @location(0) vec4f {
    let sun = normalize(vec3f(0.3, 0.85, 0.42));
    let ndl = max(0.15, dot(normalize(in.normal), sun));
    let tint = mix(vec3f(0.28, 0.27, 0.25), vec3f(0.52, 0.44, 0.34), saturate(in.joint.z));
    return vec4f(tint * ndl, 1.0);
}
