// Obsidian Gorilla v4 — Wave 2 Study 05: `emerge_05_berserker_catapult`
// True Jet-Black Volcanic Obsidian Raymarcher + Volcanic Crater / Bubbling Magma Geyser /
// Synchronized Beat 5 Volcano Lava Fountain, Ash Plume & Radial Shockwave Ring.
// STRICT BEAT 4-5 EYE & ORBITAL FISSURE GATE: MAT_EYE, halo, spill & seams are 0.000 in Beats 1-3!

struct PosedBlock {
  center_radius: vec4f,
  info: vec4f,
  planes: array<vec4f, 11>,
}

struct PosedMeta {
  head_pos_jaw: vec4f,
  head_q_inv: vec4f,
  brow_ember: vec4f,
  eye_l: vec4f,
  eye_r: vec4f,
  com_yaw: vec4f,
  groups: array<vec4f, 8>,
  audit0: vec4f,
  lava_sig: vec4f,    // x: rumble_signal (strict 0 in Beats 1-3), y: roar_peak_signal, z: impact_flash, w: sim_time
  volcano_sig: vec4f, // x: geyser_level, y: eruption_level, z: shockwave_r, w: rim_impact_flash
}

@group(1) @binding(0) var<storage, read> GolemBlocks: array<PosedBlock>;
@group(1) @binding(1) var<storage, read> GolemMeta: array<PosedMeta>;

const MAT_SKY:    u32 = 0u;
const MAT_FLOOR:  u32 = 1u;
const MAT_CRATER: u32 = 2u;
const MAT_LAVA:   u32 = 3u;
const MAT_STONE:  u32 = 4u;
const MAT_HEAD:   u32 = 5u;
const MAT_EYE:    u32 = 6u;

const BIND_HEAD:     vec3f = vec3f(-0.06, 2.08, 0.73);
const CRATER_CENTER: vec2f = vec2f(0.0, -4.60);
const CRATER_R_RIM:  f32   = 2.40;
const RIM_Y:         f32   = 1.15;
const LAVA_Y:        f32   = 0.68;

@vertex fn vs_clay(@builtin(vertex_index) i: u32) -> @builtin(position) vec4f {
  let p = array(vec2f(-1.0, -1.0), vec2f(3.0, -1.0), vec2f(-1.0, 3.0));
  return vec4f(p[i], 0.0, 1.0);
}

fn sm5(e0: f32, e1: f32, x: f32) -> f32 {
  let t = clamp((x - e0) / max(1e-6, e1 - e0), 0.0, 1.0);
  return t * t * t * (t * (t * 6.0 - 15.0) + 10.0);
}

fn plane_d(p: vec3f, pl: vec4f) -> f32 {
  return abs(dot(p, pl.xyz)) - pl.w;
}

fn block_sdf(p: vec3f, id: u32) -> f32 {
  let cr = GolemBlocks[id].center_radius;
  let q = p - cr.xyz;
  let radial = length(q) - cr.w;
  if radial > 0.14 { return radial; }
  let flat = max(plane_d(q, GolemBlocks[id].planes[0]),
             max(plane_d(q, GolemBlocks[id].planes[1]),
                 plane_d(q, GolemBlocks[id].planes[2])));
  let chamfer = max(max(plane_d(q, GolemBlocks[id].planes[3]), plane_d(q, GolemBlocks[id].planes[4])),
                    max(plane_d(q, GolemBlocks[id].planes[5]), plane_d(q, GolemBlocks[id].planes[6])));
  let flanks  = max(plane_d(q, GolemBlocks[id].planes[7]), plane_d(q, GolemBlocks[id].planes[8]));
  let corners = max(plane_d(q, GolemBlocks[id].planes[9]), plane_d(q, GolemBlocks[id].planes[10]));
  return {{COMBINE}}(flat, chamfer, flanks, corners, radial, GolemBlocks[id].info.x);
}

fn group_range(g: u32) -> vec2u {
  switch g {
    case 0u: { return vec2u(0u, 15u); }
    case 1u: { return vec2u(15u, 21u); }
    case 2u: { return vec2u(21u, 33u); }
    case 3u: { return vec2u(33u, 40u); }
    case 4u: { return vec2u(40u, 46u); }
    case 5u: { return vec2u(46u, 58u); }
    default: { return vec2u(58u, 65u); }
  }
}

