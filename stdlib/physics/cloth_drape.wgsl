// General GPU XPBD / Verlet cloth drape compute shaders (standard WGSL, no extensions).
// Bindings follow Loft's group(1) read / group(2) read_write storage convention.
// Entry names are letter-final so Naga preserves them verbatim.

struct ClothNode {
  pos: vec4<f32>,    // xyz = world position, w = inv_mass (0.0 for pinned / immovable)
  prev: vec4<f32>,   // xyz = previous world position (Verlet velocity = pos - prev), w = aux
  normal: vec4<f32>, // xyz = unit surface normal, w = local patch area
  uv_pin: vec4<f32>, // xy = fabric UV for rest lengths, z = pinned flag (>= 0.5), w = collision thickness
}

struct ClothCollider {
  a: vec4<f32>, // xyz = capsule start (or sphere center), w = radius_a
  b: vec4<f32>, // xyz = capsule end (equals a.xyz for sphere), w = radius_b
}

struct ClothParams {
  dims: vec4<u32>,        // x = nu, y = nv, z = num_colliders, w = reserved
  dt_substeps: vec4<f32>, // x = dt, y = damping (default 0.985), z = uv_scale (default 1.0), w = friction (default 0.35)
  wind_grav: vec4<f32>,   // xyz = wind vector, w = gravity scalar (Y axis, e.g. -9.81)
}

@group(1) @binding(0) var<storage, read> ClothUniform: array<ClothParams>;
@group(1) @binding(1) var<storage, read> ClothColliders: array<ClothCollider>;
@group(2) @binding(0) var<storage, read_write> ClothNodes: array<ClothNode>;

fn node_inv_mass(node: ClothNode) -> f32 {
  return select(0.0, node.pos.w, node.uv_pin.z < 0.5 && node.pos.w > 0.0);
}

fn accum_constraint(
  cur_p: vec3<f32>,
  cur_uv: vec2<f32>,
  inv_mass: f32,
  nx: i32,
  ny: i32,
  nu: i32,
  nv: i32,
  uv_scale: f32,
  stiffness: f32,
  corr: ptr<function, vec3<f32>>,
  w_sum: ptr<function, f32>,
) {
  if nx < 0 || nx >= nu || ny < 0 || ny >= nv {
    return;
  }
  let nb_idx = u32(nx) + u32(ny) * u32(nu);
  if nb_idx >= arrayLength(&ClothNodes) {
    return;
  }
  let nb = ClothNodes[nb_idx];
  let rest = length(nb.uv_pin.xy - cur_uv) * uv_scale;
  if rest <= 1e-6 {
    return;
  }
  let delta = nb.pos.xyz - cur_p;
  let dist = length(delta);
  if dist <= 1e-6 {
    return;
  }
  let nb_inv = node_inv_mass(nb);
  let total_inv = inv_mass + nb_inv;
  if total_inv <= 1e-6 {
    return;
  }
  let share = inv_mass / total_inv;
  let diff = (dist - rest) / dist;
  *corr += delta * (diff * share * stiffness);
  *w_sum += share * stiffness;
}

fn solve_colliders(
  pos_in: vec3<f32>,
  prev_in: vec3<f32>,
  thickness: f32,
  friction: f32,
  num_colliders: u32,
  prev_out: ptr<function, vec3<f32>>,
) -> vec3<f32> {
  var p = pos_in;
  var prev_p = prev_in;
  let count = min(num_colliders, arrayLength(&ClothColliders));
  for (var i = 0u; i < count; i = i + 1u) {
    let col = ClothColliders[i];
    if max(col.a.w, col.b.w) <= 0.0 {
      continue;
    }
    let pa = col.a.xyz;
    let pb = col.b.xyz;
    let ab = pb - pa;
    let ab_len2 = dot(ab, ab);
    var t = 0.0;
    if ab_len2 > 1e-8 {
      t = clamp(dot(p - pa, ab) / ab_len2, 0.0, 1.0);
    }
    let closest = pa + ab * t;
    let r = mix(col.a.w, col.b.w, t) + thickness;
    if r <= 0.0 {
      continue;
    }
    let to_p = p - closest;
    let dist2 = dot(to_p, to_p);
    if dist2 < r * r {
      let dist = sqrt(max(dist2, 1e-12));
      var push_n = vec3<f32>(0.0, 1.0, 0.0);
      if dist > 1e-6 {
        push_n = to_p / dist;
      }
      let pen = r - dist;
      p = closest + push_n * r;
      let disp = p - prev_p;
      let norm_disp = push_n * dot(disp, push_n);
      let tang_disp = disp - norm_disp;
      let contact_scale = clamp(pen / max(r * 0.05, 1e-4), 0.25, 1.0);
      let fric_blend = clamp(friction * contact_scale, 0.0, 0.95);
      prev_p = p - (norm_disp + tang_disp * (1.0 - fric_blend));
    }
  }
  *prev_out = prev_p;
  return p;
}

