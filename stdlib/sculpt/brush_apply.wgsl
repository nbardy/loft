// A workgroup owns an entire brick. Active brick atlas ranges must be disjoint.
struct BrushStrokeUniform {
  center: vec3<f32>, radius: f32,
  strength: f32, mode: u32, stroke_color: u32, roughness_bias: f32,
  plane_normal: vec3<f32>, plane_offset: f32,
}
struct BrickHeaderRow {
  origin: vec3<f32>, voxel_size: f32, lip_bound: f32, atlas_offset: u32, flags: u32, generation: u32,
}
struct SculptVoxelRow { delta: f32, roughness_delta: f32, mask: f32, paint_packed: u32 }

@group(1) @binding(0) var<storage, read> BrushStroke: array<BrushStrokeUniform>;
@group(1) @binding(1) var<storage, read> SculptBaseSdf: array<f32>;
@group(2) @binding(0) var<storage, read_write> BrickHeaders: array<BrickHeaderRow>;
@group(2) @binding(1) var<storage, read_write> SculptAtlas: array<SculptVoxelRow>;

const BRICK_FLAG_DIRTY = 2u;
var<workgroup> affected: u32;
var<workgroup> changed: atomic<u32>;
var<workgroup> before: array<f32, 512>;

fn cubic(t: f32) -> f32 {
  let w = max(0.0, 1.0 - t*t);
  return w*w*w;
}
fn delta_at(c: vec3<i32>) -> f32 {
  let p = vec3<u32>(clamp(c, vec3<i32>(0), vec3<i32>(7)));
  return before[p.x + 8u * (p.y + 8u * p.z)];
}

@compute @workgroup_size(4, 4, 4)
fn apply_sculpt_brush(@builtin(workgroup_id) group: vec3<u32>, @builtin(local_invocation_index) lane: u32) {
  let brick = group.x;
  if brick >= arrayLength(&BrickHeaders) { return; }
  let stroke = BrushStroke[0];
  let header = BrickHeaders[brick];
  if lane == 0u {
    let hi = header.origin + vec3<f32>(8.0 * header.voxel_size);
    let nearest = clamp(stroke.center, header.origin, max(hi, header.origin));
    let count = min(arrayLength(&SculptAtlas), arrayLength(&SculptBaseSdf));
    let valid = header.atlas_offset <= count && count - header.atlas_offset >= 512u;
    affected = u32(valid && (header.flags & 1u) != 0u && header.voxel_size > 0.0 &&
                   stroke.radius > 0.0 && distance(nearest, stroke.center) < stroke.radius);
  }
  if workgroupUniformLoad(&affected) == 0u { return; }

  for (var i = lane; i < 512u; i += 64u) {
    before[i] = SculptAtlas[header.atlas_offset + i].delta;
  }
  // All old storage reads (including header.flags) precede any writes to the brick.
  storageBarrier();
  workgroupBarrier();
  for (var i = lane; i < 512u; i += 64u) {
    let c = vec3<i32>(i32(i & 7u), i32((i >> 3u) & 7u), i32(i >> 6u));
    let p = header.origin + (vec3<f32>(c) + 0.5) * header.voxel_size;
    let r = distance(p, stroke.center);
    if r >= stroke.radius { continue; }
    let idx = header.atlas_offset + i;
    let old = SculptAtlas[idx];
    var voxel = old;
    let w = clamp(old.mask, 0.0, 1.0) * cubic(r / stroke.radius);
    let blend = clamp(stroke.strength, 0.0, 1.0) * w;
    switch stroke.mode {
      case 0u: { voxel.delta -= stroke.strength * w; }
      case 1u: { voxel.delta += stroke.strength * w; }
      case 2u: {
        let x = vec3<i32>(1, 0, 0);
        let y = vec3<i32>(0, 1, 0);
        let z = vec3<i32>(0, 0, 1);
        let mean = (delta_at(c-x) + delta_at(c+x) + delta_at(c-y) + delta_at(c+y) + delta_at(c-z) + delta_at(c+z)) / 6.0;
        voxel.delta += blend * (mean - old.delta);
      }
      case 3u: {
        voxel.delta -= stroke.strength * w * cubic(abs(SculptBaseSdf[idx] + old.delta) / stroke.radius);
      }
      case 4u: {
        let plane = dot(p - stroke.center, stroke.plane_normal) - stroke.plane_offset;
        voxel.delta += blend * (plane - SculptBaseSdf[idx] - old.delta);
      }
      case 5u: {
        voxel.paint_packed = pack4x8unorm(mix(unpack4x8unorm(old.paint_packed), unpack4x8unorm(stroke.stroke_color), blend));
        voxel.roughness_delta += blend * (stroke.roughness_bias - old.roughness_delta);
      }
      default: { continue; }
    }
    if voxel.delta != old.delta || voxel.paint_packed != old.paint_packed || voxel.roughness_delta != old.roughness_delta {
      SculptAtlas[idx] = voxel;
      atomicOr(&changed, 1u);
    }
  }
  workgroupBarrier();
  if lane == 0u && atomicLoad(&changed) != 0u {
    BrickHeaders[brick].flags = header.flags | BRICK_FLAG_DIRTY;
    BrickHeaders[brick].generation = header.generation + 1u;
  }
}
