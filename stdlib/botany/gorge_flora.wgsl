// Multi-family gorge & riparian botany shading, procedural alpha-cutout
// silhouettes, and non-degenerate geometry helpers.
// Pure deterministic WGSL (zero holes, zero screen-space derivatives) supporting
// 8 distinct botanical families plus cambered frond blades and 4-sided tapered stems.

const GF_PI: f32 = 3.14159265;
const GF_TAU: f32 = 6.28318531;

// Botanical family IDs for gf_foliage_cutout() and gf_shade_foliage().
const GF_SWORD_FERN: u32 = 0u;
const GF_MOSS_CUSHION: u32 = 1u;
const GF_BROADLEAF_TARO: u32 = 2u;
const GF_PALM_BAMBOO: u32 = 3u;
const GF_HANGING_VINE: u32 = 4u;
const GF_WILDFLOWER: u32 = 5u;
const GF_FALLEN_LITTER: u32 = 6u;
const GF_CONIFER_REDWOOD: u32 = 7u;

struct GorgeBladePoint {
    p: vec3f,
    n: vec3f,
    uv: vec2f,
}
alias loft_type_GorgeBladePoint = GorgeBladePoint;

struct BranchRing4 {
    p0: vec3f,
    p1: vec3f,
    p2: vec3f,
    p3: vec3f,
    n0: vec3f,
    n1: vec3f,
    n2: vec3f,
    n3: vec3f,
}
alias loft_type_BranchRing4 = BranchRing4;

fn gf_sat(x: f32) -> f32 {
    return clamp(x, 0.0, 1.0);
}

fn gf_unit(v: vec3f, fallback: vec3f) -> vec3f {
    let d = dot(v, v);
    return select(fallback, v * inverseSqrt(max(d, 1e-14)), d > 1e-14);
}

fn gf_hash2(p: vec2f) -> f32 {
    var q = fract(vec3f(p.x, p.y, p.x) * vec3f(0.1031, 0.11369, 0.13787));
    q += vec3f(dot(q, q.yzx + vec3f(19.19)));
    return fract((q.x + q.y) * q.z);
}

fn gf_hash3(p: vec3f) -> f32 {
    var q = fract(p * vec3f(0.1031, 0.11369, 0.13787));
    q += vec3f(dot(q, q.yzx + vec3f(19.19)));
    return fract((q.x + q.y) * q.z);
}

fn gf_noise3(p: vec3f) -> f32 {
    let i = floor(p);
    let f = fract(p);
    let u = f * f * (3.0 - 2.0 * f);
    let n000 = gf_hash3(i + vec3f(0.0, 0.0, 0.0));
    let n100 = gf_hash3(i + vec3f(1.0, 0.0, 0.0));
    let n010 = gf_hash3(i + vec3f(0.0, 1.0, 0.0));
    let n110 = gf_hash3(i + vec3f(1.0, 1.0, 0.0));
    let n001 = gf_hash3(i + vec3f(0.0, 0.0, 1.0));
    let n101 = gf_hash3(i + vec3f(1.0, 0.0, 1.0));
    let n011 = gf_hash3(i + vec3f(0.0, 1.0, 1.0));
    let n111 = gf_hash3(i + vec3f(1.0, 1.0, 1.0));
    let nx00 = mix(n000, n100, u.x);
    let nx10 = mix(n010, n110, u.x);
    let nx01 = mix(n001, n101, u.x);
    let nx11 = mix(n011, n111, u.x);
    return mix(mix(nx00, nx10, u.y), mix(nx01, nx11, u.y), u.z);
}

fn gf_ggx_spec(N: vec3f, V: vec3f, L: vec3f, rough: f32, f0: f32) -> f32 {
    let ndl = max(0.0, dot(N, L));
    let ndv = max(0.0, dot(N, V));
    if (ndl <= 0.0 || ndv <= 0.0) {
        return 0.0;
    }
    let H = gf_unit(V + L, N);
    let ndh = max(0.0, dot(N, H));
    let vdh = max(0.0, dot(V, H));
    let a = max(0.05, rough * rough);
    let a2 = a * a;
    let d = ndh * ndh * (a2 - 1.0) + 1.0;
    let D = a2 / (GF_PI * d * d + 1e-7);
    let F = f0 + (1.0 - f0) * pow(1.0 - vdh, 5.0);
    let k = (rough + 1.0) * (rough + 1.0) * 0.125;
    let gv = ndv / (ndv * (1.0 - k) + k);
    let gl = ndl / (ndl * (1.0 - k) + k);
    return (D * F * gv * gl) / max(4.0 * ndv * ndl, 1e-4) * ndl;
}

