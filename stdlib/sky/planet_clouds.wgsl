// Grid-free orbital planet clouds, alpine/snow relief, city-light webs, and moonlit
// night-side limb with edge-on green O(1S) 557.7 nm and red O(1D) 630 nm airglow.
//
// Every high-frequency cloud and snow octave runs on a bent quintic gradient lattice
// rotated by orthogonal matrices (PC_ROT / PC_RINV) and gated by the projected footprint,
// eliminating cubic lattice stair-steps and snow grid peaks across all zooms and limb angles.
// Pure functions: no frame uniforms, textures, or external globals.

const PC_PI: f32 = 3.14159265359;
const PC_ROT: mat3x3f = mat3x3f(
    0.80, 0.36, -0.48,
    -0.60, 0.48, -0.64,
    0.0, 0.80, 0.60,
);
const PC_RINV: mat3x3f = mat3x3f(
    0.80, -0.60, 0.0,
    0.36, 0.48, 0.80,
    -0.48, -0.64, 0.60,
);
const PC_SEA: f32 = 0.455;
const PC_AMBER: vec3f = vec3f(1.0, 0.56, 0.22);
// Earth-like Rayleigh optical depth at zenith in linear RGB for terminator reddening.
const PC_RAYLEIGH: vec3f = vec3f(0.050, 0.099, 0.223);

struct Weather {
    radius_m: f32,
    cover: f32,
    storm: vec3f,
    seed: u32,
    time_s: f32,
}
alias loft_type_Weather = Weather;

struct Clouds {
    tau: f32,
    top_m: f32,
}
alias loft_type_Clouds = Clouds;

struct PlanetRelief {
    land: f32,
    snow: f32,
    valley: f32,
    belt: f32,
}
alias loft_type_PlanetRelief = PlanetRelief;

struct LimbAtmosphere {
    haze: vec3f,
    halo: vec3f,
    line: vec3f,
    airglow: f32,
}
alias loft_type_LimbAtmosphere = LimbAtmosphere;

fn earth_weather() -> Weather {
    return Weather(6.371e6, 0.67, vec3f(0.0), 1u, 0.0);
}

fn limb_day_air() -> LimbAtmosphere {
    return LimbAtmosphere(
        vec3f(0.030, 0.068, 0.125),
        vec3f(0.13, 0.25, 0.37),
        vec3f(1.30, 1.78, 2.45),
        0.0,
    );
}

fn limb_moonlit_air() -> LimbAtmosphere {
    // Moonlit night-side limb with blue-grey rim attenuation and full green+red airglow.
    return LimbAtmosphere(
        0.35 * vec3f(0.048, 0.083, 0.096) * vec3f(0.8, 0.95, 1.2),
        0.30 * vec3f(0.20, 0.28, 0.29),
        0.12 * vec3f(1.68, 1.91, 1.98),
        1.0,
    );
}

fn pc_hash4(seed: vec4u) -> vec4f {
    var v = seed;
    v ^= v >> vec4u(16u);
    v *= 0x7feb352du;
    v ^= v >> vec4u(15u);
    v *= 0x846ca68bu;
    v ^= v >> vec4u(16u);
    return vec4f(v >> vec4u(8u)) * (1.0 / 16777216.0);
}

fn pc_hash2(c: vec2f, salt: u32) -> vec4f {
    let i = vec2u(vec2i(c));
    return pc_hash4((i.x + i.y * 0x9e3779b9u + salt) + vec4u(0u, 0x6c8e9cf5u, 0xb5297a4du, 0x1b56c4e9u));
}

fn pc_hash3(c: vec3f, salt: u32) -> vec4f {
    let i = vec3u(vec3i(c));
    return pc_hash4((i.x + i.y * 0x9e3779b9u + i.z * 0x85ebca6bu + salt) + vec4u(0u, 0x6c8e9cf5u, 0xb5297a4du, 0x1b56c4e9u));
}

