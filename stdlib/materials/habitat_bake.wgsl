// SPDX-License-Identifier: Apache-2.0
//@import "habitat_pages.wgsl"

@group(3) @binding(0) var RawOut: texture_storage_2d<rgba16float, write>;
@group(3) @binding(1) var Raw: texture_2d<f32>;
@group(3) @binding(2) var PigmentOut: texture_storage_2d<rgba16float, write>;
@group(3) @binding(3) var ReliefOut: texture_storage_2d<rgba16float, write>;

// M1 lattice. Wrap the seed address only, keeping distances in the local chart.
fn hp_hash(p: vec2i, n: vec2i) -> vec3f {
    let ij = vec2u((p % n + n) % n);
    let key = (ij.x * 1597334677u) ^ (ij.y * 3812015801u);
    var a = vec3u(key) + vec3u(37u, 163u, 829u);
    a = (a ^ (a >> vec3u(16))) * 0x7feb352du;
    a = (a ^ (a >> vec3u(15))) * 0x846ca68bu;
    return vec3f(a ^ (a >> vec3u(16))) / 4294967296.0;
}

fn hp_noise(st: vec2f, n: vec2i) -> f32 {
    let p = st * vec2f(n);
    let i = vec2i(floor(p));
    let f = smoothstep(vec2f(0.0), vec2f(1.0), fract(p));
    return mix(mix(hp_hash(i, n).x, hp_hash(i + vec2i(1, 0), n).x, f.x),
               mix(hp_hash(i + vec2i(0, 1), n).x, hp_hash(i + 1, n).x, f.x), f.y);
}

fn hp_fbm(st: vec2f, n: i32) -> f32 {
    return 0.465 * hp_noise(st, vec2i(n)) + 0.263 * hp_noise(st, vec2i(2*n))
         + 0.147 * hp_noise(st, vec2i(4*n)) + 0.080 * hp_noise(st, vec2i(8*n)) + 0.045 * hp_noise(st, vec2i(16*n));
}

// Distance, gap to runner-up, mineral seed and signed distance along cleavage.
fn hp_cells(st: vec2f, n: i32) -> vec4f {
    let p = st * f32(n);
    var best = vec4f(8.0);
    for (var k = 0; k < 9; k++) {
        let offset = vec2i(k % 3, k / 3) - 1;
        let seed = hp_hash(vec2i(floor(p)) + offset, vec2i(n));
        let d = fract(p) - vec2f(offset) - 0.26 - 0.48 * seed.xy;
        let r = dot(d, d);
        if r < best.x {
            let angle = seed.z * 6.2831853;
            best = vec4f(r, best.x, seed.z, dot(d, vec2f(cos(angle), sin(angle))));
        } else { best.y = min(best.y, r); }
    }
    return vec4f(sqrt(best.x), sqrt(best.y) - sqrt(best.x), best.zw);
}

fn hp_raw(h: f32, pigment: f32, ao: f32, r: f32) -> vec4f {
    return vec4f(wh_sat(h), wh_sat(pigment), wh_sat(ao), wh_sq(wh_sq(r)));
}

fn hp_karst(st: vec2f) -> vec4f {
    let fold = hp_fbm(st, 4);
    let p = st + vec2f(0.064, 0.11) * (vec2f(hp_noise(st.yx, vec2i(6)), fold) - 0.5);
    let bed = 0.72 * hp_noise(p, vec2i(3, 11)) + 0.28 * hp_noise(p + 0.29, vec2i(10, 24));
    let ledge = smoothstep(0.40, 0.56, bed);
    // Only short sections of the folded bedding open into recessed joints.
    let mineral = hp_noise(st.yx + 0.27, vec2i(7, 5));
    let joint = (1.0 - smoothstep(0.0, 0.022, abs(bed - 0.45))) * smoothstep(0.625, 0.775, mineral);
    // Warp the 8–32 mm grains less than the beds so the finest grit spans two texels.
    let q = mix(st, p, 0.20);
    let chip = hp_noise(q, vec2i(32));
    let grit = hp_noise(q.yx + 0.37, vec2i(128));
    let grain = mix(hp_noise(q + 0.16, vec2i(83, 97)), grit, 0.22);
    let mica = 1.0 - smoothstep(0.18, 0.31, grain);
    let quartz = smoothstep(0.70, 0.83, grain);
    let body = 0.36 * fold + 0.22 * bed + 0.15 * ledge + 0.15 * mineral + 0.12 * chip;
    let h = body + 0.16 * (grit - 0.5) + 0.095 * (quartz - mica) - 0.10 * joint;
    let tone = mix(body, chip, 0.28) + 0.12 * (grit - 0.5) + 0.32 * (quartz - mica) - 0.22 * joint;
    let ao = 1.0 - 0.43 * joint - 0.10 * mica;
    return hp_raw(h, tone, ao, 0.88 - 0.12 * body - 0.07 * quartz + 0.05 * joint);
}

