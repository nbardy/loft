// Genuine Continuum Obsidian v1.2 + OpenPBR VNDF GGX Multi-Bounce Path Tracer
// for Emerge 01 Obsidian Monolith Golem + Volcanic Caldera & Pyroclastic Eruption.
// Default tumbled glass uses the same satin finish as the studio.

{{STORAGE}}
{{CORE}}
{{LATTICE}}
{{DFG}}
{{PBR}}
{{RIG}}

@group(1) @binding(0) var<storage, read> ActingParts: array<ActingPart>;
@group(1) @binding(1) var<storage, read> ContinuumBank: array<ContinuumRow>;
fn continuum_load(i: u32) -> ContinuumRow { return ContinuumBank[i]; }

{{OBSIDIAN}}
{{MOLTEN}}
{{GEOMETRY}}
{{ORBITAL}}
{{SHELL}}
{{CALDERA}}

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
  let zoom = {{PORTRAIT}}();
  let look = mix({{C_CAM_AT}}(t, shot_mode, tx, ty),ActingParts[HEAD].center_radius.xyz,
                 smoothstep(1.,1.8,zoom));
  let half_h = {{C_CAM_FOV}}(t, shot_mode)/zoom;
  let f = normalize(look - o);
  let right = normalize(cross(f, vec3f(0.0, 1.0, 0.0)));
  let up = cross(right, f);
  let uv = (pixel - 0.5 * vec2f(frame.size.xy)) * vec2f(1.0, -1.0);
  let pitch = (2.0 * half_h) / f32(frame.size.y);
  return Lens(o, normalize(f + pitch * (right * uv.x + up * uv.y)), pitch);
}

fn strata(sample_id: u32, count: u32, salt: u32) -> vec4f {
  let u = (f32(sample_id) + f32(hash_u(salt) & 0xffffu) / 65536.0) / f32(max(count, 1u));
  let v = fract(0.61803399 * f32(sample_id) + f32(hash_u(salt + 1u) & 0xffffu) / 65536.0);
  let w = fract(0.32471796 * f32(sample_id) + f32(hash_u(salt + 2u) & 0xffffu) / 65536.0);
  let q = fract(0.22074408 * f32(sample_id) + f32(hash_u(salt + 3u) & 0xffffu) / 65536.0);
  return vec4f(u, v, w, q);
}

struct Finish { a: vec3f, n: vec3f, r: f32, f0: f32, e: vec3f }

