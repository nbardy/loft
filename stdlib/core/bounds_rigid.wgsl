@group(1) @binding(0) var<storage, read> loft_initial_rows: array<f32>;

@compute @workgroup_size(64)
fn refresh_rigid(@builtin(workgroup_id) group: vec3u, @builtin(local_invocation_index) lane: u32) {
  let i = 64u * bound_group(group) + lane;
  if i >= kp.n_rows { return; }
  let initial = loft_initial_row(i);
  // Always transform the original box. Re-boxing last frame would grow it on every rotation.
  let delta = loft_xf_mul(loft_pose(load_row(i)), loft_xf_inv(loft_pose(initial)));
  store_transformed_bounds(i, delta, initial.loft_lo, initial.loft_hi);
}
