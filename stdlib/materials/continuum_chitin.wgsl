// Iridescent Segmented Chitin Exoskeleton — Causal 3-Scale Continuum Material.
// Include continuum.wgsl and supply continuum_load(i: u32) -> ContinuumRow.
// Physical coordinates: metric U runs across parallel micro-riblets, V runs along
// the anatomical flow axis (anterior-to-posterior on elytra/pronotum, axial on legs).
//
// Bank 0: Intact layered beetle epicuticle (emerald-bronze-violet structural sheen,
//         fine parallel micro-riblets, crisp concave setal pore pits, faint cell scale).
// Bank 1: Scuffed/abraded exocuticle (same registered riblets and pore pits, knocked-down
//         crests, directional bark-scrape micro-scratches, matte dark brown roughness).

const CHITIN_TAU = 6.28318530718;
const CHITIN_PI = 3.14159265359;
const CHITIN_SPAN_M = 0.032; // 256 * 0.000125 m = 32 mm periodic donor tile

fn chitin_rand(k: u32) -> f32 {
    return f32(continuum_hash(k) >> 8u) * (1.0 / 16777216.0);
}

fn chitin_rand2(ix: i32, iy: i32, period_x: i32, period_y: i32, seed: u32) -> vec4f {
    let wx = u32(((ix % period_x) + period_x) % period_x);
    let wy = u32(((iy % period_y) + period_y) % period_y);
    let h0 = continuum_hash(wx * 73856093u ^ wy * 19349663u ^ continuum_hash(seed));
    let h1 = continuum_hash(h0 ^ 0x9e3779b9u);
    let h2 = continuum_hash(h1 ^ 0x85ebca6bu);
    let h3 = continuum_hash(h2 ^ 0xc2b2ae35u);
    return vec4f(
        f32(h0 >> 8u) * (1.0 / 16777216.0),
        f32(h1 >> 8u) * (1.0 / 16777216.0),
        f32(h2 >> 8u) * (1.0 / 16777216.0),
        f32(h3 >> 8u) * (1.0 / 16777216.0)
    );
}

// Smooth periodic value noise on a toroidal integer grid (exact seam closure on [0,1)^2).
fn chitin_pnoise(uv: vec2f, nx: i32, ny: i32, seed: u32) -> f32 {
    let p = uv * vec2f(f32(nx), f32(ny));
    let c = vec2i(floor(p));
    let f = fract(p);
    let u = f * f * (3.0 - 2.0 * f);
    let a = chitin_rand2(c.x, c.y, nx, ny, seed).x;
    let b = chitin_rand2(c.x + 1, c.y, nx, ny, seed).x;
    let d = chitin_rand2(c.x, c.y + 1, nx, ny, seed).x;
    let e = chitin_rand2(c.x + 1, c.y + 1, nx, ny, seed).x;
    return mix(mix(a, b, u.x), mix(d, e, u.x), u.y);
}

fn chitin_pfbm(uv: vec2f, nx: i32, ny: i32, seed: u32) -> f32 {
    var sum = 0.0;
    var amp = 0.5;
    var norm = 0.0;
    var fx = nx;
    var fy = ny;
    for (var i = 0u; i < 3u; i++) {
        sum += amp * chitin_pnoise(uv, fx, fy, seed + i * 97u);
        norm += amp;
        amp *= 0.5;
        fx *= 2;
        fy *= 2;
    }
    return sum / norm;
}

struct ChitinSample {
    height_m: f32,
    roughness: f32,
    film_integrity: f32,
    pigment_res: vec3f,
    pit_mask: f32,
    scratch_mask: f32,
}

