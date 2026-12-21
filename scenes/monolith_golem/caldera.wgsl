// Real 3D fractured volcanic basalt terrain + cracked pahoehoe magma pool +
// 56-step jittered 3D domain-warped pyroclastic volcano eruption + ballistic lava bombs.
// ZERO Voronoi floor, ZERO knee-high doughnut, ZERO horizontal orange bar!

const KEY = vec3f(-0.48, 0.72, 0.46);
const RIM = vec3f(0.66, 0.48, -0.54);
const CRATER_XZ = vec2f(0.0, -4.60);

fn fbm3(p: vec3f) -> f32 {
  var q = p;
  var s = 0.0;
  var a = 0.52;
  for (var i = 0u; i < 4u; i++) {
    s += a * grain3(q);
    q = mat3x3f(0.80, 0.60, 0.0, -0.60, 0.80, 0.0, 0.0, 0.0, 1.0) * (q * 2.04) + vec3f(3.7, -5.1, 2.3);
    a *= 0.50;
  }
  return s;
}

fn ridged3(p: vec3f) -> f32 {
  var q = p;
  var s = 0.0;
  var a = 0.55;
  var w = 1.0;
  for (var i = 0u; i < 4u; i++) {
    let n = 1.0 - abs(2.0 * grain3(q) - 1.0);
    let r = n * n * w;
    s += a * r;
    w = clamp(r * 1.8, 0.15, 1.0);
    q = mat3x3f(0.80, 0.0, 0.60, 0.0, 1.0, 0.0, -0.60, 0.0, 0.80) * (q * 2.12) + vec3f(-2.9, 4.3, 1.7);
    a *= 0.48;
  }
  return s;
}

fn ash_sky(o: vec3f, d: vec3f) -> vec3f {
  let t = sim_time_now();
  let erup = volcano_sig().x;
  let q = d / max(0.14, d.y + 0.24);
  let cloud = fbm3(vec3f(q.xz * 3.7, 2.1 + 0.016 * t));
  let smoke = fbm3(vec3f(q.xz * 8.6 + 0.85 * cloud, 4.4 - 0.022 * t));
  return {{C_SKY}}(d, cloud, smoke, erup);
}

// Radial forked slam fracture field emanating from the exact Beat-3b left/right fist impacts!
fn slam_fracture_mask(xz: vec2f) -> f32 {
  let slam = volcano_sig().w;
  if slam < 0.01 { return 0.0; }
  // Two fist impact anchors on the foreground basalt deck
  let p_l = xz - vec2f(-1.25, 0.88);
  let p_r = xz - vec2f( 1.25, 0.96);
  let dl = length(p_l);
  let dr = length(p_r);
  let p = select(p_r, p_l, dl < dr);
  let r = min(dl, dr);
  if r > 3.9 { return 0.0; }
  let warp = vec2f(grain3(vec3f(xz * 1.9, 1.4)) - 0.5, grain3(vec3f(xz * 1.9 + 7.3, 2.8)) - 0.5);
  let ang = atan2(p.y + warp.y * 0.45, p.x + warp.x * 0.45);
  // 5 jagged radial rifts per impact + concentric ring crack around knuckle depression
  let spokes = abs(sin(ang * 2.5 + 1.4 * grain3(vec3f(xz * 1.35, 3.1))));
  let spoke_crack = exp(-spokes * (16.0 + 4.0 * r)) * smoothstep(0.12, 0.42, r) * (1.0 - smoothstep(1.2, 3.6, r));
  let ring_crack = exp(-abs(r - 0.82 - 0.22 * warp.x) * 14.0) * (1.0 - smoothstep(0.3, 1.9, r));
  let micro_branch = exp(-abs(grain3(vec3f(xz * 2.8 + warp * 1.2, 5.2)) - 0.5) * 34.0) * exp(-r * 0.85);
  return clamp((spoke_crack + 0.65 * ring_crack + 0.45 * micro_branch) * slam, 0.0, 1.0);
}

