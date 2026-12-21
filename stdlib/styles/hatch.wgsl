@group(2) @binding(0) var hdr_tex: texture_2d<f32>;
@group(2) @binding(1) var vis_tex: texture_2d<u32>;

@vertex fn screen(@builtin(vertex_index) i:u32) -> @builtin(position) vec4f {
    return vec4f(array(vec2f(-1,-1), vec2f(3,-1), vec2f(-1,3))[i],0,1);
}
@fragment fn ink(@builtin(position) xy:vec4f) -> @location(0) vec4f {
    let p=vec2i(xy.xy);
    let size=vec2i(textureDimensions(vis_tex));
    let id=textureLoad(vis_tex,p,0).x;
    var c=textureLoad(hdr_tex,p,0).xyz;
    if {{DIAGNOSTIC}}u==1u {
        return vec4f(select(c,vec3f(0),id==0xffffffffu),1);
    }
    if id==0xffffffffu {
        let ndc=(xy.xy/vec2f(size)*2.-1.)*vec2f(1,-1);
        let far=frame.inv_view_proj*vec4f(ndc,1,1);
        let ray=normalize(far.xyz/far.w-frame.eye.xyz);
        c={{SKY}}(ray,normalize(frame.sun.xyz));
    } else {
        // Only the first word is an ID. Including the depth word inks every slope.
        let edge=id!=textureLoad(vis_tex,min(p+vec2i(1,0),size-1),0).x ||
                 id!=textureLoad(vis_tex,min(p+vec2i(0,1),size-1),0).x;
        let y=dot(c,vec3f(.2126,.7152,.0722));
        let period=max(2.,f32({{SPACING}}));
        let first=fract(f32(p.x+p.y)/period)<.5;
        let second=fract(f32(p.x-p.y)/period)<.5;
        if edge || (y<.35 && first) || (y<.12 && second) { c=vec3f(.05,.04,.06); }
    }
    let x=max(c,vec3f(0));
    return vec4f(saturate(x*(2.51*x+.03)/(x*(2.43*x+.59)+.14)),1);
}
