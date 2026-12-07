// Thin WGSL raymarch & volumetric wrapper calling pure Loft volcano kernels in caldera.loft.
const KEY = vec3f(-0.52, 0.74, 0.42);
const RIM = vec3f(0.62, 0.54, -0.56);

fn noise_at(p: vec3f) -> f32 {
  return 0.55 * grain3(p) + 0.28 * grain3(2.07 * p + 3.2) + 0.12 * grain3(4.31 * p - 9.7) + 0.05 * grain3(9.4 * p);
}

fn ash_sky(o: vec3f, d: vec3f) -> vec3f {
  let t = sim_time_now();
  let erup = volcano_sig().x;
  let q = d / max(0.15, d.y + 0.28);
  let cloud = noise_at(vec3f(q.xz * 1.65, 1.9 + 0.018 * t));
  let smoke = noise_at(vec3f(q.xz * 3.2 + 0.78 * cloud, 3.3 - 0.025 * t));
  return {{C_SKY}}(d, cloud, smoke, erup);
}

fn relief(x: vec2f) -> f32 {
  let q = vec3f(x.x, 3.1, x.y);
  let f_n = noise_at(q * 0.14);
  let hills = noise_at(q * 0.052 + 3.4);
  let ridge = 1.0 - abs(2.0 * grain3(q * 0.22) - 1.0);
  return {{C_RELIEF}}(x.x, x.y, f_n, hills, ridge);
}

fn surface_height_and_lava(x: vec2f, t: f32) -> vec2f {
  let th = relief(x);
  let cz = x.y + 4.60;
  let r = sqrt(x.x * x.x + cz * cz + 1e-6);
  if r < 2.65 {
    let lh = {{C_LAVA_H}}(x.x, x.y, t);
    if lh >= th { return vec2f(lh, 1.0); }
  }
  return vec2f(th, 0.0);
}

fn ground_color(p: vec3f, fp: f32) -> vec3f {
  let q = p.xz * 1.27 + vec2f(0.12 * grain3(p * 1.9), 0.14 * grain3(p * 2.2 + 3.0));
  let cell = vec2i(floor(q));
  var first = 5.0;
  var next = 6.0;
  for (var y = -1; y < 2; y++) {
    for (var x = -1; x < 2; x++) {
      let c = cell + vec2i(x, y);
      let phase = unpack4x8unorm(continuum_hash(bitcast<u32>(c.x) * 3217u ^ bitcast<u32>(c.y)));
      let v = vec2f(c) + 0.15 + 0.7 * phase.xy - q;
      let r = dot(v, v);
      if r < first { next = first; first = r; } else { next = min(next, r); }
    }
  }
  let crust = smoothstep(0.006, 0.045 + min(fp, 0.15), next - first);
  let grain = noise_at(p * 5.0) + 0.12 * (grain3(p * 64.0) - 0.5) * (1.0 - smoothstep(0.004, 0.021, fp));
  return vec3f(0.026, 0.027, 0.032) * (0.36 + 0.98 * grain) * mix(0.46, 1.0, crust);
}

fn landscape(o: vec3f, d: vec3f, limit: f32, sky: vec3f) -> vec4f {
  let t_now = sim_time_now();
  let vs = volcano_sig();
  let erup = vs.x;
  let slam = vs.w;
  var t = 0.25;
  var last = 0.0;
  for (var i = 0u; i < 110u && last < limit; i++) {
    t = min(t, limit);
    let p = o + t * d;
    let sh = surface_height_and_lava(p.xz, t_now);
    let err = p.y - sh.x;
    if err < 0.0 {
      var lo = last;
      var hi = t;
      for (var k = 0u; k < 6u; k++) {
        let m = 0.5 * (lo + hi);
        let a = o + m * d;
        if a.y > surface_height_and_lava(a.xz, t_now).x { lo = m; } else { hi = m; }
      }
      let x = o + hi * d;
      let final_sh = surface_height_and_lava(x.xz, t_now);
      if final_sh.y > 0.5 {
        let lv_hot = noise_at(vec3f(x.x * 1.45 + 0.28 * t_now, 1.2, (x.z + 4.60) * 1.45 - 0.24 * t_now));
        let lv_col = {{C_LAVA_RAD}}(lv_hot, erup);
        let lhaze = (1.0 - exp(-hi * 0.014)) * 0.35;
        return vec4f(mix(lv_col, sky, lhaze), hi);
      }
      let e = 0.042 + 0.0012 * hi;
      let n = normalize(vec3f(
        relief(x.xz - vec2f(e, 0.0)) - relief(x.xz + vec2f(e, 0.0)),
        2.0 * e,
        relief(x.xz - vec2f(0.0, e)) - relief(x.xz + vec2f(0.0, e))
      ));
      let chips = noise_at(x * vec3f(0.84, 2.4, 0.92));
      let beds = grain3(x * vec3f(0.45, 3.0, 0.51) + 1.8 * chips);
      let rock = {{C_ROCK}}(x, n, chips, beds, erup, slam);
      let bed = ground_color(x, 0.022) * (0.55 + 1.25 * max(0.0, dot(n, KEY))) + rock * 0.58;
      let surface_c = mix(bed, rock, smoothstep(5.5, 13.5, length(x.xz)));
      let haze = 1.0 - exp(-hi * 0.020);
      return vec4f(mix(surface_c, mix(vec3f(0.055, 0.064, 0.082), sky, 0.55), haze), hi);
    }
    last = t;
    t += clamp(err * 0.42, 0.07, 0.78) + 0.012 * t;
  }
  return vec4f(sky, 100.0);
}