fn pc_noise3(p: vec3f) -> f32 {
    var f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    let i = vec3u(vec3i(floor(p)));
    let y = 0x9e3779b9u;
    let z = 0x85ebca6bu;
    let v = i.x + i.y * y + i.z * z + vec4u(0u, 1u, y, y + 1u);
    let s = mix(pc_hash4(v), pc_hash4(v + z), f.z);
    return mix(mix(s.x, s.y, f.x), mix(s.z, s.w, f.x), f.y);
}

// Quintic 3D gradient noise (mean 0, std 0.1909).
fn pc_grad(p: vec3f) -> f32 {
    let i = floor(p);
    let f = p - i;
    let u = f * f * f * (f * (f * 6.0 - 15.0) + 10.0);
    let b = vec3u(vec3i(i));
    let v = b.x + b.y * 0x9e3779b9u + b.z * 0x85ebca6bu + vec4u(0u, 1u, 0x9e3779b9u, 0x9e3779bau);
    let fx = vec4f(f.x, f.x - 1.0, f.x, f.x - 1.0);
    let fy = vec4f(f.y, f.y, f.y - 1.0, f.y - 1.0);
    let w = v + 0x85ebca6bu;
    let d0 = (pc_hash4(v) * 2.0 - 1.0) * fx
           + (pc_hash4(v + 0x5bd1e995u) * 2.0 - 1.0) * fy
           + (pc_hash4(v + 0x27d4eb2fu) * 2.0 - 1.0) * f.z;
    let d1 = (pc_hash4(w) * 2.0 - 1.0) * fx
           + (pc_hash4(w + 0x5bd1e995u) * 2.0 - 1.0) * fy
           + (pc_hash4(w + 0x27d4eb2fu) * 2.0 - 1.0) * (f.z - 1.0);
    let d = mix(d0, d1, u.z);
    return mix(mix(d.x, d.y, u.x), mix(d.z, d.w, u.x), u.y);
}

// Gradient noise on a smoothly bent lattice (~0.6 cell std warp) so no lattice planes
// or zero-crossing grid peaks survive in clouds or alpine snow.
fn pc_bent(q: vec3f) -> f32 {
    let r = q * 0.31 + vec3f(7.7, 1.9, 4.3);
    let w = vec3f(
        pc_grad(r),
        pc_grad(r + vec3f(31.4, 5.2, 0.0)),
        pc_grad(r + vec3f(2.6, 27.1, 9.8)),
    );
    return pc_grad(q + 3.0 * w);
}

// Band-limit window: fades every octave cleanly to its mean before its period drops below ~3 px.
fn pc_fade(f: f32, px: f32) -> f32 {
    return 1.0 - smoothstep(0.15, 0.35, f * px);
}

fn pc_fbm(p: vec3f, f0: f32, octaves: i32, gain: f32, px: f32) -> f32 {
    var q = p * f0;
    var f = f0;
    var a = 1.0;
    var s = 0.0;
    var total = 0.0;
    for (var i = 0; i < octaves; i++) {
        let w = pc_fade(f, px);
        var v = 0.5;
        if w > 0.0 { v = mix(0.5, pc_noise3(q), w); }
        s += a * v;
        total += a;
        a *= gain;
        f *= 2.03;
        q = PC_ROT * q * 2.03 + vec3f(1.7, 9.2, 4.1);
    }
    return s / max(total, 1e-6);
}

// 3D Worley F2 - F1 in cell units (0 on cell rims), for open/closed marine cellular decks.
fn pc_worley(p: vec3f, salt: u32) -> f32 {
    let i = floor(p);
    var f1 = 9.0;
    var f2 = 9.0;
    for (var x = -1; x <= 1; x++) {
        for (var y = -1; y <= 1; y++) {
            for (var z = -1; z <= 1; z++) {
                let c = i + vec3f(f32(x), f32(y), f32(z));
                let d = length(c + pc_hash3(c, salt).xyz - p);
                if d < f1 {
                    f2 = f1;
                    f1 = d;
                } else if d < f2 {
                    f2 = d;
                }
            }
        }
    }
    return f2 - f1;
}