// Distance-aware procedural botanical silhouette & micro-anatomy cutout evaluator.
// Convention matches gf_eval_frond_blade: leaf_uv.x in [0,1] spans across width
// (center = 0.5), leaf_uv.y in [0,1] runs from base/petiole (0) to tip (1).
// Returns vec4f(mask_01, vein_01, edge_ao, tip_wear); scenes discard when mask_01 < 0.5.
// At dist_m <= 5.5 m, renders full high-frequency leaflets/needles; for dist_m > 6 m,
// smoothly consolidates subpixel combs into organic feathery bough silhouettes
// with ZERO horizontal conifer moire stripes or 1-pixel sky stipple dots.
fn gf_foliage_cutout_lod(family_id: u32, leaf_uv: vec2f, seed: f32, dist_m: f32) -> vec4f {
    let u = clamp(leaf_uv.x, 0.0, 1.0);
    let t = clamp(leaf_uv.y, 0.0, 1.0);
    let xs = 2.0 * u - 1.0;
    let ax = abs(xs);
    let side_id = select(0.0, 1.0, xs < 0.0);
    let lod = smoothstep(5.5, 16.0, max(0.0, dist_m));

    if (family_id == GF_SWORD_FERN) {
        // 24 pairs close-up -> smoothly consolidated 11-pair organic frond silhouette far away.
        let rachis_w = (0.044 + 0.024 * lod) * (1.0 - 0.72 * t);
        let in_rachis = step(ax, rachis_w) * step(0.015, t) * step(t, 0.985);
        let env = pow(max(1e-4, sin(GF_PI * pow(clamp(t, 0.01, 0.99), 0.74))), 0.64);
        let pairs = mix(24.0, 11.0, lod);
        let sweep_t = t - ax * (0.046 - 0.014 * t) + 0.008 * ax * ax;
        let k_coord = sweep_t * pairs + side_id * 0.32;
        let k_idx = floor(k_coord);
        let local_y = fract(k_coord) - 0.5;
        let pinna_jit = 0.88 + 0.22 * gf_hash2(vec2f(k_idx + side_id * 37.0, seed * 19.3));
        let pinna_len = max(0.06, env * pinna_jit);
        let r_along = ax / max(pinna_len, 1e-4);

        let serrate = mix(0.86 + 0.14 * cos(r_along * 22.0), 1.0, lod);
        let pinna_half_w = (0.43 + 0.12 * lod) * (1.0 - (0.86 - 0.14 * lod) * pow(clamp(r_along, 0.0, 1.0), 1.45)) * serrate;
        let in_pinna = step(r_along, 1.0) * step(abs(local_y), pinna_half_w)
            * step(0.04, t) * step(t, 0.975);

        let mask = max(in_rachis, in_pinna);
        let pinna_midrib = exp(-pow(local_y / max(pinna_half_w, 0.05), 2.0) * 14.0) * in_pinna;
        let vein = max(in_rachis, 0.72 * pinna_midrib);
        let edge_ao = gf_sat(0.28 + 0.52 * r_along + 0.20 * t) * (1.0 - 0.45 * in_rachis);
        let tip_wear = smoothstep(0.72, 0.98, r_along) * smoothstep(0.55, 0.98, t)
            * (0.45 + 0.55 * gf_hash2(vec2f(k_idx, seed + 5.1)));
        return vec4f(mask, vein, edge_ao, tip_wear);
    }

    if (family_id == GF_MOSS_CUSHION) {
        // Dense feathery star-moss / plume-moss micro-frond cluster (7 radiating feathery shoots).
        var best_d = 1e3;
        var best_along = 0.0;
        var best_vein = 0.0;
        let p = vec2f(xs, t);
        for (var i = 0; i < 7; i++) {
            let fi = f32(i);
            let h1 = gf_hash2(vec2f(fi * 3.17, seed * 11.7));
            let h2 = gf_hash2(vec2f(fi * 7.31, seed * 5.9 + 2.3));
            let fan = -1.18 + fi * (2.36 / 6.0) + (h1 - 0.5) * 0.26;
            let s_dir = vec2f(sin(fan), cos(fan));
            let s_perp = vec2f(s_dir.y, -s_dir.x);
            let root = vec2f((fi - 3.0) * 0.075, 0.08 + 0.06 * h2);
            let s_len = 0.62 + 0.28 * h2 - 0.06 * abs(fi - 3.0);
            let rel = p - root;
            let along = dot(rel, s_dir) / s_len;
            if (along >= -0.04 && along <= 1.04) {
                let ca = clamp(along, 0.0, 1.0);
                let bend = 0.065 * sin(ca * 3.4 + seed * 6.0 + fi) * ca;
                let across = abs(dot(rel, s_perp) - bend);
                let feather = mix(0.58 + 0.42 * pow(0.5 + 0.5 * cos(ca * 34.0 - across * 24.0), 1.6), 0.92, lod);
                let width = ((0.145 + 0.055 * lod) * (1.0 - 0.72 * ca * ca) + 0.028) * feather;
                let norm_d = across / max(width, 0.01);
                if (norm_d < best_d) {
                    best_d = norm_d;
                    best_along = ca;
                    best_vein = exp(-pow(across / 0.026, 2.0));
                }
            }
        }
        let core_r = length(vec2f(xs * 1.15, (t - 0.28) * 1.65));
        let core_w = (0.44 + 0.12 * lod) + 0.09 * sin(atan2(t - 0.28, xs) * 9.0 + seed * 7.0);
        let in_core = step(core_r, core_w);
        let in_shoot = step(best_d, 1.0);
        let mask = max(in_shoot, in_core);
        let edge_ao = gf_sat(0.18 + 0.62 * max(best_along, t) + 0.20 * (1.0 - clamp(best_d, 0.0, 1.0)));
        let tip_wear = smoothstep(0.68, 0.98, max(best_along, t)) * 0.35;
        return vec4f(mask, gf_sat(best_vein * 0.85), edge_ao, tip_wear);
    }

    if (family_id == GF_BROADLEAF_TARO) {
        // Lush heart / arrow elephant-ear (Alocasia / Taro) leaf with basal lobes & arching veins.
        let sinus = 0.22 * exp(-ax * ax * 10.5);
        let lobe_base = 0.05 + sinus;
        let wave = 0.042 * sin(t * 15.0 + seed * 6.28) * smoothstep(0.12, 0.85, t);
        let width = (0.94 * pow(max(1e-4, sin(GF_PI * pow(clamp((t - 0.02) / 0.96, 0.0, 1.0), 0.66))), 0.56)
            * (1.08 - 0.22 * t) + wave);
        let petiole = step(ax, 0.045 + 0.02 * lod) * step(t, lobe_base + 0.04) * step(0.01, t);
        let blade = step(lobe_base, t) * step(t, 0.985) * step(ax, width);
        let mask = max(blade, petiole);

        let midrib = exp(-ax * ax * 95.0) * (1.0 - 0.65 * t);
        let arch = t * 17.5 - pow(ax, 1.28) * 7.8;
        let lat_vein = pow(0.5 + 0.5 * cos(arch), 7.0) * smoothstep(width, 0.08, ax) * step(lobe_base + 0.04, t);
        let vein = max(midrib, 0.78 * lat_vein);
        let edge_ao = gf_sat(0.32 + 0.48 * (ax / max(width, 0.1)) + 0.20 * t);
        let tip_wear = smoothstep(0.84, 0.98, t) * 0.40;
        return vec4f(mask, vein, edge_ao, tip_wear);
    }

    if (family_id == GF_PALM_BAMBOO) {
        // 28 slender leaflets close-up -> smoothly consolidated feathery palm silhouette far away (0 sky stipple!).
        let rachis_w = (0.036 + 0.028 * lod) * (1.0 - 0.72 * t);
        let in_rachis = step(ax, rachis_w) * step(0.01, t) * step(t, 0.985);
        let env = pow(max(1e-4, sin(GF_PI * pow(clamp(t, 0.01, 0.99), 0.78))), 0.52);
        let pairs = mix(28.0, 10.0, lod);
        let sweep_t = t - ax * (0.068 - 0.018 * t);
        let k_coord = sweep_t * pairs + side_id * 0.25;
        let k_idx = floor(k_coord);
        let local_y = fract(k_coord) - 0.5;
        let h_blade = gf_hash2(vec2f(k_idx + side_id * 53.0, seed * 13.1));
        let blade_len = max(0.08, env * (0.84 + 0.24 * h_blade));
        let r_along = ax / max(blade_len, 1e-4);

        let blade_half_w = (0.31 + 0.18 * lod) * (1.0 - (0.88 - 0.22 * lod) * pow(clamp(r_along, 0.0, 1.0), 1.65));
        let in_blade = step(r_along, 1.0) * step(abs(local_y), blade_half_w)
            * step(0.03, t) * step(t, 0.985);

        let mask = max(in_rachis, in_blade);
        let vein = max(in_rachis, exp(-pow(local_y / max(blade_half_w, 0.04), 2.0) * 12.0) * in_blade * 0.65);
        let edge_ao = gf_sat(0.30 + 0.55 * r_along + 0.15 * t);
        let tip_wear = gf_sat(
            smoothstep(0.56, 0.96, r_along) * (0.45 + 0.55 * h_blade)
            + smoothstep(0.70, 0.98, t) * 0.45
        );
        return vec4f(mask, vein, edge_ao, tip_wear);
    }

    if (family_id == GF_HANGING_VINE) {
        // Continuous thin trailing stem + 6 alternating petiolate heart/lance leaves.
        let stem_bend = 0.055 * sin(t * 9.5 + seed * 6.28);
        let stem_x = xs - stem_bend;
        let in_stem = step(abs(stem_x), 0.032 + 0.024 * lod) * step(0.005, t) * step(t, 0.995);

        let n_leaves = 6.0;
        let cell_t = t * n_leaves;
        let idx = floor(cell_t);
        let fy = fract(cell_t);
        let lr = select(1.0, -1.0, (i32(idx) & 1) == 0);
        let h_leaf = gf_hash2(vec2f(idx, seed * 17.3));

        let lx = (stem_x * lr - 0.10) / (0.68 + 0.18 * h_leaf);
        let ly = (fy - 0.46) * 2.15 - lx * 0.35;
        let leaf_t = clamp(lx, 0.0, 1.0);
        let heart_w = (0.72 + 0.12 * lod) * pow(max(1e-4, sin(GF_PI * pow(leaf_t, 0.62))), 0.65) * (1.15 - 0.45 * leaf_t);
        let in_leaf = step(0.02, lx) * step(lx, 0.98) * step(abs(ly), heart_w);
        let in_petiole = step(0.0, stem_x * lr) * step(stem_x * lr, 0.14) * step(abs(fy - 0.46), 0.035 + 0.02 * lod);

        let mask = max(in_stem, max(in_leaf, in_petiole));
        let vein = max(in_stem, exp(-ly * ly * 28.0) * in_leaf * 0.75);
        let edge_ao = gf_sat(0.35 + 0.50 * leaf_t + 0.15 * (1.0 - abs(ly) / max(heart_w, 0.1)));
        let tip_wear = smoothstep(0.78, 0.98, leaf_t) * 0.20;
        return vec4f(mask, vein, edge_ao, tip_wear);
    }

    if (family_id == GF_WILDFLOWER) {
        // Crisp 5-petal delicate forest blossom with warm golden stamen center.
        let p2 = vec2f(xs, 2.0 * t - 1.04);
        let r = length(p2);
        let ang = atan2(p2.y, p2.x) + seed * GF_TAU;
        let lobe = abs(cos(2.5 * ang));
        let petal_r = 0.24 + 0.68 * pow(lobe, 0.58) * (0.94 + 0.06 * cos(5.0 * ang));
        let in_bloom = step(r, petal_r);
        let stamen = smoothstep(0.26, 0.10, r);
        let petal_vein = pow(lobe, 6.0) * smoothstep(0.18, 0.65, r);
        let edge_ao = gf_sat(0.38 + 0.62 * smoothstep(0.16, 0.82, r));
        return vec4f(in_bloom, max(stamen, petal_vein * 0.55), edge_ao, stamen);
    }

    if (family_id == GF_FALLEN_LITTER) {
        // Curled ovate autumn leaf with petiole, serrated edge & central midrib.
        let petiole = step(ax, 0.038 + 0.02 * lod) * step(0.01, t) * step(t, 0.16);
        let lt = clamp((t - 0.12) / 0.85, 0.0, 1.0);
        let teeth = mix(1.0 - 0.085 * (0.5 + 0.5 * cos(lt * 26.0)) * smoothstep(0.08, 0.88, lt), 1.0, lod);
        let asym = 1.0 + 0.08 * xs * sin(lt * 5.0 + seed * 6.0);
        let width = 0.84 * pow(max(1e-4, sin(GF_PI * pow(lt, 0.72))), 0.68) * teeth * asym;
        let in_blade = step(0.12, t) * step(t, 0.97) * step(ax, width);
        let mask = max(in_blade, petiole);
        let midrib = exp(-ax * ax * 85.0);
        let lat = pow(0.5 + 0.5 * cos(lt * 20.0 - ax * 10.0), 6.0) * 0.6;
        let vein = max(petiole, max(midrib, lat) * in_blade);
        let edge_ao = gf_sat(0.32 + 0.48 * (ax / max(width, 0.1)) + 0.20 * lt);
        let tip_wear = smoothstep(0.55, 0.96, lt) * 0.75;
        return vec4f(mask, vein, edge_ao, tip_wear);
    }

    // GF_CONIFER_REDWOOD (7u): 32-pair feathery needles close-up; smoothly consolidates
    // into organic scalloped cedar/redwood bough clusters at dist_m > 6 m (ZERO comb moire!).
    let twig_w = (0.048 + 0.036 * lod) * (1.0 - 0.65 * t);
    let in_twig = step(ax, twig_w) * step(0.01, t) * step(t, 0.985);
    let env = pow(max(1e-4, sin(GF_PI * pow(clamp(t, 0.01, 0.99), 0.74))), 0.55);

    // Near feathery needle spray.
    let pairs = mix(30.0, 8.5, lod);
    let sweep_t = t - ax * (0.092 - 0.03 * lod);
    let k_coord = sweep_t * pairs + side_id * 0.42;
    let k_idx = floor(k_coord);
    let local_y = fract(k_coord) - 0.5;
    let h_n = gf_hash2(vec2f(k_idx + side_id * 41.0, seed * 23.7));
    let n_len = max(0.08, env * (0.74 + 0.34 * h_n));
    let r_along = ax / max(n_len, 1e-4);
    // At high lod, needles coalesce cleanly into scalloped organic bough lobes (zero parallel striping!).
    let n_half_w = mix(0.34, 0.54, lod) * (1.0 - mix(0.62, 0.18, lod) * pow(clamp(r_along, 0.0, 1.0), 1.8));
    let in_needle = step(r_along, 1.0) * step(abs(local_y), n_half_w)
        * step(0.02, t) * step(t, 0.985);

    // Organic scalloped bough fill fades in smoothly beyond 7 m to eliminate bright sky moire slits.
    let bough_wave = 0.82 + 0.18 * sin(t * 17.0 + seed * 6.28) * cos(t * 7.5 + side_id * 2.1);
    let in_bough = step(ax, env * bough_wave * 0.88) * step(0.03, t) * step(t, 0.975) * step(0.55, lod);

    let mask = max(max(in_twig, in_needle), in_bough);
    let vein = max(in_twig, exp(-pow(local_y / max(n_half_w, 0.05), 2.0) * 10.0) * in_needle * 0.55);
    let edge_ao = gf_sat(0.24 + 0.56 * r_along + 0.20 * t);
    let tip_wear = smoothstep(0.72, 0.98, r_along) * 0.22;
    return vec4f(mask, vein, edge_ao, tip_wear);
}

