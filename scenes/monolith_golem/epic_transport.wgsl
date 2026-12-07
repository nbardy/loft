{{STORAGE}}
{{CORE}}
{{LATTICE}}
{{GRAD}}
{{SPECTRA}}
{{MICRO_FILTER}}
{{ATOMS}}
{{DFG}}
{{PBR}}
{{MICRO_SURFACE}}
{{STUDY}}
{{OBSERVATION_TYPE}}
{{OBSERVER}}
{{GRANITE}}
{{CUT}}
{{MATERIAL}}
{{MOLTEN}}
{{SOCKET_CUT}}
{{GEOMETRY}}
{{CALDERA}}

@group(1) @binding(0) var<storage, read> ActingParts: array<ActingPart>;
@group(1) @binding(1) var<storage, read> ContinuumBank: array<ContinuumRow>;
fn continuum_load(i: u32) -> ContinuumRow { return ContinuumBank[i]; }

@vertex fn vs_epic(@builtin(vertex_index) i: u32) -> @builtin(position) vec4f {
  return vec4f(array(vec2f(-1.0, -1.0), vec2f(3.0, -1.0), vec2f(-1.0, 3.0))[i], 0.0, 1.0);
}

struct Lens { o: vec3f, d: vec3f, pitch: f32 }

fn camera_ray(pixel: vec2f) -> Lens {
  let sm = sim_meta();
  let t = sm.x;
  let shot_mode = sm.y;
  let tx = sm.z;
  let ty = sm.w;
  let o = {{C_CAM_EYE}}(t, shot_mode, tx, ty);
  let look = {{C_CAM_AT}}(t, shot_mode, tx, ty);
  let half_h = {{C_CAM_FOV}}(t, shot_mode);
  let f = normalize(look - o);
  let right = normalize(cross(f, vec3f(0.0, 1.0, 0.0)));
  let up = cross(right, f);
  let uv = (pixel - 0.5 * vec2f(frame.size.xy)) * vec2f(1.0, -1.0);
  let pitch = (2.0 * half_h) / f32(frame.size.y);
  return Lens(o, normalize(f + pitch * (right * uv.x + up * uv.y)), pitch);
}

struct Finish { a: vec3f, n: vec3f, r: f32, e: vec3f }

fn finish(p: vec3f, n: vec3f, v: vec3f, id: u32, w: f32) -> Finish {
  if id == LAND {
    let grain = grain3(13.0 * p);
    let slope = vec3f(grain3(13.0 * p + 0.09) - grain, 0.0, grain3(13.0 * p - 0.13) - grain);
    return Finish(ground_color(p, w), normalize(n + 0.24 * slope * (1.0 - smoothstep(0.01, 0.05, w))), 0.90, vec3f(0.0));
  }
  let q = local(p, id);
  if id >= EYES {
    return Finish(vec3f(0.008, 0.003, 0.001), n, 0.28, socket_ember(q, w, id - EYES, vocal_drive()));
  }
  let rot = ActingParts[id].rotation;
  let inv = {{CONJUGATE}}(rot);
  let ln = {{ROTATE}}(inv, n);
  let fp = continuum_fp_from_cone(w, ln, {{ROTATE}}(inv, v));
  let seed = seed_of(id);
  let scale = scale_of(id);
  let depth = max(0.0, -base_field(p, id));
  let s = granite_obsidian(q, ln, {{ROTATE}}(inv, vec3f(0.0, -1.0, 0.0)), fp, seed, scale, depth);
  var emit = vec3f(0.0);
  if id == HEAD {
    let vd = vocal_drive();
    emit = socket_lava(q, socket(q), depth, vd);
    // Warm lipless stone furnace jaw throat glow strictly on Beat 4-5 roar!
    let gape = ActingParts[HEAD].controls.z;
    if vd.y > 0.02 && gape > 0.05 {
      let xh = q.x + 0.067 * q.y;
      let yh = q.y - 0.067 * q.x;
      let zh = q.z - 0.085 * q.x;
      let dj = length(vec3f(xh * 0.72, (yh + 0.31) * 1.45, zh - 0.25));
      let jfire = exp(-pow(dj / 0.145, 2.0)) * smoothstep(0.06, 0.20, gape) * vd.y;
      emit += vec3f(3.8, 0.92, 0.14) * jfire;
    }
  }
  return Finish(s.albedo, normalize({{ROTATE}}(rot, s.normal)), s.roughness, emit);
}

