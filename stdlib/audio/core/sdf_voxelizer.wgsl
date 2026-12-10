// Linked after the FDTD declarations and an anatomy distance function.
// Full cells avoid cut-cell slivers and keep the checked uniform-grid CFL.
fn world_cell(g: vec3u, n: vec3u) -> vec3f {
    return (vec3f(g) + 0.5 - 0.5 * vec3f(n)) * Grid[1].x;
}

fn medium(g: vec3u, n: vec3u) -> vec2f {
    if Grid[4].w > 0 { return vec2f(-1, 0); }
    return scene_air(world_cell(g, n), Grid[2].x, Grid[2].y);
}

fn sponge(g: vec3f, n: vec3u) -> f32 {
    let edge = min(g, vec3f(n) - g);
    let exterior_edge = select(min(edge.x, min(edge.y, edge.z)), f32(n.x) - g.x, Grid[4].w > 0);
    let depth = clamp(1.0 - exterior_edge / select(6.0, 10.0, Grid[4].w > 0), 0, 1);
    return Grid[4].x * depth * depth * depth;
}

@compute @workgroup_size(8, 4, 4)
fn voxelize(@builtin(global_invocation_id) g: vec3u) {
    let n = vec3u(Grid[0].xyz);
    if any(g >= n) { return; }
    let i = cell_index(g, n);
    let xyz = vec3f(g) + 0.5;
    let cell = medium(g, n);
    if cell.x >= 0 {
        Material[i] = vec4f(-1);
        return;
    }
    var face_loss = vec3f(-1);
    var wall_loss = 0.0;
    for (var axis = 0u; axis < 3u; axis += 1u) {
        var offset = vec3u(0);
        offset[axis] = 1u;
        if g[axis] + 1u < n[axis] {
            if medium(g + offset, n).x < 0 {
                face_loss[axis] = 0.5 * Grid[1].y * sponge(xyz + 0.5 * vec3f(offset), n);
            } else {
                wall_loss += 1.0;
            }
        }
        if g[axis] > 0u {
            if medium(g - offset, n).x >= 0 { wall_loss += 1.0; }
        }
    }
    // A local resistive shunt into tissue. The hard surface itself has zero flux.
    let wall_sigma = select(Grid[4].y, Grid[4].z * Grid[4].y, cell.y > 0);
    let sigma = sponge(xyz, n) + wall_sigma * wall_loss;
    Material[i] = vec4f(0.5 * Grid[1].y * sigma, face_loss);
}
