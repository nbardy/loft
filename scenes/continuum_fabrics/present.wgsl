@group(2) @binding(0) var FabricHdr: texture_2d<f32>;

@vertex fn screen(@builtin(vertex_index) i: u32) -> @builtin(position) vec4f {
    return vec4f(array(vec2f(-1,-1),vec2f(3,-1),vec2f(-1,3))[i],0,1);
}

@fragment fn present(@builtin(position) px: vec4f) -> @location(0) vec4f {
    let hdr = textureLoad(FabricHdr,vec2i(px.xy),0);
    let bad = any((bitcast<vec4u>(hdr)&vec4u(0x7f800000u))==vec4u(0x7f800000u));
    if {{AUDIT}}()==1. {
        let flags = u32(hdr.a);
        return vec4f(f32(bad),f32((flags&1u)!=0u),f32((flags&2u)!=0u),1.);
    }
    if bad { return vec4f(1,0,1,1); }
    let channel = u32({{CAMERA}}().w);
    var rgb = hdr.rgb;
    if channel==0u {
        rgb *= .64;
        rgb = saturate(rgb*(2.51*rgb+.03)/(rgb*(2.43*rgb+.59)+.14));
    }
    // Loft renders the Swapchain as sRGB. Invert that transfer for the
    // numeric AOVs and probes so their PNG bytes retain the authored values.
    if channel>=2u {
        rgb = select(rgb/12.92,pow(max((rgb+.055)/1.055,vec3f(0)),vec3f(2.4)),rgb>vec3f(.04045));
    }
    return vec4f(rgb,1.);
}
