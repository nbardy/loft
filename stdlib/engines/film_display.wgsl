@vertex fn screen(@builtin(vertex_index) i:u32)->@builtin(position) vec4f {
    return vec4f(array<vec2f,3>(vec2f(-1,-1),vec2f(3,-1),vec2f(-1,3))[i],0,1);
}
@group(1) @binding(0) var<storage,read> Exposure:array<vec4f>;
@group(1) @binding(1) var<storage,read> AlbedoMoment:array<vec4f>;
@group(1) @binding(2) var FilmGuide:texture_2d<f32>;
@fragment fn demodulate(@builtin(position) px:vec4f)->@location(0) vec4f {
    let i=u32(px.y)*frame.size.x+u32(px.x);let s=Exposure[i];let g=AlbedoMoment[i];
    let rgb=s.rgb/max(s.w,1);let Y=dot(rgb,vec3f(.2126,.7152,.0722));
    let rho=textureLoad(FilmGuide,vec2i(px.xy),0).rgb;let lum=max(dot(rho,vec3f(.2126,.7152,.0722)),.055);
    return vec4f(rgb/rho,max(0.0,g.w-Y*Y)/(max(1.0,s.w-1)*lum*lum));
}
