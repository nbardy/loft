// VolField-Collided GPU Hair / Mane / Plume Guide Solver with Parallel-Transported Bishop Frames!
// 64 guide strands x 12 vertices = 768 nodes; 1 thread per guide strand (`@workgroup_size(64)`, 0 B shared mem!).
// Features:
//   - Automatic 6-step Newton surface snap onto the exact post-sculpted `VolField == 0` skull/crest!
//   - 3 Artist Groom Styles: `0 = crown_flow` (scalp cap parting away from +Z face),
//     `1 = crest_mane` (heroic dorsal crest/plume/mohawk), `2 = radial_halo` (360-degree beast mane)!
//   - Exact Follow-the-Leader (FTL) + root-lift volume spring + O(1) `VolField` collision (zero hardcoded spheres!)
//   - Exact zero-torsion Bishop Parallel Transport `R(t_{j-1} -> t_j)` stored directly per node for O(1) child expansion!

struct VolCell {
  d: f32,
}

struct VolHairNode {
  pos: vec4<f32>,       // xyz = world pos, w = strand_len
  prev: vec4<f32>,      // xyz = prev pos,  w = guide_seed
  tangent: vec4<f32>,   // xyz = unit tang, w = s in [0, 1]
  bishop_u: vec4<f32>,  // xyz = unit bishop u, w = clump_radius
}

struct VolHairMeta {
  frame_idx: u32,
  pad0: u32,
  pad1: u32,
  pad2: u32,
}

@group(1) @binding(0) var<storage, read> VolField: array<VolCell>;
@group(1) @binding(1) var<storage, read_write> VolHairNodes: array<VolHairNode>;
@group(1) @binding(2) var<storage, read_write> VolHairState: array<VolHairMeta>;

const VOL_N: u32 = 96u;
const VOL_NF: f32 = 96.0;
const H_GUIDES: u32 = 64u;
const H_VERTS: u32 = 12u;

fn vh_cell(ix: i32, iy: i32, iz: i32) -> f32 {
  let cx = u32(clamp(ix, 0, i32(VOL_N) - 1));
  let cy = u32(clamp(iy, 0, i32(VOL_N) - 1));
  let cz = u32(clamp(iz, 0, i32(VOL_N) - 1));
  return VolField[cx + cy * VOL_N + cz * VOL_N * VOL_N].d;
}

fn vh_sample(p: vec3<f32>) -> f32 {
  let bmin = vec3<f32>(f32({{BMIN_X}}), f32({{BMIN_Y}}), f32({{BMIN_Z}}));
  let bmax = vec3<f32>(f32({{BMAX_X}}), f32({{BMAX_Y}}), f32({{BMAX_Z}}));
  let uvw = (p - bmin) / max(bmax - bmin, vec3<f32>(1e-5));
  if any(uvw < vec3<f32>(0.01)) || any(uvw > vec3<f32>(0.99)) {
    return 1.0;
  }
  let g = uvw * VOL_NF - vec3<f32>(0.5);
  let i0 = vec3<i32>(floor(g));
  let f = fract(g);
  let x00 = mix(vh_cell(i0.x, i0.y, i0.z), vh_cell(i0.x + 1, i0.y, i0.z), f.x);
  let x10 = mix(vh_cell(i0.x, i0.y + 1, i0.z), vh_cell(i0.x + 1, i0.y + 1, i0.z), f.x);
  let x01 = mix(vh_cell(i0.x, i0.y, i0.z + 1), vh_cell(i0.x + 1, i0.y, i0.z + 1), f.x);
  let x11 = mix(vh_cell(i0.x, i0.y + 1, i0.z + 1), vh_cell(i0.x + 1, i0.y + 1, i0.z + 1), f.x);
  return mix(mix(x00, x10, f.y), mix(x01, x11, f.y), f.z);
}

fn vh_grad(p: vec3<f32>) -> vec3<f32> {
  let h = 0.013;
  let g = vec3<f32>(
    vh_sample(p + vec3<f32>(h, 0.0, 0.0)) - vh_sample(p - vec3<f32>(h, 0.0, 0.0)),
    vh_sample(p + vec3<f32>(0.0, h, 0.0)) - vh_sample(p - vec3<f32>(0.0, h, 0.0)),
    vh_sample(p + vec3<f32>(0.0, 0.0, h)) - vh_sample(p - vec3<f32>(0.0, 0.0, h)),
  );
  let gl = length(g);
  return select(vec3<f32>(0.0, 1.0, 0.0), g / gl, gl > 1e-5);
}

fn vh_unit(v: vec3<f32>, fallback: vec3<f32>) -> vec3<f32> {
  let l = length(v);
  return select(fallback, v / l, l > 1e-5);
}

fn vh_hash(n: u32) -> f32 {
  var x = n * 747796405u + 2891336453u;
  x = ((x >> ((x >> 28u) + 4u)) ^ x) * 277803737u;
  x = (x >> 22u) ^ x;
  return f32(x & 0xffffffu) / 16777216.0;
}

