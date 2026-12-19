// Band-limited procedural night sky: Gaia eDR3 + Tycho-2 star-count magnitude layers
// with analytical sub-pixel Gaussian PSF integration, k^-2.7 lognormal interstellar dust
// with 3-point Gauss-Hermite sub-pixel folding, sandwich foreground/background transmittance,
// white-balanced integrated starlight continuum (zero brown fog), and bright-star glare.
//
// Radiance units: V = 0 stars per steradian (1 S10 = 0.328 V=0 stars/sr).
// Multiply by scene exposure (e.g. 1.3e-4 for film night shots).
// Pure functions: no frame uniforms, textures, or external globals.

const NS_PI: f32 = 3.14159265359;
const NS_TAU: f32 = 6.28318530718;
// Relative thickness of the centred dust slab inside the stellar disc (15% light in front).
const NS_SANDWICH: f32 = 0.70;
// Cardelli et al. (1989) R_V = 3.1 extinction ratios in linear RGB.
const NS_REDDEN: vec3f = vec3f(0.78, 1.0, 1.30);
// Fixed orthogonal rotation per dust octave so no two octaves share lattice axes.
const NS_DUST_ROT: mat3x3f = mat3x3f(
    0.5244, 0.8074, -0.2704,
    -0.6185, 0.5795, 0.5307,
    0.5851, -0.1110, 0.8033,
);

// 14 magnitude layers covering V = -1..20 in 1.5 mag steps (Gaia eDR3 + Tycho-2 fit).
// x: first magnitude v0, y: local count slope s(vm), z: whole-sky mean stars/sr, w: mean flux (V=0 units).
const NS_LAYER_A = array<vec4f, 14>(
    vec4f(-1.0, 0.62485, 0.31264, 1.0706),
    vec4f(0.5, 0.59575, 2.4134, 0.271744),
    vec4f(2.0, 0.56665, 16.82, 0.0689846),
    vec4f(3.5, 0.53755, 105.811, 0.0175146),
    vec4f(5.0, 0.50845, 600.65, 0.00444731),
    vec4f(6.5, 0.47935, 3075.76, 0.00112939),
    vec4f(8.0, 0.45025, 14202.0, 0.000286835),
    vec4f(9.5, 0.42115, 59102.5, 0.0000728554),
    vec4f(11.0, 0.39205, 221545.0, 0.0000185066),
    vec4f(12.5, 0.36295, 747489.0, 0.00000470135),
    vec4f(14.0, 0.33385, 2.26796e+6, 0.00000119439),
    vec4f(15.5, 0.30475, 6.18080e+6, 3.03452e-7),
    vec4f(17.0, 0.27565, 1.51068e+7, 7.70997e-8),
    vec4f(18.5, 0.24655, 3.30471e+7, 1.95897e-8),
);

// x, y: galactic latitude law A and scale width w at layer midpoint; z: 1 / sphere mean; w: cells around circle.
const NS_LAYER_B = array<vec4f, 14>(
    vec4f(3.64063, 0.253, 0.525379, 15.0),
    vec4f(1.76563, 0.235, 0.709706, 37.0),
    vec4f(1.01563, 0.217, 0.820888, 91.0),
    vec4f(1.39063, 0.199, 0.784365, 242.0),
    vec4f(2.89063, 0.181, 0.657411, 674.0),
    vec4f(5.51563, 0.163, 0.52712, 1769.0),
    vec4f(9.26563, 0.145, 0.426957, 4293.0),
    vec4f(14.1406, 0.127, 0.357759, 9736.0),
    vec4f(20.1406, 0.109, 0.312979, 20833.0),
    vec4f(27.2656, 0.091, 0.287263, 42392.0),
    vec4f(35.5156, 0.073, 0.278347, 82615.0),
    vec4f(40.0, 0.06, 0.294118, 148554.0),
    vec4f(40.0, 0.06, 0.294118, 232247.0),
    vec4f(40.0, 0.06, 0.294118, 343502.0),
);

struct Galaxy {
    centre: vec3f,
    pole: vec3f,
    dust: f32,
    clouds: f32,
    bulge: f32,
    star_density: f32,
    star_size: f32,
    min_mag: f32,
    max_mag: f32,
    glare: f32,
    seed: u32,
}
alias loft_type_Galaxy = Galaxy;