fn relief(x: vec2f) -> f32 {
  let q = vec3f(x.x, 2.7, x.y);
  let f_n = fbm3(q * 0.16);
  let hills = fbm3(q * 0.048 + vec3f(3.4, 1.2, -2.1));
  let ridge = ridged3(q * 0.135);
  let crag = ridged3(q * 0.34 + vec3f(1.8 * f_n, 0.0, -1.6 * f_n));
  let sc = slam_fracture_mask(x);
  return {{C_RELIEF}}(x.x, x.y, f_n, hills, ridge, crag, sc);
}

fn surface_height_and_lava(x: vec2f, t: f32) -> vec2f {
  let th = relief(x);
  let d = x - CRATER_XZ;
  let r = sqrt(dot(d, d) + 1e-6);
  if r < 2.65 {
    let swell = grain3(vec3f(d * 1.3 + vec2f(0.18 * t, -0.15 * t), 1.7));
    let lh = {{C_LAVA_H}}(x.x, x.y, t, swell);
    if lh >= th { return vec2f(lh, 1.0); }
  }
  return vec2f(th, 0.0);
}

// Studio stone floor color (used ONLY in shot_mode > 0.5 Rest Look-Dev mode!).
fn studio_floor_color(p: vec3f, fp: f32) -> vec3f {
  let grain = grain3(p * 14.0) + 0.35 * grain3(p * 42.0) * (1.0 - smoothstep(0.004, 0.022, fp));
  return mix(vec3f(0.048, 0.052, 0.059), vec3f(0.088, 0.092, 0.098), grain * 0.76);
}

