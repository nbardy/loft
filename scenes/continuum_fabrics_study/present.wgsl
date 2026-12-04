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
        rgb *= .84;
        rgb = saturate(rgb*(2.51*rgb+.03)/(rgb*(2.43*rgb+.59)+.14));
    }
    // The material targets linear RGB. PNG is a display-space artifact.
    if channel<=1u {
        rgb = select(12.92*rgb,1.055*pow(max(rgb,vec3f(0)),vec3f(1./2.4))-.055,rgb>vec3f(.0031308));
    }
    return vec4f(rgb,1.);
}