// Backward-compatible close-up cutout wrapper (exact signature preserved).
fn gf_foliage_cutout(family_id: u32, leaf_uv: vec2f, seed: f32) -> vec4f {
    return gf_foliage_cutout_lod(family_id, leaf_uv, seed, 0.0);
}

// Multi-family botanical shading separating overhead sky_open from colored bounce_rgb,
// with deep realistic forest chlorophyll tones, species venation, velvety backscatter,
// and natural weathered tips (NO neon/acid-green plastic).
// family_id:
//   0 = sword_fern, 1 = moss_cushion, 2 = broadleaf_taro, 3 = palm_bamboo,
//   4 = hanging_vine, 5 = wildflower, 6 = fallen_litter, 7 = conifer_redwood.
fn gf_shade_foliage(
    family_id: u32,
    leaf_uv: vec2f,
    p_world: vec3f,
    N: vec3f,
    V: vec3f,
    L_sun: vec3f,
    sun_vis: f32,
    sun_col: vec3f,
    sky_open: f32,
    bounce_rgb: vec3f
) -> vec3f {
    let v = gf_unit(V, vec3f(0.0, 0.0, 1.0));
    let l = gf_unit(L_sun, vec3f(0.0, 1.0, 0.0));
    let n_raw = gf_unit(N, vec3f(0.0, 1.0, 0.0));
    let n = select(-n_raw, n_raw, dot(n_raw, v) >= 0.0);

    let u = clamp(leaf_uv.x, 0.0, 1.0);
    let t = clamp(leaf_uv.y, 0.0, 1.0);
    let macro_var = gf_noise3(p_world * 1.15);
    let micro_var = gf_noise3(p_world * 11.0 + vec3f(u * 5.0, t * 5.0, 0.0));
    let card_seed = gf_hash3(floor(p_world * 2.5));
    let cut = gf_foliage_cutout(family_id, leaf_uv, card_seed);
    let vein = cut.y;
    let edge_ao = cut.z;
    let wear = cut.w;

    var albedo = vec3f(0.078, 0.118, 0.022);
    var trans_col = vec3f(0.24, 0.32, 0.045);
    var rough = 0.48;
    var f0 = 0.030;
    var trans_gain = 0.50;
    var velvet = 0.08;
    // Organic per-cluster weathered/dry olive-brown variation (~15% of fronds/clusters).
    let dry_cluster = smoothstep(0.76, 0.98, card_seed);
    let dead_olive = vec3f(0.165, 0.118, 0.038);

    if (family_id == GF_SWORD_FERN) {
        // Warm natural forest olive-green (hue ~84-86 deg): deep olive base -> sunlit golden-olive tips.
        let base_col = vec3f(0.042, 0.066, 0.014);
        let mid_col = vec3f(0.084, 0.128, 0.024);
        let tip_col = vec3f(0.155, 0.205, 0.036);
        albedo = mix(base_col, mid_col, smoothstep(0.08, 0.60, t));
        albedo = mix(albedo, tip_col, smoothstep(0.48, 0.96, t) * (0.55 + 0.45 * macro_var));
        let rachis_m = step(abs(2.0 * u - 1.0), 0.048);
        albedo = mix(albedo, vec3f(0.048, 0.044, 0.016), rachis_m * 0.72);
        albedo = mix(albedo, vec3f(0.135, 0.168, 0.032), vein * (1.0 - rachis_m) * 0.32);
        albedo = mix(albedo, vec3f(0.185, 0.138, 0.042), gf_sat(wear * 0.55 + dry_cluster * 0.65));
        trans_col = vec3f(0.32, 0.41, 0.055);
        rough = mix(0.44, 0.56, vein);
        f0 = 0.032;
        trans_gain = 0.66;
        velvet = 0.12;
    } else if (family_id == GF_MOSS_CUSHION) {
        // Warm velvety forest olive moss (hue ~83-85 deg): deep earthy olive base -> golden-olive tips.
        let wet_base = vec3f(0.032, 0.048, 0.011);
        let mid_moss = vec3f(0.086, 0.122, 0.022);
        let gold_crown = vec3f(0.225, 0.255, 0.042);
        let shoot_h = gf_sat(0.45 * t + 0.55 * edge_ao);
        albedo = mix(wet_base, mid_moss, smoothstep(0.14, 0.66, shoot_h));
        albedo = mix(albedo, gold_crown, smoothstep(0.54, 0.96, shoot_h) * (0.45 + 0.55 * macro_var));
        albedo = mix(albedo, dead_olive, dry_cluster * 0.30);
        albedo *= 0.80 + 0.34 * micro_var;
        trans_col = vec3f(0.32, 0.38, 0.045);
        rough = 0.78;
        f0 = 0.018;
        trans_gain = 0.52;
        velvet = 0.58;
    } else if (family_id == GF_BROADLEAF_TARO) {
        // Lush warm-olive tropical elephant-ear / alocasia foliage (soft satin sheen, zero chalky glare).
        let leaf_deep = vec3f(0.036, 0.064, 0.016);
        let leaf_mid = vec3f(0.072, 0.114, 0.024);
        let vein_col = vec3f(0.145, 0.188, 0.044);
        albedo = mix(leaf_deep, leaf_mid, 0.30 + 0.45 * macro_var + 0.25 * t);
        albedo = mix(albedo, vein_col, vein * 0.45);
        albedo = mix(albedo, dead_olive, dry_cluster * 0.28);
        trans_col = vec3f(0.22, 0.34, 0.048);
        rough = mix(0.40, 0.52, vein);
        f0 = 0.036;
        trans_gain = 0.52;
        velvet = 0.05;
    } else if (family_id == GF_PALM_BAMBOO) {
        // Warm sunlit olive-green palm/bamboo fronds with generous weathered golden-tan tips.
        let fresh = mix(vec3f(0.058, 0.094, 0.018), vec3f(0.108, 0.148, 0.028), macro_var);
        let dry_tan = vec3f(0.255, 0.188, 0.068);
        let dry_w = gf_sat(wear * 0.85 + smoothstep(0.68, 0.98, t) * 0.38 * macro_var + dry_cluster * 0.55);
        albedo = mix(fresh, dry_tan, dry_w);
        albedo *= 0.88 + 0.20 * vein;
        trans_col = mix(vec3f(0.26, 0.34, 0.050), vec3f(0.32, 0.22, 0.065), dry_w);
        rough = mix(0.42, 0.66, dry_w);
        f0 = mix(0.034, 0.022, dry_w);
        trans_gain = 0.48;
        velvet = 0.10;
    } else if (family_id == GF_HANGING_VINE) {
        // Dark earthy trailing stem + warm olive-chartreuse backlit leaves.
        let is_stem = step(abs(2.0 * u - 1.0 - 0.055 * sin(t * 9.5 + card_seed * GF_TAU)), 0.036);
        let leaf_c = mix(vec3f(0.058, 0.096, 0.018), vec3f(0.142, 0.188, 0.032), 0.35 + 0.40 * edge_ao + 0.25 * macro_var);
        albedo = mix(leaf_c, vec3f(0.056, 0.046, 0.022), is_stem * 0.85);
        albedo = mix(albedo, vec3f(0.165, 0.205, 0.040), vein * (1.0 - is_stem) * 0.30);
        albedo = mix(albedo, dead_olive, dry_cluster * 0.35 * (1.0 - is_stem));
        trans_col = vec3f(0.34, 0.44, 0.060);
        rough = mix(0.44, 0.68, is_stem);
        f0 = 0.032;
        trans_gain = 0.72 * (1.0 - is_stem);
        velvet = 0.12;
    } else if (family_id == GF_WILDFLOWER) {
        // Soft blush-pink 5-petal forest blossom popping gently against dark olive moss.
        let stamen_m = wear;
        let petal_inner = vec3f(0.70, 0.38, 0.46);
        let petal_outer = vec3f(0.88, 0.72, 0.76);
        let stamen = vec3f(0.84, 0.64, 0.15);
        let petal = mix(petal_inner, petal_outer, smoothstep(0.35, 0.92, edge_ao));
        albedo = mix(petal, stamen, stamen_m);
        trans_col = vec3f(0.88, 0.54, 0.64);
        rough = 0.54;
        f0 = 0.024;
        trans_gain = 0.65;
        velvet = 0.28;
    } else if (family_id == GF_FALLEN_LITTER) {
        // Warm russet / ochre / damp chestnut fallen leaves resting on moss & sand.
        let spot = smoothstep(0.45, 0.85, micro_var);
        let russet = vec3f(0.205, 0.082, 0.024);
        let ochre = vec3f(0.305, 0.165, 0.044);
        let dark_decay = vec3f(0.072, 0.038, 0.016);
        albedo = mix(russet, ochre, macro_var);
        albedo = mix(albedo, dark_decay, spot * 0.50);
        albedo *= 0.86 + 0.24 * vein;
        trans_col = vec3f(0.20, 0.09, 0.022);
        rough = mix(0.44, 0.68, spot);
        f0 = 0.030;
        trans_gain = 0.14;
        velvet = 0.06;
    } else {
        // GF_CONIFER_REDWOOD (7u): natural warm PNW redwood / western-red-cedar olive-pine sprays.
        let is_twig = step(abs(2.0 * u - 1.0), 0.052 * (1.0 - 0.68 * t));
        let redwood_deep = vec3f(0.036, 0.058, 0.016);
        let cedar_mid = vec3f(0.072, 0.104, 0.024);
        let new_tip = vec3f(0.118, 0.156, 0.032);
        let needle_c = mix(redwood_deep, cedar_mid, 0.25 + 0.50 * macro_var + 0.25 * micro_var);
        let needle_lit = mix(needle_c, new_tip, smoothstep(0.70, 0.98, edge_ao) * 0.55);
        let needle_var = mix(needle_lit, dead_olive * 0.78, dry_cluster * 0.35);
        albedo = mix(needle_var, vec3f(0.085, 0.058, 0.034), is_twig * 0.85);
        trans_col = vec3f(0.18, 0.26, 0.042);
        rough = mix(0.48, 0.74, is_twig);
        f0 = 0.030;
        trans_gain = 0.32 * (1.0 - is_twig);
        velvet = 0.14;
    }

    // Soft internal micro-occlusion & smooth shadow transition (no lime-to-pitch-black snaps!).
    let occ = 0.66 + 0.34 * edge_ao;
    let sv = gf_sat(sun_vis);
    let ndl_front = max(0.0, dot(n, l));
    let ndl_soft = gf_wrap(dot(n, l), 0.22);
    let ndl_back = max(0.0, dot(-n, l));
    let ndv = max(0.0, dot(n, v));

    // Direct front diffuse + gentle warm-tinted cuticle sheen (0.35x, zero chalky white glare!).
    let direct_diff = (albedo / GF_PI) * sun_col * ((0.72 * ndl_front + 0.28 * ndl_soft) * sv * occ);
    let spec_tint = mix(vec3f(1.0, 0.96, 0.88), normalize(albedo + vec3f(0.12)) * 1.4, 0.42);
    let direct_spec = sun_col * spec_tint * (gf_ggx_spec(n, v, l, rough, f0) * 0.35 * sv * occ);

    // Backlit leaf subsurface transmission (warm golden-olive glow in direct sun).
    let fwd_lobe = 0.35 + 0.65 * pow(max(0.0, dot(-l, v)), 2.6);
    let trans_direct = trans_col * sun_col * (ndl_back * fwd_lobe * trans_gain * sv);

    // Separated overhead sky opening vs. colored forest bounce + soft leafy shadow fill.
    let sky_col = vec3f(0.36, 0.48, 0.58);
    let sky_hemi = 0.50 + 0.50 * gf_sat(n.y);
    let sky_term = (albedo * sky_hemi + trans_col * (0.28 * trans_gain)) * sky_col * (max(0.0, sky_open) * occ);
    let bounce_term = albedo * max(bounce_rgb, vec3f(0.0)) * (0.76 + 0.24 * (1.0 - gf_sat(n.y))) * occ;
    let shadow_fill = (albedo * 0.11 + trans_col * (0.04 * trans_gain)) * occ;

    // Soft grazing velvet rim scatter (plush moss crowns, petals, fuzzy shoots).
    let rim = pow(1.0 - ndv, 3.4);
    let velvet_term = (albedo * 1.15 + trans_col * 0.35)
        * (sun_col * (0.28 + 0.72 * ndl_front) * sv + sky_col * max(0.0, sky_open) * 0.52)
        * (rim * velvet * 0.32);

    return direct_diff + direct_spec + trans_direct + sky_term + bounce_term + shadow_fill + velvet_term;
}

