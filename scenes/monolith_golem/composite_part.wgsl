{{COMPOSITE}}
fn part_surface(p: vec3f, n: vec3f, gravity: vec3f, fp: MaterialFootprint,
                ctl: vec4f, seed: u32, radius: f32, head: bool, depth: f32) -> StoneSurface {
  let scale = cut_scale(radius);
  let s = granite_obsidian(p, n, gravity, fp, seed, scale, depth);
  var emission = vec3f(0.0);
  let sig = {{SIGNALS}}();
  if head {
    let side = u32(p.x > 0.0);
    let socket = transpose(head_frame()) * ({{EMBER_CENTER}}(side) - HEAD_CENTER);
    emission = socket_lava(p, socket, depth, sig.xy) + maw_lava(p, n, sig);
  }
  var color = s.albedo;
  if round({{VOLUME_CONTROLS}}().y) == 6.0 { color = obsidian_phases(p, fp, seed, scale, depth); }
  // Specular 0.58 => F0 = 0.0464 (authentic rhyolitic volcanic obsidian glass IOR ~1.54).
  return StoneSurface(color, s.normal, s.roughness, 0.0, 0.58, 0.0, 0.0, emission, 1.0, s.flake_normal * s.coverage);
}
