@group(1) @binding(0) var<storage,read> AlbedoMoment:array<vec4f>;
@group(1) @binding(1) var<storage,read> NormalDepth:array<vec4f>;
@vertex fn screen(@builtin(vertex_index) i:u32)->@builtin(position) vec4f {
    return vec4f(array<vec2f,3>(vec2f(-1,-1),vec2f(3,-1),vec2f(-1,3))[i],0,1);
}
@fragment fn guide(@builtin(position) px:vec4f)->@location(0) vec4f {
    let p=vec2i(px.xy);let size=vec2i(frame.size.xy);let i=p.y*size.x+p.x;
    let cg=NormalDepth[i];let ca=AlbedoMoment[i].rgb;
    // Opposite normals and sky misses shorten the mean normal. At these mixed
    // pixels a raw stochastic guide would reintroduce aperture noise after filtering.
    let mixed=1-smoothstep(.49,.93,length(cg.xyz));var sum=ca;var count=1.0;
    if mixed>.01 {for(var y=-2;y<=2;y++){for(var x=-2;x<=2;x++){
        let q=clamp(p+vec2i(x,y),vec2i(0),size-1);let j=q.y*size.x+q.x;let g=NormalDepth[j];
        let w=exp(-.30*f32(x*x+y*y)-abs(g.w-cg.w)/(.08+mixed*(.18*cg.w+1.4)));
        sum+=w*AlbedoMoment[j].rgb;count+=w;
    }}}
    return vec4f(max(vec3f(.055),mix(ca,sum/count,mixed)),1);
}