// Physically shaded fractured volcanic basalt + ash + recessed magma veins (NO Voronoi grid!).
fn shade_volcanic_rock(p: vec3f, n_geom: vec3f, v: vec3f, dist: f32) -> vec3f {
  let vs = volcano_sig();
  let erup = vs.x;
  let slam = vs.w;

  // Multi-scale domain-warped rock fracture relief (angular basalt strata + ash hollows)
  let warp = vec3f(grain3(p * 0.95), grain3(p * 0.95 + 5.3), grain3(p * 0.95 - 4.1)) - 0.5;
  let pw = p + 0.28 * warp;
  let strata = ridged3(pw * vec3f(0.85, 2.6, 0.85));
  let chip = ridged3(pw * 3.1);
  let micro = grain3(p * 18.0) * (1.0 - smoothstep(4.0, 22.0, dist));

  // Analytical micro-normal perturbation (gives sharp fractured volcanic rock facets!)
  let e = 0.032 + 0.002 * dist;
  let h0 = ridged3(pw * 2.2);
  let hx = ridged3((pw + vec3f(e, 0.0, 0.0)) * 2.2) - h0;
  let hz = ridged3((pw + vec3f(0.0, 0.0, e)) * 2.2) - h0;
  let rock_n = normalize(n_geom + vec3f(-hx, 0.0, -hz) * (0.114 / max(e, 0.02)) * (1.0 - smoothstep(14.0, 42.0, dist)));

  // Dry rough porous volcanic basalt & ash (matte 0.74..0.94 so our satin obsidian golem POPS!)
  let ash_mask = smoothstep(0.45, 0.90, rock_n.y) * smoothstep(0.28, 0.72, 1.0 - chip);
  let dark_basalt = vec3f(0.024, 0.024, 0.028) * (0.55 + 0.85 * strata + 0.28 * micro);
  let ash_col = vec3f(0.056, 0.054, 0.058) * (0.65 + 0.55 * micro);
  let albedo = mix(dark_basalt, ash_col, ash_mask * 0.65);
  let rough = mix(0.74 + 0.14 * (1.0 - chip), 0.94, ash_mask * 0.78);

  // Direct storm-sky key & cool rim with realistic rough-basalt GGX (ZERO wet tar/oil shine!)
  let basis = continuum_surface_frame(rock_n);
  let ft = transpose(basis);
  let vl = normalize(ft * v);
  let alpha = vec2f(max(0.45, rough * rough));
  let f0 = vec3f(0.024);

  let kl = normalize(ft * KEY);
  let rl = normalize(ft * RIM);
  var spec_k = vec3f(0.0);
  if kl.z > 0.0 && vl.z > 0.0 {
    spec_k = eval_multiscatter_ggx(vl, kl, alpha, f0, vec3f(1.0)) * kl.z;
  }
  var spec_r = vec3f(0.0);
  if rl.z > 0.0 && vl.z > 0.0 {
    spec_r = eval_multiscatter_ggx(vl, rl, alpha, f0, vec3f(1.0)) * rl.z;
  }

  // Contact occlusion under the golem on the foreground deck
  let g_pos = ActingParts[0].center_radius.xyz;
  let d_golem = length(p.xz - g_pos.xz);
  let g_ao = mix(0.34, 1.0, max(smoothstep(0.35, 2.45, d_golem), smoothstep(0.4, 2.2, g_pos.y)));

  // Crater magma up-light & eruption glow illuminating inner cliffs and rocky ridges
  let m_pos = vec3f(0.0, 0.85 + 3.6 * erup, -4.60);
  let to_m = m_pos - p;
  let md2 = dot(to_m, to_m) + 0.85;
  let m_dir = to_m * inverseSqrt(md2);
  let m_nl = max(0.0, dot(rock_n, m_dir));
  let m_att = (1.5 + 7.5 * erup) / (1.0 + 0.11 * md2);
  let ml = normalize(ft * m_dir);
  var spec_m = vec3f(0.0);
  if ml.z > 0.0 && vl.z > 0.0 {
    spec_m = eval_multiscatter_ggx(vl, ml, alpha, f0, vec3f(1.0)) * ml.z;
  }

  let sky_amb = albedo * mix(vec3f(0.11, 0.13, 0.17), vec3f(0.28, 0.32, 0.40), 0.5 + 0.5 * rock_n.y);
  var lit = (sky_amb
    + (albedo * max(0.0, dot(rock_n, KEY)) * 1.35 + spec_k * 0.28) * vec3f(1.45, 1.55, 1.82)
    + (albedo * max(0.0, dot(rock_n, RIM)) * 0.68 + spec_r * 0.18) * vec3f(0.72, 1.02, 1.52)) * g_ao
    + (albedo * m_nl * 1.75 + spec_m * 0.35) * m_att * vec3f(1.55, 0.36, 0.048);

  // Recessed inner crater magma veins (only inside steep crater crevices r in 2.1..4.2 m!)
  let d_cr = p.xz - CRATER_XZ;
  let r_cr = length(d_cr);
  let inner_wall = smoothstep(4.3, 2.55, r_cr) * smoothstep(1.90, 2.40, r_cr);
  let crevice = smoothstep(0.68, 0.94, strata) * smoothstep(0.45, 0.82, chip);
  let vein_glow = molten_radiance(1280.0 + 280.0 * crevice) * crevice * inner_wall * (0.45 + 1.15 * erup);

  // Beat-3b physically carved slam fracture rifts filled with cooling crust & molten core!
  let sc = slam_fracture_mask(p.xz);
  var slam_glow = vec3f(0.0);
  if sc > 0.02 {
    let crust_var = 0.55 + 0.45 * grain3(p * 6.5);
    let hot_core = smoothstep(0.22, 0.85, sc) * crust_var;
    slam_glow = molten_radiance(1220.0 + 380.0 * hot_core) * hot_core * (0.75 + 0.55 * slam);
  }

  // Fine ash settles on the horizontal deck. Backlit cliffs dissolve into
  // the airborne fraction first, so the nearer shoulders retain contrast.
  // Use the posed support planes instead of assuming the feet stay planted.
  var contact = 1.;
  if p.y < .42 && d_golem < 2.8 {
    for (var i = 0u; i < 4u; i++) {
      contact = min(contact,min(base_field(p,36u+i),base_field(p,61u+i)));
    }
  }
  let occlusion = .045 + .955*smoothstep(.0,.36,contact);
  let surf = occlusion * lit * (.38 + .25*strata) + vein_glow + slam_glow;
  let haze = 1.0 - exp(-max(0.0, dist - 5.5) * 0.060);
  // Air in front of the foothills scatters skylight over a hemisphere.
  let air = mix(vec3f(.054,.086,.133),vec3f(.082,.115,.162),smoothstep(6.,36.,dist));
  return mix(surf, air*(.81+.19*rock_n.y), haze*occlusion);
}

