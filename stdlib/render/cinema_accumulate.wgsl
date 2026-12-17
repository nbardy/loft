// SPDX-License-Identifier: Apache-2.0
// The sampling kernel can use a BVH, lamps, indices and material atlases
// without also binding six output buffers. See cinema_surface.cinePack.
struct CineRecord {
    d:vec3f, material:u32, s:vec3f, shape:u32, key:vec3f, depth:u32,
}
@group(1) @binding(0) var<storage,read> Paths:array<CineRecord>;
@group(1) @binding(1) var<storage,read> Exposure:array<vec4u>;
@group(1) @binding(2) var<storage,read_write> CinemaDiffuse:array<vec4f>;
@group(1) @binding(3) var<storage,read_write> CinemaGlossy:array<vec4f>;
@group(1) @binding(4) var<storage,read_write> CinemaAlbedo:array<vec4f>;
@group(1) @binding(5) var<storage,read_write> CinemaF0:array<vec4f>;
@group(1) @binding(6) var<storage,read_write> CinemaGeometry:array<vec4f>;
@group(1) @binding(7) var<storage,read_write> CinemaKey:array<vec4f>;
fn moment(c:vec3f)->vec4f {
    let y=dot(c,vec3f(.2126,.7152,.0722));
    return vec4f(c,y*y);
}
fn finiteLight(c:vec3f)->vec3f {
    return select(vec3f(0.),clamp(c,vec3f(0.),vec3f(65000.)),all(abs(c)<vec3f(1.e20)));
}
// Exposure.y is the distance between traced sites, zero or one for a
// regular film. Interpolate radiance for a moving camera, keeping the
// closest site's discrete geometric and material guides.
fn cineMix(a:CineRecord,b:CineRecord,t:f32)->CineRecord {
    var out=a;
    if t>.5 {out=b;}
    out.d=mix(a.d,b.d,t);
    out.s=mix(a.s,b.s,t);
    out.key=mix(a.key,b.key,t);
    return out;
}
fn cineRead(id:vec2u,i:u32)->CineRecord {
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
    let shape=unpack4x8unorm(r.shape);
    let material=unpack4x8unorm(r.material);
    let base=material.rgb*material.rgb;
    let n=Exposure[0].x;
    let history=f32(n-1u);
    let w=1./f32(n);
    let rho=vec4f(base*(1.-material.a),shape.w);
    let f0=mix(vec3f(.04),base,material.a);
    let key=vec4f(finiteLight(r.key),f32(r.depth&255u)/255.);
    let g=vec4f(2.*shape.xyz-1.,bitcast<f32>(r.depth&0xffffff00u));
    CinemaKey[i]=(history*CinemaKey[i]+key)*w;
    CinemaDiffuse[i]=(history*CinemaDiffuse[i]+moment(finiteLight(r.d)))*w;
    CinemaGlossy[i]=(history*CinemaGlossy[i]+moment(finiteLight(r.s)))*w;
    CinemaGeometry[i]=(history*CinemaGeometry[i]+g)*w;
    CinemaAlbedo[i]=(history*CinemaAlbedo[i]+rho)*w;
    CinemaF0[i]=vec4f((history*CinemaF0[i].rgb+f0)*w,bitcast<f32>(n));
}
