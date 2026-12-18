// The cabin's sources: everything in interior.loft that is a time function rather than a body. One thread per tick (the
// opening's pattern, ../opening.wgsl). It reads the `Cues` table (cut/score.js writes it from timeline.json) and writes
//   - strikes into the event log: the sign's starter clicks and the catch's ping, the lever's detents and its hard stop;
//   - pushes: the throat wheel (the film's, ../opening.wgsl `sources`, frozen controls), the combustion rumble, the ballast hum,
//     the discharge pulses, the hull thunk at the lever's stop; and Heard: the lever's friction hiss, the hum's quasi-static part.
// Cues rows (v4), row 0 is [row count, 0, 0, 0]; times are seconds on the frame clock:
//   1 LEVEL  [1, t, tone level, 0]     knots, linear between, held outside: scales the wheel and the rumble
//   2 LAMP   [2, t, hum level, buzz level]    knots, the same rule
//   3 CLICK  [3, t, plate weight, tube weight]     a strike on the plate and/or the tube
//   4 LEVER  [4, t start, t stop, detents]       the lever's travel; speed 3 u^2 (u the fraction of the time): the travel is u^3
//   5 (unused)
//   6 STOP   [6, t, strike weight, hull push weight]    hard strike on the lever's tip and an 8 ms half-sine on the mount
{{BUS}}
{{NOISE}}

const N: u32 = 500u;
const RATE: f32 = 48000.0;
const HZ: f32 = 96.0;
const TAU: f32 = 6.2831855;
const MOUNT: u32 = 0u;
const HULL: u32 = 1u;
const THROAT: u32 = 2u;
const PLATE: u32 = 4u;
const TUBE: u32 = 5u;
const LEVER: u32 = 6u;
const BALLAST: u32 = 7u;
const K_LEVEL: f32 = 1.0;
const K_LAMP: f32 = 2.0;
const K_CLICK: f32 = 3.0;
const K_LEVER: f32 = 4.0;
const K_STOP: f32 = 6.0;
const MAINS_HZ: u32 = 120u;          // magnetostriction doubles the 60 Hz mains

// One row of state (interior.loft `MineRow`): the wheel's phase, the frozen flux, and a band-noise filter per noise source.
struct Source {
    wheel: f32, flux: f32, tremor: f32, started: u32,
    rumble: SndBand, sub: SndBand, valve: SndBand, fric: SndBand, buzz: SndBand,
}

@group(1) @binding(0) var<storage, read> Cues: array<vec4f>;
@group(2) @binding(0) var<storage, read_write> AudioEvents: array<AudioEvent>;
@group(2) @binding(1) var<storage, read_write> AudioBusMeta: array<u32>;
@group(2) @binding(2) var<storage, read_write> Mine: array<Source>;
@group(2) @binding(3) var<storage, read_write> Push: array<vec4f>;
@group(2) @binding(4) var<storage, read_write> Heard: array<f32>;

fn hash01(a: u32, b: u32) -> f32 { return f32(snd_hash2(a, b) >> 8u) / 16777216.0; }

fn strike(end: ptr<function, u32>, pos: vec3f, idx: i32, impulse: f32, contact: f32, id: u32) {
    let cap = arrayLength(&AudioEvents);
    // The time field is the sample's own: ring rounds it back to the sample, so an event lands on exactly this sample.
    AudioEvents[*end] = AudioEvent(vec4f(pos, f32(idx) / RATE), vec4f(0.0, 0.0, 0.0, impulse), vec4f(contact, 0.0, 0.0, 0.0),
                                   vec4u(id, AUDIO_KIND_IMPACT, 0u, 0u));
    *end = (*end + 1u) % cap;
}

// Knots of one kind, linear between, the first value held before and the last after; zero if the kind has no rows.
// Rows of a kind are in time order (the driver writes them so).
fn knots(kind: f32, t: f32, count: u32) -> vec2f {
    var before = vec3f(0.0);
    var after = vec3f(0.0);
    var has_before = false;
    var has_after = false;
    for (var k = 1u; k <= count; k++) {
        let c = Cues[k];
        if c.x != kind { continue; }
        if c.y <= t { before = c.yzw; has_before = true; }
        else if !has_after { after = c.yzw; has_after = true; }
    }
    if !has_before { return select(vec2f(0.0), after.yz, has_after); }
    if !has_after { return before.yz; }
    return mix(before.yz, after.yz, (t - before.x) / max(after.x - before.x, 1e-6));
}