fn milky_way() -> Galaxy {
    return Galaxy(
        vec3f(0.087, -0.075, 0.993),
        vec3f(0.2765, 0.961, 0.0),
        1.0,
        0.5,
        6.0,
        1.0,
        0.5,
        -1.0,
        22.0,
        0.0,
        0u,
    );
}

fn galaxy_preset(centre: vec3f, pole: vec3f, dust: f32, seed: u32) -> Galaxy {
    var g = milky_way();
    g.centre = centre;
    g.pole = pole;
    g.dust = max(dust, 0.0);
    g.seed = seed;
    return g;
}

fn ns_hash4(seed: vec4u) -> vec4f {
    var v = seed;
    v ^= v >> vec4u(16u);
    v *= 0x7feb352du;
    v ^= v >> vec4u(15u);
    v *= 0x846ca68bu;
    v ^= v >> vec4u(16u);
    return vec4f(v >> vec4u(8u)) * (1.0 / 16777216.0);
}

fn ns_noise3(p: vec3f) -> f32 {
    var f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    let i = vec3u(vec3i(floor(p)));
    let y = 0x9e3779b9u;
    let z = 0x85ebca6bu;
    let v = i.x + i.y * y + i.z * z + vec4u(0u, 1u, y, y + 1u);
    let s = mix(ns_hash4(v), ns_hash4(v + z), f.z);
    return mix(mix(s.x, s.y, f.x), mix(s.z, s.w, f.x), f.y);
}

fn ns_noise1(x: f32, salt: u32) -> vec2f {
    let i = u32(i32(floor(x)));
    var f = fract(x);
    f = f * f * (3.0 - 2.0 * f);
    let h = ns_hash4(vec4u(i, i + 1u, i, i + 1u) + salt * 0x632be5abu + vec4u(0u, 0u, 0x51ed27u, 0x51ed27u));
    return mix(h.xz, h.yw, f);
}

fn ns_fbm3(p: vec3f) -> f32 {
    return 0.5714 * ns_noise3(p) + 0.2857 * ns_noise3(2.03 * p + 17.0) + 0.1429 * ns_noise3(4.07 * p + 31.0);
}

fn ns_ridge(n: f32) -> f32 {
    return 1.0 - abs(2.0 * n - 1.0);
}

// Winitzki's erf approximation (max error ~1.2e-4).
fn ns_erf(x: f32) -> f32 {
    let x2 = x * x;
    return sign(x) * sqrt(max(0.0, 1.0 - exp(-x2 * (1.27324 + 0.147 * x2) / (1.0 + 0.147 * x2))));
}

// Analytical integral of a unit 2D Gaussian PSF (sigma s, in pixels) over a 1x1 pixel
// square centred d pixels away from the star. Sums identically to 1 across pixels.
fn ns_pixel_share(d: vec2f, s: f32) -> f32 {
    let k = 0.70710678 / max(s, 0.25);
    let ix = ns_erf((d.x + 0.5) * k) - ns_erf((d.x - 0.5) * k);
    let iy = ns_erf((d.y + 0.5) * k) - ns_erf((d.y - 0.5) * k);
    return 0.25 * ix * iy;
}

// Unit-luminance blackbody ramp from 3000 K (t=0) to 15000 K (t=1).
fn ns_star_tint(t: f32) -> vec3f {
    let k = clamp(t, 0.0, 1.0) * 4.0;
    var c: vec3f;
    if k < 1.0 {
        c = mix(vec3f(1.0, 0.38, 0.11), vec3f(1.0, 0.60, 0.34), k);
    } else if k < 2.0 {
        c = mix(vec3f(1.0, 0.60, 0.34), vec3f(1.0, 0.87, 0.77), k - 1.0);
    } else if k < 3.0 {
        c = mix(vec3f(1.0, 0.87, 0.77), vec3f(0.78, 0.83, 1.0), k - 2.0);
    } else {
        c = mix(vec3f(0.78, 0.83, 1.0), vec3f(0.50, 0.62, 1.0), k - 3.0);
    }
    return c / dot(c, vec3f(0.2126, 0.7152, 0.0722));
}

