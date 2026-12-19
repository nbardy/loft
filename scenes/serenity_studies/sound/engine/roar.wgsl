// FIVE ROARS (19 Dec 2026; design_docs/roar_sources.md). A copy of opening.wgsl. `roar` 0 is the opening's own low layer (every
// line of it kept, and bit-identical to opening on the same settings); 1 to 5 replace the band noise (`deep`), the wall's gust and
// the two jet edges by one source law each, in `fire_slot` below. The pulse (the hit), the throat, the wheel, the strikes and
// the vent hiss are the opening's, under every roar.
//
// Rules every law here keeps (the lessons of the tear, friction F44, F45):
//  - a simulation quantity (the swarm's light, pressure, sector lights) is interpolated linearly between ticks and then
//    smoothed by one pole at 60 Hz before it scales or differentiates anything;
//  - nothing pushed into a mode or heard directly has DC or sub-10 Hz content: it goes through `vent2` (two one-pole
//    high-passes at 10 Hz, the pulse's vent) last. The bloom's slow pressure P only multiplies and gates.
// The opening's scene passes around stdlib::audio::modal::ring, driven by the swarm fork
// (swarm_sound.wgsl), which publishes what a sound needs in physical units.
//
// sources: reads Sprites once per tick and
//   - logs each first glass contact as an impact whose impulse is ember mass x the ember's
//     speed along the glass normal (the swarm measured it), at the instant inside the tick that
//     the swarm found, not a hashed one;
//   - logs each ember that flashed as a heat event (the swarm's own flash energy);
//   - sums the heat release Q = sum of (glow x (1 - escape)) over the embers and its rate dQ/dt:
//     the roar blooms with Q, and the pressure pulse of an ignition is dQ/dt (a monopole),
//     so a wave of embers lighting together is one coherent push, with no hashed volatility,
//     no brightness-crossing list and no 6 ms front of the study's invention.
// throat: the mouth's quadratic loss and choked-flow ceiling on the low layer, and the camera's
// share of the glass at the mount while it is inside.
{{BUS}}
{{NOISE}}

