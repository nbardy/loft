@group(1) @binding(0) var<storage,read> Tracked: array<u32>;
@group(1) @binding(1) var Four: texture_multisampled_2d<f32>;
@vertex fn vs(@builtin(vertex_index) i: u32) -> @builtin(position) vec4f {
    let p = array(vec2f(-1.0, -1.0), vec2f(3.0, -1.0), vec2f(-1.0, 3.0));
    return vec4f(p[i], 0.5, 1.0);
}
@fragment fn triangle() -> @location(0) vec4f {
    return vec4f(0.18, 0.5, f32(Tracked[0]) / 97.0, 1.0);
}
@fragment fn display(@builtin(position) p: vec4f) -> @location(0) vec4f {
    let i = vec2i(p.xy);
    return 0.25 * (textureLoad(Four,i,0) + textureLoad(Four,i,1) + textureLoad(Four,i,2) + textureLoad(Four,i,3));
}