// Evaluates one exact periodic donor point on uv in [0, 1)^2.
// Relief depth scales riblet & punctation amplitude without shifting registered features.
fn chitin_eval_donor(uv: vec2f, seed: u32, relief_scale: f32, worn: bool) -> ChitinSample {
    let rs = clamp(relief_scale, 0.35, 1.8);
    // Gentle organic longitudinal warp (strictly periodic so tile edges match to 0.0).
    let warp_u = 0.0085 * sin(CHITIN_TAU * (uv.y * 2.0 + chitin_rand(seed + 11u)))
               + 0.0042 * cos(CHITIN_TAU * (uv.y * 4.0 + uv.x * 1.0 + chitin_rand(seed + 23u)));
    let warp_v = 0.0055 * sin(CHITIN_TAU * (uv.x * 3.0 + chitin_rand(seed + 37u)));
    let u_w = uv.x + warp_u;
    let v_w = uv.y + warp_v;

    // 1. Fine parallel micro-riblets (longitudinal beetle elytral striae + subtle sub-ridges).
    //    Integer cycles (24 primary, 48 harmonic) guarantee seamless toroidal wrap.
    let ph1 = CHITIN_TAU * (u_w * 24.0 + 0.08 * sin(CHITIN_TAU * (v_w * 3.0 + chitin_rand(seed + 53u))));
    let ph2 = CHITIN_TAU * (u_w * 48.0 - 0.12 * cos(CHITIN_TAU * (v_w * 5.0 + chitin_rand(seed + 71u))));
    // Broad glossy ridges separated by narrower crisp troughs (not a plain sine wave).
    let riblet_primary = pow(0.5 + 0.5 * cos(ph1), 0.72);
    let riblet_mod = 0.72 + 0.28 * chitin_pnoise(uv, 6, 4, seed + 109u);
    let riblet_sub = 0.5 + 0.5 * sin(ph2 + 0.55);
    let riblet_h = (0.000105 * riblet_primary * riblet_mod + 0.000018 * riblet_sub) * rs;

    // 2. Subtle epicuticular polygonal micro-dimple variation (very soft, never cobwebbed).
    let cell_n = chitin_pfbm(uv, 10, 10, seed + 211u);
    let macro_mottle = chitin_pfbm(uv, 4, 4, seed + 307u);
    let cell_h = 0.000016 * (cell_n - 0.5) * rs;

    // 3. Registered dermal pore pits / punctations (two staggered periodic grids).
    //    Jittered centers with raised glossy rims and darker concave interiors.
    var pit_depth = 0.0;
    var pit_rim = 0.0;
    var pit_mask = 0.0;
    for (var layer = 0u; layer < 2u; layer++) {
        let nx = select(12, 20, layer == 1u);
        let ny = select(10, 18, layer == 1u);
        let density = select(0.76, 0.42, layer == 1u);
        let base_rad = select(0.19, 0.13, layer == 1u);
        let lseed = seed + select(419u, 911u, layer == 1u);
        let g = vec2f(u_w, v_w) * vec2f(f32(nx), f32(ny));
        let cell = vec2i(floor(g));
        let f = fract(g);
        for (var oy = -1; oy <= 1; oy++) {
            for (var ox = -1; ox <= 1; ox++) {
                let nb = cell + vec2i(ox, oy);
                let rnd = chitin_rand2(nb.x, nb.y, nx, ny, lseed);
                if rnd.w > density { continue; }
                let center = vec2f(f32(ox), f32(oy)) + vec2f(0.22 + 0.56 * rnd.x, 0.22 + 0.56 * rnd.y);
                var delta = f - center;
                // Slightly elongate punctations along the anatomical flow axis (V).
                delta.y *= 0.80;
                // Bias slightly toward riblet troughs on primary pits for biological causation.
                let rad = base_rad * (0.78 + 0.46 * rnd.z);
                let d = length(delta) / rad;
                if d < 1.65 {
                    // Smooth bowl depression + gentle raised lip around d ~ 1.12.
                    let bowl = pow(saturate(1.0 - d * d), 1.55);
                    let lip = exp(-pow((d - 1.10) * 3.8, 2.0));
                    let amp = select(1.0, 0.58, layer == 1u);
                    pit_depth = max(pit_depth, bowl * amp);
                    pit_rim = max(pit_rim, lip * amp * 0.45);
                    pit_mask = max(pit_mask, smoothstep(0.95, 0.25, d) * amp);
                }
            }
        }
    }
    let pit_h = (-0.000145 * pit_depth + 0.000028 * pit_rim) * rs;

    // 4. Registered directional abrasion micro-scratches (subtle on intact, prominent on worn).
    var scratch = 0.0;
    let s_count = select(3u, 8u, worn);
    for (var s = 0u; s < 8u; s++) {
        if s >= s_count { break; }
        let hs = seed + 1301u + s * 223u;
        // Exact integer direction vectors guarantee periodic wrap across [0,1)^2.
        let a_list = array<vec2f, 8>(
            vec2f(1.0, 2.0), vec2f(-1.0, 3.0), vec2f(2.0, -1.0), vec2f(1.0, 4.0),
            vec2f(-2.0, 3.0), vec2f(3.0, 1.0), vec2f(-1.0, -2.0), vec2f(2.0, 3.0)
        );
        let k = a_list[s];
        let phase = uv.x * k.x + uv.y * k.y + chitin_rand(hs + 7u);
        let line_dist = abs(fract(phase) - 0.5);
        // Modulate along scratch length so gouges taper naturally rather than looping endlessly.
        let along = uv.x * (-k.y) + uv.y * k.x + chitin_rand(hs + 17u);
        let gate = smoothstep(0.35, 0.72, 0.5 + 0.5 * sin(CHITIN_TAU * along + chitin_rand(hs + 29u) * CHITIN_TAU));
        let w = select(0.011, 0.019, s >= 3u);
        let sc = (1.0 - smoothstep(0.0, w, line_dist)) * gate;
        scratch = max(scratch, sc);
    }

    let wear_k = select(1.0, 0.48, worn);
    let scratch_h = -scratch * select(0.000018, 0.000058, worn) * rs;
    let h_total = (riblet_h + cell_h) * wear_k + pit_h * mix(1.0, 0.65, f32(worn)) + scratch_h;

    // Roughness ledger:
    // - Intact epicuticle ridges: glossy organic chitin (0.17 - 0.25)
    // - Intact pore pits: matte-satin organic recess (0.40 - 0.54)
    // - Scuffed/worn bank: abraded matte dark brown cuticle (0.52 - 0.74)
    let r_intact = clamp(0.185 + 0.055 * (1.0 - riblet_primary) + 0.045 * (macro_mottle - 0.5)
                         + 0.24 * pit_mask + 0.22 * scratch, 0.14, 0.78);
    let r_worn = clamp(0.56 + 0.10 * (1.0 - riblet_primary) + 0.08 * (cell_n - 0.5)
                       + 0.10 * pit_mask + 0.14 * scratch, 0.40, 0.88);
    let roughness = select(r_intact, r_worn, worn);

    // Thin-film structural integrity (pigment_phase.a):
    // Drops inside pore pits and along scratches, and drops sharply on worn donor.
    let f_intact = saturate(0.92 + 0.08 * riblet_primary - 0.58 * pit_mask - 0.45 * scratch
                            - 0.08 * (1.0 - macro_mottle));
    let f_worn = saturate(0.22 + 0.12 * (1.0 - riblet_primary) - 0.20 * pit_mask - 0.18 * scratch);
    let film_integrity = select(f_intact, f_worn, worn);

    // Zero-centered linear pigment residual packed into ContinuumRow.w0 with gain = 0.5.
    let res_intact = vec3f(
        0.04 * (macro_mottle - 0.5) + 0.03 * (cell_n - 0.5) - 0.08 * pit_mask + 0.03 * scratch,
        0.05 * (macro_mottle - 0.5) + 0.02 * (riblet_primary - 0.5) - 0.09 * pit_mask - 0.01 * scratch,
        0.03 * (cell_n - 0.5) - 0.07 * pit_mask - 0.02 * scratch
    );
    let res_worn = vec3f(
        0.10 + 0.06 * (macro_mottle - 0.5) - 0.08 * pit_mask + 0.07 * scratch,
        0.02 + 0.03 * (cell_n - 0.5) - 0.07 * pit_mask + 0.02 * scratch,
        -0.04 + 0.01 * (macro_mottle - 0.5) - 0.05 * pit_mask - 0.02 * scratch
    );
    let pigment_res = clamp(select(res_intact, res_worn, worn), vec3f(-0.46), vec3f(0.46));

    return ChitinSample(h_total, roughness, film_integrity, pigment_res, pit_mask, scratch);
}