const N: u32 = 500u;
const RATE: f32 = 48000.0;
const CUE_TICKS: i32 = 1248;        // the chamber cue is 13 s
const LAST_EVENT: i32 = 1204;       // no new events after 12.55 s
// ---- Constants this file invents (design_docs/audio_engine_friction.md, Use 1, F29).
const EMBER_KG: f32 = 0.002;        // mass of the ember that strikes the glass, kg
const STRIKE_UNIT: f32 = 0.002;     // N s that rings a mode at amplitude 1 (the push convention)
const HEAT_J: f32 = 1.0;            // J released by a flash energy of 1
const BLOOM_FLOOR: f32 = 15.0;      // the roar is silent until this much light burns together (the study's 15 embers)
const BLOOM_SPAN: f32 = 40.0;       // and reaches the study's full level 40 above that
const PULSE_K: f32 = 0.005;         // s: push per unit of dQ/dt, set so one ember's pulse peaks where the study's did
// The pulse is vented and its tick corners rounded before it pushes (19 Dec 2026, the roar's tear; friction F44, F45).
// VENT_HZ: two first-order high-passes. The bulb opens to the throat, so it holds no static overpressure; a mode of
// `ring` does (a held push leaves a held Im z), and the pulse's sub-10 Hz swell was the largest band of the stem
// (rim-chamber 3.9 to 4.4 s: 56 rms below 20 Hz against 15 for the roar's 20 to 160 Hz). 10 Hz keeps 38 to 48 Hz within
// 0.6 dB. SMOOTH_HZ: one low-pass over the tick-linear rate, so its slope has no corner at each 96 Hz tick edge.
const VENT_HZ: f32 = 10.0;
const SMOOTH_HZ: f32 = 150.0;
// ---- The roars' constants. The physical ones are roar_sources.md's table; the rest are chosen here and set only a level or a
// shape that the dial then scales (the spec's invented numbers are marked). Light is in the swarm's units (an ember at full glow
// is 1); QREF is the light that is one unit of heat release: 40 (the opening's own BLOOM_SPAN), invented, so Qn = light / 40.
const QREF: f32 = 40.0;
const SECTOR_LIGHT: f32 = 22.2;     // a sector's light 1 is the swarm's 0.045 x summed weight saturating: 1 / 0.045
// The share of a push heard directly at the throat mouth (places 7, 8). The spec says "the same signal heard at the throat mouth": 1.
// A first bake used 0.5 (my own guess, written before reading the spec's sentence again): the modes (38 to 113 Hz, Q 4 to 7) then
// carried 90 % of the energy of combustion and the 120 to 400 Hz band 1.7 % (spec: 15 to 25 %). Changed to the spec's 1, not to a
// value fitted to the table; see roar/direct0p5/.
const DIRECT: f32 = 1.0;
const COMB_L: f32 = 0.3;            // m, the burning region (the bulb), spec law 1
const COMB_K: f32 = 0.004;          // push per unit of d(Qn n)/dt: the spec's K1 (gamma - 1) / V folded into one number, level only
const QB: f32 = 4.0;                // the bulb's Q, spec law 2
const FURN_G: f32 = 3.0;            // gain of the furnace's feedback: it grows when 3 Qn m exceeds 1 (spec law 2's G), chosen
const EMAX: f32 = 1.0;              // the oscillator's energy ceiling, in push units
const TAU_BURN: f32 = 0.03;         // s
const SEED_SIGMA: f32 = 0.003;      // the furnace's seed noise per sample (it must have something to grow from), chosen
const FURN_K: f32 = 0.5;            // push per unit of the oscillator's pressure
const PREF: f32 = 2000.0;           // Pa per unit of overpressure, spec table
const JET_D: f32 = 0.178;           // m, the throat
const UREF: f32 = 60.0;             // m/s, where the edge tone is at JET_K
const JET_K: f32 = 0.07;            // push at U = UREF, level only
const TAU_V: f32 = 0.35;            // s, the bloom's leak
const BLOOM_K: f32 = 1.0;           // thump per unit of dP/dt (P in Qn units), chosen
const PI: f32 = 3.14159265;
const ROAR_VENT_HZ: f32 = 15.0;     // revision 2: two first-order high-passes at 15 Hz on every push and direct signal
const CASC_D: f32 = 2.0586;         // 2^(1.25 x 5/6)
const FURN_D: f32 = 0.002;          // furnace: direct sound per unit of d(burn)/dt (burn in Qn units), level only, chosen
const FS_HZ: f32 = 500.0;           // the smallest burning scale's rate: the ember's wake, 0.03 m at 15 m/s
const H_V: f32 = 0.0722;            // 1 / (2 pi) x sqrt(A / (V l)) = 0.4537 / 2 pi: f_H = c x this
// The sources' state, one row (opening.loft `MineRow`, the table `Mine`, 256 bytes): what the previous state looked like, the smoothed
// gas, the wheel, and one band-noise filter per noise source. SndBand's seed starts at 0 and is set on the first tick.
struct Source {
    heat: f32, light: f32, rate: f32, pressure: f32,       // the previous state's
    thrust: f32, warm: f32, bloom: f32, activity: f32,
    wheel: f32, flux: f32, tremor: f32, started: u32,
    deep: SndBand, jet_a: SndBand, jet_b: SndBand, wall: SndBand, sub: SndBand, valve: SndBand,
    vent: array<SndBand, 6>,                               // one per glass place
    pulse_smooth: f32, vent_slow: f32, vent_slower: f32, spare: f32,   // the pulse's low-pass and its two vent poles
    // The roars' (roar.loft MineRow x00 to x54): the swarm's light and pressure as the previous state had them (own copies, so the
    // opening's `light`, `pressure` keep their meaning) and as smoothed at 60 Hz; two source slots (a roar and `roar_b`); the whirl's
    // eight sector sources. 284 words.
    qs: f32, xs: f32, lp: f32, xp: f32,
    slot: array<Roar, 2>,
    cell: array<Cell, 8>,
}
// One roar's state: four noise generators and sixteen scalars, used differently by each law (see its function).
struct Roar { n: array<SndBand, 4>, f: array<f32, 16>, sh: array<f32, 8> }
// One of the whirl's eight sector sources: its noise, the previous derivative input, its smoothed light, the sector value the
// previous state had, two vent poles and the direct path's low-pass.
struct Cell { n: SndBand, d: f32, q: f32, prev: f32, va: f32, vb: f32, sh: array<f32, 8> }

struct ChamberState {
    draw: vec4u,
    tick: u32, births: u32, alignment: f32, light: f32,
    opening: f32, heat: f32, thrust: f32, pressure: f32,
    sectors: array<f32, 8>, spill: vec4f,
    charge: f32, supplied: f32, hinge: f32, hingeSpeed: f32,
    seed: u32, cursor: u32, power: f32, valve: f32,
    driver: f32, fire: u32, relayBias: vec2f, rings: vec4f,
}
// sound = (contact speed m/s, contact fraction of the tick, d(light)/dt 1/s, flash energy)
struct Sprite { posGlow: vec4f, velocityEscape: vec4f, clock: vec4f, strike: vec4f, sound: vec4f }

