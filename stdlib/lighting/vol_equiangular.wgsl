// SPDX-License-Identifier: Apache-2.0
// All distances in metres, extinction in inverse metres, point intensity in
// radiance*m^2. Scene directions are unit vectors; id zero denotes a miss.
{{SAMPLING}}
{{LAYERS}}
{{CAMERA_STATE}}
struct CinemaHit { t: f32, n: vec3f, id: u32 }
struct CinemaMaterial { base: vec3f, f0: vec3f, rough: f32, emission: vec3f }
struct CinemaLight { p: vec3f, intensity: vec3f }
struct loft_type_CinemaSample {
    diffuse: vec3f, glossy: vec3f, rho: vec3f, f0: vec3f, geometry: vec4f, rough: f32
}
{{WORLD}}

fn cinema_uv(p: vec2u, index: u32, pair: u32) -> vec2f {
    return {{SEQUENCE}}(p.x,p.y,index,pair);
}

// Independent uniform stream for the variable-length Poisson process. A
// midpoint conversion keeps the exponential free flight strictly positive.
fn volume_uniform(state: ptr<function,u32>) -> f32 {
    *state += 0x9e3779b9u;
    return (f32(cinema_hash(*state)>>9u)+0.5)/8388608.0;
}
fn free_step(rng: ptr<function,u32>) -> f32 {
    return -log(volume_uniform(rng))/scene_majorant;
}
// The supplied majorant must dominate scene_extinction everywhere. A fixed
// iteration cap would bias both estimators on optically thick segments.
fn ratio_transmission(o: vec3f, d: vec3f, span: f32, rng: ptr<function,u32>) -> f32 {
    if scene_majorant==0 { return 1; }
    var tr = 1.0;
    var t = free_step(rng);
    while t<span {
        tr *= 1-scene_extinction(o+t*d)/scene_majorant;
        if tr==0 { break; }
        t += free_step(rng);
    }
    return tr;
}
fn delta_flight(o: vec3f, d: vec3f, span: f32, rng: ptr<function,u32>) -> f32 {
    if scene_majorant==0 { return span; }
    var t = free_step(rng);
    while t<span {
        if volume_uniform(rng)*scene_majorant < scene_extinction(o+t*d) { return t; }
        t += free_step(rng);
    }
    return span;
}
fn volume_direct(o: vec3f, d: vec3f, span: f32, light: CinemaLight, u: f32, rng: ptr<function,u32>) -> vec3f {
    if scene_majorant==0 || span<=0 { return vec3f(0); }
    let delta = light.p-o;
    let axis = dot(delta,d);
    let draw = {{ANGLE}}(axis,length(delta-axis*d),span,u);
    let q = o+draw.x*d;
    let ray = light.p-q;
    let r = length(ray);
    if r==0 { return vec3f(0); }
    let wi = ray/r;
    let sigma = scene_extinction(q);
    if sigma==0 || scene_hit(q,wi,r,true).id!=0u { return vec3f(0); }
    let tr_eye = ratio_transmission(o,d,draw.x,rng);
    let tr_light = ratio_transmission(q,wi,r,rng);
    return light.intensity*scene_scatter_albedo*(0.0795774715*sigma*tr_eye*tr_light/(draw.y*r*r));
}

@group(1) @binding(0) var<storage,read_write> CinemaDiffuse: array<vec4f>;
@group(1) @binding(1) var<storage,read_write> CinemaGlossy: array<vec4f>;
@group(1) @binding(2) var<storage,read_write> CinemaAlbedo: array<vec4f>;
@group(1) @binding(3) var<storage,read_write> CinemaF0: array<vec4f>;
@group(1) @binding(4) var<storage,read_write> CinemaGeometry: array<vec4f>;
@group(1) @binding(5) var<storage,read> ExposureCamera: array<FilmCamera>;
const CINEMA_Y = vec3f(0.2126,0.7152,0.0722);

@compute @workgroup_size(8,8) fn trace_batch(@builtin(global_invocation_id) gid: vec3u) {
    if any(gid.xy>=frame.size.xy) { return; }
    let i = gid.y*frame.size.x+gid.x;
    if i>=arrayLength(&CinemaDiffuse) { return; }
    let old = select(0u,bitcast<u32>(CinemaF0[i].w),same_camera(ExposureCamera[0],film_camera()));
    let batch = {{BATCH}}u;
    var diffuse = vec4f(0); var glossy = vec4f(0);
    var rho = vec4f(0); var f0 = vec3f(0); var geometry = vec4f(0);
    for (var j=0u; j<batch; j++) {
        let s = {{INTEGRATE}}(gid.x,gid.y,old+j,{{RADIUS}},{{FOCUS}},{{DEPTH}}u);
        let yd = dot(s.diffuse,CINEMA_Y); let ys = dot(s.glossy,CINEMA_Y);
        diffuse += vec4f(s.diffuse,yd*yd);
        glossy += vec4f(s.glossy,ys*ys);
        rho += vec4f(s.rho,s.rough); f0 += s.f0; geometry += s.geometry;
    }
    let inv = 1.0/f32(old+batch);
    CinemaDiffuse[i] = (f32(old)*CinemaDiffuse[i]+diffuse)*inv;
    CinemaGlossy[i] = (f32(old)*CinemaGlossy[i]+glossy)*inv;
    CinemaAlbedo[i] = (f32(old)*CinemaAlbedo[i]+rho)*inv;
    CinemaGeometry[i] = (f32(old)*CinemaGeometry[i]+geometry)*inv;
    CinemaF0[i] = vec4f((f32(old)*CinemaF0[i].rgb+f0)*inv,bitcast<f32>(old+batch));
}
