// Standalone WebGPU-baseline Lipschitz certifier for sparse 8x8x8 SculptField bricks.
// Dispatch one workgroup (8x8x8 = 512 invocations) per dirty brick listed in `dirty_bricks`.
//
// Soundness proof:
// Inside each unit voxel cell [x, x+1] x [y, y+1] x [z, z+1] of an 8x8x8 trilinearly
// interpolated brick with spacing h = voxel_size, the partial derivative d(delta)/dx is
// bilinear in (y, z), so |d(delta)/dx| <= max_{4 x-edges} |delta_1 - delta_0| / h
// everywhere in the cell (and symmetrically for y and z). Therefore:
//   ||grad(delta)||_2 <= sqrt(Mx^2 + My^2 + Mz^2) / h
// is a sound upper bound for the continuous trilinear field across the entire brick.
//
// All workgroupBarrier() calls sit in strictly uniform control flow (no early returns
// before the shared-memory load or tree reduction).

const BRICK_DIM: u32 = 8u;
const BRICK_VOXELS: u32 = 512u;
const BRICK_FLAG_DIRTY: u32 = 2u;

struct CertifyParams {
  dirty_count: u32,
  min_voxel_size: f32,
  safety_scale: f32,
  _pad: u32,
}

// 32-byte row matching `BrickHeaderRow` in `stdlib/sculpt/brick_field.loft`.
struct BrickHeader {
  origin: vec3<f32>,
  voxel_size: f32,
  lip_bound: f32,
  atlas_offset: u32,
  flags: u32,
  generation: u32,
}

// 16-byte row matching `SculptVoxelRow` in `stdlib/sculpt/brick_field.loft`.
struct SculptVoxel {
  delta: f32,
  roughness_delta: f32,
  mask: f32,
  paint_packed: u32,
}

@group(0) @binding(0) var<uniform> params: CertifyParams;
@group(0) @binding(1) var<storage, read> dirty_bricks: array<u32>;
@group(0) @binding(2) var<storage, read_write> brick_headers: array<BrickHeader>;
@group(0) @binding(3) var<storage, read> sculpt_atlas: array<SculptVoxel>;

var<workgroup> shared_delta: array<f32, 512>;
var<workgroup> shared_max: array<f32, 512>;

fn brick_local_index(x: u32, y: u32, z: u32) -> u32 {
  return x + BRICK_DIM * (y + BRICK_DIM * z);
}

@compute @workgroup_size(8, 8, 8)
fn certify_brick_lipschitz(
  @builtin(workgroup_id) wg_id: vec3<u32>,
  @builtin(local_invocation_id) lid3: vec3<u32>,
  @builtin(local_invocation_index) lid: u32,
) {
  let dirty_idx = wg_id.x;
  let dirty_len = min(params.dirty_count, arrayLength(&dirty_bricks));
  let header_len = arrayLength(&brick_headers);
  let atlas_len = arrayLength(&sculpt_atlas);

  var brick_id = 0u;
  var valid_brick = false;
  var header = BrickHeader(vec3<f32>(0.0), 1.0, 0.0, 0u, 0u, 0u);

  if (dirty_idx < dirty_len) {
    brick_id = dirty_bricks[dirty_idx];
    if (brick_id < header_len) {
      header = brick_headers[brick_id];
      let is_dirty = (header.flags & BRICK_FLAG_DIRTY) != 0u;
      let atlas_ok = header.atlas_offset <= atlas_len && (atlas_len - header.atlas_offset) >= BRICK_VOXELS;
      valid_brick = is_dirty && atlas_ok;
    }
  }

  // Stage 1: Coalesced load of all 512 voxel deltas into workgroup memory.
  var sample_delta = 0.0;
  if (valid_brick) {
    sample_delta = sculpt_atlas[header.atlas_offset + lid].delta;
  }
  shared_delta[lid] = sample_delta;
  workgroupBarrier();

  // Stage 2: Exact cell-wise finite-difference gradient norm bound over all 7x7x7 trilinear cells.
  // Every adjacent voxel pair in the 8x8x8 brick belongs to at least one interior cell.
  var cell_grad_norm = 0.0;
  if (valid_brick && lid3.x < 7u && lid3.y < 7u && lid3.z < 7u) {
    let x = lid3.x;
    let y = lid3.y;
    let z = lid3.z;

    let c000 = shared_delta[brick_local_index(x,      y,      z     )];
    let c100 = shared_delta[brick_local_index(x + 1u, y,      z     )];
    let c010 = shared_delta[brick_local_index(x,      y + 1u, z     )];
    let c110 = shared_delta[brick_local_index(x + 1u, y + 1u, z     )];
    let c001 = shared_delta[brick_local_index(x,      y,      z + 1u)];
    let c101 = shared_delta[brick_local_index(x + 1u, y,      z + 1u)];
    let c011 = shared_delta[brick_local_index(x,      y + 1u, z + 1u)];
    let c111 = shared_delta[brick_local_index(x + 1u, y + 1u, z + 1u)];

    let mx = max(
      max(abs(c100 - c000), abs(c110 - c010)),
      max(abs(c101 - c001), abs(c111 - c011)),
    );
    let my = max(
      max(abs(c010 - c000), abs(c110 - c100)),
      max(abs(c011 - c001), abs(c111 - c101)),
    );
    let mz = max(
      max(abs(c001 - c000), abs(c101 - c100)),
      max(abs(c011 - c010), abs(c111 - c110)),
    );

    let h = max(header.voxel_size, max(params.min_voxel_size, 1e-6));
    cell_grad_norm = length(vec3<f32>(mx, my, mz)) / h;
  }

  shared_max[lid] = cell_grad_norm;
  workgroupBarrier();

  // Stage 3: Workgroup shared-memory parallel max reduction (512 -> 1).
  for (var stride = 256u; stride > 0u; stride = stride >> 1u) {
    if (lid < stride) {
      shared_max[lid] = max(shared_max[lid], shared_max[lid + stride]);
    }
    workgroupBarrier();
  }

  // Stage 4: Commit certified L_brick and clear dirty bit.
  if (lid == 0u && valid_brick) {
    let scale = max(params.safety_scale, 1.0);
    brick_headers[brick_id].lip_bound = shared_max[0] * scale;
    brick_headers[brick_id].flags = header.flags & (~BRICK_FLAG_DIRTY);
  }
}
