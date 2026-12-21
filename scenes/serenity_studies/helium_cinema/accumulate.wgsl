// Resolve the completed exposure into the split denoiser inputs once.
{{HISTORY}}
@group(1) @binding(0) var<storage,read> Exposure:array<vec4u>;
@group(1) @binding(1) var<storage,read> Paths:array<CineHistory>;
@group(1) @binding(2) var<storage,read_write> CinemaDiffuse:array<vec4f>;
@group(1) @binding(3) var<storage,read_write> CinemaGlossy:array<vec4f>;
@group(1) @binding(4) var<storage,read_write> CinemaAlbedo:array<vec4f>;
@group(1) @binding(5) var<storage,read_write> CinemaF0:array<vec4f>;
@group(1) @binding(6) var<storage,read_write> CinemaGeometry:array<vec4f>;
@group(1) @binding(7) var<storage,read_write> CinemaKey:array<vec4f>;

fn cineMix(a:CineHistory,b:CineHistory,t:f32)->CineHistory {
    var out=a;
    if t>.5 {out=b;}
    out.diffuse=mix(a.diffuse,b.diffuse,t);
    out.glossy=mix(a.glossy,b.glossy,t);
    out.key=mix(a.key,b.key,t);
    return out;
}
fn cineRead(id:vec2u,i:u32)->CineHistory {
    let pitch=Exposure[0].y;
    if pitch<=1u {return Paths[i];}
    let grid=frame.size.xy;
    let end=(grid-1u)/pitch;
    let q=clamp((vec2f(id)+.5)/f32(pitch)-.5,vec2f(0.),vec2f(end));
    let a=vec2u(q)*pitch;
    let b=min(end,vec2u(q)+1u)*pitch;
    let f=fract(q);
    return cineMix(
        cineMix(Paths[a.y*grid.x+a.x],Paths[a.y*grid.x+b.x],f.x),
        cineMix(Paths[b.y*grid.x+a.x],Paths[b.y*grid.x+b.x],f.x),f.y);
}

@compute @workgroup_size(8,8)
fn accumulate(@builtin(global_invocation_id) id:vec3u) {
    if any(id.xy>=frame.size.xy) {return;}
    let i=id.x+id.y*frame.size.x;
    if i>=arrayLength(&Paths) {return;}
    let r=cineRead(id.xy,i);
    CinemaKey[i]=r.key;
    CinemaDiffuse[i]=r.diffuse;
    CinemaGlossy[i]=r.glossy;
    CinemaGeometry[i]=r.geometry;
    CinemaAlbedo[i]=r.albedo;
    CinemaF0[i]=vec4f(r.f0,bitcast<f32>(u32(r.state.x)));
}
