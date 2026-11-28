// One 64-lane workgroup per brick. Each trilinear partial is a convex combination
// of four parallel edge slopes. Componentwise maxima therefore bound the gradient
// throughout every interpolation cell, including the clamped half-cells at the faces.
struct BrickHeaderRow {
  origin: vec3<f32>, voxel_size: f32, lip_bound: f32, atlas_offset: u32, flags: u32, generation: u32,
}
struct SculptVoxelRow { delta: f32, roughness_delta: f32, mask: f32, paint_packed: u32 }
const BRICK_FLAG_DIRTY = 2u;

@group(1) @binding(0) var<storage, read> SculptAtlas: array<SculptVoxelRow>;
@group(2) @binding(0) var<storage, read_write> BrickHeaders: array<BrickHeaderRow>;

var<workgroup> valid: u32;
var<workgroup> invalid_sample: atomic<u32>;
var<workgroup> samples: array<f32, 512>;
var<workgroup> maxima: array<vec3<f32>, 64>;

// WebGPU may flush subnormal arithmetic to zero. Distinct bit patterns need
// a nonzero enclosure even when their computed difference was flushed.
const MIN_NORMAL = 0x1p-126f;
fn edge_span(a: f32, b: f32) -> f32 {
  if bitcast<u32>(a) == bitcast<u32>(b) { return 0.0; }
  let mag_a = bitcast<u32>(a) & 0x7fffffffu;
  let mag_b = bitcast<u32>(b) & 0x7fffffffu;
  if (mag_a > 0u && mag_a < 0x00800000u) || (mag_b > 0u && mag_b < 0x00800000u) {
    return max(bitcast<f32>(max(mag_a, mag_b)), MIN_NORMAL) + MIN_NORMAL;
  }
  if max(mag_a, mag_b) == 0u { return 0.0; }
  return max(abs(a - b), MIN_NORMAL);
}

@compute @workgroup_size(4, 4, 4)
fn certify_brick_lipschitz(@builtin(workgroup_id) group: vec3<u32>, @builtin(local_invocation_index) lane: u32) {
  let brick = group.x;
  if brick >= arrayLength(&BrickHeaders) { return; }
  let h = BrickHeaders[brick];
  if lane == 0u {
    let count = arrayLength(&SculptAtlas);
    valid = u32((h.flags & BRICK_FLAG_DIRTY) != 0u && h.voxel_size >= MIN_NORMAL && bitcast<u32>(h.voxel_size) < 0x7f800000u &&
                h.atlas_offset <= count && count - h.atlas_offset >= 512u);
  }
  if workgroupUniformLoad(&valid) == 0u { return; }
  storageBarrier();
  for (var i = lane; i < 512u; i += 64u) {
    let delta = SculptAtlas[h.atlas_offset + i].delta;
    samples[i] = delta;
    if (bitcast<u32>(delta) & 0x7fffffffu) >= 0x7f800000u { atomicOr(&invalid_sample, 1u); }
  }
  workgroupBarrier();
  var m = vec3<f32>(0.0);
  for (var i = lane; i < 512u; i += 64u) {
    let d = samples[i];
    if (i & 7u) < 7u { m.x = max(m.x, edge_span(samples[i+1u], d)); }
    if ((i >> 3u) & 7u) < 7u { m.y = max(m.y, edge_span(samples[i+8u], d)); }
    if i < 448u { m.z = max(m.z, edge_span(samples[i+64u], d)); }
  }
  maxima[lane] = m;
  workgroupBarrier();
  for (var stride = 32u; stride > 0u; stride >>= 1u) {
    if lane < stride { maxima[lane] = max(maxima[lane], maxima[lane + stride]); }
    workgroupBarrier();
  }
  if lane == 0u && atomicLoad(&invalid_sample) == 0u {
    let mmax = maxima[0];
    let slopes = select(vec3<f32>(0.0), max(mmax / h.voxel_size, vec3<f32>(MIN_NORMAL)), mmax > vec3<f32>(0.0));
    let peak = max(slopes.x, max(slopes.y, slopes.z));
    var bound = peak;
    if bitcast<u32>(peak) >= 0x7f800000u { return; }
    if peak > 0.0 {
      bound = peak * length(slopes / peak) * 1.000002;
    }
    // Unrepresentable slopes keep the brick dirty, so consumers cannot use a stale certificate.
    if bitcast<u32>(bound) >= 0x7f800000u { return; }
    BrickHeaders[brick].lip_bound = bound;
    BrickHeaders[brick].flags = h.flags & ~BRICK_FLAG_DIRTY;
  }
}
