@group(1) @binding(0) var Hall:texture_2d<f32>;
@vertex fn screen(@builtin(vertex_index) i:u32)->@builtin(position) vec4f {
    return vec4f(array<vec2f,3>(vec2f(-1,-1),vec2f(3,-1),vec2f(-1,3))[i],0,1);
}
@fragment fn print_color(@builtin(position) p:vec4f)->@location(0) vec4f {
    let a=vec2i(p.xy)*2;
    var c=vec3f(0);
    for(var i=0;i<4;i++){
        let v=textureLoad(Hall,a+vec2i(i%2,i/2),0);
        c+=mix(vec3f(1.9,2.21,2.6),v.rgb,v.a)*.25;
    }
    let uv=vec2f(a)/vec2f(textureDimensions(Hall))-.5;
    return vec4f({{DISPLAY}}(c*(1.21-.97*dot(uv,uv))),1);
}
