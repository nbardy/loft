struct LocalLightRow { pos_rad: vec4<f32>, end_type: vec4<f32>, col_pow: vec4<f32>, cfg: vec4<f32> }
@group(1) @binding(0) var<storage, read> SceneLights: array<LocalLightRow>;
{{VOL_INC}}
@group(2) @binding(0) var hdr_tex: texture_2d<f32>;
@group(2) @binding(1) var vis_tex: texture_2d<u32>;

struct LocalVertex {
  @builtin(position) pos: vec4<f32>,
  @location(0) @interpolate(flat) span: vec2<u32>,
}

@vertex
fn vs_local(@builtin(vertex_index) i: u32) -> LocalVertex {
  let p = array(vec2<f32>(-1,-1), vec2<f32>(3,-1), vec2<f32>(-1,3));
  let count = arrayLength(&SceneLights);
  var span = vec2<u32>(count, 0u);
  // Find active bounds three times per draw. Sparse uploads can leave inactive rows inside the span.
  if {{AOV_MODE}}u == 0u {
    for (var row = 0u; row < count; row++) {
      if SceneLights[row].pos_rad.w > 0.0 && SceneLights[row].col_pow.w > 0.0 {
        span.x = min(span.x, row);
        span.y = row + 1u;
      }
    }
  }
  return LocalVertex(vec4<f32>(p[i], 0, 1), span);
}

fn ll_depth(px: vec2<i32>) -> f32 {
  let h = textureLoad(vis_tex, px, 0).xy;
  let z = bitcast<f32>(h.y);
  return select(0.0, z, h.x != LOFT_EMPTY && z > 0.0 && z < 1e5);
}

// Prefer smooth central difference on continuous surfaces; fall back to nearer one-sided tangent at depth edges.
fn ll_tangent(p: vec3<f32>, z: f32, px: vec2<i32>, step: vec2<i32>, limit: vec2<i32>) -> vec3<f32> {
  let a = max(px - step, vec2<i32>(0));
  let b = min(px + step, limit);
  let za = ll_depth(a);
  let zb = ll_depth(b);
  let left = za > 0.0 && any(a != px);
  let right = zb > 0.0 && any(b != px);
  let da = p - (frame.eye.xyz + loft_ray(vec2<f32>(a) + 0.5) * za);
  let db = (frame.eye.xyz + loft_ray(vec2<f32>(b) + 0.5) * zb) - p;
  let tol = 0.025 + 0.02 * z;
  if left && right && abs(za - z) < tol && abs(zb - z) < tol { return 0.5 * (da + db); }
  if left && (!right || dot(da,da) < dot(db,db)) { return da; }
  return select(vec3<f32>(0), db, right);
}

fn ll_contact(origin: vec3<f32>, dir: vec3<f32>, end: f32, px: vec2<i32>, jitter: f32) -> f32 {
  if end <= 0.028 { return 1.0; }
  let steps = {{CONTACT_STEPS}}u;
  var sh = 1.0;
  for (var i = 0u; i < steps; i++) {
    let frac = (f32(i) + 0.35 + 0.3 * jitter) / f32(max(steps, 1u));
    let t = mix(0.028, end, frac);
    let q = origin + dir * t;
    let clip = frame.view_proj * vec4<f32>(q,1);
    if clip.w <= 0.0 { break; }
    let ndc = clip.xyz / clip.w;
    let uv = ndc.xy * vec2<f32>(0.5,-0.5) + 0.5;
    if any(uv < vec2<f32>(0)) || any(uv >= vec2<f32>(1)) || ndc.z < 0.0 || ndc.z > 1.0 { break; }
    let sample_px = vec2<i32>(uv * vec2<f32>(frame.size.xy));
    if all(sample_px == px) { continue; }
    let depth = ll_depth(sample_px);
    let ray_d = distance(q, frame.eye.xyz);
    let dz = ray_d - depth;
    let lo = 0.018 + 0.008 * ray_d;
    let hi = 0.18 + 0.08 * ray_d;
    if depth > 0.0 && dz > lo && dz < hi {
      let occ = smoothstep(lo, lo + 0.025 + 0.01 * ray_d, dz) * (1.0 - smoothstep(hi * 0.65, hi, dz));
      sh = min(sh, mix(1.0, smoothstep(0.0, 1.0, 0.5 * t / end), occ));
    }
  }
  return sh;
}

