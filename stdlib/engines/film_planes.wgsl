@group(1) @binding(0) var<storage,read> Exposure:array<vec4f>;
@group(1) @binding(1) var<storage,read> AlbedoMoment:array<vec4f>;
@group(1) @binding(2) var<storage,read> NormalDepth:array<vec4f>;
@vertex fn screen(@builtin(vertex_index) i:u32)->@builtin(position) vec4f {
    return vec4f(array<vec2f,3>(vec2f(-1,-1),vec2f(3,-1),vec2f(-1,3))[i],0,1);
}
fn word(x:f32)->u32 {
    let sign=(bitcast<u32>(x)>>16u)&32768u;let a=min(65504.,abs(x));
    if a<.00006103515625 {return sign|u32(round(a*16777216.));}
    let bits=bitcast<u32>(a);let rounded=bits+4095u+((bits>>13u)&1u);
    return sign|((rounded-0x38000000u)>>13u);
}
fn srgb_decode(x:vec3f)->vec3f {
    return select(x/12.92,pow((x+.055)/1.055,vec3f(2.4)),x>vec3f(.04045));
}
@fragment fn output(@builtin(position) xy:vec4f)->@location(0) vec4f {
    let i=u32(xy.x)+frame.size.x*u32(xy.y);let sum=Exposure[i];let spp=max(1.,sum.w);
    let plane=u32({{PLANE}}());var c=sum.xyz/spp;
    if plane==0u {return vec4f({{FILM}}(c),1);}
    if plane==7u {let k=u32(sum.w);return vec4f(srgb_decode(vec3f(f32(k&255u),f32(k>>8u),0)/255.),1);}
    if plane>=3u {c=AlbedoMoment[i].xyz/spp;}
    if plane>=5u {let n=NormalDepth[i].xyz/spp;c=n/max(length(n),1e-8);}
    // Exact half-float readback through the pinned CLI's 8-bit sRGB target.
    // Decode the transfer here so attachment conversion writes the desired byte.
    let shift=8u*((plane-1u)%2u);
    let bytes=(vec3u(word(c.r),word(c.g),word(c.b))>>vec3u(shift))&vec3u(255);
    return vec4f(srgb_decode(vec3f(bytes)/255.),1);
}