// Unit-luminance linear RGB blackbody colour from physical temperature in Kelvin.
fn star_blackbody(kelvin: f32) -> vec3f {
    let k = clamp(kelvin, 2600.0, 20000.0);
    let t = clamp((log2(k) - log2(3000.0)) / log2(5.0), 0.0, 1.0);
    return ns_star_tint(t);
}

// White-balanced integrated starlight tint: neutral-blue in the disc, warm in the bulge.
fn ns_starlight_tint(bulge_frac: f32) -> vec3f {
    let c = mix(vec3f(0.93, 0.99, 1.06), vec3f(1.0, 0.86, 0.68), clamp(bulge_frac, 0.0, 1.0));
    return c / dot(c, vec3f(0.2126, 0.7152, 0.0722));
}

// Mean transmittance of continuum light through a centred dust slab of thickness NS_SANDWICH.
fn ns_sandwich(t: vec3f) -> vec3f {
    let e = exp(-t);
    return 0.5 * (1.0 - NS_SANDWICH) * (1.0 + e) + NS_SANDWICH * (1.0 - e) / max(t, vec3f(1e-4));
}

struct NsFrame {
    centre: vec3f,
    pole: vec3f,
    along: vec3f,
    seed_off: vec3f,
}

fn ns_frame(g: Galaxy) -> NsFrame {
    let c = normalize(select(vec3f(0.087, -0.075, 0.993), g.centre, dot(g.centre, g.centre) > 1e-8));
    let p_raw = g.pole - c * dot(g.pole, c);
    let fb = select(vec3f(0.0, 1.0, 0.0), vec3f(1.0, 0.0, 0.0), abs(c.y) > 0.9);
    let p = normalize(select(fb - c * dot(fb, c), p_raw, dot(p_raw, p_raw) > 1e-8));
    let along = normalize(cross(p, c));
    let seed_off = vec3f(
        f32(g.seed & 255u) * 13.7,
        f32((g.seed >> 8u) & 255u) * 7.3,
        f32((g.seed >> 16u) & 255u) * 11.1,
    );
    return NsFrame(c, p, along, seed_off);
}

// Resolved part of the unit-variance k^-2.7 interstellar dust log-field:
// x = resolved Gaussian field, y = resolved variance fraction [0..1], z = coarse 3-octave guide.
fn ns_dust_log(ray: vec3f, dth: f32, seed_off: vec3f) -> vec3f {
    var p = ray * 4.0 + seed_off;
    var f = 4.0;
    var a = 1.0;
    var g = 0.0;
    var coarse = 0.0;
    var resolved = 0.0;
    for (var i = 0u; i < 12u; i++) {
        let w = 1.0 - smoothstep(0.25, 0.50, f * dth);
        if w <= 0.0 { break; }
        let n = a * (2.0 * ns_noise3(p + vec3f(17.3 * f32(i))) - 1.0);
        g += w * n;
        if i < 3u { coarse += n; }
        resolved += w * w * a * a;
        p = NS_DUST_ROT * p * 2.0;
        f *= 2.0;
        a *= 0.7846;
    }
    let norm = 1.0 / sqrt(0.1366 * 2.596);
    return vec3f(g * norm, resolved / 2.596, coarse * norm);
}

// Interstellar dust filaments stretched 3:1 along the galactic plane; returns exact mean when unresolved.
fn ns_filaments(frame_q: vec3f, coarse: f32, dth: f32, seed_off: vec3f) -> f32 {
    let q = vec3f(frame_q.x, frame_q.y + 0.012 * coarse, frame_q.z);
    var acc = 0.0;
    var f = 70.0;
    for (var i = 0u; i < 2u; i++) {
        let w = 1.0 - smoothstep(0.25, 0.50, f * dth);
        var r = 0.356;
        if w > 0.0 {
            let n = ns_ridge(ns_noise3(q * vec3f(f / 3.0, f, f / 3.0) + seed_off * 0.37 + vec3f(5.1 * f32(i))));
            r = mix(0.356, n * n * n * n, w);
        }
        acc += r * select(1.0, 0.6, i == 1u);
        f *= 2.6;
    }
    return acc / (1.6 * 0.356);
}