@compute @workgroup_size(8, 8)
fn cloth_step(@builtin(global_invocation_id) gid: vec3<u32>) {
  let params = ClothUniform[0];
  let nu = params.dims.x;
  let nv = params.dims.y;
  let num_colliders = params.dims.z;
  let max_nodes = arrayLength(&ClothNodes);
  let idx = gid.x + gid.y * nu;
  let in_bounds = gid.x < nu && gid.y < nv && idx < max_nodes;

  let dt = max(params.dt_substeps.x, 0.0);
  let damping = select(0.985, clamp(params.dt_substeps.y, 0.0, 1.0), params.dt_substeps.y > 0.0);
  let uv_scale = select(1.0, params.dt_substeps.z, params.dt_substeps.z > 0.0);
  let friction = select(0.35, clamp(params.dt_substeps.w, 0.0, 1.0), params.dt_substeps.w > 0.0);

  var cur_p = vec3<f32>(0.0);
  var prev_p = vec3<f32>(0.0);
  var cur_uv = vec2<f32>(0.0);
  var inv_mass = 0.0;
  var pos_w = 0.0;
  var prev_w = 0.0;
  var thickness = 0.004;

  if in_bounds {
    let node = ClothNodes[idx];
    pos_w = node.pos.w;
    prev_w = node.prev.w;
    cur_uv = node.uv_pin.xy;
    thickness = select(0.004, node.uv_pin.w, node.uv_pin.w > 0.0);
    inv_mass = node_inv_mass(node);

    let old_p = node.pos.xyz;
    prev_p = old_p;
    cur_p = old_p;

    if inv_mass > 0.0 && dt > 0.0 {
      let vel = (old_p - node.prev.xyz) * damping;
      var n = node.normal.xyz;
      let n2 = dot(n, n);
      if n2 > 1e-8 {
        n = n / sqrt(n2);
      } else {
        n = vec3<f32>(0.0, 1.0, 0.0);
      }
      // Aerodynamic wind pressure projected onto the cloth surface normal + gravity.
      let wind_drag = dot(params.wind_grav.xyz, n) * n;
      let accel = vec3<f32>(0.0, params.wind_grav.w, 0.0) + wind_drag * inv_mass;
      cur_p = old_p + vel + accel * (dt * dt);
      cur_p = solve_colliders(cur_p, prev_p, thickness, friction, num_colliders, &prev_p);
    }

    ClothNodes[idx].pos = vec4<f32>(cur_p, pos_w);
    ClothNodes[idx].prev = vec4<f32>(prev_p, prev_w);
  }

  // Uniform barrier so all lanes in the 8x8 tile observe predicted positions before solving constraints.
  storageBarrier();

  let ix = i32(gid.x);
  let iy = i32(gid.y);
  let nu_i = i32(nu);
  let nv_i = i32(nv);

  // 2-pass Jacobi/XPBD stretch + shear + bend rest-length projection + collider push-out.
  for (var pass_idx = 0u; pass_idx < 2u; pass_idx = pass_idx + 1u) {
    if in_bounds && inv_mass > 0.0 {
      var corr = vec3<f32>(0.0);
      var w_sum = 0.0;

      // Structural stretch neighbors: (x +- 1, y), (x, y +- 1)
      accum_constraint(cur_p, cur_uv, inv_mass, ix - 1, iy, nu_i, nv_i, uv_scale, 1.0, &corr, &w_sum);
      accum_constraint(cur_p, cur_uv, inv_mass, ix + 1, iy, nu_i, nv_i, uv_scale, 1.0, &corr, &w_sum);
      accum_constraint(cur_p, cur_uv, inv_mass, ix, iy - 1, nu_i, nv_i, uv_scale, 1.0, &corr, &w_sum);
      accum_constraint(cur_p, cur_uv, inv_mass, ix, iy + 1, nu_i, nv_i, uv_scale, 1.0, &corr, &w_sum);

      // Diagonal shear neighbors: (x +- 1, y +- 1)
      accum_constraint(cur_p, cur_uv, inv_mass, ix - 1, iy - 1, nu_i, nv_i, uv_scale, 0.85, &corr, &w_sum);
      accum_constraint(cur_p, cur_uv, inv_mass, ix + 1, iy - 1, nu_i, nv_i, uv_scale, 0.85, &corr, &w_sum);
      accum_constraint(cur_p, cur_uv, inv_mass, ix - 1, iy + 1, nu_i, nv_i, uv_scale, 0.85, &corr, &w_sum);
      accum_constraint(cur_p, cur_uv, inv_mass, ix + 1, iy + 1, nu_i, nv_i, uv_scale, 0.85, &corr, &w_sum);

      // 2-hop bend resistance neighbors: (x +- 2, y), (x, y +- 2)
      accum_constraint(cur_p, cur_uv, inv_mass, ix - 2, iy, nu_i, nv_i, uv_scale, 0.35, &corr, &w_sum);
      accum_constraint(cur_p, cur_uv, inv_mass, ix + 2, iy, nu_i, nv_i, uv_scale, 0.35, &corr, &w_sum);
      accum_constraint(cur_p, cur_uv, inv_mass, ix, iy - 2, nu_i, nv_i, uv_scale, 0.35, &corr, &w_sum);
      accum_constraint(cur_p, cur_uv, inv_mass, ix, iy + 2, nu_i, nv_i, uv_scale, 0.35, &corr, &w_sum);

      if w_sum > 0.0 {
        cur_p = cur_p + corr / max(w_sum * 0.68, 1.0);
      }

      cur_p = solve_colliders(cur_p, prev_p, thickness, friction, num_colliders, &prev_p);
      ClothNodes[idx].pos = vec4<f32>(cur_p, pos_w);
      ClothNodes[idx].prev = vec4<f32>(prev_p, prev_w);
    }

    storageBarrier();
  }
}

