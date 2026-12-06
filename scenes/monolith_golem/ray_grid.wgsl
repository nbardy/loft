{{RAY_BOUNDS}}

@group(1) @binding(0) var<storage,read_write> RayGrid: array<RayCell>;

@compute @workgroup_size(4,4,4)
fn bake_ray_grid(@builtin(global_invocation_id) id: vec3u) {
  if round({{PRESET}}()) < 5. { return; }
  let p = cell_center(id);
  var distance = 1e3;
  var runner_up = 1e3;
  var nearest = MISS;
  var mask = vec3u(0);
  for (var i = 0u; i <= DAIS; i++) {
    // Isolating the skull preserves the two independent eye instances.
    if {{MOUNTED}}()<.5 && (i<LEFT_EYE || i==DAIS) { continue; }
    let d = geometry_distance(p,i);
    if d < distance {
      runner_up = distance;
      distance = d;
      nearest = i;
    } else {
      runner_up = min(runner_up,d);
    }
    if d <= NEAR_LIMIT+CELL_RADIUS {
      mask[i>>5u] |= 1u<<(i&31u);
    }
  }
  RayGrid[grid_index(id)] = RayCell(distance,runner_up,nearest,mask.x,mask.y,mask.z);
}