@group(1) @binding(0) var<storage, read> Vessel: array<ChamberState>;
@group(1) @binding(1) var<storage, read> Sprites: array<Sprite>;
@group(1) @binding(2) var<storage, read> CameraTrack: array<CameraTrackRow>;
@group(2) @binding(0) var<storage, read_write> AudioEvents: array<AudioEvent>;
@group(2) @binding(1) var<storage, read_write> AudioBusMeta: array<u32>;
@group(2) @binding(2) var<storage, read_write> Mine: array<Source>;
@group(2) @binding(3) var<storage, read_write> Push: array<vec4f>;
@group(2) @binding(4) var<storage, read_write> Heard: array<f32>;
@group(2) @binding(5) var<storage, read_write> Tap: array<f32>;

// ---- The roars -------------------------------------------------------------------------------------------------------------
// What every law is given per sample: u the place in the tick, qn the smoothed heat release over QREF, xs the smoothed overpressure
// (0 to 1), warm the 0.5 s heat, fh the bulb's resonance in Hz, rho the gas density.
struct Env { u: f32, qn: f32, xs: f32, warm: f32, fh: f32, rho: f32 }

fn lowpass(state: ptr<function, f32>, x: f32, hz: f32) -> f32 {
    *state += (1.0 - exp(-6.2831855 * hz / RATE)) * (x - *state);
    return *state;
}
// The vent: x - lowpass(x), twice, at `hz`. The pulse's is VENT_HZ (10, F44); revision 2 vents every roar's pushes and direct
// signals at ROAR_VENT_HZ (15), except the jet roar's own, which stays at 10 so that roar 3 is unchanged from revision 1.
fn vent2(a: ptr<function, f32>, b: ptr<function, f32>, x: f32, hz: f32) -> f32 {
    let once = x - lowpass(a, x, hz);
    return once - lowpass(b, once, hz);
}
// Heat release's turbulence (revision 2, law 1): unit noise whose amplitude falls as f^(-5/6) (power f^(-5/3), the inertial cascade)
// from the large-eddy rate fl up to the smallest burning scale fs, two poles above fs, one zero at 15 Hz. The cascade is four
// first-order shelves (pole at fl x 2^(1.25 k), zero d times higher, d = 2^(1.25 x 5/6) so the mean slope over four steps is
// 5.0 dB per octave). A shelf is y = (x + (d - 1) lowpass(x)) / d. The factor 6 brings its rms to the order of 1.
fn cascade(seed: ptr<function, u32>, sh: ptr<function, array<f32, 8>>, fl: f32, fs: f32) -> f32 {
    var x = (snd_uniform(seed) - 0.5) * 3.4641016;
    for (var k = 0u; k < 4u; k++) {
        let lp = lowpass(&(*sh)[k], x, fl * pow(2.3784142, f32(k)));
        x = (x + (CASC_D - 1.0) * lp) / CASC_D;
    }
    x = lowpass(&(*sh)[4], x, fs);
    x = lowpass(&(*sh)[5], x, fs);
    x = x - lowpass(&(*sh)[6], x, ROAR_VENT_HZ);
    return 6.0 * x;
}
fn add_push(s: u32, bulb: f32, mount: f32) {
    Push[s] += vec4f(bulb, 0.0, 0.0, 0.0);
    Push[N + s] += vec4f(mount, 0.0, 0.0, 0.0);
}

// 1. Combustion (revision 2): unsteady heat release in the bulb. n is the cascade (see `cascade`: f^(-5/6) from f_L = u / l to 500 Hz),
// the fluctuating heat release is Qbar n, and the monopole pressure is its derivative, so the spectrum rises gently to 500 Hz.
// Pushed on the bulb's air and the mount, and heard at the throat mouth (the jet edges) at the level of the push.
fn comb(r: ptr<function, Roar>, e: Env, g: f32, s: u32) {
    let fc = 6.0 * (1.16 + e.xs) / COMB_L;
    let qn = e.qn * cascade(&(*r).n[0].seed, &(*r).sh, fc, FS_HZ);
    let d = (qn - (*r).f[0]) * RATE;
    (*r).f[0] = qn;
    let push = vent2(&(*r).f[1], &(*r).f[2], g * COMB_K * d, ROAR_VENT_HZ);
    add_push(s, push, push);
    Heard[7u * N + s] += 0.5 * push;
    Heard[8u * N + s] += 0.5 * push;
}