fn gf_wrap(nd: f32, w: f32) -> f32 {
    return clamp((nd + w) / (1.0 + w), 0.0, 1.0);
}

// Cambered, arched, V-ribbed botanical frond/blade with serrated margin.
// uv.x in [0, 1] spans left-to-right wing; uv.y in [0, 1] runs base-to-tip.
fn gf_eval_frond_blade(
    root: vec3f,
    axis: vec3f,
    side: vec3f,
    length_m: f32,
    width_m: f32,
    arch: f32,
    droop: f32,
    serration: f32,
    uv: vec2f
) -> GorgeBladePoint {
    let t = clamp(uv.y, 0.0, 1.0);
    let x = 2.0 * clamp(uv.x, 0.0, 1.0) - 1.0;

    let ax = gf_unit(axis, vec3f(0.0, 0.0, 1.0));
    let perp = side - ax * dot(side, ax);
    let fallback_side = select(vec3f(1.0, 0.0, 0.0), vec3f(0.0, 0.0, 1.0), abs(ax.x) > 0.9);
    let s_dir = gf_unit(perp, gf_unit(cross(vec3f(0.0, 1.0, 0.0), ax), fallback_side));
    let up = gf_unit(cross(ax, s_dir), vec3f(0.0, 1.0, 0.0));

    // Parabolic arch + quadratic gravity droop along spine.
    let spine = root + ax * (length_m * t) + vec3f(0.0, 4.0 * t * (1.0 - t) * arch - droop * t * t, 0.0);
    let d_spine = gf_unit(ax * length_m + vec3f(0.0, 4.0 * (1.0 - 2.0 * t) * arch - 2.0 * droop * t, 0.0), ax);

    // Tapered botanical envelope with optional pinnate serration teeth.
    let envelope = pow(max(1e-4, sin(GF_PI * pow(max(t, 1e-4), 0.80))), 0.78);
    let tooth = 1.0 - gf_sat(serration) * (0.5 + 0.5 * cos(t * 28.0 * GF_PI)) * abs(x);
    let half_w = max(0.001, width_m * envelope * tooth);

    // Subtle V-channel midrib camber so the blade catches directional grazing light.
    let camber = 0.24 * (1.0 - abs(x)) - 0.16 * x * x;
    let p = spine + s_dir * (x * half_w) + up * (half_w * camber);

    let d_across = gf_unit(s_dir + up * (-0.24 * sign(x) - 0.32 * x), s_dir);
    var n = gf_unit(cross(d_across, d_spine), up);
    if (dot(n, up) < 0.0) {
        n = -n;
    }

    return GorgeBladePoint(p, n, vec2f(clamp(uv.x, 0.0, 1.0), t));
}

