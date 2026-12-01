{{FILAMENT}}
@group(1) @binding(0) var hdr_tex:texture_2d<f32>;
@group(1) @binding(1) var GlowUp:texture_2d<f32>;
@vertex fn screen(@builtin(vertex_index) i:u32)->@builtin(position) vec4f {
    return vec4f(array(vec2f(-1,-1),vec2f(3,-1),vec2f(-1,3))[i],0,1);
}
@fragment fn present(@builtin(position) px:vec4f)->@location(0) vec4f {
    let p=vec2i(px.xy);
    let size=vec2i(textureDimensions(GlowUp));
    let q=px.xy*vec2f(size)/vec2f(textureDimensions(hdr_tex))-.5;
    let i=vec2i(floor(q));let f=fract(q);
    let glow=mix(mix(textureLoad(GlowUp,clamp(i,vec2i(0),size-1),0),
                     textureLoad(GlowUp,clamp(i+vec2i(1,0),vec2i(0),size-1),0),f.x),
                 mix(textureLoad(GlowUp,clamp(i+vec2i(0,1),vec2i(0),size-1),0),
                     textureLoad(GlowUp,clamp(i+1,vec2i(0),size-1),0),f.x),f.y).rgb;
    let radiance=mix(textureLoad(hdr_tex,p,0).rgb,glow,.052);
    let display={{DISPLAY}}(radiance);
    // Retain the saturated short-wavelength deficit of the radiator through
    // the AgX shoulder. The look falls away on neutral sky and steam.
    let warm=smoothstep(.35,.91,(radiance.r-radiance.b)/max(.001,radiance.r));
    let purity=clamp(radiance.b/max(.003,radiance.g),0.,1.);
    let look=vec3f(1.,.53+.40*smoothstep(1.,13.,radiance.r),.010+.99*purity);
    return vec4f(display*mix(vec3f(1),look,warm),1);
}