fn continuum_chitin_donor(uv: vec2f, seed: u32, relief_scale: f32, pitch_m: f32, worn: bool) -> ContinuumTexel {
    let e = 1.0 / 1024.0;
    let dx_m = e * (256.0 * pitch_m);
    let c = chitin_eval_donor(uv, seed, relief_scale, worn);
    let hu0 = chitin_eval_donor(fract(uv - vec2f(e, 0.0)), seed, relief_scale, worn).height_m;
    let hu1 = chitin_eval_donor(fract(uv + vec2f(e, 0.0)), seed, relief_scale, worn).height_m;
    let hv0 = chitin_eval_donor(fract(uv - vec2f(0.0, e)), seed, relief_scale, worn).height_m;
    let hv1 = chitin_eval_donor(fract(uv + vec2f(0.0, e)), seed, relief_scale, worn).height_m;
    let slope = vec2f(hu1 - hu0, hv1 - hv0) / (2.0 * dx_m);
    let r4 = pow(c.roughness, 4.0);
    return ContinuumTexel(
        vec4f(c.pigment_res, c.film_integrity),
        vec4f(slope, 1000.0 * c.height_m, r4),
        vec4f(slope.x * slope.x, slope.x * slope.y, slope.y * slope.y, c.pit_mask)
    );
}