@compute @workgroup_size(1)
fn sources() {
    let tick = i32(round(frame.eye.w * HZ));
    let first = tick * i32(N);
    let count = u32(Cues[0].x);
    let tone = {{TONE}}();         // [wheel gain, rumble gain, hull pickup weight]
    let lamp = {{LAMP}}();         // [hum gain, buzz gain, direct hum gain, click impulse per weight]
    let lever = {{LEVER}}();       // [friction gain, detent impulse per unit speed, stop impulse per weight, stop push per weight]
    let ctl = {{CONTROL}}();       // [heat, pressure, thrust, flux]: the ship's controls frozen at the cut
    let contact = {{CONTACT}}();   // [click on plate, click on tube, detent, stop] contact times s
    var st = Mine[0];
    if st.started == 0u {
        st.started = 1u;
        st.sub.seed = 483u; st.valve.seed = 193u;       // film.js renderRest: low = band(483, 21, 106), valve = band(193, 99, 721)
        st.rumble.seed = 0x1a1u; st.fric.seed = 0x1a2u; st.buzz.seed = 0x1a3u;
    }

    // ---- Strikes whose sample falls in this tick.
    var end = AudioBusMeta[0];
    for (var k = 1u; k <= count; k++) {
        let c = Cues[k];
        if c.x == K_CLICK {
            let idx = i32(round(c.y * RATE));
            if idx >= first && idx < first + i32(N) {
                if c.z > 0.0 { strike(&end, {{PLATE_STRIKE}}(0.15 + 0.7 * hash01(k, 1u), 0.25 + 0.5 * hash01(k, 2u)), idx, lamp.w * c.z, contact.x, k); }
                if c.w > 0.0 { strike(&end, {{TUBE_STRIKE}}(TAU * hash01(k, 3u), 0.1 + 0.8 * hash01(k, 4u)), idx, lamp.w * c.w, contact.y, k + 64u); }
            }
        } else if c.x == K_LEVER {
            // Detent d of D sits at the fraction d / (D + 1) of the travel; the travel is u^3, so at u = x^(1/3), where the speed is 3 u^2.
            let detents = u32(c.w + 0.5);
            for (var d = 1u; d <= detents; d++) {
                let u = pow(f32(d) / f32(detents + 1u), 0.33333334);
                let idx = i32(round((c.y + u * (c.z - c.y)) * RATE));
                if idx >= first && idx < first + i32(N) {
                    strike(&end, {{LEVER_STRIKE}}(0.1 + 0.15 * hash01(k, 10u + d)), idx, lever.y * 3.0 * u * u, contact.z, k + 128u + d);
                }
            }
        } else if c.x == K_STOP {
            let idx = i32(round(c.y * RATE));
            if idx >= first && idx < first + i32(N) { strike(&end, {{LEVER_STRIKE}}(0.97), idx, lever.z * c.z, contact.w, k + 192u); }
        }
    }
    AudioBusMeta[0] = end;

    // ---- The tick's samples.
    let load = smoothstep(0.05, 0.86, ctl.y);
    let power = smoothstep(0.001, 0.14, ctl.z);
    let breath = min(1.0, ctl.x * 2.6 + 1.6 * ctl.w);
    let filling = 0.21 + 0.58 * breath + 0.39 * load + 0.23 * power;      // film.js renderRest with the camera outside the chamber
    for (var s = 0u; s < N; s++) {
        let idx = first + i32(s);
        let t = f32(idx) / RATE;
        let ip = u32(max(idx, 0));
        let level = knots(K_LEVEL, t, count).x;

        // The throat wheel (opening.wgsl): its drive pushes the keel and frame modes, and its unresonated share is heard directly.
        let sub_now = snd_band(&st.sub, 21.0, 106.0, RATE);
        let mid_now = snd_band(&st.valve, 99.0, 721.0, RATE);
        st.wheel += TAU / RATE * (31.2 + 9.4 * load + 6.0 * ctl.x + 23.0 * power + 0.55 * sub_now);
        let stroke = smoothstep(0.31, 0.98, sin(st.wheel + 0.046 * sin(0.33 * st.wheel))) - 0.252;
        let drive = filling * (stroke + 0.29 * sub_now) + 0.46 * ctl.w * mid_now;
        Push[THROAT * N + s].x += level * tone.x * drive;
        Heard[HULL * N + s] += level * tone.x * 0.052 * drive / tone.z;
        // Combustion rumble, 20 to 120 Hz, at the heat.
        Push[MOUNT * N + s].x += level * tone.y * ctl.x * snd_band(&st.rumble, 20.0, 120.0, RATE);

        // The lamp. Phases are whole-sample integers mod the period, so a harmonic never drifts in f32.
        let on = knots(K_LAMP, t, count);
        let ph1 = f32((ip * MAINS_HZ) % 48000u) / 48000.0;
        let ph2 = f32((ip * 2u * MAINS_HZ) % 48000u) / 48000.0;
        let ph3 = f32((ip * 3u * MAINS_HZ) % 48000u) / 48000.0;
        // 120 Hz, 240 Hz at -8 dB, 360 Hz at -14 dB.
        let hum = sin(TAU * ph1) + 0.398 * sin(TAU * ph2 + 0.7) + 0.200 * sin(TAU * ph3 + 1.9);
        Push[PLATE * N + s].x += lamp.x * on.x * hum;
        Heard[BALLAST * N + s] += lamp.z * on.x * hum;
        // One discharge pulse per mains half-cycle: ~0.35 ms of 1 to 4 kHz noise, each a little different in strength.
        let cycle = (ip * MAINS_HZ) / 48000u;
        let pulse = exp(-ph1 / 0.042) * smoothstep(0.0, 0.01, ph1) * (0.7 + 0.6 * hash01(cycle, 7u));
        Push[TUBE * N + s].x += lamp.y * on.y * pulse * snd_band(&st.buzz, 1000.0, 4000.0, RATE);

        // The lever: friction hiss follows its speed; at the stop the hull is pushed by an 8 ms half-sine.
        var speed = 0.0;
        var thunk = 0.0;
        for (var k = 1u; k <= count; k++) {
            let c = Cues[k];
            if c.x == K_LEVER && t >= c.y && t < c.z {
                let u = (t - c.y) / (c.z - c.y);
                speed = 3.0 * u * u * (1.0 - smoothstep(c.z - 0.004, c.z, t));   // the last 4 ms brake to rest, not a step
            }
            if c.x == K_STOP && t >= c.y && t < c.y + 0.008 { thunk += c.w * lever.w * sin(3.14159265 * (t - c.y) / 0.008); }
        }
        Heard[LEVER * N + s] += lever.x * speed * snd_band(&st.fric, 800.0, 3000.0, RATE);
        Push[MOUNT * N + s].x += thunk;
    }
    Mine[0] = st;
}
