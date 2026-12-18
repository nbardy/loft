// ring: every resonance of the scene, stepped once per sample for one tick.
//
// A mode is one complex amplitude z. Each sample z <- r e^{i theta} z + x e^{i theta},
// and the mode is heard as Im z. That is the exact one-sample map of a damped
// oscillator, and a unit impulse x rings it at amplitude 1. In f32 it keeps
// the pole angle of a 40 Hz mode, which the two-pole recurrence does not.
//
// Per sample, mode i takes
//   x = sum over places j of hear(i, j) * (Push[j].x + what all modes radiated at j one sample ago)
//     + hiss(i) * (sum of Push[j].y over the places it hears) * its own Gaussian noise
// and is retuned by the sum of Push[j].z over the places it hears (theta * (1 + z)).
// An AUDIO_KIND_IMPACT event of impulse J at position p adds
//   J * shape(i, PLACES, p) * contact(f_i, duration).
// Each mode then adds shape(i, j) * Im z to Heard[j].
//
// Holes: MODE(i) -> [Hz, T60 s, hiss, 0], PLACE(j) -> [x, y, z, w],
// SHAPE(i, j, p), HEAR(i, j, p), MODES, PLACES (at most 32), BLOCK, RATE, HZ.
{{BUS}}
{{NOISE}}

const N: u32 = {{BLOCK}}u;
const M: u32 = {{MODES}}u;
const P: u32 = {{PLACES}}u;
const MP: u32 = M * P;
const RATE: f32 = f32({{RATE}});
const STRIKES: u32 = 64u;

@group(1) @binding(0) var<storage, read> AudioEvents: array<AudioEvent>;
@group(1) @binding(1) var<storage, read> AudioBusMeta: array<u32>;
// Rows 0..M: (bits of Re z, bits of Im z, noise state, 0). Rows M..M+P: bits of
// what was heard at each place on the last sample. Row M+P: (event cursor,
// strikes dropped because more than 64 fell in one tick, 0, 0).
@group(2) @binding(0) var<storage, read_write> Ring: array<vec4u>;
@group(2) @binding(1) var<storage, read_write> Push: array<vec4f>;
@group(2) @binding(2) var<storage, read_write> Heard: array<f32>;

var<private> zr: array<f32, M>;
var<private> zi: array<f32, M>;
var<private> rng: array<u32, M>;
var<private> hz: array<f32, M>;
var<private> theta: array<f32, M>;
var<private> cth: array<f32, M>;
var<private> sth: array<f32, M>;
var<private> rad: array<f32, M>;
var<private> hiss: array<f32, M>;
var<private> wshape: array<f32, MP>;
var<private> whear: array<f32, MP>;
var<private> mshape: array<u32, M>;
var<private> mhear: array<u32, M>;
var<private> push: array<vec4f, P>;
var<private> was: array<f32, P>;
var<private> now: array<f32, P>;
var<private> hit_at: array<i32, STRIKES>;
var<private> hit: array<vec4f, STRIKES>;   // position, impulse
var<private> hit_time: array<f32, STRIKES>;

// Spectrum of a half-sine contact of duration T, 1 at 0 Hz.
fn snd_contact(f: f32, T: f32) -> f32 {
    let x = 2.0 * f * T;
    if abs(1.0 - x) < 1e-6 { return 0.7853982; }
    return abs(cos(3.1415927 * f * T) / (1.0 - x * x));
}