fn pc_seed_vec(seed: u32) -> vec3f {
    return vec3f(
        f32(seed & 255u) * 0.37,
        f32((seed >> 8u) & 255u) * 0.53,
        f32((seed >> 16u) & 255u) * 0.29,
    );
}

// Rotate weather gently eastward around the planet's +y rotation axis with time_s.
fn pc_drift(n: vec3f, time_s: f32) -> vec3f {
    let ang = time_s * 1.8e-5;
    let c = cos(ang);
    let s = sin(ang);
    return vec3f(c * n.x + s * n.z, n.y, -s * n.x + c * n.z);
}

// Two-stage bent-gradient wind advection producing synoptic fronts, comma bands, and shear.
fn pc_wind(n: vec3f, strength: f32, seed_off: vec3f) -> vec3f {
    let r1 = n * 5.0 + vec3f(0.3, 0.7, 1.1) + seed_off;
    let w1 = vec3f(
        pc_grad(r1),
        pc_grad(r1 + vec3f(13.0, 0.0, 0.0)),
        pc_grad(r1 + vec3f(0.0, 17.0, 0.0)),
    );
    let s1 = n + 0.07 * strength * w1;
    let r2 = s1 * 13.0 + vec3f(2.0, 5.0, 8.0) + seed_off;
    let w2 = vec3f(
        pc_grad(r2),
        pc_grad(r2 + vec3f(11.0, 3.0, 0.0)),
        pc_grad(r2 + vec3f(0.0, 7.0, 19.0)),
    );
    return normalize(s1 + 0.025 * strength * w2);
}

// Optional hero tropical cyclone log-spiral warp around `storm` (zero vector disables).
// Returns vec4f(warped_normal, storm_core_boost).
fn pc_storm_warp(n: vec3f, storm: vec3f, time_s: f32) -> vec4f {
    let slen = dot(storm, storm);
    if slen < 0.25 {
        return vec4f(n, 0.0);
    }
    let k = storm * inverseSqrt(slen);
    let r = length(n - k);
    let hemi = select(-1.0, 1.0, k.y >= 0.0);
    let ang = hemi * 3.0 * exp2(-r / 0.026);
    let ca = cos(ang);
    let sa = sin(ang);
    let warped = normalize(n * ca + cross(k, n) * sa + k * dot(k, n) * (1.0 - ca));
    let ref_v = select(vec3f(0.0, 0.0, 1.0), vec3f(1.0, 0.0, 0.0), abs(k.z) > 0.9);
    let b0 = normalize(cross(k, ref_v));
    let b1 = cross(k, b0);
    let q = n - k;
    let phase = time_s * 6.0e-4 * hemi;
    let arms = 0.5 + 0.5 * cos(2.0 * atan2(dot(q, b1), dot(q, b0)) + hemi * 7.5 * log(max(r, 0.002) / 0.01) + phase);
    let core = exp2(-r / 0.028) * mix(0.65, 1.0, arms);
    let eyewall = 0.85 * exp2(-pow((r - 0.0055) / 0.0022, 2.0));
    let eye_clear = mix(0.35, 1.0, smoothstep(0.0018, 0.0044, r));
    return vec4f(warped, max(core, eyewall) * eye_clear);
}

