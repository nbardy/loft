// True jet-black volcanic obsidian (92% conchoidal volcanic glass + 8% chipped
// charcoal-black volcanic basalt bevel/fracture rims, ZERO pale grey granite).
fn obs_rand(k: u32) -> f32 {
  return f32(continuum_hash(k) >> 8u) / 16777216.;
}

fn obs_cell_hash(i: vec3i, seed: u32) -> f32 {
  let u = bitcast<vec3u>(i);
  return obs_rand(seed ^ (u.x * 73856093u) ^ (u.y * 19349663u) ^ (u.z * 83492791u));
}

fn obs_noise3(p: vec3f, seed: u32) -> f32 {
  let i = vec3i(floor(p));
  let f = fract(p);
  let w = f * f * (3. - 2. * f);
  let n00 = mix(obs_cell_hash(i + vec3i(0,0,0), seed), obs_cell_hash(i + vec3i(1,0,0), seed), w.x);
  let n10 = mix(obs_cell_hash(i + vec3i(0,1,0), seed), obs_cell_hash(i + vec3i(1,1,0), seed), w.x);
  let n01 = mix(obs_cell_hash(i + vec3i(0,0,1), seed), obs_cell_hash(i + vec3i(1,0,1), seed), w.x);
  let n11 = mix(obs_cell_hash(i + vec3i(0,1,1), seed), obs_cell_hash(i + vec3i(1,1,1), seed), w.x);
  return mix(mix(n00, n10, w.y), mix(n01, n11, w.y), w.z);
}

// Phase vector: x = chipped charcoal basalt edge/rim (~8%), y = pure jet-black
// conchoidal volcanic obsidian (~92%), z = pale granite (0.0 — eliminated).
fn obsidian_phases(p: vec3f, fp: MaterialFootprint, seed: u32, scale: f32, depth: f32) -> vec3f {
  let cut = fracture_cut(p, scale, seed);
  let q = p / scale;
  let t = dot(q, cut.tangent);
  let c = cut.across / scale;
  let phase = 6.28318 * obs_rand(seed + 73u);
  let aa = clamp(.45 * fp.width_m / scale, .005, .035);

  // Irregular angular chip noise breaks edges into natural knapped volcanic spalls.
  let chip_macro = obs_noise3(q * 3.8 + vec3f(phase), seed + 131u);
  let chip_fine = obs_noise3(q * 11.5 - vec3f(phase * .5), seed + 257u);
  let chip_field = .62 * chip_macro + .38 * chip_fine;

  // 1) Crisp chipped charcoal-basalt collar strictly along the upper lip of carved fracture beds.
  // Deep conchoidal fracture interiors (depth >= 0.023 * scale) remain pure mirror-black glass.
  let d_rel = depth / scale;
  let rim_outer = .012 + .011 * chip_field;
  let rim_collar = smoothstep(.00015, .0016, d_rel) *
                   (1. - smoothstep(rim_outer - aa, rim_outer + aa, d_rel));

  // 2) Chipped charcoal-basalt spalls along broken fault margins & knapped outer rock bevels.
  let fold = sin(2.9 * t + phase + 1.5 * q.z);
  let jagged = .036 * sin(15. * t + 6. * q.z) + .026 * (chip_fine - .5);
  let margin = abs(c - .24 - .09 * fold - jagged);
  let spall_w = .052 + .038 * chip_macro;
  let spall_break = smoothstep(.40, .66, chip_field);
  let uncut = 1. - smoothstep(.0004, .004, d_rel);
  let edge_spall = uncut * spall_break * (1. - smoothstep(spall_w - aa, spall_w + aa, margin));

  // 3) Subtle chipped bevel bites on sharp outer rock corners (high |q|).
  let corner = smoothstep(1.30, 1.56, length(q));
  let bevel_chip = uncut * corner * smoothstep(.46, .70, chip_field);

  let basalt_edge = saturate(max(max(rim_collar * .94, edge_spall), bevel_chip));
  let glass = 1. - basalt_edge;
  return vec3f(basalt_edge, glass, 0.);
}

