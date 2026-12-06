// Face 03: Deep geometric carved orbital magma rune-channels in rigid skull coordinates.
// Every segment uses exact Euclidean 2D distance (|grad d| <= 1) with bevel slope 2.35 + chip < 2.90 (FRACTURE_LIP).
fn rune_seg_dist(pt: vec2f, a: vec2f, b: vec2f) -> f32 {
  let pa = pt - a;
  let ba = b - a;
  let h = saturate(dot(pa, ba) / max(dot(ba, ba), 1e-6));
  return length(pa - ba * h);
}

fn rune_trench(d: f32, half_width: f32, depth_max: f32, chip: f32) -> f32 {
  return max(0., min(depth_max, 2.35 * (half_width + chip - d)));
}

fn socket_cut(p: vec3f, socket: vec3f) -> FractureCut {
  let q = p - socket;
  let s = select(-1., 1., p.x > 0.);
  let uv = vec2f(q.x * s, q.y);
  let chip = .0013 * sin(42. * uv.x + 29. * uv.y) * cos(31. * uv.x - 37. * uv.y);

  // Upper brow-horn rune spine (eye -> sharp brow elbow -> sweeping up the obsidian brow horn).
  let d_brow0 = rune_seg_dist(uv, vec2f(.00, .02), vec2f(.11, .14));
  let d_brow1 = rune_seg_dist(uv, vec2f(.11, .14), vec2f(.24, .30));
  let d_brow = min(d_brow0, d_brow1);

  // Crown chevron sigil (sharp inward-upward geometric fork toward the jagged crown plates).
  let d_crown0 = rune_seg_dist(uv, vec2f(.11, .14), vec2f(.01, .26));
  let d_crown1 = rune_seg_dist(uv, vec2f(.01, .26), vec2f(.07, .37));
  let d_crown = min(d_crown0, d_crown1);

  // Outer temple lightning step rune.
  let d_temple0 = rune_seg_dist(uv, vec2f(.05, .00), vec2f(.17, .02));
  let d_temple1 = rune_seg_dist(uv, vec2f(.17, .02), vec2f(.25, -.08));
  let d_temple = min(d_temple0, d_temple1);

  // Cheekbone / malar tear-rune + angular obsidian glyph fork.
  let d_cheek0 = rune_seg_dist(uv, vec2f(.01, -.02), vec2f(.05, -.14));
  let d_cheek1 = rune_seg_dist(uv, vec2f(.05, -.14), vec2f(-.02, -.25));
  let d_cheek2 = rune_seg_dist(uv, vec2f(.05, -.14), vec2f(.15, -.21));
  let d_cheek = min(d_cheek0, min(d_cheek1, d_cheek2));

  // Crisp horizontal wizard glyph cross-tick intersecting the brow horn spine.
  let d_tick = rune_seg_dist(uv, vec2f(.15, .19), vec2f(.22, .17));

  let h_main = rune_trench(min(d_brow, d_cheek0), .0135, .023, chip);
  let h_branch = rune_trench(min(min(d_crown, d_temple), min(d_cheek1, min(d_cheek2, d_tick))), .0105, .018, chip);
  var h = max(h_main, h_branch);
  // Keep rune channels strictly on the front/side skull and cleanly separated across the midline.
  h = max(0., min(h, min(p.z - .12, abs(p.x) - .026)));

  let nearest = min(min(d_brow, d_crown), min(d_temple, min(d_cheek, d_tick)));
  let tangent = normalize(vec3f(.55 * s, .83, 0.));
  return FractureCut(h, nearest, 0u, tangent);
}

fn socket_lava(p: vec3f, socket: vec3f, depth: f32, signals: vec2f) -> vec3f {
  let drive = max(signals.x, signals.y);
  if depth <= .001 || drive <= 0. { return vec3f(0); }
  // Exact geometric containment: zero emission on uncut obsidian; full blaze inside carved rune channels.
  let travel = length(p.xy - socket.xy);
  let filled = smoothstep(0., .026, .65 * drive - travel);
  let pool = smoothstep(.001, .022, depth);
  let hot = mix(1450., 1675., pool) + 38. * sin(39. * travel - frame.eye.w);
  return filled * drive * roar_radiance(molten_radiance(hot), signals.y);
}
