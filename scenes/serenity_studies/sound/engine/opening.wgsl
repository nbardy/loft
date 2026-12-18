// The opening's two scene passes around stdlib::audio::modal::ring (a copy of
// vessel.wgsl plus the shell variants: strike weight and contact time by law,
// and bright's vent hiss behind each strike).
//
// sources: reads the swarm's own tables once per tick. It logs each first
// glass contact as a strike and each ember that lights as heat, then turns the
// tick that has just ended into pushes: the roar (band noise that blooms with
// the burning embers), each ignition's pressure pulse, and the turbulence on
// the glass. Timing, seeds and level laws are ../engines/low.js and vessel.js.
//
// throat: the mouth's quadratic loss and choked-flow ceiling on the low
// layer, and the camera's share of the glass at the mount while it is inside.
{{BUS}}
{{NOISE}}

const N: u32 = 500u;
const RATE: f32 = 48000.0;
const CUE_TICKS: i32 = 1248;        // the chamber cue is 13 s
const LAST_EVENT: i32 = 1204;       // no new events after 12.55 s
const CONTACT: f32 = 0.0003;        // ember on fused quartz, s
const RISE: i32 = 288;              // a deflagration front: 6 ms
const TAIL: f32 = 0.99975003;       // exp(-12 / RATE): the heat pulse decays at 12 /s
// Words of VesselSound.
const PULSE: u32 = 64u;             // 1024 x (rise sum, tail kick)
const EMBERS: u32 = 2112u;          // 4096 x (birth id, tick it lit)
const LIT: u32 = 10304u;            // 8192 x tick stamp by birth id
const VENT: u32 = 18496u;           // 64 x (start sample, glass place 0..5, gain, 0): vent hiss voices
const VENTB: u32 = 18752u;          // six SndBand states, one per glass place

struct ChamberState {
    draw: vec4u,
    tick: u32, births: u32, alignment: f32, light: f32,
    opening: f32, heat: f32, thrust: f32, pressure: f32,
    sectors: array<f32, 8>, spill: vec4f,
    charge: f32, supplied: f32, hinge: f32, hingeSpeed: f32,
    seed: u32, cursor: u32, power: f32, valve: f32,
    driver: f32, fire: u32, relayBias: vec2f, rings: vec4f,
}
struct Sprite { posGlow: vec4f, velocityEscape: vec4f, clock: vec4f, strike: vec4f }

@group(1) @binding(0) var<storage, read> Vessel: array<ChamberState>;
@group(1) @binding(1) var<storage, read> Sprites: array<Sprite>;
@group(1) @binding(2) var<storage, read> CameraTrack: array<CameraTrackRow>;
@group(2) @binding(0) var<storage, read_write> AudioEvents: array<AudioEvent>;
@group(2) @binding(1) var<storage, read_write> AudioBusMeta: array<u32>;
@group(2) @binding(2) var<storage, read_write> VesselSound: array<u32>;
@group(2) @binding(3) var<storage, read_write> Push: array<vec4f>;
@group(2) @binding(4) var<storage, read_write> Heard: array<f32>;

fn word(i: u32) -> f32 { return bitcast<f32>(VesselSound[i]); }
fn keep(i: u32, v: f32) { VesselSound[i] = bitcast<u32>(v); }
fn band_at(i: u32) -> SndBand { return SndBand(VesselSound[i], word(i + 1u), word(i + 2u), word(i + 3u)); }
fn keep_band(i: u32, b: SndBand) { VesselSound[i] = b.seed; keep(i + 1u, b.top); keep(i + 2u, b.body); keep(i + 3u, b.bass); }

// An ember's light pulse (fireflies.js): 22 ms rise, held to 46 ms, then 6 to 9 /s.
fn glow(age: f32, volatility: f32) -> f32 {
    if age < 0.0 { return 0.0; }
    let s = clamp(age / 0.022, 0.0, 1.0);
    return s * s * (3.0 - 2.0 * s) * exp(-max(0.0, age - 0.046) * (6.0 + 3.0 * volatility));
}
// The sample at which a tick's event begins: dithered inside the tick by its seed.
fn onset(tick: i32, seed: u32) -> f32 { return f32(tick * i32(N) + i32((seed & 511u) * 500u / 512u)) / RATE; }
fn front(i: i32) -> f32 {
    let u = clamp(f32(i) / f32(RISE), 0.0, 1.0);
    return u * u * (3.0 - 2.0 * u);
}

