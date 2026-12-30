// SPDX-License-Identifier: Apache-2.0
// Loft PhotoSkin++ Stage 2: Deterministic single-writer-per-texel GPU tile splatter.
// Zero WGSL overrides, 6 bindings, zero atomics.
// Implements Nobody's exact filtered even/odd crease kernel and pigment spot kernel
// with local UV-to-mm metric Jacobian J and cubic B-spline 104x104 field evaluation.

const PS_PI = 3.14159265358979323846;
const PS_TWO_PI = 6.28318530717958647692;
const PS_MOMENT_SCALE = 64.0;
const PS_NOKTA_SINIR = 12.0;
const PS_NOKTA_KIZIL = 0.2;

struct PS_Params {
    atlas_dim: u32,
    tile_size: u32,
    tiles_per_axis: u32,
    field_dim: u32,
    relief_count: u32,
    pigment_count: u32,
    jac_offset: u32,
    use_jacobian: u32,
    // chart_mm, kab_exp_lo, kab_exp_hi, renk_gain_scale
    scales: vec4f,
    // (x0, y0, w, h) UV box of the 104x104 material field
    field_box: vec4f,
    kab_sigma: vec4f,
    kab_half_len: vec4f,
    renk_sigma: vec4f,
    renk_len_ratio: vec4f,
    renk_atten_k: vec4f,
    // x = renk_atten_long_mul, y = pigment_index_base (matches ps_tile_offsets[n_tiles]), zw = reserved
    extra: vec4f,
}

@group(0) @binding(0) var<uniform> ps_params: PS_Params;
// Packed 48-bit marks (one mark per vec2u, upper 16 bits zero):
// [0..12) U, [12..24) V, [24..30) theta6, [30..34) size4, [34..40) g0_6, [40..46) g1_6, [46..48) cls2.
@group(0) @binding(1) var<storage, read> ps_marks: array<vec2u>;
// Combined CSR offsets: relief [0 .. n_tiles+1), pigment [n_tiles+1 .. 2*(n_tiles+1)).
@group(0) @binding(2) var<storage, read> ps_tile_offsets: array<u32>;
// Sorted mark IDs per tile; pigment entries are pre-shifted by ps_params.relief_count.
@group(0) @binding(3) var<storage, read> ps_tile_indices: array<u32>;
// 104x104x6 material field (2 vec4f per cell: (mel,blood,oxy,bili), (oil,rough,0,0))
// followed at ps_params.jac_offset by optional per-tile mat2x2f(j00,j10,j01,j11).
@group(0) @binding(4) var<storage, read> ps_field_and_jac: array<vec4f>;
// Single-writer output: 3 vec4f per texel (no atomics):
//   +0 pigment: (log_mel + r_mel, log_blood + r_blood, bilirubin, oxygenation)
//   +1 relief:  (height_mm, dh_du, dh_dv, oil)
//   +2 moments: (dh_du^2/64, dh_du*dh_dv/64, dh_dv^2/64, roughness)
@group(0) @binding(5) var<storage, read_write> ps_out: array<vec4f>;

struct PS_DecodedMark {
    center_mm: vec2f,
    dir: vec2f,
    sigma_mm: f32,
    half_len_mm: f32,
    gains: vec2f,
    cls_id: u32,
}

struct PS_CreaseSample {
    height_mm: f32,
    grad_uv: vec2f,
}

struct PS_SkinField {
    chromo: vec4f, // log_melanin, log_blood, oxygenation, bilirubin
    film: vec2f,   // oil, roughness
}

fn ps_select_f4(v: vec4f, idx: u32) -> f32 {
    let lo = select(v.x, v.y, idx == 1u);
    let hi = select(v.z, v.w, idx == 3u);
    return select(lo, hi, idx >= 2u);
}