// Jagged basalt volcanic crater wall heightfield around CRATER_CENTER=(0, -4.60).
// Front lip (z ~ -2.28, x ~ +-1.15) holds a clean RIM_Y=1.15m grab ledge; rear caldera crags rise to ~2.15m.
fn crater_wall_height(xz: vec2f) -> f32 {
  let rel = xz - CRATER_CENTER;
  let r = length(rel);
  let ang = atan2(rel.x, rel.y); // 0 = front (+Z), +-PI = back (-Z)
  let front_notch = 1.0 - smoothstep(0.18, 1.05, abs(ang));
  let jag = (0.34 * sin(ang * 5.0 + 0.6) + 0.22 * cos(ang * 9.0 - 0.8) + 0.14 * sin(ang * 15.0)) * (1.0 - 0.88 * front_notch);
  let back_lift = 0.72 * smoothstep(0.45, 2.35, abs(ang));
  let peak_h = RIM_Y + back_lift + jag;
  // Asymmetric annular ridge peaking at r = CRATER_R_RIM (2.40m), sloping steeply inside and outside to y=0 by r=3.55m
  let dr = r - CRATER_R_RIM;
  let width = select(0.58, 1.08, dr > 0.0);
  let ridge = exp(-(dr * dr) / (2.0 * width * width * 0.42));
  let cutoff = 1.0 - smoothstep(3.25, 3.60, r);
  return peak_h * ridge * cutoff;
}

// Bubbling molten lava surface + pre-eruption magma geyser dome inside the crater
fn lava_surface_height(xz: vec2f, sim_t: f32, geyser: f32, erupt: f32) -> f32 {
  let rel = xz - CRATER_CENTER;
  let r = length(rel);
  let bubble1 = 0.14 * max(0.0, sin(rel.x * 2.4 + sim_t * 3.8) * cos(rel.y * 2.6 - sim_t * 3.1));
  let bubble2 = 0.12 * max(0.0, sin(r * 4.2 - sim_t * 6.5));
  let geyser_center = length(rel - vec2f(0.25, 0.95));
  let geyser_col = geyser * 1.45 * exp(-geyser_center * geyser_center * 1.35) * (0.82 + 0.18 * sin(sim_t * 17.0));
  let erupt_swell = erupt * 0.65 * exp(-r * r * 0.35);
  return LAVA_Y + bubble1 + bubble2 + geyser_col + erupt_swell;
}

struct MapHit { d: f32, mat: u32, tone: f32 }

fn map_scene(p: vec3f) -> MapHit {
  let gm = GolemMeta[0];
  let sim_t  = gm.lava_sig.w;
  let geyser = gm.volcano_sig.x;
  let erupt  = gm.volcano_sig.y;

  // Foreground basalt ground plane with slight rocky relief outside crater
  var best_d = p.y;
  var best_m = MAT_FLOOR;
  var best_t = 0.0;

  // Volcanic Crater Rim & Bubbling Magma Pool
  let rel_xz = p.xz - CRATER_CENTER;
  let r_crater = length(rel_xz);
  if r_crater < 4.2 && p.y < 3.4 {
    let wh = crater_wall_height(p.xz);
    let d_wall = (p.y - wh) * 0.52;
    if d_wall < best_d && wh > 0.03 {
      best_d = d_wall;
      best_m = MAT_CRATER;
      best_t = clamp(wh / 2.2, 0.0, 1.0);
    }
    if r_crater < CRATER_R_RIM + 0.08 {
      let lh = lava_surface_height(p.xz, sim_t, geyser, erupt);
      let d_lava = max((p.y - lh) * 0.55, r_crater - CRATER_R_RIM);
      if d_lava < best_d {
        best_d = d_lava;
        best_m = MAT_LAVA;
        best_t = clamp((lh - LAVA_Y) / 1.4, 0.0, 1.0);
      }
    }
  }

  // 65 Posed Jet-Black Obsidian Slabs
  for (var g: u32 = 0u; g < 7u; g = g + 1u) {
    let gs = gm.groups[g];
    let gd = length(p - gs.xyz) - gs.w;
    if gd < best_d {
      let rng = group_range(g);
      for (var i: u32 = rng.x; i < rng.y; i = i + 1u) {
        let cr = GolemBlocks[i].center_radius;
        let bd = length(p - cr.xyz) - cr.w;
        if bd < best_d {
          let d = block_sdf(p, i);
          if d < best_d {
            best_d = d;
            best_m = MAT_STONE;
            best_t = GolemBlocks[i].info.y;
          }
        }
      }
    }
  }

  // Sculpted Obsidian Gorilla Head & Eyes
  let hs = gm.groups[7];
  let hd_bound = length(p - hs.xyz) - hs.w;
  if hd_bound < best_d {
    let q_loc = {{Q_ROT}}(gm.head_q_inv, p - gm.head_pos_jaw.xyz);
    let dh = {{HEAD_SDF}}(q_loc, gm.head_pos_jaw.w, gm.brow_ember.x, gm.brow_ember.y, gm.brow_ember.z);
    if dh < best_d {
      best_d = dh;
      best_m = MAT_HEAD;
      best_t = 0.64;
    }
    let dl = length(p - gm.eye_l.xyz) - 0.16;
    if dl < best_d {
      let ql = {{Q_ROT}}(gm.head_q_inv, p - gm.eye_l.xyz);
      let de = {{EYE_SDF}}(ql, -0.15);
      if de < best_d {
        best_d = de;
        best_m = MAT_EYE;
        best_t = 0.0;
      }
    }
    let dr = length(p - gm.eye_r.xyz) - 0.16;
    if dr < best_d {
      let qr = {{Q_ROT}}(gm.head_q_inv, p - gm.eye_r.xyz);
      let de = {{EYE_SDF}}(qr, 0.15);
      if de < best_d {
        best_d = de;
        best_m = MAT_EYE;
        best_t = 1.0;
      }
    }
  }

  return MapHit(best_d, best_m, best_t);
}

