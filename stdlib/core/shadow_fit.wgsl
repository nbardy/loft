struct ShadowInstance { lo: vec3f, kind: u32, hi: vec3f, row: u32 }
@group(1) @binding(0) var<storage, read> shadow_instances: array<ShadowInstance>;
@group(1) @binding(1) var<storage, read> shadow_fit: vec2u;
@group(2) @binding(0) var<storage, read_write> color_frame: Frame;
@group(2) @binding(1) var<storage, read_write> shadow_frame: Frame;
var<workgroup> caster_lo: array<vec3f, 64>;
var<workgroup> caster_hi: array<vec3f, 64>;

@compute @workgroup_size(64)
fn fit(@builtin(local_invocation_index) lane: u32) {
  var lo = vec3f(3.402823466e38);
  var hi = -lo;
  for (var i = lane; i < arrayLength(&shadow_instances); i += 64u) {
    let b = shadow_instances[i];
    if (shadow_fit.x & (1u << b.kind)) != 0u {
      lo = min(lo, b.lo);
      hi = max(hi, b.hi);
    }
  }
  caster_lo[lane] = lo;
  caster_hi[lane] = hi;
  workgroupBarrier();
  for (var step = 32u; step > 0u; step /= 2u) {
    if lane < step {
      caster_lo[lane] = min(caster_lo[lane], caster_lo[lane + step]);
      caster_hi[lane] = max(caster_hi[lane], caster_hi[lane + step]);
    }
    workgroupBarrier();
  }
  if lane != 0u { return; }
  let span = caster_hi[0] - caster_lo[0];
  let radius = 0.5 * length(span) + 0.05;
  let center = caster_lo[0] + 0.5 * span;
  let forward = -normalize(frame.sun.xyz);
  let reference = select(vec3f(0, 1, 0), vec3f(0, 0, 1), abs(forward.y) > 0.999);
  let right = normalize(cross(forward, reference));
  let up = cross(right, forward);
  let eye = center - radius * forward;
  let depth = 2.0 * radius;
  let light = transpose(mat4x4f(vec4f(right / radius, -dot(eye, right) / radius),
                               vec4f(up / radius, -dot(eye, up) / radius),
                               vec4f(forward / depth, -dot(eye, forward) / depth),
                               vec4f(0, 0, 0, 1)));
  var main = frame;
  main.sun.w = 2.0 * radius / f32(shadow_fit.y);
  main.light_vp = light;
  main.cold.z = 1u;
  color_frame = main;
  main.view_proj = light;
  main.inv_view_proj = mat4x4f(vec4f(right * radius, 0), vec4f(up * radius, 0), vec4f(forward * depth, 0), vec4f(eye, 1));
  main.eye = vec4f(forward, frame.eye.w);
  main.cold.y = 1u;
  shadow_frame = main;
}