// Grid-free bent-lattice cloud body matching moonlit-clean's exact mean and scale hierarchy.
fn pc_body(m: vec3f, px: f32, k: f32, cover: f32, seed_off: vec3f) -> f32 {
    let q0 = vec3f(m.x, m.y * k, m.z) * 23.0 + seed_off * 23.0;
    let a = pc_bent(q0);
    let b = pc_fade(62.0, px) * pc_bent(PC_ROT * q0 * 2.71 + vec3f(8.1, 1.3, 4.7));
    let c = pc_fade(140.0, px) * pc_bent(PC_ROT * PC_ROT * q0 * 6.13 + vec3f(3.4, 6.6, 0.9));
    let d = pc_fade(417.0, px) * pc_bent(PC_RINV * q0 * 18.13 + vec3f(5.5, 2.2, 7.3));
    // Shift threshold linearly with target cover around Earth's 0.67 mean.
    let shift = (0.67 - clamp(cover, 0.0, 1.0)) * 0.44;
    return smoothstep(0.321 + shift, 0.741 + shift, 0.5 + 0.922 * (0.33 * a + 0.31 * b + 0.22 * c + 0.14 * d));
}

// Wind-aligned bent-lattice cirrus/stratocumulus streaks (mean 0.5, zero uniform weave).
fn pc_streaks(n: vec3f, m: vec3f, k: f32, px: f32, seed_off: vec3f) -> f32 {
    let q = vec3f(m.x, m.y * k, m.z) * 160.0 + seed_off * 160.0;
    let s = pc_fade(160.0 * k, px) * pc_bent(PC_RINV * q)
          + 0.70 * pc_fade(370.0 * k, px) * pc_bent(PC_ROT * q * 2.31 + vec3f(1.0, 4.0, 2.0))
          + 0.49 * pc_fade(830.0 * k, px) * pc_bent(PC_ROT * PC_ROT * q * 5.19 + vec3f(6.0, 1.0, 3.0));
    let amp = smoothstep(0.40, 0.62, pc_fbm(n + vec3f(6.0, 2.0, 8.0) + seed_off, 6.0, 2, 0.5, px));
    return 0.5 + amp * s / 2.19;
}

// Open/closed cellular convection modulation (mean 1.0, footprint-gated).
fn pc_cells(n: vec3f, body: f32, px: f32, seed: u32) -> f32 {
    let sz = smoothstep(0.35, 0.65, pc_fbm(n + vec3f(2.0, 8.0, 5.0), 3.0, 2, 0.5, px));
    let f = mix(75.0, 140.0, sz);
    let fade = pc_fade(f, px);
    if fade <= 0.0 { return 1.0; }
    let p = PC_RINV * n;
    let d = mix(pc_worley(p * 75.0, 0x2c1b3au ^ seed), pc_worley(p * 140.0 + 3.7, 0x51d7e3u ^ seed), sz);
    let s = smoothstep(0.0, 0.3, d);
    let closed = (0.4 + 1.6 * s) / 1.26;
    let open = (0.4 + 1.6 * (1.0 - s)) / 1.14;
    return mix(1.0, mix(open, closed, smoothstep(0.15, 0.50, body)), fade);
}

// Core cloud cover evaluator: returns visible optical depth `tau` and cloud-top height `top_m`.
fn cloud_cover(n: vec3f, footprint_m: f32, weather: Weather) -> Clouds {
    let R = max(weather.radius_m, 1.0e4);
    let cov = clamp(weather.cover, 0.0, 1.0);
    if cov <= 1e-4 {
        return Clouds(0.0, 0.0);
    }
    let px = max(footprint_m, 1.0) / R;
    let seed_off = pc_seed_vec(weather.seed);
    let nd = pc_drift(normalize(n), weather.time_s);
    let st = pc_storm_warp(nd, weather.storm, weather.time_s);
    let wind_reg = smoothstep(0.45, 0.62, pc_fbm(nd + vec3f(3.0, 3.0, 9.0) + seed_off, 2.5, 2, 0.5, px));
    let m = pc_wind(st.xyz, 0.85 * wind_reg, seed_off);
    let k = mix(2.35, 3.0, wind_reg);
    let c = pc_body(m, px, k, cov, seed_off);
    let body = max(c * c, st.w * smoothstep(0.25, 0.72, c + 0.3 * st.w));
    let cell_reg = smoothstep(0.42, 0.62, pc_fbm(nd + vec3f(9.0, 1.0, 4.0) + seed_off, 4.0, 2, 0.5, px));
    let cells = mix(1.0, pc_cells(nd, body, px, weather.seed), 0.55 * cell_reg);
    let thin = 1.0 - smoothstep(0.10, 0.70, body);
    let streaks = pc_streaks(nd, m, mix(2.5, 4.0, wind_reg), px, seed_off);
    let opacity = clamp(body * cells * (1.0 + 4.2 * thin * (streaks - 0.5)), 0.0, 0.995);
    // Map opacity to physical optical depth (0..60) and Earth-scaled cloud-top height (1.5..14 km).
    let tau_base = -log(1.0 - opacity) * mix(5.5, 16.0, smoothstep(0.35, 0.9, opacity));
    let tau = clamp(tau_base + 24.0 * st.w, 0.0, 80.0);
    let scale = R / 6.371e6;
    let top_m = scale * mix(1800.0, 8800.0, saturate(opacity * 0.7 + 0.3 * wind_reg))
              + scale * 5200.0 * st.w;
    return Clouds(tau, top_m * smoothstep(0.02, 0.15, opacity));
}