fn near_light(p: vec3f, n: vec3f) -> vec3f {
  let h = ActingParts[HEAD].center_radius.xyz + {{ROTATE}}(ActingParts[HEAD].rotation, vec3f(0.0, -0.10, 0.51));
  let l = h - p;
  let r2 = dot(l, l);
  let eye_l = vec3f(0.32, 0.045, 0.006) * vocal_drive().y * max(0.0, dot(n, l * inverseSqrt(max(0.001, r2)))) / (0.115 + r2);
  // Warm volcanic magma pool bounce from crater center (0, 0.55, -4.60) (zero in Rest Studio mode)
  if sim_meta().y > 0.5 { return eye_l; }
  let erup = volcano_sig().x;
  let mc = vec3f(0.0, 0.65 + 3.4 * erup, -4.60) - p;
  let mr2 = dot(mc, mc);
  let md = sqrt(mr2 + 0.5);
  let m_nl = max(0.0, dot(n, mc / md));
  let magma_l = vec3f(2.4, 0.56, 0.09) * (1.25 + 4.8 * erup) * m_nl / (1.0 + 0.12 * mr2);
  return eye_l + magma_l;
}

fn shadow(p: vec3f, n: vec3f, l: vec3f, id: u32) -> f32 {
  if dot(n, l) <= 0.0 { return 0.0; }
  return f32(trace_scene(p + 0.002 * n, l, 16.0, false, id).id == AIR);
}

fn direct(p: vec3f, s: Finish, v: vec3f, part_id: u32, ng: vec3f) -> vec3f {
  let f = transpose(continuum_surface_frame(s.n));
  let view = f * v;
  let key = shadow(p, ng, KEY, part_id);
  let rim = shadow(p, ng, RIM, part_id);
  if part_id == LAND {
    return s.a * (vec3f(0.18, 0.21, 0.27) + key * max(0.0, dot(s.n, KEY)) * vec3f(1.55, 1.50, 1.55)
      + rim * max(0.0, dot(s.n, RIM)) * vec3f(0.45, 0.68, 1.05));
  }
  // Panel 4/5 satin-gloss slate-black obsidian GGX response: cool storm sky key + blue-slate rim + magma bounce!
  let k = continuum_fast_far_brdf(view, f * KEY, s.a, max(0.19, s.r), vec3f(0.046));
  let r = continuum_fast_far_brdf(view, f * RIM, s.a, max(0.18, s.r), vec3f(0.046));
  let front = normalize(vec3f(-0.17, 0.44, 0.88));
  let bounce_fill = s.a * vec3f(0.62, 0.72, 0.90) * (0.28 + 0.72 * max(0.0, dot(s.n, front)));
  // Magma specular grazing bounce on lower/back obsidian facets in caldera mode
  var magma_spec = vec3f(0.0);
  if sim_meta().y < 0.5 {
    let erup = volcano_sig().x;
    let mdir = normalize(vec3f(0.0, 0.65 + 3.4 * erup, -4.60) - p);
    let mdist = length(vec3f(0.0, 0.65 + 3.4 * erup, -4.60) - p);
    let ms = continuum_fast_far_brdf(view, f * mdir, s.a, max(0.17, s.r), vec3f(0.052));
    magma_spec = max(0.0, dot(s.n, mdir)) * ms * vec3f(4.8, 1.15, 0.18) * (1.2 + 4.4 * erup) / (1.0 + 0.08 * mdist * mdist);
  }
  return bounce_fill
    + key * max(0.0, dot(s.n, KEY)) * k * vec3f(4.2, 4.5, 5.4)
    + rim * max(0.0, dot(s.n, RIM)) * r * vec3f(2.4, 3.6, 5.6)
    + magma_spec
    + near_light(p, s.n) * s.a
    + s.e;
}

fn returned_light(o: vec3f, d: vec3f, skip: u32) -> vec3f {
  let hit = trace_scene(o, d, 16.0, false, skip);
  if hit.id == AIR { return environment(d); }
  let p = o + d * hit.t;
  var n = hit.n;
  var a = vec3f(0.035, 0.040, 0.048);
  if hit.id == LAND { a = ground_color(p, 0.08); }
  if hit.id == HEAD { n = geom_normal(p, HEAD); }
  if hit.id >= EYES && hit.id < LAND { return socket_ember(local(p, hit.id), 0.025, hit.id - EYES, vocal_drive()); }
  var emission = vec3f(0.0);
  if hit.id < LAND {
    let surface = finish(p, n, -d, hit.id, 0.04);
    a = surface.a;
    emission = surface.e;
  }
  let direct_return = shadow(p, n, KEY, hit.id) * max(0.0, dot(n, KEY)) * vec3f(1.55, 1.60, 1.78);
  return emission + a * (direct_return + environment(n) * 0.44 + near_light(p, n));
}

fn bad(x: vec3f) -> bool { return any((bitcast<vec3u>(x) & vec3u(0x7f800000u)) == vec3u(0x7f800000u)); }

