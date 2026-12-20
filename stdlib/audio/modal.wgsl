// ring: the resonances of a scene, each stepped through one tick on its own GPU thread.
//
// A mode is one complex amplitude z. Each sample z <- r e^{i theta} z + x e^{i theta},
// and the mode is heard as Im z: the exact one-sample map of a damped
// oscillator, which keeps the pole angle of a 40 Hz mode in f32.
//
// advance (one thread per mode of this pass's stage). Per sample:
//   x = (1 - r^2) * sum over places j of hear(i, j) * (Push[j].x + Heard[j])
//     + sqrt(1 - r^2) * hiss(i) * (sum of Push[j].y over the places it hears) * its own Gaussian noise
// so a steady push at the mode's frequency comes out near the push's own
// level, and turbulence of rms 1 comes out at rms 0.7, whatever the decay
// time. The mode is retuned by the sum of Push[j].z over the places it hears
// (theta * (1 + z)). Heard is this tick's block as earlier passes left it, so
// a mode hears sources and earlier stages on the same sample. An
// AUDIO_KIND_IMPACT event of impulse J at position p this tick adds
//   J * shape(i, PLACES, p) * contact(f_i, duration)
// at its sample: a unit impulse rings a mode at amplitude 1.
// gather (one thread per place and sample): Heard[j] += sum over the stage's
// modes of shape(i, j) * Im z.
//
// Holes: MODE(i) -> [Hz, T60 s, hiss, 0] (Hz <= 0: the mode is absent), PLACE(j) -> [x, y, z, w],
// SHAPE(i, j, p), HEAR(i, j, p), MODES, SECOND, THIRD, STAGE (1 to 3), PLACES (at most 32),
// BLOCK, RATE, HZ.
{{BUS}}
{{NOISE}}

const N: u32 = {{BLOCK}}u;
const M: u32 = {{MODES}}u;
const SECOND: u32 = {{SECOND}}u;    // modes in the second stage
const THIRD: u32 = {{THIRD}}u;      // modes in the third stage, the last ones
const STAGE: u32 = {{STAGE}}u;
// This pass's stage: modes [first_mode(), last_mode()).
fn first_mode() -> u32 {
    if STAGE == 1u { return 0u; }
    if STAGE == 2u { return M - THIRD - SECOND; }
    return M - THIRD;
}
fn last_mode() -> u32 {
    if STAGE == 1u { return M - THIRD - SECOND; }
    if STAGE == 2u { return M - THIRD; }
    return M;
}
const P: u32 = {{PLACES}}u;
const RATE: f32 = f32({{RATE}});
const STRIKES: u32 = 64u;

@group(1) @binding(0) var<storage, read> AudioEvents: array<AudioEvent>;
@group(1) @binding(1) var<storage, read> AudioBusMeta: array<u32>;
@group(1) @binding(2) var<storage, read> Push: array<vec4f>;
// Per mode: (bits of Re z, bits of Im z, noise state, strikes dropped because
// more than 64 reached this mode in one tick).
@group(2) @binding(0) var<storage, read_write> Ring: array<vec4u>;
@group(2) @binding(1) var<storage, read_write> Heard: array<f32>;
@group(2) @binding(2) var<storage, read_write> Tone: array<f32>;    // mode, sample
@group(2) @binding(3) var<storage, read_write> Reach: array<f32>;   // mode, place

// Spectrum of a half-sine contact of duration T, 1 at 0 Hz.
fn snd_contact(f: f32, T: f32) -> f32 {
    let x = 2.0 * f * T;
    if abs(1.0 - x) < 1e-6 { return 0.7853982; }
    return abs(cos(3.1415927 * f * T) / (1.0 - x * x));
}