@compute @workgroup_size(1)
fn sources() {
    let tick = i32(round(frame.eye.w * 96.0));   // the tick being rendered
    let state = tick + 1;                        // the simulation state just computed
    let v = Vessel[0];
    let cap = arrayLength(&AudioEvents);
    let law = {{STRIKE}}();    // [contact s, strike weight, vent gain, bow]

    // ---- What happened in this state: strikes and new flashes into the log.
    var end = AudioBusMeta[0];
    var embers = VesselSound[8];
    if state >= 0 && state <= LAST_EVENT {
        let stamp = u32(state + 8192);
        let count = min(v.draw.y, 3072u);
        for (var n = 0u; n < count; n++) {
            let sp = Sprites[n];
            let id = u32(sp.clock.y);
            if sp.strike.w == 0.0 {
                // The swarm records no momentum. The study's impulse: 0.65 to 1.4, harder under pressure.
                let seed = snd_hash3(id, u32(state), 0x0au);
                var draw = seed;
                let impulse = law.y * (0.65 + 0.75 * snd_uniform(&draw)) * (1.0 + v.pressure);
                AudioEvents[end] = AudioEvent(vec4f(sp.strike.xyz, onset(state, seed)), vec4f(sp.velocityEscape.xyz, impulse),
                                              vec4f(law.x, 0.0, 0.0, 0.0), vec4u(id, AUDIO_KIND_IMPACT, 0u, 0u));
                end = (end + 1u) % cap;
                if law.z > 0.0 {
                    // Gas vents behind the impact: a hiss voice at the nearest of the six glass places.
                    var nearest = 0u;
                    var best = 1e9;
                    for (var p = 0u; p < 6u; p++) {
                        let d = distance({{PLACE}}(9u + p).xyz, sp.strike.xyz);
                        if d < best { best = d; nearest = p; }
                    }
                    let slot = VENT + 4u * (VesselSound[9] & 63u);
                    VesselSound[9]++;
                    VesselSound[slot] = bitcast<u32>(state * i32(N) + i32((seed & 511u) * 500u / 512u));
                    VesselSound[slot + 1u] = nearest;
                    keep(slot + 2u, law.z * law.y);
                }
            }
            if sp.posGlow.w < 0.65 { continue; }
            let slot = LIT + (id & 8191u);
            let fresh = VesselSound[slot] != stamp - 1u;
            VesselSound[slot] = stamp;
            if !fresh || state < 1 { continue; }
            AudioEvents[end] = AudioEvent(vec4f(sp.posGlow.xyz, onset(state, snd_hash3(id, u32(state), 0x0bu))),
                                          vec4f(sp.velocityEscape.xyz, 1.0), vec4f(0.006, sp.velocityEscape.w, 0.0, 0.0),
                                          vec4u(id, AUDIO_KIND_HEAT, 0u, 0u));
            end = (end + 1u) % cap;
            let at = EMBERS + 2u * (embers & 4095u);
            VesselSound[at] = id;
            VesselSound[at + 1u] = u32(state);
            embers++;
        }
    }
    AudioBusMeta[0] = end;
    VesselSound[8] = embers;

    // ---- Embers burning in this state: the sum of their light pulses.
    var burning = 0.0;
    for (var n = 0u; n < min(embers, 4096u); n++) {
        let at = EMBERS + 2u * ((embers - 1u - n) & 4095u);
        let age = state - i32(VesselSound[at + 1u]);
        if age > 100 { break; }
        var draw = snd_hash2(VesselSound[at], 0x7eu);
        let q = glow(f32(age) / 96.0 + 0.005, snd_uniform(&draw));
        if age <= 8 || q >= 0.01 { burning += q; }
    }

    // ---- The tick that just ended, between the previous state and this one.
    let heat_was = word(1u);
    let burning_was = word(2u);
    if tick >= 0 && tick < CUE_TICKS {
        if VesselSound[0] == 0u {
            VesselSound[0] = 1u;
            keep(3u, heat_was);
            keep_band(12u, SndBand(0x10eu, 0.0, 0.0, 0.0));
            keep_band(16u, SndBand(0x10bu, 0.0, 0.0, 0.0));
            keep_band(20u, SndBand(0x10cu, 0.0, 0.0, 0.0));
            keep_band(24u, SndBand(0x10du, 0.0, 0.0, 0.0));
        }
        var warm = word(3u);
        var bloom = word(4u);
        var activity = word(5u);
        var tail = word(6u);
        var deep = band_at(12u);
        var jet_a = band_at(16u);
        var jet_b = band_at(20u);
        var wall = band_at(24u);
        let level = {{LEVELS}}();
        let first = tick * i32(N);
        var vent: array<SndBand, 6>;
        for (var p = 0u; p < 6u; p++) {
            if VesselSound[VENTB + 4u * p] == 0u { keep_band(VENTB + 4u * p, SndBand(0x2530u + p, 0.0, 0.0, 0.0)); }
            vent[p] = band_at(VENTB + 4u * p);
        }

        // Each ember that lit in this tick starts a pressure pulse: the time
        // derivative of a 6 ms heat front that then decays at 12 /s.
        var cursor = VesselSound[7];
        var flashes = 0.0;
        for (var guard = 0u; guard < cap && cursor != end; guard++) {
            let e = AudioEvents[cursor];
            let at = i32(round(e.pos_time.w * RATE)) - first;
            if at >= i32(N) { break; }
            cursor = (cursor + 1u) % cap;
            if (e.meta_u.y & 0xffu) != AUDIO_KIND_HEAT { continue; }
            flashes += 1.0;
            let begin = first + max(at, 0);
            for (var i = 1; i <= RISE; i++) {
                let slot = PULSE + 2u * (bitcast<u32>(begin + i) & 1023u);
                keep(slot, word(slot) + 48.0 * (front(i) - front(i - 1)));
            }
            let slot = PULSE + 2u * (bitcast<u32>(begin + RISE + 1) & 1023u) + 1u;
            keep(slot, word(slot) + 48.0 * (TAIL - 1.0));
        }
        VesselSound[7] = cursor;

        for (var s = 0u; s < N; s++) {
            let u = f32(s) / f32(N);
            let heat = mix(heat_was, v.heat, u);
            warm += (heat - warm) / (0.5 * RATE);
            let burn = mix(burning_was, burning, u);
            bloom += (burn - bloom) / (select(1.2, 0.3, burn > bloom) * RATE);
            let swell = max(0.0, bloom - 15.0) / 40.0;       // silent until 15 embers burn together
            let pitch = sqrt((700.0 + 2400.0 * warm) / 844.0) - 1.0;   // the gas sharpens as it heats
            let slot = PULSE + 2u * (bitcast<u32>(first + i32(s)) & 1023u);
            tail = TAIL * tail + word(slot + 1u);
            let pulse = level.z * (word(slot) + tail);
            VesselSound[slot] = 0u;
            VesselSound[slot + 1u] = 0u;
            activity += (flashes - activity) / (0.25 * RATE);
            let roar = level.x * swell * snd_band(&deep, 22.0, 140.0, RATE);
            let gust = level.y * swell;
            Push[s] += vec4f(roar, 0.0, pitch, 0.0);
            Push[N + s] += vec4f(roar, 0.0, 0.0, 0.0);
            Push[2u * N + s] += vec4f(pulse, 0.0, pitch, 0.0);
            Push[3u * N + s] += vec4f(pulse, 0.0, 0.0, 0.0);
            Push[4u * N + s] += vec4f(gust * snd_band(&wall, 100.0, 1500.0, RATE), sqrt(max(0.0, heat) + 0.002 * activity), 0.0, 0.0);
            Heard[7u * N + s] += level.w * gust * snd_band(&jet_a, 120.0, 400.0, RATE);
            Heard[8u * N + s] += level.w * gust * snd_band(&jet_b, 120.0, 400.0, RATE);
            if law.z > 0.0 {
                // Independent hiss per strike sums as power: sqrt of the summed squared envelopes, one carrier per place.
                var power: array<f32, 6>;
                for (var v = 0u; v < 64u; v++) {
                    let slot = VENT + 4u * v;
                    let age = f32(first + i32(s) - bitcast<i32>(VesselSound[slot])) / RATE;
                    if age < 0.0 || age >= 0.09 { continue; }
                    let e = word(slot + 2u) * smoothstep(0.003, 0.011, age) * exp(-53.0 * age) * (1.0 - smoothstep(0.063, 0.09, age));
                    power[VesselSound[slot + 1u]] += e * e;
                }
                for (var p = 0u; p < 6u; p++) {
                    if power[p] > 0.0 { Heard[(9u + p) * N + s] += sqrt(power[p]) * snd_band(&vent[p], 1500.0, 4400.0, RATE); }
                }
            }
        }
        keep(3u, warm);
        keep(4u, bloom);
        keep(5u, activity);
        keep(6u, tail);
        keep_band(12u, deep);
        keep_band(16u, jet_a);
        keep_band(20u, jet_b);
        keep_band(24u, wall);
        for (var p = 0u; p < 6u; p++) { keep_band(VENTB + 4u * p, vent[p]); }
    }
    keep(1u, v.heat);
    keep(2u, burning);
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
        c = law.y * tanh(c / law.y);
        Heard[5u * N + s] = c;
        Heard[6u * N + s] = c;
        Heard[15u * N + s] *= mix(a, b, f32(s) / f32(N));
    }
}