fn ps_decode_mark(word: vec2u, is_pigment: bool) -> PS_DecodedMark {
    let lo = word.x;
    let hi = word.y;
    let u12 = lo & 0xFFFu;
    let v12 = (lo >> 12u) & 0xFFFu;
    let t6 = (lo >> 24u) & 0x3Fu;
    let s4 = ((lo >> 30u) & 0x3u) | ((hi & 0x3u) << 2u);
    let p = (hi >> 2u) & 0x3Fu;
    let q = (hi >> 8u) & 0x3Fu;
    let cls_id = (hi >> 14u) & 0x3u;

    let chart_mm = ps_params.scales.x;
    let center_mm = vec2f(f32(u12) + 0.5, f32(v12) + 0.5) * (chart_mm / 4096.0);
    let theta = (f32(t6) / 64.0) * PS_PI;
    let dir = vec2f(cos(theta), sin(theta));
    let iv = s4 >> 2u;
    let ib = s4 & 3u;

    if (!is_pigment) {
        let sigma = ps_select_f4(ps_params.kab_sigma, iv);
        let half_len = ps_select_f4(ps_params.kab_half_len, ib);
        let e0 = ps_params.scales.y;
        let e1 = ps_params.scales.z;
        let mag = exp(e0 + (f32(p) / 27.0) * (e1 - e0));
        let phi = (f32(q) / 24.0) * PS_TWO_PI;
        return PS_DecodedMark(center_mm, dir, sigma, half_len, mag * vec2f(cos(phi), sin(phi)), cls_id);
    }

    let sigma = ps_select_f4(ps_params.renk_sigma, iv);
    let half_len = sigma * ps_select_f4(ps_params.renk_len_ratio, ib);
    let gain_scale = ps_params.scales.w;
    let ab = (vec2f(f32(p) - 31.0, f32(q) - 31.0) / 31.0) * gain_scale;
    let w = clamp((abs(8.4 * ab.x + 8.0 * ab.y) - 2.5) / 4.0, 0.0, 1.0);
    var k = ps_select_f4(ps_params.renk_atten_k, iv);
    if (ib > 0u && iv < 2u) {
        k *= ps_params.extra.x;
    }
    let gains = ab * (w + (1.0 - w) * k);
    return PS_DecodedMark(center_mm, dir, sigma, half_len, gains, cls_id);
}

fn ps_tile_jacobian(tile_id: u32) -> mat2x2f {
    if (ps_params.use_jacobian == 0u) {
        let c = ps_params.scales.x;
        return mat2x2f(vec2f(c, 0.0), vec2f(0.0, c));
    }
    let j = ps_field_and_jac[ps_params.jac_offset + tile_id];
    return mat2x2f(j.xy, j.zw);
}

// Nobody's exact filtered even/odd crease kernel + analytic UV height gradient.
// H = W * (A * (E - 0.5 * exp(-v^2 / 8)) + B * v * E)
fn ps_eval_crease_kernel(mark: PS_DecodedMark, uv: vec2f, jac: mat2x2f) -> PS_CreaseSample {
    if (mark.half_len_mm <= 0.0 || mark.sigma_mm <= 0.0) {
        return PS_CreaseSample(0.0, vec2f(0.0));
    }
    let inv_chart = 1.0 / ps_params.scales.x;
    let duv = uv - mark.center_mm * inv_chart;
    let d_mm = jac * duv;
    let d = mark.dir;
    let perp = vec2f(-d.y, d.x);
    let jt = transpose(jac);
    let jt_perp = jt * perp;
    let dim_f = f32(ps_params.atlas_dim);
    let se2 = mark.sigma_mm * mark.sigma_mm + dot(jt_perp, jt_perp) / (12.0 * dim_f * dim_f);
    let se = sqrt(se2);

    let u = dot(d_mm, d) / mark.half_len_mm;
    let v = dot(d_mm, perp) / se;
    if (abs(u) >= 1.0 || abs(v) > 6.0) {
        return PS_CreaseSample(0.0, vec2f(0.0));
    }

    let ab = mark.gains * (mark.sigma_mm / se);
    let p = max(0.0, 1.0 - u * u);
    let win = p * p;
    let q = v * v;
    let e1 = exp(-0.5 * q);
    let e2 = exp(-0.125 * q);
    let prof = ab.x * (e1 - 0.5 * e2) + ab.y * v * e1;
    let h_mm = win * prof;

    let dw_du = -4.0 * u * p;
    let dp_dv = ab.x * (-v * e1 + 0.125 * v * e2) + ab.y * (1.0 - q) * e1;
    let g_mm = (dw_du * prof / mark.half_len_mm) * d + (win * dp_dv / se) * perp;
    return PS_CreaseSample(h_mm, jt * g_mm);
}

