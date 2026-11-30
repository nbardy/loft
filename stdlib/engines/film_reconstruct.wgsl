@vertex fn screen(@builtin(vertex_index) i:u32)->@builtin(position) vec4f {
    return vec4f(array<vec2f,3>(vec2f(-1,-1),vec2f(3,-1),vec2f(-1,3))[i],0,1);
}
@group(1) @binding(0) var FilmB:texture_2d<f32>;
@group(1) @binding(1) var FilmGuide:texture_2d<f32>;
@fragment fn present(@builtin(position) px:vec4f)->@location(0) vec4f {
    let center=vec2i(px.xy);let hi=vec2i(frame.size.xy)-1;var L=vec3f(0);
    // Separable pixel-aperture reconstruction in linear light. Evaluate the
    // properly remodulated irradiance at each tap before applying the display.
    let taps=array<f32,3>(.16,.68,.16);
    for(var y=-1;y<=1;y++){for(var x=-1;x<=1;x++){
        let p=clamp(center+vec2i(x,y),vec2i(0),hi);
        L+=taps[x+1]*taps[y+1]*textureLoad(FilmB,p,0).rgb*textureLoad(FilmGuide,p,0).rgb;
    }}
    return vec4f({{GRADE}}(L),1);
}