// Physical multilayer beetle-cuticle Bragg reflection (Bouligand helicoidal stack).
// Returns linear RGB specular iridescence tint driven by viewing cosine and local
// optical spacing (nm). Sweeps realistically: gold-bronze -> emerald -> teal -> violet.
fn chitin_spectral_rgb(lambda_nm: f32) -> vec3f {
    // Smooth positive analytic CIE-like primaries peaking at 605, 540, 452 nm.
    let r = exp(-0.5 * pow((lambda_nm - 602.0) / 40.0, 2.0))
          + 0.28 * exp(-0.5 * pow((lambda_nm - 432.0) / 24.0, 2.0));
    let g = exp(-0.5 * pow((lambda_nm - 538.0) / 44.0, 2.0));
    let b = exp(-0.5 * pow((lambda_nm - 454.0) / 36.0, 2.0));
    return vec3f(r, g, b);
}

fn chitin_thin_film_bragg(n_dot_v: f32, thickness_nm: f32, roughness: f32, integrity: f32) -> vec3f {
    let n_film = 1.56;
    let cos_i = clamp(n_dot_v, 0.0, 1.0);
    let sin2_t = (1.0 - cos_i * cos_i) / (n_film * n_film);
    let cos_t = sqrt(max(0.0, 1.0 - sin2_t));
    // Primary constructive wavelength (nm):
    // thickness_nm ~ 548 nm at normal -> emerald-gold; at grazing cos_t ~ 0.77 -> 422 nm violet!
    let lam_peak = thickness_nm * cos_t;
    // Roughness broadens the Bragg band slightly (micro-facet angle dispersion).
    let sigma = mix(28.0, 72.0, saturate(roughness));
    var spec = vec3f(0.0);
    var wsum = 0.0;
    for (var i = 0; i < 7; i++) {
        let lam = 415.0 + f32(i) * 44.0;
        let d = (lam - lam_peak) / sigma;
        let w = exp(-0.5 * d * d);
        // Secondary subtle red/bronze harmonic shift gives authentic beetle metallic-bronze depth.
        let d2 = (lam - lam_peak * 1.19) / (sigma * 1.25);
        let w2 = 0.30 * exp(-0.5 * d2 * d2);
        spec += (w + w2) * chitin_spectral_rgb(lam);
        wsum += w + w2;
    }
    // Deep saturated jewel-beetle multilayer Bragg reflection:
    // rich emerald & copper-bronze near normal, peacock teal at mid-oblique, deep royal violet at grazing!
    let tint = spec / max(wsum * 0.50, 0.16);
    let jewel = pow(max(tint, vec3f(0.0)), vec3f(1.25));
    let schlick = pow(1.0 - cos_i, 5.0);
    // Keep dielectric base F0 restrained and let multilayer Bragg dominate color (avoid silvery white wash).
    let film_f0 = mix(vec3f(0.036), saturate(jewel * vec3f(0.46, 0.54, 0.62) + vec3f(0.008, 0.012, 0.010)), integrity);
    let grazing_tint = mix(vec3f(0.82), vec3f(0.42, 0.24, 0.88), integrity);
    let base_refl = mix(film_f0, grazing_tint, schlick * 0.58);
    // Strong authentic violet-indigo structural shift on steep grazing carapace curves.
    let grazing_violet = pow(1.0 - cos_i, 2.15) * integrity * vec3f(0.28, 0.07, 0.56);
    // Warm burnished bronze shift across mid-oblique dome curvature.
    let mid_bronze = exp(-pow((cos_i - 0.68) / 0.18, 2.0)) * integrity * vec3f(0.22, 0.11, 0.02);
    return max(vec3f(0.0), base_refl + grazing_violet + mid_bronze);
}

