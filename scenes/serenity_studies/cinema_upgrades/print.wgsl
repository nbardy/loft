// Upgraded Cinema print pass:
//   - Adaptive denoiser relaxation (Lens[16].z): keeps micro-grain sharp on high-SPP pixels.
//   - Channel 7 (Lens[0].y == 7): Inferno sample-count heatmap normalized by Lens[16].w (maxSpp).
//     Channel 8 (Lens[0].y == 8): Raw exact normalized sample count in R=G=B for automated telemetry.
{{VIEW}}
@group(2) @binding(0) var<storage,read> CinemaDiffuse:array<vec4f>;
@group(2) @binding(1) var<storage,read> CinemaGlossy:array<vec4f>;
@group(2) @binding(2) var<storage,read> CinemaAlbedo:array<vec4f>;
@group(2) @binding(3) var<storage,read> CinemaF0:array<vec4f>;
@group(2) @binding(4) var<storage,read> CinemaKey:array<vec4f>;
@group(3) @binding(0) var DiffuseB:texture_2d<f32>;
@group(3) @binding(1) var GlossyB:texture_2d<f32>;

fn inferno(tIn:f32)->vec3f {
    let t=saturate(tIn);
    let c0=vec3f(.05,.04,.16);
    let c1=vec3f(.34,.06,.43);
    let c2=vec3f(.73,.21,.33);
    let c3=vec3f(.97,.55,.10);
    let c4=vec3f(.99,.96,.68);
    if t<.25 {return mix(c0,c1,t*4.);}
    if t<.50 {return mix(c1,c2,(t-.25)*4.);}
    if t<.75 {return mix(c2,c3,(t-.50)*4.);}
    return mix(c3,c4,(t-.75)*4.);
}

@fragment fn printPlate(@builtin(position) p:vec4f)->@location(0) vec4f {
    let q=vec2i(p.xy);
    let i=u32(q.x)+frame.size.x*u32(q.y);
    let direct=CinemaKey[i].rgb;
    let channel=i32(Lens[0].y);
    if channel>0 && channel<5 {return vec4f(direct,1.);}
    let count=f32(bitcast<u32>(CinemaF0[i].w));
    let maxSpp=max(1.,Lens[16].w);
    if channel==7 {
        return vec4f(inferno(count/maxSpp),1.);
    }
    if channel==8 {
        return vec4f(vec3f(saturate(count/maxSpp)),1.);
    }
    let rawRelax=Lens[16].z*smoothstep(24.,72.,count);
    let raw=saturate(max(Lens[12].y,rawRelax));
    let d=mix(textureLoad(DiffuseB,q,0).rgb*max(vec3f(.04),CinemaAlbedo[i].rgb),CinemaDiffuse[i].rgb,raw);
    let s=mix(textureLoad(GlossyB,q,0).rgb*max(vec3f(.04),CinemaF0[i].rgb),CinemaGlossy[i].rgb,raw);
    if channel>=5 {
        let energy=select(d,s,channel==5);
        return vec4f(sqrt(energy/(.18+energy)),1.);
    }
    let mask=u32(Lens[10].w);
    let diffuse=select(d,vec3f(0.),(mask&2u)!=0u);
    let glossy=select(s,vec3f(0.),(mask&1u)!=0u);
    return vec4f(direct+diffuse+glossy,1.);
}
