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
// The sources' state, one row (opening.loft `MineRow`, the table `Mine`, 256 bytes): what the previous state looked like, the smoothed
// gas, the wheel, and one band-noise filter per noise source. SndBand's seed starts at 0 and is set on the first tick.
struct Source {
    heat: f32, light: f32, rate: f32, pressure: f32,       // the previous state's
    thrust: f32, warm: f32, bloom: f32, activity: f32,
    wheel: f32, flux: f32, tremor: f32, started: u32,
    deep: SndBand, jet_a: SndBand, jet_b: SndBand, wall: SndBand, sub: SndBand, valve: SndBand,
    vent: array<SndBand, 6>,                               // one per glass place
    pulse_smooth: f32, vent_slow: f32, vent_slower: f32, spare: f32,   // the pulse's low-pass and its two vent poles
}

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
            let roar = level.x * swell * snd_band(&st.deep, 22.0, 140.0, RATE);
            let gust = level.y * swell;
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
        Heard[15u * N + s] *= mix(a, b, f32(s) / f32(N));
    }
}


// For measurement (opening.loft `tap`), five rows of the tick: the low layer before the throat (Heard 5), the bulb's
// push (roar + pulse, Push 0.x), its retuning (Push 0.z), the wall's gust (Push 4.x) and the glass place 9 (Heard 9).
@compute @workgroup_size(1)
fn tap() {
    for (var s = 0u; s < N; s++) {
        Tap[s] = Heard[5u * N + s];
        Tap[N + s] = Push[s].x;
        Tap[2u * N + s] = Push[s].z;
        Tap[3u * N + s] = Push[4u * N + s].x;
        Tap[4u * N + s] = Heard[9u * N + s];
    }
}