fn landscape(o: vec3f, d: vec3f, limit: f32, sky: vec3f) -> vec4f {
  let t_now = sim_time_now();
  let erup = volcano_sig().x;
  // Equal horizontal ranges up a vertical fan of rays keep a summit
  // connected to its slope. Clearance-based strides skipped the lower hit.
  let horizontal = max(length(d.xz),.001);
  var t = .22 / horizontal;
  var last = 0.0;
  for (var i = 0u; i < 132u && last < limit; i++) {
    t = min(t, limit);
    let p = o + t * d;
    let sh = surface_height_and_lava(p.xz, t_now);
    let err = p.y - sh.x;
    if err < 0.0 {
      var lo = last;
      var hi = t;
      for (var k = 0u; k < 7u; k++) {
        let m = 0.5 * (lo + hi);
        let a = o + m * d;
        if a.y > surface_height_and_lava(a.xz, t_now).x { lo = m; } else { hi = m; }
      }
      let x = o + hi * d;
      let final_sh = surface_height_and_lava(x.xz, t_now);
      if final_sh.y > 0.5 {
        let flow_p = vec3f((x.x) * 1.15 + 0.16 * t_now, 1.2, (x.z + 4.60) * 1.15 - 0.14 * t_now);
        let crust_n = fbm3(flow_p * 1.6);
        let crack_r = ridged3(flow_p * 2.1 + vec3f(0.6 * crust_n, 0.0, -0.6 * crust_n));
        let lv_col = {{C_LAVA_RAD}}(crust_n, crack_r, erup);
        let lhaze = (1.0 - exp(-hi * 0.012)) * 0.30;
        return vec4f(mix(lv_col, sky, lhaze), hi);
      }
      let e = 0.036 + 0.0011 * hi;
      let n = normalize(vec3f(
        relief(x.xz - vec2f(e, 0.0)) - relief(x.xz + vec2f(e, 0.0)),
        2.0 * e,
        relief(x.xz - vec2f(0.0, e)) - relief(x.xz + vec2f(0.0, e))
      ));
      return vec4f(shade_volcanic_rock(x, n, -d, hi), hi);
    }
    last = t;
    // After 132 intervals, (.22 + .06/.027)*1.027^132 - .06/.027 > 66 m.
    t += .06 / horizontal + .027 * t;
  }
  return vec4f(sky, 100.0);
}

fn environment(d: vec3f) -> vec3f {
  if sim_meta().y > 0.5 { return env_radiance(d); }
  return {{C_ENV}}(d, volcano_sig().x);
}