fn finish(p: vec3f, n: vec3f, v: vec3f, id: u32, cone_w: f32) -> Finish {
  if id == LAND {
    let grain = grain3(14.0 * p);
    let slope = vec3f(grain3(14.0 * p + 0.09) - grain, 0.0, grain3(14.0 * p - 0.13) - grain);
    return Finish(
      studio_floor_color(p, cone_w),
      normalize(n + 0.04 * slope * (1.0 - smoothstep(0.008, 0.04, cone_w))),
      0.83,
      0.032,
      vec3f(0.0)
    );
  }
  if id >= EYES {
    let q = local(p, id);
    let vd = vocal_drive();
    let emit = socket_ember(q, cone_w, id - EYES, vd);
    return Finish(vec3f(0.006, 0.003, 0.001), n, 0.18, 0.04, emit);
  }

  // Exact Continuum Obsidian v1.2 rock-space evaluation (1 mm == 1 mm per quarried monolith block!).
  let ctl = {{CONTROLS}}();
  let rock_seed = seed_of(id);
  var frame_ws: mat3x3f;
  var p_local: vec3f;
  if id == HEAD {
    let rot = ActingParts[HEAD].rotation;
    let q_rest = local(p, HEAD);
    let hf = head_frame();
    frame_ws = mat3x3f({{ROTATE}}(rot, hf[0]), {{ROTATE}}(rot, hf[1]), {{ROTATE}}(rot, hf[2]));
    p_local = transpose(hf) * q_rest;
  } else {
    frame_ws = block_frame_ws(id);
    p_local = transpose(frame_ws) * (p - ActingParts[id].center_radius.xyz);
  }

  let local_t = transpose(frame_ws);
  let ln = normalize(local_t * n);
  let lv = normalize(local_t * v);
  let fp = continuum_fp_from_cone(cone_w, ln, lv);

  var offset = 2.7 * (vec3f(
    glass_random(rock_seed + 1u),
    glass_random(rock_seed + 2u),
    glass_random(rock_seed + 3u)
  ) - 0.5);
  if ctl.y == 2.0 {
    offset = glass_anchor(rock_seed) + offset * 0.11;
  }
  let rest = p_local + offset;

  var m = glass_macro(rest, ln, fp, ctl, rock_seed);
  if ctl.y == 0. { shell_finish(rest,ln,fp,rock_seed,&m); }
  var emit = vec3f(0.0);
  // Reopen existing faults under pressure. Keep fingers and small stones cold.
  if id < SLABS && ActingParts[id].center_radius.w > .44 {
    let pressure = vocal_drive().x;
    let bank = abs(m.d_seam_m);
    if pressure > .01 && bank < .065 {
      let stress = glass_grit(rest*4.1,rock_seed+172u);
      let hot = smoothstep(.33,.67,stress)*pressure;
      let width = hot*(.002+.005*grain3(rest*55.));
      let aa = max(.00015,.5*fp.width_m);
      let core = clamp((min(bank+aa,width)-max(bank-aa,-width))/(2.*aa),0.,1.);
      emit = hot*(core*molten_radiance(1370.+320.*hot) + vec3f(.33,.035,.003)*exp(-bank/.012));
    }
  }
  if id == HEAD {
    let vd = vocal_drive();
    let progress = max(vd.x, vd.y);
    if p_local.z > 0.145 {
      let fiss = heat_fracture(p_local, ln, fp, orbital_fissures(p_local), progress, &m);
      if progress > 0.01 {
        emit += roar_radiance(fiss, .45*vd.y) * 1.35;
      }
    }
    // Deep volcanic furnace jaw throat glow strictly on Beat 4-5 roar!
    let gape = ActingParts[HEAD].controls.z;
    if vd.y > 0.02 && gape > 0.05 {
      let qh = local(p, HEAD);
      let xh = qh.x + 0.067 * qh.y;
      let yh = qh.y - 0.067 * qh.x;
      let zh = qh.z - 0.085 * qh.x;
      // Only the recessed back wall is incandescent. A skin of floating
      // clinker interrupts the hot core, leaving both stone sills in shadow.
      let back = 1. - smoothstep(.25,.405,zh);
      let axis = vec2f(xh, yh + .26 + .34*gape);
      let heat = exp(-dot(axis*vec2f(6.,10.),axis*vec2f(6.,10.)));
      let flow = qh*14. - vec3f(0.,sim_time_now()*1.8,0.);
      let crust = fbm3(flow*.52 + 1.25*grain3(flow*.85));
      let open = smoothstep(.29,.69,crust);
      let inside = (1.-smoothstep(.25,.30,abs(xh))) *
        (1.-smoothstep(.48*gape,.48*gape+.035,abs(yh+.248+.12*abs(xh)+.34*gape)));
      let jfire = inside * back * smoothstep(.05,.19,gape) * vd.y;
      emit += molten_radiance(1200. + 305.*heat + 195.*open) * jfire * (.18 + .68*open);
    }
  }

  let g = continuum_obsidian_from_macro(rest, ln, fp, ctl, rock_seed, m);
  let tint = mix(vec3f(0.86, 0.90, 0.96), vec3f(1.08, 1.02, 0.95), glass_random(rock_seed + 4u));
  let dr = 0.024 * (glass_random(rock_seed + 5u) - 0.5) * (1.0 - smoothstep(0.09, 0.25, g.roughness));
  let rough = clamp(g.roughness + dr, 0.040, 0.92);
  let wn = normalize(frame_ws * g.normal);
  // Keep shading normal cleanly in the view/geometric hemisphere to eliminate grazing dark/white artifacts
  let safe_n = normalize(wn + n * max(0.0, 0.08 - dot(wn, n)));
  return Finish(g.albedo * tint, safe_n, rough, g.f0, emit);
}

fn shadow_vis(p: vec3f, ng: vec3f, l: vec3f, id: u32) -> f32 {
  if dot(ng, l) <= 0.0 { return 0.0; }
  return f32(trace_scene(p + 0.0025 * ng, l, 18.0, false, id).id == AIR);
}

