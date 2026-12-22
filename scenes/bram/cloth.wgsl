@group(1) @binding(0) var<storage,read> Predictions:array<vec4f>;
@group(1) @binding(1) var<storage,read> Reference:array<vec4f>;
@vertex fn screen(@builtin(vertex_index) i:u32)->@builtin(position) vec4f {
    return vec4f(array(vec2f(-1,-1),vec2f(3,-1),vec2f(-1,3))[i],0,1);
}
@fragment fn compare(@builtin(position) p:vec4f)->@location(0) vec4f {
    let i=u32(p.x)+19u*u32(p.y);
    let ok=Reference[i].w==1. && all(abs(Predictions[i]-Reference[i])<vec4f(.0002));
    return vec4f(select(vec3f(1,0,0),vec3f(0,1,0),ok),1.);
}
