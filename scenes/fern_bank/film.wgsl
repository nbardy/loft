@group(3) @binding(0) var Exposure:texture_2d<f32>;
@group(1) @binding(0) var<storage,read> Controls:array<vec4f>;
@vertex fn screen(@builtin(vertex_index) i:u32)->@builtin(position) vec4f {
    return vec4f(f32(i&1u)*4.-1.,f32(i&2u)*2.-1.,0.,1.);
}
@fragment fn develop(@builtin(position) p:vec4f)->@location(0) vec4f {
    let c=textureLoad(Exposure,vec2i(p.xy),0).rgb;
    let mode=u32(round(Controls[5].x));
    if mode==0u || mode==2u || mode==6u || mode==7u || mode==15u || mode==18u {
        return vec4f({{DISPLAY}}(c*exp2(Controls[3].w)),1.);
    }
    if mode==16u {
        let s=round(c*255.)/255.;
        return vec4f(select(s/12.92,pow((s+.055)/1.055,vec3f(2.4)),s>vec3f(.04045)),1.);
    }
    return vec4f(c,1.);
}