fn environment(d: vec3f) -> vec3f {
  return {{C_ENV}}(d, volcano_sig().x);
}

fn scatter(o: vec3f, d: vec3f, t_max: f32, h: vec3f, voice: f32) -> vec3f {
  let v = h - o;
  let x = clamp(dot(d, v), 0.0, t_max);
  let r = v - x * d;
  let plume = exp(-dot(r, r) * 2.8) * smoothstep(0.0, 1.4, t_max) * (0.72 + 0.28 * grain3((o + d * x) * 5.0 + vec3f(0.0, -sim_time_now() * 0.4, 0.0)));
  return vec3f(0.11, 0.012, 0.002) * voice * plume;
}

// Depth-occluded Beat-5 Towering Lava Column + Pyroclastic Cauliflower Ash Dome (Panel 6!).
fn volcano_eruption_volumetric(o: vec3f, d: vec3f, t_scene: f32, base_rgb: vec3f) -> vec3f {
  let vs = volcano_sig();
  let erup = vs.x;
  if erup < 0.015 { return base_rgb; }
  let t_now = sim_time_now();
  let t_mid = (-4.60 - o.z) / select(d.z, -1e-4, abs(d.z) < 1e-4);
  var acc_rgb = vec3f(0.0);
  var acc_a = 0.0;
  for (var k = 0u; k < 16u; k++) {
    let u = (f32(k) / 15.0) * 2.0 - 1.0;
    let ts = t_mid + u * 4.2;
    if ts <= 0.4 || ts >= t_scene { continue; }
    let p = o + d * ts;
    let turb = noise_at(vec3f(p.x * 0.58, p.y * 0.42 - t_now * 2.2, (p.z + 4.60) * 0.58));
    let sl = {{C_PLUME}}(p, t_now, erup, vs.y, vs.z, turb);
    let step_a = clamp(sl.w * 0.26, 0.0, 0.92);
    let trans = 1.0 - acc_a;
    acc_rgb += trans * step_a * sl.rgb;
    acc_a = min(0.97, acc_a + trans * step_a * 0.80);
  }
  return base_rgb * (1.0 - acc_a) + acc_rgb;
}

fn embers(o: vec3f, d: vec3f, t: f32, fp: f32) -> vec3f {
  var light = vec3f(0.0);
  let t_now = sim_time_now();
  let erup = volcano_sig().x;
  let boost = 0.75 + 1.95 * erup;
  for (var i = 0u; i < 5u; i++) {
    let z = 3.5 - f32(i) * 2.25;
    let s = (z - o.z) / min(d.z, -0.01);
    if s <= 0.0 || s >= t { continue; }
    let p = o + s * d;
    let uv = p.xy * 1.35 - vec2f(0.06 * t_now, 0.34 * t_now) + f32(i) * 2.73;
    let c = vec2u(vec2i(floor(uv)));
    let r = unpack4x8unorm(continuum_hash(c.x * 3911u ^ c.y * 1097u ^ i));
    if r.w < (0.86 - 0.08 * erup) { continue; }
    let delta = fract(uv) - (0.12 + 0.76 * r.xy);
    let width = max(0.0022, fp * s * 0.95);
    let particle = length(delta * vec2f(1.0, 0.62));
    let rad = 0.0020 + 0.0045 * r.z;
    light += vec3f(1.35, 0.32, 0.045) * boost * (0.35 + 0.75 * r.z) * (1.0 - smoothstep(rad, rad + width, particle)) * rad / (rad + width);
  }
  return light;
}
