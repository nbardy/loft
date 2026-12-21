// SPDX-License-Identifier: Apache-2.0
// Online-Trained Neural Radiance Cache (NRC) — Müller et al. (2021) multi-res hash-grid + tiny MLP.
// Exercises Loft Execution v4:
//   - Persistent hash-grid (NrcHash: 8192 f32) + 12->16->16->3 MLP (NrcMlp: 544 f32)
//   - Joint AdamW moments (NrcAdamM, NrcAdamV: 8736 f32) + atomic gradient buffer (NrcGrad: 8737)
//   - Stage-2 repeat loop with StepUniform (@group(0) @binding(3)) and indirect dispatch (NrcArgs)
//   - Pass-scoped capability tiers via `//@import` ops backend substitution:
//       * fast:     f16 activations + subgroupAdd loss reduction + atomic<f32> grads + 32 KiB shmem
//       * portable: pure f32 + atomic<i32> fixed-point grads (scale 65536) + 8 KiB shmem
//   - Persistent ping-pong temporal accumulation (NrcHistory) surviving Runner::resize & camera cuts.
//@import "online_nrc_ops_portable.wgsl" as ops

struct StepUniform {
    iter: u32,
    count: u32,
    parity: u32,
    t_norm: f32,
    inv_count: f32,
    _pad0: u32,
    _pad1: u32,
    _pad2: u32,
}

// 32 B exact std430 layout matching Loft `pub struct NrcSample`.
struct NrcSample {
    px: f32,
    py: f32,
    dx: f32,
    dy: f32,
    tr: f32,
    tg: f32,
    tb: f32,
    w: f32,
}

const NRC_LEVELS: u32 = 4u;
const NRC_HASH_MASK: u32 = 1023u;
const NRC_LEVEL_STRIDE: u32 = 2048u;
const NRC_HASH_PARAMS: u32 = 8192u;
const NRC_IN: u32 = 12u;
const NRC_H: u32 = 16u;
const NRC_OUT: u32 = 3u;
const NRC_W1: u32 = 0u;
const NRC_B1: u32 = 192u;
const NRC_W2: u32 = 208u;
const NRC_B2: u32 = 464u;
const NRC_W3: u32 = 480u;
const NRC_B3: u32 = 528u;
const NRC_MLP_ACTIVE: u32 = 531u;
const NRC_MLP_PARAMS: u32 = 544u;
const NRC_TOTAL_PARAMS: u32 = 8736u;
const NRC_PI: f32 = 3.14159265;
const NRC_LEAK: f32 = 0.05;
const NRC_LOG_EPS: f32 = 1.0e-3;
const NRC_LOG_MIN: f32 = -6.9;
const NRC_LOG_MAX: f32 = 4.0;
const NRC_LOG_B3_INIT: f32 = -1.7092582; // log(0.18 + NRC_LOG_EPS) -> initial mid-gray 0.18

@group(0) @binding(3) var<uniform> step_u: StepUniform;

// Group 1: read-only storage & texture bindings (Naga strips globals unused by each entry point).
@group(1) @binding(0) var<storage, read> HashRd: array<f32>;
@group(1) @binding(1) var<storage, read> MlpRd: array<f32>;
@group(1) @binding(2) var<storage, read> QueueRd: array<NrcSample>;
@group(1) @binding(3) var<storage, read> ArgsRd: array<u32>;
@group(1) @binding(4) var<storage, read> StatsRd: array<f32>;
@group(1) @binding(5) var HistRd: texture_2d<f32>;
@group(1) @binding(6) var OutRd: texture_2d<f32>;

// Group 2: read_write storage & storage texture bindings (@binding(4) GradWr & nrc_wg_scratch live in `ops`).
@group(2) @binding(0) var<storage, read_write> HashWr: array<f32>;
@group(2) @binding(1) var<storage, read_write> MlpWr: array<f32>;
@group(2) @binding(2) var<storage, read_write> MWr: array<f32>;
@group(2) @binding(3) var<storage, read_write> VWr: array<f32>;
@group(2) @binding(5) var<storage, read_write> ArgsWr: array<u32>;
@group(2) @binding(6) var<storage, read_write> StatsWr: array<f32>;
@group(2) @binding(7) var HistWr: texture_storage_2d<rgba16float, write>;
@group(2) @binding(8) var OutWr: texture_storage_2d<rgba16float, write>;

