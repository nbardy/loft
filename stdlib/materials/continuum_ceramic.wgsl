// Celadon Crackle Glaze & Kintsugi Stoneware — Loft Continuum Material
// Include continuum.wgsl and supply continuum_load(index: u32) -> ContinuumRow.
// Physical substrate: high-fire buff stoneware under translucent iron(II) celadon
// glaze with hierarchical kannyu craze crackle, conchoidal rim chips, and raised
// 24k gold-lacquer kintsugi repair seams.

const CERAMIC_TAU = 6.28318530718;
const CERAMIC_TILE_M = 0.24;
const CERAMIC_PITCH_M = 0.24 / 256.0;
const CERAMIC_GAIN = 0.55;

fn ceramic_hash2(p: vec2i, seed: u32) -> vec2f {
    let h = continuum_hash(continuum_hash(bitcast<u32>(p.x) ^ seed) ^ bitcast<u32>(p.y));
    return vec2f(f32(h & 0xffffu), f32(h >> 16u)) / 65536.0;
}

fn ceramic_hash3(p: vec3i, seed: u32) -> f32 {
    let h = continuum_hash(continuum_hash(bitcast<u32>(p.x) ^ seed) ^ (bitcast<u32>(p.y) * 0x9e3779b1u ^ bitcast<u32>(p.z) * 0x85ebca77u));
    return f32(h >> 8u) / 16777216.0;
}

