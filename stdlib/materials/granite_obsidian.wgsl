// True 95% razor-sharp mirror-black obsidian shards + 5% matte black volcanic rind.
// Zero pale grey granite: deep conchoidal cleavage facets, Wallner ripples, and dark volcanic cortex.

fn obsidian_cell_hash3(cell: vec3i, seed: u32) -> vec3f {
  let hx = continuum_hash(bitcast<u32>(cell.x) * 73856093u ^ bitcast<u32>(cell.y) * 19349663u ^ bitcast<u32>(cell.z) * 83492791u ^ seed);
  let hy = continuum_hash(hx ^ 0x9e3779b9u);
  let hz = continuum_hash(hy ^ 0x85ebca6bu);
  return vec3f(f32(hx & 1023u), f32(hy & 1023u), f32(hz & 1023u)) / 1023.0;
}

struct ShardSample {
  edge_dist: f32,
  perc_vec: vec3f,
  facet_tilt: vec3f,
  cell_rand: f32,
}

fn obsidian_shard_field(q: vec3f, seed: u32) -> ShardSample {
  let s = f32(seed & 255u) * 0.037;
  let qs = q * 2.25 + vec3f(s, -0.71 * s, 0.43 * s);
  let base = vec3i(floor(qs));
  var d1 = 1e6;
  var d2 = 1e6;
  var best_v = vec3f(0.0);
  var second_v = vec3f(1.0, 0.0, 0.0);
  var best_cell = base;
  for (var dz = -1; dz <= 1; dz++) {
    for (var dy = -1; dy <= 1; dy++) {
      for (var dx = -1; dx <= 1; dx++) {
        let cell = base + vec3i(dx, dy, dz);
        let jitter = 0.14 + 0.72 * obsidian_cell_hash3(cell, seed + 311u);
        let diff = vec3f(cell) + jitter - qs;
        let dist2 = dot(diff, diff);
        if dist2 < d1 {
          d2 = d1;
          second_v = best_v;
          d1 = dist2;
          best_v = diff;
          best_cell = cell;
        } else if dist2 < d2 {
          d2 = dist2;
          second_v = diff;
        }
      }
    }
  }
  let delta = second_v - best_v;
  let delta_len = max(length(delta), 1e-4);
  let edge_dist = max(0.0, dot(0.5 * (best_v + second_v), delta / delta_len));
  let h = obsidian_cell_hash3(best_cell, seed + 997u);
  let tilt = (h * 2.0 - 1.0) * 0.215;
  return ShardSample(edge_dist, best_v, tilt, h.x);
}

// Return (matte black volcanic rind ~5%, razor mirror-black obsidian glass ~95%, granite 0%).
fn obsidian_phases(p: vec3f, fp: MaterialFootprint, seed: u32, scale: f32, depth: f32) -> vec3f {
  let cut = fracture_cut(p, scale, seed);
  let q = p / scale;
  let t = dot(q, cut.tangent);
  let c = cut.across / scale;
  let phase = 6.28318 * f32(continuum_hash(seed + 73u) & 1023u) / 1023.0;
  let fold = sin(3.4 * t + phase + 1.9 * q.z);
  let chip = 0.018 * sin(19.0 * t + 7.0 * q.z) * sin(11.0 * q.z - 5.0 * t);
  let aa = clamp(0.55 * fp.width_m / scale, 0.005, 0.040);
  let bed = smoothstep(0.0008, 0.015, depth / scale);
  // Narrow oxidized volcanic rind selvage hugging fracture borders (~5.0% area); freshly cleaved beds are 100% pure glass.
  let rind_half_w = 0.048 + 0.012 * sin(5.1 * t + 2.3 * q.z + phase);
  let rind_band = (1.0 - smoothstep(rind_half_w - aa, rind_half_w + aa, abs(c - 0.54 - 0.13 * fold - chip))) * (1.0 - bed);
  let glass = 1.0 - rind_band;
  return vec3f(rind_band, glass, 0.0);
}