fn nrc_pcg(v: u32) -> u32 {
    var s = v * 747796405u + 2891336453u;
    let w = ((s >> ((s >> 28u) + 4u)) ^ s) * 277803737u;
    return (w >> 22u) ^ w;
}

fn nrc_rand_sym(seed: u32) -> f32 {
    return f32(nrc_pcg(seed)) * (2.0 / 4294967296.0) - 1.0;
}

fn nrc_hash_idx(level: u32, ix: u32, iy: u32) -> u32 {
    let h = ((ix * 73856093u) ^ (iy * 19349663u) ^ (level * 83492791u)) & NRC_HASH_MASK;
    return level * NRC_LEVEL_STRIDE + h * 2u;
}

// Shifted log-radiance activation: maps z3 in [-6.9, 4.0] to linear HDR radiance in [0, ~54.6].
// Eliminates the deep-shadow dead zone under tier-default atomic<i32> fixed-point quantization.
fn nrc_pos_act(x: f32) -> f32 {
    let xc = clamp(x, NRC_LOG_MIN, NRC_LOG_MAX);
    return max(0.0, exp(xc) - NRC_LOG_EPS);
}

fn nrc_pos_act_deriv(x: f32) -> f32 {
    if (x < NRC_LOG_MIN || x > NRC_LOG_MAX) {
        return 0.0;
    }
    return exp(x);
}

fn nrc_leaky(x: f32) -> f32 {
    return select(NRC_LEAK * x, x, x > 0.0);
}

fn nrc_encode_input(uv_in: vec2f) -> array<f32, 12> {
    let uv = clamp(uv_in, vec2f(0.0), vec2f(0.99999));
    var x: array<f32, 12>;
    for (var lvl = 0u; lvl < NRC_LEVELS; lvl++) {
        let res = f32(4u << lvl);
        let p = uv * res;
        let ix = u32(floor(p.x));
        let iy = u32(floor(p.y));
        let fx = fract(p.x);
        let fy = fract(p.y);
        var f0 = 0.0;
        var f1 = 0.0;
        for (var dy = 0u; dy < 2u; dy++) {
            let wy = select(1.0 - fy, fy, dy == 1u);
            for (var dx = 0u; dx < 2u; dx++) {
                let wx = select(1.0 - fx, fx, dx == 1u);
                let bw = wx * wy;
                let base = nrc_hash_idx(lvl, ix + dx, iy + dy);
                f0 += bw * HashRd[base];
                f1 += bw * HashRd[base + 1u];
            }
        }
        x[lvl * 2u] = f0;
        x[lvl * 2u + 1u] = f1;
    }
    x[8] = uv.x * 2.0 - 1.0;
    x[9] = uv.y * 2.0 - 1.0;
    x[10] = sin(NRC_PI * uv.x);
    x[11] = cos(NRC_PI * uv.y);
    return x;
}

fn nrc_forward(uv: vec2f) -> vec3f {
    let x = nrc_encode_input(uv);
    var h1: array<f32, 16>;
    for (var j = 0u; j < NRC_H; j++) {
        var acc = MlpRd[NRC_B1 + j];
        let row = NRC_W1 + j * NRC_IN;
        for (var i = 0u; i < NRC_IN; i++) {
            acc += MlpRd[row + i] * x[i];
        }
        h1[j] = nrc_leaky(acc);
    }
    var h2: array<f32, 16>;
    for (var k = 0u; k < NRC_H; k++) {
        var acc = MlpRd[NRC_B2 + k];
        let row = NRC_W2 + k * NRC_H;
        for (var j = 0u; j < NRC_H; j++) {
            acc += MlpRd[row + j] * h1[j];
        }
        h2[k] = nrc_leaky(acc);
    }
    var rgb = vec3f(0.0);
    for (var c = 0u; c < NRC_OUT; c++) {
        var acc = MlpRd[NRC_B3 + c];
        let row = NRC_W3 + c * NRC_H;
        for (var k = 0u; k < NRC_H; k++) {
            acc += MlpRd[row + k] * h2[k];
        }
        rgb[c] = nrc_pos_act(acc);
    }
    return rgb;
}