fn calc_normal(p: vec3f) -> vec3f {
  let e = 0.0022;
  let k = vec2f(1.0, -1.0);
  return normalize(
    k.xyy * map_scene(p + k.xyy * e).d +
    k.yyx * map_scene(p + k.yyx * e).d +
    k.yxy * map_scene(p + k.yxy * e).d +
    k.xxx * map_scene(p + k.xxx * e).d
  );
}

fn soft_shadow(ro: vec3f, rd: vec3f, tmin: f32, tmax: f32, k: f32) -> f32 {
  var res = 1.0;
  var t = tmin;
  for (var i = 0u; i < 40u; i = i + 1u) {
    let h = map_scene(ro + rd * t).d;
    res = min(res, clamp(k * h / max(t, 1e-4), 0.0, 1.0));
    t += clamp(h, 0.018, 0.38);
    if res < 0.004 || t > tmax { break; }
  }
  return clamp(res, 0.0, 1.0);
}

fn calc_ao(p: vec3f, n: vec3f) -> f32 {
  var occ = 0.0;
  var sca = 1.0;
  for (var i = 0u; i < 5u; i = i + 1u) {
    let h = 0.03 + 0.11 * f32(i);
    let d = map_scene(p + n * h).d;
    occ += (h - d) * sca;
    sca *= 0.68;
  }
  return clamp(1.0 - 1.85 * occ, 0.08, 1.0);
}

// Canonical 4-branch orbital fracture network in head-local coordinates
struct CrackHit { dist_m: f32, arrival_m: f32, half_w: f32 }

fn eval_orbital_branch(q_head: vec3f, origin: vec3f, side: f32, upper: bool, fork: bool) -> CrackHit {
  let axis = normalize(select(vec2f(0.56, -0.83), vec2f(0.35, 0.94), upper));
  let lateral = vec2f(-axis.y, axis.x);
  let u = vec3f(side, 0.0, 0.24);
  let v = vec3f(0.0, 1.0, -0.18);
  let along = axis.x * u + axis.y * v;
  let across = lateral.x * u + lateral.y * v;
  let q = q_head - origin;
  let run = dot(q, along);
  let start = select(0.0, select(0.155, 0.120, upper), fork);
  let span = select(select(0.420, 0.440, upper), select(0.380, 0.370, upper), fork);
  let s = clamp(run, start, span);
  let phase = select(0.51, 1.44, side > 0.0) + select(1.1, 0.0, upper);
  let bend = 0.015 * (sin(29.0 * s + phase) - sin(phase)) + 0.0030 * sin(118.0 * s);
  let delta = s - start;
  let turn = select(0.0, select(1.8, -2.5, upper), fork);
  let slope = 0.42 * cos(29.0 * s + phase) + 0.34 * cos(118.0 * s) + 2.0 * turn * delta;
  let offset = (dot(q, across) - bend - turn * delta * delta) / length(across - slope * along);
  let d = length(vec2f(run - s, offset));
  let w = select(0.0085, 0.0052, fork) * (1.0 - 0.72 * smoothstep(start + 0.35 * (span - start), span, s)) * (0.80 + 0.20 * sin(67.0 * s + phase));
  return CrackHit(d, s + select(0.0, 0.32 * delta, fork), w);
}

fn eval_face_fissures(q_head: vec3f) -> CrackHit {
  var best = CrackHit(1e5, 1e5, 0.004);
  for (var eye: u32 = 0u; eye < 2u; eye = eye + 1u) {
    let origin = {{EMBER_CENTER}}(eye) - BIND_HEAD;
    let side = select(-1.0, 1.0, eye == 1u);
    for (var b: u32 = 0u; b < 4u; b = b + 1u) {
      let c = eval_orbital_branch(q_head, origin, side, (b & 1u) == 0u, b >= 2u);
      if c.dist_m < best.dist_m { best = c; }
    }
  }
  let bridge_s = clamp(q_head.y - 0.05, 0.0, 0.26);
  let bridge_d = length(vec2f(q_head.x - 0.018 * sin(34.0 * bridge_s), q_head.z - 0.44));
  let bridge_c = CrackHit(bridge_d, 0.14 + bridge_s, 0.0068 * (1.0 - 0.4 * bridge_s / 0.26));
  if bridge_c.dist_m < best.dist_m { best = bridge_c; }
  return best;
}

fn lava_palette(roar_peak: f32, core_hot: f32) -> vec3f {
  let warm_core = vec3f(3.4, 1.45, 0.18);
  let warm_rim  = vec3f(1.6, 0.38, 0.03);
  let red_core  = vec3f(8.2, 0.98, 0.10);
  let red_rim   = vec3f(5.4, 0.15, 0.014);
  let c = mix(warm_core, red_core, roar_peak);
  let r = mix(warm_rim,  red_rim,  roar_peak);
  return mix(r, c, clamp(core_hot, 0.0, 1.0));
}

