@vertex fn screen(@builtin(vertex_index) i:u32) -> @builtin(position) vec4f {
    return vec4f(array(vec2f(-1,-1),vec2f(3,-1),vec2f(-1,3))[i],0,1);
}
@group(2) @binding(0) var hdr_tex: texture_2d<f32>;
@fragment fn film(@builtin(position) px:vec4f)->@location(0) vec4f {
    let hdr=textureLoad(hdr_tex,vec2i(px.xy),0);
    var c=hdr.rgb;
    if hdr.a==0. {
        let ndc=px.xy/vec2f(frame.size.xy)*vec2f(2,-2)+vec2f(-1,1);
        let far=frame.inv_view_proj*vec4f(ndc,1,1);
        c={{SKY}}(normalize(far.xyz/far.w-frame.eye.xyz),normalize(frame.sun.xyz));
    }
    if {{NORMALS}}u==1u {return vec4f(c,1);}
    let uv=(px.xy-.5*vec2f(frame.size.xy))/f32(frame.size.y);
    let x=c*f32({{EXPOSURE}})*(1.-.175*dot(uv,uv));
    // Match value and slope at the knee, leaving headroom for metal glints.
    let y=x*(1.+.17*x)/(.92+.693*x);
    let hi=max(y-.69,vec3f(0));
    return vec4f(max(vec3f(0),min(y,vec3f(.69))+.267*hi/(.267+hi)-.002),1);
}
