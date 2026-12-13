// The native frame uses the unfiltered center for the sharp lobe and a
// half-resolution tent reconstruction for the broad lobe, including odd sizes.
@group(1) @binding(0) var BloomUpHalf:texture_2d<f32>;
@group(1) @binding(1) var hdr_tex:texture_2d<f32>;
@vertex fn screen(@builtin(vertex_index) i:u32)->@builtin(position) vec4f {
    return vec4f(array(vec2f(-1,-1),vec2f(3,-1),vec2f(-1,3))[i],0,1);
}
fn filmTap(p:vec2i)->vec3f {
    return textureLoad(BloomUpHalf,clamp(p,vec2i(0),vec2i(textureDimensions(BloomUpHalf))-1),0).rgb;
}
@fragment fn present(@builtin(position) px:vec4f)->@location(0) vec4f {
    let c=textureLoad(hdr_tex,vec2i(px.xy),0).rgb;
    if {{RAW}}() {return vec4f(saturate(c),1.);}
    let q=px.xy*vec2f(textureDimensions(BloomUpHalf))/vec2f(textureDimensions(hdr_tex))-.5;
    let p=vec2i(floor(q));
    let f=fract(q);
    let glow=mix(mix(filmTap(p),filmTap(p+vec2i(1,0)),f.x),
                 mix(filmTap(p+vec2i(0,1)),filmTap(p+1),f.x),f.y);
    let scene=mix(c,glow,saturate(f32({{SCATTER}})));
    // AgX rolls a saturated lamp toward its white core. Hold the black
    // floor and chroma of the unlit side when adding contrast around grey.
    let film={{DISPLAY}}(max(scene*1.36,vec3f(0)));
    let y=dot(film,vec3f(.2126,.7152,.0722));
    let rich=mix(vec3f(y),film,1.16);
    let print=pow(max((rich-.002)/.998,vec3f(0)),vec3f(1.19));
    return vec4f(saturate(print),1.);
}