fn ember_glow_dual(p: vec3f, n: vec3f, eye_c: vec3f, rumble: f32, roar_pk: f32, boost: f32) -> vec3f {
  if boost <= 0.0001 { return vec3f(0.0); }
  let to_e = eye_c - p;
  let d2 = dot(to_e, to_e);
  let inv_d = inverseSqrt(max(d2, 1e-5));
  let face = max(0.0, dot(n, to_e * inv_d));
  let radius_reach = mix(0.55, 1.18, max(rumble, roar_pk));
  let fall = (1.0 - smoothstep(0.08, radius_reach, sqrt(d2))) * 0.055 / (0.042 + d2);
  let tint = mix(vec3f(2.6, 0.80, 0.11), vec3f(4.4, 0.32, 0.04), roar_pk);
  return tint * (face * fall * boost);
}

// Volumetric Beat 5 Volcano Lava Column, Ash Mushroom Plume & Radial Shockwave Ring
fn eval_volcano_plume(ro: vec3f, rd: vec3f, max_t: f32, sim_t: f32, geyser: f32, erupt: f32, shock_r: f32) -> vec3f {
  var acc = vec3f(0.0);

  // 1. Pre-eruption Magma Geyser Curtain (Beat 1-2)
  if geyser > 0.01 {
    let gc = vec3f(0.25, 1.45, -3.65);
    let tg = dot(gc - ro, rd);
    if tg > 0.1 && tg < max_t {
      let pg = ro + rd * tg;
      let r_xy = length(vec2f(pg.x - gc.x, (pg.z - gc.z) * 1.2));
      let h_band = smoothstep(0.55, 1.05, pg.y) * (1.0 - smoothstep(1.35, 2.55 * geyser + 0.6, pg.y));
      let jet = exp(-r_xy * r_xy * 2.1) * h_band * geyser;
      let flick = 0.78 + 0.22 * sin(pg.y * 8.0 - sim_t * 20.0);
      acc += vec3f(4.8, 1.25, 0.14) * (jet * flick * 0.85);
    }
  }

  // 2. Beat 5 Synchronized Towering Lava Fountain + Ash Plume + Expanding Shockwave Ring!
  if erupt > 0.01 {
    // Analytic intersection with central crater plane z = -4.60 for towering lava column
    let col_c = vec3f(CRATER_CENTER.x, 0.0, CRATER_CENTER.y);
    let tc = dot(col_c - ro, rd);
    if tc > 0.5 && tc < max_t {
      let pc = ro + rd * tc;
      let rx = abs(pc.x - CRATER_CENTER.x);
      let y_rel = pc.y - LAVA_Y;
      let col_h = 9.8 * erupt;
      if y_rel > -0.2 && y_rel < col_h + 3.0 {
        let sway = 0.25 * sin(y_rel * 0.9 - sim_t * 9.0);
        let core_w = mix(1.05, 0.42, clamp(y_rel / max(1.0, col_h), 0.0, 1.0));
        let core = exp(-pow((rx - sway) / max(0.2, core_w), 2.0)) * smoothstep(-0.1, 0.6, y_rel) * (1.0 - smoothstep(col_h * 0.65, col_h, y_rel));
        let turb = 0.72 + 0.28 * sin(y_rel * 3.4 - sim_t * 16.0) * cos(pc.x * 2.7 + sim_t * 7.0);
        let hot_col = mix(vec3f(6.5, 0.85, 0.08), vec3f(11.0, 3.8, 0.65), clamp(core * turb, 0.0, 1.0));
        acc += hot_col * (core * turb * erupt * 1.15);

        // Billowing glowing mushroom ash cap above y = 4.2m
        let cap_y = mix(3.2, 6.8, erupt);
        let cap_d = length(vec2f((pc.x - CRATER_CENTER.x) * 0.34, (pc.y - cap_y) * 0.42));
        let cap = exp(-cap_d * cap_d * 1.8) * smoothstep(0.25, 0.95, erupt);
        acc += vec3f(2.4, 0.45, 0.06) * (cap * (0.65 + 0.35 * turb));
      }
    }

    // 3. Expanding Incandescent Radial Shockwave Ring at y = 1.45m around CRATER_CENTER
    if shock_r > 0.2 && abs(rd.y) > 0.01 {
      let t_ring = (1.45 - ro.y) / rd.y;
      if t_ring > 0.3 && t_ring < max_t {
        let pr = ro + rd * t_ring;
        let rr = length(pr.xz - CRATER_CENTER);
        let dr = abs(rr - shock_r);
        let ring = exp(-dr * dr * 5.5) * exp(-shock_r * 0.14);
        acc += vec3f(7.5, 2.1, 0.32) * (ring * 1.35);
      }
    }
  }

  return acc;
}

