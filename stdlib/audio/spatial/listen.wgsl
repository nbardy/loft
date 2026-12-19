// listen: what is heard at each place, carried to the camera's two ears.
//
// The streaming form of propagation.js. carry runs one thread per place. A
// place with w > 0 radiates through air at gain w: per ear, the arrival time
// of each emitted sample is laid down at knots (SUB per tick), inverted, and
// the place's history is read back with a cubic. That gives delay, Doppler,
// spreading, obstruction and head shadow with no pitch multiplier. A place
// with w < 0 is conducted: it reaches both ears at gain -w with no travel.
// mix sums the places per sample into AudioOutBlock and ends the tick: it
// clears Push and Heard.
//
// GATE(j, eye) -> [gain, cutoff Hz] says how much of place j reaches a listener
// at `eye`, and how dull: a door between the place and the ear. Gain multiplies
// the path; a cutoff above 0 adds two low-pass poles there (0 leaves the top
// alone). It applies to conducted places too, so a sound can pass from the air
// path to the structure as the listener leaves a room.
//
// Holes: PLACE(j) -> [x, y, z, w], MIC(eye) -> [reference m, obstruction 0..1],
// GATE(j, eye) -> [gain, cutoff Hz],
// PATH = stdlib::audio::spatial::propagation::arrival_path, PLACES, BLOCK, RATE, HZ.
{{BUS}}

const N: u32 = {{BLOCK}}u;
const P: u32 = {{PLACES}}u;
const RATE: f32 = f32({{RATE}});
const SUB: i32 = 4;                 // camera knots per tick
const SPAN: u32 = 4096u;            // samples of history per place: 29 m of travel

@group(1) @binding(0) var<storage, read> CameraTrack: array<CameraTrackRow>;
@group(2) @binding(0) var<storage, read_write> Heard: array<f32>;
@group(2) @binding(1) var<storage, read_write> Push: array<vec4f>;
@group(2) @binding(2) var<storage, read_write> Tape: array<f32>;
// Two rows per place, left then right: (knot index, head low-pass, wall pole, glass pole).
// A conducted place keeps its gate's two low-pass states in the left row's y and z.
@group(2) @binding(3) var<storage, read_write> Ears: array<vec4f>;
@group(2) @binding(4) var<storage, read_write> Carried: array<vec2f>;   // place, sample
@group(2) @binding(5) var<storage, read_write> AudioOutBlock: array<vec2f>;

struct Knot { arrive: vec2f, shadow: vec2f, gain: f32, pole: f32 }

// The path from a point to the ears for the sample emitted at knot q.
// Arrival is in samples from the start of this block.
fn knot(j: u32, at: vec3f, q: i32, first: i32) -> Knot {
    let step = i32(N) / SUB;
    let s = q * step;
    let last = i32(arrayLength(&CameraTrack)) - 1;
    let tick = f32(s) / f32(N);
    let i0 = clamp(i32(floor(tick)), 0, last);
    let i1 = min(i0 + 1, last);
    let u = clamp(tick - f32(i0), 0.0, 1.0);
    let a = CameraTrack[i0];
    let b = CameraTrack[i1];
    let eye = mix(a.eye_time.xyz, b.eye_time.xyz, u);
    let d = at - eye;
    let rel = vec3f(dot(d, mix(a.right_flags.xyz, b.right_flags.xyz, u)),
                    dot(d, mix(a.up_near.xyz, b.up_near.xyz, u)),
                    dot(d, mix(a.fwd_fov.xyz, b.fwd_fov.xyz, u)));
    let mic = {{MIC}}(eye);
    let path = {{PATH}}(rel, mic.y, mic.x);
    let far = max(0.175, length(rel));
    let side = rel.x / far;
    let rear = 1.0 - 0.28 * max(0.0, -rel.z / far);
    var k: Knot;
    k.arrive = vec2f(f32(s - first)) + path.xy * RATE;
    k.shadow = rear * vec2f(0.77 - 0.49 * side, 0.77 + 0.49 * side);
    let gate = {{GATE}}(j, eye);
    k.gain = path.z * gate.x;
    k.pole = 1.0 - exp(-6.2831855 * path.w / RATE);
    if gate.y > 0.0 { k.pole = min(k.pole, 1.0 - exp(-6.2831855 * gate.y / RATE)); }
    return k;
}