@compute @workgroup_size(64)
fn advance(@builtin(global_invocation_id) gid: vec3u) {
    let i = gid.x;
    if i < first_mode() || i >= last_mode() { return; }
    let first = i32(round(frame.eye.w * f32({{HZ}}))) * i32(N);
    let row = {{MODE}}(i);
    if row.x <= 0.0 {
        // An absent mode: nothing hears it, and it costs one thread a few writes.
        for (var j = 0u; j < P; j++) { Reach[i * P + j] = 0.0; }
        return;
    }
    let theta = 6.2831855 * row.x / RATE;
    let c0 = cos(theta);
    let s0 = sin(theta);
    let rad = exp(-6.9077553 / (max(row.y, 1e-4) * RATE));
    let drive = 1.0 - rad * rad;
    let hiss = row.z * sqrt(drive);
    let state = Ring[i];
    var zr = bitcast<f32>(state.x);
    var zi = bitcast<f32>(state.y);
    var rng = select(state.z, snd_hash2(i, 0x91u) | 1u, state.z == 0u);
    var dropped = state.w;

    var hears: array<f32, P>;
    var heard_from = 0u;
    for (var j = 0u; j < P; j++) {
        let at = {{PLACE}}(j).xyz;
        Reach[i * P + j] = {{SHAPE}}(i, j, at);
        hears[j] = {{HEAR}}(i, j, at);
        if hears[j] != 0.0 { heard_from |= 1u << j; }
    }

    // This tick's strikes, newest first. Rows are in tick order: stop at the
    // first one from an earlier tick or at a row never written.
    var hit_at: array<i32, STRIKES>;
    var hit: array<f32, STRIKES>;
    var hits = 0u;
    let cap = arrayLength(&AudioEvents);
    let end = AudioBusMeta[0];
    for (var back = 1u; back <= cap; back++) {
        let e = AudioEvents[(end + cap - back) % cap];
        let kind = e.meta_u.y & 0xffu;
        let at = i32(round(e.pos_time.w * RATE)) - first;
        if kind == AUDIO_KIND_NONE || at < 0 { break; }
        if at >= i32(N) || kind != AUDIO_KIND_IMPACT { continue; }
        let w = e.vel_energy.w * {{SHAPE}}(i, P, e.pos_time.xyz);
        if w == 0.0 { continue; }
        if hits == STRIKES { dropped++; continue; }
        hit_at[hits] = at;
        hit[hits] = w * snd_contact(row.x, e.aux.x);
        hits++;
    }

    for (var s = 0u; s < N; s++) {
        var x = 0.0;
        var rough = 0.0;
        var pitch = 0.0;
        var bits = heard_from;
        while bits != 0u {
            let j = firstTrailingBit(bits);
            bits &= bits - 1u;
            let push = Push[j * N + s];
            x += hears[j] * (push.x + Heard[j * N + s]);
            rough += push.y;
            pitch += push.z;
        }
        x *= drive;
        var c = c0;
        var sn = s0;
        if pitch != 0.0 {
            // A retuned mode keeps its stiffness: the same push moves it
            // less as its frequency rises.
            let t = theta * (1.0 + pitch);
            c = cos(t);
            sn = sin(t);
            x /= 1.0 + pitch;
        }
        if hiss != 0.0 && rough != 0.0 { x += hiss * rough * snd_gauss(&rng); }
        let a = zr;
        zr = rad * (c * a - sn * zi) + x * c;
        zi = rad * (sn * a + c * zi) + x * sn;
        for (var h = 0u; h < hits; h++) {
            if hit_at[h] == i32(s) { zr += hit[h] * c0; zi += hit[h] * s0; }
        }
        Tone[i * N + s] = zi;
    }
    Ring[i] = vec4u(bitcast<u32>(zr), bitcast<u32>(zi), rng, dropped);
}

@compute @workgroup_size(64)
fn gather(@builtin(global_invocation_id) gid: vec3u) {
    let j = gid.x / N;
    let s = gid.x % N;
    if j >= P { return; }
    var sum = 0.0;
    for (var i = first_mode(); i < last_mode(); i++) {
        let w = Reach[i * P + j];
        if w != 0.0 { sum += w * Tone[i * N + s]; }
    }
    Heard[j * N + s] += sum;
}