// Compact shredded strips. Both value and slope vanish before the strand seed changes.
fn hp_strip(st: vec2f, count: i32, turns: f32) -> f32 {
    let q = st.x * f32(count);
    let seed = hp_hash(vec2i(i32(floor(q)), count), vec2i(count, 97));
    let b = (fract(q) - 0.24 - 0.40 * seed.x) / (0.12 + 0.09 * seed.y);
    let pulse = sin(6.2831853 * (turns * st.y + seed.z));
    return wh_sq(max(0.0, 1.0 - b * b)) * smoothstep(-0.7, 0.8, pulse);
}

fn hp_bark(st: vec2f) -> vec4f {
    let drift = 0.044 * (hp_noise(st, vec2i(6, 2)) - 0.5) + 0.012 * (hp_noise(st, vec2i(17, 6)) - 0.5);
    let p = st + vec2f(drift, 0.0);
    let bundle = hp_noise(p, vec2i(13, 3));
    let fibre = hp_noise(p + 0.19, vec2i(37, 6));
    let grain = hp_noise(p, vec2i(93, 17));
    let furrow = 1.0 - smoothstep(0.20, 0.48, 0.78 * bundle + 0.22 * fibre);
    let torn = max(furrow, hp_strip(p, 16, 1.0) * (1.0 - 0.48 * fibre));
    let rind = (1.0 - torn) * (0.64 * hp_strip(p, 27, 2.0) + 0.36 * hp_strip(p, 62, 4.0));
    let wood = 0.18 + 0.35 * bundle + 0.22 * fibre + 0.13 * grain;
    return hp_raw(wood + 0.22 * rind - 0.32 * torn, wood + 0.38 * rind - 0.39 * torn,
                  1.0 - 0.51 * torn, 0.76 + 0.11 * torn - 0.08 * rind);
}

// A rotated 80×80 page advances by (64,48) and (-48,64) lattice cells.
// Inverse-rotate the seed addresses in fifths of a cell so those shifts
// wrap by exactly (400,0) and (0,400), retaining all 6400 distinct sites.
fn hp_rotated_nap(q: vec2f) -> f32 {
    let qr = vec2f(0.8 * q.x - 0.6 * q.y, 0.6 * q.x + 0.8 * q.y);
    let p = (qr + 0.37) * 80.0;
    let cell = vec2i(floor(p));
    let f = smoothstep(vec2f(0.0), vec2f(1.0), fract(p));
    let u = vec2i(4, -3);
    let v = vec2i(3, 4);
    let i = cell.x * u + cell.y * v;
    let n = vec2i(400);
    return mix(mix(hp_hash(i, n).x, hp_hash(i + u, n).x, f.x),
               mix(hp_hash(i + v, n).x, hp_hash(i + u + v, n).x, f.x), f.y);
}