fn pc_hg(cos_theta: f32, g: f32) -> f32 {
    let g2 = g * g;
    let d = max(1.0 + g2 - 2.0 * g * cos_theta, 1e-4);
    return (1.0 - g2) / (4.0 * PC_PI * d * sqrt(d));
}

fn pc_airmass(mu: f32, h_rel: f32) -> f32 {
    let h = max(h_rel, 1.5e-3);
    let m = max(mu, 0.0);
    return (2.0 + h) / (sqrt(m * m + h * (2.0 + h)) + m);
}

// Composite grid-free orbital clouds over ground albedo and ground emission (e.g. city lights).
// Includes parallax shell shift, terminator-aware Rayleigh reddening, two-stream reflectance,
// two-lobe HG forward silver lining, sunward relief, cast shadow, and diffuse emission transmission.
fn clouds_over(ground_albedo: vec3f, ground_emit: vec3f, n: vec3f, to_eye: vec3f,
               footprint_m: f32, light: vec3f, light_rgb: vec3f, weather: Weather) -> vec3f {
    let nn = normalize(n);
    let eye = normalize(to_eye);
    let ldir = normalize(light);
    let R = max(weather.radius_m, 1.0e4);
    let mu_v = max(dot(nn, eye), 0.05);
    let mu0 = dot(nn, ldir);

    // First sample at ground to obtain cloud-top height, then shift to the parallax shell.
    let c0 = cloud_cover(nn, footprint_m, weather);
    let h_rel = clamp(c0.top_m / R, 0.0, 0.02);
    let n_shell = normalize(nn + h_rel * (eye - mu_v * nn) / max(mu_v, 0.08));
    let cl = cloud_cover(n_shell, footprint_m, weather);

    // Sunward relief sample and sunward ground cast-shadow sample.
    let st_raw = ldir - mu0 * nn;
    let st = select(vec3f(1.0, 0.0, 0.0), normalize(st_raw), dot(st_raw, st_raw) > 1e-8);
    let cl_sun = cloud_cover(normalize(n_shell + 0.004 * st), footprint_m, weather);
    let n_shad = normalize(nn + max(h_rel, 0.0018) * st / max(mu0, 0.25));
    let cl_shad = cloud_cover(n_shad, footprint_m * 2.0, weather);

    // Terminator colour: cloud tops stay lit sqrt(2*h/R) radians past the ground terminator.
    let dip = sqrt(2.0 * max(h_rel, 4.0e-4));
    let top_vis = smoothstep(-dip, 0.04, mu0);
    let am_top = pc_airmass(mu0 + dip * 0.5, max(h_rel, 0.0015));
    let e_top = light_rgb * exp(-PC_RAYLEIGH * am_top) * top_vis;
    let am_gnd = pc_airmass(mu0, 0.0015);
    let e_gnd = light_rgb * exp(-PC_RAYLEIGH * am_gnd) * max(mu0, 0.0);

    // Two-stream reflectance & conservative diffuse transmittance (g = 0.85).
    let tau_eff = 0.15 * cl.tau;
    let refl = tau_eff / (2.0 + tau_eff);
    let t_diff = 1.0 - refl;

    // Relief modulation from optical depth gradient toward the light.
    let op0 = 1.0 - exp(-0.18 * cl.tau);
    let op1 = 1.0 - exp(-0.18 * cl_sun.tau);
    let relief = clamp(1.0 + 1.4 * (op0 - op1), 0.55, 1.55);

    // Two-lobe Henyey-Greenstein single scattering (bright thin edges / silver lining).
    let cos_th = dot(-ldir, eye);
    let phase = 0.70 * pc_hg(cos_th, 0.80) + 0.30 * pc_hg(cos_th, -0.20);
    let mu0_pos = max(mu0 + 0.5 * dip, 0.04);
    let single = phase * (mu0_pos / (mu0_pos + mu_v))
               * (1.0 - exp(-cl.tau * (1.0 / mu0_pos + 1.0 / mu_v)))
               * exp(-0.22 * cl.tau);

    let l_cloud = e_top * (mu0_pos / PC_PI * refl * relief + 0.85 * single);
    let shadow = exp(-0.22 * cl_shad.tau / max(mu0, 0.20));
    let l_ground = ground_albedo * (e_gnd / PC_PI) * shadow;
    return l_cloud + t_diff * (l_ground + ground_emit);
}

