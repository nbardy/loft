// Upgraded Cinema print pass:
//   - Adaptive denoiser relaxation (Lens[16].z): keeps micro-grain sharp on high-SPP pixels.
//   - Channel 7 (Lens[0].y == 7): Inferno sample-count heatmap normalized by Lens[16].w (maxSpp).
//     Channel 8 (Lens[0].y == 8): Raw exact normalized sample count in R=G=B for automated telemetry.
{{VIEW}}
{{ADAPTIVE}}
@group(2) @binding(0) var<storage,read> CinemaDiffuse:array<vec4f>;
@group(2) @binding(1) var<storage,read> CinemaGlossy:array<vec4f>;
@group(2) @binding(2) var<storage,read> CinemaAlbedo:array<vec4f>;
@group(2) @binding(3) var<storage,read> CinemaF0:array<vec4f>;
@group(2) @binding(4) var<storage,read> CinemaKey:array<vec4f>;
@group(3) @binding(0) var DiffuseB:texture_2d<f32>;
@group(3) @binding(1) var GlossyB:texture_2d<f32>;

@fragment fn printPlate(@builtin(position) p:vec4f)->@location(0) vec4f {
    let q=vec2i(p.xy);
    let i=u32(q.x)+frame.size.x*u32(q.y);
    let direct=CinemaKey[i].rgb;
    let channel=i32(Lens[0].y);
    if channel>0 && channel<5 {return vec4f(direct,1.);}
    let count=f32(bitcast<u32>(CinemaF0[i].w));
    let maxSpp=max(1.,Lens[16].w);
    if channel==7 {
        return vec4f(adaptive_inferno(count/maxSpp),1.);
    }
    if channel==8 {
        return vec4f(vec3f(saturate(count/maxSpp)),1.);
    }
    let raw=adaptive_raw_relax(Lens[12].y,Lens[16].z,count);
    let d=mix(textureLoad(DiffuseB,q,0).rgb*max(vec3f(.04),CinemaAlbedo[i].rgb),CinemaDiffuse[i].rgb,raw);
    let s=mix(textureLoad(GlossyB,q,0).rgb*max(vec3f(.04),CinemaF0[i].rgb),CinemaGlossy[i].rgb,raw);
    if channel>=5 {
        let energy=select(d,s,channel==5);
        return vec4f(sqrt(energy/(.18+energy)),1.);
    }
    let mask=u32(Lens[10].w);
    let diffuse=select(d,vec3f(0.),(mask&2u)!=0u);
    let glossy=select(s,vec3f(0.),(mask&1u)!=0u);
    let rgb=direct+diffuse+glossy;
    if Lens[20].x==3. {
        // Guard the shared film's saturation before its glare pyramid. One
        // common gain leaves RGB ratios intact. Unit slope up to 1.8 scene
        // linear, asymptote at 5.0 (film maps 5 to .985 before sRGB).
        let peak=max(rgb.x,max(rgb.y,rgb.z));
        let excess=max(0.,peak-1.8);
        return vec4f(rgb*((1.8+excess/(1.+excess/3.2))/(1.8+excess)),1.);
    }
    return vec4f(rgb,1.);
}
