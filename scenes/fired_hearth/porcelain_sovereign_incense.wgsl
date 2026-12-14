{{NOISE}}
{{PLUME}}
@group(2) @binding(0) var hdr_tex: texture_2d<f32>;
@group(2) @binding(1) var vis_tex: texture_2d<u32>;
@vertex fn screen(@builtin(vertex_index) i:u32)->@builtin(position) vec4f {
    return vec4f(array(vec2f(-1,-1),vec2f(3,-1),vec2f(-1,3))[i],0,1);
}
@fragment fn offering(@builtin(position) px:vec4f)->@location(0) vec4f {
    let pixel=vec2i(px.xy);
    let src=textureLoad(hdr_tex,pixel,0);
    if {{ENABLED}}u==0u {return src;}
    let hit=textureLoad(vis_tex,pixel,0).xy;
    let end=select(bitcast<f32>(hit.y),40.,hit.x==LOFT_EMPTY);
    let ray=loft_ray(px.xy);
    let rig={{CONTROLS}}();
    // Back to front when the offerings overlap in profile.
    let side=select(-1.,1.,ray.x>0.);
    var color=src.rgb;
    for(var i=0;i<2;i++) {
        let s=select(side,-side,i==1);
        let pose={{POSE}}();
        let base=vec3f(.65+2.1398*s,4.704-2.6*pose.x,.0598+2.6*pose.y);
        let layer=incense_volume(frame.eye.xyz-base,ray,end,frame.eye.w,3.7*s,rig);
        color=layer.rgb+color*layer.a;
    }
    return vec4f(color,src.a);
}