fn direct_lighting(p: vec3f, s: Finish, wo: vec3f, id: u32, ng: vec3f, xi: vec2f) -> vec3f {
  let basis = continuum_surface_frame(s.n);
  let ft = transpose(basis);
  let v = normalize(ft * normalize(wo + s.n * max(0.035 - dot(wo, s.n), 0.0)));
  let alpha = vec2f(max(0.002, s.r * s.r));
  let f0 = vec3f(s.f0);

  if sim_meta().y > 0.5 {
    // Exact 4-softbox studio next-event sampling for diffuse + rough scar lobes (mirror glass uses VNDF BSDF!)
    var sum = vec3f(0.0);
    for (var i = 0u; i < 4u; i++) {
      let box = softbox(i);
      let uv = (xi * 2.0 - 1.0) * box.aperture;
      let l_raw = box.axis + uv.x * box.across + uv.y * box.up;
      let inv_len = inverseSqrt(dot(l_raw, l_raw));
      let l = l_raw * inv_len;
      let ndl = dot(s.n, l);
      if ndl <= 0.0 || dot(ng, l) <= 0.0 { continue; }
      let vis = shadow_vis(p, ng, l, id);
      if vis <= 0.0 { continue; }
      let omega = 4.0 * box.aperture.x * box.aperture.y * inv_len * inv_len * inv_len;
      let rad = box_radiance(box, l) * omega;
      let diff = s.a / 3.14159265;
      // Add direct GGX only on rough floor/scars; smooth glass reflects the exact same softboxes via VNDF!
      var spec = vec3f(0.0);
      if s.r >= 0.30 {
        let ll = normalize(ft * l);
        if ll.z > 0.0 {
          spec = eval_multiscatter_ggx(v, ll, alpha, f0, vec3f(1.0));
        }
      }
      sum += rad * ndl * (diff + spec);
    }
    return sum;
  }

  // Caldera Cinema direct diffuse + rough scar lighting + dynamic molten magma & eye bounce!
  let erup = volcano_sig().x;
  var sum = vec3f(0.0);

  // Key & Rim sky diffuse (mirror obsidian specular comes cleanly from VNDF reflecting caldera_env!)
  let k_vis = shadow_vis(p, ng, KEY, id);
  let r_vis = shadow_vis(p, ng, RIM, id);
  let diff = s.a / 3.14159265;
  let k_ndl = max(0.0, dot(s.n, KEY));
  let r_ndl = max(0.0, dot(s.n, RIM));
  if k_vis > 0.0 && k_ndl > 0.0 {
    var spec = vec3f(0.0);
    if s.r >= 0.24 {
      let kl = normalize(ft * KEY);
      if kl.z > 0.0 { spec = eval_multiscatter_ggx(v, kl, alpha, f0, vec3f(1.0)); }
    }
    sum += k_vis * k_ndl * (diff + spec * 0.45) * vec3f(3.8, 4.1, 4.9);
  }
  if r_vis > 0.0 && r_ndl > 0.0 {
    var spec = vec3f(0.0);
    if s.r >= 0.24 {
      let rl = normalize(ft * RIM);
      if rl.z > 0.0 { spec = eval_multiscatter_ggx(v, rl, alpha, f0, vec3f(1.0)); }
    }
    sum += r_vis * r_ndl * (diff + spec * 0.45) * vec3f(2.0, 2.8, 4.5);
  }

  // Glowing volcanic magma pit up-light + eruption throat light (with glossy GGX highlight on obsidian!)
  let m_pos = vec3f(0.0, 0.85 + 3.6 * erup, -4.60);
  let to_m = m_pos - p;
  let mr2 = dot(to_m, to_m) + 0.65;
  let m_dir = to_m * inverseSqrt(mr2);
  let m_ndl = max(0.0, dot(s.n, m_dir));
  if m_ndl > 0.0 {
    let ml = normalize(ft * m_dir);
    var spec_m = vec3f(0.0);
    if ml.z > 0.0 && v.z > 0.0 {
      // Slightly broadened effective alpha (angular diameter of the 5m lava crater!)
      let m_alpha = vec2f(max(0.032, s.r * s.r + 0.018));
      spec_m = eval_multiscatter_ggx(v, ml, m_alpha, f0, vec3f(1.0));
    }
    let m_rad = vec3f(5.2, 1.05, 0.12) * (1.35 + 4.8 * erup) / (1.0 + 0.11 * mr2);
    sum += shadow_vis(p,ng,normalize(to_m),id) * m_ndl * (diff * 1.4 + spec_m * 0.95) * m_rad;
  }

  // Beat-3b foreground ground-slam magma crack under-light on knuckles, chest & belly!
  let slam = volcano_sig().w;
  if slam > 0.02 {
    let s_dir = normalize(vec3f(0.0, -1.0, 0.15));
    let s_ndl = max(0.0, dot(s.n, s_dir));
    let h_att = exp(-max(0.0, p.y) * 0.85);
    sum += s_ndl * h_att * slam * (diff * 2.2 + vec3f(0.06) * f0) * vec3f(3.6, 0.72, 0.08);
  }

  // Warm eye/roar self-illumination bounce onto brow & nose
  let vd = vocal_drive();
  if vd.y > 0.02 {
    let h = ActingParts[HEAD].center_radius.xyz + {{ROTATE}}(ActingParts[HEAD].rotation, vec3f(0.0, -0.06, 0.48));
    let l = h - p;
    let r2 = dot(l, l);
    let ndl = max(0.0, dot(s.n, l * inverseSqrt(max(0.002, r2))));
    sum += s.a * vec3f(0.85, 0.14, 0.018) * vd.y * ndl / (0.14 + r2);
  }

  return sum;
}

