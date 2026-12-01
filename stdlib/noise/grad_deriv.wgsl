// Include value3.wgsl for lattice(). Quintic interpolation is C2 even at
// negative integer coordinates. Derivatives are per unit of input position.
fn noise_fade(t: f32) -> f32 { return t*t*t*(10.0+t*(6.0*t-15.0)); }
fn noise_df(t: f32) -> f32 { return 30.0*t*t*(t-1.0)*(t-1.0); }
fn noise_ddf(t: f32) -> f32 { return 60.0*t*(t-1.0)*(2.0*t-1.0); }

struct NoiseJet2 { value: f32, grad: vec2f, hess: mat2x2f }
fn noise_jet2(p: vec2f) -> NoiseJet2 {
    let cell = vec3i(vec2i(floor(p)),0);
    let t = fract(p);
    let u = vec2f(noise_fade(t.x),noise_fade(t.y));
    let du = vec2f(noise_df(t.x),noise_df(t.y));
    let a = lattice(cell);
    let b = lattice(cell+vec3i(1,0,0))-a;
    let c = lattice(cell+vec3i(0,1,0))-a;
    let d = lattice(cell+vec3i(1,1,0))-a-b-c;
    let slope = vec2f(b,c)+d*u.yx;
    let diag = vec2f(noise_ddf(t.x),noise_ddf(t.y))*slope;
    let xy = du.x*du.y*d;
    return NoiseJet2(a+b*u.x+c*u.y+d*u.x*u.y, du*slope,
                     mat2x2f(diag.x,xy,xy,diag.y));
}
fn noised2(p: vec2f) -> vec3f {
    let n = noise_jet2(p);
    return vec3f(n.value,n.grad);
}
// Use the product rule on a corner plane. A zero gradient at every corner
// gives value noise; unit corner gradients give Perlin-style gradient noise.
fn noise_corner3(p: vec3f, planes: bool) -> vec4f {
    let cell = vec3i(floor(p));
    let t = fract(p);
    let u = vec3f(noise_fade(t.x),noise_fade(t.y),noise_fade(t.z));
    let du = vec3f(noise_df(t.x),noise_df(t.y),noise_df(t.z));
    var sum = vec4f(0);
    for (var i=0u; i<8u; i++) {
        let b = vec3i(vec3u(i&1u,(i>>1u)&1u,i>>2u));
        let w = mix(1.0-u,u,vec3f(b));
        let dw = (2.0*vec3f(b)-1.0)*du*w.yzx*w.zxy;
        let seed = lattice(cell+b);
        var g = vec3f(0);
        var s = seed;
        if planes {
            let az = 6.2831853*seed;
            let z = 2.0*lattice(cell+b+vec3i(0,0,271))-1.0;
            g = vec3f(sqrt(1.0-z*z)*vec2f(cos(az),sin(az)),z);
            s = dot(g,t-vec3f(b));
        }
        let weight = w.x*w.y*w.z;
        sum += vec4f(weight*s, dw*s+weight*g);
    }
    return sum;
}
fn noised3(p: vec3f) -> vec4f { return noise_corner3(p,false); }
fn gradnoise3(p: vec3f) -> vec4f { return noise_corner3(p,true); }
fn gradnoise2(p: vec2f) -> vec3f {
    let t = fract(p);
    let u = vec2f(noise_fade(t.x),noise_fade(t.y));
    let du = vec2f(noise_df(t.x),noise_df(t.y));
    var sum = vec3f(0);
    for (var i=0u; i<4u; i++) {
        let b = vec2f(f32(i&1u),f32(i>>1u));
        let a = 6.2831853*lattice(vec3i(vec2i(floor(p))+vec2i(b),0));
        let g = vec2f(cos(a),sin(a));
        let s = dot(g,t-b);
        let w = mix(1.0-u,u,b);
        sum += vec3f(s*w.x*w.y, s*(2.0*b-1.0)*du*w.yx + w.x*w.y*g);
    }
    return sum;
}

const NOISE_ROT = mat2x2f(0.8,0.6,-0.6,0.8);
// h and its true input-space gradient. Footprint is held fixed in the
// derivative (as in texture LOD); k >= 0, 0 <= octaves <= 12.
fn fbm_erosion(p: vec2f, octaves: u32, k: f32, footprint: f32) -> vec3f {
    var q = p;
    var rot = mat2x2f(1,0,0,1);
    var frequency = 1.0;
    var amp = 0.5;
    var slope = vec2f(0);
    var ds = mat2x2f(0,0,0,0);
    var sum = vec3f(0);
    for (var i=0u; i<octaves; i++) {
        let fade = 1.0-smoothstep(0.25,0.5,frequency*footprint);
        if fade==0 { break; }
        let n = noise_jet2(q);
        let g = transpose(rot)*n.grad;
        slope += fade*g;
        ds += fade*frequency*(transpose(rot)*n.hess*rot);
        let inv = 1.0/(1.0+k*dot(slope,slope));
        sum += amp*fade*inv*vec3f(n.value,frequency*g-2.0*k*n.value*inv*(ds*slope));
        q = 2.03*NOISE_ROT*q+vec2f(9.17,31.41);
        rot = NOISE_ROT*rot;
        frequency *= 2.03;
        amp *= 0.5;
    }
    return sum;
}
