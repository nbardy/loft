// The ray mesh samples every other point of the raster grid. Test
// the same signed opening at each coarse triangle's centroid so that
// discarded terrain cannot cast a solid shadow into the throat.
// Degenerate rejected primitives in place. Bounds stay conservative,
// and a hit on a surviving triangle retains all three source IDs.
@group(1) @binding(0) var<storage,read_write> QuadBvh:array<vec4u>;
@group(1) @binding(1) var<storage,read> BedCut:array<f32>;
@compute @workgroup_size(128) fn trim(@builtin(global_invocation_id) id:vec3u){
    let options={{OPTIONS}}();
    if {{COUPLING}}()<=0. || frame.eye.w>6. || options.x<=0. || options.y<=0. {return;}
    // patches.wgsl reserves tiles [49152,65536) for the bed. Each
    // occupied quad_bvh leaf stores eight triangles of three words.
    let tile=49152u+id.x/8u;
    let node=2u*(65536u+tile);
    if QuadBvh[node].w==0u {return;}
    let first=QuadBvh[node-1u].w&0x3fffffffu;
    let k=first+3u*(id.x%8u);
    let a=QuadBvh[k];
    let b=QuadBvh[k+1u];
    let c=QuadBvh[k+2u];
    if BedCut[a.w-150721u]+BedCut[b.w-150721u]+BedCut[c.w-150721u]<0. {
        QuadBvh[k+1u]=a;
    }
}