// Clean 4-sided tapered branch/stem cross-section ring (never collapses to a 2-point strip).
// Returns 4 vertices (p0..p3) and outward unit normals (n0..n3) in CCW order around axis.
fn gf_eval_branch_ring4(
    center: vec3f,
    axis: vec3f,
    ref_up: vec3f,
    radius_m: f32,
    twist_rad: f32
) -> BranchRing4 {
    let ax = gf_unit(axis, vec3f(0.0, 1.0, 0.0));
    let alt_up = select(vec3f(0.0, 1.0, 0.0), vec3f(1.0, 0.0, 0.0), abs(ax.y) > 0.92);
    let proj = ref_up - ax * dot(ref_up, ax);
    let u0 = gf_unit(proj, gf_unit(alt_up - ax * dot(alt_up, ax), vec3f(1.0, 0.0, 0.0)));
    let v0 = gf_unit(cross(ax, u0), vec3f(0.0, 0.0, 1.0));

    let ct = cos(twist_rad);
    let st = sin(twist_rad);
    let u = u0 * ct + v0 * st;
    let v = -u0 * st + v0 * ct;

    // Physical floor prevents degenerate zero-area ribbons on twig tips.
    let r = max(radius_m, 0.0015);

    let p0 = center + u * r;
    let p1 = center + v * r;
    let p2 = center - u * r;
    let p3 = center - v * r;

    return BranchRing4(p0, p1, p2, p3, u, v, -u, -v);
}

