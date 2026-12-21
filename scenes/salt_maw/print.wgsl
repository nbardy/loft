//@import "../../stdlib/core/frame_uniform.wgsl" as camera
@group(3) @binding(1) var Z:texture_depth_2d;
// Colour attachments load their prior contents. Depth clears every frame.
@group(3) @binding(0) var Plate:texture_2d<f32>;
@vertex fn screen(@builtin(vertex_index) i:u32)->@builtin(position) vec4f {
    return vec4f(array(vec2f(-1,-1),vec2f(3,-1),vec2f(-1,3))[i],0,1);
}
@fragment fn print_plate(@builtin(position) p:vec4f)->@location(0) vec4f {
    let px=textureLoad(Plate,vec2i(p.xy),0);
    let sky=vec3f(.30,.29,.27)*(.55+.6*p.y/f32(camera::frame.size.y));
    return vec4f(select(sky,px.xyz,textureLoad(Z,vec2i(p.xy),0)<1.),1);
}