fn expose(pixel: vec2f, count: u32, stratum: u32) -> vec4f {
  if {{DIAGNOSTIC}}() > 0.5 && {{DIAGNOSTIC}}() < 1.5 { return vec4f(0.0); }
  let lens = camera_ray(pixel);
  let o = lens.o;
  let d = lens.d;
  let h = trace_scene(o, d, 72.0, true, AIR);
  let p = o + h.t * d;
  if {{DIAGNOSTIC}}() > 2.5 {
    if h.id >= LAND { return vec4f(0.0, 0.0, 0.0, 1.0); }
    let s = finish(p, geom_normal(p, h.id), -d, h.id, max(0.00016, h.t * lens.pitch));
    let lit = any(s.e > vec3f(0.0));
    return vec4f(f32(lit && h.id == HEAD), f32(lit && h.id >= EYES), f32(lit && h.id < SLABS), 1.0);
  }
  if {{DIAGNOSTIC}}() > 1.5 { return vec4f(vec3f(f32(h.id == HEAD)), 1.0); }
  let sky = ash_sky(o, d);
  var land = vec4f(sky, 100.0);
  if sim_meta().y < 0.5 {
    land = landscape(o, d, min(h.t, 64.0), sky);
  } else {
    // Clean charcoal studio backdrop in Rest Look-Dev mode (shot_mode > 0.5)
    let bg = mix(vec3f(0.055, 0.062, 0.075), vec3f(0.115, 0.125, 0.145), smoothstep(-0.3, 0.65, d.y));
    land = vec4f(bg, 100.0);
  }
  var light = land.rgb;
  var t_win = land.a;
  if h.id != AIR && h.t < land.a {
    t_win = h.t;
    var n = h.n;
    if h.id < LAND { n = geom_normal(p, h.id); }
    let s = finish(p, n, -d, h.id, max(0.00016, h.t * lens.pitch));
    light = direct(p, s, -d, h.id, n);
    let frame_n = continuum_surface_frame(s.n);
    let reflected = reflect(d, s.n);
    let gloss = continuum_surface_frame(reflected);
    let f0 = select(0.046, 0.012, h.id == LAND);
    let fres = f0 + (max(f0, 1.0 - s.r) - f0) * pow(1.0 - clamp(dot(-d, s.n), 0.0, 1.0), 5.0);
    var indirect = vec3f(0.0);
    for (var i = 0u; i < count; i++) {
      let j = i / 2u;
      let v = (f32(j) + 0.5) / f32(count / 2u);
      let phi = 2.399963 * f32(j) + 1.5707963 * f32(stratum) + 0.79;
      let hemi = vec3f(sqrt(v) * cos(phi), sqrt(v) * sin(phi), sqrt(1.0 - v));
      let spec = (i & 1u) == 1u;
      var l = frame_n * hemi;
      var weight = s.a * (1.0 - fres);
      if spec { l = normalize(gloss * vec3f(s.r * s.r * hemi.xy, hemi.z)); weight = vec3f(fres); }
      if dot(n, l) > 0.0 { indirect += weight * returned_light(p + 0.002 * n, l, h.id); }
    }
    light += 2.0 * indirect / f32(count);
    if sim_meta().y < 0.5 {
      let fog = 1.0 - exp(-max(0.0, h.t - 2.2) * 0.016);
      light = mix(light, ash_sky(o, d), fog);
    }
  }
  if sim_meta().y < 0.5 {
    light = volcano_eruption_volumetric(o, d, t_win, light);
    light += scatter(o, d, t_win, ActingParts[HEAD].center_radius.xyz, vocal_drive().y) + embers(o, d, t_win, lens.pitch);
  }
  if bad(light) || any(abs(light) > vec3f(65504.0)) { return vec4f(65504.0, 0.0, 65504.0, 1.0); }
  return vec4f(light, t_win);
}

@fragment fn fs_epic(@builtin(position) pixel: vec4f) -> @location(0) vec4f {
  if {{DIAGNOSTIC}}() > 0.5 { return expose(pixel.xy, 2u, 0u); }
  let pattern = array(vec2f(-0.375, -0.125), vec2f(0.125, -0.375), vec2f(-0.125, 0.375), vec2f(0.375, 0.125));
  let count = max(2u, u32(round({{SAMPLES}}())) / 4u);
  var hdr = vec4f(0.0);
  for (var s = 0u; s < 4u; s++) {
    let tap = expose(pixel.xy + pattern[s], count, s);
    if all(tap.rgb == vec3f(65504.0, 0.0, 65504.0)) { return tap; }
    hdr += 0.25 * tap;
  }
  return hdr;
}
