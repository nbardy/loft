// Seeded noise for sound sources. Every function is integer-exact with the
// film's JavaScript (scenes/serenity_studies/sound/engines/common.js), so a
// source ported from it draws the same numbers.

// One step of the FNV-style mix behind snd_hash2 and snd_hash3.
fn snd_mix(h: u32, v: u32) -> u32 {
    var x = (h ^ v) * 0x01000193u;
    x ^= x >> 15u;
    x *= 0x2c1b3c6du;
    return x ^ (x >> 12u);
}
fn snd_hash2(a: u32, b: u32) -> u32 { return snd_mix(snd_mix(0x811c9dc5u, a), b); }
fn snd_hash3(a: u32, b: u32, c: u32) -> u32 { return snd_mix(snd_hash2(a, b), c); }

// Xorshift32 uniform stream in [0, 1). A zero state is replaced by one.
fn snd_uniform(state: ptr<function, u32>) -> f32 {
    var s = *state;
    if s == 0u { s = 1u; }
    s ^= s << 13u;
    s ^= s >> 17u;
    s ^= s << 5u;
    *state = s;
    // f32(s) can round up to 2^32. Keep the result below one so 1 - u is positive.
    return min(f32(s) * 2.3283064e-10, 0.99999994);
}
// Unit-variance Gaussian (Box-Muller, two draws per value).
fn snd_gauss(state: ptr<function, u32>) -> f32 {
    let a = snd_uniform(state);
    let b = snd_uniform(state);
    return sqrt(-2.0 * log(1.0 - a)) * cos(6.2831855 * b);
}

// Band noise: a linear congruential source through two low-pass poles at
// `high` and one high-pass at `low`, at unit-order level. Keep one SndBand
// per source in your state table.
struct SndBand { seed: u32, top: f32, body: f32, bass: f32 }
fn snd_band(b: ptr<function, SndBand>, low_hz: f32, high_hz: f32, rate: f32) -> f32 {
    let lo = 1.0 - exp(-6.2831855 * low_hz / rate);
    let hi = 1.0 - exp(-6.2831855 * high_hz / rate);
    (*b).seed = (*b).seed * 1664525u + 1013904223u;
    (*b).top += hi * (f32((*b).seed) / 2147483648.0 - 1.0 - (*b).top);
    (*b).body += hi * ((*b).top - (*b).body);
    (*b).bass += lo * ((*b).body - (*b).bass);
    return ((*b).body - (*b).bass) * sqrt(12.0 / hi);
}
