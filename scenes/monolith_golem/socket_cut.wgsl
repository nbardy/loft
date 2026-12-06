// Face 03: Tapered, deep geometric carved orbital magma rune-channels in rigid skull coordinates.
// Every segment uses exact Euclidean 2D distance (|grad d| <= 1) + gentle taper (|grad h| < 2.65 < 2.90 FRACTURE_LIP).
fn rune_seg_dt(pt: vec2f, a: vec2f, b: vec2f) -> vec2f {
  let pa = pt - a;
  let ba = b - a;
  let h = saturate(dot(pa, ba) / max(dot(ba, ba), 1e-6));
  return vec2f(length(pa - ba * h), h);
}

fn rune_trench_taper(dt: vec2f, w0: f32, w1: f32, depth_max: f32, chip: f32) -> f32 {
  let hw = mix(w0, w1, dt.y);
  return max(0., min(depth_max, 2.25 * (hw + chip - dt.x)));
}

fn socket_cut(p: vec3f, socket: vec3f) -> FractureCut {
  let q = p - socket;
  let s = select(-1., 1., p.x > 0.);
  let uv = vec2f(q.x * s, q.y);
  let chip = .0011 * sin(44. * uv.x + 31. * uv.y) * cos(33. * uv.x - 39. * uv.y);

  // 1. Upper brow-horn rune spine (bold socket root -> sharp elbow -> razor tip climbing the brow horn).
  let s_brow0 = rune_seg_dt(uv, vec2f(.00, .025), vec2f(.10, .145));
  let s_brow1 = rune_seg_dt(uv, vec2f(.10, .145), vec2f(.23, .315));
  let h_brow = max(rune_trench_taper(s_brow0, .0135, .0110, .024, chip),
                   rune_trench_taper(s_brow1, .0110, .0055, .020, chip));

  // 2. Forehead / crown chevron sigil (sharp inward-upward geometric wizard rune framing the glabella & crown).
  let s_crown0 = rune_seg_dt(uv, vec2f(.10, .145), vec2f(-.015, .245));
  let s_crown1 = rune_seg_dt(uv, vec2f(-.015, .245), vec2f(.055, .365));
  let h_crown = max(rune_trench_taper(s_crown0, .0105, .0085, .019, chip),
                    rune_trench_taper(s_crown1, .0085, .0050, .016, chip));

  // 3. Outer temple angular bolt rune (clean step along the upper zygomatic ridge).
  let s_temp0 = rune_seg_dt(uv, vec2f(.055, .005), vec2f(.165, .025));
  let s_temp1 = rune_seg_dt(uv, vec2f(.165, .025), vec2f(.240, -.065));
  let h_temp = max(rune_trench_taper(s_temp0, .0100, .0085, .018, chip),
                   rune_trench_taper(s_temp1, .0085, .0050, .015, chip));

  // 4. Malar / sculpted cheekbone tear-rune + crisp angular jaw-chevron fork.
  let s_chk0 = rune_seg_dt(uv, vec2f(.010, -.025), vec2f(.055, -.135));
  let s_chk1 = rune_seg_dt(uv, vec2f(.055, -.135), vec2f(-.015, -.245));
  let s_chk2 = rune_seg_dt(uv, vec2f(.055, -.135), vec2f(.155, -.195));
  let h_cheek = max(rune_trench_taper(s_chk0, .0125, .0100, .022, chip),
                    max(rune_trench_taper(s_chk1, .0095, .0052, .017, chip),
                        rune_trench_taper(s_chk2, .0090, .0050, .016, chip)));

  // 5. Crisp wizard glyph cross-bar intersecting the brow-horn rune spine.
  let s_tick = rune_seg_dt(uv, vec2f(.135, .200), vec2f(.205, .175));
  let h_tick = rune_trench_taper(s_tick, .0080, .0048, .015, chip);

  var h = max(max(h_brow, h_crown), max(h_temp, max(h_cheek, h_tick)));
  // Keep rune channels strictly on the front/side skull and cleanly separated across the midline.
  h = max(0., min(h, min(p.z - .12, abs(p.x) - .026)));

  let nearest = min(min(s_brow0.x, s_brow1.x), min(min(s_crown0.x, s_crown1.x),
                min(min(s_temp0.x, s_temp1.x), min(min(s_chk0.x, s_chk1.x), min(s_chk2.x, s_tick.x)))));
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
