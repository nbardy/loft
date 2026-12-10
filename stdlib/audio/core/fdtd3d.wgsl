// Each flow slot owns the positive x/y/z face of its cell. A negative
// material coefficient disables that cell/face; all other slots use SI units.
//
// Grid[0].w mode codes (100% backward compatible):
//   0 = passive / free-decay FDTD (Bilbao discrete energy dE <= 0)
//   1 = single coupled port (2-mass / primate larynx in PortState[0].y)
//   2 = single impulse / Green's-function port (Probes[step].w = PortState[0].y)
//   3 = multi-port injection (up to 8 ports via PortWeights[k].z -> PortState[1..2])
//       + trilinear moving probes (world +Y-up positions in PortState[3..5],
//       optional velocity in PortState[6].xyz when PortState[6].w > 0)
//   4 = multi-port injection with legacy indexed microphones (Grid[3].xyz)
@group(1) @binding(0) var<storage, read> Grid: array<vec4f>;
@group(1) @binding(1) var<storage, read> PortWeights: array<vec4f>;
@group(1) @binding(2) var<storage, read> WaveSlice: array<vec4f>;
@group(2) @binding(0) var<storage, read_write> Pressure: array<f32>;
@group(2) @binding(1) var<storage, read_write> Flow: array<vec4f>;
@group(2) @binding(2) var<storage, read_write> Material: array<vec4f>;
@group(2) @binding(3) var<storage, read_write> PortState: array<vec4f>;
@group(2) @binding(4) var<storage, read_write> Probes: array<vec4f>;
@group(2) @binding(5) var<storage, read_write> PortMidpoints: array<vec4f>;

fn cell_index(g: vec3u, n: vec3u) -> u32 {
    return g.x + n.x * (g.y + n.y * g.z);
}

fn multi_port_flow(slot: u32, fallback_q: f32) -> f32 {
    if arrayLength(&PortState) < 3u {
        return fallback_q;
    }
    let s = slot & 7u;
    let row = select(PortState[1], PortState[2], s >= 4u);
    let lane = s & 3u;
    if lane == 0u { return row.x; }
    if lane == 1u { return row.y; }
    if lane == 2u { return row.z; }
    return row.w;
}

fn sample_pressure_trilinear(world_p: vec3f, n: vec3u) -> f32 {
    let origin = select(vec3f(0.0), Grid[5].xyz, arrayLength(&Grid) > 5u);
    let dx = max(Grid[1].x, 1e-6);
    let max_coord = vec3f(n - vec3u(1u));
    let gc = clamp((world_p - origin) / dx + 0.5 * vec3f(n) - 0.5, vec3f(0.0), max_coord);
    let g0 = vec3u(floor(gc));
    let g1 = min(g0 + vec3u(1u), n - vec3u(1u));
    let f = clamp(gc - vec3f(g0), vec3f(0.0), vec3f(1.0));
    let wx = vec2f(1.0 - f.x, f.x);
    let wy = vec2f(1.0 - f.y, f.y);
    let wz = vec2f(1.0 - f.z, f.z);

    var sum_p = 0.0;
    var sum_w = 0.0;
    for (var dz = 0u; dz < 2u; dz += 1u) {
        let gz = select(g0.z, g1.z, dz == 1u);
        for (var dy = 0u; dy < 2u; dy += 1u) {
            let gy = select(g0.y, g1.y, dy == 1u);
            for (var dx_i = 0u; dx_i < 2u; dx_i += 1u) {
                let gx = select(g0.x, g1.x, dx_i == 1u);
                let idx = cell_index(vec3u(gx, gy, gz), n);
                if Material[idx].x >= 0.0 {
                    let w = wx[dx_i] * wy[dy] * wz[dz];
                    sum_p += w * Pressure[idx];
                    sum_w += w;
                }
            }
        }
    }
    return select(0.0, sum_p / sum_w, sum_w > 1e-6);
}

@compute @workgroup_size(8, 4, 4)
fn advance_flow(@builtin(global_invocation_id) g: vec3u) {
    let n = vec3u(Grid[0].xyz);
    if any(g >= n) { return; }
    let i = cell_index(g, n);
    // These lanes gather the old pressure before any prediction overwrites it.
    if Grid[0].w != 0.0 && i < arrayLength(&PortWeights) {
        PortMidpoints[i] = vec4f(Pressure[u32(PortWeights[i].x)], 0.0, 0.0, 0.0);
    }
    let loss = Material[i].yzw;
    if all(loss < vec3f(0.0)) {
        Flow[i] = vec4f(0.0);
        return;
    }
    let offset = vec3u(1u, n.x, n.x * n.y);
    let next = min(g + vec3u(1u), n - vec3u(1u));
    let j = vec3u(i) + (next - g) * offset;
    let p = Pressure[i];
    let dp = vec3f(Pressure[j.x], Pressure[j.y], Pressure[j.z]) - p;
    let h_over_l = Grid[1].x * Grid[1].y / Grid[1].w;
    let a = max(loss, vec3f(0.0));
    let u = ((1.0 - a) * Flow[i].xyz - h_over_l * dp) / (1.0 + a);
    Flow[i] = vec4f(select(vec3f(0.0), u, loss >= vec3f(0.0)), 0.0);
}

