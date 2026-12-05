// Same table ABI as fdtd3d.wgsl. The port is a single invocation so its
// reductions, active sets and Newton commit have a deterministic order.
@group(1) @binding(0) var<storage, read> Grid: array<vec4f>;
@group(1) @binding(1) var<storage, read> PortWeights: array<vec4f>;
@group(2) @binding(2) var<storage, read_write> Material: array<vec4f>;
@group(2) @binding(3) var<storage, read_write> PortState: array<vec4f>;
@group(2) @binding(5) var<storage, read_write> PortMidpoints: array<vec4f>;

const MASS = vec3f(0.00017, 0.00013, 0.00095);
const DAMPING = vec3f(0.027, 0.024, 0.11);
const SPRING = vec3f(132, 113, 260);
const COUPLING = 57.0;
const CONTACT = vec3f(1350, 1550, 1950);
const REST_GAP = vec3f(0.00042, 0.00046, 0.00115);
// Opposite true-fold pressure forces let the pocket drive the upper mode.
const TRANSFORMER = vec3f(0.000180, -0.000048, 0.00012);
const POCKET_C = 0.000029 / (1.204 * 343.0 * 343.0);

fn hash_noise(x: u32) -> f32 {
    var k = x * 747796405u + 2891336453u;
    k = ((k >> ((k >> 28u) + 4u)) ^ k) * 277803737u;
    return 2.0 * f32((k >> 22u) ^ k) / 4294967295.0 - 1.0;
}

struct Valve {
    v: vec3f,
    x: vec3f,
    q: vec2f,
    Q: vec2f,
}

fn folds(x: vec3f, v: vec3f, drop: vec2f, h: f32) -> vec3f {
    let mh = MASS / h;
    let rhs = mh * v + TRANSFORMER * drop.xxy - SPRING * x
              - COUPLING * vec3f(x.x - x.y, x.y - x.x, 0);
    let diagonal = mh + DAMPING + h * (SPRING + vec3f(COUPLING, COUPLING, 0));
    let off = h * COUPLING;
    var next = vec3f(0);
    // Solve the small piecewise-linear convex contact problem exactly.
    // An active spring has force k min(g, 0), including at reverse drive.
    for (var mask = 0u; mask < 4u; mask += 1u) {
        let in_contact = (vec2u(mask) & vec2u(1, 2)) != vec2u(0);
        let k = select(vec2f(0), CONTACT.xy, in_contact);
        let a = diagonal.xy + h * k;
        let b = rhs.xy - k * (REST_GAP.xy + x.xy);
        let trial = vec2f(a.y * b.x + off * b.y, off * b.x + a.x * b.y) / (a.x * a.y - off * off);
        let gap = REST_GAP.xy + x.xy + h * trial;
        next.x = trial.x;
        next.y = trial.y;
        if all((gap < vec2f(0)) == in_contact) { break; }
    }
    next.z = rhs.z / diagonal.z;
    if REST_GAP.z + x.z + h * next.z < 0 {
        next.z = (rhs.z - CONTACT.z * (REST_GAP.z + x.z)) / (diagonal.z + h * CONTACT.z);
    }
    return next;
}

fn orifice(drop: f32, gap: f32, width: f32, old_q: f32, seed: u32) -> f32 {
    if gap <= 0 { return 0; }
    let area = width * gap;
    let reynolds = 2.0 * Grid[1].w * abs(old_q) / (0.0000181 * width);
    let gate = smoothstep(1800.0, 4200.0, reynolds);
    let r = 12.0 * 0.0000181 * 0.0032 / (area * gap * gap);
    let k = 0.5 * Grid[1].w * (1.0 + 0.27 * gate * hash_noise(seed)) / (area * area);
    return 2.0 * drop / (r + sqrt(r * r + 4.0 * k * abs(drop)));
}

fn evaluate(x: vec3f, v: vec3f, old_q: vec2f, drop: vec2f, h: f32, seed: u32) -> Valve {
    let vn = folds(x, v, drop, h);
    let xn = x + h * vn;
    let gap = REST_GAP + xn;
    let q = vec2f(orifice(drop.x, min(gap.x, gap.y), 0.029, old_q.x, seed),
                  orifice(drop.y, gap.z, 0.034, old_q.y, seed ^ 0x9e3779b9u));
    let sweep = TRANSFORMER * vn;
    return Valve(vn, xn, q, q + vec2f(sweep.x + sweep.y, sweep.z));
}

