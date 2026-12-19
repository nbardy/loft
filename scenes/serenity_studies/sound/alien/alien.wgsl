// The scene passes of alien.loft, around stdlib::audio::modal::ring: four engines with no fire in them.
// Every sample here is a sum of sinusoids whose amplitudes, phases and instants come from the swarm's tables.
// There is one noise source in this file and it is not an engine's: the bright shell's vent hiss, the opening's.
//
// sources: reads Sprites once per tick and
//   - logs each first glass contact as an impact and each flash as a heat event, exactly as the opening does;
//   - bottle: sums the flash energy per gyration rung and eighth of a tick, and logs each sum as an impact that only
//     that rung takes (alien.loft `kicked`);
//   - horn: sums the swarm's twelve order parameters, sum of exp(-i m 2 pi phase), and plays them as harmonics of
//     the engine's note;
//   - dive: one oscillator, started by the pilot's blow and fed in step by every ember the front lights; its fall,
//     its sharpness and what feeds it are the scene's `bubble_law` and `extra_law`;
//   - hum: the windings' own hum, at the note and its next three harmonics, as the field squared;
//   - beat: pushes the hull with what `after` measured on the tick before.
// after: squares what the six glass places hear into a sideways force for the next tick, adds the bright shell's
// vent hiss, and gives the camera its share of the glass at the mount while it is inside.
{{BUS}}
{{NOISE}}

const N: u32 = 500u;
const RATE: f32 = 48000.0;
const TAU: f32 = 6.2831855;
const LAST_EVENT: i32 = 1204;       // the opening's: no new strike after 12.55 s
const EMBER_KG: f32 = 0.002;        // the opening's strike constants, unchanged
const STRIKE_UNIT: f32 = 0.002;
const HEAT_J: f32 = 1.0;
// Places (alien.loft `place`).
const FIELD: u32 = 0u;
const MOUNT: u32 = 1u;
const HULL: u32 = 2u;
const GLASS: u32 = 3u;              // six of them
const GLASS_MOUNT: u32 = 9u;
// Bottle.
const RUNGS: u32 = 24u;             // = ladder_law().w
const SLOTS: u32 = 8u;              // a flash is placed in one eighth of its tick: 768 Hz, above every rung
const FIELD_SHAPE: f32 = 0.6;       // the gyration rate climbs as (radius / top radius)^0.6 in octaves: steeply near the axis
// Horn.
const BUNCH: u32 = 12u;             // order parameters summed
const KERNEL: f32 = 4.0;            // harmonic m is picked up at m exp(-(m / 4)^2): induction, and a pulse of finite width
// Dive.
const CORE: f32 = 0.059;            // m: the pilot lights the embers inside this radius (the swarm's `center`)
const LAND: f32 = 0.30;             // m: where the front meets the glass and the bubble's pitch reaches the note
const DIVE_T60: f32 = 2.5;          // s
const KAPPA: f32 = 6.0;             // the bubble's pulse is exp(KAPPA (sin - 1)): sharp at the collapse
const PULSE_MEAN: f32 = 0.16665743; // exp(-6) I0(6): its mean
const PULSE_UNIT: f32 = 0.30410292; // 2 exp(-6) I1(6): its fundamental
const HUM_LIGHT: f32 = 3.0;         // the hum swells by this much per unit of the swarm's light

