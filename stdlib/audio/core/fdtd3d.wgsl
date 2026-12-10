// Each flow slot owns the positive x/y/z face of its cell. A negative
// material coefficient disables that cell/face; all other slots use SI units.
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

@compute @workgroup_size(8, 4, 4)
fn advance_flow(@builtin(global_invocation_id) g: vec3u) {
    let n = vec3u(Grid[0].xyz);
    if any(g >= n) { return; }
    let i = cell_index(g, n);
    // These lanes gather the old pressure before any prediction overwrites it.
    if Grid[0].w != 0 && i < arrayLength(&PortWeights) {
        PortMidpoints[i] = vec4f(Pressure[u32(PortWeights[i].x)], 0, 0, 0);
    }
    let loss = Material[i].yzw;
    if all(loss < vec3f(0)) {
        Flow[i] = vec4f(0);
        return;
    }
    let offset = vec3u(1, n.x, n.x * n.y);
    let next = min(g + vec3u(1), n - vec3u(1));
    let j = vec3u(i) + (next - g) * offset;
    let p = Pressure[i];
    let dp = vec3f(Pressure[j.x], Pressure[j.y], Pressure[j.z]) - p;
    let h_over_l = Grid[1].x * Grid[1].y / Grid[1].w;
    let a = max(loss, vec3f(0));
    let u = ((1.0 - a) * Flow[i].xyz - h_over_l * dp) / (1.0 + a);
    Flow[i] = vec4f(select(vec3f(0), u, loss >= vec3f(0)), 0);
}

fn predicted_pressure(g: vec3u, n: vec3u, i: u32, old: f32) -> f32 {
    let a = Material[i].x;
    if a < 0 { return 0; }
    let offset = vec3u(1, n.x, n.x * n.y);
    let j = i - min(g, vec3u(1)) * offset;
    let incoming = select(vec3f(0), vec3f(Flow[j.x].x, Flow[j.y].y, Flow[j.z].z), g > vec3u(0));
    let divergence = dot(incoming - Flow[i].xyz, vec3f(1));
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
    if Grid[0].w != 0 && k < arrayLength(&PortWeights) {
        let j = u32(PortWeights[k].x);
        let port_g = vec3u(j % n.x, (j / n.x) % n.y, j / (n.x * n.y));
        let old = PortMidpoints[k].x;
        PortMidpoints[k] = vec4f(0.5 * (old + predicted_pressure(port_g, n, j, old)), 0, 0, 0);
    }
}

// One group owns all corrected cells. The barrier makes even a microphone
// placed on the port see committed pressure.
@compute @workgroup_size(32)
fn correct_pressure(@builtin(local_invocation_index) lane: u32) {
    let d = Grid[1].x;
    let h_over_c = Grid[1].y * Grid[1].w * Grid[1].z * Grid[1].z / (d * d * d);
    let step = PortState[0];
    for (var k = lane; k < arrayLength(&PortWeights); k += 32u) {
        let port = PortWeights[k];
        let i = u32(port.x);
        let a = Material[i].x;
        if a >= 0 { Pressure[i] += h_over_c * port.y * step.y / (1.0 + a); }
    }
    storageBarrier();
    if lane == 0u {
        let mic = vec3u(Grid[3].xyz);
        Probes[u32(step.x)] = vec4f(Pressure[mic.x], Pressure[mic.y], Pressure[mic.z],
            select(PortState[3].y, step.y, Grid[0].w == 2));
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
    return SliceVertex(vec4f(uv * vec2f(2, -2) + vec2f(-1, 1), 0, 1), uv);
}

@fragment
fn wave_slice_fragment(in: SliceVertex) -> @location(0) vec4f {
    let slice_header = WaveSlice[0];
    let n = max(vec2u(slice_header.xy), vec2u(1));
    let g = min(vec2u(in.uv * vec2f(n)), n - 1u);
    let row = WaveSlice[1u + g.x + n.x * g.y];
    let a = 1.0 - exp(-abs(row.x) / max(slice_header.z, 0.001));
    let air = mix(vec3f(0.018, 0.028, 0.041),
                  select(vec3f(0.01, 0.57, 0.94), vec3f(1, 0.32, 0.06), row.x > 0), a);
    let wall = mix(vec3f(0.045, 0.05, 0.064), vec3f(0.54, 0.60, 0.69), row.z);
    return vec4f(select(air, wall, row.y > 0), 1);
}