// Pass 0 (`on load`): deterministic Xavier initialization of hash grid, MLP, Adam state, and indirect args.
@compute @workgroup_size(256)
fn nrc_init(@builtin(global_invocation_id) gid: vec3u) {
    let i = gid.x;
    if (i < NRC_HASH_PARAMS) {
        HashWr[i] = nrc_rand_sym(i * 19u + 17u) * 1.0e-4;
    }
    if (i < NRC_MLP_PARAMS) {
        var init_w = 0.0;
        if (i < NRC_B1) {
            init_w = nrc_rand_sym(i * 31u + 101u) * sqrt(2.0 / f32(NRC_IN + NRC_H));
        } else if (i >= NRC_W2 && i < NRC_B2) {
            init_w = nrc_rand_sym(i * 37u + 211u) * sqrt(2.0 / f32(NRC_H + NRC_H));
        } else if (i >= NRC_W3 && i < NRC_B3) {
            init_w = nrc_rand_sym(i * 41u + 307u) * sqrt(2.0 / f32(NRC_H + NRC_OUT));
        } else if (i >= NRC_B3 && i < NRC_MLP_ACTIVE) {
            init_w = NRC_LOG_B3_INIT;
        }
        MlpWr[i] = init_w;
    }
    if (i < NRC_TOTAL_PARAMS) {
        MWr[i] = 0.0;
        VWr[i] = 0.0;
        ops::nrc_grad_zero(i);
    }
    if (i == ops::NRC_LOSS_SLOT) {
        ops::nrc_grad_zero(ops::NRC_LOSS_SLOT);
    }
    if (i < 64u) {
        StatsWr[i] = 0.0;
    }
    if (i < 16u) {
        var word = 0u;
        if (i == 1u || i == 2u || i == 5u || i == 6u) {
            word = 1u;
        } else if (i == 4u) {
            word = (NRC_TOTAL_PARAMS + 255u) / 256u;
        } else if (i == 7u) {
            word = NRC_TOTAL_PARAMS;
        }
        ArgsWr[i] = word;
    }
}