struct ChitinSurface {
    albedo: vec3f,
    normal: vec3f,
    tangent: vec3f,
    roughness: f32,
    film_nm: f32,
    film_integrity: f32,
    wear_mask: f32,
    pit_mask: f32,
    macro_state: ContinuumMacroState,
}

// Evaluates the full 3-scale Causal Continuum Chitin surface at world/rest point p_m.
// - p_m: rest/object-local position in metres (scaled to beetle proportions)
// - ng: unit geometric normal
// - flow_dir_hint: preferred anatomical flow tangent (anterior->posterior or axial along limb)
// - fp: metric footprint from screen derivatives or ray cone
// - plate_id: anatomical segment ID (breaks meso texture cleanly across joints/sutures)
// - seam_dist_m: distance in metres to nearest suture/articulation seam
// - ridge_wear: geometric ridge/edge abrasion driver in [0, 1]
// - controls: (film_nm, wear_strength, iridescence_strength, seed)
fn continuum_chitin_surface(
    p_m: vec3f,
    ng: vec3f,
    flow_dir_hint: vec3f,
    fp: MaterialFootprint,
    plate_id: u32,
    seam_dist_m: f32,
    ridge_wear: f32,
    controls: vec4f
) -> ChitinSurface {
    let base_film_nm = controls.x;
    let wear_amt = controls.y;
    let irid_amt = controls.z;
    let seed = u32(controls.w);
    let gain = 0.5;
    let pitch_m = CHITIN_SPAN_M / 256.0;

    // Construct an anatomical tangent frame where V aligns to flow_dir_hint.
    var flow = flow_dir_hint - ng * dot(ng, flow_dir_hint);
    if dot(flow, flow) < 1e-6 {
        flow = continuum_surface_frame(ng)[1];
    } else {
        flow = normalize(flow);
    }
    let across = normalize(cross(flow, ng));
    let frame_ts = mat3x3f(across, flow, ng);

    // --- LAYER 1: MACRO (0.01 m – 20 m, live in 3D rest space) ---
    // Low-frequency organic wear & film thickness shifts (capped well below hero seam/ridge cues).
    let p_salt = f32(continuum_hash(seed ^ plate_id * 2654435761u) & 4095u) * 0.001;
    let macro_wave = 0.5 + 0.5 * sin(dot(p_m, vec3f(14.0, 9.0, 11.0)) + p_salt * 6.28)
                   * cos(dot(p_m, vec3f(7.0, -13.0, 17.0)) - p_salt * 4.1);
    let fine_wave = 0.5 + 0.5 * sin(dot(p_m, vec3f(37.0, 29.0, 41.0)) + p_salt * 11.0);
    let seam_wear = 1.0 - smoothstep(0.0015, 0.016, seam_dist_m);
    let wear_mask = saturate(wear_amt * (
        0.58 * ridge_wear +
        0.52 * seam_wear +
        0.22 * macro_wave * smoothstep(0.15, 0.90, ridge_wear + seam_wear) +
        0.10 * (fine_wave - 0.35)
    ));

    // Film thickness drifts organically across curved anatomical plates:
    // warm bronze-gold on high convex shoulders, deep emerald across mid-dome,
    // teal/cobalt-violet near suture rims and tapered margins.
    let plate_shift = (chitin_rand(seed + plate_id * 313u) - 0.5) * 32.0;
    let local_film_nm = clamp(
        base_film_nm + plate_shift + 42.0 * (macro_wave - 0.5) - 58.0 * seam_wear + 24.0 * ridge_wear,
        400.0, 680.0
    );

    // Build metric UV in the anatomical frame so riblets curve smoothly along elytra & legs.
    let uv_m = vec2f(dot(p_m, across), dot(p_m, flow)) + vec2f(
        chitin_rand(seed + plate_id * 97u) * 0.013,
        chitin_rand(seed + plate_id * 193u) * 0.017
    );
    let uv = uv_m / CHITIN_SPAN_M;

    let dx_uv = vec2f(dot(fp.dx_m, across), dot(fp.dx_m, flow)) / pitch_m;
    let dy_uv = vec2f(dot(fp.dy_m, across), dot(fp.dy_m, flow)) / pitch_m;
    let lod = clamp(log2(max(1.0, continuum_major_axis(dot(dx_uv, dx_uv), dot(dx_uv, dy_uv), dot(dy_uv, dy_uv)))), 0.0, 8.0);

    // --- LAYER 2: MESO (2x256^2 linear-moment pyramid) ---
    // Blend intact (bank 0) and scuffed matte-brown (bank 1) registered donors.
    var tex: ContinuumTexel;
    if lod >= 8.0 {
        tex = continuum_mix(
            continuum_unpack_texel(continuum_load(continuum_level_offset(0u, 8u)), gain),
            continuum_unpack_texel(continuum_load(continuum_level_offset(1u, 8u)), gain),
            wear_mask
        );
    } else {
        // allow_rotate = false preserves parallel micro-riblet orientation across cells!
        let t0 = continuum_sample_meso_tri(0u, uv, lod, gain, seed, plate_id, false);
        let t1 = continuum_sample_meso_tri(1u, uv, lod, gain, seed, plate_id, false);
        tex = continuum_mix(t0, t1, wear_mask);
    }
    let m = continuum_reconstruct_moments(tex);
    let pit_mask = saturate(tex.second_mask.w);

    // --- LAYER 3: MICRO (analytic ultra-fine epicuticle striae, strictly bandwidth-gated) ---
    let f_micro_cpm = 2200.0; // ~0.45 mm pitch ultra-fine sheen grooves
    var micro_slope = vec2f(0.0);
    var micro_loss = 0.0;
    let micro_amp = mix(0.045, 0.018, wear_mask) * (1.0 - 0.65 * pit_mask);
    let micro_gain = continuum_band_gain(fp.min_axis_m, f_micro_cpm * 0.75, f_micro_cpm * 1.4);
    if continuum_band_active(fp.min_axis_m, f_micro_cpm * 0.75) {
        let phase_u = CHITIN_TAU * uv_m.x * f_micro_cpm + 1.4 * sin(CHITIN_TAU * uv_m.y * 85.0);
        let phase_v = CHITIN_TAU * uv_m.y * (f_micro_cpm * 0.55);
        micro_slope = vec2f(
            cos(phase_u) * micro_amp,
            cos(phase_v + 0.7) * micro_amp * 0.32
        ) * micro_gain;
    }
    micro_loss = 0.5 * micro_amp * micro_amp * 1.10 * (1.0 - micro_gain * micro_gain);

    // Causal micro-chatter along suture/joint seams when resolved.
    if continuum_band_active(fp.min_axis_m, 900.0) && seam_wear > 0.05 {
        let sg = continuum_band_gain(fp.min_axis_m, 650.0, 1400.0);
        let ch = sin(dot(p_m, vec3f(920.0, 610.0, 840.0)) + p_salt * 31.0);
        micro_slope += vec2f(ch * 0.075, -ch * 0.042) * seam_wear * sg;
    }

    // Single-ledger roughness fold: moment variance + rejected micro variance.
    let r_eff = clamp(continuum_fold_residual_variance(m.r_eff, micro_loss), 0.12, 0.90);

    // Recombine normal via RNM in anatomical tangent frame.
    let detail_ts = normalize(vec3f(-m.mu - micro_slope, 1.0));
    let world_n = normalize(frame_ts * detail_ts);

    // Compose dark organic melanin-chitin base albedo:
    // Very deep jewel-black emerald under intact iridescent film so Bragg color pops richly,
    // contrasting cleanly against warmer dark espresso matte-brown where scuffed on ridges/joints.
    let base_intact = vec3f(0.008, 0.022, 0.013);
    let base_worn = vec3f(0.082, 0.040, 0.020);
    let base_pit = vec3f(0.010, 0.007, 0.005);
    var a0 = mix(base_intact, base_worn, wear_mask);
    a0 = mix(a0, base_pit, pit_mask * 0.72);
    let albedo = continuum_compose_albedo(a0, tex.pigment_phase.rgb, 0.72, vec3f(0.0), 0.0);

    let film_integrity = saturate(tex.pigment_phase.a * irid_amt * (1.0 - 0.88 * wear_mask));

    let ms = ContinuumMacroState(
        seam_dist_m,
        across,
        plate_id,
        flow,
        wear_mask,
        a0,
        r_eff,
        pit_mask,
        ng,
        0.0
    );
    return ChitinSurface(albedo, world_n, across, r_eff, local_film_nm, film_integrity, wear_mask, pit_mask, ms);
}

