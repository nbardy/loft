// SPDX-License-Identifier: Apache-2.0
{{SCENE}}
{{GEOMETRY}}
@group(1) @binding(2) var<storage,read> TlasReady: array<u32>;
@group(1) @binding(3) var<storage,read_write> TlasKeys: array<vec2u>;

const TOP_SLOTS = u32({{SLOTS}});
const LEAF_SLOTS = u32({{LEAF_SLOTS}});
const_assert TOP_SLOTS!=0u && (TOP_SLOTS&(TOP_SLOTS-1u))==0u;
const_assert LEAF_SLOTS!=0u && (LEAF_SLOTS&(LEAF_SLOTS-1u))==0u;
const TILE_SLOTS = min(256u, TOP_SLOTS);
var<workgroup> ready: u32;

fn build_is_ready(lane: u32) -> bool {
    if lane == 0u { ready = TlasReady[0]; }
    return workgroupUniformLoad(&ready) != 0u;
}
@compute @workgroup_size(64) fn populate(@builtin(global_invocation_id) g: vec3u) {
    if TlasReady[0] != 0u || g.x >= arrayLength(&DualPatches) { return; }
    if g.x == 0u { DualNodes[0] = DualNode(vec3f(0),TOP_SLOTS,vec3f(0),LEAF_SLOTS); }
    if g.x < TOP_SLOTS { DualPatches[g.x] = dual_patch_at(g.x); }
    else {
        let k = g.x - TOP_SLOTS;
        DualPatches[g.x] = dual_leaf_at(k/LEAF_SLOTS,k%LEAF_SLOTS);
    }
}
@compute @workgroup_size(256) fn build_prototypes(
    @builtin(workgroup_id) g: vec3u, @builtin(local_invocation_index) lane: u32)
{
    if g.x == 0u || build_is_ready(lane) { return; }
    let first = TOP_SLOTS + (g.x-1u)*LEAF_SLOTS;
    let base = 2u*first;
    for (var j = lane; j < LEAF_SLOTS; j += 256u) {
        DualNodes[base+LEAF_SLOTS+j] = dual_patch_bounds(DualPatches[first+j],first+j);
    }
    storageBarrier();
    for (var width = LEAF_SLOTS/2u; width > 0u; width /= 2u) {
        for (var j = lane; j < width; j += 256u) {
            let i = width+j;
            let child = base+2u*i;
            DualNodes[base+i] = dual_join(DualNodes[child],DualNodes[child+1u],child);
        }
        storageBarrier();
    }
}
fn world_bounds(id: u32) -> DualNode {
    let p = DualPatches[id];
    if p.n[0].w < 0. { return dual_instance_bounds(p,id); }
    return dual_patch_bounds(p,id);
}
fn spread_morton(x: u32) -> u32 {
    var v = (x|(x<<16u))&0x030000ffu;
    v = (v|(v<<8u))&0x0300f00fu;
    v = (v|(v<<4u))&0x030c30c3u;
    return (v|(v<<2u))&0x09249249u;
}
@compute @workgroup_size(64) fn centroids(@builtin(global_invocation_id) g: vec3u) {
    if TlasReady[0] != 0u || g.x >= TOP_SLOTS { return; }
    let b = world_bounds(g.x);
    let center = .5*(b.lo+b.hi);
    let q = vec3u(clamp(1024.*(center-DUAL_MORTON_MIN)/(DUAL_MORTON_MAX-DUAL_MORTON_MIN),vec3f(0),vec3f(1023)));
    let key = spread_morton(q.x) | (spread_morton(q.y)<<1u) | (spread_morton(q.z)<<2u);
    TlasKeys[g.x] = vec2u(select(key,0x3fffffffu,b.id==DUAL_EMPTY),g.x);
}
@compute @workgroup_size(256) fn subtrees(
    @builtin(workgroup_id) g: vec3u, @builtin(local_invocation_index) lane: u32)
{
    if build_is_ready(lane) { return; }
    let rank = g.x*TILE_SLOTS+lane;
    if lane < TILE_SLOTS {
        // Read BLAS roots only. TLAS leaves and their parents are disjoint from them.
        DualNodes[TOP_SLOTS+rank] = world_bounds(TlasKeys[TOP_SLOTS+rank].y);
    }
    storageBarrier();
    for (var width = TILE_SLOTS/2u; width > 0u; width /= 2u) {
        if lane < width {
            let i = width*(g.x+TOP_SLOTS/TILE_SLOTS)+lane;
            let child = 2u*i;
            DualNodes[i] = dual_join(DualNodes[child],DualNodes[child+1u],child);
        }
        storageBarrier();
    }
}
@compute @workgroup_size(256) fn grove(@builtin(local_invocation_index) lane: u32) {
    if build_is_ready(lane) { return; }
    for (var width = TOP_SLOTS/TILE_SLOTS/2u; width > 0u; width /= 2u) {
        for (var j = lane; j < width; j += 256u) {
            let i = width+j;
            let child = 2u*i;
            DualNodes[i] = dual_join(DualNodes[child],DualNodes[child+1u],child);
        }
        storageBarrier();
    }
}