struct Scatter { d: vec3f, weight: vec3f, specular: bool }

// Exact OpenPBR VNDF GGX importance sampling (ported directly from continuum-v12-obsidian:transport.wgsl).
fn sample_bsdf(ng: vec3f, s: Finish, wo: vec3f, xi: vec3f) -> Scatter {
  let basis = continuum_surface_frame(s.n);
  let v = transpose(basis) * normalize(wo + s.n * max(0.035 - dot(wo, s.n), 0.0));
  let f0 = vec3f(s.f0);
  let f = op_schlick(f0, v.z);
  let ratio = clamp(op_luma(f) / max(op_luma(f + s.a), 1e-5), 0.16, 0.92);
  if xi.x < ratio {
    let alpha = vec2f(max(0.0016, s.r * s.r));
    let h = op_vndf(v, alpha, xi.yz);
    let l = reflect(-v, h);
    let d = basis * l;
    if l.z <= 0.0 || dot(ng, d) <= 0.0 { return Scatter(d, vec3f(0.0), true); }
    let f_h = op_schlick(f0, max(dot(v, h), 0.0));
    return Scatter(d, f_h * op_ratio(v, l, alpha) / ratio, true);
  }
  let l = op_cosine(xi.yz);
  let d = basis * l;
  let weight = select(vec3f(0.0), s.a * (1.0 - f) / (1.0 - ratio), dot(ng, d) > 0.0);
  return Scatter(d, weight, false);
}

fn integrate_path(first_p: vec3f, first_n: vec3f, first_id: u32, first_s: Finish, first_wo: vec3f,
                  first_cone_w: f32, pitch: f32, sample_id: u32, count: u32, key: u32) -> vec3f {
  var p = first_p;
  var ng = first_n;
  var id = first_id;
  var s = first_s;
  var wo = first_wo;
  var cone_w = first_cone_w;
  var spread = pitch;
  var energy = vec3f(1.0);
  var result = vec3f(0.0);
  let is_studio = sim_meta().y > 0.5;

  for (var vertex = 0u; vertex < 3u; vertex++) {
    let xi = strata(sample_id, count, hash_u(key + 0x97532acbu * vertex));
    let light_xi = strata(sample_id, count, hash_u(0x537e9a17u * (vertex + 1u))).wyzx;
    result += energy * s.e;
    if vertex == 2u || id >= EYES && id < LAND { break; }

    result += energy * direct_lighting(p, s, wo, id, ng, light_xi.xy);

    let sc = sample_bsdf(ng, s, wo, xi.xyz);
    energy *= sc.weight;
    if max(energy.r, max(energy.g, energy.b)) < 0.0005 { break; }

    let next_o = p + 0.0025 * ng;
    let next_h = trace_scene(next_o, sc.d, 18.0, false, id);
    if next_h.id == AIR {
      var env_col = vec3f(0.0);
      if is_studio {
        // Mirror specular rays read full softboxes; diffuse/rough rays read continuous fill (no double count!)
        if sc.specular && s.r < 0.30 { env_col = env_radiance(sc.d); }
        else { env_col = env_fill(sc.d); }
      } else {
        if sc.specular {
          env_col = environment(sc.d);
          // Reflections that hit the landing shelf cannot see through to the vent.
          if sc.d.y < -.001 && p.y > 0. && p.z > -1.4 {
            let deck = p - sc.d*(p.y/sc.d.y);
            let cover = smoothstep(-1.65,-.8,deck.z)*(1.-smoothstep(2.,4.,length(deck.xz)));
            env_col = mix(env_col, vec3f(.056,.045,.042), cover);
          }
        } else {
          env_col = mix(vec3f(0.032, 0.038, 0.052), vec3f(0.115, 0.135, 0.175), smoothstep(-0.2, 0.85, sc.d.y));
        }
      }
      // Firefly guard on high-energy indirect specular tails (prevents single-pixel white spikes!)
      let contrib = min(energy * env_col, vec3f(22.0));
      result += contrib;
      break;
    }

    p = next_o + sc.d * next_h.t;
    id = next_h.id;
    ng = select(next_h.n, geom_normal(p, id), id < LAND);
    wo = -sc.d;
    let width = select(1.0, s.r, sc.specular);
    cone_w = continuum_advance_cone(cone_w, next_h.t, spread, width);
    spread += 2.0 * width * width;
    s = finish(p, ng, wo, id, cone_w);
  }
  return result;
}