// True zero-torsion Bishop Parallel Transport step R(t_prev -> t_cur) applied to u_prev!
fn vh_bishop_step(u_prev: vec3<f32>, t_prev: vec3<f32>, t_cur: vec3<f32>) -> vec3<f32> {
  let b = cross(t_prev, t_cur);
  let bl = length(b);
  if bl < 1e-5 {
    return vh_unit(u_prev - t_cur * dot(u_prev, t_cur), vec3<f32>(1.0, 0.0, 0.0));
  }
  let axis = b / bl;
  let c = clamp(dot(t_prev, t_cur), -1.0, 1.0);
  let s = bl;
  let rot = u_prev * c + cross(axis, u_prev) * s + axis * dot(axis, u_prev) * (1.0 - c);
  return vh_unit(rot - t_cur * dot(rot, t_cur), vec3<f32>(1.0, 0.0, 0.0));
}

@compute @workgroup_size(64)
fn vol_hair_step(@builtin(global_invocation_id) gid_v: vec3<u32>) {
  let g = gid_v.x;
  if g >= H_GUIDES || arrayLength(&VolHairNodes) < H_GUIDES * H_VERTS {
    return;
  }

  let is_init = (arrayLength(&VolHairState) == 0u) || (VolHairState[0].frame_idx == 0u);
  let t_now = frame.eye.w;
  let head_c = vec3<f32>(f32({{HX}}), f32({{HY}}), f32({{HZ}}));
  let head_r = max(vec3<f32>(f32({{RX}}), f32({{RY}}), f32({{RZ}})), vec3<f32>(0.04));
  let base_len = max(f32({{STRAND_LEN}}), 0.08);
  let style = {{STYLE}}u;
  let stiff = clamp(f32({{STIFFNESS}}), 0.02, 0.85);
  let wind_base = vec3<f32>(f32({{WIND_X}}), 0.0, f32({{WIND_Z}}));

  let seed = vh_hash(g * 17u + 3u);
  let seed2 = vh_hash(g * 31u + 11u);
  let strand_len = base_len * mix(0.82, 1.18, seed);
  let seg_len = strand_len / f32(H_VERTS - 1u);

  var pos: array<vec3<f32>, 12>;
  var prev: array<vec3<f32>, 12>;
  var rest_lift: array<vec3<f32>, 12>;

  // Deterministic scalp distribution per groom style!
  let gf = (f32(g) + 0.5) / f32(H_GUIDES);
  var dir_local = vec3<f32>(0.0, 1.0, 0.0);
  if style == 1u {
    // Style 1: Heroic dorsal crest / mane / plume swept over top-back ridge
    let row = f32(g % 4u) / 3.0 - 0.5;
    let col = f32(g / 4u) / 15.0;
    let elev = mix(1.22, -0.32, col);
    let lat = row * 0.58 + (seed2 - 0.5) * 0.12;
    dir_local = normalize(vec3<f32>(sin(lat), sin(elev), -cos(elev) * cos(lat)));
  } else if style == 2u {
    // Style 2: 360-degree full radial halo / creature mane
    let phi = f32(g) * 2.39996323;
    let y_c = mix(0.95, -0.15, gf);
    let rad = sqrt(max(1.0 - y_c * y_c, 0.0));
    dir_local = normalize(vec3<f32>(rad * cos(phi), y_c, rad * sin(phi)));
  } else {
    // Style 0: Crown Flow — full scalp cap parting gracefully away from the +Z front face window!
    let phi = f32(g) * 2.39996323;
    let y_c = mix(0.98, 0.05, gf);
    let rad = sqrt(max(1.0 - y_c * y_c, 0.0));
    var d = vec3<f32>(rad * cos(phi), y_c, rad * sin(phi));
    // Gently push roots out of the front face oval (+Z, lower forehead)
    if d.z > 0.35 && d.y < 0.68 {
      d.z = -abs(d.z) * 0.85 - 0.15;
    }
    dir_local = normalize(d);
  }

  // Snap root directly onto exact post-sculpted `VolField == 0` surface!
  var root = head_c + dir_local * head_r;
  for (var k = 0; k < 6; k++) {
    let d0 = vh_sample(root);
    if abs(d0) < 0.45 {
      let gn = vh_grad(root);
      root -= gn * clamp(d0, -0.05, 0.05);
    }
  }
  let root_n = vh_unit(vh_grad(root), dir_local);

  // Compute organic rest-lift guide curve (graceful crown lift curving cleanly down over temples & back!)
  let part_x = select(-1.0, 1.0, root.x >= head_c.x);
  let sweep_dir = vh_unit(
    vec3<f32>(part_x * 0.28 * smoothstep(-0.02, 0.12, root.z - head_c.z), -0.78, -0.58) + root_n * 0.35,
    vec3<f32>(0.0, -0.75, -0.66),
  );
  rest_lift[0] = root;
  for (var j = 1u; j < H_VERTS; j++) {
    let s = f32(j) / f32(H_VERTS - 1u);
    let step_d = vh_unit(
      mix(root_n * 0.42 + sweep_dir * 0.65, vec3<f32>(sweep_dir.x * 0.35, -0.96, sweep_dir.z * 0.42), smoothstep(0.0, 0.55, s)),
      vec3<f32>(0.0, -1.0, 0.0),
    );
    var rp = rest_lift[j - 1u] + step_d * seg_len;
    let rd = vh_sample(rp);
    if rd < 0.016 {
      rp += vh_grad(rp) * (0.016 - rd);
    }
    rest_lift[j] = rp;
  }

  let base_idx = g * H_VERTS;
  if is_init {
    for (var j = 0u; j < H_VERTS; j++) {
      pos[j] = rest_lift[j];
      prev[j] = rest_lift[j];
    }
  } else {
    pos[0] = root;
    prev[0] = root;
    for (var j = 1u; j < H_VERTS; j++) {
      let n = VolHairNodes[base_idx + j];
      pos[j] = n.pos.xyz;
      prev[j] = n.prev.xyz;
    }
  }

  // Exact Follow-the-Leader (FTL) + Root Volume Spring + O(1) VolField Collision!
  let substeps = select(6u, 72u, is_init);
  let dt = 0.0085;
  let floor_y = max(f32({{BMIN_Y}}) + 0.016, 0.016);

  for (var st = 0u; st < substeps; st++) {
    let sim_t = t_now + f32(st) * dt;
    pos[0] = root;
    prev[0] = root;

    for (var j = 1u; j < H_VERTS; j++) {
      let s = f32(j) / f32(H_VERTS - 1u);
      let p = pos[j];
      let vel = (p - prev[j]) * 0.968;
      let gust = wind_base * (0.32 + 0.55 * sin(sim_t * 2.4 + p.x * 4.2 + p.y * 2.8 + seed * 6.283));
      var p_next = p + vel + (vec3<f32>(0.0, -7.6, 0.0) + gust * (0.25 + 0.75 * s)) * (dt * dt);

      // Soft root-lift memory keeps natural crown/mane silhouette without plastering flat!
      let k_lift = stiff * (1.0 - smoothstep(0.08, 0.72, s)) * 0.24;
      p_next = mix(p_next, rest_lift[j], k_lift);

      prev[j] = p;
      pos[j] = p_next;
    }

    // Forward FTL inextensibility + velocity damping (2 passes for crisp zero-stretch locks)
    for (var it = 0u; it < 2u; it++) {
      for (var j = 1u; j < H_VERTS; j++) {
        let p_prev = pos[j - 1u];
        let p_cur = pos[j];
        let diff = p_cur - p_prev;
        let d_len = length(diff);
        if d_len > 1e-6 {
          let corr = p_prev + (diff / d_len) * seg_len;
          let delta = corr - p_cur;
          pos[j] = corr;
          // FTL correction feedback into previous vertex prevents whip oscillation
          if j + 1u < H_VERTS {
            prev[j] -= delta * 0.30;
          }
        }
        // O(1) VolField exact collision (slides cleanly over brow, jaw, shoulders, armor!)
        let d_sdf = vh_sample(pos[j]);
        let col_r = 0.015;
        if d_sdf < col_r {
          let gn = vh_grad(pos[j]);
          pos[j] += gn * (col_r - d_sdf);
          let disp = pos[j] - prev[j];
          let dn = gn * dot(disp, gn);
          prev[j] = pos[j] - (dn + (disp - dn) * 0.52);
        }
        if pos[j].y < floor_y {
          pos[j].y = floor_y;
        }
      }
    }
  }

  // Compute exact Parallel-Transported Bishop Frame `(t_j, u_j)` along the simulated guide!
  let clump_r = clamp(max(head_r.x, head_r.z) * 0.16, 0.014, 0.042);
  var t_prev = vh_unit(pos[1] - pos[0], root_n);
  let ref0 = select(vec3<f32>(0.0, 1.0, 0.0), vec3<f32>(1.0, 0.0, 0.0), abs(t_prev.y) > 0.88);
  var u_cur = vh_unit(cross(ref0, t_prev), vec3<f32>(1.0, 0.0, 0.0));

  for (var j = 0u; j < H_VERTS; j++) {
    var tang = t_prev;
    if j == 0u {
      tang = vh_unit(pos[1] - pos[0], root_n);
    } else if j + 1u == H_VERTS {
      tang = vh_unit(pos[j] - pos[j - 1u], t_prev);
    } else {
      tang = vh_unit(pos[j + 1u] - pos[j - 1u], t_prev);
    }
    if j > 0u {
      u_cur = vh_bishop_step(u_cur, t_prev, tang);
    }
    t_prev = tang;
    let s = f32(j) / f32(H_VERTS - 1u);
    VolHairNodes[base_idx + j] = VolHairNode(
      vec4<f32>(pos[j], strand_len),
      vec4<f32>(prev[j], seed),
      vec4<f32>(tang, s),
      vec4<f32>(u_cur, clump_r),
    );
  }

  if g == 0u && arrayLength(&VolHairState) > 0u {
    VolHairState[0].frame_idx = VolHairState[0].frame_idx + 1u;
  }
}