fn predicted_pressure(g: vec3u, n: vec3u, i: u32, old: f32) -> f32 {
    let a = Material[i].x;
    if a < 0.0 { return 0.0; }
    let offset = vec3u(1u, n.x, n.x * n.y);
    let j = i - min(g, vec3u(1u)) * offset;
    let incoming = select(vec3f(0.0), vec3f(Flow[j.x].x, Flow[j.y].y, Flow[j.z].z), g > vec3u(0u));
    let divergence = dot(incoming - Flow[i].xyz, vec3f(1.0));
    let d = Grid[1].x;
    let h_over_c = Grid[1].y * Grid[1].w * Grid[1].z * Grid[1].z / (d * d * d);
    return ((1.0 - a) * old + h_over_c * divergence) / (1.0 + a);
}

@compute @workgroup_size(8, 4, 4)
fn predict_pressure(@builtin(global_invocation_id) g: vec3u) {
    let n = vec3u(Grid[0].xyz);
    if any(g >= n) { return; }
    let i = cell_index(g, n);
    Pressure[i] = predicted_pressure(g, n, i, Pressure[i]);
    // The gather uses the saved pressure and immutable face flows. Reading
    // Pressure here would race with the other lanes' pressure updates.
    let k = i;
    if Grid[0].w != 0.0 && k < arrayLength(&PortWeights) {
        let j = u32(PortWeights[k].x);
        let port_g = vec3u(j % n.x, (j / n.x) % n.y, j / (n.x * n.y));
        let old = PortMidpoints[k].x;
        PortMidpoints[k] = vec4f(0.5 * (old + predicted_pressure(port_g, n, j, old)), 0.0, 0.0, 0.0);
    }
}

// One group owns all corrected cells. The barrier makes even a microphone
// placed on the port see committed pressure.
@compute @workgroup_size(32)
fn correct_pressure(@builtin(local_invocation_index) lane: u32) {
    let n = vec3u(Grid[0].xyz);
    let mode = u32(max(Grid[0].w + 0.5, 0.0));
    let d = Grid[1].x;
    let h_over_c = Grid[1].y * Grid[1].w * Grid[1].z * Grid[1].z / (d * d * d);
    let step = PortState[0];
    let multi_port = (mode == 3u) || (mode == 4u);
    for (var k = lane; k < arrayLength(&PortWeights); k += 32u) {
        let port = PortWeights[k];
        let i = u32(port.x);
        let a = Material[i].x;
        if a >= 0.0 {
            let q = select(step.y, multi_port_flow(u32(max(port.z, 0.0)), step.y), multi_port);
            Pressure[i] += h_over_c * port.y * q / (1.0 + a);
        }
    }
    storageBarrier();
    if lane == 0u {
        let out_idx = u32(max(step.x, 0.0));
        if out_idx < arrayLength(&Probes) {
            if mode == 3u && arrayLength(&PortState) >= 7u {
                let p0 = PortState[3];
                let p1 = PortState[4];
                let p2 = PortState[5];
                let s0 = select(0.0, sample_pressure_trilinear(p0.xyz, n), p0.w > 0.0);
                let s1 = select(0.0, sample_pressure_trilinear(p1.xyz, n), p1.w > 0.0);
                let s2 = select(0.0, sample_pressure_trilinear(p2.xyz, n), p2.w > 0.0);
                Probes[out_idx] = vec4f(s0, s1, s2, PortState[1].x);
                let vel = PortState[6];
                if vel.w > 0.0 {
                    let dp = vel.xyz * Grid[1].y;
                    PortState[3] = vec4f(p0.xyz + dp, p0.w);
                    PortState[4] = vec4f(p1.xyz + dp, p1.w);
                    PortState[5] = vec4f(p2.xyz + dp, p2.w);
                }
            } else {
                let mic = vec3u(Grid[3].xyz);
                Probes[out_idx] = vec4f(
                    Pressure[mic.x],
                    Pressure[mic.y],
                    Pressure[mic.z],
                    select(PortState[3].y, step.y, mode == 2u),
                );
            }
        }
        PortState[0].x = step.x + 1.0;
    }
}

struct SliceVertex {
    @builtin(position) clip: vec4f,
    @location(0) uv: vec2f,
}

@vertex
fn wave_slice_vertex(@builtin(vertex_index) i: u32) -> SliceVertex {
    let uv = vec2f(f32((i << 1u) & 2u), f32(i & 2u));
    return SliceVertex(vec4f(uv * vec2f(2.0, -2.0) + vec2f(-1.0, 1.0), 0.0, 1.0), uv);
}

@fragment
fn wave_slice_fragment(in: SliceVertex) -> @location(0) vec4f {
    let slice_header = WaveSlice[0];
    let n = max(vec2u(slice_header.xy), vec2u(1u));
    let g = min(vec2u(in.uv * vec2f(n)), n - 1u);
    let row = WaveSlice[1u + g.x + n.x * g.y];
    let a = 1.0 - exp(-abs(row.x) / max(slice_header.z, 0.001));
    let air = mix(vec3f(0.018, 0.028, 0.041),
                  select(vec3f(0.01, 0.57, 0.94), vec3f(1.0, 0.32, 0.06), row.x > 0.0), a);
    let wall = mix(vec3f(0.045, 0.05, 0.064), vec3f(0.54, 0.60, 0.69), row.z);
    return vec4f(select(air, wall, row.y > 0.0), 1.0);
}
