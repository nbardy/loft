// Retain the full-body field while the studio's spline sampler works at skull scale.
@group(1) @binding(0) var<storage,read> {{SRC}}: array<f32>;
@group(1) @binding(1) var<storage,read_write> {{DST}}: array<f32>;
@compute @workgroup_size(4,4,4)
fn copy_field(@builtin(global_invocation_id) q: vec3u) {
  let i=q.x+128u*(q.y+128u*q.z);
  {{DST}}[i]={{SRC}}[i];
}