@compute @workgroup_size(8, 8)
fn cloth_normals(@builtin(global_invocation_id) gid: vec3<u32>) {
  let params = ClothUniform[0];
  let nu = params.dims.x;
  let nv = params.dims.y;
  if nu == 0u || nv == 0u || gid.x >= nu || gid.y >= nv {
    return;
  }
  let max_nodes = arrayLength(&ClothNodes);
  let idx = gid.x + gid.y * nu;
  if idx >= max_nodes {
    return;
  }

  let xl = select(gid.x - 1u, 0u, gid.x == 0u);
  let xr = min(gid.x + 1u, nu - 1u);
  let yu = select(gid.y - 1u, 0u, gid.y == 0u);
  let yd = min(gid.y + 1u, nv - 1u);

  let idx_l = xl + gid.y * nu;
  let idx_r = xr + gid.y * nu;
  let idx_u = gid.x + yu * nu;
  let idx_d = gid.x + yd * nu;
  if max(max(idx_l, idx_r), max(idx_u, idx_d)) >= max_nodes {
    return;
  }

  let p_l = ClothNodes[idx_l].pos.xyz;
  let p_r = ClothNodes[idx_r].pos.xyz;
  let p_u = ClothNodes[idx_u].pos.xyz;
  let p_d = ClothNodes[idx_d].pos.xyz;

  // Area-weighted smooth vertex normal: (p_r - p_l) x (p_d - p_u).
  let cross_n = cross(p_r - p_l, p_d - p_u);
  let area2 = length(cross_n);
  var n = ClothNodes[idx].normal.xyz;
  if area2 > 1e-10 {
    n = cross_n / area2;
  } else if dot(n, n) > 1e-8 {
    n = normalize(n);
  } else {
    n = vec3<f32>(0.0, 1.0, 0.0);
  }
  ClothNodes[idx].normal = vec4<f32>(n, area2 * 0.25);
}