// 2. Furnace: the bulb breathing. z is the bulb pressure's complex amplitude at f_H, m the share of unburnt mixture. The spec's
// p + 0.35 p |p| is odd, so it makes 3 f_H but no 2 f_H; the shaped pressure here is p + 0.35 (p^2 - its mean), pushed on the
// mount only. Revision 2: what is HEARD at the throat is the burst of heat release, once per cycle near the pressure peak:
// burn = Qn m (|z|^2 / E_max) max(0, sin(phase z))^6, direct = K d(burn)/dt smoothed at 600 Hz, on both jet edges.
fn furnace(r: ptr<function, Roar>, e: Env, g: f32, s: u32) {
    let re = (*r).f[0];
    let im = (*r).f[1];
    let m = (*r).f[2];
    let en = re * re + im * im;
    // The spec's growth is pi f_H / Q_b (G Qn m - 1) (1 - |z|^2 / E_max). When the mixture burns (m falls, G Qn m < 1) while |z|^2 is
    // still over E_max the two negative factors multiply to a POSITIVE rate: the oscillator runs away (the first bake: non-finite
    // samples). The saturation belongs on the gain, not on the damping: rate = pi f_H / Q_b (G Qn m (1 - |z|^2 / E_max) - 1).
    let a = PI * e.fh / QB * (FURN_G * e.qn * m * (1.0 - en / EMAX) - 1.0);
    let th = 6.2831855 * e.fh / RATE;
    let c = cos(th);
    let sn = sin(th);
    let dec = exp(a / RATE);
    let nr = SEED_SIGMA * snd_gauss(&(*r).n[0].seed);
    let ni = SEED_SIGMA * snd_gauss(&(*r).n[0].seed);
    (*r).f[0] = dec * (c * re - sn * im) + nr;
    (*r).f[1] = dec * (sn * re + c * im) + ni;
    let tau_fill = 0.08 + 0.4 * e.warm;
    (*r).f[2] = clamp(m + ((1.0 - m) / tau_fill - m * en / (EMAX * TAU_BURN)) / RATE, 0.0, 1.0);
    let p = (*r).f[1] / sqrt(EMAX);
    let sq = vent2(&(*r).f[3], &(*r).f[4], p * p, ROAR_VENT_HZ);
    let push = vent2(&(*r).f[5], &(*r).f[6], g * FURN_K * (p + 0.35 * sq), ROAR_VENT_HZ);
    let en2 = (*r).f[0] * (*r).f[0] + (*r).f[1] * (*r).f[1];
    let burst = pow(max(0.0, (*r).f[1] / max(sqrt(en2), 1e-9)), 6.0);
    let burn = e.qn * (*r).f[2] * (en2 / EMAX) * burst;
    let db = (burn - (*r).f[7]) * RATE;
    (*r).f[7] = burn;
    let heard = vent2(&(*r).f[9], &(*r).f[10], g * FURN_D * lowpass(&(*r).f[8], db, 600.0), ROAR_VENT_HZ);
    add_push(s, 0.0, push);
    Heard[7u * N + s] += 0.5 * heard;
    Heard[8u * N + s] += 0.5 * heard;
}

// 3. Jet: turbulent mixing noise of hot gas through the throat. The peak moves with the exit speed (Strouhal 0.25), the level goes
// as U^3, `tear` adds intermittent large eddies and steepened fronts. One edge's signal; the two edges (places 7, 8) have independent noise.
fn jet_edge(r: ptr<function, Roar>, w: u32, fp: f32, amp: f32, ub: f32, tear: f32, vent_hz: f32) -> f32 {
    let x = (snd_uniform(&(*r).n[w].seed) - 0.5) * 3.4641016;       // unit-variance white noise
    let q = 0.9;
    let gg = tan(PI * fp / RATE);
    let a1 = 1.0 / (1.0 + gg * (gg + 1.0 / q));
    let a2 = gg * a1;
    let a3 = gg * a2;
    let i1 = (*r).f[2u * w];
    let i2 = (*r).f[2u * w + 1u];
    let v3 = x - i2;
    let v1 = a1 * i1 + a2 * v3;
    let v2 = i2 + a2 * i1 + a3 * v3;
    (*r).f[2u * w] = 2.0 * v1 - i1;
    (*r).f[2u * w + 1u] = 2.0 * v2 - i2;
    // v1 / q is the band-pass with unit gain at fp; white noise through it has variance pi fp / (q RATE): scale it back to 1.
    let s = (v1 / q) * sqrt(q * RATE / (PI * fp));
    let b = snd_band(&(*r).n[2u + w], 1.0, max(ub, 2.0), RATE);
    let raw = amp * (1.0 + tear * b * b) * (s + tear * 0.5 * s * abs(s));
    return vent2(&(*r).f[4u + 2u * w], &(*r).f[5u + 2u * w], raw, vent_hz);
}
// `drive` is the overpressure that sets the exit speed (U = sqrt(2 PREF drive / rho)): the jet roar's own is xs + 0.3 Qn; the bloom's is its P.
fn jet_core(r: ptr<function, Roar>, drive: f32, rho: f32, g: f32, tear: f32, s: u32, vent_hz: f32) {
    let u = sqrt(2.0 * PREF * max(drive, 0.0) / rho);
    let fp = clamp(0.25 * u / JET_D, 8.0, 600.0);
    let amp = g * JET_K * pow(u / UREF, 3.0);
    let ub = 0.05 * u / JET_D;
    let ja = jet_edge(r, 0u, fp, amp, ub, tear, vent_hz);
    let jb = jet_edge(r, 1u, fp, amp, ub, tear, vent_hz);
    Heard[7u * N + s] += ja;
    Heard[8u * N + s] += jb;
    // a tenth of it leans on the wall and the mount
    let lean = 0.1 * 0.70710678 * (ja + jb);
    Push[4u * N + s] += vec4f(lean, 0.0, 0.0, 0.0);
    Push[N + s] += vec4f(lean, 0.0, 0.0, 0.0);
}
fn jet(r: ptr<function, Roar>, e: Env, g: f32, tear: f32, s: u32) {
    jet_core(r, e.xs + 0.3 * e.qn, e.rho, g, tear, s, VENT_HZ);
}

