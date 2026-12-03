// Each support plane is normalized and every smooth maximum has nonnegative
// partials that sum to one. Eye clipping and the two planar dais cracks also
// have gradient length <= 1, including the crooked crack (.91, .29 + .067). Extra mask bits cover the three overlaps
// beyond the 65 slabs (two eyes and the signed, engraved dais).
const GRID_MIN = vec3f(-2.5,-.5,-2.);
const GRID_SIZE = vec3u(40,32,32);
const CELL_SIZE = .125;
const CELL_RADIUS = .108254;
const NEAR_LIMIT = .058;
const RIGHT_EYE = 66u;
const LEFT_EYE = 65u;
const DAIS = 67u;
const HEAD = 68u;
const FLOOR = 69u;
const MISS = 0xffffffffu;
const HEAD_MIN = vec3f(-.76,1.39,.12);
const HEAD_MAX = vec3f(.66,2.84,1.43);
const HEAD_PAD = (HEAD_MAX-HEAD_MIN)*.008;

{{RAY_STORAGE}}
@group(1) @binding(6) var<storage,read> RayBlocks: array<RayBlock>;

struct RayCell { distance: f32, runner_up: f32, nearest: u32, mask0: u32, mask1: u32, mask2: u32 }

fn grid_index(id: vec3u) -> u32 {
  return id.x+GRID_SIZE.x*(id.y+GRID_SIZE.y*id.z);
}

fn cell_center(id: vec3u) -> vec3f {
  return GRID_MIN+(vec3f(id)+.5)*CELL_SIZE;
}

fn plane_distance(p: vec3f, plane: vec4f) -> f32 {
  return abs(dot(p,plane.xyz))-plane.w;
}

fn block_distance(p: vec3f, id: u32) -> f32 {
  let center = RayBlocks[id].center_radius;
  let q = p-center.xyz;
  let radial = length(q)-center.w;
  // The clipped sphere bounds the complete rounded convex block.
  if radial > NEAR_LIMIT+CELL_RADIUS { return radial; }
  let flat = max(plane_distance(q,RayBlocks[id].planes[0]),max(plane_distance(q,RayBlocks[id].planes[1]),plane_distance(q,RayBlocks[id].planes[2])));
  let chamfer = max(max(plane_distance(q,RayBlocks[id].planes[3]),plane_distance(q,RayBlocks[id].planes[4])),
                    max(plane_distance(q,RayBlocks[id].planes[5]),plane_distance(q,RayBlocks[id].planes[6])));
  let flanks = max(plane_distance(q,RayBlocks[id].planes[7]),plane_distance(q,RayBlocks[id].planes[8]));
  let corners = max(plane_distance(q,RayBlocks[id].planes[9]),plane_distance(q,RayBlocks[id].planes[10]));
  return {{COMBINE}}(flat,chamfer,flanks,corners,radial,RayBlocks[id].width.x);
}

fn geometry_distance(p: vec3f, id: u32) -> f32 {
  if id < LEFT_EYE { return block_distance(p,id); }
  if id < DAIS { return {{EYE}}(p,id-LEFT_EYE); }
  return {{DAIS}}(p);
}