fn granite_obsidian(p: vec3f, n: vec3f, gravity: vec3f, fp: MaterialFootprint,
                    seed: u32, scale: f32, depth: f32) -> GraniteSurface {
  let phase = obsidian_phases(p, fp, seed, scale, depth);
  let cut = fracture_cut(p, scale, seed);
  let q = p / scale;
  let t = dot(q, cut.tangent);
  let scar = cut.across / scale;
  let aa_scale = fp.width_m / max(scale, 0.01);
  let detail_vis = 1.0 - smoothstep(0.07, 0.34, aa_scale);

  // Razor-sharp intersecting conchoidal cleavage shards + concentric Wallner fracture ripples.
  let shard = obsidian_shard_field(q, seed);
  let perc_r = length(shard.perc_vec);
  let perc_dir = shard.perc_vec / max(perc_r, 0.001);
  let wallner_phase = 15.5 * perc_r + 2.1 * sin(4.8 * t + 3.2 * q.z + f32(seed & 15u));
  let wallner_amp = 0.075 * exp(-0.85 * perc_r) * detail_vis;
  let wallner_slope = wallner_amp * cos(wallner_phase) * perc_dir;

  // Macro conchoidal shell waves sweeping across each volcanic glass fracture face.
  let shell = 6.4 * t + 4.9 * scar * scar + 1.9 * q.z + f32(seed & 15u);
  let shell_slope = (0.078 * sin(shell) + 0.026 * sin(2.4 * shell) * detail_vis) * cut.tangent;

  // Crisp facet normal tilt per obsidian shard + razor ridge micro-bevel.
  let ridge_w = max(0.032, 1.85 * aa_scale);
  let ridge = 1.0 - smoothstep(0.0, ridge_w, shard.edge_dist);
  let facet_n_delta = shard.facet_tilt * (0.72 + 0.28 * detail_vis) * (1.0 - 0.55 * ridge);
  let raw_slope = facet_n_delta + shell_slope + wallner_slope;
  let tangent_slope = raw_slope - n * dot(n, raw_slope);
  let glass_raw = n + tangent_slope;
  let glass_n = select(n, normalize(glass_raw), dot(glass_raw, glass_raw) > 1e-8);

  // Tiny 5% matte black volcanic rind cortex (deep charcoal-black, NEVER pale grey!).
  let grain = sin(dot(p, vec3f(43.0, 67.0, -29.0)) + 0.85 * sin(37.0 * p.y));
  let rind_bump = 0.045 * detail_vis * vec3f(
    sin(51.0 * p.x + 19.0 * p.z),
    sin(47.0 * p.y - 23.0 * p.x),
    sin(53.0 * p.z + 17.0 * p.y)
  );
  let rind_raw = n + (rind_bump - n * dot(n, rind_bump));
  let rind_n = select(n, normalize(rind_raw), dot(rind_raw, rind_raw) > 1e-8);

  let rind_albedo = vec3f(0.0052, 0.0055, 0.0062) * (0.93 + 0.14 * grain);
  // True abyssal jet-black volcanic glass albedo (0.0020 - 0.0036) with razor-crisp mirror polish.
  let glass_albedo = vec3f(0.0020, 0.0024, 0.0033) * (0.92 + 0.14 * cos(shell) + 0.08 * shard.cell_rand);
  let polish = phase.y;
  let normal_raw = mix(rind_n, glass_n, polish);
  let normal = select(n, normalize(normal_raw), dot(normal_raw, normal_raw) > 1e-8);

  let glass_rough = clamp(0.042 + 0.022 * abs(sin(shell)) + 0.062 * ridge + 0.018 * shard.cell_rand, 0.036, 0.135);
  let rind_rough = clamp(0.56 + 0.065 * grain, 0.48, 0.68);
  let rough = mix(rind_rough, glass_rough, polish);

  return GraniteSurface(mix(rind_albedo, glass_albedo, polish), normal, rough, n, 0.0, -depth);
}