// 4. Bloom: the wave as one deflagration. P (in units of Qn) integrates the heat and leaks in TAU_V; it is infrasonic and is never
// pushed. It swells the thump (dP/dt, 60 Hz, vented) that rings the bulb, the mount and the two slow hull modes (modes 6 and 7,
// present only for this roar), and (revision 2) it drives the leak: law 3, the jet, with U = sqrt(2 PREF P / rho) and tear 0, so
// after the wave the rush starts high and slides down as the chamber empties. The 18 to 70 Hz roll of revision 1 is gone.
// Slot state: f[0..7] and n[0..3] are the jet's; f[8] P, f[9] the thump's 60 Hz pole, f[10], f[11] its vent.
fn bloom(r: ptr<function, Roar>, e: Env, g: f32, s: u32) {
    let dp = (e.qn - (*r).f[8]) / TAU_V;
    (*r).f[8] += dp / RATE;
    let p = (*r).f[8];
    let thump = vent2(&(*r).f[10], &(*r).f[11], BLOOM_K * lowpass(&(*r).f[9], dp, 60.0), ROAR_VENT_HZ);
    let push = g * thump * (1.0 + p);
    add_push(s, push, push);
    jet_core(r, p, e.rho, g, 0.0, s, ROAR_VENT_HZ);
}

// 5. Whirl: law 1 (revision 2: the cascade) once per sector of the swarm's light, each heard from its own place on the wall
// (places 17 to 24), the sum pushing the bulb and the mount.
fn whirl(st: ptr<function, Source>, e: Env, sectors: array<f32, 8>, g: f32, s: u32) {
    let fc = 6.0 * (1.16 + e.xs) / COMB_L;
    var sum = 0.0;
    // The sector lights move (0.01 to 0.9, 2 to 10 times apart; not saturated) but 1 : 3 in light is 1 : 1.7 in a sum of independent
    // sources, and below 400 Hz a head hears almost no level difference (the unweighted whirl swung 0.4 dB). The decision rule of
    // roar_sources.md revision 2: weight each sector by (s_k / mean s)^2, normalised to sum 8, so the brightest sector dominates.
    var sq = 0.0;
    for (var k = 0u; k < 8u; k++) {
        let v = mix((*st).cell[k].prev, sectors[k], e.u);
        sq += v * v;
    }
    for (var k = 0u; k < 8u; k++) {
        var c = (*st).cell[k];
        let v = mix(c.prev, sectors[k], e.u);
        let weight = select(1.0, 8.0 * v * v / sq, sq > 1e-12);
        let light = v * weight * SECTOR_LIGHT;
        c.q += (1.0 - exp(-6.2831855 * 60.0 / RATE)) * (light - c.q);
        let qn = c.q / QREF * cascade(&c.n.seed, &c.sh, fc, FS_HZ);
        let d = (qn - c.d) * RATE;
        c.d = qn;
        let push = vent2(&c.va, &c.vb, g * COMB_K * d, ROAR_VENT_HZ);
        sum += push;
        Heard[(17u + k) * N + s] += push;
        (*st).cell[k] = c;
    }
    add_push(s, sum, sum);
}

// The one dispatcher: kind 0 is the reference (done in `sources`), 1 to 5 are the laws above.
fn fire_slot(kind: u32, st: ptr<function, Source>, k: u32, e: Env, sectors: array<f32, 8>, g: f32, tear: f32, s: u32) {
    var r = (*st).slot[k];
    switch kind {
        case 1u: { comb(&r, e, g, s); }
        case 2u: { furnace(&r, e, g, s); }
        case 3u: { jet(&r, e, g, tear, s); }
        case 4u: { bloom(&r, e, g, s); }
        case 5u: { whirl(st, e, sectors, g, s); }
        default: {}
    }
    (*st).slot[k] = r;
}