// Nobody's exact filtered pigment spot / capillary kernel: R = W * E * (A, B).
fn ps_eval_pigment_kernel(mark: PS_DecodedMark, uv: vec2f, jac: mat2x2f) -> vec2f {
    if (mark.half_len_mm <= 0.0 || mark.sigma_mm <= 0.0) {
        return vec2f(0.0);
    }
    let inv_chart = 1.0 / ps_params.scales.x;
    let duv = uv - mark.center_mm * inv_chart;
    let d_mm = jac * duv;
    let d = mark.dir;
    let perp = vec2f(-d.y, d.x);
    let jt_perp = transpose(jac) * perp;
    let dim_f = f32(ps_params.atlas_dim);
    let se2 = mark.sigma_mm * mark.sigma_mm + dot(jt_perp, jt_perp) / (12.0 * dim_f * dim_f);
    let se = sqrt(se2);

    let u = dot(d_mm, d) / mark.half_len_mm;
    let v = dot(d_mm, perp) / se;
    if (abs(u) >= 1.0 || abs(v) > 6.0) {
        return vec2f(0.0);
    }
    let ab = mark.gains * (mark.sigma_mm / se);
    let p = max(0.0, 1.0 - u * u);
    return (p * p * exp(-0.5 * v * v)) * ab;
}

// Nobody ogrR soft-saturation and melanin->redness transfer helper.
fn ps_ogr_color_combine(accum_raw: vec2f, groove_mask: f32, mole_mask: f32) -> vec2f {
    var a = accum_raw;
    let k = 8.4 * a.x + 8.0 * a.y;
    if (k > 0.0) {
        let sat = mix(PS_NOKTA_SINIR, 16.0, mole_mask);
        a *= (1.0 - 0.9 * groove_mask) * sat * (1.0 - exp(-k / sat)) / k;
        let transfer = PS_NOKTA_KIZIL * (1.0 - mole_mask) * max(0.0, a.x);
        a += vec2f(-transfer, 1.05 * transfer);
    }
    return a;
}

fn ps_bspline_weights(f: f32) -> vec4f {
    let om = 1.0 - f;
    let f2 = f * f;
    let f3 = f2 * f;
    return vec4f(
        om * om * om,
        3.0 * f3 - 6.0 * f2 + 4.0,
        -3.0 * f3 + 3.0 * f2 + 3.0 * f + 1.0,
        f3
    ) / 6.0;
}

// Exact cubic B-spline evaluator over the 104x104 6-channel material field.
fn ps_sample_field_bspline(uv: vec2f) -> PS_SkinField {
    let box = ps_params.field_box;
    let p = (uv - box.xy) / box.zw;
    if (p.x < 0.0 || p.x > 1.0 || p.y < 0.0 || p.y > 1.0) {
        return PS_SkinField(vec4f(0.0), vec2f(0.0));
    }
    let fd = i32(ps_params.field_dim);
    let z = p * f32(fd) - 0.5;
    let base = vec2i(floor(z));
    let f = z - vec2f(base);
    let bx = ps_bspline_weights(f.x);
    let by = ps_bspline_weights(f.y);
    let wxa = array<f32, 4>(bx.x, bx.y, bx.z, bx.w);
    let wya = array<f32, 4>(by.x, by.y, by.z, by.w);

    var chromo = vec4f(0.0);
    var film = vec2f(0.0);
    for (var j = 0; j < 4; j++) {
        let yy = clamp(base.y - 1 + j, 0, fd - 1);
        let wy = wya[j];
        var row_c = vec4f(0.0);
        var row_f = vec2f(0.0);
        for (var i = 0; i < 4; i++) {
            let xx = clamp(base.x - 1 + i, 0, fd - 1);
            let cell = u32((yy * fd + xx) * 2);
            let wx = wxa[i];
            row_c += wx * ps_field_and_jac[cell];
            row_f += wx * ps_field_and_jac[cell + 1u].xy;
        }
        chromo += wy * row_c;
        film += wy * row_f;
    }
    return PS_SkinField(chromo, film);
}

