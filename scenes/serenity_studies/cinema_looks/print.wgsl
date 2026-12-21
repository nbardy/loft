// Stage A — Linear Scene-Referred PBR AOV Grade (Ship vs Planet/Space) BEFORE bloom & tonemap.
// Uses exact multi-sample CinemaGeometry coverage + split Diffuse/Glossy/Direct lobes so the
// spaceship can take a darker, richer, more dramatic contrast curve while the ISS-night planet,
// glowing Firefly bulb, and hot solar specular bevels stay luminous with ZERO edge seams.
//
// Controls:
//   Lens[24] = [shipGamma, shipDiffGain, shipSpecGain, bgGain]  (0,0,0,0 = bit-identical stock)
//   Lens[25] = [shipCoolShadow, shipWarmEmitBoost, shipMidPivot, metalEdgeCool]
{{VIEW}}
{{ADAPTIVE}}
{{GRADE_AOV}}
@group(2) @binding(0) var<storage,read> CinemaDiffuse:array<vec4f>;
@group(2) @binding(1) var<storage,read> CinemaGlossy:array<vec4f>;
@group(2) @binding(2) var<storage,read> CinemaAlbedo:array<vec4f>;
@group(2) @binding(3) var<storage,read> CinemaF0:array<vec4f>;
@group(2) @binding(4) var<storage,read> CinemaGeometry:array<vec4f>;
@group(2) @binding(5) var<storage,read> CinemaKey:array<vec4f>;
@group(3) @binding(0) var DiffuseB:texture_2d<f32>;
@group(3) @binding(1) var GlossyB:texture_2d<f32>;

@fragment fn printPlate(@builtin(position) p:vec4f)->@location(0) vec4f {
    let q=vec2i(p.xy);
    let i=u32(q.x)+frame.size.x*u32(q.y);
    var direct=CinemaKey[i].rgb;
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
    var diffuse=select(d,vec3f(0.),(mask&2u)!=0u);
    var glossy=select(s,vec3f(0.),(mask&1u)!=0u);

    // Stage A: PBR-Aware Linear Ship vs Background Grade via stdlib/post/grade_aov.wgsl
    // (closed-form (metal, base) de-mixer + conductor diffuse bleed guard + Gulbrandsen metallic rim cooling).
    // Returns direct + diffuse + glossy bit-identically when Lens[24].x <= 0.
    return vec4f(grade_aov_ship_stage_a(
        direct,
        diffuse,
        glossy,
        CinemaAlbedo[i].rgb,
        CinemaF0[i].rgb,
        CinemaGeometry[i],
        Lens[24],
        Lens[25]
    ),1.);
}