// The engines' state, one row (alien.loft `MineRow`, 240 bytes).
struct Engine {
    bunch: array<vec2f, 12>,        // the order parameters at the previous state
    pressure: f32,                  // the swarm's charge at the previous state
    turn: f32,                      // horn: where the dial is, in turns
    started: u32,
    front: f32,                     // dive: radius of the ignition front, m
    boom: f32,                      // dive: amplitude
    boom_turn: f32,                 // dive: phase, in turns
    beat_mean: f32,                 // beat: the slow part of the glass's pressure, removed
    beat_a: f32,
    beat_b: f32,
    beat_c: f32,
    beat_d: f32,
    light: f32,                     // the swarm's light at the previous state
    vent: array<SndBand, 6>,        // one band of hiss per glass place, bright shell only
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
// clock = (phase, birth id, seconds since its clock flash, seconds alive)
// sound = (contact speed m/s, contact fraction of the tick, d(light)/dt 1/s, flash energy)
struct Sprite { posGlow: vec4f, velocityEscape: vec4f, clock: vec4f, strike: vec4f, sound: vec4f }

@group(1) @binding(0) var<storage, read> Vessel: array<ChamberState>;
@group(1) @binding(1) var<storage, read> Sprites: array<Sprite>;
@group(1) @binding(2) var<storage, read> CameraTrack: array<CameraTrackRow>;
@group(2) @binding(0) var<storage, read_write> AudioEvents: array<AudioEvent>;
@group(2) @binding(1) var<storage, read_write> AudioBusMeta: array<u32>;
@group(2) @binding(2) var<storage, read_write> Mine: array<Engine>;
@group(2) @binding(3) var<storage, read_write> Push: array<vec4f>;
@group(2) @binding(4) var<storage, read_write> Heard: array<f32>;
@group(2) @binding(5) var<storage, read_write> Beat: array<f32>;

// (exp(-k) I0(k), 2 exp(-k) I1(k)) by their series: the mean and the fundamental of exp(k (sin - 1)). Exact to
// f32 for k up to 10.
fn pulse_norm(k: f32) -> vec2f {
    let q = 0.25 * k * k;
    var term = 1.0;
    var mean = 1.0;
    var unit = 1.0;
    for (var n = 1; n < 26; n++) {
        term *= q / f32(n * n);
        mean += term;
        unit += term / f32(n + 1);
    }
    return exp(-k) * vec2f(mean, k * unit);
}

// The swarm's own pause before the jump (swarm.wgsl `publish`): every engine falls silent with it.
fn hush(seconds: f32) -> f32 { return 1.0 - smoothstep(12.47, 12.66, seconds); }

@compute @workgroup_size(1)
fn sources() {
    let tick = i32(round(frame.eye.w * 96.0));   // the tick being rendered
    let state = tick + 1;                        // the simulation state just computed
    let v = Vessel[0];
    var st = Mine[0];                            // stored back once, at the end
    let cap = arrayLength(&AudioEvents);
    let law = {{STRIKE}}();     // [contact s, strike weight, vent gain, 0]
    let level = {{LEVELS}}();   // [bottle, dive, horn, beat]
    let tune = {{TUNE}}();      // [note at zero charge Hz, field per unit of charge, flare, field per unit of light]
    let lad = {{LADDER}}();     // [rate on the axis Hz, rate at the glass Hz, radius of the top rung m, rungs]
    let bub = {{BUBBLE}}();     // dive: [fall, spread, bite, sip]
    let more = {{EXTRA}}();     // [hum level, dive reach, dive edge, dive teeth]

    // ---- What the swarm published in this state.
    var end = AudioBusMeta[0];
    var bunch: array<vec2f, 12>;
    var kicks: array<f32, 192>;                  // RUNGS x SLOTS
    var lit = 0.0;                               // ignition energy of this tick
    var lit_radius = 0.0;                        // and its radius-weighted sum
    var lit_fed = 0.0;                           // the ignition energy as the dive takes it (extra_law `reach`)
    var sipped = 0.0;                            // clock-flash energy of this tick
    let count = min(v.draw.y, 3072u);
    let logging = state >= 0 && state <= LAST_EVENT;
    for (var n = 0u; n < count; n++) {
        let sp = Sprites[n];
        let id = u32(sp.clock.y);
        // Horn: this ember's place on the dial is its clock phase. exp(-i m 2 pi phase) for m = 1..12 by turning.
        let angle = TAU * sp.clock.x;
        let back = vec2f(cos(angle), -sin(angle));
        var z = vec2f((1.0 - sp.velocityEscape.w) * (1.0 + tune.z * sp.posGlow.w), 0.0);
        for (var m = 0u; m < BUNCH; m++) {
            z = vec2f(z.x * back.x - z.y * back.y, z.x * back.y + z.y * back.x);
            bunch[m] += z;
        }
        let flash = sp.sound.w;
        if flash > 0.0 {
            let radius = length(sp.posGlow.xy);
            // The swarm gives a clock flash 0.76 of the ember's envelope and an ignition 0.24. A clock flash is
            // the one whose clock age is zero; what is left over on such a tick is an ignition on the same tick.
            let ignition = select(max(0.0, flash - 0.76), flash, sp.clock.z != 0.0);
            lit += ignition;
            lit_radius += ignition * radius;
            sipped += flash - ignition;
            // An ember lit near the glass presses on more of the wall than one lit on the axis.
            if more.y != 0.0 { lit_fed += ignition * pow(min(1.0, radius / LAND), more.y); } else { lit_fed += ignition; }
            // Bottle: the rungs are evenly spaced in pitch, and the pitch at this radius is shared between the two nearest.
            let rung = pow(min(1.0, radius / lad.z), FIELD_SHAPE) * (lad.w - 1.0);
            let lo = min(u32(rung), RUNGS - 1u);
            let hi = min(lo + 1u, RUNGS - 1u);
            // The swarm knows a flash to the tick. Which eighth of the tick is drawn from the ember and the tick.
            let slot = snd_hash2(id, bitcast<u32>(tick)) % SLOTS;
            kicks[lo * SLOTS + slot] += flash * (1.0 - fract(rung));
            kicks[hi * SLOTS + slot] += flash * fract(rung);
        }
        if !logging { continue; }
        if sp.strike.w == 0.0 {
            let when = (f32(tick) + min(sp.sound.y, 0.998)) / 96.0;
            let impulse = law.y * EMBER_KG * sp.sound.x / STRIKE_UNIT;
            AudioEvents[end] = AudioEvent(vec4f(sp.strike.xyz, when), vec4f(sp.velocityEscape.xyz, impulse),
                                          vec4f(law.x, 0.0, 0.0, 0.0), vec4u(id, AUDIO_KIND_IMPACT, 0u, 0u));
            end = (end + 1u) % cap;
        }
        if flash > 0.0 {
            AudioEvents[end] = AudioEvent(vec4f(sp.posGlow.xyz, (f32(tick) + 0.998) / 96.0),
                                          vec4f(sp.velocityEscape.xyz, flash * HEAT_J), vec4f(0.022, sp.velocityEscape.w, 0.0, 0.0),
                                          vec4u(id, AUDIO_KIND_HEAT, 0u, 0u));
            end = (end + 1u) % cap;
        }
    }
    // Bottle: one impact per rung and eighth of a tick, far off the ship (z = 100 m) with the rung in x, so that
    // only that rung takes it. At most eight rows reach a rung in a tick, whatever the swarm does.
    if level.x > 0.0 {
        let quiet = hush(f32(state) / 96.0);
        for (var k = 0u; k < RUNGS * SLOTS; k++) {
            if kicks[k] == 0.0 { continue; }
            // Somewhere inside its eighth, drawn per rung and tick, so that the eighths do not make a 768 Hz comb.
            let within = f32(snd_hash3(k, bitcast<u32>(tick), 0x5eu) >> 8u) / 16777216.0;
            let when = (f32(tick) + min((f32(k % SLOTS) + within) / f32(SLOTS), 0.997)) / 96.0;
            AudioEvents[end] = AudioEvent(vec4f(f32(k / SLOTS), 0.0, 100.0, when), vec4f(0.0, 0.0, 0.0, level.x * quiet * kicks[k]),
                                          vec4f(0.0), vec4u(0x00100000u + k, AUDIO_KIND_IMPACT, 0u, 0u));
            end = (end + 1u) % cap;
        }
    }
    AudioBusMeta[0] = end;

    if st.started == 0u {
        st.started = 1u;
        st.pressure = v.pressure;
        st.light = v.light;
        st.bunch = bunch;
        st.front = LAND;
        for (var p = 0u; p < 6u; p++) { st.vent[p].seed = 0x2530u + p; }
    }

    // ---- Dive: where the ignition front is, and what it lit.
    var feed = 0.0;
    var front_a = st.front;
    var front_b = st.front;
    if v.fire != 0u && lit > 0.0 {
        // The pilot lights the whole core on one tick: the bubble is born at the core's radius, with one blow.
        front_a = CORE;
        front_b = CORE;
        st.boom += lit_fed;
    } else if lit > 0.0 {
        // The front only moves outward. What it lights is added in step with the oscillation: stimulated emission.
        front_b = max(st.front, min(LAND, lit_radius / lit));
        feed = lit_fed / f32(N);
    }
    // A share of every clock flash feeds it too, in step: the bubble breathes with the swarm between rings.
    if bub.w != 0.0 { feed += bub.w * sipped / f32(N); }

    // ---- The tick that just ended, between the previous state and this one.
    // The field: charged by the flashes (the swarm's pressure), and pushed outward by the lit embers (its light).
    let field_a = 1.0 + tune.y * st.pressure + tune.w * st.light;
    let field_b = 1.0 + tune.y * v.pressure + tune.w * v.light;
    let fade = exp(-6.9077553 / (DIVE_T60 * RATE));
    let high = 1.0 - exp(-TAU * 20.0 / RATE);
    let low = 1.0 - exp(-TAU * 200.0 / RATE);
    for (var s = 0u; s < N; s++) {
        let u = f32(s) / f32(N);
        let field = mix(field_a, field_b, u);
        let note = tune.x * field;               // the engine's note, Hz

        // Horn: harmonic m of the note carries the swarm's order parameter m.
        st.turn = fract(st.turn + note / RATE);
        let dial = vec2f(cos(TAU * st.turn), sin(TAU * st.turn));
        var w = vec2f(1.0, 0.0);
        var horn = 0.0;
        for (var m = 0u; m < BUNCH; m++) {
            w = vec2f(w.x * dial.x - w.y * dial.y, w.x * dial.y + w.y * dial.x);
            let z = mix(st.bunch[m], bunch[m], u);
            let order = f32(m + 1u);
            horn += order * exp(-order * order / (KERNEL * KERNEL)) * (z.x * w.x - z.y * w.y);
        }

        // Dive: the bubble's rate is the note at the glass and rises as 1 / radius toward the core.
        st.boom = st.boom * fade + feed;
        let front = clamp(mix(front_a, front_b, u), CORE, LAND);
        // The first bake's law (fall 1, spread 0.5, always sharp) is kept in its own words so its stems stay the same bytes.
        var turn_by = note * LAND / front / RATE;
        if bub.x != 1.0 { turn_by = note * pow(LAND / front, bub.x) / RATE; }
        st.boom_turn = fract(st.boom_turn + turn_by);
        var area = sqrt(front / LAND);
        if bub.y != 0.5 { area = pow(front / LAND, bub.y); }
        let swing = sin(TAU * st.boom_turn);
        var pulse = (exp(KAPPA * (swing - 1.0)) - PULSE_MEAN) / PULSE_UNIT;
        if bub.z != 0.0 || more.z != 0.0 || more.w != 0.0 {
            // The pulse is a sine while the bubble is small or quiet and sharpens as it grows (bite: the amplitude
            // at which it is half as sharp as it gets) or as its wall nears the glass (edge).
            var sharp = KAPPA;
            if more.w != 0.0 { sharp = more.w; }
            let loud = st.boom * area;
            if bub.z != 0.0 { sharp *= loud / (loud + bub.z); }
            if more.z != 0.0 { sharp *= pow((front - CORE) / (LAND - CORE), more.z); }
            pulse = swing;
            if sharp > 0.02 {
                let norm = pulse_norm(sharp);
                pulse = (exp(sharp * (swing - 1.0)) - norm.x) / norm.y;
            }
        }
        let dive = st.boom * area * pulse;

        // Hum: the force between windings goes as the field squared. A ripple at the note on a steady field
        // presses at the note and its harmonics, each half the one below; the lit embers swell it.
        let glow = mix(st.light, v.light, u);
        let hum = field * field * (1.0 + HUM_LIGHT * glow) * (dial.y + 0.5 * (2.0 * dial.x * dial.y)
            + 0.25 * sin(3.0 * TAU * st.turn) + 0.125 * sin(4.0 * TAU * st.turn));

        // Beat: last tick's sideways force of the glass's sound, without its slow part and its sum tones.
        let raw = Beat[s];
        st.beat_mean += high * (raw - st.beat_mean);
        st.beat_a += low * (raw - st.beat_mean - st.beat_a);
        st.beat_b += low * (st.beat_a - st.beat_b);
        st.beat_c += low * (st.beat_b - st.beat_c);
        st.beat_d += low * (st.beat_c - st.beat_d);

        let push = hush((f32(tick) + u) / 96.0) * (level.y * dive + level.z * horn + level.w * st.beat_d + more.x * hum);
        Push[MOUNT * N + s] += vec4f(push, 0.0, 0.0, 0.0);
        Heard[HULL * N + s] += push;             // the camera hears the push itself as well as the modes it rings
        Push[FIELD * N + s] += vec4f(0.0, 0.0, field - 1.0, 0.0);   // the rungs follow the field
    }
    st.pressure = v.pressure;
    st.light = v.light;
    st.bunch = bunch;
    st.front = front_b;
    Mine[0] = st;
}

fn inside(eye: vec3f) -> f32 { return 1.0 - smoothstep(0.4, 1.8, distance(eye, vec3f(0.0, 0.0, -1.79))); }

@compute @workgroup_size(1)
fn after() {
    let tick = i32(round(frame.eye.w * 96.0));
    var st = Mine[0];
    let law = {{STRIKE}}();
    let cap = arrayLength(&AudioEvents);
    let end = AudioBusMeta[0];
    let last = i32(arrayLength(&CameraTrack)) - 1;
    let a = inside(CameraTrack[clamp(tick, 0, last)].eye_time.xyz);
    let b = inside(CameraTrack[clamp(tick + 1, 0, last)].eye_time.xyz);
    let first = tick * i32(N);

    // Beat: which way each glass place faces, as one number (the push is taken along the diagonal x = y).
    var side: array<f32, 6>;
    for (var p = 0u; p < 6u; p++) {
        let at = {{PLACE}}(GLASS + p).xy;
        side[p] = (at.x + at.y) / length(at);
    }

    // Vent hiss voices (bright shell only, the opening's): one per ember strike of the last 90 ms, read back from
    // the log, at the glass place nearest the strike. A flash's kick (z = 100 m) is not a strike.
    var vent_start: array<i32, 64>;
    var vent_place: array<u32, 64>;
    var voices = 0u;
    for (var back = 1u; law.z > 0.0 && back <= cap && voices < 64u; back++) {
        let e = AudioEvents[(end + cap - back) % cap];
        let kind = e.meta_u.y & 0xffu;
        if kind == AUDIO_KIND_NONE || e.pos_time.w < f32(tick - 9) / 96.0 { break; }
        if kind != AUDIO_KIND_IMPACT || e.pos_time.z > 50.0 { continue; }
        var nearest = 0u;
        var best = 1e9;
        for (var p = 0u; p < 6u; p++) {
            let d = distance({{PLACE}}(GLASS + p).xyz, e.pos_time.xyz);
            if d < best { best = d; nearest = p; }
        }
        vent_start[voices] = i32(round(e.pos_time.w * RATE));
        vent_place[voices] = nearest;
        voices++;
    }

    for (var s = 0u; s < N; s++) {
        // Sound in a wall presses on it in proportion to its intensity. Before the vent hiss is added: the hiss is
        // gas, and the beat is the wall's.
        var force = 0.0;
        for (var p = 0u; p < 6u; p++) {
            let q = Heard[(GLASS + p) * N + s];
            force += q * q * side[p];
        }
        Beat[s] = force;
        if voices > 0u {
            var hiss_power: array<f32, 6>;
            for (var k = 0u; k < voices; k++) {
                let age = f32(first + i32(s) - vent_start[k]) / RATE;
                if age < 0.0 || age >= 0.09 { continue; }
                let e = law.z * law.y * smoothstep(0.003, 0.011, age) * exp(-53.0 * age) * (1.0 - smoothstep(0.063, 0.09, age));
                hiss_power[vent_place[k]] += e * e;
            }
            for (var p = 0u; p < 6u; p++) {
                if hiss_power[p] > 0.0 { Heard[(GLASS + p) * N + s] += sqrt(hiss_power[p]) * snd_band(&st.vent[p], 1500.0, 4400.0, RATE); }
            }
        }
        Heard[GLASS_MOUNT * N + s] *= mix(a, b, f32(s) / f32(N));
    }
    Mine[0] = st;
}