fn aces_film(x: vec3f) -> vec3f {
  let a = 2.51;
  let b = 0.03;
  let c = 2.43;
  let d = 0.59;
  let e = 0.14;
  return clamp((x * (a * x + b)) / (x * (c * x + d) + e), vec3f(0.0), vec3f(1.0));
}

fn make_camera(uv_ndc: vec2f, aspect: f32) -> array<vec3f, 2> {
  let mode = u32(round(clamp({{CAM_MODE}}(), 0.0, 3.0)));
  let t = clamp({{NOW_TIME}}(), 0.0, 8.5);
  let gm = GolemMeta[0];
  let head_w = gm.head_pos_jaw.xyz;

  var eye = vec3f(0.0, 2.20, 8.20);
  var at  = vec3f(0.0, 1.50, -1.60);
  var fov_deg = 38.0;

  if mode == 0u {
    // Full 8.5s Berserker Catapult Director's Cut Camera Choreography:
    // Beat 1-2 (0.0-2.2s): Low dramatic 3/4 framing bubbling caldera + rim-grab silhouette
    // Beat 3   (2.2-3.8s): Dynamic tracking tilt up over catapult parabola -> crashes down on ground slam!
    // Beat 4   (3.8-5.8s): Visceral push-in for crimson eye-glow roar & double-time chest pound!
    // Beat 5   (5.8-8.5s): Heroic low-angle wide pull-back framing raised wizard arms + towering volcano behind!
    let b2 = sm5(1.15, 2.15, t);
    let b3 = sm5(2.20, 3.16, t);
    let b4 = sm5(3.75, 4.30, t);
    let b5 = sm5(5.85, 6.72, t);

    let e1 = vec3f(1.85, 2.35, 3.40);
    let a1 = vec3f(0.0, 1.15, -3.40);

    let e2 = vec3f(2.40, 2.15, 4.65);
    let a2 = vec3f(0.0, 1.55, -2.55);

    let air_lift = sin(3.14159265 * clamp((t - 2.20) / 1.06, 0.0, 1.0));
    let e3 = vec3f(2.40, 1.85 + 0.65 * air_lift, 6.80);
    let a3 = vec3f(0.0, 1.35 + 1.55 * air_lift, mix(-2.20, 0.20, sm5(2.20, 3.26, t)));

    let e4 = vec3f(-0.75, 1.60, 5.75);
    let a4 = vec3f(0.0, 1.88, 0.15);

    let e5 = vec3f(0.35, 2.45, 9.20);
    let a5 = vec3f(0.0, 2.75, -0.95);

    eye = mix(mix(mix(mix(e1, e2, b2), e3, b3), e4, b4), e5, b5);
    at  = mix(mix(mix(mix(a1, a2, b2), a3, b3), a4, b4), a5, b5);
    fov_deg = mix(mix(mix(38.0, 44.0, b3), 38.0, b4), 50.0, b5);

    // Damped shockwave camera micro-tremor on rim slams, seismic ground slam, 6 chest hits & volcano detonation!
    let tr = {{CAM_TREMOR}}(t, 1.72, 0.045, 20.0, 10.0)
           + {{CAM_TREMOR}}(t, 1.94, 0.040, 20.0, 10.0)
           + {{CAM_TREMOR}}(t, 3.26, 0.240, 24.0,  7.5)
           + {{CAM_TREMOR}}(t, 4.30, 0.075, 22.0, 12.0)
           + {{CAM_TREMOR}}(t, 4.52, 0.075, 22.0, 12.0)
           + {{CAM_TREMOR}}(t, 4.74, 0.080, 22.0, 12.0)
           + {{CAM_TREMOR}}(t, 4.96, 0.080, 22.0, 12.0)
           + {{CAM_TREMOR}}(t, 5.18, 0.085, 22.0, 12.0)
           + {{CAM_TREMOR}}(t, 5.40, 0.095, 22.0, 11.0)
           + {{CAM_TREMOR}}(t, 6.76, 0.160, 19.0,  5.5)
           + {{CAM_TREMOR}}(t, 6.84, 0.220, 17.0,  4.0);
    eye += vec3f(tr.x, tr.y, 0.0);
    at  += vec3f(tr.x * 0.45, tr.y * 0.45, 0.0);
  } else if mode == 1u {
    // Pure side-profile trajectory audit (crater z=-4.6 -> rim z=-2.28 -> apex y=2.87 -> slam z=+0.05)
    eye = vec3f(11.5, 2.10, -1.80);
    at  = vec3f(0.0, 1.75, -1.80);
    fov_deg = 34.0;
  } else if mode == 2u {
    // Wide volcanic caldera + eruption overview
    eye = vec3f(3.8, 2.4, 9.4);
    at  = vec3f(0.0, 2.4, -1.4);
    fov_deg = 48.0;
  } else {
    // Head-tracked face close-up for Beat 1-3 zero-glow vs Beat 4-5 crimson ignition audit
    let yaw = gm.com_yaw.w;
    let face_fwd = vec3f(sin(yaw), 0.0, cos(yaw));
    let face_rgt = vec3f(cos(yaw), 0.0, -sin(yaw));
    eye = head_w + face_fwd * 2.45 + face_rgt * 0.24 + vec3f(0.0, -0.02, 0.0);
    at  = head_w + face_fwd * 0.10 + vec3f(0.0, -0.02, 0.0);
    fov_deg = 32.0;
  }

  let fwd = normalize(at - eye);
  let right = normalize(cross(fwd, vec3f(0.0, 1.0, 0.0)));
  let up = cross(right, fwd);
  let tan_half = tan(radians(fov_deg) * 0.5);
  let rd = normalize(fwd + right * (uv_ndc.x * aspect * tan_half) + up * (uv_ndc.y * tan_half));
  return array<vec3f, 2>(eye, rd);
}

