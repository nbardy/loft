@vertex fn screen(@builtin(vertex_index) i:u32)->@builtin(position) vec4f {
    return vec4f(array<vec2f,3>(vec2f(-1,-1),vec2f(3,-1),vec2f(-1,3))[i],0,1);
}
@group(1) @binding(0) var FilmB:texture_2d<f32>;
@group(1) @binding(1) var FilmGuide:texture_2d<f32>;
@fragment fn present(@builtin(position) px:vec4f)->@location(0) vec4f {
    let center=vec2i(px.xy);let hi=vec2i(frame.size.xy)-1;
    // Preserve resolved mineral grains and veins in the quiet interior of a surface.
    // At high-contrast silhouettes integrate the broader coverage kernel. Both
    // kernels have unit DC response and receive remodulated linear radiance.
    let sigma=max(vec2f(.35),vec2f(.38,1.90)*(f32(frame.size.y)/2160.));
    let widths=2*sigma*sigma;var fine=vec3f(0);var broad=vec3f(0);var sum=vec2f(0);
    var low=1e10;var high=0.;
    for(var y=-4;y<=4;y++){for(var x=-4;x<=4;x++){
        let p=clamp(center+vec2i(x,y),vec2i(0),hi);
        let L=textureLoad(FilmB,p,0).rgb*textureLoad(FilmGuide,p,0).rgb;
        let w=exp(-f32(x*x+y*y)/widths);fine+=L*w.x;broad+=L*w.y;sum+=w;
        if abs(x)<=2 && abs(y)<=2 {let Y=dot(L,vec3f(.2126,.7152,.0722));low=min(low,Y);high=max(high,Y);}
    }}
    let C=(high-low)/(.02+high+low);
    return vec4f({{GRADE}}(mix(fine/sum.x,broad/sum.y,smoothstep(.24,.67,C))),1);
}