// Grid-free continents and bent-lattice alpine snow ranges + dendritic valley floors.
// Eliminates cubic gradient-noise zero-crossing snow peaks (Round 5/6 pcAlps fix).
fn planet_alpine(n: vec3f, footprint_m: f32, radius_m: f32, seed: u32) -> PlanetRelief {
    let nn = normalize(n);
    let R = max(radius_m, 1.0e4);
    let px = max(footprint_m, 1.0) / R;
    let seed_off = pc_seed_vec(seed);

    let w_land = vec3f(
        pc_noise3(nn * 3.1 + 0.5 + seed_off),
        pc_noise3(nn * 3.1 + 4.4 + seed_off),
        pc_noise3(nn * 3.1 + 9.9 + seed_off),
    ) - 0.5;
    let l = pc_fbm(nn + 0.22 * w_land + vec3f(1.93, 0.61, 2.47) + seed_off, 4.3, 7, 0.55, px);
    let edge = 0.002 + 5.0 * px;
    let land = smoothstep(PC_SEA - edge, PC_SEA + edge, l);

    let inland = smoothstep(PC_SEA + 0.008, PC_SEA + 0.04, l);
    let belt = inland * smoothstep(0.58, 0.67, pc_fbm(nn + vec3f(5.1, 0.3, 2.2) + seed_off, 7.0, 3, 0.5, px));
    if belt <= 0.001 {
        return PlanetRelief(land, 0.0, 0.0, 0.0);
    }
    let w = vec3f(
        pc_noise3(nn * 37.0 + 1.3 + seed_off),
        pc_noise3(nn * 37.0 + 6.1 + seed_off),
        pc_noise3(nn * 37.0 + 2.9 + seed_off),
    ) - 0.5;
    var q = (nn + 0.004 * w) * 70.0 + seed_off * 70.0;
    var f = 70.0;
    var e = 0.0;
    var total = 0.0;
    var a = 1.0;
    var prev = 1.0;
    for (var i = 0; i < 5; i++) {
        var r = 0.5;
        let wt = pc_fade(f, px);
        if wt > 0.0 {
            r = mix(0.5, 1.0 - smoothstep(0.0, 0.30, abs(pc_bent(q))), wt);
        }
        e += a * r * (0.3 + 0.7 * prev);
        total += a;
        prev = r;
        a *= 0.55;
        f *= 2.1;
        q = PC_ROT * q * 2.1 + vec3f(2.3, 5.1, 0.9);
    }
    e /= max(total, 1e-6);
    let rag = pc_fbm(nn + vec3f(0.4, 2.2, 6.0) + seed_off, 40.0, 4, 0.6, px);
    let cover = smoothstep(0.4, 0.6, belt * (0.6 + 0.6 * rag));
    let snow = cover * smoothstep(0.20, 0.62, e);
    let valley = cover * (1.0 - smoothstep(0.20, 0.40, e));
    return PlanetRelief(land, snow, valley, belt);
}