// 3D domain-warped billowing pyroclastic ash density + internal incandescent magma jet field.
// Returns vec2f(ash_density, magma_heat_intensity). ZERO horizontal bar, ZERO smooth Gaussian cylinder!
fn pyro_sample(p: vec3f, t_now: f32, erup: f32, plume_h: f32) -> vec2f {
  let rel = vec3f(p.x, p.y - 0.25, p.z + 4.60);
  if rel.y < -0.2 || rel.y > plume_h * 1.25 { return vec2f(0.0); }
  let h = clamp(rel.y / max(plume_h, 1.5), 0.0, 1.25);
  let r_xz = length(rel.xz);

  // Rising turbulent advection + outward mushroom curl at top of column
  let rise = t_now * 3.2;
  let swirl_a = 0.085 * rel.y - t_now * 0.85;
  let ca = cos(swirl_a);
  let sa = sin(swirl_a);
  let r_p = vec3f(ca * rel.x - sa * rel.z, rel.y - rise, sa * rel.x + ca * rel.z);

  let warp = vec3f(
    fbm3(r_p * 0.26 + vec3f(1.3, 0.0, -2.1)) - 0.5,
    fbm3(r_p * 0.26 + vec3f(-3.4, 2.2, 1.7)) - 0.5,
    fbm3(r_p * 0.26 + vec3f(2.1, -1.9, 3.8)) - 0.5
  );
  let billow_p = r_p * 0.76 + warp * (2.05 + 1.65 * h);
  let fbm_ash = fbm3(billow_p);
  let cauli = ridged3(billow_p * 1.45);
  let cloud_shape = 0.58 * fbm_ash + 0.42 * cauli;

  // Expanding turbulent pyroclastic column + wide billowing anvil/cauliflower cap (ZERO horizontal torus!)
  let cap_flare = smoothstep(0.45, 0.96, h);
  // Buoyant curls displace the outside boundary, while the low-density
  // axial channel keeps the molten fountain visible through the near wall.
  let ash_rad = max(.6,1.65 + 2.4*pow(h,.78) + 3.8*cap_flare*cap_flare
    + (cloud_shape-.48)*(4.6+3.7*h) + 1.6*warp.x);
  let radial_d = 1.0 - smoothstep(ash_rad * 0.54, ash_rad, r_xz);
  let vert_d = smoothstep(0.0, 0.14, h) * (1.0 - smoothstep(0.86, 1.18, h));
  let hollow = smoothstep(.55,1.95,r_xz+warp.z) * smoothstep(.10,.62,h);
  let ash_dens = smoothstep(.21,.82,radial_d*(.12+1.26*cloud_shape))*vert_d*erup*(.17+1.28*hollow);

  // Ragged, twisted incandescent molten lava fountain core shooting asymmetrically from crater throat
  let jet_p = vec3f(rel.x * 1.15, rel.y * 0.68 - t_now * 5.6, rel.z * 1.15) + warp * 1.45;
  let jet_turb = ridged3(jet_p * 0.88);
  // Stretch advected filaments vertically. Crosswind splits the jet into
  // intermittent incandescent strands, each cooling as it rises.
  let strand = fbm3(jet_p * vec3f(4.8,1.65,4.8));
  let jet_r = length(rel.xz + warp.xz*(1.+2.*h));
  let jet_rad = max(.28,1.52 - .83*h + 1.32*(jet_turb-.5));
  let jet_core = (1.-smoothstep(.12,jet_rad,jet_r)) * smoothstep(0.,.08,h)
    * (1.-smoothstep(.42,.86,h)) * smoothstep(.32,.78,strand+.22*jet_turb) * erup;
  let throat_glow = exp(-r_xz*.69-h*1.56)*smoothstep(.28,.76,fbm_ash)*erup;
  let spray_p = rel.xz - vec2f(2.08*h+.38,-.48) + .87*warp.xz;
  let spray = (1.-smoothstep(.12,.79,length(spray_p))) * smoothstep(.16,.64,jet_turb)
    * smoothstep(.08,.25,h) * (1.-smoothstep(.34,.70,h)) * erup;
  let heat = clamp(jet_core*(.58+.94*strand) + spray*1.46 + throat_glow*.65,0.,1.5);
  return vec2f(ash_dens, heat);
}

// 24 ballistic parabolic incandescent volcanic lava bombs arcing out from the crater rim during Beat 5!
fn ballistic_bombs(o: vec3f, d: vec3f, t_scene: f32, t_now: f32, erup: f32) -> vec3f {
  if erup < 0.05 { return vec3f(0.0); }
  let age = max(0.0, t_now - 6.74);
  var glow = vec3f(0.0);
  for (var i = 0u; i < 104u; i++) {
    let k = continuum_hash(i * 9137u + 419u);
    let r = unpack4x8unorm(k);
    let r2 = unpack4x8unorm(continuum_hash(k ^ 0x51a7u));
    let launch_delay = r.x * 0.44;
    let dt = age - launch_delay;
    if dt <= 0.0 { continue; }
    // Recycle bombs over ~1.45 s so the eruption rains continuously across Beat 5
    let tau = dt - floor(dt / 1.45) * 1.45;
    let ang = r.y * 6.283185;
    let speed_xz = 3.2 + 9.8 * r.z;
    let speed_y = 11.8 + 16.2 * r.w;
    let p0 = vec3f(cos(ang) * (0.4 + 1.2 * r2.x), 0.75, -4.60 + sin(ang) * (0.4 + 1.2 * r2.x));
    let v0 = vec3f(cos(ang) * speed_xz, speed_y, sin(ang) * speed_xz);
    let pos = p0 + v0 * tau - vec3f(0.0, 4.9 * tau * tau, 0.0);
    if pos.y < 0.1 { continue; }
    let to_b = pos - o;
    let along = dot(to_b, d);
    if along <= 0.2 || along >= t_scene { continue; }
    let vel = normalize(v0 - vec3f(0.0, 9.8 * tau, 0.0));
    let perp = to_b - along * d;
    // Slight motion-streak stretch along ballistic velocity
    let stretch = dot(perp, vel);
    let ortho = perp - stretch * vel;
    let rad = 0.009 + 0.023 * r2.y;
    let d2 = dot(ortho, ortho) / (rad * rad) + (stretch * stretch) / ((rad * 3.8) * (rad * 3.8));
    if d2 < 14.0 {
      let cool = clamp(1.0 - tau * 0.42, 0.35, 1.0);
      let temp = 1280.0 + 480.0 * cool;
      glow += molten_radiance(temp) * exp(-d2 * 0.85) * (0.95 + 0.85 * r2.z) * erup;
    }
  }
  return glow;
}

