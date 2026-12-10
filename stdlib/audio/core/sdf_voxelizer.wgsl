// Linked after fdtd3d.wgsl and an anatomy distance function (backward-compatible
// with tools/loft-verify/examples/{audio_loft_3d,audio_gorilla_fdtd}.rs).
// For standalone FramePass real-SDF voxelization with SCENE_DEPS/SCENE_AIR
// and one-shot GridState[0].initialized guard, use sdf_voxelizer_pass.wgsl.
//
// Backward-compatible Grid table ABI (8 x vec4f):
//   Grid[0..4]: unchanged (nx,ny,nz,mode), (dx,h,c,rho), (p0,p1,lung,prog),
//               (mic0,mic1,mic2,port_area), (sponge_sigma,wall_sigma,hard_factor,free_space)
//   Grid[5].xyz: world-space (+Y up) grid origin (default 0,0,0)
//   Grid[7]: (wall_sigma_hard, sponge_cells, crossover_hz, state_epoch)
fn world_cell(g: vec3u, n: vec3u) -> vec3f {
    var origin = vec3f(0.0);
    if arrayLength(&Grid) > 5u {
        origin = Grid[5].xyz;
    }
    return origin + (vec3f(g) + 0.5 - 0.5 * vec3f(n)) * Grid[1].x;
}

fn medium(g: vec3u, n: vec3u) -> vec2f {
    if Grid[4].w > 0.0 { return vec2f(-1.0, 0.0); }
    return scene_air(world_cell(g, n), Grid[2].x, Grid[2].y);
}

fn sponge(g: vec3f, n: vec3u) -> f32 {
    var ext7 = vec4f(0.0);
    if arrayLength(&Grid) > 7u {
        ext7 = Grid[7];
    }
    let free_space = Grid[4].w > 0.0;
    let edge = min(g, vec3f(n) - g);
    let exterior_edge = select(min(edge.x, min(edge.y, edge.z)), f32(n.x) - g.x, free_space);
    let default_cells = select(6.0, ext7.y, ext7.y > 0.5);
    let width = select(default_cells, 10.0, free_space);
    let depth = clamp(1.0 - exterior_edge / width, 0.0, 1.0);
    return Grid[4].x * depth * depth * depth;
}

@compute @workgroup_size(8, 4, 4)
fn voxelize(@builtin(global_invocation_id) g: vec3u) {
    let n = vec3u(Grid[0].xyz);
    if any(g >= n) { return; }
    let i = cell_index(g, n);
    let xyz = vec3f(g) + 0.5;
    let cell = medium(g, n);
    if cell.x >= 0.0 {
        Material[i] = vec4f(-1.0);
        return;
    }
    var face_loss = vec3f(-1.0);
    var wall_loss = 0.0;
    for (var axis = 0u; axis < 3u; axis += 1u) {
        var offset = vec3u(0u);
        offset[axis] = 1u;
        if g[axis] + 1u < n[axis] {
            if medium(g + offset, n).x < 0.0 {
                face_loss[axis] = 0.5 * Grid[1].y * sponge(xyz + 0.5 * vec3f(offset), n);
            } else {
                wall_loss += 1.0;
            }
        }
        if g[axis] > 0u {
            if medium(g - offset, n).x >= 0.0 { wall_loss += 1.0; }
        }
    }
    var ext7 = vec4f(0.0);
    if arrayLength(&Grid) > 7u {
        ext7 = Grid[7];
    }
    // A local resistive shunt into tissue/rock. The hard surface itself has zero flux.
    let hard_sigma = select(Grid[4].z * Grid[4].y, ext7.x, ext7.x > 0.0);
    let wall_sigma = select(Grid[4].y, hard_sigma, cell.y > 0.0);
    let sigma = sponge(xyz, n) + wall_sigma * wall_loss;
    Material[i] = vec4f(0.5 * Grid[1].y * sigma, face_loss);
}