const LL_N = {{VOL_N}}u;
const LL_MIN = vec3<f32>(f32({{BMIN_X}}), f32({{BMIN_Y}}), f32({{BMIN_Z}}));
const LL_MAX = vec3<f32>(f32({{BMAX_X}}), f32({{BMAX_Y}}), f32({{BMAX_Z}}));
fn ll_cell(i: vec3<u32>) -> f32 {
  let index = i.x + LL_N * (i.y + LL_N * i.z);
  return {{VOL_CELL}};
}

fn ll_vol_sample(p: vec3<f32>) -> f32 {
  // The baker places samples at cell centres. Clamp both corners independently at box faces.
  let g = (p - LL_MIN) / max(LL_MAX - LL_MIN, vec3<f32>(1e-6)) * f32(LL_N) - 0.5;
  let base = vec3<i32>(floor(g));
  let hi = vec3<i32>(i32(LL_N) - 1);
  let a = vec3<u32>(clamp(base, vec3<i32>(0), hi));
  let b = vec3<u32>(clamp(base + 1, vec3<i32>(0), hi));
  let f = fract(g);
  let z0 = mix(mix(ll_cell(a), ll_cell(vec3(b.x,a.y,a.z)), f.x),
               mix(ll_cell(vec3(a.x,b.y,a.z)), ll_cell(vec3(b.xy,a.z)), f.x), f.y);
  let z1 = mix(mix(ll_cell(vec3(a.xy,b.z)), ll_cell(vec3(b.x,a.y,b.z)), f.x),
               mix(ll_cell(vec3(a.x,b.y,b.z)), ll_cell(b), f.x), f.y);
  return mix(z0, z1, f.z);
}

fn ll_vol_shadow(origin: vec3<f32>, dir: vec3<f32>, d: f32, radius: f32) -> f32 {
  if {{HAS_VOL}}u == 0u { return 1.0; }
  let vox = max(max(LL_MAX.x - LL_MIN.x, LL_MAX.y - LL_MIN.y), LL_MAX.z - LL_MIN.z) / max(f32(LL_N), 1.0);
  var t = max(vox * 2.0, 0.022);
  var end = d - radius;
  for (var axis = 0u; axis < 3u; axis++) {
    if abs(dir[axis]) < 1e-8 {
      if origin[axis] < LL_MIN[axis] || origin[axis] > LL_MAX[axis] { return 1.0; }
    } else {
      let a = (LL_MIN[axis] - origin[axis]) / dir[axis];
      let b = (LL_MAX[axis] - origin[axis]) / dir[axis];
      t = max(t, min(a,b));
      end = min(end, max(a,b));
    }
  }
  let k = clamp(0.5*d / max(radius, 0.03), 3.0, 14.0);
  var shadow = 1.0;
  for (var i = 0u; i < 12u && t < end; i++) {
    let h = ll_vol_sample(origin + dir*t);
    if h <= -0.002 { return 0.0; }
    shadow = min(shadow, k * max(h, 0.0) / t);
    t += max(0.8 * max(h, 0.0), vox * 0.45);
  }
  return clamp(shadow, 0.0, 1.0);
}

// Karis representative point on the segment, expanded by the spherical emitter radius.
fn ll_specular(l0: vec3<f32>, ab: vec3<f32>, refl: vec3<f32>, n: vec3<f32>,
               view: vec3<f32>, nv: f32, d: f32, radius: f32) -> f32 {
  let ra = dot(refl, ab);
  let t = clamp((dot(refl,l0)*ra - dot(l0,ab)) / max(dot(ab,ab) - ra*ra, 1e-6), 0.0, 1.0);
  let base = l0 + t * ab;
  let delta = dot(base,refl)*refl - base;
  let rep = base + delta * min(radius / max(length(delta),1e-5), 1.0);
  let ls = rep / max(length(rep),1e-5);
  let half_vec = ls + view;
  let h = half_vec / max(length(half_vec),1e-5);
  let nh = clamp(dot(n,h), 0.0, 1.0);
  let nl = max(dot(n,ls), 0.0);
  let a0 = 0.34 * 0.34;
  let ap = clamp(a0 + radius/max(2.0*d,0.05), 0.04, 1.0);
  let norm = a0 / ap;
  // Widen emitter footprint by moving the representative point; normalize the original GGX lobe.
  let a2 = a0*a0;
  let den = nh*nh*(a2-1.0) + 1.0;
  let distribution = a2 / (3.14159265*den*den);
  let smith = 0.5 / max(nl*sqrt(a2+(1.0-a2)*nv*nv) + nv*sqrt(a2+(1.0-a2)*nl*nl), 1e-5);
  let f = 1.0 - clamp(dot(view,h), 0.0, 1.0);
  let fresnel = 0.04 + 0.96*f*f*f*f*f;
  return distribution * smith * fresnel * norm*norm;
}