// Pass 1 (inside `repeat`, indirect via NrcArgs[0..12]): forward + exact backprop into NrcGrad.
// Uniform control flow guarantees workgroupBarrier() and subgroupAdd() remain valid on all GPUs.
@compute @workgroup_size(256)
fn nrc_grad(@builtin(global_invocation_id) gid: vec3u, @builtin(local_invocation_id) lid: vec3u) {
    let count = ArgsRd[3u];
    let is_active = gid.x < count;
    var sample_loss = 0.0;

    if (is_active) {
        let s = QueueRd[gid.x];
        // Tiny sub-pixel jitter per repeat substep prevents hash-grid overfitting while staying deterministic.
        let jseed = gid.x * 73u + step_u.iter * 997u + 13u;
        let jit = vec2f(nrc_rand_sym(jseed), nrc_rand_sym(jseed + 1u)) * 0.0015;
        let uv = clamp(vec2f(s.px, s.py) + jit, vec2f(0.0), vec2f(0.99999));
        let tgt = vec3f(s.tr, s.tg, s.tb);
        let weight = clamp(s.w, 0.0, 2.0);

        let x = nrc_encode_input(uv);
        var z1: array<f32, 16>;
        var h1: array<f32, 16>;
        for (var j = 0u; j < NRC_H; j++) {
            var acc = MlpRd[NRC_B1 + j];
            let row = NRC_W1 + j * NRC_IN;
            for (var i = 0u; i < NRC_IN; i++) {
                acc += MlpRd[row + i] * ops::nrc_act_quant(x[i]);
            }
            z1[j] = acc;
            h1[j] = ops::nrc_act_quant(nrc_leaky(acc));
        }

        var z2: array<f32, 16>;
        var h2: array<f32, 16>;
        for (var k = 0u; k < NRC_H; k++) {
            var acc = MlpRd[NRC_B2 + k];
            let row = NRC_W2 + k * NRC_H;
            for (var j = 0u; j < NRC_H; j++) {
                acc += MlpRd[row + j] * h1[j];
            }
            z2[k] = acc;
            h2[k] = ops::nrc_act_quant(nrc_leaky(acc));
        }

        var z3 = vec3f(0.0);
        var pred = vec3f(0.0);
        for (var c = 0u; c < NRC_OUT; c++) {
            var acc = MlpRd[NRC_B3 + c];
            let row = NRC_W3 + c * NRC_H;
            for (var k = 0u; k < NRC_H; k++) {
                acc += MlpRd[row + k] * h2[k];
            }
            z3[c] = acc;
            pred[c] = nrc_pos_act(acc);
        }

        // Shifted log-radiance loss with stop-gradient perceptual weight (no shadow dead-zone).
        let tgt_pos = max(tgt, vec3f(0.0));
        let log_pred = clamp(z3, vec3f(NRC_LOG_MIN), vec3f(NRC_LOG_MAX));
        let log_tgt = log(tgt_pos + vec3f(NRC_LOG_EPS));
        let ref_l = 0.5 * (pred + tgt_pos);
        let j_log = clamp(ref_l / (ref_l + vec3f(0.06)), vec3f(0.18), vec3f(1.2));
        let log_err = clamp((log_pred - log_tgt) * j_log, vec3f(-3.0), vec3f(3.0)) * weight;
        sample_loss = clamp(dot(log_err, log_err) * (1.0 / 3.0), 0.0, 16.0);
        let d_z3_raw = clamp(log_err * j_log * (1.0 / 3.0), vec3f(-2.0), vec3f(2.0));
        var d_z3 = vec3f(0.0);
        for (var c = 0u; c < NRC_OUT; c++) {
            let in_bounds = z3[c] >= NRC_LOG_MIN && z3[c] <= NRC_LOG_MAX;
            d_z3[c] = select(0.0, d_z3_raw[c], in_bounds);
        }

        // Layer 3 gradients & backprop to h2.
        var d_h2: array<f32, 16>;
        for (var k = 0u; k < NRC_H; k++) {
            d_h2[k] = 0.0;
        }
        for (var c = 0u; c < NRC_OUT; c++) {
            let dz = d_z3[c];
            ops::nrc_grad_add(NRC_HASH_PARAMS + NRC_B3 + c, dz);
            let row = NRC_W3 + c * NRC_H;
            for (var k = 0u; k < NRC_H; k++) {
                ops::nrc_grad_add(NRC_HASH_PARAMS + row + k, dz * h2[k]);
                d_h2[k] += MlpRd[row + k] * dz;
            }
        }

        // Layer 2 gradients & backprop to h1.
        var d_h1: array<f32, 16>;
        for (var j = 0u; j < NRC_H; j++) {
            d_h1[j] = 0.0;
        }
        for (var k = 0u; k < NRC_H; k++) {
            let dz = d_h2[k] * select(NRC_LEAK, 1.0, z2[k] > 0.0);
            ops::nrc_grad_add(NRC_HASH_PARAMS + NRC_B2 + k, dz);
            let row = NRC_W2 + k * NRC_H;
            for (var j = 0u; j < NRC_H; j++) {
                ops::nrc_grad_add(NRC_HASH_PARAMS + row + j, dz * h1[j]);
                d_h1[j] += MlpRd[row + j] * dz;
            }
        }

        // Layer 1 gradients & backprop to hash features x[0..8].
        var d_x: array<f32, 8>;
        for (var i = 0u; i < 8u; i++) {
            d_x[i] = 0.0;
        }
        for (var j = 0u; j < NRC_H; j++) {
            let dz = d_h1[j] * select(NRC_LEAK, 1.0, z1[j] > 0.0);
            ops::nrc_grad_add(NRC_HASH_PARAMS + NRC_B1 + j, dz);
            let row = NRC_W1 + j * NRC_IN;
            for (var i = 0u; i < NRC_IN; i++) {
                ops::nrc_grad_add(NRC_HASH_PARAMS + row + i, dz * x[i]);
                if (i < 8u) {
                    d_x[i] += MlpRd[row + i] * dz;
                }
            }
        }

        // Bilinear scatter back to multi-resolution hash grid entries.
        for (var lvl = 0u; lvl < NRC_LEVELS; lvl++) {
            let res = f32(4u << lvl);
            let p = uv * res;
            let ix = u32(floor(p.x));
            let iy = u32(floor(p.y));
            let fx = fract(p.x);
            let fy = fract(p.y);
            let g0 = d_x[lvl * 2u];
            let g1 = d_x[lvl * 2u + 1u];
            for (var dy = 0u; dy < 2u; dy++) {
                let wy = select(1.0 - fy, fy, dy == 1u);
                for (var dx = 0u; dx < 2u; dx++) {
                    let wx = select(1.0 - fx, fx, dx == 1u);
                    let bw = wx * wy;
                    let base = nrc_hash_idx(lvl, ix + dx, iy + dy);
                    ops::nrc_grad_add(base, bw * g0);
                    ops::nrc_grad_add(base + 1u, bw * g1);
                }
            }
        }
    }

    let wg_sum = ops::nrc_loss_reduce(sample_loss, lid.x);
    if (lid.x == 0u) {
        ops::nrc_loss_add(wg_sum);
    }
}