fn tape(j: u32, sample: i32, newest: i32) -> f32 {
    if sample > newest || sample <= newest - i32(SPAN) { return 0.0; }
    return Tape[j * SPAN + (bitcast<u32>(sample) & (SPAN - 1u))];
}

@compute @workgroup_size(1)
fn carry(@builtin(global_invocation_id) gid: vec3u) {
    let j = gid.x;
    if j >= P { return; }
    let first = i32(round(frame.eye.w * f32({{HZ}}))) * i32(N);
    let newest = first + i32(N) - 1;
    let step = i32(N) / SUB;
    let place = {{PLACE}}(j);
    if place.w <= 0.0 {
        // Conducted: no travel. The gate is taken at both ends of the tick and interpolated.
        let last = i32(arrayLength(&CameraTrack)) - 1;
        let tick = first / i32(N);
        let ga = {{GATE}}(j, CameraTrack[clamp(tick, 0, last)].eye_time.xyz);
        let gb = {{GATE}}(j, CameraTrack[clamp(tick + 1, 0, last)].eye_time.xyz);
        let state = Ears[2u * j];
        var one = state.y;
        var two = state.z;
        for (var s = 0u; s < N; s++) {
            let g = mix(ga, gb, f32(s) / f32(N));
            var v = Heard[j * N + s];
            if g.y > 0.0 {
                let pole = 1.0 - exp(-6.2831855 * g.y / RATE);
                one += pole * (v - one);
                two += pole * (one - two);
                v = two;
            } else {
                // Keep the filter's memory on the signal so it engages without a step.
                one = v;
                two = v;
            }
            Carried[j * N + s] = vec2f(-place.w * g.x * v);
        }
        Ears[2u * j] = vec4f(state.x, one, two, state.w);
        return;
    }
    for (var s = 0u; s < N; s++) {
        Tape[j * SPAN + (bitcast<u32>(first + i32(s)) & (SPAN - 1u))] = Heard[j * N + s];
    }
    for (var ear = 0u; ear < 2u; ear++) {
        let state = Ears[2u * j + ear];
        var q = i32(state.x);
        var lp = state.y;
        var wall = state.z;
        var glass = state.w;
        var a = knot(j, place.xyz, q, first);
        var b = knot(j, place.xyz, q + 1, first);
        for (var s = 0u; s < N; s++) {
            let t = f32(s);
            // A nonmonotone arrival (a supersonic path) would stall here; 64 knots is 160 ms.
            for (var guard = 0; guard < 64 && t >= b.arrive[ear]; guard++) {
                q++;
                a = b;
                b = knot(j, place.xyz, q + 1, first);
            }
            let u = (t - a.arrive[ear]) / max(b.arrive[ear] - a.arrive[ear], 1e-3);
            let p = f32(q * step - first) + u * f32(step);
            let whole = floor(p);
            let x = p - whole;
            let at = first + i32(whole);
            let s0 = tape(j, at - 1, newest);
            let s1 = tape(j, at, newest);
            let s2 = tape(j, at + 1, newest);
            let s3 = tape(j, at + 2, newest);
            let source = s1 + 0.5 * x * (s2 - s0 + x * (2.0 * s0 - 5.0 * s1 + 4.0 * s2 - s3 + x * (3.0 * (s1 - s2) + s3 - s0)));
            let pole = mix(a.pole, b.pole, u);
            wall += pole * (source - wall);
            glass += pole * (wall - glass);
            // Low frequencies wrap round the head; highs are shadowed on the far side.
            lp += 0.145 * (glass - lp);
            let v = place.w * mix(a.gain, b.gain, u) * (lp + (glass - lp) * mix(a.shadow[ear], b.shadow[ear], u));
            if ear == 0u { Carried[j * N + s].x = v; } else { Carried[j * N + s].y = v; }
        }
        Ears[2u * j + ear] = vec4f(f32(q), lp, wall, glass);
    }
}

@compute @workgroup_size(64)
fn end_tick(@builtin(global_invocation_id) gid: vec3u) {
    let s = gid.x;
    if s >= N { return; }
    var sum = vec2f(0.0);
    for (var j = 0u; j < P; j++) {
        sum += Carried[j * N + s];
        Heard[j * N + s] = 0.0;
        Push[j * N + s] = vec4f(0.0);
    }
    AudioOutBlock[s] = sum;
}
