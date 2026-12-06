// Face 05: Twin razor tectonic orbital fractures radiating up through the angular brow
// and down across the zygomatic cheekbone toward the snarling muzzle (Lipschitz <= 2.90).
fn socket_cut(p: vec3f, socket: vec3f) -> FractureCut {
  let q = p - socket;
  let sgn = select(-1.0, 1.0, p.x > 0.0);
  // Upper razor brow-cleaving fissure
  let axis1 = normalize(vec2f(sgn * 0.48, 0.88));
  let perp1 = vec2f(-axis1.y, axis1.x);
  let phase1 = select(0.82, 2.48, p.x > 0.0);
  let scale1 = 0.195;
  var cut1 = fracture_profile(dot(q.xy, axis1) / scale1, dot(q.xy, perp1) / scale1 + 0.313 * sin(phase1),
                              q.z / scale1, scale1, phase1, axis1);

  // Lower razor cheek-snarl fissure slicing obliquely downward from the eye socket
  let axis2 = normalize(vec2f(sgn * 0.58, -0.81));
  let perp2 = vec2f(-axis2.y, axis2.x);
  let phase2 = select(1.94, 0.61, p.x > 0.0);
  let scale2 = 0.175;
  let cut2 = fracture_profile(dot(q.xy, axis2) / scale2, dot(q.xy, perp2) / scale2 + 0.313 * sin(phase2),
                              q.z / scale2, scale2, phase2, axis2);
  if cut2.height > cut1.height {
    cut1 = cut2;
  }

  // Stop fissures cleanly before midline, back of skull, or forward fang/lip zone.
  // Unit-slope plane mins preserve the inherited 2.90 Lipschitz bound.
  let fang_guard = max(p.y + 0.135, 0.34 - p.z);
  cut1.height = max(0.0, min(cut1.height, min(min(p.z - 0.14, abs(p.x) - 0.028), fang_guard)));
  return cut1;
}

fn socket_lava(p: vec3f, socket: vec3f, depth: f32, signals: vec2f) -> vec3f {
  let drive = max(signals.x, signals.y);
  if depth <= 0.001 || drive <= 0.0 { return vec3f(0.0); }
  // Depth is the measured uncut host field at the traced hit. No lateral
  // paint mask or footprint expansion can deposit heat on uncut obsidian.
  let travel = length(p.xy - socket.xy);
  let filled = smoothstep(0.0, 0.026, 0.68 * drive - travel);
  let pool = smoothstep(0.001, 0.022, depth);
  let hot = mix(1440.0, 1650.0, pool) + 40.0 * sin(39.0 * travel - frame.eye.w);
  return 1.15 * filled * drive * roar_radiance(molten_radiance(hot), signals.y);
}

// Fiery crimson inner-maw volcanic glow strictly recessed behind the obsidian fangs on Roar Peak.
// Guaranteed 0.0 at Rest and whenever mouth_open <= 0.22 or roar_peak_signal <= 0.0.
fn maw_lava(p: vec3f, n: vec3f, signals: vec4f) -> vec3f {
  let peak = signals.y;
  let mouth_open = signals.w;
  if peak <= 0.0 || mouth_open <= 0.22 { return vec3f(0.0); }
  let in_x = 1.0 - smoothstep(0.15, 0.26, abs(p.x));
  let in_y = smoothstep(-0.44, -0.33, p.y) * (1.0 - smoothstep(-0.17, -0.10, p.y));
  let in_z = smoothstep(0.06, 0.16, p.z) * (1.0 - smoothstep(0.30, 0.38, p.z));
  let facing_out = smoothstep(0.05, 0.45, n.z);
  let mask = in_x * in_y * in_z * facing_out * smoothstep(0.22, 0.85, mouth_open);
  if mask <= 0.001 { return vec3f(0.0); }
  let pulse = 0.5 + 0.5 * sin(23.0 * p.x + 19.0 * p.y - frame.eye.w);
  let hot = 1460.0 + 210.0 * mask + 55.0 * pulse;
  return 0.95 * mask * peak * roar_radiance(molten_radiance(hot), peak);
}
