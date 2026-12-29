// SPDX-License-Identifier: Apache-2.0
//@import "../domains/bedded_rock.wgsl"
//@import "../domains/rock_bridge.wgsl"
//@import "../render/packed_vertex.wgsl"

// Reserve bits 8..9 of flags for coarse (1) and fine (2).
// An untagged rock retains the original medium resolution.
const KMB_COARSE = 256u;
const KMB_FINE = 512u;

const KMB_FLAG_BRIDGE: u32 = 1u;
const KMB_FLAG_OVERHANG: u32 = 2u;
const KMB_FLAG_HERO: u32 = 4u;
const KMB_BRIDGE_VERTS: u32 = 36864u;
const KMB_BRIDGE_GRID = vec2u(96, 64);

// Use flattened radii for shelf ledges, tall radii with a shear for cliffs.
// Keep all transformed corners inside pv_default_bounds().
struct KarstRockSpec {
    center_yaw: vec4f,  // World centre (m), yaw from +X toward +Z (rad).
    radii_form: vec4f,  // Positive radii (bridge scale), bedrock form 0..3.
    // WGSL reserves "meta". This is the ABI's third 16-byte word at byte 32.
    meta_u: vec4u,      // Seed, flags, material tag, first vertex in the mesh.
    overhang: vec4f,    // Signed X throw (m), lip height (m), Z frequency (rad/m), amount.
}

struct KarstAnchor {
    p: vec3f,
    n: vec3f,
    joint: vec4f,       // Signed bed distance, opening, fill, exposure.
}

@group(1) @binding(4) var<storage, read> KarstSpecs: array<KarstRockSpec>;
@group(1) @binding(5) var<storage, read> KarstMeshRead: array<PackedMeshVert>;
@group(2) @binding(4) var<storage, read_write> KarstMeshOut: array<PackedMeshVert>;

fn kmb_boulder_res(flags: u32) -> u32 {
    let hero = (flags & KMB_FLAG_HERO)!=0u;
    let tier = select(select(1u,0u,(flags & KMB_COARSE)!=0u),2u,(flags & KMB_FINE)!=0u);
    let levels = select(vec3u(6, 8, 12), vec3u(10, 12, 24), hero);
    return levels[tier];
}

fn kmb_spec_vert_count(spec: KarstRockSpec) -> u32 {
    if (spec.meta_u.y & KMB_FLAG_BRIDGE) != 0u { return KMB_BRIDGE_VERTS; }
    let res = kmb_boulder_res(spec.meta_u.y);
    return 36u * res * res;
}

// Recess the soft bed by a quarter throw before projecting the cap. Use
// bedrock's (gradient, value) arithmetic so the lip and its normal agree.
fn kmb_lip(p: vec3f, overhang: vec4f, seed: u32) -> vec4f {
    let key = br_key(seed);
    let width = max(.04, abs(overhang.x) * (.35 + .18 * key.y));
    let wave = br_wave(p, vec3f(0., 0., overhang.z), 6.2831853 * key.z);
    let bed = vec4f(0., 1., 0., p.y - overhang.y) + .6 * width * wave;
    let hollow = br_ramp(bed, -3. * width, -width);
    let cap = br_ramp(bed, -width, width);
    return overhang.x * overhang.w * (1.25 * cap - .25 * hollow);
}

fn kmb_shear_overhang(v: BedrockVertex, overhang: vec4f, seed: u32) -> BedrockVertex {
    // x' = x + h(y,z) has det J = 1. J^-T subtracts nx times the gradient.
    let h = kmb_lip(v.p, overhang, seed);
    return BedrockVertex(v.p + vec3f(h.w, 0., 0.), normalize(v.n - v.n.x * h.xyz));
}

fn kmb_yaw(angle: f32) -> mat3x3f {
    let c = cos(angle);
    let s = sin(angle);
    return mat3x3f(vec3f(c, 0., s), vec3f(0., 1., 0.), vec3f(-s, 0., c));
}

fn kmb_world_vertex(v: BedrockVertex, local_v: u32, grid: vec2u, spec: KarstRockSpec) -> UnpackedMeshVert {
    var stone = v;
    if (spec.meta_u.y & KMB_FLAG_OVERHANG) != 0u {
        stone = kmb_shear_overhang(v, spec.overhang, spec.meta_u.x);
    }
    // Both domains emit 00,10,11,00,11,01. Only the chart splits at a seam.
    let cell = local_v / 6u;
    let j = local_v % 6u;
    let corner = vec2u(u32(j == 1u || j == 2u || j == 4u), u32(j == 2u || j >= 4u));
    let ij = vec2u(cell % grid.x, (cell / grid.x) % grid.y) + corner;
    let yaw = kmb_yaw(spec.center_yaw.w);
    return UnpackedMeshVert(spec.center_yaw.xyz + yaw * stone.p, yaw * stone.n,
                            vec2f(ij) / vec2f(grid), spec.meta_u.z);
}

fn kmb_eval_boulder_vertex(local_v: u32, spec: KarstRockSpec) -> UnpackedMeshVert {
    let res = kmb_boulder_res(spec.meta_u.y);
    let v = bedrock_vertex(local_v, res, spec.radii_form.xyz, spec.meta_u.x, spec.radii_form.w);
    return kmb_world_vertex(v, local_v, vec2u(res), spec);
}

fn kmb_eval_bridge_vertex(local_v: u32, spec: KarstRockSpec) -> UnpackedMeshVert {
    let v = rock_bridge_vertex(local_v, spec.meta_u.x);
    let scale = spec.radii_form.xyz;
    let stone = BedrockVertex(v.p * scale, normalize(v.n / scale));
    return kmb_world_vertex(stone, local_v, KMB_BRIDGE_GRID, spec);
}

