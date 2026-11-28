// x is the fastest varying coordinate in both lattices. Negative is solid.
struct BakeUniformRow {
  origin: vec3<f32>, cell_size: f32,
  dim: u32, max_verts: u32, max_tris: u32, material_id: u32,
}
struct MeshVertexRow { pos: vec3<f32>, u: f32, normal: vec3<f32>, v: f32 }
struct MeshTriRow { i0: u32, i1: u32, i2: u32, material_id: u32 }
struct Counters { vertices: atomic<u32>, tris: atomic<u32> }
struct DrawIndexedIndirectArgs {
  index_count: u32, instance_count: u32, first_index: u32, base_vertex: i32, first_instance: u32,
}

@group(1) @binding(0) var<storage, read> BakeUniform: array<BakeUniformRow>;
@group(1) @binding(1) var<storage, read> SdfGrid: array<f32>;
@group(2) @binding(0) var<storage, read_write> BakeCounters: array<Counters>;
@group(2) @binding(1) var<storage, read_write> CellToVertex: array<u32>;
@group(2) @binding(2) var<storage, read_write> MeshVertices: array<MeshVertexRow>;
@group(2) @binding(3) var<storage, read_write> MeshTris: array<MeshTriRow>;
@group(2) @binding(4) var<storage, read_write> MeshIndices: array<u32>;
@group(2) @binding(5) var<storage, read_write> MeshIndirect: array<DrawIndexedIndirectArgs>;

const EMPTY = 0xffffffffu;

fn linear(c: vec3<u32>, pitch: u32) -> u32 {
  return c.x + pitch * (c.y + pitch * c.z);
}
fn corner(i: u32) -> vec3<u32> {
  return vec3<u32>(i & 1u, (i >> 1u) & 1u, (i >> 2u) & 1u);
}
fn field(d: array<f32, 8>, p: vec3<f32>) -> f32 {
  let z0 = mix(mix(d[0], d[1], p.x), mix(d[2], d[3], p.x), p.y);
  let z1 = mix(mix(d[4], d[5], p.x), mix(d[6], d[7], p.x), p.y);
  return mix(z0, z1, p.z);
}
fn gradient(d: array<f32, 8>, p: vec3<f32>) -> vec3<f32> {
  // The cell interpolant is affine along each axis. Its centered difference
  // equals the opposite-face difference even at a cell boundary.
  return vec3<f32>(
    field(d, vec3<f32>(1.0, p.yz)) - field(d, vec3<f32>(0.0, p.yz)),
    field(d, vec3<f32>(p.x, 1.0, p.z)) - field(d, vec3<f32>(p.x, 0.0, p.z)),
    field(d, vec3<f32>(p.xy, 1.0)) - field(d, vec3<f32>(p.xy, 0.0)));
}

@compute @workgroup_size(4, 4, 4)
fn extract_dual_vertices(@builtin(global_invocation_id) c: vec3<u32>) {
  let b = BakeUniform[0];
  if any(c >= vec3<u32>(b.dim)) { return; }
  let cell = linear(c, b.dim);
  CellToVertex[cell] = EMPTY;
  var d: array<f32, 8>;
  for (var i = 0u; i < 8u; i++) {
    d[i] = SdfGrid[linear(c + corner(i), b.dim + 1u)];
  }
  var sum = vec3<f32>(0.0);
  var edge_normal = vec3<f32>(0.0);
  var crossings = 0u;
  for (var axis = 0u; axis < 3u; axis++) {
    let bit = 1u << axis;
    for (var i = 0u; i < 8u; i++) {
      let j = i | bit;
      if (i & bit) != 0u || (d[i] < 0.0) == (d[j] < 0.0) { continue; }
      let step_dir = vec3<f32>(corner(bit));
      sum += vec3<f32>(corner(i)) + step_dir * (d[i] / (d[i] - d[j]));
      edge_normal = step_dir * sign(d[j] - d[i]);
      crossings++;
    }
  }
  if crossings == 0u { return; }
  let id = atomicAdd(&BakeCounters[0].vertices, 1u);
  if id >= min(b.max_verts, arrayLength(&MeshVertices)) { return; }

  var p = sum / f32(crossings);
  let g = gradient(d, p);
  let magnitude = length(g);
  if magnitude > 0.0 {
    p = clamp(p - (g / magnitude) * clamp(field(d, p) / magnitude, -0.25, 0.25),
              vec3<f32>(0.0), vec3<f32>(1.0));
  }
  let refined = gradient(d, p);
  var n = edge_normal;
  if dot(refined, refined) > 0.0 { n = normalize(refined); }
  let pos = b.origin + (vec3<f32>(c) + p) * b.cell_size;
  let w = abs(n) / dot(abs(n), vec3<f32>(1.0));
  let uv = w.x * pos.yz + w.y * pos.zx + w.z * pos.xy;
  MeshVertices[id] = MeshVertexRow(pos, uv.x, n, uv.y);
  CellToVertex[cell] = id;
}

fn tri_capacity() -> u32 {
  return min(BakeUniform[0].max_tris, min(arrayLength(&MeshTris), arrayLength(&MeshIndices) / 3u)) & ~1u;
}
fn write_tri(row: u32, a: u32, b: u32, c: u32) {
  MeshTris[row] = MeshTriRow(a, b, c, BakeUniform[0].material_id);
  // Material tags in MeshTris would break the three-word hardware index stride.
  MeshIndices[3u * row] = a;
  MeshIndices[3u * row + 1u] = b;
  MeshIndices[3u * row + 2u] = c;
}

@compute @workgroup_size(4, 4, 4)
fn emit_quads(@builtin(global_invocation_id) c: vec3<u32>) {
  let dim = BakeUniform[0].dim;
  if any(c >= vec3<u32>(dim)) { return; }
  let inside = SdfGrid[linear(c, dim + 1u)] < 0.0;
  for (var axis = 0u; axis < 3u; axis++) {
    let u = corner(1u << ((axis + 1u) % 3u));
    let v = corner(1u << ((axis + 2u) % 3u));
    if any(c < u + v) { continue; }
    let end = c + corner(1u << axis);
    if inside == (SdfGrid[linear(end, dim + 1u)] < 0.0) { continue; }
    let a = CellToVertex[linear(c, dim)];
    let b = CellToVertex[linear(c - u, dim)];
    let e = CellToVertex[linear(c - u - v, dim)];
    let f = CellToVertex[linear(c - v, dim)];
    if max(max(a, b), max(e, f)) == EMPTY { continue; }
    let row = atomicAdd(&BakeCounters[0].tris, 2u);
    if row >= tri_capacity() { continue; }
    let next = select(f, b, inside);
    let prev = select(b, f, inside);
    write_tri(row, a, next, e);
    write_tri(row + 1u, a, e, prev);
  }
}

@compute @workgroup_size(1, 1, 1)
fn finalize_indirect() {
  // This dispatch follows all emitters. Leave the allocation heads ready for rebaking.
  let tris = min(atomicExchange(&BakeCounters[0].tris, 0u), tri_capacity());
  atomicStore(&BakeCounters[0].vertices, 0u);
  MeshIndirect[0] = DrawIndexedIndirectArgs(3u * tris, 1u, 0u, 0i, 0u);
}
