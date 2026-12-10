// Clean analytic SDF & exact gradient for Emerge 01 Obsidian Monolith Golem.
// Uses exact solid quarried monolith blocks (ZERO broken raymarch fissure slivers!)
// and exact analytic block_gradient ported from hero/continuum-v12-obsidian.
const HEAD_CENTER = vec3f(-0.06, 2.08, 0.73);
const LAND = 68u;
const AIR = 69u;

struct Hit { t: f32, id: u32, n: vec3f }

fn bands() -> vec4f { return ActingParts[HEAD].planes[0]; }
fn volcano_sig() -> vec4f { return ActingParts[HEAD].planes[1]; }
fn sim_meta() -> vec4f { return ActingParts[HEAD].planes[2]; }
fn sim_time_now() -> f32 { return sim_meta().x; }

fn head_frame() -> mat3x3f {
  let hx = normalize(vec3f(1.0, 0.067, 0.085));
  let hz = normalize(cross(hx, vec3f(0.0, 1.0, 0.0)));
  return mat3x3f(hx, cross(hz, hx), hz);
}

fn block_frame_ws(id: u32) -> mat3x3f {
  let x = normalize(ActingParts[id].planes[0].xyz);
  let b = ActingParts[id].planes[1].xyz;
  let y = normalize(b - x * dot(b, x));
  let z = cross(x, y);
  return mat3x3f(x, y, z * sign(dot(z, ActingParts[id].planes[2].xyz) + 1e-9));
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

fn seed_of(id: u32) -> u32 { return u32({{CONTROLS}}().x) ^ continuum_hash(id * 2654435761u + 17u); }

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
  if id == HEAD { return d * 0.55; }
  return d * 0.94;
}

struct FieldGradient { d: f32, g: vec3f }

fn plane_gradient(q: vec3f, plane: vec4f) -> FieldGradient {
  let proj = dot(q, plane.xyz);
  return FieldGradient(abs(proj) - plane.w, select(-plane.xyz, plane.xyz, proj > 0.0));
}

fn choose_max(a: FieldGradient, b: FieldGradient) -> FieldGradient {
  if a.d >= b.d { return a; }
  return b;
}

fn smooth_max_gradient(a: FieldGradient, b: FieldGradient, k: f32) -> FieldGradient {
  let w = saturate(0.5 + 0.5 * (a.d - b.d) / max(k, 1e-6));
  return FieldGradient(mix(b.d, a.d, w) + k * w * (1.0 - w), mix(b.g, a.g, w));
}

fn block_gradient(p: vec3f, id: u32) -> vec3f {
  let q = p - ActingParts[id].center_radius.xyz;
  let flat = choose_max(
    plane_gradient(q, ActingParts[id].planes[0]),
    choose_max(plane_gradient(q, ActingParts[id].planes[1]), plane_gradient(q, ActingParts[id].planes[2]))
  );
  let chamfer = choose_max(
    choose_max(plane_gradient(q, ActingParts[id].planes[3]), plane_gradient(q, ActingParts[id].planes[4])),
    choose_max(plane_gradient(q, ActingParts[id].planes[5]), plane_gradient(q, ActingParts[id].planes[6]))
  );
  let flanks = choose_max(plane_gradient(q, ActingParts[id].planes[7]), plane_gradient(q, ActingParts[id].planes[8]));
  let corners = choose_max(plane_gradient(q, ActingParts[id].planes[9]), plane_gradient(q, ActingParts[id].planes[10]));
  let k = ActingParts[id].controls.y;
  let surface = smooth_max_gradient(smooth_max_gradient(flat, chamfer, k), smooth_max_gradient(flanks, corners, k), k);
  let radius = length(q);
  return choose_max(surface, FieldGradient(radius - ActingParts[id].center_radius.w, q / max(radius, 1e-6))).g;
}

fn geom_normal(p: vec3f, id: u32) -> vec3f {
  if id < SLABS {
    let g = block_gradient(p, id);
    return normalize(g + vec3f(0.0, 1e-10, 0.0));
  }
  let e = 0.0008;
  let dirs = array(
    vec3f(1.0, -1.0, -1.0),
    vec3f(-1.0, -1.0, 1.0),
    vec3f(-1.0, 1.0, -1.0),
    vec3f(1.0, 1.0, 1.0)
  );
  var g = vec3f(0.0);
  for (var i = 0u; i < 4u; i++) {
    g += dirs[i] * base_field(p + e * dirs[i], id);
  }
  return normalize(g + vec3f(0.0, 1e-10, 0.0));
}

fn trace_scene(o: vec3f, d: vec3f, limit: f32, primary: bool, ignore: u32) -> Hit {
  var best = Hit(limit, AIR, vec3f(0.0, 1.0, 0.0));
  // Clean flat studio stone floor only in Rest Look-Dev mode; Caldera mode traces true 3D terrain!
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
    let max_steps = select(96u, 160u, primary);
    for (var k = 0u; k < max_steps && lo <= hi; k++) {
      let step = field(o + lo * d, id);
      if step < 0.00022 { best = Hit(lo, id, n); break; }
      lo += max(step, 0.00018);
    }
  }
  return best;
}