fn hp_moss(st: vec2f) -> vec4f {
    // On the 256 mm chart, keep the 64–128 mm cushions even in the coarsest mip.
    let broad = 0.61 * hp_noise(st, vec2i(3, 2)) + 0.39 * hp_noise(st + 0.31, vec2i(4));
    let warp = vec2f(hp_noise(st.yx + 0.17, vec2i(4, 3)), hp_noise(st, vec2i(5))) - 0.5;
    let p = st + 0.085 * warp;
    let clumps = 0.63 * hp_noise(p, vec2i(7, 8)) + 0.37 * hp_noise(p + 0.23, vec2i(14, 16));
    let tuft = smoothstep(0.20, 0.80, clumps);
    let bed = 0.62 * smoothstep(0.18, 0.82, broad) + 0.38 * tuft;
    // Amplify only the bent shoots. M2 and its variance both see the same relief.
    let q = st + 0.045 * warp + vec2f(0.019, -0.011) * (clumps - 0.5);
    let nap = mix(hp_noise(q, vec2i(64, 64)), hp_rotated_nap(q),
                  smoothstep(-0.18, 0.18, warp.x)) - 0.5;
    let h = 0.12 + 0.76 * bed + 2.90 * (0.018 + 0.064 * tuft) * nap;
    let tone = 0.5 + 0.90 * (bed - 0.5) + (0.48 + 0.40 * tuft) * nap;
    let ao = 0.22 + 0.78 * smoothstep(0.06, 0.58, tone);
    return hp_raw(h, tone, ao, 0.91 - 0.06 * tuft);
}

fn hp_sand(st: vec2f) -> vec4f {
    let drift = hp_fbm(st, 5);
    let ripple = sin(6.2831853 * (4.0 * st.y + 0.47 * drift + 0.16 * sin(6.2831853 * st.x)));
    let grain = hp_cells(st, 109);
    let quartz = smoothstep(0.76, 0.95, grain.z) * smoothstep(0.0, 0.13, grain.y);
    let grit = 0.38 * grain.z + 0.37 * hp_noise(st, vec2i(128)) + 0.25 * quartz;
    return hp_raw(0.46 + 0.14 * ripple + 0.12 * grit, 0.26 * drift + 0.74 * grit,
                  0.83 + 0.17 * smoothstep(0.0, 0.19, grain.y), 0.82 - 0.24 * quartz);
}

fn hp_pebbles(st: vec2f, n: i32) -> vec3f {
    let stone = hp_cells(st, n);
    let r = length(vec2f(stone.x, 0.81 * stone.w)) / (0.35 + 0.23 * fract(17.37 * stone.z));
    let cover = (1.0 - smoothstep(0.84, 1.0, r)) * smoothstep(0.0, 0.11, stone.y);
    let dome = sqrt(max(0.0, 1.0 - r * r));
    // Resolve basalt, granite and quartz to brightness before any averaging.
    let tone = select(0.13, select(0.61, 0.94, stone.z > 0.83), stone.z > 0.34);
    return vec3f(dome, tone, cover);
}

fn hp_gravel(st: vec2f) -> vec4f {
    let grit = hp_noise(st, vec2i(111));
    let small = hp_pebbles(st + 0.15, 43);
    let large = hp_pebbles(st + 0.007 * grit, 16);
    let bed = mix(vec2f(0.0), vec2f(0.32 * small.x, small.y), small.z);
    let rock = mix(bed, vec2f(0.87 * large.x, large.y), large.z);
    let cover = mix(small.z, 1.0, large.z);
    return hp_raw(rock.x + 0.09 * grit, rock.y * (0.82 + 0.36 * grit),
                  0.31 + 0.69 * smoothstep(0.0, 0.36, rock.x), mix(0.84, 0.44, cover));
}

fn hp_field(kind: u32, st: vec2f) -> vec4f {
    switch kind {
        case 0u: { return hp_karst(st); }
        case 1u: { return hp_bark(st); }
        case 2u: { return hp_moss(st); }
        case 3u: { return hp_sand(st); }
        default: { return hp_gravel(st); }
    }
}

@compute @workgroup_size(8, 8, 1) fn hp_seed(@builtin(global_invocation_id) id: vec3u) {
    let pixel = vec2f(id.xy % vec2u(256u));
    var raw = vec4f(0.0);
    for (var i = 0u; i < 4u; i++) {
        let offset = 0.25 + 0.5 * vec2f(vec2u(i & 1u, i >> 1u));
        raw += hp_field(id.x / 256u, (pixel + offset) / 256.0);
    }
    textureStore(RawOut, id.xy, 0.25 * raw);
}

