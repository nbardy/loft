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
// Words of VesselSound.
const VENT: u32 = 64u;              // 64 x (start sample, glass place 0..5, gain, 0): vent hiss voices
const VENTB: u32 = 320u;            // six SndBand states, one per glass place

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
@group(2) @binding(2) var<storage, read_write> VesselSound: array<u32>;
@group(2) @binding(3) var<storage, read_write> Push: array<vec4f>;
@group(2) @binding(4) var<storage, read_write> Heard: array<f32>;

fn word(i: u32) -> f32 { return bitcast<f32>(VesselSound[i]); }
fn keep(i: u32, v: f32) { VesselSound[i] = bitcast<u32>(v); }
fn band_at(i: u32) -> SndBand { return SndBand(VesselSound[i], word(i + 1u), word(i + 2u), word(i + 3u)); }
fn keep_band(i: u32, b: SndBand) { VesselSound[i] = b.seed; keep(i + 1u, b.top); keep(i + 2u, b.body); keep(i + 3u, b.bass); }

@compute @workgroup_size(1)
fn sources() {
    let tick = i32(round(frame.eye.w * 96.0));   // the tick being rendered
    let state = tick + 1;                        // the simulation state just computed
    let v = Vessel[0];
    let cap = arrayLength(&AudioEvents);
    let last = i32(arrayLength(&CameraTrack)) - 1;
    let law = {{STRIKE}}();    // [contact s, strike weight, vent gain, bow]
    let ship = {{SHIP}}();     // [chamber level, throat level in stem units, hull pickup weight]
    let on = ship.x > 0.0;
    let level = {{LEVELS}}() * ship.x;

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
                VesselSound[slot] = bitcast<u32>(i32(round(when * RATE)));
                VesselSound[slot + 1u] = nearest;
                keep(slot + 2u, law.z * law.y);
            }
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
    let heat_was = word(1u);
    let light_was = word(2u);
    let rate_was = word(10u);
    let pressure_was = word(36u);
    let thrust_was = word(37u);
    if tick >= 0 && tick < CUE_TICKS {
        if VesselSound[0] == 0u {
            VesselSound[0] = 1u;
            keep(3u, heat_was);
            keep_band(12u, SndBand(0x10eu, 0.0, 0.0, 0.0));
            keep_band(16u, SndBand(0x10bu, 0.0, 0.0, 0.0));
            keep_band(20u, SndBand(0x10cu, 0.0, 0.0, 0.0));
            keep_band(24u, SndBand(0x10du, 0.0, 0.0, 0.0));
            keep_band(28u, SndBand(483u, 0.0, 0.0, 0.0));     // film.js renderRest: low = band(483, 21, 106)
            keep_band(32u, SndBand(193u, 0.0, 0.0, 0.0));     // valve = band(193, 99, 721)
        }
        var warm = word(3u);
        var bloom = word(4u);
        var activity = word(5u);
        var deep = band_at(12u);
        var jet_a = band_at(16u);
        var jet_b = band_at(20u);
        var wall = band_at(24u);
        var sub = band_at(28u);
        var valve = band_at(32u);
        var wheel = word(38u);
        var flux = word(39u);
        var tremor = word(40u);
        let inside_a = inside(CameraTrack[clamp(tick, 0, last)].eye_time.xyz);
        let inside_b = inside(CameraTrack[clamp(tick + 1, 0, last)].eye_time.xyz);
        let first = tick * i32(N);
        var vent: array<SndBand, 6>;
        for (var p = 0u; p < 6u; p++) {
            if VesselSound[VENTB + 4u * p] == 0u { keep_band(VENTB + 4u * p, SndBand(0x2530u + p, 0.0, 0.0, 0.0)); }
            vent[p] = band_at(VENTB + 4u * p);
        }

        for (var s = 0u; s < N; s++) {
            let u = f32(s) / f32(N);
            let heat = mix(heat_was, v.heat, u);
            warm += (heat - warm) / (0.5 * RATE);
            let burn = mix(light_was, light, u);
            bloom += (burn - bloom) / (select(1.2, 0.3, burn > bloom) * RATE);
            let swell = max(0.0, bloom - BLOOM_FLOOR) / BLOOM_SPAN;
            let pitch = sqrt((700.0 + 2400.0 * warm) / 844.0) - 1.0;   // the gas sharpens as it heats
            // Pressure of burning gas is the rate of heat release. The rate is the swarm's mean over each
            // tick, so it is placed half a tick late (5 ms) and interpolated between ticks.
            let pulse = level.z * PULSE_K * mix(rate_was, rate, u);
            activity += (flashes - activity) / (0.25 * RATE);
            let roar = level.x * swell * snd_band(&deep, 22.0, 140.0, RATE);
            let gust = level.y * swell;
            // One bank: the roar and the pulse push the same two places. The pitch is pushed once.
            Push[s] += vec4f(roar + pulse, 0.0, pitch, 0.0);
            Push[N + s] += vec4f(roar + pulse, 0.0, 0.0, 0.0);
            Push[4u * N + s] += vec4f(gust * snd_band(&wall, 100.0, 1500.0, RATE), ship.x * sqrt(max(0.0, heat) + 0.002 * activity), 0.0, 0.0);

            // ---- The throat's wheel stroke (film.js renderRest, same constants), pushed onto the hull's keel and
            // frame modes. `drive` is the film's; the body's own gains (.172, .114, .052) are in hear() and here.
            let load = smoothstep(0.05, 0.86, mix(pressure_was, v.pressure, u));
            let power = smoothstep(0.001, 0.14, mix(thrust_was, v.thrust, u));
            let inside_now = mix(inside_a, inside_b, u);
            let sub_now = snd_band(&sub, 21.0, 106.0, RATE);
            let mid_now = snd_band(&valve, 99.0, 721.0, RATE);
            flux += 0.00084 * (min(1.0, flashes / 12.0) - flux);
            tremor += 0.00019 * (flux - tremor);
            wheel += 6.2831855 / RATE * (31.2 + 9.4 * load + 6.0 * heat + 23.0 * power + 0.55 * sub_now);
            let breath = min(1.0, heat * 2.6 + 1.6 * tremor);
            let filling = 0.21 + 0.58 * breath + 0.39 * load + 0.23 * power + inside_now * 0.24 * (1.0 - breath);
            let stroke = smoothstep(0.31, 0.98, sin(wheel + 0.046 * sin(0.33 * wheel))) - 0.252;
            let drive = filling * (stroke + 0.29 * sub_now) + 0.46 * flux * mid_now;
            Push[16u * N + s] += vec4f(ship.y * drive, 0.0, 0.0, 0.0);
            Heard[5u * N + s] += ship.y * 0.052 * drive / ship.z;   // the body's unresonated share
            Heard[7u * N + s] += level.w * gust * snd_band(&jet_a, 120.0, 400.0, RATE);
            Heard[8u * N + s] += level.w * gust * snd_band(&jet_b, 120.0, 400.0, RATE);
            if law.z > 0.0 {
                // Independent hiss per strike sums as power: sqrt of the summed squared envelopes, one carrier per place.
                var hiss_power: array<f32, 6>;
                for (var k = 0u; k < 64u; k++) {
                    let slot = VENT + 4u * k;
                    let age = f32(first + i32(s) - bitcast<i32>(VesselSound[slot])) / RATE;
                    if age < 0.0 || age >= 0.09 { continue; }
                    let e = word(slot + 2u) * smoothstep(0.003, 0.011, age) * exp(-53.0 * age) * (1.0 - smoothstep(0.063, 0.09, age));
                    hiss_power[VesselSound[slot + 1u]] += e * e;
                }
                for (var p = 0u; p < 6u; p++) {
                    if hiss_power[p] > 0.0 { Heard[(9u + p) * N + s] += sqrt(hiss_power[p]) * snd_band(&vent[p], 1500.0, 4400.0, RATE); }
                }
            }
        }
        keep(3u, warm);
        keep(4u, bloom);
        keep(5u, activity);
        keep_band(28u, sub);
        keep_band(32u, valve);
        keep(38u, wheel);
        keep(39u, flux);
        keep(40u, tremor);
        keep_band(12u, deep);
        keep_band(16u, jet_a);
        keep_band(20u, jet_b);
        keep_band(24u, wall);
        for (var p = 0u; p < 6u; p++) { keep_band(VENTB + 4u * p, vent[p]); }
    }
    keep(1u, v.heat);
    keep(36u, v.pressure);
    keep(37u, v.thrust);
    keep(2u, light);
    keep(10u, rate);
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