//@import "../noise/value3.wgsl"
// Opaque organs use the FloraVertex IDs. Front and back are indirect irradiance on the view-facing sides.
struct GfLight {
    eye_dir:vec3f, sun_dir:vec3f, sun_rgb:vec3f, vis:f32,
    sky_dir:vec3f, sky_rgb:vec3f, opening:f32,
    front:vec3f, back:vec3f, footprint_m:f32,
}
fn gf_direction(v:vec3f,fallback:vec3f) -> vec3f {
    let d=dot(v,v); return select(fallback,v*inverseSqrt(max(d,1e-12)),d>=1e-12);
}
fn gf_moss_light(n:vec3f,axis:vec3f,p:vec4f,l:GfLight) -> vec4f {
    let rim=pow(1.-gf_sat(dot(n,l.eye_dir)),4.); let nl=gf_sat(dot(gf_direction(axis,n),l.sun_dir));
    let direct=gf_sat(l.vis)*l.sun_rgb*(.16+.84*nl)*(.286+.591*abs(dot(n,l.sun_dir))+.194*rim);
    let mat=mix(vec3f(.041,.075,.016),vec3f(.074,.133,.026),smoothstep(.22,.78,p.w));
    let albedo=mix(mat,vec3f(.136,.216,.040),smoothstep(.36,.86,p.w))*(1.-.28*p.z*(1.-.58*p.w));
    let rgb=albedo*(.32+.68*p.w)*((.70+.30*p.y)*l.front+direct)/GF_PI+.016*rim*l.opening;
    return vec4f(rgb,gf_sat(l.vis)*nl);
}
fn gf_solid_light(base:vec3f,ao:f32,rough:f32,n:vec3f,l:GfLight) -> vec4f {
    let h=l.eye_dir+l.sun_dir; var gloss=0.;
    if dot(h,h)>=1e-12 { gloss=gf_ggx_spec(n,l.eye_dir,l.sun_dir,rough,.032); }
    let direct=gf_sat(l.vis)*l.sun_rgb*(base*(gf_sat(dot(n,l.sun_dir))/GF_PI)+gloss);
    return vec4f(base*(ao/GF_PI)*l.front+direct,-1.);
}
fn gf_leaf_light(organ:u32,key16:u32,age:f32,uv:vec2f,n:vec3f,axis:vec3f,params:vec4f,light:GfLight) -> vec4f {
    let v=light.eye_dir; let underside=dot(n,v)<0.; let normal=gf_direction(select(n,-n,underside),vec3f(0,1,0));
    // A rachis carries its parent ID in the normalized high byte. Unclassified rachises use sword tissue.
    let stem=organ==18u; let parent=u32(round(255.*gf_sat(age)));
    let species=select(organ,parent,stem && parent>=1u && parent<=10u);
    var base:vec3f; var optical:vec3f; // thickness, transmission weight, cuticle scale
    switch species {
        case 1u,18u: { base=vec3f(.050,.112,.018); optical=vec3f(.39,.83,.56); }
        case 2u: { base=vec3f(.038,.092,.016); optical=vec3f(.53,.62,.86); }
        case 3u,4u: { base=vec3f(.042,.102,.022); optical=vec3f(.58,.59,.94); }
        case 5u,6u: { base=vec3f(.063,.132,.021); optical=vec3f(.276,.86,.80); }
        case 7u,8u: { base=vec3f(.052,.116,.025); optical=vec3f(.36,.78,.61); }
        case 9u,10u: { base=vec3f(.033,.074,.015); optical=vec3f(.68,.40,.34); }
        case 11u: { return gf_moss_light(normal,axis,params,light); }
        case 12u,13u,14u,15u,19u: {
            let wood=mix(vec3f(.144,.083,.045),vec3f(.045,.027,.016),params.y);
            return gf_solid_light(wood,1.-.42*params.y,.76,normal,light);
        }
        case 16u: { return gf_solid_light(vec3f(.116,.060,.021),params.y,.82,normal,light); }
        case 17u: {
            let petal=mix(vec3f(.70,.38,.46),vec3f(.88,.72,.76),smoothstep(.15,.92,uv.y));
            return gf_solid_light(petal,params.y,.54,normal,light);
        }
        case 20u: { return gf_solid_light(vec3f(.102,.096,.085),params.y,.86,normal,light); }
        default: { return vec4f(0,0,0,-1); }
    }
    let x=2.*uv.x-1.; let r=abs(x); let s=uv.y; let h=rnd(key16); let a=fract(7.07*h);
    let rib=1.-smoothstep(.018,.095,r); var freq=7.5+4.3*h; var span=2.5*params.z;
    var phase=freq*(s-.16*r*(1.-.54*s))+.19*x;
    if species==2u {
        let fan=s-(.076+.033*a)*(r-.18*r*r)*(1.07-.341*s);
        freq=41.4+19.2*h; phase=freq*fan+.346*rnd(key16+88u)+.23*x+.23*sin(21.*s+5.*h);
    } else if species==5u || species==6u || species==9u || species==10u {
        freq=6.8; span=.5*params.w; phase=freq*r+.23*sin(7.*s+3.1*h);
    }
    let visible=1.-smoothstep(.20,.48,freq*light.footprint_m/max(span,.001));
    let vein=visible*(1.-smoothstep(.01,.09,abs(fract(phase)-.5)));
    let sori=select(0.,vein,underside && species==2u)*smoothstep(.44,.671,a)*smoothstep(.22,.42,s)
        *(1.-smoothstep(.83,.96,s))*smoothstep(.069,.173,r)*(1.-smoothstep(.476,.731,r));
    let tau=optical.x+select(0.,.18,stem)+.19*rib+.09*vein+.29*sori;
    let rho=base*(.83+.28*h+.15*s)*(1.+.12*vein-.18*rib-.24*sori);
    let beer=exp2(-vec3f(1.43,.787,1.52)*tau)*max(.061,.86-.36*tau);
    let nl=dot(normal,light.sun_dir); let forward=pow(gf_sat(-dot(v,light.sun_dir)),5.);
    let sun=gf_sat(light.vis)*light.sun_rgb; let front=light.front+sun*max(nl,0.);
    let back=light.back+sun*(max(-nl,0.)+.42*forward);
    let diffuse=params.y*rho*(front+optical.y*select(1.,.5,stem)*beer*back)/GF_PI;
    let j=gf_direction(v+light.sky_dir,normal); let pole=select(vec3f(0,1,0),vec3f(1,0,0),abs(normal.y)>.98);
    let tangent=gf_direction(axis-normal*dot(normal,axis),gf_direction(cross(normal,pole),vec3f(0,0,1)));
    let slopes=vec2f(4.46*dot(j,tangent),1.734*dot(j,cross(normal,tangent))); let nj=gf_sat(dot(normal,j));
    let cut=exp(-dot(slopes,slopes)/max(.002,nj*nj));
    let spec=optical.z*light.opening*cut*(.042+.48*pow(1.-gf_sat(dot(v,j)),5.))*light.sky_rgb;
    return vec4f(diffuse+spec,gf_sat(light.vis)*abs(nl));
}