fn local_lit(in: LocalVertex, hdr:vec4f) -> vec4f {
  let px = vec2<i32>(in.pos.xy);
  if {{AOV_MODE}}u == 1u || in.span.x >= in.span.y { return hdr; }
  let z = ll_depth(px);
  if z == 0.0 { return hdr; }

  let view = -loft_ray(in.pos.xy);
  let p = frame.eye.xyz - view*z;
  let limit = vec2<i32>(textureDimensions(vis_tex)) - 1;
  var n = view;
  let c = max(hdr.rgb, vec3<f32>(0));
  let albedo = clamp(mix(vec3<f32>(0.28), c/(0.35+c), 0.75), vec3<f32>(0.08), vec3<f32>(0.85));
  var refl = view;
  var nv = 1.0;
  var have_normal = false;
  let jitter = fract(52.9829189 * fract(dot(vec2<f32>(px), vec2<f32>(0.06711056,0.00583715))));
  var lit = vec3<f32>(0);
  for (var i = in.span.x; i < in.span.y; i++) {
    let l = SceneLights[i];
    if l.pos_rad.w <= 0.0 || l.col_pow.w <= 0.0 { continue; }
    let kind = u32(round(max(l.end_type.w, 0.0)));
    let l0 = l.pos_rad.xyz - p;
    let ab = select(vec3<f32>(0), l.end_type.xyz - l.pos_rad.xyz, kind == 1u);
    let to_light = l0 + ab * clamp(-dot(l0,ab)/max(dot(ab,ab),1e-6), 0.0, 1.0);
    let d = length(to_light);
    if d >= l.pos_rad.w { continue; }
    // Reconstruct the surface once, only when a light can actually reach it.
    if !have_normal {
      let cr = cross(ll_tangent(p, z, px, vec2<i32>(1,0), limit), ll_tangent(p, z, px, vec2<i32>(0,1), limit));
      if dot(cr,cr) >= 1e-18 { n = normalize(cr) * select(-1.0, 1.0, dot(cr,view) >= 0.0); }
      refl = reflect(-view,n);
      nv = max(dot(n,view),0.08);
      have_normal = true;
    }
    let dir = to_light / max(d,1e-5);
    let nd = dot(n,dir);
    let wrap = select(clamp(l.cfg.y, 0.0, 0.45), 0.0, kind == 2u);
    let diff = max((nd + wrap)/(1.0 + wrap), 0.0);
    if diff == 0.0 { continue; }
    let radius = select(0.03, max(l.cfg.x,0.025), l.cfg.x > 0.0);
    let rr = d / l.pos_rad.w;
    let rr2 = rr*rr;
    let win = clamp(1.0 - rr2*rr2, 0.0, 1.0);
    var atten = win*win / (d*d + radius*radius + 0.0025);
    var diffuse_gain = 1.0;
    if kind == 1u {
      diffuse_gain += 0.45 * min(length(ab) / max(d + radius,0.08), 3.0);
    } else if kind == 2u {
      let axis_len = length(l.end_type.xyz);
      let axis = select(vec3<f32>(0,-1,0), l.end_type.xyz / max(axis_len,1e-6), axis_len > 1e-6);
      let outer = clamp(l.cfg.y,-0.95,0.99);
      atten *= smoothstep(outer, mix(outer,1.0,0.35), dot(-dir,axis));
      if atten == 0.0 { continue; }
    }
    var shadow = 1.0;
    if (u32(floor(max(l.cfg.w,0.0) + 0.5)) & 1u) != 0u {
      let origin = p + n*0.008;
      shadow = min(ll_contact(origin, dir, min(d-radius,max(l.cfg.z,0.35)), px, jitter),
                   ll_vol_shadow(origin, dir, d, radius));
    }
    let spec = ll_specular(l0, ab, refl, n, view, nv, d, radius);
    let brdf = albedo * (diff*diffuse_gain*0.31830989) + vec3<f32>(spec * max(nd,0.0) * 0.16);
    lit += max(l.col_pow.rgb, vec3<f32>(0)) * l.col_pow.w * atten * shadow * brdf;
  }
  return vec4<f32>(max(hdr.rgb + lit, vec3<f32>(0)), hdr.a);
}

@fragment fn fs_local(in:LocalVertex)->@location(0) vec4f {return local_lit(in,textureLoad(hdr_tex,vec2i(in.pos.xy),0));}
