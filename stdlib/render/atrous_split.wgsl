// SPDX-License-Identifier: Apache-2.0
// RGB is linear throughout. The alpha of each working texture carries an
// estimate of the variance of its mean demodulated luminance.
@group(1) @binding(0) var<storage,read> CinemaDiffuse: array<vec4f>;
@group(1) @binding(1) var<storage,read> CinemaGlossy: array<vec4f>;
@group(1) @binding(2) var<storage,read> CinemaAlbedo: array<vec4f>;
@group(1) @binding(3) var<storage,read> CinemaF0: array<vec4f>;
@group(1) @binding(4) var<storage,read> CinemaGeometry: array<vec4f>;
@group(1) @binding(5) var {{D_INPUT}}: texture_2d<f32>;
@group(1) @binding(6) var {{S_INPUT}}: texture_2d<f32>;

struct SplitFilm { @location(0) diffuse: vec4f, @location(1) glossy: vec4f }
const LUMA = vec3f(0.2126,0.7152,0.0722);
const SPLINE = array<f32,5>(1,4,6,4,1);
fn film_index(p: vec2i) -> u32 { return u32(p.y)*frame.size.x+u32(p.x); }
fn reflectance(rgb: vec3f) -> vec3f { return max(rgb,vec3f(0.04)); }

@vertex fn screen(@builtin(vertex_index) i: u32) -> @builtin(position) vec4f {
    return vec4f(array<vec2f,3>(vec2f(-1,-1),vec2f(3,-1),vec2f(-1,3))[i],0,1);
}
fn demodulate(raw: vec4f, rho: vec3f, count: f32) -> vec4f {
    let color = raw.rgb/reflectance(rho);
    let y = dot(raw.rgb,LUMA);
    let scale = dot(color,LUMA)/max(1e-12,y);
    return vec4f(color,max(0.0,raw.w-y*y)*scale*scale/max(1.0,count-1));
}
@fragment fn separate(@builtin(position) px: vec4f) -> SplitFilm {
    let i = film_index(vec2i(px.xy));
    let f = CinemaF0[i];
    let count = f32(bitcast<u32>(f.w));
    var d = demodulate(CinemaDiffuse[i],CinemaAlbedo[i].rgb,count);
    var s = demodulate(CinemaGlossy[i],f.rgb,count);
    // One rare high-energy path can dominate its pixel's mean and variance.
    // Preserve a sharp highlight if adjacent samples support it, or if the
    // centre itself resolved it with low relative Monte Carlo uncertainty.
    let cy = vec2f(dot(d.rgb,LUMA),dot(s.rgb,LUMA));
    let error = sqrt(max(vec2f(0),vec2f(d.w,s.w)));
    if any(error>0.40*cy) {
        let p = vec2i(px.xy);
        var peak = vec2f(0); var neighbors = 0;
        for (var y=-1;y<=1;y++) { for (var x=-1;x<=1;x++) {
            let q = p+vec2i(x,y);
            if (x==0 && y==0) || any(q<vec2i(0)) || any(q>=vec2i(frame.size.xy)) { continue; }
            let j = film_index(q);
            if length(CinemaGeometry[i].xyz-CinemaGeometry[j].xyz)>.35 { continue; }
            let yd = dot(CinemaDiffuse[j].rgb/reflectance(CinemaAlbedo[j].rgb),LUMA);
            let ys = dot(CinemaGlossy[j].rgb/reflectance(CinemaF0[j].rgb),LUMA);
            peak = max(peak,vec2f(yd,ys)); neighbors++;
        }}
        if neighbors>=3 {
            let scale = mix(vec2f(1),min(vec2f(1),(1.8*peak+.015)/max(cy,vec2f(1e-8))),
                            smoothstep(vec2f(.40),vec2f(.85),error/max(cy,vec2f(1e-8))));
            d *= vec4f(vec3f(scale.x),scale.x*scale.x);
            s *= vec4f(vec3f(scale.y),scale.y*scale.y);
        }
    }
    return SplitFilm(d,s);
}