fn kmb_eval_spec_vertex(local_v: u32, spec: KarstRockSpec) -> UnpackedMeshVert {
    if (spec.meta_u.y & KMB_FLAG_BRIDGE) != 0u {
        return kmb_eval_bridge_vertex(local_v, spec);
    }
    return kmb_eval_boulder_vertex(local_v, spec);
}

fn kmb_packed(local_v: u32, spec: KarstRockSpec) -> PackedMeshVert {
    return pv_pack(kmb_eval_spec_vertex(local_v, spec), pv_default_bounds());
}

// Schedule on load with (ceil(max vertex count / 64), spec count, 1).
// Give each spec a disjoint output range sized for the active resolution flags.
@compute @workgroup_size(64, 1, 1)
fn kmb_bake_packed_cs(@builtin(global_invocation_id) gid: vec3u) {
    if gid.z != 0u || gid.y >= arrayLength(&KarstSpecs) { return; }
    let spec = KarstSpecs[gid.y];
    let count = kmb_spec_vert_count(spec);
    let first = spec.meta_u.w;
    let capacity = arrayLength(&KarstMeshOut);
    // Reject a short range as a whole, without overflowing first + count.
    if gid.x >= count || first > capacity || count > capacity - first { return; }
    KarstMeshOut[first + gid.x] = kmb_packed(gid.x, spec);
}

// Evaluate the three chipped bedding planes of rb_surface in its native frame.
fn kmb_bridge_joint(p: vec3f, scale: vec3f, seed: u32) -> vec4f {
    let q = p / scale;
    let k = br_key(seed);
    let slab = br_chips(q, mat3x3f(1.42,-.32,-.73,.21,2.4,-.33,.69,.38,1.64), 17. * k.xyz).w;
    let grit = br_chips(q, mat3x3f(3.8,.36,2.51,-.76,5.36,.51,-2.35,-.42,3.37), 31. * k.yzw).w;
    let bed = q.y - .134 * q.x + .072 * q.z + .051 * slab + .018 * grit;
    let d = vec3f(bed - .254 - .29 * k.w, bed - 1.027 + .132 * q.z - .075 * q.x,
                  bed - 1.693 - .15 * k.x);
    let low = select(d.x, d.y, abs(d.y) < abs(d.x));
    let seam = select(low, d.z, abs(d.z) < abs(low));
    let grain = slab + .38 * grit;
    return vec4f(scale.y * seam, smoothstep(-.81, .38, grain), saturate(.38 - .66 * grain), .721);
}

struct kmb_triangle { indices: vec3u, weights: vec3f }

// The bridge has one chart. Boulders use the six faces of br_corner.
fn kmb_triangle_at(spec: KarstRockSpec, face: u32, uv: vec2f) -> kmb_triangle {
    let bridge = (spec.meta_u.y & KMB_FLAG_BRIDGE) != 0u;
    let res = kmb_boulder_res(spec.meta_u.y);
    let grid = select(vec2u(res), KMB_BRIDGE_GRID, bridge);
    let chart = select(min(face, 5u), 0u, bridge);
    let st = saturate(uv) * vec2f(grid);
    let ij = min(vec2u(st), grid - 1u);
    let t = st - vec2f(ij);
    let base = 6u * (ij.x + grid.x * (ij.y + grid.y * chart));
    let indices = base + vec3u(0u, select(1u, 5u, t.y > t.x), 2u);
    let weights = vec3f(1. - max(t.x, t.y), abs(t.x - t.y), min(t.x, t.y));
    return kmb_triangle(indices, weights);
}

fn kmb_interpolate(spec: KarstRockSpec, w: vec3f, a: PackedMeshVert,
                   b: PackedMeshVert, c: PackedMeshVert) -> KarstAnchor {
    let bounds = pv_default_bounds();
    let v0 = pv_unpack(a, bounds);
    let v1 = pv_unpack(b, bounds);
    let v2 = pv_unpack(c, bounds);
    let p = w.x * v0.p + w.y * v1.p + w.z * v2.p;
    let n = normalize(w.x * v0.n + w.y * v1.n + w.z * v2.n);

    // Undo the column shear only for the geological query. The anchor itself
    // must remain on the plane of the three quantized world-space corners.
    var local = transpose(kmb_yaw(spec.center_yaw.w)) * (p - spec.center_yaw.xyz);
    if (spec.meta_u.y & KMB_FLAG_OVERHANG) != 0u {
        local.x -= kmb_lip(local, spec.overhang, spec.meta_u.x).w;
    }
    if (spec.meta_u.y & KMB_FLAG_BRIDGE) != 0u {
        return KarstAnchor(p, n, kmb_bridge_joint(local, spec.radii_form.xyz, spec.meta_u.x));
    }
    return KarstAnchor(p, n, bedrock_joint(local, spec.radii_form.xyz, spec.meta_u.x));
}

// Before the bake, reproduce exactly the same three packed corners without a table.
fn kmb_eval_anchor(spec: KarstRockSpec, face: u32, uv: vec2f) -> KarstAnchor {
    let tri = kmb_triangle_at(spec, face, uv);
    let i = tri.indices;
    return kmb_interpolate(spec, tri.weights, kmb_packed(i.x, spec),
                           kmb_packed(i.y, spec), kmb_packed(i.z, spec));
}

// After the bake, bind the same mesh read-only and use the same resolution flags.
fn kmb_anchor(spec: KarstRockSpec, face: u32, uv: vec2f) -> KarstAnchor {
    let tri = kmb_triangle_at(spec, face, uv);
    let i = spec.meta_u.w + tri.indices;
    return kmb_interpolate(spec, tri.weights, KarstMeshRead[i.x], KarstMeshRead[i.y], KarstMeshRead[i.z]);
}
