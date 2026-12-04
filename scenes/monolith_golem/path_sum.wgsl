@group(1) @binding(0) var TransportHdr: texture_2d<f32>;
@group(1) @binding(1) var<storage,read_write> PathSums: array<vec4f>;
@compute @workgroup_size(8,8) fn accumulate(@builtin(global_invocation_id) id: vec3u) {
    if any(id.xy>=frame.size.xy) { return; }
    let i = id.y*frame.size.x+id.x;
    if i>=arrayLength(&PathSums) { return; }
    let batch = round({{SAMPLE_INDEX}}());
    let sample = textureLoad(TransportHdr,id.xy,0).rgb;
    if batch<=1. { PathSums[i] = vec4f(sample,1); return; }
    let old = PathSums[i];
    if old.w==batch { return; }
    // Surface any missing path in the existing pre-display HDR audit.
    let total = select(vec3f(bitcast<f32>(0x7fc00000u)),old.rgb+sample,old.w==batch-1.);
    PathSums[i] = vec4f(total,batch);
}
