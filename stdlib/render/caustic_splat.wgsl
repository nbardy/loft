// SPDX-License-Identifier: Apache-2.0
// One chart per static source/solid/receiver configuration. Only transmitted
// paths ending on this receiver go here. Direct illumination stays in the eye pass.
//@import "../materials/glass.wgsl" as glass
@group(2) @binding(6) var<storage, read_write> CausticBins: array<atomic<i32>>;
@group(1) @binding(7) var<storage, read> CausticRead: array<i32>;

const CHART_SIDE = 512u;
const CHART_SCALE = 48.0;
const CHART_RADIOMETRIC = 960.0;

fn wavelength(id: u32) -> f32 {
    return 380.0 + (f32(id % 256u) + 0.5) * (400.0 / 256.0);
}

// Force the smooth transmitted branch; put its probability into the flux
// exactly once. A negative weight indicates a unit-weight TIR continuation.
// d points along travel, n into the incident medium.
fn interface_ray(d: vec3f, n: vec3f, eta_from: f32, eta_to: f32) -> vec4f {
    let c = clamp(dot(-d,n),0.0,1.0);
    let s = glass::sample_glass_bsdf(vec3f(sqrt(1.0-c*c),0,c),eta_from,eta_to,
        vec2f(0),glass::GLASS_TRANSPORT_IMPORTANCE,vec3f(1));
    if s.is_tir != 0u { return vec4f(reflect(d,n),-1); }
    let wt = (d+c*n)*(eta_from/eta_to) + n*s.wi.z;
    return vec4f(normalize(wt), s.weight*s.prob);
}

fn chart_add(p: vec2i, v: vec4i) {
    // Fold clipped lobes into the boundary, conserving the accepted packet.
    let q = vec2u(clamp(p,vec2i(0),vec2i(511)));
    let k = (q.x + CHART_SIDE*q.y)*4u;
    atomicAdd(&CausticBins[k],v.x);
    atomicAdd(&CausticBins[k+1u],v.y);
    atomicAdd(&CausticBins[k+2u],v.z);
    atomicAdd(&CausticBins[k+3u],v.w);
}

// Contract: <= 2^21 launches, throughput in [0,1] including normalized SPD,
// importance weights and Beer attenuation. Even all photons on one texel
// fit i32: abs(signed CMF) < 17, 48*17+1 < 1024, 960+1 < 1024.
// Alpha is radiant flux for scalar packets (green anchor for coloured Beer).
fn deposit(uv: vec2f, lambda_nm: f32, throughput: vec3f) {
    if any(uv < vec2f(0)) || any(uv >= vec2f(1)) { return; }
    let p = uv * f32(CHART_SIDE) - 0.5;
    let base = vec2i(floor(p));
    let f = fract(p);
    let rgb = throughput * glass::glass_spectral_weight_ee(lambda_nm);
    let q = round(vec4f(rgb*CHART_SCALE,throughput.g*CHART_RADIOMETRIC));
    // Round cumulative weights so the integer tent sums exactly to q.
    let a = vec4i(round(q*((1.0-f.x)*(1.0-f.y))));
    let b = vec4i(round(q*(1.0-f.y)));
    let c = vec4i(round(q*(1.0-f.x*f.y)));
    chart_add(base,a);
    chart_add(base+vec2i(1,0),b-a);
    chart_add(base+vec2i(0,1),c-b);
    chart_add(base+vec2i(1,1),vec4i(q)-c);
}

fn chart_load(p: vec2i) -> vec4f {
    let q = vec2u(clamp(p,vec2i(0),vec2i(511)));
    let k = 4u*(q.x+CHART_SIDE*q.y);
    return vec4f(vec4i(CausticRead[k],CausticRead[k+1u],CausticRead[k+2u],CausticRead[k+3u])) / vec4f(vec3f(CHART_SCALE),CHART_RADIOMETRIC);
}

// Source power is integrated over the full launch domain, including misses.
// The footprint already contains the receiver cosine. Multiply by BRDF once.
fn irradiance(uv: vec2f, source_power: f32, area: f32, launches: u32) -> vec3f {
    if any(uv < vec2f(0)) || any(uv >= vec2f(1)) { return vec3f(0); }
    let p = uv*f32(CHART_SIDE)-0.5;
    let i = vec2i(floor(p));
    let f = fract(p);
    let a = mix(chart_load(i),chart_load(i+vec2i(1,0)),f.x);
    let b = mix(chart_load(i+vec2i(0,1)),chart_load(i+vec2i(1,1)),f.x);
    return mix(a,b,f.y).rgb*(source_power*f32(CHART_SIDE*CHART_SIDE)/(area*f32(launches)));
}

@compute @workgroup_size(64)
fn clear_chart(@builtin(global_invocation_id) id: vec3u) {
    atomicStore(&CausticBins[id.x],0);
}

// Optional wavefront input. Analytic scenes can call deposit directly from
// their photon kernel instead of materialising the post-intersection queue.
struct PhotonHit { uv: vec2f, lambda_nm: f32, power: f32 }
@group(1) @binding(5) var<storage, read> CausticHits: array<PhotonHit>;
@compute @workgroup_size(64)
fn splat_photons(@builtin(global_invocation_id) id: vec3u) {
    if id.x >= arrayLength(&CausticHits) { return; }
    let hit = CausticHits[id.x];
    deposit(hit.uv,hit.lambda_nm,vec3f(hit.power));
}