struct NsDustEval {
    t_dust: f32,
    tau_eff: f32,
    t_glow: vec3f,
    coarse: f32,
    dl: f32,
    b: f32,
    side: f32,
}

fn ns_eval_dust(ray: vec3f, dth: f32, f: NsFrame, g: Galaxy) -> NsDustEval {
    let dl = atan2(dot(ray, f.along), dot(ray, f.centre));
    let b_raw = asin(clamp(dot(ray, f.pole), -1.0, 1.0));
    let b = b_raw - 0.04 * (ns_noise3(vec3f(dl * 1.7, 4.1, 2.9) + f.seed_off * 0.13) - 0.5);
    let side = 0.45 + 0.55 * exp(-abs(dl) / 0.9);
    let mid = 0.025 + 0.028 * (2.0 * ns_noise1(dl * 4.0 + 1.3, 3u + g.seed).x - 1.0);
    let sh = 1.0 / cosh(clamp((b - mid) / 0.04, -12.0, 12.0));
    let plane = sh * sh;
    let soft = exp(-dl * dl / (2.0 * 0.09 * 0.09) - b * b / (2.0 * 0.045 * 0.045));
    let tau0 = max(g.dust, 0.0) * 2.6 * plane * side * (1.0 - 0.5 * soft);
    let sigma = mix(0.6, 1.3, plane);
    let gl = ns_dust_log(ray, dth, f.seed_off);
    let frame_q = vec3f(dot(ray, f.along), dot(ray, f.pole), dot(ray, f.centre));
    let tau_r = tau0 * exp(sigma * gl.x - 0.5 * sigma * sigma * gl.y) * (1.0 + 1.5 * ns_filaments(frame_q, gl.z, dth, f.seed_off)) / 2.5;
    let su = sigma * sqrt(max(0.0, 1.0 - gl.y));
    let m0 = exp(-1.7320508 * su - 0.5 * su * su);
    let m1 = exp(-0.5 * su * su);
    let m2 = exp(1.7320508 * su - 0.5 * su * su);
    let t_dust = exp(-tau_r * m0) / 6.0 + exp(-tau_r * m1) * (2.0 / 3.0) + exp(-tau_r * m2) / 6.0;
    let tau_eff = -log(max(t_dust, 1e-6));
    let t_glow = ns_sandwich(tau_r * m0 * NS_REDDEN) / 6.0
               + ns_sandwich(tau_r * m1 * NS_REDDEN) * (2.0 / 3.0)
               + ns_sandwich(tau_r * m2 * NS_REDDEN) / 6.0;
    return NsDustEval(t_dust, tau_eff, t_glow, gl.z, dl, b, side);
}

// Reusable Gauss-Hermite folded dust transmittance for custom scene nebulae:
// returns vec3f(transmittance_V, effective_tau_V, coarse_dust_field).
fn dust_extinction(rd: vec3f, pixel: f32, galaxy: Galaxy) -> vec3f {
    let ray = normalize(rd);
    let dth = max(1.6 * pixel, 1e-6);
    let f = ns_frame(galaxy);
    let d = ns_eval_dust(ray, dth, f, galaxy);
    return vec3f(d.t_dust, d.tau_eff, d.coarse);
}

// Flux-conserving, sub-pixel analytically spread single point star in V=0 stars/sr units.
fn point_star(rd: vec3f, pixel: f32, at: vec3f, magnitude: f32, kelvin: f32) -> vec3f {
    let ray = normalize(rd);
    let dir = normalize(at);
    let dth = max(1.6 * pixel, 1e-6);
    let ref_up = select(vec3f(0.0, 1.0, 0.0), vec3f(1.0, 0.0, 0.0), abs(ray.y) > 0.9);
    let e1 = normalize(cross(ref_up, ray));
    let e2 = cross(ray, e1);
    let delta = dir - ray;
    let d_px = vec2f(dot(delta, e1), dot(delta, e2)) / dth;
    if dot(d_px, d_px) > 64.0 || dot(ray, dir) < 0.0 {
        return vec3f(0.0);
    }
    let share = ns_pixel_share(d_px, 0.5);
    let flux = exp2(-1.3287712 * magnitude);
    return star_blackbody(kelvin) * (flux * share / (dth * dth));
}

