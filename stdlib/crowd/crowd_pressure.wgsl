// SPDX-License-Identifier: Apache-2.0
// A continuum pressure field on the crowd's own grid. Each cell is fed by the
// soldiers over a comfortable 5 per 2 m cell, spreads to its four neighbours
// and decays 8 % a sweep. Blocked ground holds the pressure of a cell at about
// twice that density, so the crowd keeps half a metre off it and flows round.
// The field is state: it persists and relaxes two sweeps a frame, there and
// back, and starts from zero on a frame that does not follow the last.
// It is a diffusion with a source, not a flow solver: it has no velocity.
{{ROWS}}
{{FIELD}}

const GRID_W: u32 = {{GRID_W}}u;
const GRID_H: u32 = {{GRID_H}}u;
@group(1) @binding(0) var<storage, read> CrowdCells: array<u32>;
@group(1) @binding(1) var<storage, read_write> CrowdPressure: array<u32>;
@group(1) @binding(2) var<storage, read_write> CrowdPressureNext: array<u32>;
@group(1) @binding(3) var<storage, read> CrowdClock: array<u32>;

const PRESSURE_WALL: f32 = 3.0;
// Each sweep moves a cell a quarter of the way to its relaxed value. The field
// then settles to the same place but takes about a second to follow the crowd,
// so one soldier crossing a cell edge moves his neighbours 3 cm, not 12.
const PRESSURE_EASE: f32 = 0.25;
// Blocked ground is ground no soldier can stand on: nothing the terrain moves
// lands on the cell's centre. Solve q + push(q) = centre by fixed point. Where
// the terrain only squeezes a band aside the solve converges and the cell is
// open; where it clears ground (a channel, the far side of a wall) there is no
// such q. Calling every cell the terrain moves "blocked" walled off the whole
// squeezed band, 28 m wide through Stormwall's vanguard.
fn pressure_blocked(centre: vec2f, t: f32, cell: f32) -> bool {
    var q = centre;
    for (var i = 0; i < 4; i++) { q = centre - crowd_terrain(q, t).push; }
    return distance(q + crowd_terrain(q, t).push, centre) > 0.5 * cell;
}

fn pressure_cell(i: u32) -> vec2i { return vec2i(i32(i % GRID_W), i32(i / GRID_W)); }
fn pressure_index(c: vec2i) -> u32 {
    let q = clamp(c, vec2i(0), vec2i(i32(GRID_W) - 1, i32(GRID_H) - 1));
    return u32(q.y) * GRID_W + u32(q.x);
}
fn pressure_sweep(i: u32, old: f32, around: f32) -> f32 {
    let F = crowd_field();
    let centre = F.grid_origin + (vec2f(pressure_cell(i)) + 0.5) * F.cell;
    if pressure_blocked(centre, crowd_time(), F.cell) { return PRESSURE_WALL; }
    let crush = max(f32(CrowdCells[i] & 0xffffu) - 5.0, 0.0);
    return mix(old, 0.92 * 0.2 * (old + around) + 0.25 * crush, PRESSURE_EASE);
}
@compute @workgroup_size(64) fn crowd_pressure_a(@builtin(global_invocation_id) gid: vec3u) {
    let i = gid.x;
    if i >= GRID_W * GRID_H { return; }
    let c = pressure_cell(i);
    let around = bitcast<f32>(CrowdPressure[pressure_index(c + vec2i(1, 0))]) + bitcast<f32>(CrowdPressure[pressure_index(c - vec2i(1, 0))])
               + bitcast<f32>(CrowdPressure[pressure_index(c + vec2i(0, 1))]) + bitcast<f32>(CrowdPressure[pressure_index(c - vec2i(0, 1))]);
    // A field left by another time is not this frame's past.
    let fresh = CrowdClock[1] != 0u;
    CrowdPressureNext[i] = bitcast<u32>(pressure_sweep(i, select(bitcast<f32>(CrowdPressure[i]), 0.0, fresh), select(around, 0.0, fresh)));
}
@compute @workgroup_size(64) fn crowd_pressure_b(@builtin(global_invocation_id) gid: vec3u) {
    let i = gid.x;
    if i >= GRID_W * GRID_H { return; }
    let c = pressure_cell(i);
    let around = bitcast<f32>(CrowdPressureNext[pressure_index(c + vec2i(1, 0))]) + bitcast<f32>(CrowdPressureNext[pressure_index(c - vec2i(1, 0))])
               + bitcast<f32>(CrowdPressureNext[pressure_index(c + vec2i(0, 1))]) + bitcast<f32>(CrowdPressureNext[pressure_index(c - vec2i(0, 1))]);
    CrowdPressure[i] = bitcast<u32>(pressure_sweep(i, bitcast<f32>(CrowdPressureNext[i]), around));
}
