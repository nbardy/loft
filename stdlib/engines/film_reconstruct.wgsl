@group(1) @binding(0) var FilmPrint: texture_2d<f32>;

@vertex fn screen(@builtin(vertex_index) i:u32)->@builtin(position) vec4f {
    return vec4f(array<vec2f,3>(vec2f(-1,-1),vec2f(3,-1),vec2f(-1,3))[i],0,1);
}

@fragment fn present(@builtin(position) px:vec4f)->@location(0) vec4f {
    let center=vec2i(px.xy);
    let limit=vec2i(textureDimensions(FilmPrint))-1;
    var sum=vec3f(0);
    var norm=0.0;
    // Finite pixel response in linear display light, before sRGB encoding.
    for(var y=-2;y<=2;y++){for(var x=-2;x<=2;x++){
        let w=exp(-0.347222*f32(x*x+y*y));
        sum+=w*textureLoad(FilmPrint,clamp(center+vec2i(x,y),vec2i(0),limit),0).rgb;
        norm+=w;
    }}
    return vec4f(mix(textureLoad(FilmPrint,center,0).rgb,sum/norm,0.32),1);
}
