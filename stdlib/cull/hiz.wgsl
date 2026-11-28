// Standard [0,1] device depth, clear = 1. Bind each destination as a single
// r32float mip view. For reduction, bind only the immediately preceding mip
// as ParentDepth (level 0 relative to the view). Issue one dispatch per mip.
@group(3) @binding(0) var ParentDepth: texture_2d<f32>;
@group(3) @binding(1) var HiZMip: texture_storage_2d<r32float, write>;
@group(3) @binding(2) var SceneDepth: texture_depth_2d;

@compute @workgroup_size(8, 8) fn seed_hiz(@builtin(global_invocation_id) id: vec3u) {
    if any(id.xy >= textureDimensions(HiZMip)) { return; }
    textureStore(HiZMip, id.xy, vec4f(textureLoad(SceneDepth, id.xy, 0)));
}

@compute @workgroup_size(8, 8) fn reduce_hiz(@builtin(global_invocation_id) id: vec3u) {
    let size = textureDimensions(HiZMip);
    if any(id.xy >= size) { return; }
    let parent = textureDimensions(ParentDepth);
    let first = 2u * id.xy;
    // Hardware mip sizes floor-divide. The last footprint owns the unpaired
    // row/column, including their shared corner for an odd-by-odd parent.
    let end = select(first + 2u, parent, id.xy + 1u == size);
    var farthest = 0.0;
    for (var y = first.y; y < end.y; y++) {
        for (var x = first.x; x < end.x; x++) {
            farthest = max(farthest, textureLoad(ParentDepth, vec2u(x, y), 0).x);
        }
    }
    textureStore(HiZMip, id.xy, vec4f(farthest));
}