fn nonfinite(c: vec3f) -> bool {
  return any((bitcast<vec3u>(c) & vec3u(0x7f800000u)) == vec3u(0x7f800000u));
}

@fragment fn fs_clay(@builtin(position) px: vec4f) -> @location(0) vec4f {
  let dims = vec2f(frame.size.xy);
  let uv = px.xy / max(dims, vec2f(1.0));
  let ndc = vec2f(uv.x * 2.0 - 1.0, 1.0 - uv.y * 2.0);
  let aspect = dims.x / max(dims.y, 1.0);

  let cam = make_camera(ndc, aspect);
  let ro = cam[0];
  let rd = cam[1];

  let gm0 = GolemMeta[0];
  let erupt_bg  = gm0.volcano_sig.y;
  let geyser_bg = gm0.volcano_sig.x;
  let shock_bg  = gm0.volcano_sig.z;
  let sim_t_bg  = gm0.lava_sig.w;

  // Volcanic twilight ash sky — glows fierce crimson-orange during Beat 5 volcano detonation
  let h = clamp(rd.y * 0.5 + 0.5, 0.0, 1.0);
  var col = mix(vec3f(0.020, 0.018, 0.024), vec3f(0.058, 0.068, 0.088), smoothstep(0.28, 0.88, h));
  let horizon_glow = exp(-7.5 * abs(rd.y + 0.01));
  let caldera_glow = vec3f(0.45, 0.11, 0.02) * (0.28 + 0.35 * geyser_bg + 1.85 * erupt_bg);
  col += caldera_glow * horizon_glow;

  var t = 0.05;
  var hit = MapHit(1e5, MAT_SKY, 0.0);
  let max_t = 42.0;
  for (var step = 0u; step < 96u; step = step + 1u) {
    let p = ro + rd * t;
    let m = map_scene(p);
    if m.d < 0.0018 * max(1.0, t * 0.25) {
      hit = m;
      break;
    }
    t += m.d * 0.90;
    if t > max_t { break; }
  }

  let hit_t = select(max_t, t, hit.mat != MAT_SKY);

  if hit.mat != MAT_SKY {
    let p = ro + rd * t;
    let n = calc_normal(p);
    let v = -rd;
    let gm = GolemMeta[0];
    let boost   = gm.brow_ember.w;
    let rumble  = gm.lava_sig.x;
    let roar_pk = gm.lava_sig.y;
    let sim_t   = gm.lava_sig.w;
    let eye_gate = max(rumble, roar_pk);

    if hit.mat == MAT_LAVA {
      let rel = p.xz - CRATER_CENTER;
      let swirl = 0.5 + 0.5 * sin(rel.x * 3.8 + sim_t * 2.8) * cos(rel.y * 3.6 - sim_t * 2.2);
      let crust = smoothstep(0.55, 0.85, swirl) * (1.0 - 0.65 * max(geyser_bg, erupt_bg));
      let hot = clamp(0.45 + 0.55 * hit.tone + 0.35 * max(geyser_bg, erupt_bg), 0.0, 1.0);
      let lava_c = mix(vec3f(3.8, 0.72, 0.06), vec3f(9.5, 3.2, 0.42), hot);
      col = mix(lava_c, vec3f(0.035, 0.014, 0.010), crust * 0.78);
    } else if hit.mat == MAT_EYE {
      // STRICT BEAT 4-5 EYE GATE: 100% cold jet-black glossy obsidian during Beats 1-3!
      if eye_gate <= 0.001 {
        let ndv = max(0.001, dot(n, v));
        let fres = 0.05 + 0.95 * pow(1.0 - ndv, 5.0);
        col = vec3f(0.003, 0.003, 0.004) + vec3f(0.28, 0.32, 0.38) * (fres * 0.25);
      } else {
        let eye_c = select(gm.eye_r.xyz, gm.eye_l.xyz, hit.tone < 0.5);
        let ql = {{Q_ROT}}(gm.head_q_inv, p - eye_c);
        let r = length(vec2f(ql.x / 0.060, ql.y / 0.048));
        let core_hot = 1.0 - smoothstep(0.10, 1.05, r);
        let swirl = 0.5 + 0.5 * sin(ql.x * 55.0 + sim_t * 6.5) * cos(ql.y * 65.0 - sim_t * 5.0);
        let eye_col = lava_palette(roar_pk, core_hot * (0.72 + 0.28 * swirl));
        col = eye_col * eye_gate * (1.05 + 0.60 * rumble + 1.35 * roar_pk);
      }
    } else {
      let key_dir = normalize(vec3f(-0.48, 0.76, 0.44));
      let crater_dir = normalize(vec3f(CRATER_CENTER.x, 1.85 + 3.5 * erupt_bg, CRATER_CENTER.y) - p);
      let sh = soft_shadow(p + n * 0.014, key_dir, 0.03, 12.0, 10.0);
      let ao = calc_ao(p, n);

      var albedo = vec3f(0.005, 0.006, 0.008);
      var rough = 0.10;
      var seam_emit = vec3f(0.0);

      if hit.mat == MAT_FLOOR {
        // Dark charred volcanic basalt foreground slab
        let g1 = abs(fract(p.xz + 0.5) - 0.5);
        let crack = 1.0 - smoothstep(0.015, 0.042, min(g1.x, g1.y));
        let fade = exp(-0.018 * dot(p.xz, p.xz));
        albedo = mix(vec3f(0.018, 0.017, 0.020), vec3f(0.042, 0.038, 0.042), (1.0 - crack) * fade);
        rough = 0.76;
        // Subtle radial impact fracture flash on ground slam (t ~ 3.16s)
        let slam_r = length(p.xz - vec2f(0.0, 0.45));
        let slam_ring = exp(-pow(slam_r - 1.35, 2.0) * 3.5) * gm.lava_sig.z * select(1.0, 0.0, sim_t > 3.78);
        seam_emit += vec3f(3.8, 0.85, 0.08) * (slam_ring * crack * 0.9);
      } else if hit.mat == MAT_CRATER {
        // Jagged charred volcanic basalt crater rim (glows warm on inner lip facing magma)
        let r_inner = length(p.xz - CRATER_CENTER);
        let rim_heat = (1.0 - smoothstep(1.9, 2.55, r_inner)) * smoothstep(0.55, 1.35, p.y);
        albedo = vec3f(0.016, 0.015, 0.018);
        rough = 0.68;
        seam_emit += vec3f(1.8, 0.32, 0.03) * (rim_heat * (0.28 + 0.45 * geyser_bg + 0.90 * erupt_bg));
      } else if hit.mat == MAT_HEAD {
        // TRUE JET-BLACK VOLCANIC OBSIDIAN HEAD (conchoidal glass cleavage, zero pale grey granite!)
        let q_loc = {{Q_ROT}}(gm.head_q_inv, p - gm.head_pos_jaw.xyz);
        let jd = max(0.0, gm.head_pos_jaw.w);
        let ripple = 0.5 + 0.5 * sin(dot(q_loc, vec3f(26.0, 19.0, 14.0)) + 1.8 * sin(q_loc.y * 15.0));
        albedo = mix(vec3f(0.0025, 0.0030, 0.0042), vec3f(0.0085, 0.0095, 0.0120), ripple);
        rough = mix(0.06, 0.16, ripple);

        let in_mouth = smoothstep(0.15, 0.38, q_loc.z) * (1.0 - smoothstep(0.0, 0.26, abs(q_loc.y + 0.28 + 0.45 * jd))) * (1.0 - smoothstep(0.18, 0.32, abs(q_loc.x)));
        albedo = mix(albedo, vec3f(0.001, 0.0005, 0.0005), in_mouth * smoothstep(0.02, 0.12, jd));

        let crack = eval_face_fissures(q_loc);
        let cold_lip = 1.0 - smoothstep(0.75 * crack.half_w, 2.8 * crack.half_w, crack.dist_m);
        albedo = mix(albedo, vec3f(0.0015, 0.0012, 0.0012), 0.80 * cold_lip);
        rough = mix(rough, 0.08, 0.65 * cold_lip);

        // STRICT BEAT 4-5 ORBITAL FISSURE GATE: strictly 0 in Beats 1-3!
        if rumble > 0.001 {
          let scope_m = rumble * 0.49;
          let behind = scope_m - crack.arrival_m;
          let filled = smoothstep(0.0, 0.026, behind) * smoothstep(0.001, 0.06, rumble);
          let seam_core = 1.0 - smoothstep(0.15 * crack.half_w, 1.35 * crack.half_w, crack.dist_m);
          let seam_halo = 1.0 - smoothstep(0.9 * crack.half_w, 3.6 * crack.half_w, crack.dist_m);
          let pulse = 0.80 + 0.20 * sin(crack.arrival_m * 38.0 - sim_t * 14.0);
          let mag = (0.95 + 2.40 * roar_pk + 0.70 * gm.lava_sig.z) * pulse;
          let core_c = lava_palette(roar_pk, 0.85 * seam_core);
          let rim_c  = lava_palette(roar_pk, 0.18);
          seam_emit = filled * (core_c * seam_core * mag + rim_c * seam_halo * 0.22 * mag);
        }
        if roar_pk > 0.001 {
          let throat = in_mouth * smoothstep(0.06, 0.20, jd) * roar_pk;
          seam_emit += vec3f(2.8, 0.20, 0.02) * (throat * 0.55);
        }
      } else {
        // TRUE JET-BLACK VOLCANIC OBSIDIAN BODY SLABS (albedo 0.002-0.010, glossy cleavage roughness 0.05-0.17!)
        let tone = hit.tone;
        let conch = 0.5 + 0.5 * sin(p.x * 14.0 + p.y * 19.0 + p.z * 11.0);
        albedo = mix(vec3f(0.0020, 0.0024, 0.0034), vec3f(0.0095, 0.0105, 0.0130), tone * 0.65 + conch * 0.35);
        rough = mix(0.055, 0.175, 0.55 * (1.0 - tone) + 0.45 * conch);
      }

      let ndl = max(0.0, dot(n, key_dir));
      let ndv = max(0.001, dot(n, v));
      let hvec = normalize(key_dir + v);
      let ndh = max(0.0, dot(n, hvec));
      let fresnel = 0.045 + 0.955 * pow(1.0 - ndv, 5.0);
      let spec_p = mix(24.0, 140.0, 1.0 - rough);
      let spec = pow(ndh, spec_p) * (0.35 + 1.15 * (1.0 - rough)) * sh;

      // Volcanic caldera & Beat 5 eruption fiery backlight grazing glossy obsidian edges!
      let h_vol = normalize(crater_dir + v);
      let ndh_vol = max(0.0, dot(n, h_vol));
      let ndl_vol = max(0.0, dot(n, crater_dir));
      let vol_pow = 0.85 + 0.75 * geyser_bg + 3.80 * erupt_bg;
      let vol_spec = pow(ndh_vol, mix(18.0, 96.0, 1.0 - rough)) * (0.45 + 0.85 * (1.0 - rough));
      let vol_rim = vec3f(2.8, 0.58, 0.08) * vol_pow * (ndl_vol * 0.45 + vol_spec * 0.95 + pow(1.0 - ndv, 3.2) * 0.55) * ao;

      let key_col = vec3f(1.85, 1.78, 1.65) * (ndl * sh);
      let sky_fill = vec3f(0.14, 0.19, 0.28) * (0.5 + 0.5 * n.y) * ao;
      let magma_bounce = vec3f(0.55, 0.14, 0.02) * max(0.0, -n.y) * ao * (0.55 + 0.85 * max(geyser_bg, erupt_bg));

      var lit = albedo * (key_col + sky_fill + magma_bounce)
              + vec3f(1.15, 1.20, 1.30) * (spec + fresnel * 0.24 * ao)
              + vol_rim + seam_emit;

      // Strictly gated eye radiance spill (0 in Beats 1-3!)
      let spill = ember_glow_dual(p, n, gm.eye_l.xyz, rumble, roar_pk, boost)
                + ember_glow_dual(p, n, gm.eye_r.xyz, rumble, roar_pk, boost);
      lit += (albedo * 0.95 + vec3f(0.055, 0.022, 0.008)) * spill;

      let fog = 1.0 - exp(-0.0012 * t * t);
      col = mix(lit, vec3f(0.045, 0.028, 0.024) * (1.0 + 1.4 * erupt_bg), fog);
    }
  }

  // Composite volumetric magma geyser curtain & Beat 5 volcano lava column / ash plume / shockwave ring
  col += eval_volcano_plume(ro, rd, hit_t, sim_t_bg, geyser_bg, erupt_bg, shock_bg);

  // Strictly gated additive eye halo (ZERO during Beats 1-3!)
  let gm_h = GolemMeta[0];
  let boost_h = gm_h.brow_ember.w;
  if boost_h > 0.001 {
    let rpk_h = gm_h.lava_sig.y;
    let halo_tint = mix(vec3f(1.6, 0.50, 0.07), vec3f(2.6, 0.18, 0.03), rpk_h);
    for (var e = 0u; e < 2u; e = e + 1u) {
      let ec = select(gm_h.eye_r.xyz, gm_h.eye_l.xyz, e == 0u);
      let te = dot(ec - ro, rd);
      if te > 0.0 && te < hit_t + 0.12 {
        let d_ray = length((ro + rd * te) - ec);
        let halo = exp(-d_ray * mix(16.0, 11.0, rpk_h)) * 0.13 * boost_h;
        col += halo_tint * halo;
      }
    }
  }

  if {{AUDIT}}() > 0.5 {
    return vec4f(select(vec3f(0.0), vec3f(1.0, 0.0, 1.0), nonfinite(col)), 1.0);
  }

  let mapped = aces_film(col);
  let vig = pow(clamp(16.0 * uv.x * uv.y * (1.0 - uv.x) * (1.0 - uv.y), 1e-4, 1.0), 0.07);
  return vec4f(clamp(mapped * vig, vec3f(0.0), vec3f(1.0)), 1.0);
}
