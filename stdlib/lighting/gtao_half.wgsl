{{GTAO}}
@fragment fn fs_half(@builtin(position) pos:vec4f)->@location(0) vec4f {
    let pt=clamp(vec2i(pos.xy*2),vec2i(0),vec2i(textureDimensions(hdr_tex))-1);
    let c=textureLoad(hdr_tex,pt,0); let depth=gtao_sample(pt).w;
    let shaded=gtao_color(vec4f(vec2f(pt)+0.5,pos.zw));
    return vec4f((shaded.rgb+0.0001)/(c.rgb+0.0001),depth);
}
