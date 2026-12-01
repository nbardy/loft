// Independent uniform marks on a periodic Poisson impulse process. Cells only
// accelerate the sum. Wrapping the seed, and keeping the offset unwrapped,
// gives the same kernel tails on both sides of the unit square.
fn tb_hash(x: u32) -> u32 {
    var h = (x ^ (x >> 16u)) * 0x7feb352du;
    h = (h ^ (h >> 15u)) * 0x846ca68bu;
    return h ^ (h >> 16u);
}
fn tb_uniform(x: u32) -> f32 { return (f32(tb_hash(x) >> 9u) + .5) / 8388608.; }
fn tb_cell(p: vec2i, period: vec2i, seed: u32) -> u32 {
    let q = vec2u(((p % period) + period) % period);
    return tb_hash(seed ^ (q.x * 0x9e3779b9u) ^ (q.y * 0x85ebca6bu));
}
fn tb_noise(uv: vec2f, period: vec2i, seed: u32) -> f32 {
    let p = fract(uv) * vec2f(period);
    let i = vec2i(floor(p));
    let t = fract(p);
    let w = t*t*t*(t*(6.*t-15.)+10.);
    return mix(mix(tb_uniform(tb_cell(i,period,seed)),tb_uniform(tb_cell(i+vec2i(1,0),period,seed)),w.x),
               mix(tb_uniform(tb_cell(i+vec2i(0,1),period,seed)),tb_uniform(tb_cell(i+1,period,seed)),w.x),w.y);
}
// Independent of bin position. Inverse discrete CDF of Poisson(mean=2).
fn tb_impulse_count(q: f32) -> i32 {
    var n = 0;
    var mass = .1353352832;
    var cdf = mass;
    while q > cdf && n < 16 { n++; mass *= 2./f32(n); cdf += mass; }
    return n;
}
// One UV tile spans 'period' impulse-domain cells. Unequal axes stretch
// the envelope as well as the carrier. Use positive integer periods and a>0.
// a and F0 are in cell units. Bind gabor_kernel from gabor.loft in the template.
fn periodic_gabor(uv: vec2f, period: vec2i, theta: f32, a: f32, F0: f32, seed: u32) -> f32 {
    let p = fract(uv)*vec2f(period);
    let origin = vec2i(floor(p));
    let radius = 1.30125/a; // Gaussian falls below 0.5% here.
    let reach = i32(ceil(radius));
    var sum = 0.;
    for (var y = -reach; y <= reach; y++) {
        for (var x = -reach; x <= reach; x++) {
            let shift = vec2i(x,y);
            let key = tb_cell(origin+shift,period,seed);
            let count = tb_impulse_count(tb_uniform(key));
            for (var k = 0; k < count; k++) {
                let mark = key + u32(k)*5u;
                let d = fract(p)-vec2f(shift)-vec2f(tb_uniform(mark+1u),tb_uniform(mark+2u));
                if dot(d,d) < radius*radius {
                    let weight = 2.*tb_uniform(mark+3u)-1.;
                    // Taper the tiny truncated tail to zero at the support edge.
                    let tail = 1.-smoothstep(.86*radius,radius,length(d));
                    sum += weight * tail * {{GABOR_KERNEL}}(d,theta,a,F0);
                }
            }
        }
    }
    // Campbell variance for density 2, uniform signed weights and K=1.
    return sum * a * sqrt(6./(1.+exp(-6.2831853*F0*F0/(a*a))));
}