fn hp_albedo(kind: u32, mean: vec4f) -> vec3f {
    let p = mean.y;
    switch kind {
        case 0u: {
            return mix(vec3f(0.075, 0.076, 0.072), vec3f(0.155, 0.150, 0.140), smoothstep(0.31, 0.85, p));
        }
        case 1u: {
            let wood = mix(vec3f(0.036, 0.012, 0.006), vec3f(0.125, 0.053, 0.023), smoothstep(0.05, 0.56, p));
            return mix(wood, vec3f(0.276, 0.162, 0.079), smoothstep(0.55, 0.92, p));
        }
        case 2u: {
            let moss = mix(vec3f(0.014, 0.038, 0.011), vec3f(0.044, 0.098, 0.020), smoothstep(0.10, 0.50, p));
            return mix(moss, vec3f(0.122, 0.192, 0.034), smoothstep(0.50, 0.91, p));
        }
        case 3u: { return mix(vec3f(0.32, 0.228, 0.145), vec3f(0.63, 0.51, 0.34), p); }
        default: {
            let clast = mix(vec3f(0.014, 0.026, 0.041), vec3f(0.439, 0.378, 0.299), p);
            return mix(vec3f(0.024, 0.022, 0.017), clast, smoothstep(0.04, 0.15, mean.x));
        }
    }
}

fn hp_delta(base: vec2i, p: vec2i, span: i32) -> vec2f {
    let x = vec2i(span, 0);
    let mask = vec2i(255);
    let u = textureLoad(Raw, base + ((p + x) & mask), 0).x - textureLoad(Raw, base + ((p - x) & mask), 0).x;
    let v = textureLoad(Raw, base + ((p + x.yx) & mask), 0).x - textureLoad(Raw, base + ((p - x.yx) & mask), 0).x;
    return vec2f(u, v);
}

fn hp_m2(g: vec2f, scale: f32, k_damp: f32) -> vec2f {
    return 0.49 * g * inverseSqrt(k_damp * scale + dot(g, g));
}

fn hp_reduce(kind: u32, cell: vec2i, span: i32) -> HpChannels {
    let base = vec2i(256 * i32(kind), 0);
    // Bark texels are twice as tall as wide. Use the same metric for the
    // filtered slope and the fine slopes that supply its unresolved variance.
    let period = hp_period(kind);
    let metric = vec2f(1.0, period.x / period.y);
    let k_damp = select(0.009, 0.0035, kind == 0u);
    var sum = vec4f(0.0);
    var rgb = vec3f(0.0);
    var delta = vec2f(0.0);
    var energy = 0.0;
    for (var y = 0; y < span; y++) {
        for (var x = 0; x < span; x++) {
            let p = cell * span + vec2i(x, y);
            let raw = textureLoad(Raw, base + p, 0);
            sum += raw;
            // Average linear colour before small grains, fibres and shoots disappear.
            if kind <= 2u { rgb += hp_albedo(kind, raw); }
            // Box filtering commutes with the opposite-block difference, but not with M2.
            delta += hp_delta(base, p, span) * metric;
            if span > 1 {
                let s0 = hp_m2(hp_delta(base, p, 1) * metric, 1.0, k_damp);
                energy += dot(s0, s0);
            }
        }
    }
    let inv = 1.0 / f32(span * span);
    let mean = sum * inv;
    let scale = select(f32(span * span), pow(f32(span), 0.59), kind == 0u || kind == 2u);
    let slope = hp_m2(delta * inv, scale, k_damp);
    let variance = max(0.0, energy * inv - dot(slope, slope));
    let r4 = clamp(mean.w + 0.5 * variance, HP_MIN_R4, 1.0);
    let albedo = select(hp_albedo(kind, mean), rgb * inv, kind <= 2u);
    return HpChannels(vec4f(albedo, mean.z), vec4f(slope, r4, mean.x));
}

@compute @workgroup_size(8, 8, 1) fn hp_filter(@builtin(global_invocation_id) id: vec3u) {
    let kind = id.x / 400u;
    let local = vec2i(i32(id.x % 400u), i32(id.y));
    var result = HpChannels(vec4f(0.0), vec4f(0.0));
    for (var level = 0u; level < 6u; level++) {
        let side = 256i >> level;
        let p = local - HP_PAD[level];
        if all(p >= vec2i(0)) && all(p < vec2i(side + 2)) {
            let cell = (p - 1) & vec2i(side - 1);
            result = hp_reduce(kind, cell, 1i << level);
            break;
        }
    }
    textureStore(PigmentOut, id.xy, result.pigment);
    textureStore(ReliefOut, id.xy, result.relief);
}