fn granite_obsidian(p: vec3f, n: vec3f, gravity: vec3f, fp: MaterialFootprint,
                    seed: u32, scale: f32, depth: f32) -> GraniteSurface {
  let phase = obsidian_phases(p, fp, seed, scale, depth);
  let cut = fracture_cut(p, scale, seed);
  let q = p / scale;
  let t = dot(q, cut.tangent);
  let scar = cut.across / scale;
  let phi1 = 6.28318 * obs_rand(seed + 19u);
  let phi2 = 6.28318 * obs_rand(seed + 41u);
  let d_rel = depth / scale;
  let bed = smoothstep(.001, .016, d_rel);

  // Two intersecting percussion centers produce sweeping, crescent-shaped
  // conchoidal Wallner ripples across the jet-black obsidian faces.
  let imp1 = vec3f(obs_rand(seed + 3u) - .5, obs_rand(seed + 5u) - .5, obs_rand(seed + 7u) - .5) * 1.4;
  let imp2 = vec3f(obs_rand(seed + 11u) - .5, obs_rand(seed + 13u) - .5, obs_rand(seed + 17u) - .5) * 1.6;
  let v1 = q - imp1;
  let v2 = q - imp2;
  let r1 = max(length(v1), 1e-4);
  let r2 = max(length(v2), 1e-4);
  let dir1 = v1 / r1;
  let dir2 = v2 / r2;

  let shell1 = 6.8 * r1 + 2.9 * t + 1.9 * scar * scar + phi1;
  let shell2 = 5.1 * r2 - 2.3 * t + 1.2 * q.z + phi2;

  // Band-limit conchoidal ripple frequencies against the ray footprint so highlights stay silky.
  let gain_macro = continuum_band_gain(fp.width_m / scale, .6, 2.8);
  let gain_harm = continuum_band_gain(fp.width_m / scale, 2.2, 7.5);
  let gain_fine = continuum_band_gain(fp.width_m / scale, 5.0, 16.0);

  // Stepped asymmetric conchoidal profile (sharp ridge crest, broad dish trough).
  let wave1 = (.078 * gain_macro * cos(shell1) +
               .030 * gain_harm * cos(2.0 * shell1 - .55) +
               .012 * gain_fine * cos(3.0 * shell1 - 1.1));
  let wave2 = (.044 * gain_macro * cos(shell2) +
               .016 * gain_harm * cos(2.0 * shell2 + .40));
  let dish_amp = mix(1.0, 1.38, bed);

  // Subtle planar cleavage facets break broad faces into crisp knapped glass slabs.
  let facet_n = vec3f(
    obs_noise3(q * 2.4 + vec3f(1.3, 0., 0.), seed + 501u) - .5,
    obs_noise3(q * 2.4 + vec3f(0., 2.7, 0.), seed + 503u) - .5,
    obs_noise3(q * 2.4 + vec3f(0., 0., 4.1), seed + 509u) - .5
  );
  // Fine hackle striations radiating off fracture margins.
  let hackle_amp = .018 * gain_fine * exp(-abs(scar) * 2.4);
  let hackle = hackle_amp * cos(22.0 * scar + 6.0 * t + phi1) * cut.tangent;

  let glass_slope = dish_amp * (wave1 * normalize(dir1 + .55 * cut.tangent) + wave2 * dir2) +
                    .075 * gain_macro * facet_n + hackle;
  let glass_n = normalize(n + glass_slope - n * dot(n, glass_slope));

  // True jet-black volcanic obsidian albedo (0.002-0.006 linear) with ultra-subtle
  // cool obsidian-smoke sheen banding along flow lines.
  let flow = obs_noise3(q * vec3f(2.6, 5.2, 3.1) + vec3f(phi1), seed + 613u);
  let sheen = .86 + .18 * sin(shell1) + .12 * (flow - .5);
  let glass_col = mix(vec3f(.0024, .0028, .0036), vec3f(.0017, .0020, .0027), bed) * sheen;
  let glass_rough = clamp(mix(.076 + .040 * flow + .016 * sin(shell1),
                              .050 + .020 * sin(shell1), bed), .044, .145);

  // 8% chipped charcoal-black volcanic basalt bevel/rim edges (NEVER pale grey!).
  let chip_grain = obs_noise3(q * 14.0 + vec3f(phi2), seed + 701u);
  let chip_micro = obs_noise3(q * 34.0, seed + 709u);
  let basalt_col = vec3f(.0092, .0098, .0108) * (.80 + .28 * chip_grain + .14 * chip_micro);
  let basalt_rough = clamp(.56 + .10 * chip_grain + .05 * chip_micro, .48, .72);
  let basalt_slope = .16 * gain_harm * vec3f(chip_grain - .5, chip_micro - .5, (chip_grain - chip_micro) * .7);
  let basalt_n = normalize(n + basalt_slope - n * dot(n, basalt_slope));

  let polish = phase.y;
  let albedo = mix(basalt_col, glass_col, polish);
  let normal = normalize(mix(basalt_n, glass_n, polish));
  let rough = mix(basalt_rough, glass_rough, polish);
  return GraniteSurface(albedo, normal, rough, n, 0., -depth);
}
