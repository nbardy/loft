@group(1) @binding(0) var<storage, read> CurrentAudio: array<vec4f>;

@vertex fn vs_seam(@builtin(vertex_index) i: u32) -> @builtin(position) vec4f {
  return vec4f(f32((i << 1u) & 2u)*2.-1., f32(i & 2u)*2.-1., 0., 1.);
}

@fragment fn fs_seam(@builtin(position) pos: vec4f) -> @location(0) vec4f {
  let audio = CurrentAudio[0];
  // The top strip exposes the three linear control lanes for GPU readback.
  if pos.y < 4. { return vec4f(audio.xyz, 1.); }
  let uv = pos.xy / vec2f(frame.size.xy) - 0.5;
  let x = uv.x + 0.012 * audio.z * sin(110.*frame.eye.w);
  let line = uv.y - 0.035*sin(27.*x) - 0.018*sin(62.*x);
  let reach = 0.08 + 0.40*audio.x;
  let seam = exp(-75.*abs(line))*smoothstep(0.,0.04,reach-abs(x));
  let color = mix(vec3f(1.,0.31,0.025),vec3f(1.,0.018,0.004),audio.y);
  let hdr = color * seam * (0.65 + 9.*audio.y);
  return vec4f(vec3f(0.014,0.020,0.026) + hdr/(1.+hdr),1.);
}