// Single-writer-per-texel compute kernel (16x16 workgroup matches 16x16 tile).
@compute @workgroup_size(16, 16, 1)
fn ps_tile_splat_cs(@builtin(global_invocation_id) gid: vec3u) {
    let dim = ps_params.atlas_dim;
    if (gid.x >= dim || gid.y >= dim) {
        return;
    }
    let tpa = ps_params.tiles_per_axis;
    let tx = gid.x / ps_params.tile_size;
    let ty = gid.y / ps_params.tile_size;
    let tile_id = ty * tpa + tx;
    let n_tiles = tpa * tpa;
    let uv = (vec2f(f32(gid.x), f32(gid.y)) + 0.5) / f32(dim);
    let jac = ps_tile_jacobian(tile_id);

    // Deterministic fixed-order accumulation over sorted relief mark IDs.
    let r_start = ps_tile_offsets[tile_id];
    let r_end = ps_tile_offsets[tile_id + 1u];
    var h_mm = 0.0;
    var g_uv = vec2f(0.0);
    for (var i = r_start; i < r_end; i++) {
        let mid = ps_tile_indices[i];
        let mark = ps_decode_mark(ps_marks[mid], false);
        let s = ps_eval_crease_kernel(mark, uv, jac);
        h_mm += s.height_mm;
        g_uv += s.grad_uv;
    }

    // Deterministic fixed-order accumulation over sorted pigment mark IDs.
    // Derive exact u32 base directly from relief CSR sentinel ps_tile_offsets[n_tiles]
    // (must agree with ps_params.extra.y when representable in f32).
    let p_off_base = n_tiles + 1u;
    let pigment_base = ps_tile_offsets[n_tiles];
    let p_idx_base = select(pigment_base, u32(ps_params.extra.y), ps_params.extra.y == f32(pigment_base));
    let p_start = ps_tile_offsets[p_off_base + tile_id];
    let p_end = ps_tile_offsets[p_off_base + tile_id + 1u];
    var r_mel_blood = vec2f(0.0);
    for (var i = p_start; i < p_end; i++) {
        let mid = ps_tile_indices[p_idx_base + i];
        let mark = ps_decode_mark(ps_marks[mid], true);
        r_mel_blood += ps_eval_pigment_kernel(mark, uv, jac);
    }

    let field = ps_sample_field_bspline(uv);
    // Keep one writer per texel with zero atomic operations.
    let out_base = (gid.y * dim + gid.x) * 3u;
    let m_xx = (g_uv.x * g_uv.x) / PS_MOMENT_SCALE;
    let m_xy = (g_uv.x * g_uv.y) / PS_MOMENT_SCALE;
    let m_yy = (g_uv.y * g_uv.y) / PS_MOMENT_SCALE;
    ps_out[out_base + 0u] = vec4f(field.chromo.x + r_mel_blood.x, field.chromo.y + r_mel_blood.y, field.chromo.w, field.chromo.z);
    ps_out[out_base + 1u] = vec4f(h_mm, g_uv.x, g_uv.y, field.film.x);
    ps_out[out_base + 2u] = vec4f(m_xx, m_xy, m_yy, field.film.y);
}
