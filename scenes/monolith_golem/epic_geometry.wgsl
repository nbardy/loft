// Broad phase & exact SDF evaluation for Emerge 01 + Locked Hewed Moai Obsidian Monolith head.
const HEAD_CENTER = vec3f(-0.06, 2.08, 0.73);
const LAND = 68u;
const AIR = 69u;

struct Hit { t: f32, id: u32, n: vec3f }

fn bands() -> vec4f { return ActingParts[HEAD].planes[0]; }
fn volcano_sig() -> vec4f { return ActingParts[HEAD].planes[1]; }
fn sim_meta() -> vec4f { return ActingParts[HEAD].planes[2]; }
fn sim_time_now() -> f32 { return sim_meta().x; }

fn socket(q: vec3f) -> vec3f {
  return {{EMBER_CENTER}}(u32(q.x > 0.0)) - HEAD_CENTER;
}

fn movie_cut(q: vec3f, id: u32) -> FractureCut {
  if id == HEAD { return socket_cut(q, socket(q)); }
  return fracture_cut(q, scale_of(id), seed_of(id));
}

fn vocal_drive() -> vec2f {
  // Strictly gated to Beats 4-5 (t >= 3.92s) and zero in Rest Look-Dev mode (shot_mode > 0.5).
  let sm = sim_meta();
  if sm.y > 0.5 { return vec2f(0.0); }
  let gate = smoothstep(3.92, 4.18, sm.x);
  return bands().xy * gate;
}

fn local(p: vec3f, id: u32) -> vec3f {
  return {{ROTATE}}({{CONJUGATE}}(ActingParts[id].rotation), p - ActingParts[id].center_radius.xyz);
}

fn scale_of(id: u32) -> f32 { return clamp(0.72 * ActingParts[id].center_radius.w, 0.09, 0.52); }
fn seed_of(id: u32) -> u32 { return 1u ^ continuum_hash(id * 2654435761u + 17u); }

fn base_field(p: vec3f, id: u32) -> f32 {
  let ctl = ActingParts[id].controls;
  if id >= EYES { return {{EYE}}(local(p, id), select(-0.15, 0.15, id > EYES)); }
  if id == HEAD {
    let q = local(p, id);
    let gape = ctl.z;
    return {{HEAD}}(q + HEAD_CENTER, ctl.y, 0.25 * gape, gape);
  }
  let q = p - ActingParts[id].center_radius.xyz;
  var d: array<f32, 11>;
  for (var i = 0u; i < 11u; i++) {
    let plane = ActingParts[id].planes[i];
    d[i] = abs(dot(q, plane.xyz)) - plane.w;
  }
  return {{COMBINE}}(
    max(d[0], max(d[1], d[2])),
    max(max(d[3], d[4]), max(d[5], d[6])),
    max(d[7], d[8]),
    max(d[9], d[10]),
    length(q) - ActingParts[id].center_radius.w,
    ctl.y
  );
}

fn field(p: vec3f, id: u32) -> f32 {
  let d = base_field(p, id);
  if id >= EYES { return d; }
  let lip = select(1.0, 2.25, id == HEAD);
  if d > 0.0012 { return d / lip; }
  return fracture_step(d, lip, movie_cut(local(p, id), id).height);
}

fn geom_normal(p: vec3f, id: u32) -> vec3f {
  let e = 0.00035;
  let a = vec3f(1.0, -1.0, -1.0);
  let b = vec3f(-1.0, -1.0, 1.0);
  let c = vec3f(-1.0, 1.0, -1.0);
  let d = vec3f(1.0);
  var g = vec3f(0.0);
  let dirs = array(a, b, c, d);
  for (var i = 0u; i < 4u; i++) {
    let k = dirs[i];
    let x = p + e * k;
    var f = base_field(x, id);
    if id < EYES { f += movie_cut(local(x, id), id).height; }
    g += k * f;
  }
  return normalize(g + vec3f(0.0, 1e-10, 0.0));
}

fn trace_scene(o: vec3f, d: vec3f, limit: f32, primary: bool, ignore: u32) -> Hit {
  var best = Hit(limit, AIR, vec3f(0.0, 1.0, 0.0));
  // Foreground basalt plane only in Rest Studio mode; in Caldera mode landscape() traces the true 3D crater!
  if sim_meta().y > 0.5 && d.y < -0.0001 {
    let t = (-0.002 - o.y) / d.y;
    if t > 0.0003 && t < best.t { best = Hit(t, LAND, vec3f(0.0, 1.0, 0.0)); }
  }
  for (var id = 0u; id < PARTS; id++) {
    if id == ignore { continue; }
    let bound = ActingParts[id].center_radius;
    let delta = bound.xyz - o;
    let along = dot(delta, d);
    if along + bound.w < 0.0001 || along - bound.w >= best.t { continue; }
    let perp = delta - along * d;
    let disc = bound.w * bound.w - dot(perp, perp);
    if disc <= 0.0 { continue; }
    let root = sqrt(disc);
    var lo = max(0.00025, along - root);
    var hi = min(best.t, along + root);
    var n = -normalize(perp + d * root);
    if id < SLABS {
      for (var j = 0u; j < 11u; j++) {
        let plane = ActingParts[id].planes[j];
        let vel = dot(d, plane.xyz);
        let b = dot(delta, plane.xyz);
        if abs(vel) < 1e-7 { if abs(b) > plane.w { hi = -1.0; break; } continue; }
        let a = b / vel;
        let w = plane.w / abs(vel);
        if a - w > lo { lo = a - w; n = -sign(vel) * plane.xyz; }
        hi = min(hi, a + w);
        if hi < lo { break; }
      }
    }
    if hi < lo { continue; }
    if !primary && id < SLABS { best = Hit(lo, id, n); continue; }
    for (var k = 0u; k < 220u && lo <= hi; k++) {
      let step = field(o + lo * d, id);
      if step < 0.00015 { best = Hit(lo, id, n); break; }
      lo += step;
    }
  }
  return best;
}