// Preserve metric alpha and even black radiance. Test the actual sign bits, including negative zero.
fn gf_encode_live_hdr(rgb:vec3f,is_live:bool,q_sun:f32) -> vec3f {
    let flag=select(0u,0x80000000u,is_live);
    let signs=vec3u(select(0u,flag,q_sun>=.5),0u,flag);
    return bitcast<vec3f>(bitcast<vec3u>(abs(rgb)) | signs);
}
fn gf_decode_live_rgb(raw_rgb:vec3f) -> vec3f { return abs(raw_rgb); }
fn gf_decode_live_tag(raw_rgb:vec3f) -> f32 {
    return select(-1.,2.+f32(bitcast<u32>(raw_rgb.r)>>31u),(bitcast<u32>(raw_rgb.b)>>31u)!=0u);
}
fn gf_display_hue_lock(mapped_linear:vec3f,live_tag:f32) -> vec3f {
    if live_tag<2. { return mapped_linear; }
    let m=clamp(mapped_linear,vec3f(0),vec3f(1));
    let c=select(1.055*pow(m,vec3f(1./2.4))-.055,12.92*m,m<=vec3f(.0031308));
    let y=dot(c,vec3f(.2126,.7152,.0722)); let k=(24.-4.*gf_sat(live_tag-2.))/60.; let b=.9278-.2126*k;
    let chroma=max(c.r,max(c.g,c.b))-min(c.r,min(c.g,c.b));
    var d=u32(floor(255.*max(0.,min(chroma,min(y/b,(1.-y)/(1.-b))))));
    // Positive chromas 1, 2 and 4 admit no integer red code inside 78–86 degrees.
    if d<3u { d=0u; }
    if d==4u { d=3u; }
    let j=clamp(u32(round(k*f32(d))),(3u*d+9u)/10u,13u*d/30u);
    let blue=clamp(round(255.*y-.9278*f32(d)+.2126*f32(j)),0.,255.-f32(d));
    let out8=(blue+vec3f(vec3u(d-j,d,0u)))/255.;
    return select(pow((out8+.055)/1.055,vec3f(2.4)),out8/12.92,out8<=vec3f(.04045));
}