fn pc_line(v: f32, k: f32, w0: f32, px: f32) -> f32 {
    let w = sqrt(w0 * w0 + pow(0.8 * k * px, 2.0));
    return (w0 / w) * exp2(-v * v / (w * w));
}

fn pc_chart(n: vec3f) -> vec2f {
    return vec2f(dot(n, vec3f(0.909, 0.416, 0.0)), dot(n, vec3f(0.094, -0.205, 0.974)));
}

fn pc_metros(x: vec2f, px: f32) -> vec2f {
    let S = 22.0;
    let p = x * S;
    let i = floor(p);
    let fc = px * S;
    let line = sqrt(0.0009 + fc * fc);
    var dens = 0.0;
    var road = 0.0;
    for (var j = -1; j <= 1; j++) {
        for (var k = -1; k <= 1; k++) {
            let c = i + vec2f(f32(j), f32(k));
            let h = pc_hash2(c, 0x51ed27u);
            let a = c + 0.15 + 0.7 * h.xy;
            let sz = pow(h.z, 5.0);
            let r = 0.10 + 0.42 * sz;
            let d = p - a;
            dens += (0.25 + 2.2 * sz) * exp2(-dot(d, d) / (r * r));
            for (var e = 0; e < 2; e++) {
                let o = select(vec2f(0.0, 1.0), vec2f(1.0, 0.0), e == 0);
                let hn = pc_hash2(c + o, 0x51ed27u);
                let b = c + o + 0.15 + 0.7 * hn.xy;
                let keep = step(0.34, fract(h.w * 7.31 + f32(e) * 0.53));
                let ab = b - a;
                let u = clamp(dot(d, ab) / max(dot(ab, ab), 1e-6), 0.0, 1.0);
                let dd = d - ab * u;
                let rank = 0.3 + 0.7 * max(sz, pow(hn.z, 5.0));
                road += keep * rank * (0.03 / line) * exp2(-dot(dd, dd) / (line * line));
            }
        }
    }
    return vec2f(dens, road);
}

fn pc_points(x: vec2f, S: f32, d: f32, px: f32, salt: u32) -> f32 {
    let r = 0.09;
    let mean = clamp(d, 0.0, 1.0) * 0.97 * PC_PI * r * r / 0.693147;
    let fade = pc_fade(S, px);
    if fade <= 0.0 { return mean; }
    let p = x * S;
    let h = pc_hash2(floor(p), salt);
    let b = 0.4 + 4.0 * pow(h.z, 6.0);
    let keep = smoothstep(h.w - 0.08, h.w + 0.08, d);
    let q = fract(p) - (0.2 + 0.6 * h.xy);
    let fp = 0.45 * S * px;
    let v = r * r + fp * fp;
    return mix(mean, b * keep * (r * r / v) * exp2(-dot(q, q) / v), fade);
}