fn ns_star_layer(ray: vec3f, e1: vec3f, e2: vec3f, p0: vec2f, dth: f32, cells: f32, occ: f32,
                 v0: f32, slope: f32, hot: f32, wide: bool, tau_eff: f32,
                 g: Galaxy, salt: u32) -> vec3f {
    let full_salt = salt + g.seed * 0x9e3779b9u;
    let shift = ns_hash4(vec4u(full_salt * 0x9e3779b9u) + vec4u(0u, 1u, 2u, 3u)).xy * vec2f(cells, 1.0);
    let cell = NS_TAU / cells;
    let P = p0 / cell + shift;
    let base = select(floor(P), floor(P - 0.5), wide);
    let n = select(1, 2, wide);
    let span = pow(10.0, 1.5 * slope) - 1.0;
    let bright = v0 < 4.0;
    let sigma = max(g.star_size, 0.45);
    let solid = dth * dth;
    var sum = vec3f(0.0);
    for (var j = 0; j < n; j++) {
        for (var i = 0; i < n; i++) {
            let id = base + vec2f(f32(i), f32(j));
            let wrap = id.x - cells * floor(id.x / cells);
            let seed = u32(wrap) + u32(id.y + cells) * u32(cells) + full_salt * 0x632be5abu;
            let rnd = ns_hash4(seed + vec4u(0u, 0x74ba26a3u, 0xe290db69u, 0x50b7162du));
            let chance = min(0.9, occ) * max(0.0, cos((id.y + 0.5 - shift.y) * cell));
            if rnd.z < chance {
                let v = v0 + log2(1.0 + (rnd.z / chance) * span) * 0.30103 / slope;
                let seen_lo = select(1.0, smoothstep(g.min_mag - 0.5, g.min_mag + 0.5, v), g.min_mag > -1.0);
                let seen_hi = smoothstep(g.max_mag + 0.5, g.max_mag - 0.5, v);
                let seen = seen_lo * seen_hi;
                if seen <= 0.0 { continue; }
                let local = 0.2 + 0.6 * rnd.xy;
                let sp = (id + local - shift) * cell;
                let cl = cos(sp.y);
                let dir = vec3f(-0.7682, 0.0, 0.6402) * (sin(sp.x) * cl)
                        + vec3f(-0.1809, 0.9593, -0.2170) * sin(sp.y)
                        + vec3f(0.6141, 0.2825, 0.7369) * (cos(sp.x) * cl);
                let delta = dir - ray;
                let d_px = vec2f(dot(delta, e1), dot(delta, e2)) / dth;
                let share = ns_pixel_share(d_px, sigma);
                let t = select(0.62 * rnd.w * rnd.w, 0.55 + 0.45 * rnd.w, fract(rnd.w * 251.0) < hot);
                let colour = mix(vec3f(1.0), ns_star_tint(t), 0.75);
                let depth = clamp((fract(rnd.w * 61.7) - 0.5 * (1.0 - NS_SANDWICH)) / NS_SANDWICH, 0.0, 1.0);
                let lit = exp(-tau_eff * depth * NS_REDDEN) * (exp2(-1.3287712 * v) * seen / solid);
                if bright {
                    let gl = clamp(g.glare, 0.0, 1.0);
                    let r0 = mix(1.5, 3.0, gl);
                    let x = 1.0 + length(d_px) / r0;
                    let halo = 1.0 / (NS_PI * r0 * r0 * x * x * x);
                    let hw = mix(0.06, 0.14, gl);
                    let spikes = gl * 0.5 * (
                        exp(-abs(d_px.x) / 7.0) * exp(-d_px.y * d_px.y / 0.5)
                        + exp(-abs(d_px.y) / 7.0) * exp(-d_px.x * d_px.x / 0.5)
                    ) / (4.0 * 7.0 * 1.2533 * 0.7071);
                    let edge = 1.0 - smoothstep(0.36, 0.5, max(abs(P.x - id.x - 0.5), abs(P.y - id.y - 0.5)));
                    sum += (colour * (1.0 - hw - 0.04 * gl) * share + ns_star_tint(t) * edge * (hw * halo + 0.04 * spikes)) * lit;
                    continue;
                }
                sum += colour * share * lit;
            }
        }
    }
    return sum;
}