fn ceramic_vnoise2_tile(uv: vec2f, period: i32, seed: u32) -> f32 {
    let p = uv * f32(period);
    let i = vec2i(floor(p));
    let f = fract(p);
    let u = f * f * (3.0 - 2.0 * f);
    let p00 = (i % period + period) % period;
    let p10 = ((i + vec2i(1, 0)) % period + period) % period;
    let p01 = ((i + vec2i(0, 1)) % period + period) % period;
    let p11 = ((i + vec2i(1, 1)) % period + period) % period;
    let a = ceramic_hash2(p00, seed).x;
    let b = ceramic_hash2(p10, seed).x;
    let c = ceramic_hash2(p01, seed).x;
    let d = ceramic_hash2(p11, seed).x;
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

fn ceramic_vnoise3(p: vec3f, seed: u32) -> f32 {
    let i = vec3i(floor(p));
    let f = fract(p);
    let u = f * f * (3.0 - 2.0 * f);
    let n000 = ceramic_hash3(i + vec3i(0,0,0), seed);
    let n100 = ceramic_hash3(i + vec3i(1,0,0), seed);
    let n010 = ceramic_hash3(i + vec3i(0,1,0), seed);
    let n110 = ceramic_hash3(i + vec3i(1,1,0), seed);
    let n001 = ceramic_hash3(i + vec3i(0,0,1), seed);
    let n101 = ceramic_hash3(i + vec3i(1,0,1), seed);
    let n011 = ceramic_hash3(i + vec3i(0,1,1), seed);
    let n111 = ceramic_hash3(i + vec3i(1,1,1), seed);
    return mix(
        mix(mix(n000, n100, u.x), mix(n010, n110, u.x), u.y),
        mix(mix(n001, n101, u.x), mix(n011, n111, u.x), u.y),
        u.z
    );
}

fn ceramic_fbm3(p: vec3f, seed: u32) -> f32 {
    var s = 0.0;
    var a = 0.5;
    var q = p;
    for (var i = 0u; i < 4u; i++) {
        s += a * ceramic_vnoise3(q, seed + i * 193u);
        q = q * 2.07 + vec3f(11.3, 5.7, 3.1);
        a *= 0.5;
    }
    return s;
}

// Tileable cellular edge distance for kannyu craze plates (periodic modulo period).
// Returns vec3(edge_dist, cell_tint, cell_mask). Uses smooth domain warp and
// per-edge suppression so plates read as quiet glazed mirrors with varied tension.
fn ceramic_craze_periodic(uv: vec2f, period: i32, seed: u32, suppress: f32) -> vec3f {
    let warp_u = (ceramic_vnoise2_tile(uv, 4, seed + 17u) - 0.5) * 0.14
               + (ceramic_vnoise2_tile(uv, 8, seed + 53u) - 0.5) * 0.05;
    let warp_v = (ceramic_vnoise2_tile(uv, 4, seed + 97u) - 0.5) * 0.14
               + (ceramic_vnoise2_tile(uv, 8, seed + 139u) - 0.5) * 0.05;
    let p = (uv + vec2f(warp_u, warp_v)) * f32(period);
    let cell = vec2i(floor(p));
    let f = fract(p);

    var d1 = 10.0;
    var d2 = 10.0;
    var r1 = vec2f(0.0);
    var r2 = vec2f(0.0);
    var id1 = vec2i(0);
    var id2 = vec2i(0);

    for (var y = -1; y <= 1; y++) {
        for (var x = -1; x <= 1; x++) {
            let g = vec2i(x, y);
            let wc = ((cell + g) % period + period) % period;
            let j = ceramic_hash2(wc, seed);
            let off = vec2f(g) + 0.14 + 0.72 * j - f;
            let d = dot(off, off);
            if d < d1 {
                d2 = d1; r2 = r1; id2 = id1;
                d1 = d;  r1 = off; id1 = wc;
            } else if d < d2 {
                d2 = d; r2 = off; id2 = wc;
            }
        }
    }
    let edge_dir = normalize(r2 - r1 + vec2f(1e-6));
    let edge_d = dot(0.5 * (r1 + r2), edge_dir);
    let h1 = ceramic_hash2(id1, seed ^ 0x51a7c3u);
    let h2 = ceramic_hash2(id2, seed ^ 0x51a7c3u);
    // Symmetric edge hash breaks uniform polygon cobwebs into realistic thermal cracks.
    let edge_keep = smoothstep(suppress, suppress + 0.34, 0.5 * (h1.x + h2.x));
    let plate_tone = h1.y - 0.5;
    return vec3f(edge_d, plate_tone, edge_keep);
}

// Level-0 meso donor: Bank 0 = intact translucent celadon glaze with kannyu crackle
// and subtle wheel-throwing rings; Bank 1 = exposed high-fire buff stoneware clay.
fn ceramic_glaze_height(uv: vec2f, seed: u32, crackle: f32) -> vec4f {
    let per_maj = i32(round(mix(5.0, 9.0, crackle)));
    let per_min = per_maj * 2;
    let c1 = ceramic_craze_periodic(uv, per_maj, seed + 11u, 0.24);
    let c2 = ceramic_craze_periodic(uv + vec2f(0.31, 0.17), per_min, seed + 307u, 0.44);

    // Primary tea-stained craze line: delicate incised hairline with crisp lip tension.
    let w1 = mix(0.022, 0.036, crackle);
    let g1 = (1.0 - smoothstep(0.0, w1, c1.x)) * c1.z;
    // Secondary hairline glaze fissure inside higher-stress plates.
    let w2 = 0.020;
    let g2 = (1.0 - smoothstep(0.0, w2, c2.x)) * c2.z * (1.0 - g1) * 0.65;

    // Gentle wheel-thrown rib undulation (periodic along V) + glaze flow dimple.
    let rib = 0.00018 * sin(CERAMIC_TAU * (uv.y * 4.0 + 0.08 * sin(CERAMIC_TAU * uv.x * 1.0)));
    let pool_var = (ceramic_vnoise2_tile(uv, 3, seed + 701u) - 0.5) * 0.00016;
    // Tiny trapped glaze micro-bubbles just under the glass surface.
    let bub_n = ceramic_vnoise2_tile(uv, 24, seed + 911u);
    let bubble = smoothstep(0.86, 0.96, bub_n);

    // Height in metres: craze lines dip ~0.18 mm, minor hairlines ~0.07 mm.
    let h = rib + pool_var - g1 * 0.00018 - g2 * 0.00007 - bubble * 0.000018;
    // Returns (height_m, primary_craze, secondary_craze, plate_tint_plus_bubble)
    return vec4f(h, g1, g2, c1.y + 0.18 * bubble);
}

fn ceramic_deposit_glaze(uv: vec2f, seed: u32, glaze_depth: f32, crackle: f32) -> ContinuumTexel {
    let e = 1.0 / 1024.0;
    let dm = e * CERAMIC_TILE_M;
    let c = ceramic_glaze_height(uv, seed, crackle);
    let hx0 = ceramic_glaze_height(uv - vec2f(e, 0.0), seed, crackle).x;
    let hx1 = ceramic_glaze_height(uv + vec2f(e, 0.0), seed, crackle).x;
    let hy0 = ceramic_glaze_height(uv - vec2f(0.0, e), seed, crackle).x;
    let hy1 = ceramic_glaze_height(uv + vec2f(0.0, e), seed, crackle).x;
    let slope = vec2f(hx1 - hx0, hy1 - hy0) / (2.0 * dm);

    let stain = clamp(c.y * 0.92 + c.z * 0.42, 0.0, 1.0);
    let pool = (ceramic_vnoise2_tile(uv, 3, seed + 701u) - 0.5) * (0.18 + 0.16 * glaze_depth);
    let plate_shift = c.w * 0.09;
    // Residual linear pigment: negative inside dark sepia tea-stained craze fissures,
    // subtle iron-jade pooling across broad quiet glaze zones.
    let residual = vec3f(pool * -0.35 + plate_shift * 0.6)
                 + vec3f(-0.08, 0.10, 0.06) * pool
                 + stain * vec3f(-0.34, -0.38, -0.32);

    // Glaze mirror roughness: ~0.06 on clean fired glaze, ~0.46 inside stained craze fissure.
    let r_local = mix(0.062, 0.46, stain);
    let r4 = r_local * r_local * r_local * r_local;

    return ContinuumTexel(
        vec4f(clamp(residual, vec3f(-CERAMIC_GAIN), vec3f(CERAMIC_GAIN)), 1.0 - stain),
        vec4f(slope, c.x * 1000.0, r4),
        vec4f(slope.x * slope.x, slope.x * slope.y, slope.y * slope.y, stain)
    );
}

fn ceramic_clay_height(uv: vec2f, seed: u32) -> vec3f {
    let grog = ceramic_vnoise2_tile(uv, 24, seed + 1201u) - 0.5;
    let sand = ceramic_vnoise2_tile(uv, 48, seed + 1483u) - 0.5;
    let pit  = smoothstep(0.76, 0.95, ceramic_vnoise2_tile(uv, 16, seed + 1709u));
    let fleck = smoothstep(0.84, 0.93, ceramic_vnoise2_tile(uv, 20, seed + 1997u));
    let h = grog * 0.00038 + sand * 0.00018 - pit * 0.00042 + fleck * 0.00009;
    return vec3f(h, grog + 0.5 * sand, fleck);
}

fn ceramic_deposit_clay(uv: vec2f, seed: u32) -> ContinuumTexel {
    let e = 1.0 / 1024.0;
    let dm = e * CERAMIC_TILE_M;
    let c = ceramic_clay_height(uv, seed);
    let hx0 = ceramic_clay_height(uv - vec2f(e, 0.0), seed).x;
    let hx1 = ceramic_clay_height(uv + vec2f(e, 0.0), seed).x;
    let hy0 = ceramic_clay_height(uv - vec2f(0.0, e), seed).x;
    let hy1 = ceramic_clay_height(uv + vec2f(0.0, e), seed).x;
    let slope = vec2f(hx1 - hx0, hy1 - hy0) / (2.0 * dm);

    // Kiln-toasted iron flecks + warm mineral grog grain inside buff stoneware body.
    let residual = c.y * vec3f(0.16, 0.13, 0.10) - c.z * vec3f(0.36, 0.34, 0.28);
    let r_local = mix(0.86, 0.72, c.z);
    let r4 = r_local * r_local * r_local * r_local;

    return ContinuumTexel(
        vec4f(clamp(residual, vec3f(-CERAMIC_GAIN), vec3f(CERAMIC_GAIN)), clamp(0.5 + c.y, 0.0, 1.0)),
        vec4f(slope, c.x * 1000.0, r4),
        vec4f(slope.x * slope.x, slope.x * slope.y, slope.y * slope.y, c.z)
    );
}

// =========================================================================
// Macro Causal Fields (0.5 mm – 20 m, live in 3D rest/world metres)
// Sweeping kintsugi fracture seams split the vessel into distinct shards
// (plate_id), raising organic urushi gold-lacquer beads with bengara edges.
// =========================================================================
struct CeramicMacro {
    d_seam_m: f32,
    seam_tangent: vec3f,
    plate_id: u32,
    kintsugi_gold: f32,
    kintsugi_lacquer: f32,
    bead_height_m: f32,
    bead_slope_ws: vec3f,
    chip_mask: f32,
    chip_rim_lip: f32,
    glaze_thickness: f32,
    macro_normal_ws: vec3f,
}

struct CeramicSurface {
    albedo: vec3f,
    normal: vec3f,
    roughness: f32,
    metalness: f32,
    f0: vec3f,
    coat_weight: f32,
    coat_roughness: f32,
    kintsugi_gold: f32,
    chip_mask: f32,
    craze_mask: f32,
    plate_id: u32,
}

fn ceramic_eval_macro(
    p_local: vec3f,
    ng: vec3f,
    seed: u32,
    rim_exposure: f32,
    glaze_depth: f32,
    chip_wear: f32,
    kintsugi_strength: f32,
) -> CeramicMacro {
    // Organic warp displaces fracture planes smoothly without high-freq noise clichés.
    let w1 = (ceramic_fbm3(p_local * 4.2 + vec3f(1.7, 0.3, 2.9), seed + 51u) - 0.5) * 0.095;
    let w2 = (ceramic_fbm3(p_local * 9.8 + vec3f(-2.1, 4.4, 0.8), seed + 89u) - 0.5) * 0.030;
    let warp = w1 + w2;

    // Three sweeping curved ceramic fracture planes that reassemble the hero vessel.
    // Positioned so primary golden veins sweep dramatically across the camera-facing belly & rim.
    let n0 = normalize(vec3f(0.84, 0.44, 0.31));
    let n1 = normalize(vec3f(-0.42, 0.62, 0.66));
    let n2 = normalize(vec3f(0.28, -0.78, 0.56));

    let s0 = dot(p_local - vec3f(0.10, 0.34, 0.06), n0) + warp;
    let s1 = dot(p_local - vec3f(-0.14, 0.36, 0.12), n1) + warp * 0.92;
    let s2 = dot(p_local - vec3f(0.06, 0.24, 0.18), n2) + warp * 0.85;

    // Branch mask keeps fracture 2 as a natural partial tributary tapering cleanly into seam 0.
    let branch_keep = smoothstep(-0.08, 0.06, s0) * (1.0 - smoothstep(0.12, 0.32, s1));
    let d0 = abs(s0);
    let d1 = abs(s1);
    let d2 = max(abs(s2), 0.018 * (1.0 - smoothstep(0.0, 0.28, branch_keep)));

    // Distinct shard ID flips cleanly across each healed kintsugi fracture line.
    var plate_id = (u32(s0 >= 0.0)) | (u32(s1 >= 0.0) << 1u) | (u32(s2 >= 0.0 && branch_keep > 0.2) << 2u);
    plate_id = continuum_hash(plate_id ^ seed);

    var d_seam = d0;
    var seam_n = n0;
    var seam_signed = s0;
    if d1 < d_seam {
        d_seam = d1; seam_n = n1; seam_signed = s1;
    }
    if d2 < d_seam {
        d_seam = d2; seam_n = n2; seam_signed = s2;
    }

    // Subtle bead width variation mimics hand-brushed urushi lacquer thickness.
    let bead_var = 0.78 + 0.44 * ceramic_vnoise3(p_local * 26.0, seed + 233u);
    let half_w = 0.0068 * bead_var;
    let lacq_w = half_w + 0.0032 * bead_var;

    let gold_raw = (1.0 - smoothstep(half_w * 0.55, half_w, d_seam)) * kintsugi_strength;
    let lacq_raw = (1.0 - smoothstep(half_w * 0.8, lacq_w, d_seam)) * kintsugi_strength;

    // Raised rounded urushi lacquer bead profile + analytical slope across seam.
    let t = clamp(d_seam / max(half_w, 1e-4), 0.0, 1.0);
    let bead_h = 0.0014 * (1.0 - t * t) * kintsugi_strength;
    let d_bead = -0.0028 * t / max(half_w, 1e-4) * sign(seam_signed) * kintsugi_strength * select(0.0, 1.0, t < 0.999);
    let seam_tan_proj = seam_n - ng * dot(seam_n, ng);
    let seam_tan_len = max(length(seam_tan_proj), 1e-4);
    let seam_dir = seam_tan_proj / seam_tan_len;
    let bead_slope_ws = seam_dir * d_bead;

    // Causal conchoidal chips along exposed rim bevels and occasional fracture junctions.
    let chip_noise = ceramic_fbm3(p_local * 14.0 + vec3f(3.2, -1.7, 0.5), seed + 419u);
    let chip_fine  = ceramic_vnoise3(p_local * 38.0, seed + 577u);
    let seam_junction = exp(-d_seam * 34.0) * 0.22;
    let chip_field = (chip_noise * 0.72 + chip_fine * 0.28) + rim_exposure * 0.50 + seam_junction;
    let chip_thresh = mix(1.06, 0.68, chip_wear);
    let chip_mask = smoothstep(chip_thresh, chip_thresh + 0.075, chip_field) * smoothstep(0.01, 0.08, chip_wear);
    // Crisp glaze-margin step bordering each chip (shows thin buff transition ring).
    let chip_rim_lip = smoothstep(chip_thresh - 0.04, chip_thresh, chip_field) * (1.0 - chip_mask) * smoothstep(0.01, 0.08, chip_wear);

    // Beer-Lambert celadon glaze pooling: thicker along lower belly, hollows, and throwing ribs.
    let throw_rib = 0.5 + 0.5 * sin(p_local.y * 128.0 + 0.35 * ceramic_vnoise3(p_local * 6.0, seed + 613u));
    let drip = ceramic_fbm3(vec3f(p_local.x * 7.5, p_local.y * 2.2, p_local.z * 7.5), seed + 733u);
    let glaze_thickness = clamp(
        mix(0.32, 0.88, glaze_depth)
        + (0.5 - rim_exposure) * 0.34
        + (throw_rib - 0.5) * 0.16
        + (drip - 0.5) * 0.22,
        0.08, 1.0
    );

    let macro_n = normalize(ng - bead_slope_ws * 0.85);
    let seam_tangent = normalize(cross(ng, seam_dir) + vec3f(1e-5, 0.0, 0.0));

    return CeramicMacro(
        d_seam, seam_tangent, plate_id,
        gold_raw, lacq_raw, bead_h, bead_slope_ws,
        chip_mask, chip_rim_lip, glaze_thickness, macro_n
    );
}

// Evaluate full 3-scale Causal Continuum Celadon Crackle & Kintsugi Stoneware surface.
fn continuum_ceramic_surface(
    p_local: vec3f,
    ng: vec3f,
    fp: MaterialFootprint,
    seed: u32,
    rim_exposure: f32,
    controls: vec4f,
) -> CeramicSurface {
    let glaze_depth = controls.x;
    let crackle = controls.y;
    let chip_wear = controls.z;
    let kintsugi_strength = controls.w;

    let mac = ceramic_eval_macro(p_local, ng, seed, rim_exposure, glaze_depth, chip_wear, kintsugi_strength);

    // Bank 0: intact translucent celadon glaze (breaks cleanly per reassembled shard plate_id!).
    let t_glaze = continuum_tri_sample_meso(0u, p_local, ng, fp, CERAMIC_PITCH_M, CERAMIC_GAIN, seed, mac.plate_id, true, true);
    let m_glaze = continuum_reconstruct_moments(t_glaze);

    // Bank 1: exposed warm buff stoneware clay (revealed inside rim chips).
    let t_clay = continuum_tri_sample_meso(1u, p_local, ng, fp, CERAMIC_PITCH_M, CERAMIC_GAIN, seed ^ 0x4b71a2u, mac.plate_id, true, true);
    let m_clay = continuum_reconstruct_moments(t_clay);

    // Beer-Lambert iron(II) celadon glaze absorption over warm buff stoneware substrate.
    // Thin glaze over convex rim transmits warm ivory-olive; pooled glaze turns deep Longquan jade.
    let buff_clay_base = vec3f(0.45, 0.35, 0.24);
    let buff_clay = saturate(buff_clay_base * (1.0 + 0.95 * t_clay.pigment_phase.rgb));
    let sigma_iron = vec3f(2.45, 0.92, 1.18); // strong red absorption, clear green/blue-jade window
    let absorb = exp(-sigma_iron * (mac.glaze_thickness * 1.15));
    let shard_tint = 0.93 + 0.14 * f32(mac.plate_id & 255u) / 255.0;
    let glaze_body = vec3f(0.56, 0.62, 0.54) * absorb * shard_tint;

    let craze_mask = clamp(t_glaze.second_mask.w, 0.0, 1.0);
    // Tea-stained craze fissure pigment: deep warm sepia-umber inside crack channels.
    let craze_stain_col = vec3f(0.085, 0.068, 0.048);
    let glaze_albedo = saturate(
        mix(glaze_body * (1.0 + 0.55 * t_glaze.pigment_phase.rgb), craze_stain_col, craze_mask * (0.55 + 0.32 * crackle))
    );

    // Band-gated micro detail (< 5 mm): gold-dust maki-e grain along seams, fine grog inside chips,
    // and subtle hairline glaze crazing near fracture lips. Skipped smoothly when unresolved!
    let micro_gain = continuum_band_gain(fp.min_axis_m, 180.0, 1200.0);
    var micro_slope = vec2f(0.0);
    var gold_dust_var = 0.0;
    if micro_gain > 0.001 {
        let fine_g = ceramic_vnoise3(p_local * 420.0, seed + 2111u) - 0.5;
        let fine_v = ceramic_vnoise3(p_local * 420.0 + vec3f(7.1, 3.3, 1.9), seed + 2297u) - 0.5;
        micro_slope = vec2f(fine_g, fine_v) * (0.04 + 0.18 * mac.chip_mask) * micro_gain;
        gold_dust_var = (ceramic_vnoise3(p_local * 680.0, seed + 2503u) - 0.5) * micro_gain;
    }
    let micro_loss = (1.0 - micro_gain * micro_gain) * (0.0008 + 0.006 * mac.chip_mask);

    // Surface frame + RNM normal composition across macro + meso + micro in one ledger.
    let frame_ts = continuum_surface_frame(mac.macro_normal_ws);
    let clay_n_ts = normalize(vec3f(-m_clay.mu * 1.15 - micro_slope, 1.0));
    let glaze_n_ts = normalize(vec3f(-m_glaze.mu * 1.0 - micro_slope * 0.15, 1.0));
    let base_n_ts = normalize(mix(glaze_n_ts, clay_n_ts, mac.chip_mask));
    let world_n = normalize(frame_ts * base_n_ts);

    // Blend exposed buff stoneware vs intact glazed ceramic (with subtle white-buff chip margin lip).
    let lip_col = mix(glaze_albedo, vec3f(0.58, 0.54, 0.44), 0.55);
    var albedo = mix(glaze_albedo, lip_col, mac.chip_rim_lip * 0.65);
    albedo = mix(albedo, buff_clay, mac.chip_mask);

    let r_glaze = continuum_fold_residual_variance(m_glaze.r_eff, micro_loss * 0.15);
    let r_clay  = continuum_fold_residual_variance(m_clay.r_eff, micro_loss);
    var roughness = mix(r_glaze, r_clay, mac.chip_mask);
    var metalness = 0.0;
    var f0 = vec3f(mix(0.043, 0.045, mac.chip_mask));
    var coat_weight = (1.0 - mac.chip_mask) * (1.0 - craze_mask * 0.65);
    var coat_roughness = mix(0.048, 0.18, craze_mask);

    // Apply urushi bengara lacquer shoulder + raised 24k gold kintsugi repair bead.
    let lacquer_col = vec3f(0.10, 0.028, 0.015);
    let gold_albedo = saturate(vec3f(0.98, 0.77, 0.34) * (1.0 + 0.12 * gold_dust_var));
    let gold_r = clamp(0.24 + 0.08 * gold_dust_var, 0.14, 0.40);

    // First dark reddish-brown lacquer shoulder under the gold.
    albedo = mix(albedo, lacquer_col, mac.kintsugi_lacquer);
    roughness = mix(roughness, 0.22, mac.kintsugi_lacquer);
    coat_weight = mix(coat_weight, 0.75, mac.kintsugi_lacquer);

    // Then lustrous metallic gold-dust repair seam.
    albedo = mix(albedo, gold_albedo, mac.kintsugi_gold);
    roughness = mix(roughness, gold_r, mac.kintsugi_gold);
    metalness = mix(metalness, 1.0, mac.kintsugi_gold);
    f0 = mix(f0, gold_albedo, mac.kintsugi_gold);
    coat_weight = mix(coat_weight, 0.20, mac.kintsugi_gold);
    coat_roughness = mix(coat_roughness, 0.16, mac.kintsugi_gold);

    return CeramicSurface(
        albedo, world_n,
        clamp(roughness, 0.035, 0.96),
        metalness, f0,
        clamp(coat_weight, 0.0, 1.0),
        clamp(coat_roughness, 0.03, 0.85),
        mac.kintsugi_gold, mac.chip_mask, craze_mask, mac.plate_id
    );
}