@compute @workgroup_size(1)
fn sources() {
    let tick = i32(round(frame.eye.w * 96.0));   // the tick being rendered
    let state = tick + 1;                        // the simulation state just computed
    let v = Vessel[0];
    var st = Mine[0];                            // stored back once, at the end
    let cap = arrayLength(&AudioEvents);
    let last = i32(arrayLength(&CameraTrack)) - 1;
    let law = {{STRIKE}}();    // [contact s, strike weight, vent gain, bow]
    let ship = {{SHIP}}();     // [chamber level, throat level in stem units, hull pickup weight]
    let on = ship.x > 0.0;
    let level = {{LEVELS}}() * ship.x;
    let fire = {{FIRE}}();                   // [roar, roar_b, tear]
    let fgain = {{FIREGAIN}}() * ship.x;     // [gain of the roar, gain of roar_b]
    let kind_a = u32(fire.x + 0.5);
    let kind_b = u32(fire.y + 0.5);
    let refroar = kind_a == 0u;

    // ---- What the swarm published in this state. Q and dQ/dt are sums over the embers.
    var end = AudioBusMeta[0];
    var light = 0.0;
    var rate = 0.0;
    var flashes = 0.0;
    let count = min(v.draw.y, 3072u);
    for (var n = 0u; n < count; n++) {
        let sp = Sprites[n];
        light += sp.posGlow.w * (1.0 - sp.velocityEscape.w);
        rate += sp.sound.z;
        if sp.sound.w > 0.0 { flashes += 1.0; }
        if state < 0 || state > LAST_EVENT || !on { continue; }
        let id = u32(sp.clock.y);
        if sp.strike.w == 0.0 {
            // Contact at fraction sound.y of the way from the previous state to this one. The log wants
            // times inside the tick being rendered; keep the last sample of the tick for ring's cut.
            let when = (f32(tick) + min(sp.sound.y, 0.998)) / 96.0;
            let impulse = law.y * EMBER_KG * sp.sound.x / STRIKE_UNIT;
            AudioEvents[end] = AudioEvent(vec4f(sp.strike.xyz, when), vec4f(sp.velocityEscape.xyz, impulse),
                                          vec4f(law.x, 0.0, 0.0, 0.0), vec4u(id, AUDIO_KIND_IMPACT, 0u, 0u));
            end = (end + 1u) % cap;
        }
        if sp.sound.w > 0.0 {
            // A flash is one heat release. The swarm only knows it happened in this tick: log it at the tick's end.
            AudioEvents[end] = AudioEvent(vec4f(sp.posGlow.xyz, (f32(tick) + 0.998) / 96.0),
                                          vec4f(sp.velocityEscape.xyz, sp.sound.w * HEAT_J), vec4f(0.022, sp.velocityEscape.w, 0.0, 0.0),
                                          vec4u(id, AUDIO_KIND_HEAT, 0u, 0u));
            end = (end + 1u) % cap;
        }
    }
    AudioBusMeta[0] = end;

    // ---- The tick that just ended, between the previous state and this one.
    if tick >= 0 && tick < CUE_TICKS {
        if st.started == 0u {
            st.started = 1u;
            st.warm = st.heat;
            st.deep.seed = 0x10eu; st.jet_a.seed = 0x10bu; st.jet_b.seed = 0x10cu; st.wall.seed = 0x10du;
            st.sub.seed = 483u;      // film.js renderRest: low = band(483, 21, 106)
            st.valve.seed = 193u;    // valve = band(193, 99, 721)
            for (var p = 0u; p < 6u; p++) { st.vent[p].seed = 0x2530u + p; }
            // The roars start from where the swarm is, so the first tick has no step to differentiate.
            st.qs = light; st.lp = light; st.xs = v.pressure; st.xp = v.pressure;
            for (var q = 0u; q < 2u; q++) { for (var b = 0u; b < 4u; b++) { st.slot[q].n[b].seed = 0x3000u + 16u * q + b; } }
            for (var k = 0u; k < 8u; k++) {
                st.cell[k].n.seed = 0x3100u + k; st.cell[k].prev = v.sectors[k]; st.cell[k].q = v.sectors[k] * SECTOR_LIGHT;
            }
        }
        let inside_a = inside(CameraTrack[clamp(tick, 0, last)].eye_time.xyz);
        let inside_b = inside(CameraTrack[clamp(tick + 1, 0, last)].eye_time.xyz);
        let first = tick * i32(N);

        // Vent hiss voices (bright shell only): one per impact of the last 90 ms, read back from the log this pass
        // writes, at the glass place nearest the impact. The log is the voices' state; there is no table of them.
        var vent_start: array<i32, 64>;
        var vent_place: array<u32, 64>;
        var voices = 0u;
        for (var back = 1u; law.z > 0.0 && back <= cap && voices < 64u; back++) {
            let e = AudioEvents[(end + cap - back) % cap];
            let kind = e.meta_u.y & 0xffu;
            if kind == AUDIO_KIND_NONE || e.pos_time.w < f32(tick - 9) / 96.0 { break; }
            if kind != AUDIO_KIND_IMPACT { continue; }
            var nearest = 0u;
            var best = 1e9;
            for (var p = 0u; p < 6u; p++) {
                let d = distance({{PLACE}}(9u + p).xyz, e.pos_time.xyz);
                if d < best { best = d; nearest = p; }
            }
            vent_start[voices] = i32(round(e.pos_time.w * RATE));
            vent_place[voices] = nearest;
            voices++;
        }

        for (var s = 0u; s < N; s++) {
            let u = f32(s) / f32(N);
            let heat = mix(st.heat, v.heat, u);
            st.warm += (heat - st.warm) / (0.5 * RATE);
            let burn = mix(st.light, light, u);
            st.bloom += (burn - st.bloom) / (select(1.2, 0.3, burn > st.bloom) * RATE);
            let swell = max(0.0, st.bloom - BLOOM_FLOOR) / BLOOM_SPAN;
            let pitch = sqrt((700.0 + 2400.0 * st.warm) / 844.0) - 1.0;   // the gas sharpens as it heats
            // Pressure of burning gas is the rate of heat release. The rate is the swarm's mean over each
            // tick, so it is placed half a tick late (5 ms) and interpolated between ticks.
            // Rounded (one pole at SMOOTH_HZ), then vented (x - lowpass(x), twice, at VENT_HZ): see VENT_HZ above.
            st.pulse_smooth += (1.0 - exp(-6.2831855 * SMOOTH_HZ / RATE)) * (level.z * PULSE_K * mix(st.rate, rate, u) - st.pulse_smooth);
            let vent = 1.0 - exp(-6.2831855 * VENT_HZ / RATE);
            st.vent_slow += vent * (st.pulse_smooth - st.vent_slow);
            let once = st.pulse_smooth - st.vent_slow;
            st.vent_slower += vent * (once - st.vent_slower);
            let pulse = once - st.vent_slower;
            st.activity += (flashes - st.activity) / (0.25 * RATE);
            // The reference's roar and gust only when roar is 0 (their bands advance either way, so roar 0 is the opening's, bit for bit).
            let roar = select(0.0, level.x * swell * snd_band(&st.deep, 22.0, 140.0, RATE), refroar);
            let gust = select(0.0, level.y * swell, refroar);
            // The roars' shared quantities: light and overpressure, interpolated between ticks, then one pole at 60 Hz.
            let a60 = 1.0 - exp(-6.2831855 * 60.0 / RATE);
            st.qs += a60 * (mix(st.lp, light, u) - st.qs);
            st.xs += a60 * (mix(st.xp, v.pressure, u) - st.xs);
            let gas = 700.0 + 2400.0 * st.warm;
            let env = Env(u, st.qs / QREF, st.xs, st.warm, 20.05 * sqrt(gas) * H_V, 101000.0 / (287.0 * gas));
            Push[2u * N + s] += vec4f(env.qn, env.xs, env.warm, 0.0);   // for `tap` only: place 2 hears nothing
            if kind_a != 0u && on { fire_slot(kind_a, &st, 0u, env, v.sectors, fgain.x, fire.z, s); }
            if kind_b != 0u && on { fire_slot(kind_b, &st, 1u, env, v.sectors, fgain.y, fire.z, s); }
            // One bank: the roar and the pulse push the same two places. The pitch is pushed once.
            Push[s] += vec4f(roar + pulse, 0.0, pitch, 0.0);
            Push[N + s] += vec4f(roar + pulse, 0.0, 0.0, 0.0);
            Push[4u * N + s] += vec4f(gust * snd_band(&st.wall, 100.0, 1500.0, RATE), ship.x * sqrt(max(0.0, heat) + 0.002 * st.activity), 0.0, 0.0);

            // ---- The throat's wheel stroke (film.js renderRest, same constants), pushed onto the hull's keel and
            // frame modes. `drive` is the film's; the body's own gains (.172, .114, .052) are in hear() and here.
            let load = smoothstep(0.05, 0.86, mix(st.pressure, v.pressure, u));
            let power = smoothstep(0.001, 0.14, mix(st.thrust, v.thrust, u));
            let inside_now = mix(inside_a, inside_b, u);
            let sub_now = snd_band(&st.sub, 21.0, 106.0, RATE);
            let mid_now = snd_band(&st.valve, 99.0, 721.0, RATE);
            st.flux += 0.00084 * (min(1.0, flashes / 12.0) - st.flux);
            st.tremor += 0.00019 * (st.flux - st.tremor);
            st.wheel += 6.2831855 / RATE * (31.2 + 9.4 * load + 6.0 * heat + 23.0 * power + 0.55 * sub_now);
            let breath = min(1.0, heat * 2.6 + 1.6 * st.tremor);
            let filling = 0.21 + 0.58 * breath + 0.39 * load + 0.23 * power + inside_now * 0.24 * (1.0 - breath);
            let stroke = smoothstep(0.31, 0.98, sin(st.wheel + 0.046 * sin(0.33 * st.wheel))) - 0.252;
            let drive = filling * (stroke + 0.29 * sub_now) + 0.46 * st.flux * mid_now;
            Push[16u * N + s] += vec4f(ship.y * drive, 0.0, 0.0, 0.0);
            Heard[5u * N + s] += ship.y * 0.052 * drive / ship.z;   // the body's unresonated share
            Heard[7u * N + s] += level.w * gust * snd_band(&st.jet_a, 120.0, 400.0, RATE);
            Heard[8u * N + s] += level.w * gust * snd_band(&st.jet_b, 120.0, 400.0, RATE);
            if voices > 0u {
                // Independent hiss per strike sums as power: sqrt of the summed squared envelopes, one carrier per place.
                var hiss_power: array<f32, 6>;
                for (var k = 0u; k < voices; k++) {
                    let age = f32(first + i32(s) - vent_start[k]) / RATE;
                    if age < 0.0 || age >= 0.09 { continue; }
                    let e = law.z * law.y * smoothstep(0.003, 0.011, age) * exp(-53.0 * age) * (1.0 - smoothstep(0.063, 0.09, age));
                    hiss_power[vent_place[k]] += e * e;
                }
                for (var p = 0u; p < 6u; p++) {
                    if hiss_power[p] > 0.0 { Heard[(9u + p) * N + s] += sqrt(hiss_power[p]) * snd_band(&st.vent[p], 1500.0, 4400.0, RATE); }
                }
            }
        }
    }
    st.lp = light;
    st.xp = v.pressure;
    for (var k = 0u; k < 8u; k++) { st.cell[k].prev = v.sectors[k]; }
    st.heat = v.heat;
    st.pressure = v.pressure;
    st.thrust = v.thrust;
    st.light = light;
    st.rate = rate;
    Mine[0] = st;
}