fn bad(x: vec3f) -> bool { return any((bitcast<vec3u>(x) & vec3u(0x7f800000u)) == vec3u(0x7f800000u)); }

fn expose(pixel: vec2f, count: u32, tap_idx: u32, key: u32) -> vec4f {
  if {{DIAGNOSTIC}}() > 0.5 && {{DIAGNOSTIC}}() < 1.5 { return vec4f(0.0); }
  let lens = camera_ray(pixel);
  let o = lens.o;
  let d = lens.d;
  let h = trace_scene(o, d, 72.0, true, AIR);
  let p = o + h.t * d;

  if {{DIAGNOSTIC}}() > 2.5 {
    if h.id >= LAND { return vec4f(0.0, 0.0, 0.0, 1.0); }
    let s = finish(p, geom_normal(p, h.id), -d, h.id, max(0.00018, h.t * lens.pitch));
    let lit = any(s.e > vec3f(0.0));
    return vec4f(f32(lit && h.id == HEAD), f32(lit && h.id >= EYES), f32(lit && h.id < SLABS), 1.0);
  }
  if {{DIAGNOSTIC}}() > 1.5 { return vec4f(vec3f(f32(h.id == HEAD)), 1.0); }

  let is_studio = sim_meta().y > 0.5;
  let sky = select(ash_sky(o, d), studio_backdrop(d), is_studio);
  var land = vec4f(sky, 100.0);
  if !is_studio {
    land = landscape(o, d, min(h.t, 66.0), sky);
  }

  var light = land.rgb;
  var t_win = land.a;
  if h.id != AIR && h.t < land.a {
    t_win = h.t;
    let ng = select(h.n, geom_normal(p, h.id), h.id < LAND);
    let cone_w = max(0.00018, h.t * lens.pitch);
    let s = finish(p, ng, -d, h.id, cone_w);
    var acc = vec3f(0.0);
    for (var i = 0u; i < count; i++) {
      let sid = i * 4u + tap_idx;
      acc += integrate_path(p, ng, h.id, s, -d, cone_w, lens.pitch, sid, count * 4u, key);
    }
    light = acc / f32(count);
    if is_studio && h.id == LAND {
      let fade = smoothstep(7.5, 22.0, h.t);
      light = mix(light, sky, fade);
    }
    if !is_studio {
      let fog = 1.0 - exp(-max(0.0, h.t - 3.6) * 0.006);
      light = mix(light, sky, fog);
    }
  }

  if !is_studio {
    light = volcano_eruption_volumetric(o, d, t_win, light, pixel);
    light += scatter(o, d, t_win, ActingParts[HEAD].center_radius.xyz, vocal_drive().y)
           + embers(o, d, t_win, lens.pitch);
  }

  if bad(light) || any(abs(light) > vec3f(65504.0)) { return vec4f(65504.0, 0.0, 65504.0, 1.0); }
  return vec4f(light, t_win);
}

@fragment fn fs_epic(@builtin(position) pixel: vec4f) -> @location(0) vec4f {
  let key = hash_u(u32(pixel.x) + u32(frame.size.x) * u32(pixel.y));
  if {{DIAGNOSTIC}}() > 0.5 { return expose(pixel.xy, 1u, 0u, key); }
  let pattern = array(
    vec2f(-0.375, -0.125),
    vec2f( 0.125, -0.375),
    vec2f(-0.125,  0.375),
    vec2f( 0.375,  0.125)
  );
  let count = max(2u, u32(round({{SAMPLES}}())) / 4u);
  var hdr = vec4f(0.0);
  for (var s = 0u; s < 4u; s++) {
    let tap = expose(pixel.xy + pattern[s], count, s, key);
    if all(tap.rgb == vec3f(65504.0, 0.0, 65504.0)) { return tap; }
    hdr += 0.25 * tap;
  }
  return hdr;
}
