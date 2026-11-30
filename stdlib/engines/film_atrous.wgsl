@vertex fn screen(@builtin(vertex_index) i:u32)->@builtin(position) vec4f {
    return vec4f(array<vec2f,3>(vec2f(-1,-1),vec2f(3,-1),vec2f(-1,3))[i],0,1);
}
@group(1) @binding(0) var {{INPUT}}:texture_2d<f32>;
@group(1) @binding(1) var<storage,read> NormalDepth:array<vec4f>;
@group(1) @binding(2) var<storage,read> AlbedoMoment:array<vec4f>;
@fragment fn filter_film(@builtin(position) px:vec4f)->@location(0) vec4f {
    let p=vec2i(px.xy);let size=vec2i(frame.size.xy);let i=p.x+p.y*size.x;
    let cg=NormalDepth[i];let ca=AlbedoMoment[i].rgb;let c=textureLoad({{INPUT}},p,0);
    let Y=vec3f(.2126,.7152,.0722);let yc=dot(c.rgb,Y);
    let kernel=array<f32,5>(1,4,6,4,1);let stride={{STRIDE}};
    var rgb=vec3f(0);var norm=0.0;var variance=0.0;var scatter=0.0;var noise=0.0;
    for(var y=-2;y<=2;y++){for(var x=-2;x<=2;x++){
        let q=clamp(p+vec2i(x,y)*stride,vec2i(0),size-1);let j=q.x+q.y*size.x;
        let b=textureLoad({{INPUT}},q,0);let g=NormalDepth[j];let a=AlbedoMoment[j].rgb;
        let reliable=min(length(cg.xyz),length(g.xyz));
        let z=abs(cg.w-g.w)/(0.025+.015*cg.w*f32(stride)+2*(1-min(1.0,reliable)));
        let n=dot(cg.xyz-g.xyz,cg.xyz-g.xyz)*5*reliable;
        let albedo=length(a-ca)/(.075+.3*length(ca));
        let residual=abs(dot(b.rgb,Y)-yc)/(2.4*sqrt(max(0.0,c.w+b.w))+.05*(1+yc));
        let w=kernel[x+2]*kernel[y+2]*exp(-z-n-albedo-residual);
        rgb+=w*b.rgb;variance+=w*w*b.w;norm+=w;
        let delta=dot(b.rgb,Y)-yc;scatter+=w*delta*delta;noise+=w*b.w;
    }}
    let filtered=rgb/norm;
    // Local Wiener shrinkage: only the neighbourhood variance exceeding
    // Monte Carlo uncertainty is evidence of a resolved radiance feature.
    let delta=dot(filtered,Y)-yc;
    let signal=max(0.0,scatter/norm-delta*delta-noise/norm);
    // A dark pixel can sample zero contributing paths and report zero variance.
    // Neighbour uncertainty and the squared innovation temper that false confidence.
    let uncertainty=max(c.w,noise/norm);
    let keep=signal/max(signal+3*uncertainty+delta*delta,1e-8);
    let wc=36.0/norm;let smooth_var=variance/(norm*norm);
    // Include the covariance of the centre with the filtered estimate.
    let v=(1-keep)*(1-keep)*smooth_var+(keep*keep+2*keep*(1-keep)*wc)*c.w;
    return vec4f(mix(filtered,c.rgb,keep),v);
}