fn radiance_weight(center: vec4f, tap: vec4f, sensitivity: f32) -> f32 {
    let y = dot(center.rgb,LUMA);
    let sigma = sqrt(max(0.0,center.w+tap.w));
    return exp(-abs(dot(tap.rgb,LUMA)-y)/(sensitivity*sigma+0.015*(1+y)));
}
// Opt-in edge-stopping weight evaluated in display-JND units, where
// gain_lobe = ||J_D|| * dot(rho, LUMA).
fn radiance_weight_display(center: vec4f, tap: vec4f, sensitivity: f32, gain_lobe: f32, jnd_floor: f32) -> f32 {
    let y = dot(center.rgb,LUMA);
    let sigma = sqrt(max(0.0,center.w+tap.w));
    let g = max(gain_lobe,0.0);
    let diff_jnd = g*abs(dot(tap.rgb,LUMA)-y);
    let denom = max(sensitivity*g*sigma+max(jnd_floor,0.0),1e-6);
    return exp(-diff_jnd/denom);
}
// Recovers dielectric fraction u from A = u*c and F0 = 0.04*u + (1-u)*c via
// 0.04*u^2 - (F0 + A)*u + A = 0 (Citardauq form) to attenuate max(0.04)
// diffuse bleed onto pure conductors for opt-in callers.
fn conductor_diffuse_guard(albedo: vec3f, f0: vec3f) -> f32 {
    let a = dot(max(albedo,vec3f(0.0)),LUMA);
    let f = dot(max(f0,vec3f(0.0)),LUMA);
    let b = f+a;
    let disc = max(0.0,b*b-0.16*a);
    let u = (2.0*a)/max(b+sqrt(disc),1e-8);
    return saturate(select(u,1.0,a>0.0 && f<=0.0401));
}
@fragment fn wavelet(@builtin(position) px: vec4f) -> SplitFilm {
    let p = vec2i(px.xy);
    let i = film_index(p);
    let g0 = CinemaGeometry[i]; let a0 = CinemaAlbedo[i]; let f0 = CinemaF0[i].rgb;
    let d0 = textureLoad({{D_INPUT}},p,0); let s0 = textureLoad({{S_INPUT}},p,0);
    let stride = {{STRIDE}};
    var d = vec4f(0); var s = vec4f(0); var norm = vec2f(0);
    for (var y=-2; y<=2; y++) {
        for (var x=-2; x<=2; x++) {
            let q = p+vec2i(x,y)*stride;
            if any(q<vec2i(0)) || any(q>=vec2i(frame.size.xy)) { continue; }
            let j = film_index(q);
            let g = CinemaGeometry[j]; let a = CinemaAlbedo[j];
            // A shortened mean normal marks aperture samples on different
            // surfaces. Depth at those pixels is a mixture with noisy coverage.
            let confidence = min(1.0,min(length(g.xyz),length(g0.xyz)));
            let z = abs(g.w-g0.w)/(0.012+g0.w*(0.011*f32(stride)+0.23*(1-confidence)));
            let normal = length(g.xyz-g0.xyz)*mix(0.4,1.0,confidence);
            let geometry = SPLINE[x+2]*SPLINE[y+2]*exp(-z-7*normal);
            let dt = textureLoad({{D_INPUT}},q,0); let st = textureLoad({{S_INPUT}},q,0);
            let wd = geometry*exp(-6*length(a.rgb-a0.rgb))*radiance_weight(d0,dt,2.8);
            // Glossy transport can vary within one smooth, uniformly coloured
            // surface. Narrow its support in both normal angle and pixel radius.
            let rough = max(0.055,min(a.w,a0.w));
            let spatial = length(vec2f(f32(x),f32(y)))*f32(stride)/(0.55+9*rough);
            let ws = geometry*exp(-normal/rough-spatial-10*length(CinemaF0[j].rgb-f0))
                     *radiance_weight(s0,st,0.7+rough);
            d += vec4f(wd*dt.rgb,wd*wd*dt.w);
            s += vec4f(ws*st.rgb,ws*ws*st.w);
            norm += vec2f(wd,ws);
        }
    }
    return SplitFilm(d/vec4f(vec3f(norm.x),norm.x*norm.x),
                     s/vec4f(vec3f(norm.y),norm.y*norm.y));
}
@fragment fn present(@builtin(position) px: vec4f) -> @location(0) vec4f {
    let p = vec2i(px.xy); let i = film_index(p);
    if i>=arrayLength(&CinemaDiffuse) { return vec4f(1,0,1,1); }
    let raw = CinemaDiffuse[i].rgb+CinemaGlossy[i].rgb;
    let clean = textureLoad({{D_INPUT}},p,0).rgb*reflectance(CinemaAlbedo[i].rgb)
              + textureLoad({{S_INPUT}},p,0).rgb*reflectance(CinemaF0[i].rgb);
    return vec4f({{FILM}}(raw,clean),1);
}