// Orbital city-light settlement web along coasts, alpine valley floors, rivers, and metro highways,
// with footprint-conserving amber points and warm cloud-diffused city glow.
fn planet_city_lights(n: vec3f, relief: PlanetRelief, cloud_opacity: f32,
                      footprint_m: f32, radius_m: f32, gain: f32) -> vec3f {
    let nn = normalize(n);
    let R = max(radius_m, 1.0e4);
    let px = max(footprint_m, 1.0) / R;
    let x = pc_chart(nn);
    let reach = smoothstep(0.45, 0.60, pc_fbm(nn + vec3f(9.0, 2.0, 6.0), 8.0, 2, 0.5, px));
    let coast = relief.land * (1.0 - relief.belt) * (0.25 + 0.75 * smoothstep(0.40, 0.60, pc_fbm(nn + vec3f(2.0, 7.0, 3.0), 16.0, 3, 0.5, px))) * (1.0 - smoothstep(0.0, 0.85, relief.snow));
    let river = relief.land * (1.0 - relief.belt) * reach * pc_line(pc_grad((nn + vec3f(3.0, 1.0, 4.0)) * 24.0), 0.7 * 24.0, 0.035, px);
    let m = pc_metros(x, px);
    let web = 0.45 * coast + 0.90 * relief.valley + 0.60 * river + 0.50 * min(m.y, 1.0) * relief.land;
    let metro = relief.land * m.x;
    let dens = relief.land * (web * (0.7 + 0.6 * min(m.x, 2.0)) + 0.5 * smoothstep(1.0, 2.2, m.x));
    let pts = 0.30 * pc_points(x, 90.0, 0.6 * dens, px, 0x1a2b3cu)
            + 0.80 * pc_points(x, 220.0, dens, px, 0x4d5e6fu)
            + 0.90 * pc_points(x, 540.0, dens, px, 0x70a1b2u)
            + 0.70 * pc_points(x, 1300.0, dens, px, 0xc3d4e5u);
    let cov = clamp(cloud_opacity, 0.0, 1.0);
    let through = 1.0 - 0.85 * cov;
    let m_cap = min(metro, 1.5);
    var c = PC_AMBER * (0.12 * pts * (1.0 + 1.5 * m_cap * m_cap) + 0.012 * web) * through;
    c += vec3f(1.0, 0.62, 0.30) * m_cap * (0.0004 + 0.010 * cov);
    return c * gain;
}

// Anti-aliased orbital limb composite with Rayleigh haze/halo/limb-line and edge-on
// green O(1S) 557.7 nm (~95 km, soft olive band) + red O(1D) 630 nm (~250 km) airglow.
fn planet_limb_airglow(space: vec3f, terrain: vec3f, rd: vec3f, sun_dir: vec3f,
                       limb: f32, pixel_rad: f32, day: f32, air: LimbAtmosphere) -> vec3f {
    let width = sqrt(0.00135 * 0.00135 + pixel_rad * pixel_rad);
    var surface = terrain;
    if limb <= 0.0 {
        surface = vec3f(0.029, 0.046, 0.052) * day * length(air.haze) / 0.1361;
    }
    let forward = pow(max(0.0, dot(normalize(rd), normalize(sun_dir))), 8.0);
    var base = mix(space, surface, smoothstep(-width, width, limb));
    let haze = 0.037 + width;
    let halo = 0.006 + width;
    let sunlight = day * (0.84 + 1.13 * forward);
    let h = abs(limb);
    base += air.haze * (0.037 / haze) * sunlight * exp2(-h * select(2.2, 0.95, limb > 0.0) / haze);
    base += air.halo * (0.006 / halo) * sunlight * exp2(-h / halo);
    base += air.line * sunlight * (0.00135 / width) * exp2(-limb * limb / (width * width));
    if air.airglow > 0.0 {
        // Green O(1S) 557.7 nm band (~95 km altitude) and diffuse red O(1D) 630 nm shell (~250 km).
        let wg = sqrt(0.0045 * 0.0045 + pixel_rad * pixel_rad);
        base += air.airglow * vec3f(0.026, 0.042, 0.006) * (0.0045 / wg) * exp2(-pow((limb + 0.0222) / wg, 2.0));
        base += air.airglow * vec3f(0.014, 0.003, 0.0022) * exp2(-pow((limb + 0.052) / 0.016, 2.0));
    }
    return base;
}
