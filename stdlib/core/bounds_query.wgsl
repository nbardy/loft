@compute @workgroup_size(64)
fn refresh_query(@builtin(workgroup_id) group: vec3u, @builtin(local_invocation_index) lane: u32) {
  let i = 64u * bound_group(group) + lane;
  if i >= kp.n_rows { return; }
  let row = load_row(i);
  store_transformed_bounds(i, loft_pose(row), loft_live_bound(row, false), loft_live_bound(row, true));
}
