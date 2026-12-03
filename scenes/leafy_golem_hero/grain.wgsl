// Preserve the bespoke lattice so its cloud openings and stone strata stay
// at the same world coordinates. Derivatives are with respect to lattice space.
fn rnd(x: u32) -> f32 {
    var h = x ^ (x >> 16u);
    h *= 0x7feb352du;
    h ^= h >> 15u;
    h *= 0x846ca68bu;
    return f32((h ^ (h >> 16u)) >> 8u) / 16777216.;
}

fn lattice(p: vec3i) -> f32 {
    let key = bitcast<vec3u>(p) * vec3u(73856093u,19349663u,83492791u);
    return rnd(key.x ^ key.y ^ key.z);
}

fn grain_with_gradient(p: vec3f) -> vec4f {
    let i = vec3i(floor(p));
    let s = fract(p);
    let t = s*s*(3.-2.*s);
    let a = lattice(i);
    let b = lattice(i+vec3i(1,0,0));
    let c = lattice(i+vec3i(0,1,0));
    let d = lattice(i+vec3i(1,1,0));
    let e = lattice(i+vec3i(0,0,1));
    let f = lattice(i+vec3i(1,0,1));
    let g = lattice(i+vec3i(0,1,1));
    let h = lattice(i+1);
    let bottom = vec2f(mix(a,b,t.x),mix(c,d,t.x));
    let top = vec2f(mix(e,f,t.x),mix(g,h,t.x));
    let z0 = mix(bottom.x,bottom.y,t.y);
    let z1 = mix(top.x,top.y,t.y);
    let gradient = vec3f(mix(mix(b-a,d-c,t.y),mix(f-e,h-g,t.y),t.z),
                         mix(bottom.y-bottom.x,top.y-top.x,t.z),z1-z0) * (6.*s*(1.-s));
    return vec4f(gradient,mix(z0,z1,t.z));
}

fn grain3(p: vec3f) -> f32 { return grain_with_gradient(p).w; }
