@group(1) @binding(0) var<storage,read> PathSums: array<vec4f>;
@vertex fn screen(@builtin(vertex_index) i:u32) -> @builtin(position) vec4f {
    return vec4f(array(vec2f(-1,-1),vec2f(3,-1),vec2f(-1,3))[i],0,1);
}
@fragment fn resolve(@builtin(position) px:vec4f) -> @location(0) vec4f {
    let i = u32(px.y)*frame.size.x+u32(px.x);
    if i>=arrayLength(&PathSums) { return vec4f(bitcast<f32>(0x7fc00000u)); }
    let sum = PathSums[i];
    return vec4f(sum.rgb/sum.w,1);
}
