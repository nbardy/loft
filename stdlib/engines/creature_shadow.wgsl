// Use the light frame supplied by Loft for a ShadowMap attachment.
// clip coordinates interpolate directly across the full-screen triangle.
struct LightVertex {
    @builtin(position) pos:vec4f,
    @location(0) ndc:vec2f,
}
@vertex fn lightScreen(@builtin(vertex_index) i:u32)->LightVertex {
    let xy=array(vec2f(-1,-1),vec2f(3,-1),vec2f(-1,3))[i];
    return LightVertex(vec4f(xy,0,1),xy);
}
@fragment fn castLight(input:LightVertex)->@builtin(frag_depth) f32 {
    let start=frame.inv_view_proj*vec4f(input.ndc,0,1);
    let ro=start.xyz/start.w;
    let rd=-normalize(frame.sun.xyz);
    let ray=localDir(rd);
    let eye=localPoint(ro);
    let span=2.*length(frame.inv_view_proj[0].xyz);
    var t=0.;
    var hit=false;
    for(var i=0;i<240;i++){
        let q=eye+ray*t;
        if t>span || q.y<0. {break;}
        let d=scene(q).x;
        if d<.00055 { hit=true; break; }
        t+=.49*d;
    }
    // WebGPU still requires a depth return after discard for helper lanes.
    if !hit {discard;}
    return (frame.view_proj*vec4f(ro+rd*t,1)).z;
}
