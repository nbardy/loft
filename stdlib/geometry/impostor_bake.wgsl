// One two-sided orthographic visibility query per atlas texel.
struct ImpostorBakeRow {
  center: vec3<f32>, radius: f32,
  grid_size: u32, tile_size: u32, tri_count: u32, pad: u32,
}
struct MeshVertexRow { pos: vec3<f32>, u: f32, normal: vec3<f32>, v: f32 }
struct MeshTriRow { i0: u32, i1: u32, i2: u32, material_id: u32 }
struct ImpostorTexelRow { albedo_alpha: u32, normal_depth: u32 }

@group(1) @binding(0) var<storage, read> ImpostorBake: array<ImpostorBakeRow>;
@group(1) @binding(1) var<storage, read> MeshVertices: array<MeshVertexRow>;
@group(1) @binding(2) var<storage, read> MeshTris: array<MeshTriRow>;
@group(1) @binding(3) var<storage, read> ImpostorMaterials: array<u32>;
@group(2) @binding(0) var<storage, read_write> ImpostorAtlas: array<ImpostorTexelRow>;

fn tile_view(tile: vec2<u32>, grid: u32) -> vec3<f32> {
  let uv = vec2<f32>(tile) * (2.0 / f32(max(grid - 1u, 1u))) - 1.0;
  let xz = vec2<f32>(uv.x + uv.y, uv.x - uv.y) * 0.5;
  return normalize(vec3<f32>(xz.x, max(0.0, 1.0 - abs(xz.x) - abs(xz.y)), xz.y));
}

// Full-sphere Y-up octahedral normal in the low two bytes, UNORM16 depth in the high two.
fn normal_depth(normal: vec3<f32>, depth: f32) -> u32 {
  var oct = normal.xz / dot(abs(normal), vec3<f32>(1.0));
  if normal.y < 0.0 {
    oct = (1.0 - abs(oct.yx)) * select(vec2<f32>(-1.0), vec2<f32>(1.0), oct >= vec2<f32>(0.0));
  }
  let xy = vec2<u32>(round(clamp(oct * 0.5 + 0.5, vec2<f32>(0.0), vec2<f32>(1.0)) * 255.0));
  return xy.x | (xy.y << 8u) | (u32(round(clamp(depth, 0.0, 1.0) * 65535.0)) << 16u);
}

@compute @workgroup_size(8, 8, 1)
fn bake_impostor_atlas(@builtin(global_invocation_id) pixel: vec3<u32>) {
  let b = ImpostorBake[0];
  let width = b.grid_size * b.tile_size;
  if any(pixel.xy >= vec2<u32>(width)) { return; }
  let view = tile_view(pixel.xy / b.tile_size, b.grid_size);
  let up = select(vec3<f32>(0.0, 1.0, 0.0), vec3<f32>(0.0, 0.0, 1.0), abs(view.y) > 0.99);
  let right = normalize(cross(up, view));
  let uv = (vec2<f32>(pixel.xy % b.tile_size) + 0.5) / f32(b.tile_size);
  let origin = b.center + b.radius * (view + right * (2.0 * uv.x - 1.0) + cross(view, right) * (1.0 - 2.0 * uv.y));
  let ray = -view;
  var nearest = 2.0 * b.radius;
  var hit = ImpostorTexelRow(0u, 0u);
  for (var i = 0u; i < min(b.tri_count, arrayLength(&MeshTris)); i++) {
    let tri = MeshTris[i];
    if max(tri.i0, max(tri.i1, tri.i2)) >= arrayLength(&MeshVertices) || tri.material_id >= arrayLength(&ImpostorMaterials) { continue; }
    let color = ImpostorMaterials[tri.material_id];
    if color >> 24u == 0u { continue; }
    let a = MeshVertices[tri.i0];
    let b1 = MeshVertices[tri.i1];
    let c = MeshVertices[tri.i2];
    let e1 = b1.pos - a.pos;
    let e2 = c.pos - a.pos;
    let h = cross(ray, e2);
    let det = dot(e1, h);
    if det == 0.0 { continue; }
    let s = origin - a.pos;
    let u = dot(s, h) / det;
    let q = cross(s, e1);
    let v = dot(ray, q) / det;
    let t = dot(e2, q) / det;
    if u < 0.0 || v < 0.0 || u + v > 1.0 || t < 0.0 || t > nearest { continue; }
    nearest = t;
    var n = a.normal * (1.0 - u - v) + b1.normal * u + c.normal * v;
    if dot(n, n) == 0.0 { n = cross(e1, e2); }
    hit = ImpostorTexelRow(color, normal_depth(normalize(n), t / (2.0 * b.radius)));
  }
  ImpostorAtlas[pixel.x + width * pixel.y] = hit;
}