// Direct physically-based shading helper combining diffuse chitin melanin body
// with anisotropic-tinted multilayer Bragg structural iridescence & clearcoat lobe.
fn continuum_chitin_eval_brdf(
    s: ChitinSurface,
    v: vec3f,
    l: vec3f
) -> vec3f {
    let n = s.normal;
    let ndl = dot(n, l);
    let ndv = dot(n, v);
    if ndl <= 0.0 || ndv <= 0.0 { return vec3f(0.0); }
    let h = normalize(v + l);
    let ndh = max(0.0, dot(n, h));
    let vdh = max(0.0, dot(v, h));

    // Iridescent Bragg Fresnel modulated by film thickness, integrity, and angle of incidence.
    let f_irid = chitin_thin_film_bragg(vdh, s.film_nm, s.roughness, s.film_integrity);
    let energy_keep = saturate(vec3f(1.0) - f_irid * 0.85);

    // Diffuse melanin body (Lambert with subtle pore-pit occlusion from mesoscale mask).
    let pit_ao = 1.0 - 0.35 * s.pit_mask;
    let diffuse = s.albedo * energy_keep * (pit_ao / CHITIN_PI);

    // Primary isotropic GGX lobe using single-ledger roughness r_eff.
    let a = max(0.015, s.roughness * s.roughness);
    let a2 = a * a;
    let denom = ndh * ndh * (a2 - 1.0) + 1.0;
    let d_ggx = a2 / (CHITIN_PI * denom * denom);
    let k_vis = (s.roughness + 1.0);
    let k = (k_vis * k_vis) * 0.125;
    let g_v = ndv / (ndv * (1.0 - k) + k);
    let g_l = ndl / (ndl * (1.0 - k) + k);
    let spec_main = f_irid * (d_ggx * g_v * g_l / max(4.0 * ndv * ndl, 1e-4));

    // Crisp outer epicuticular wax clearcoat tinted subtly by the Bragg film (never chalky white!).
    let coat_w = s.film_integrity * (1.0 - 0.80 * s.wear_mask);
    let coat_r = mix(0.13, 0.26, s.roughness);
    let ca = coat_r * coat_r;
    let ca2 = ca * ca;
    let cd = ndh * ndh * (ca2 - 1.0) + 1.0;
    let d_coat = ca2 / (CHITIN_PI * cd * cd);
    let f_coat = 0.032 + 0.72 * pow(1.0 - vdh, 5.0);
    let coat_tint = mix(vec3f(1.0), saturate(f_irid * 2.2), 0.58);
    let spec_coat = coat_tint * (f_coat * d_coat * coat_w * 0.24 / max(4.0 * ndv * ndl + 0.16, 0.16));

    return (diffuse + spec_main + spec_coat) * ndl;
}