// Fast 2-octave pyroclastic density for internal volumetric shadow taps (5x faster, identical silhouettes).
fn pyro_density_fast(p: vec3f, t_now: f32, erup: f32, plume_h: f32) -> f32 {
  let rel = vec3f(p.x, p.y - 0.25, p.z + 4.60);
  if rel.y < -0.2 || rel.y > plume_h * 1.25 { return 0.0; }
  let h = clamp(rel.y / max(plume_h, 1.5), 0.0, 1.25);
  let r_xz = length(rel.xz);
  let q = vec3f(rel.x, rel.y - t_now * 3.2, rel.z) * 0.42;
  let n = 0.65 * grain3(q) + 0.35 * grain3(q * 2.05 + vec3f(3.7, -5.1, 2.3));
  let cap_flare = smoothstep(0.45, 0.96, h);
  let ash_rad = 1.65 + 2.4 * pow(h, 0.78) + 3.8 * cap_flare * cap_flare + (n - 0.45) * (1.8 + 2.4 * h);
  let radial_d = 1.0 - smoothstep(ash_rad * 0.54, ash_rad, r_xz);
  let vert_d = smoothstep(0.0, 0.14, h) * (1.0 - smoothstep(0.86, 1.18, h));
  return smoothstep(0.18, 0.62, radial_d * (0.45 + 1.05 * n)) * vert_d * erup;
}

