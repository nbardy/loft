@group(3) @binding(0) var Plate:texture_2d<f32>;
@vertex fn screen(@builtin(vertex_index) i:u32)->@builtin(position) vec4f {
    return vec4f(array(vec2f(-1,-1),vec2f(3,-1),vec2f(-1,3))[i],0,1);
}
@fragment fn expose(@builtin(position) p:vec4f)->@location(0) vec4f {
    return textureLoad(Plate,vec2i(p.xy),0);
}
