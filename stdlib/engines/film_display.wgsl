@group(1) @binding(0) var<storage,read> Exposure:array<vec4f>;
@group(1) @binding(1) var FilmGuide:texture_2d<f32>;
@vertex fn screen(@builtin(vertex_index) i:u32)->@builtin(position) vec4f {
    return vec4f(array<vec2f,3>(vec2f(-1,-1),vec2f(3,-1),vec2f(-1,3))[i],0,1);
}
@fragment fn display(@builtin(position) px:vec4f)->@location(0) vec4f {
    let i=u32(px.y)*frame.size.x+u32(px.x); let s=Exposure[i];
    var h=i*747796405u+2891336453u; h=((h>>((h>>28u)+4u))^h)*277803737u; h=(h>>22u)^h;
    let g=sqrt(-2*log(max(0.0001,f32(h&65535u)/65536)))*cos(6.283185*f32(h>>16u)/65536);
    let center=vec2i(px.xy);let guide=textureLoad(FilmGuide,center,0);let limit=vec2i(frame.size.xy)-1;
    var sum=vec3f(0);var norm=0.0;
    // Bilateral radiance filtering in demodulated space preserves native
    // albedo detail. Defocused surfaces use colour guidance only.
    let rho=max(vec3f(0.045),guide.rgb);
    let focus=exp(-0.62*abs(guide.w-f32({{FOCUS_DISTANCE}})));
    let center_mean=s.rgb/max(1.0,s.w);let luma=vec3f(0.2126,0.7152,0.0722);
    for(var y=-2;y<=2;y++){for(var x=-2;x<=2;x++){
        let q=clamp(center+vec2i(x,y),vec2i(0),limit);let h=textureLoad(FilmGuide,q,0);
        let v=Exposure[u32(q.y)*frame.size.x+u32(q.x)];let rgb=v.rgb/max(1.0,v.w);
        let depth=min(16.0,abs(h.w-guide.w)/max(0.032,0.032*guide.w));
        let col=abs(log((dot(rgb,luma)+0.018)/(dot(center_mean,luma)+0.018)));
        let w=exp(-0.28*f32(x*x+y*y)-depth*focus-0.48*col*col-2.6*length(h.rgb-guide.rgb)*focus);
        sum+=w*rgb*mix(vec3f(1),clamp(rho/max(h.rgb,vec3f(0.045)),vec3f(0.44),vec3f(2.25)),focus*0.82);norm+=w;
    }}
    let mean=sum/max(norm,0.0001);
    return vec4f({{GRADE}}(max(vec3f(0),mean+sqrt(0.000095*mean+0.00000009)*g)),1);
}
