// SPDX-License-Identifier: Apache-2.0
// A continuum pressure field on the crowd's own grid. Each cell is fed by the
// soldiers over a comfortable 5 per 2 m cell, spreads to its four neighbours
// and decays 8 % a sweep. Blocked ground (where the scene's terrain pushes
// soldiers out) holds a fixed high pressure, so the crowd flows round it.
// The field is state: it persists and relaxes two sweeps a frame, there and back.
// It is a diffusion with a source, not a flow solver: it has no velocity.
{{ROWS}}
{{FIELD}}

const GRID_W: u32 = {{GRID_W}}u;
const GRID_H: u32 = {{GRID_H}}u;
@group(1) @binding(0) var<storage, read> CrowdCells: array<u32>;
@group(1) @binding(1) var<storage, read_write> CrowdPressure: array<u32>;
@group(1) @binding(2) var<storage, read_write> CrowdPressureNext: array<u32>;

fn pressure_cell(i: u32) -> vec2i { return vec2i(i32(i % GRID_W), i32(i / GRID_W)); }
fn pressure_index(c: vec2i) -> u32 {
    let q = clamp(c, vec2i(0), vec2i(i32(GRID_W) - 1, i32(GRID_H) - 1));
    return u32(q.y) * GRID_W + u32(q.x);
}
fn pressure_sweep(i: u32, old: f32, around: f32) -> f32 {
    let F = crowd_field();
    let centre = F.grid_origin + (vec2f(pressure_cell(i)) + 0.5) * F.cell;
    if length(crowd_terrain(centre, crowd_time()).push) > 0.5 * F.cell { return 8.0; }
    let crush = max(f32(CrowdCells[i] & 0xffffu) - 5.0, 0.0);
    return 0.92 * 0.2 * (old + around) + 0.25 * crush;
}
@compute @workgroup_size(64) fn crowd_pressure_a(@builtin(global_invocation_id) gid: vec3u) {
    let i = gid.x;
    if i >= GRID_W * GRID_H { return; }
    let c = pressure_cell(i);
    let around = bitcast<f32>(CrowdPressure[pressure_index(c + vec2i(1, 0))]) + bitcast<f32>(CrowdPressure[pressure_index(c - vec2i(1, 0))])
               + bitcast<f32>(CrowdPressure[pressure_index(c + vec2i(0, 1))]) + bitcast<f32>(CrowdPressure[pressure_index(c - vec2i(0, 1))]);
    CrowdPressureNext[i] = bitcast<u32>(pressure_sweep(i, bitcast<f32>(CrowdPressure[i]), around));
}
@compute @workgroup_size(64) fn crowd_pressure_b(@builtin(global_invocation_id) gid: vec3u) {
    let i = gid.x;
    if i >= GRID_W * GRID_H { return; }
    let c = pressure_cell(i);
    let around = bitcast<f32>(CrowdPressureNext[pressure_index(c + vec2i(1, 0))]) + bitcast<f32>(CrowdPressureNext[pressure_index(c - vec2i(1, 0))])
               + bitcast<f32>(CrowdPressureNext[pressure_index(c + vec2i(0, 1))]) + bitcast<f32>(CrowdPressureNext[pressure_index(c - vec2i(0, 1))]);
    CrowdPressure[i] = bitcast<u32>(pressure_sweep(i, bitcast<f32>(CrowdPressureNext[i]), around));
}