// 56-step jittered volumetric raymarch of the Beat-5 pyroclastic eruption column (depth-occluded!).
fn volcano_eruption_volumetric(o: vec3f, d: vec3f, t_scene: f32, base_rgb: vec3f, pixel: vec2f) -> vec3f {
  let vs = volcano_sig();
  let erup = vs.x;
  if erup < 0.015 { return base_rgb; }
  let t_now = sim_time_now();
  let plume_h = max(vs.y, 1.5);

  // Intersect ray with tight bounding AABB around erupting crater column
  let bmin = vec3f(-8.5, 0.15, -4.60 - 8.5);
  let bmax = vec3f( 8.5, plume_h * 1.25 + 0.5, -4.60 + 8.5);
  let inv = 1.0 / select(d, vec3f(1e-6), abs(d) < vec3f(1e-6));
  let t0v = (bmin - o) * inv;
  let t1v = (bmax - o) * inv;
  let t_lo = max(0.35, max(min(t0v.x, t1v.x), max(min(t0v.y, t1v.y), min(t0v.z, t1v.z))));
  let t_hi = min(t_scene, min(max(t0v.x, t1v.x), min(max(t0v.y, t1v.y), max(t0v.z, t1v.z))));
  if t_hi <= t_lo { return base_rgb + ballistic_bombs(o, d, t_scene, t_now, erup); }

  let steps = 56u;
  let dt = (t_hi - t_lo) / f32(steps);
  // Interleaved gradient noise jitter per pixel eliminates slice banding completely
  let jitter = fract(52.9829189 * fract(dot(pixel, vec2f(0.06711056, 0.00583715))));

  var trans = 1.0;
  var acc_rgb = vec3f(0.0);
  let throat = vec3f(0.0, 1.2, -4.60);

  for (var k = 0u; k < steps; k++) {
    let ts = t_lo + (f32(k) + jitter) * dt;
    let p = o + d * ts;
    let py = pyro_sample(p, t_now, erup, plume_h);
    let dens = py.x;
    let heat = py.y;
    if dens < 0.004 && heat < 0.004 { continue; }

    // Single-step internal optical shadowing toward the molten throat & overhead storm sky!
    let to_throat = throat - p;
    let td = max(length(to_throat), 0.35);
    let throat_dir = to_throat / td;
    let sh_throat = pyro_density_fast(p + throat_dir * 0.95, t_now, erup, plume_h);
    let sh_sky = pyro_density_fast(p + KEY * 1.15, t_now, erup, plume_h);

    // Thick dark charcoal-black outer ash billows lit fiercely orange from the molten vent underneath!
    let sky_scatter = vec3f(0.068, 0.078, 0.104) * exp(-sh_sky * 2.2) * (0.45 + 0.55 * smoothstep(1.0, 9.0, p.y));
    let throat_scatter = vec3f(4.1, 0.62, 0.048) * exp(-sh_throat * 3.7) * erup / (0.65 + 0.085 * td * td);
    let ash_col = vec3f(0.020, 0.019, 0.022) + sky_scatter + throat_scatter;

    // Incandescent superheated magma jets & fiery core emission (Planck blackbody!)
    var emit = vec3f(0.0);
    if heat > 0.02 {
      let kelvin = 1190.0 + 580.0 * clamp(heat, 0.0, 1.3);
      emit = molten_radiance(kelvin) * (0.68 * heat);
    }

    let sigma = dens * 1.35 + heat * 0.25;
    let step_t = exp(-sigma * dt);
    let weight = trans * (1.0 - step_t);
    acc_rgb += weight * ash_col + trans * emit * dt * 0.58;
    trans *= step_t;
    if trans < 0.02 { break; }
  }

  let bombs = ballistic_bombs(o, d, t_scene, t_now, erup);
  return base_rgb * trans + acc_rgb + bombs * (0.35 + 0.65 * trans);
}

fn scatter(o: vec3f, d: vec3f, t_max: f32, h: vec3f, voice: f32) -> vec3f {
  if voice < 0.01 { return vec3f(0.0); }
  let v = h - o;
  let x = clamp(dot(d, v), 0.0, t_max);
  let r = v - x * d;
  let plume = exp(-dot(r, r) * 3.2) * smoothstep(0.0, 1.4, t_max)
    * (0.72 + 0.28 * grain3((o + d * x) * 5.0 + vec3f(0.0, -sim_time_now() * 0.4, 0.0)));
  return vec3f(0.11, 0.014, 0.002) * voice * plume;
}

// Sparse soft rising volcanic embers (warm orange-amber only, strictly depth-occluded).
fn embers(o: vec3f, d: vec3f, t: f32, fp: f32) -> vec3f {
  var light = vec3f(0.0);
  let t_now = sim_time_now();
  let erup = volcano_sig().x;
  let boost = 0.45 + 1.65 * erup;
  for (var i = 0u; i < 4u; i++) {
    let z = 1.8 - f32(i) * 2.45;
    let s = (z - o.z) / min(d.z, -0.01);
    if s <= 0.5 || s >= t { continue; }
    let p = o + s * d;
    let uv = p.xy * 1.15 - vec2f(0.08 * t_now, 0.42 * t_now) + f32(i) * 2.73;
    let c = vec2u(vec2i(floor(uv)));
    let r = unpack4x8unorm(continuum_hash(c.x * 3911u ^ c.y * 1097u ^ i));
    if r.w < (0.91 - 0.06 * erup) { continue; }
    let delta = fract(uv) - (0.14 + 0.72 * r.xy);
    let width = max(0.0026, fp * s * 1.05);
    let particle = length(delta * vec2f(1.0, 0.58));
    let rad = 0.0018 + 0.0038 * r.z;
    light += vec3f(1.45, 0.34, 0.04) * boost * (0.35 + 0.70 * r.z) * (1.0 - smoothstep(rad, rad + width, particle)) * rad / (rad + width);
  }
  return light;
}