fn inside(eye: vec3f) -> f32 { return 1.0 - smoothstep(0.4, 1.8, distance(eye, vec3f(0.0, 0.0, -1.79))); }

@compute @workgroup_size(1)
fn throat() {
    let tick = i32(round(frame.eye.w * 96.0));
    let law = {{THROAT}}();
    let last = i32(arrayLength(&CameraTrack)) - 1;
    let a = inside(CameraTrack[clamp(tick, 0, last)].eye_time.xyz);
    let b = inside(CameraTrack[clamp(tick + 1, 0, last)].eye_time.xyz);
    for (var s = 0u; s < N; s++) {
        var c = Heard[5u * N + s];
        c += law.x * c * abs(c);
        // tanh is NaN on the GPU once exp overflows (|x| > about 44). A hit 4 x harder than the film's reached it
        // (friction log F37). tanh(20) is 1 to f32, so clamping changes nothing that was finite before.
        c = law.y * tanh(clamp(c / law.y, -20.0, 20.0));
        Heard[5u * N + s] = c;
        Heard[6u * N + s] = c;
        if law.z < 0.5 { Heard[15u * N + s] *= mix(a, b, f32(s) / f32(N)); }
    }
}


// For measurement (roar.loft `tap`), eight rows of the tick (rows 5 to 7 are new): the low layer before the throat (Heard 5), the bulb's
// push (roar + pulse, Push 0.x), its retuning (Push 0.z), the wall's gust (Push 4.x) and the glass place 9 (Heard 9).
@compute @workgroup_size(1)
fn tap() {
    for (var s = 0u; s < N; s++) {
        Tap[s] = Heard[5u * N + s];
        Tap[N + s] = Push[s].x;
        Tap[2u * N + s] = Push[s].z;
        Tap[3u * N + s] = Push[4u * N + s].x;
        Tap[4u * N + s] = Heard[9u * N + s];
        Tap[5u * N + s] = Push[2u * N + s].x;   // the roars' smoothed heat release over QREF, overpressure and 0.5 s heat
        Tap[6u * N + s] = Push[2u * N + s].y;
        Tap[7u * N + s] = Push[2u * N + s].z;
    }
}