// Band-limited night sky radiance in V = 0 stars per steradian.
// Pass a large `pixel` (e.g. 0.3 rad) to evaluate the smooth sky-lighting mean directly.
fn night_sky(rd: vec3f, pixel: f32, galaxy: Galaxy) -> vec3f {
    let ray = normalize(rd);
    let dth = max(1.6 * pixel, 1e-6);
    let f = ns_frame(galaxy);
    let dust = ns_eval_dust(ray, dth, f, galaxy);

    let bulge = exp(-dust.dl * dust.dl / (2.0 * 0.12 * 0.12) - dust.b * dust.b / (2.0 * 0.06 * 0.06));
    let core = exp(-dust.dl * dust.dl / (2.0 * 0.05 * 0.05) - dust.b * dust.b / (2.0 * 0.026 * 0.026));
    // Star clouds open where coarse interstellar dust is thin, letting lanes carve bright structure.
    let gc = ((2.0 * ns_fbm3(ray * 6.0 + 3.0 + f.seed_off * 0.19) - 1.0) / 0.242 - 0.6 * dust.coarse) / 1.17;
    let c_amp = clamp(galaxy.clouds, 0.0, 2.0);
    let clouds = exp(c_amp * gc - 0.5 * c_amp * c_amp);

    // Fixed star-lattice sphere frame (independent of galactic orientation so poles avoid the band).
    let p = vec3f(
        dot(ray, vec3f(-0.7682, 0.0, 0.6402)),
        dot(ray, vec3f(-0.1809, 0.9593, -0.2170)),
        dot(ray, vec3f(0.6141, 0.2825, 0.7369)),
    );
    let lat = length(p.xz);
    let p0 = vec2f(atan2(p.x, p.z), asin(clamp(p.y, -1.0, 1.0)));

    let ref_up = select(vec3f(0.0, 1.0, 0.0), vec3f(1.0, 0.0, 0.0), abs(ray.y) > 0.9);
    let e1 = normalize(cross(ref_up, ray));
    let e2 = cross(ray, e1);

    let density = max(galaxy.star_density, 0.0);
    var resolved = vec3f(0.0);
    var glow = vec3f(0.0);
    var source = vec3f(0.0);
    var layer_a = NS_LAYER_A;
    var layer_b = NS_LAYER_B;
    for (var j = 0u; j < 14u; j++) {
        let la = layer_a[j];
        let lb = layer_b[j];
        let vm = la.x + 0.75;
        if la.x + 1.5 < galaxy.min_mag { continue; }
        let far = smoothstep(6.0, 13.0, vm);
        let gain = (1.0 + lb.x * exp(-abs(dust.b) / lb.y)) * lb.z;
        let bulge_share = max(galaxy.bulge, 0.0) * far * (bulge + 2.0 * core);
        let local = density * la.z * gain * dust.side * (1.0 + bulge_share) * mix(1.0, clouds, far);
        let tint = ns_starlight_tint(bulge_share / (1.0 + bulge_share));
        let mag_gate = smoothstep(galaxy.max_mag + 1.0, galaxy.max_mag - 1.0, vm);
        let light = local * la.w * tint * mag_gate;
        source += light;
        let cell = NS_TAU / lb.w;
        let w = smoothstep(1.2, 2.4, cell / dth);
        let occ = local * cell * cell;
        let kept = min(0.9, occ) / max(occ, 1e-9);
        glow += light * (1.0 - w * kept);
        if w > 0.0 && lat > 0.05 && la.x <= galaxy.max_mag + 0.5 {
            let hot = 0.55 * (1.0 - 0.6 * bulge);
            resolved += w * ns_star_layer(
                ray, e1, e2, p0, dth, lb.w, occ, la.x, la.y, hot,
                cell / dth < 10.0, dust.tau_eff, galaxy, 200u + j,
            );
        }
    }
    // Low back-scattered DGL (0.10) avoids muddy brown fog while softly lifting dust fringes.
    let scattered = 0.10 * (1.0 - dust.t_dust) * source;
    return glow * dust.t_glow + scattered + resolved;
}
