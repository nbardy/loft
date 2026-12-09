// SPDX-License-Identifier: Apache-2.0
// Bakes the far tier's atlas from the rig itself: for every archetype and pose,
// 8x8 hemi-octahedral views of TILE x TILE texels, each texel one orthographic
// ray through the rig's primitives. Tables persist, so the bake runs on the
// first frame of an instance and every later frame returns at the first line.
// The view directions, tile layout and normal packing follow
// stdlib/geometry/impostor (oct_frame_dir, ImpostorTexelRow, impostor_bake.wgsl).
// That module's own baker takes one triangle mesh per program; this one takes
// a rig and any number of archetypes.
{{ROWS}}
{{FIELD}}
{{RIGGING}}
{{RIG}}

const ARCHETYPES: u32 = {{ARCHETYPES}}u;
const TILE: u32 = {{TILE}}u;
const LOW_TILE: u32 = TILE / 4u;
const TILES: u32 = ARCHETYPES * CROWD_IMPOSTOR_POSES * 64u;
// Written last. Any other value, including a fresh table's zero, means "not baked".
const BAKED: u32 = 0x1b4c3d00u + TILE;

struct ImpostorTexel { albedo_alpha: u32, normal_depth: u32 }
@group(1) @binding(0) var<storage, read_write> CrowdImpostor: array<ImpostorTexel>;
@group(1) @binding(1) var<storage, read_write> CrowdImpostorLow: array<ImpostorTexel>;
@group(1) @binding(2) var<storage, read_write> CrowdImpostorState: array<u32>;

fn bake_pack_normal(n: vec3f) -> u32 {
    var oct = n.xz / (abs(n.x) + abs(n.y) + abs(n.z));
    if n.y < 0.0 { oct = (1.0 - abs(oct.yx)) * select(vec2f(-1.0), vec2f(1.0), oct >= vec2f(0.0)); }
    let xy = vec2u(round(clamp(oct * 0.5 + 0.5, vec2f(0.0), vec2f(1.0)) * 255.0));
    return xy.x | (xy.y << 8u);
}
fn bake_unpack_normal(word: u32) -> vec3f {
    let f = vec2f(vec2u(word, word >> 8u) & vec2u(255u)) / 127.5 - 1.0;
    var n = vec3f(f.x, 1.0 - abs(f.x) - abs(f.y), f.y);
    if n.y < 0.0 {
        let fold = (1.0 - abs(n.zx)) * select(vec2f(-1.0), vec2f(1.0), n.xz >= vec2f(0.0));
        n = vec3f(fold.x, n.y, fold.y);
    }
    return normalize(n);
}

// One thread bakes one view: it builds the rig once and casts TILE x TILE rays.
@compute @workgroup_size(64) fn impostor_bake(@builtin(global_invocation_id) gid: vec3u) {
    let tile = gid.x;
    if CrowdImpostorState[0] == BAKED || tile >= TILES { return; }
    let atlas = tile / 64u;
    let view = tile % 64u;
    let pose = atlas % CROWD_IMPOSTOR_POSES;
    let fig = crowd_impostor_fig(atlas / CROWD_IMPOSTOR_POSES, pose, CROWD_IMPOSTOR_R / f32(TILE));
    var prims: array<CrowdPrim, 24>;
    let n = crowd_rig(fig, &prims);
    let frame_k = crowd_impostor_frame({{FRAME_DIR}}(view % 8u, view / 8u, 8u));
    let centre = crowd_impostor_center(pose);
    for (var j = 0u; j < TILE; j++) {
        for (var i = 0u; i < TILE; i++) {
            let uv = (vec2f(f32(i), f32(j)) + 0.5) / f32(TILE);
            let ro = centre + CROWD_IMPOSTOR_R * (2.0 * frame_k.d + frame_k.right * (2.0 * uv.x - 1.0) + frame_k.up * (1.0 - 2.0 * uv.y));
            var best = 1e9;
            var which = 0u;
            for (var k = 0u; k < n; k++) {
                let t = crowd_hit(prims[k], ro, -frame_k.d, fig.min_r);
                if t > 0.0 && t < best { best = t; which = k; }
            }
            var texel = ImpostorTexel(0u, 0u);
            if best < 1e8 {
                let q = ro - frame_k.d * best;
                let paint = crowd_paint(fig, prims[which].mat, q, 2u);
                let rgb = vec3u(round(sqrt(saturate(paint.albedo)) * 255.0));
                texel.albedo_alpha = rgb.x | (rgb.y << 8u) | (rgb.z << 16u) | (max(u32(paint.rough * 255.0), 1u) << 24u);
                texel.normal_depth = bake_pack_normal(crowd_normal(prims[which], q, fig.min_r))
                                   | (u32(saturate(best / (4.0 * CROWD_IMPOSTOR_R)) * 65535.0) << 16u);
            }
            CrowdImpostor[tile * TILE * TILE + j * TILE + i] = texel;
        }
    }
}

// A 4x4 box filter of each view: mean colour and normal over the covered
// texels, and coverage itself in the top byte, so a soldier a few pixels tall
// keeps its area instead of flickering between texels.
@compute @workgroup_size(64) fn impostor_filter(@builtin(global_invocation_id) gid: vec3u) {
    let tile = gid.x;
    if CrowdImpostorState[0] == BAKED || tile >= TILES { return; }
    for (var j = 0u; j < LOW_TILE; j++) {
        for (var i = 0u; i < LOW_TILE; i++) {
            var rgb = vec3f(0);
            var normal = vec3f(0);
            var covered = 0.0;
            for (var k = 0u; k < 16u; k++) {
                let texel = CrowdImpostor[tile * TILE * TILE + (4u * j + k / 4u) * TILE + 4u * i + k % 4u];
                if texel.albedo_alpha >> 24u == 0u { continue; }
                rgb += vec3f(vec3u(texel.albedo_alpha, texel.albedo_alpha >> 8u, texel.albedo_alpha >> 16u) & vec3u(255u));
                normal += bake_unpack_normal(texel.normal_depth);
                covered += 1.0;
            }
            var texel = ImpostorTexel(0u, 0u);
            if covered > 0.0 {
                let mean = vec3u(round(rgb / covered));
                texel.albedo_alpha = mean.x | (mean.y << 8u) | (mean.z << 16u) | (u32(round(covered / 16.0 * 255.0)) << 24u);
                texel.normal_depth = bake_pack_normal(normalize(normal + vec3f(0, 1e-4, 0)));
            }
            CrowdImpostorLow[tile * LOW_TILE * LOW_TILE + j * LOW_TILE + i] = texel;
        }
    }
}

@compute @workgroup_size(1) fn impostor_ready() {
    CrowdImpostorState[0] = BAKED;
}