@compute @workgroup_size(1)
fn ring() {
    let first = i32(round(frame.eye.w * f32({{HZ}}))) * i32(N);
    for (var i = 0u; i < M; i++) {
        let row = {{MODE}}(i);
        let state = Ring[i];
        hz[i] = row.x;
        theta[i] = 6.2831855 * row.x / RATE;
        cth[i] = cos(theta[i]);
        sth[i] = sin(theta[i]);
        rad[i] = exp(-6.9077553 / (max(row.y, 1e-4) * RATE));
        hiss[i] = row.z;
        zr[i] = bitcast<f32>(state.x);
        zi[i] = bitcast<f32>(state.y);
        rng[i] = select(state.z, snd_hash2(i, 0x91u) | 1u, state.z == 0u);
        var out = 0u;
        var in = 0u;
        for (var j = 0u; j < P; j++) {
            let at = {{PLACE}}(j).xyz;
            let a = {{SHAPE}}(i, j, at);
            let b = {{HEAR}}(i, j, at);
            wshape[i * P + j] = a;
            whear[i * P + j] = b;
            if a != 0.0 { out |= 1u << j; }
            if b != 0.0 { in |= 1u << j; }
        }
        mshape[i] = out;
        mhear[i] = in;
    }
    for (var j = 0u; j < P; j++) { was[j] = bitcast<f32>(Ring[M + j].x); }

    // Take this tick's strikes from the log. Rows are in tick order, so stop
    // at the first one that belongs to a later tick.
    let head = Ring[M + P];
    let cap = arrayLength(&AudioEvents);
    let end = AudioBusMeta[0];
    var cursor = head.x;
    var dropped = head.y;
    var hits = 0u;
    for (var guard = 0u; guard < cap && cursor != end; guard++) {
        let e = AudioEvents[cursor];
        let at = i32(round(e.pos_time.w * RATE)) - first;
        if at >= i32(N) { break; }
        cursor = (cursor + 1u) % cap;
        if (e.meta_u.y & 0xffu) != AUDIO_KIND_IMPACT { continue; }
        if hits == STRIKES { dropped++; continue; }
        hit_at[hits] = max(at, 0);
        hit[hits] = vec4f(e.pos_time.xyz, e.vel_energy.w);
        hit_time[hits] = e.aux.x;
        hits++;
    }

    for (var s = 0u; s < N; s++) {
        for (var j = 0u; j < P; j++) {
            push[j] = Push[j * N + s];
            Push[j * N + s] = vec4f(0.0);
            now[j] = 0.0;
        }
        for (var m = 0u; m < M; m++) {
            var x = 0.0;
            var rough = 0.0;
            var pitch = 0.0;
            var bits = mhear[m];
            while bits != 0u {
                let j = firstTrailingBit(bits);
                bits &= bits - 1u;
                x += whear[m * P + j] * (push[j].x + was[j]);
                rough += push[j].y;
                pitch += push[j].z;
            }
            var c = cth[m];
            var sn = sth[m];
            if pitch != 0.0 {
                // A retuned mode keeps its stiffness: the same push moves it
                // less as its frequency rises.
                let t = theta[m] * (1.0 + pitch);
                c = cos(t);
                sn = sin(t);
                x /= 1.0 + pitch;
            }
            if hiss[m] != 0.0 && rough != 0.0 {
                var state = rng[m];
                x += hiss[m] * rough * snd_gauss(&state);
                rng[m] = state;
            }
            let a = zr[m];
            let b = zi[m];
            zr[m] = rad[m] * (c * a - sn * b) + x * c;
            zi[m] = rad[m] * (sn * a + c * b) + x * sn;
        }
        for (var h = 0u; h < hits; h++) {
            if hit_at[h] != i32(s) { continue; }
            for (var m = 0u; m < M; m++) {
                let w = hit[h].w * {{SHAPE}}(m, P, hit[h].xyz);
                if w == 0.0 { continue; }
                let k = w * snd_contact(hz[m], hit_time[h]);
                zr[m] += k * cth[m];
                zi[m] += k * sth[m];
            }
        }
        for (var m = 0u; m < M; m++) {
            var bits = mshape[m];
            while bits != 0u {
                let j = firstTrailingBit(bits);
                bits &= bits - 1u;
                now[j] += wshape[m * P + j] * zi[m];
            }
        }
        for (var j = 0u; j < P; j++) {
            Heard[j * N + s] += now[j];
            was[j] = now[j];
        }
    }

    for (var i = 0u; i < M; i++) { Ring[i] = vec4u(bitcast<u32>(zr[i]), bitcast<u32>(zi[i]), rng[i], 0u); }
    for (var j = 0u; j < P; j++) { Ring[M + j] = vec4u(bitcast<u32>(was[j]), 0u, 0u, 0u); }
    Ring[M + P] = vec4u(cursor, dropped, 0u, 0u);
}