// Pass 2 (inside `repeat`, indirect via NrcArgs[16..28]): AdamW update & zero NrcGrad.
@compute @workgroup_size(256)
fn nrc_adam(@builtin(global_invocation_id) gid: vec3u) {
    let i = gid.x;
    if (i >= NRC_TOTAL_PARAMS) { return; }

    let sample_count = max(f32(ArgsRd[3u]), 1.0);
    let raw_g = ops::nrc_grad_take(i) / sample_count;
    let g = clamp(raw_g, -4.0, 4.0);

    let m = 0.9 * MWr[i] + 0.1 * g;
    let v = max(0.0, 0.99 * VWr[i] + 0.01 * g * g);
    MWr[i] = m;
    VWr[i] = v;

    let anneal = mix(1.0, 0.7, step_u.t_norm);
    let is_hash = i < NRC_HASH_PARAMS;
    let lr = select(0.018, 0.045, is_hash) * anneal;
    let step_delta = clamp(lr * m / (sqrt(v) + 1.0e-3), -0.1, 0.1);

    if (is_hash) {
        HashWr[i] = clamp(HashWr[i] - step_delta, -2.0, 2.0);
    } else {
        let mi = i - NRC_HASH_PARAMS;
        if (mi < NRC_MLP_ACTIVE) {
            let wd = select(0.0, 1.0e-4, mi < NRC_B1 || (mi >= NRC_W2 && mi < NRC_B2) || (mi >= NRC_W3 && mi < NRC_B3));
            let w_cur = MlpWr[mi] * (1.0 - lr * wd);
            let b_min = select(-4.0, NRC_LOG_MIN, mi >= NRC_B3 && mi < NRC_MLP_ACTIVE);
            MlpWr[mi] = clamp(w_cur - step_delta, b_min, NRC_LOG_MAX);
        }
    }

    if (i == 0u) {
        let loss_sum = ops::nrc_loss_take();
        let mean_loss = max(0.0, loss_sum / sample_count);
        let prev_step = StatsWr[2u];
        let prev_ema = StatsWr[1u];
        let ema = select(mix(prev_ema, mean_loss, 0.25), mean_loss, prev_step < 0.5);
        StatsWr[0u] = mean_loss;
        StatsWr[1u] = ema;
        StatsWr[2u] = prev_step + 1.0;
        if (prev_step < 0.5) {
            StatsWr[3u] = mean_loss;
        }
        let ring = 4u + (u32(prev_step) % 60u);
        StatsWr[ring] = mean_loss;
    }
}

// Pass 3: evaluate live NRC field and blend against persistent ping-pong NrcHistory[parity] into NrcOut.
@compute @workgroup_size(8, 8)
fn nrc_blend(@builtin(global_invocation_id) gid: vec3u) {
    let dims = textureDimensions(OutWr);
    if (gid.x >= dims.x || gid.y >= dims.y) { return; }
    let px = vec2i(i32(gid.x), i32(gid.y));
    let uv = (vec2f(f32(gid.x), f32(gid.y)) + 0.5) / vec2f(f32(dims.x), f32(dims.y));
    let curr = max(nrc_forward(uv), vec3f(0.0));
    let prev = textureLoad(HistRd, px, 0);
    let alpha = select(0.45, 1.0, prev.a < 0.5 || StatsRd[2u] < 1.5);
    let blended = mix(max(prev.rgb, vec3f(0.0)), curr, alpha);
    textureStore(OutWr, px, vec4f(blended, 1.0));
}

// Pass 4: write blended NrcOut into NrcHistory[parity ^ 1] and flip ping-pong parity.
@compute @workgroup_size(8, 8)
fn nrc_store(@builtin(global_invocation_id) gid: vec3u) {
    let dims = textureDimensions(HistWr);
    if (gid.x >= dims.x || gid.y >= dims.y) { return; }
    let px = vec2i(i32(gid.x), i32(gid.y));
    let val = textureLoad(OutRd, px, 0);
    textureStore(HistWr, px, val);
}