// Unknowns are the two pressure drops in Pa. Eliminating v' and Q in
// each evaluation leaves the pocket and same-step load equations.
fn residual(d: vec2f, valve: Valve, lung: f32, pv: f32, e: f32, z: f32, h: f32) -> vec2f {
    let p_next = lung - d.x;
    return vec2f(p_next - pv - (h / POCKET_C) * (valve.Q.x - valve.Q.y),
                 p_next - d.y - e - z * valve.Q.y);
}

@compute @workgroup_size(1)
fn solve_port() {
    let mode = u32(Grid[0].w);
    let step = PortState[0].x;
    let nxy = u32(Grid[0].x) * u32(Grid[0].y);
    let dx = Grid[1].x;
    let h = Grid[1].y;
    let c = Grid[1].z;
    let rho = Grid[1].w;
    let inv_h = h * rho * c * c / (dx * dx * dx);
    var e = 0.0;
    var z = 0.0;
    var invalid_port = false;
    for (var k = 0u; k < arrayLength(&PortWeights); k += 1u) {
        let port = PortWeights[k];
        let i = u32(port.x);
        if Material[i].x < 0 {
            invalid_port = true;
            continue;
        }
        e += port.y * PortMidpoints[i % nxy].x;
        z += 0.5 * port.y * port.y * inv_h / (1.0 + Material[i].x);
    }
    PortState[0] = vec4f(step, 0, e, z);
    if invalid_port {
        PortState[3].z += 1.0;
        return;
    }
    if mode == 1u { return; }
    if mode == 3u {
        let z0 = rho * c / Grid[3].w;
        let a = select(0.0, 1.0, step == 0);
        let q = (2.0 * sqrt(z0) * a - e) / (z0 + z);
        PortState[0].y = q;
        PortState[3].y = (e + (z - z0) * q) / (2.0 * sqrt(z0));
        return;
    }

    let old_p = PortState[1];
    let old_v = PortState[2];
    let old_q = vec2f(old_v.w, PortState[3].x);
    let lung = Grid[2].z;
    let seed = u32(step);
    var d = vec2f(lung - old_p.w, old_p.w - e - z * PortState[4].y);
    var valve = evaluate(old_p.xyz, old_v.xyz, old_q, d, h, seed);
    var r = residual(d, valve, lung, old_p.w, e, z, h);
    for (var iteration = 0u; iteration < 8u; iteration += 1u) {
        if max(abs(r.x), abs(r.y)) < 0.0003 { break; }
        let delta = max(vec2f(0.05), abs(d) * 0.0002);
        let dxp = d + vec2f(delta.x, 0);
        let dyp = d + vec2f(0, delta.y);
        let a = (residual(dxp, evaluate(old_p.xyz, old_v.xyz, old_q, dxp, h, seed),
                 lung, old_p.w, e, z, h) - r) / delta.x;
        let b = (residual(dyp, evaluate(old_p.xyz, old_v.xyz, old_q, dyp, h, seed),
                 lung, old_p.w, e, z, h) - r) / delta.y;
        let determinant = a.x * b.y - a.y * b.x;
        if !(abs(determinant) > 0.00001) { break; }
        let direction = vec2f(b.y * r.x - b.x * r.y, a.x * r.y - a.y * r.x) / determinant;
        var fraction = 1.0;
        for (var search = 0u; search < 6u; search += 1u) {
            let trial = d - fraction * direction;
            let candidate = evaluate(old_p.xyz, old_v.xyz, old_q, trial, h, seed);
            let err = residual(trial, candidate, lung, old_p.w, e, z, h);
            if dot(err, err) < dot(r, r) {
                d = trial;
                valve = candidate;
                r = err;
                break;
            }
            fraction *= 0.5;
        }
    }

    let error = max(abs(r.x), abs(r.y));
    let residual_work = h * abs(r.x * (valve.Q.x - valve.Q.y) + r.y * valve.Q.y);
    let energy_scale = 1e-8 + h * (abs(lung * valve.Q.x) + abs(e * valve.Q.y));
    if !(error <= 0.003 && residual_work <= 0.0002 * energy_scale) {
        // Leave the valve state uncommitted and record a failed solve for the host.
        PortState[3].z = PortState[3].z + 1.0;
        return;
    }
    PortState[0].y = valve.Q.y;
    PortState[1] = vec4f(valve.x, lung - d.x);
    PortState[2] = vec4f(valve.v, valve.q.x);
    PortState[3] = vec4f(valve.q.y, 0, PortState[3].z, max(PortState[3].w, error));
    PortState[4] = vec4f(valve.Q, d);
}
