var<workgroup> bound_lo: array<vec3f, 64>;
var<workgroup> bound_hi: array<vec3f, 64>;

@compute @workgroup_size(64)
fn refresh_grid(@builtin(workgroup_id) group: vec3u, @builtin(local_invocation_index) lane: u32) {
  let i = bound_group(group);
  if i >= kp.n_rows { return; }
  let row = load_row(i);
  let pose = loft_pose(row);
  let nu = {{NU}}u;
  let nv = {{NV}}u;
  let cols = nu + 1u;
  // A triangle is inside the box of its vertices, even for a rapidly varying surface.
  let origin = loft_xf_pt(pose, loft_live_bound(row, 0.0, 0.0));
  var lo = origin;
  var hi = origin;
  for (var j = lane + 1u; j < cols * (nv + 1u); j += 64u) {
    let p = loft_xf_pt(pose, loft_live_bound(row, f32(j % cols) / f32(nu), f32(j / cols) / f32(nv)));
    lo = min(lo, p);
    hi = max(hi, p);
  }
  bound_lo[lane] = lo;
  bound_hi[lane] = hi;
  workgroupBarrier();
  for (var step = 32u; step > 0u; step /= 2u) {
    if lane < step {
      bound_lo[lane] = min(bound_lo[lane], bound_lo[lane + step]);
      bound_hi[lane] = max(bound_hi[lane], bound_hi[lane + step]);
    }
    workgroupBarrier();
  }
  if lane == 0u { store_bounds(i, bound_lo[0], bound_hi[0]); }
}
