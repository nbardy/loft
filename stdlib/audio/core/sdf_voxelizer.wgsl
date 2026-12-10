// FramePass-compatible 3D scene-SDF acoustic voxelizer (+Y up, SI metres).
// Links any scene's rendered .loft/.wgsl SDF via Loft's structured template holes
// (SCENE_DEPS, SCENE_AIR) with 0 LOC in crates/, implementing:
//   fn scene_air(world: vec3f, p0: f32, p1: f32) -> vec2f
// returning (air_sdf_m [< 0 = air, >= 0 = solid], hardness_or_bone [> 0 = hard]).
//
// Backward-compatible Grid table ABI (8 x vec4f):
//   Grid[0] = (nx, ny, nz, mode)
//   Grid[1] = (dx, h, c, rho)
//   Grid[2] = (p0, p1, lung_pa, progress)
//   Grid[3] = (mic0, mic1, mic2, port_area)
//   Grid[4] = (sponge_sigma, wall_sigma, hard_wall_factor, free_space)
//   Grid[5] = (origin_x, origin_y, origin_z, breathiness)
//   Grid[6] = (source_preset, base_pitch_hz, grit, effort)
//   Grid[7] = (wall_sigma_hard, sponge_cells, crossover_hz, state_epoch)

struct GridStateRow {
    initialized: atomic<u32>,
    epoch: atomic<u32>,
    wg_done: atomic<u32>,
    voxel_count: atomic<u32>,
}

@group(1) @binding(0) var<storage, read> Grid: array<vec4f>;
@group(2) @binding(0) var<storage, read_write> Material: array<vec4f>;
@group(2) @binding(1) var<storage, read_write> GridState: array<GridStateRow>;

{{SCENE_DEPS}}
{{SCENE_AIR}}

fn cell_index(g: vec3u, n: vec3u) -> u32 {
    return g.x + n.x * (g.y + n.y * g.z);
}

fn grid_origin() -> vec3f {
    if arrayLength(&Grid) > 5u {
        return Grid[5].xyz;
    }
    return vec3f(0.0);
}

fn grid_ext7() -> vec4f {
    if arrayLength(&Grid) > 7u {
        return Grid[7];
    }
    return vec4f(0.0);
}

// World-space (+Y up) centre of voxel g in an n-cell grid centred at Grid[5].xyz.
fn world_cell(g: vec3u, n: vec3u) -> vec3f {
    return grid_origin() + (vec3f(g) + 0.5 - 0.5 * vec3f(n)) * Grid[1].x;
}

fn medium(g: vec3u, n: vec3u) -> vec2f {
    if Grid[4].w > 0.0 {
        return vec2f(-1.0, 0.0);
    }
    return scene_air(world_cell(g, n), Grid[2].x, Grid[2].y);
}

fn sponge(g: vec3f, n: vec3u) -> f32 {
    let ext7 = grid_ext7();
    let free_space = Grid[4].w > 0.0;
    let edge = min(g, vec3f(n) - g);
    let exterior_edge = select(min(edge.x, min(edge.y, edge.z)), f32(n.x) - g.x, free_space);
    let default_cells = select(6.0, ext7.y, ext7.y > 0.5);
    let width = select(default_cells, 10.0, free_space);
    let depth = clamp(1.0 - exterior_edge / width, 0.0, 1.0);
    return Grid[4].x * depth * depth * depth;
}

var<workgroup> wg_should_run: u32;

@compute @workgroup_size(8, 4, 4)
fn voxelize(
    @builtin(global_invocation_id) g: vec3u,
    @builtin(local_invocation_index) li: u32,
    @builtin(num_workgroups) nwg: vec3u,
) {
    let ext7 = grid_ext7();
    let target_epoch = u32(max(ext7.w, 0.0));
    if li == 0u {
        let ready = (atomicLoad(&GridState[0].initialized) != 0u)
            && (atomicLoad(&GridState[0].epoch) == target_epoch);
        wg_should_run = select(1u, 0u, ready);
    }
    workgroupBarrier();

    let n = vec3u(Grid[0].xyz);
    if wg_should_run != 0u && all(g < n) {
        let i = cell_index(g, n);
        let xyz = vec3f(g) + 0.5;
        let cell = medium(g, n);
        if cell.x >= 0.0 {
            Material[i] = vec4f(-1.0);
        } else {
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
                    if medium(g - offset, n).x >= 0.0 {
                        wall_loss += 1.0;
                    }
                }
            }
            // Local resistive shunt into solid wall. Hard rock/obsidian uses Grid[7].x
            // when set, falling back to legacy Grid[4].z * Grid[4].y.
            let hard_sigma = select(Grid[4].z * Grid[4].y, ext7.x, ext7.x > 0.0);
            let wall_sigma = select(Grid[4].y, hard_sigma, cell.y > 0.0);
            let sigma = sponge(xyz, n) + wall_sigma * wall_loss;
            Material[i] = vec4f(0.5 * Grid[1].y * sigma, face_loss);
        }
    }

    workgroupBarrier();
    if wg_should_run != 0u && li == 0u {
        let total_wg = nwg.x * nwg.y * nwg.z;
        let done = atomicAdd(&GridState[0].wg_done, 1u) + 1u;
        if done >= total_wg {
            atomicStore(&GridState[0].epoch, target_epoch);
            atomicStore(&GridState[0].voxel_count, n.x * n.y * n.z);
            atomicStore(&GridState[0].wg_done, 0u);
            atomicStore(&GridState[0].initialized, 1u);
        }
    }
}
