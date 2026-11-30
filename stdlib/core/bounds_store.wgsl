struct BoundInstance { lo: vec3f, kind: u32, hi: vec3f, row: u32 }
@group(2) @binding(1) var<storage, read_write> loft_instances: array<BoundInstance>;

fn store_bounds(i: u32, lo: vec3f, hi: vec3f) {
  // The culler and the ray proxy must see the same conservative box.
  let pad = vec3f(0.001) + 0.0001 * (hi - lo) + 0.000001 * max(abs(lo), abs(hi));
  let lower = lo - pad;
  let upper = hi + pad;
  let o = (i + 1u) * STRIDE - 7u;
  for (var axis = 0u; axis < 3u; axis++) {
    rows[o + axis] = lower[axis];
    rows[o + 3u + axis] = upper[axis];
  }
  loft_instances[kp.base + i] = BoundInstance(lower, kp.kind_id, upper, i);
}

fn store_transformed_bounds(i: u32, xf: LoftXform, lo: vec3f, hi: vec3f) {
  let center = loft_xf_pt(xf, lo + 0.5 * (hi - lo));
  let half_size = 0.5 * (hi - lo);
  let extent = mat3x3f(abs(xf.r[0]), abs(xf.r[1]), abs(xf.r[2])) * half_size;
  store_bounds(i, center - extent, center + extent);
}

fn bound_group(group: vec3u) -> u32 { return group.x + 65535u * group.y; }
