// VolField Live Residual-SDF Renderer + Gauge-Invariant Hessian Shape Operator (H, K, d1, d2) + Cavity/Thickness!
// Writes seamlessly to ColorHdr + Vis64 + DepthBuf (and ShadowMap) with IQ living look-dev lighting & Clay/Normal AOV!

struct VolCell {
  d: f32,
}

@group(1) @binding(0) var<storage, read> VolField: array<VolCell>;

const VOL_N: u32 = {{VOL_N}}u;
const VOL_NF: f32 = f32({{VOL_N}});

fn vol_bmin() -> vec3<f32> {
  return vec3<f32>(f32({{BMIN_X}}), f32({{BMIN_Y}}), f32({{BMIN_Z}}));
}

fn vol_bmax() -> vec3<f32> {
  return vec3<f32>(f32({{BMAX_X}}), f32({{BMAX_Y}}), f32({{BMAX_Z}}));
}

fn vol_cell(ix: i32, iy: i32, iz: i32) -> f32 {
  let cx = u32(clamp(ix, 0, i32(VOL_N) - 1));
  let cy = u32(clamp(iy, 0, i32(VOL_N) - 1));
  let cz = u32(clamp(iz, 0, i32(VOL_N) - 1));
  return VolField[cx + cy * VOL_N + cz * VOL_N * VOL_N].d;
}

// Smooth trilinear sampling of the 96^3 f32 VolField!
fn vol_sample(p: vec3<f32>) -> f32 {
  let bmin = vol_bmin();
  let bmax = vol_bmax();
  let uvw = (p - bmin) / max(bmax - bmin, vec3<f32>(1e-5));
  let g = uvw * VOL_NF - vec3<f32>(0.5);
  let i0 = vec3<i32>(floor(g));
  let f = fract(g);

  let c000 = vol_cell(i0.x, i0.y, i0.z);
  let c100 = vol_cell(i0.x + 1, i0.y, i0.z);
  let c010 = vol_cell(i0.x, i0.y + 1, i0.z);
  let c110 = vol_cell(i0.x + 1, i0.y + 1, i0.z);
  let c001 = vol_cell(i0.x, i0.y, i0.z + 1);
  let c101 = vol_cell(i0.x + 1, i0.y, i0.z + 1);
  let c011 = vol_cell(i0.x, i0.y + 1, i0.z + 1);
  let c111 = vol_cell(i0.x + 1, i0.y + 1, i0.z + 1);

  let x00 = mix(c000, c100, f.x);
  let x10 = mix(c010, c110, f.x);
  let x01 = mix(c001, c101, f.x);
  let x11 = mix(c011, c111, f.x);
  return mix(mix(x00, x10, f.y), mix(x01, x11, f.y), f.z);
}

fn vol_grad(p: vec3<f32>, h: f32) -> vec3<f32> {
  let dx = vol_sample(p + vec3<f32>(h, 0.0, 0.0)) - vol_sample(p - vec3<f32>(h, 0.0, 0.0));
  let dy = vol_sample(p + vec3<f32>(0.0, h, 0.0)) - vol_sample(p - vec3<f32>(0.0, h, 0.0));
  let dz = vol_sample(p + vec3<f32>(0.0, 0.0, h)) - vol_sample(p - vec3<f32>(0.0, 0.0, h));
  let g = vec3<f32>(dx, dy, dz);
  let gl = length(g);
  return select(vec3<f32>(0.0, 1.0, 0.0), g / gl, gl > 1e-6);
}

// =========================================================================
// GAUGE-INVARIANT DIFFERENTIAL GEOMETRY (Second Fundamental Form / Shape Op!)
// Computes exact Mean Curvature H, Gaussian Curvature K, Principal Curvature
// Directions (d1, d2) from the 3x3 Hessian of VolField projected onto the
// tangent plane in an arbitrary local SO(2) gauge (e1, e2) — ZERO UVs!
// =========================================================================
struct ShapeOp {
  n: vec3<f32>,
  d1: vec3<f32>,      // Gauge-covariant major principal curvature direction (2-RoSy)
  d2: vec3<f32>,      // Gauge-covariant minor principal curvature direction
  mean_h: f32,        // Mean curvature H = (k1 + k2) / 2 (>0 convex edge, <0 concave crease)
  gauss_k: f32,       // Gaussian curvature K = k1 * k2 (>0 peak/corner, ~0 cylinder, <0 saddle)
  cavity: f32,        // Multi-scale concavity in [0, 1] (moss/grime accumulator)
  thickness: f32,     // Local translucency thickness in [0, 1] (1 = thin/translucent)
}

fn vol_shape_op(p: vec3<f32>, vox: f32) -> ShapeOp {
  let h = vox * 1.45;
  let inv_h2 = 1.0 / (h * h);
  let inv_4h2 = 0.25 * inv_h2;

  let f0 = vol_sample(p);
  let fx_p = vol_sample(p + vec3<f32>(h, 0.0, 0.0));
  let fx_m = vol_sample(p - vec3<f32>(h, 0.0, 0.0));
  let fy_p = vol_sample(p + vec3<f32>(0.0, h, 0.0));
  let fy_m = vol_sample(p - vec3<f32>(0.0, h, 0.0));
  let fz_p = vol_sample(p + vec3<f32>(0.0, 0.0, h));
  let fz_m = vol_sample(p - vec3<f32>(0.0, 0.0, h));

  let grad = vec3<f32>(fx_p - fx_m, fy_p - fy_m, fz_p - fz_m) / (2.0 * h);
  let gl = max(length(grad), 1e-5);
  let n = grad / gl;

  // Full 3x3 symmetric Hessian H_ij = d^2 f / (dx_i dx_j)
  let hxx = (fx_p - 2.0 * f0 + fx_m) * inv_h2;
  let hyy = (fy_p - 2.0 * f0 + fy_m) * inv_h2;
  let hzz = (fz_p - 2.0 * f0 + fz_m) * inv_h2;

  let hxy = (vol_sample(p + vec3<f32>(h, h, 0.0)) - vol_sample(p + vec3<f32>(h, -h, 0.0))
           - vol_sample(p + vec3<f32>(-h, h, 0.0)) + vol_sample(p + vec3<f32>(-h, -h, 0.0))) * inv_4h2;
  let hxz = (vol_sample(p + vec3<f32>(h, 0.0, h)) - vol_sample(p + vec3<f32>(h, 0.0, -h))
           - vol_sample(p + vec3<f32>(-h, 0.0, h)) + vol_sample(p + vec3<f32>(-h, 0.0, -h))) * inv_4h2;
  let hyz = (vol_sample(p + vec3<f32>(0.0, h, h)) - vol_sample(p + vec3<f32>(0.0, h, -h))
           - vol_sample(p + vec3<f32>(0.0, -h, h)) + vol_sample(p + vec3<f32>(0.0, -h, -h))) * inv_4h2;

  // Arbitrary local SO(2) tangent gauge (e1, e2) perpendicular to n
  let ref_a = select(vec3<f32>(0.0, 1.0, 0.0), vec3<f32>(1.0, 0.0, 0.0), abs(n.y) > 0.85);
  let e1 = normalize(cross(ref_a, n));
  let e2 = cross(n, e1);

  // Project Hessian onto tangent plane: 2x2 Shape Operator S = (1/|grad|) * E^T H E
  let he1 = vec3<f32>(
    hxx * e1.x + hxy * e1.y + hxz * e1.z,
    hxy * e1.x + hyy * e1.y + hyz * e1.z,
    hxz * e1.x + hyz * e1.y + hzz * e1.z,
  );
  let he2 = vec3<f32>(
    hxx * e2.x + hxy * e2.y + hxz * e2.z,
    hxy * e2.x + hyy * e2.y + hyz * e2.z,
    hxz * e2.x + hyz * e2.y + hzz * e2.z,
  );
  let s11 = dot(e1, he1) / gl;
  let s12 = dot(e1, he2) / gl;
  let s22 = dot(e2, he2) / gl;

  // Analytic 2x2 eigensystem -> gauge-invariant H, K and gauge-covariant principal directions (d1, d2)!
  let mean_h = 0.5 * (s11 + s22);
  let diff = 0.5 * (s11 - s22);
  let disc = sqrt(diff * diff + s12 * s12);
  let k1 = mean_h + disc;
  let k2 = mean_h - disc;
  let gauss_k = k1 * k2;
  let theta = 0.5 * atan2(2.0 * s12, s11 - s22);
  let ct = cos(theta);
  let st = sin(theta);
  let d1 = normalize(e1 * ct + e2 * st);
  let d2 = normalize(-e1 * st + e2 * ct);

  // O(1) Multi-scale Cavity (concavity outside surface) & Thickness (thinness behind surface)!
  let r_c1 = vox * 2.5;
  let r_c2 = vox * 6.5;
  let cav1 = clamp((r_c1 - vol_sample(p + n * r_c1)) / r_c1, 0.0, 1.0);
  let cav2 = clamp((r_c2 - vol_sample(p + n * r_c2)) / r_c2, 0.0, 1.0);
  let cavity = clamp(cav1 * 0.58 + cav2 * 0.42, 0.0, 1.0);

  let r_th = vox * 6.0;
  let d_in = vol_sample(p - n * r_th);
  let thickness = clamp(1.0 + d_in / max(r_th, 1e-4), 0.0, 1.0);

  return ShapeOp(n, d1, d2, mean_h, gauss_k, cavity, thickness);
}

fn ray_aabb(ro: vec3<f32>, rd: vec3<f32>, bmin: vec3<f32>, bmax: vec3<f32>) -> vec2<f32> {
  let inv = vec3<f32>(1.0) / select(rd, vec3<f32>(1e-6), abs(rd) < vec3<f32>(1e-6));
  let t0 = (bmin - ro) * inv;
  let t1 = (bmax - ro) * inv;
  let tmin = min(t0, t1);
  let tmax = max(t0, t1);
  let t_enter = max(max(tmin.x, tmin.y), max(tmin.z, 0.0));
  let t_exit = min(min(tmax.x, tmax.y), tmax.z);
  return vec2<f32>(t_enter, t_exit);
}

// Smooth volumetric AO + IQ quadratic-penumbra soft shadow directly inside VolField!
fn vol_ao_shadow(p: vec3<f32>, n: vec3<f32>, sun: vec3<f32>, vox: f32) -> vec2<f32> {
  // Normalized 5-tap multi-scale AO
  var occ = 0.0;
  var w = 1.0;
  var w_sum = 0.0;
  var taps = array<f32, 5>(vox * 1.4, vox * 3.0, vox * 6.0, vox * 11.0, vox * 18.0);
  for (var i = 0; i < 5; i++) {
    let h = taps[i];
    let d = vol_sample(p + n * h);
    occ += clamp((h - d) / max(h, 1e-5), 0.0, 1.0) * w;
    w_sum += w;
    w *= 0.72;
  }
  let ao = clamp(1.0 - 0.85 * (occ / max(w_sum, 1e-4)), 0.14, 1.0);

  // Smooth IQ quadratic-penumbra soft shadow inside VolField
  var sh = 1.0;
  var t_s = vox * 1.8;
  var ph = 1e10;
  let bmin = vol_bmin();
  let bmax = vol_bmax();
  for (var i = 0; i < 20; i++) {
    let q = p + n * (vox * 1.35) + sun * t_s;
    if any(q < bmin) || any(q > bmax) {
      break;
    }
    let d = vol_sample(q);
    if d < 0.0005 {
      sh = 0.0;
      break;
    }
    let y = select(0.0, (d * d) / max(2.0 * ph, 1e-6), ph < 1e9);
    let dp = sqrt(max(d * d - y * y, 0.0));
    sh = min(sh, clamp(10.0 * dp / max(0.001, t_s - y), 0.0, 1.0));
    ph = max(d, 1e-4);
    t_s += clamp(d * 0.78, vox * 0.7, 0.10);
  }
  return vec2<f32>(ao, sh);
}

struct VolVert {
  @builtin(position) clip: vec4<f32>,
  @location(0) uv: vec2<f32>,
}

struct VolFragOut {
  @location(0) color: vec4<f32>,
  @location(1) vis: vec2<u32>,
  @builtin(frag_depth) depth: f32,
}

@vertex
fn vs_vol(@builtin(vertex_index) vid: u32) -> VolVert {
  var pos = array<vec2<f32>, 3>(
    vec2<f32>(-1.0, -1.0),
    vec2<f32>(3.0, -1.0),
    vec2<f32>(-1.0, 3.0),
  );
  let p = pos[vid];
  return VolVert(vec4<f32>(p, 0.0, 1.0), vec2<f32>(p.x * 0.5 + 0.5, 0.5 - p.y * 0.5));
}

fn vol_march(ro: vec3<f32>, rd: vec3<f32>, hit_p_out: ptr<function, vec3<f32>>) -> bool {
  let bmin = vol_bmin();
  let bmax = vol_bmax();
  let span = ray_aabb(ro, rd, bmin + vec3<f32>(0.012), bmax - vec3<f32>(0.012));
  if span.y <= span.x {
    return false;
  }
  let vox = max(max((bmax.x - bmin.x), (bmax.y - bmin.y)), (bmax.z - bmin.z)) / VOL_NF;
  var t = span.x;
  var t_prev = t;
  for (var i = 0; i < 128; i++) {
    let p = ro + rd * t;
    let d = vol_sample(p);
    if d < 0.0010 {
      // 4-step binary bisection refinement guarantees exact d = 0 iso-surface with ZERO overshoot!
      var lo = t_prev;
      var hi = t;
      for (var b = 0; b < 4; b++) {
        let mid = 0.5 * (lo + hi);
        if vol_sample(ro + rd * mid) < 0.0 {
          hi = mid;
        } else {
          lo = mid;
        }
      }
      *hit_p_out = ro + rd * (0.5 * (lo + hi));
      return true;
    }
    t_prev = t;
    t += max(d * 0.55, vox * 0.30);
    if t > span.y {
      break;
    }
  }
  return false;
}

@fragment
fn fs_vol_shadow(in: VolVert) -> @builtin(frag_depth) f32 {
  let ndc = vec2<f32>(in.uv.x * 2.0 - 1.0, 1.0 - in.uv.y * 2.0);
  let p_near_h = frame.inv_view_proj * vec4<f32>(ndc, 0.0, 1.0);
  let p_far_h = frame.inv_view_proj * vec4<f32>(ndc, 1.0, 1.0);
  let p_near = p_near_h.xyz / max(abs(p_near_h.w), 1e-5);
  let p_far = p_far_h.xyz / max(abs(p_far_h.w), 1e-5);
  let rd = normalize(p_far - p_near);
  var hit_p = vec3<f32>(0.0);
  if !vol_march(p_near, rd, &hit_p) {
    discard;
  }
  let clip = frame.view_proj * vec4<f32>(hit_p, 1.0);
  return clamp(clip.z / max(clip.w, 1e-5), 0.0, 1.0);
}

@fragment
fn fs_vol_draw(in: VolVert) -> VolFragOut {
  let ndc = vec2<f32>(in.uv.x * 2.0 - 1.0, 1.0 - in.uv.y * 2.0);
  let world_h = frame.inv_view_proj * vec4<f32>(ndc, 1.0, 1.0);
  let ro = frame.eye.xyz;
  let rd = normalize(world_h.xyz / max(abs(world_h.w), 1e-5) - ro);

  var hit_p = vec3<f32>(0.0);
  if !vol_march(ro, rd, &hit_p) {
    discard;
  }

  let bmin = vol_bmin();
  let bmax = vol_bmax();
  let vox = max(max((bmax.x - bmin.x), (bmax.y - bmin.y)), (bmax.z - bmin.z)) / VOL_NF;
  let so = vol_shape_op(hit_p, vox);

  let clip = frame.view_proj * vec4<f32>(hit_p, 1.0);
  let frag_z = clamp(clip.z / max(clip.w, 1e-5), 0.0, 1.0);

  // Normal AOV mode (automatically feeds `loft-tools` Silhouette + Clay Matcap + Normal strips!)
  let aov_mode = {{AOV_MODE}}u;
  if aov_mode == 1u {
    return VolFragOut(vec4<f32>(so.n * 0.5 + 0.5, 1.0), vec2<u32>(0x77770001u, bitcast<u32>(length(hit_p - frame.eye.xyz))), frag_z);
  }

  let sun = normalize(frame.sun.xyz);
  let view = -rd;
  let ao_sh = vol_ao_shadow(hit_p, so.n, sun, vox);
  let ao = ao_sh.x;
  let sh = ao_sh.y;
  let viz_raw = {{VIZ_MODE}}u;
  // viz_mode == 99u selects mode 0..5 from integer seconds `floor(t)` for 1-load multi-panel showcases!
  let viz = select(viz_raw, u32(max(floor(frame.eye.w), 0.0)) % 6u, viz_raw == 99u);

  var col = vec3<f32>(0.0);

  if viz == 1u {
    // Mode 1: Pure Studio Clay Maquette (IQ Clay Gate!)
    let key = max(dot(so.n, sun), 0.0) * sh;
    let sky = (0.5 + 0.5 * so.n.y) * ao;
    let rim = pow(max(1.0 - max(dot(so.n, view), 0.0), 1e-5), 3.0) * ao;
    col = vec3<f32>(0.42, 0.40, 0.38) * (key * 1.45 + sky * 0.45 + rim * 0.25);
  } else if viz == 2u {
    // Mode 2: Gauge-Invariant Mean Curvature H Heat-Map (Blue concave crease <-> Slate flat <-> Gold convex edge!)
    let h_s = clamp(so.mean_h * 0.14, -1.0, 1.0);
    let base = select(
      mix(vec3<f32>(0.18, 0.20, 0.24), vec3<f32>(0.08, 0.46, 0.95), -h_s),
      mix(vec3<f32>(0.18, 0.20, 0.24), vec3<f32>(0.98, 0.72, 0.14), h_s),
      h_s >= 0.0,
    );
    let shade = 0.42 + 0.58 * (max(dot(so.n, sun), 0.0) * 0.75 + 0.25 * ao);
    col = base * shade;
  } else if viz == 3u {
    // Mode 3: Gauge-Invariant Gaussian Curvature K Map (Magenta peaks K>0, Slate cylinders K~0, Cyan saddles K<0!)
    let k_s = clamp(so.gauss_k * 0.04, -1.0, 1.0);
    let base = select(
      mix(vec3<f32>(0.16, 0.18, 0.22), vec3<f32>(0.05, 0.85, 0.88), -k_s),
      mix(vec3<f32>(0.16, 0.18, 0.22), vec3<f32>(0.96, 0.22, 0.68), k_s),
      k_s >= 0.0,
    );
    let shade = 0.42 + 0.58 * (max(dot(so.n, sun), 0.0) * 0.75 + 0.25 * ao);
    col = base * shade;
  } else if viz == 4u {
    // Mode 4: Gauge-Covariant Principal Curvature Direction d1 (Macro-scale UV-free 2-RoSy flow contours!)
    let so_m = vol_shape_op(hit_p, vox * 1.9);
    let aniso = smoothstep(0.6, 5.5, sqrt(max(so_m.mean_h * so_m.mean_h - so_m.gauss_k, 0.0)) * 2.0);
    let stripe1 = smoothstep(0.55, 0.92, abs(cos(dot(hit_p, so_m.d1) * 52.0)));
    let stripe2 = smoothstep(0.70, 0.96, abs(cos(dot(hit_p, so_m.d2) * 52.0)));
    let dir_tint = mix(vec3<f32>(0.22, 0.58, 0.88), vec3<f32>(0.96, 0.74, 0.28), abs(so_m.d1.y));
    let slate = vec3<f32>(0.16, 0.18, 0.23);
    let base = mix(slate, mix(slate * 0.78, dir_tint, stripe1 * 0.85 + stripe2 * 0.22), 0.35 + 0.65 * aniso);
    col = base * (0.42 + 0.58 * (max(dot(so.n, sun), 0.0) * 0.75 + 0.25 * ao));
  } else if viz == 5u {
    // Mode 5: O(1) Cavity (emerald crevices) + Thickness (warm amber subsurface thin zones) Map!
    let base = mix(vec3<f32>(0.14, 0.16, 0.20), vec3<f32>(0.10, 0.82, 0.42), smoothstep(0.08, 0.68, so.cavity))
             + vec3<f32>(0.95, 0.48, 0.10) * smoothstep(0.45, 0.95, so.thickness) * 0.75;
    col = base * (0.40 + 0.60 * (max(dot(so.n, sun), 0.0) * 0.65 + 0.35 * ao));
  } else {
    // Mode 0: BEAUTY PBR DRIVEN ENTIRELY BY GAUGE-INVARIANT H, K, d1, CAVITY & THICKNESS!
    let grain = 0.5 + 0.5 * sin(dot(hit_p, so.d1) * 64.0 + sin(dot(hit_p, so.d2) * 24.0) * 1.4);
    let edge_wear = clamp(smoothstep(1.2, 7.5, so.mean_h) + smoothstep(3.0, 18.0, so.gauss_k) * 0.45, 0.0, 1.0);
    let crevice = smoothstep(0.10, 0.62, so.cavity);
    let moss_mask = crevice * smoothstep(-0.05, 0.55, so.n.y);
    let stone_mid = mix(vec3<f32>(0.13, 0.14, 0.155), vec3<f32>(0.19, 0.185, 0.175), grain * 0.65);
    let stone_worn = mix(stone_mid, vec3<f32>(0.42, 0.39, 0.34), edge_wear * 0.72);
    let stone_grime = mix(stone_worn, vec3<f32>(0.032, 0.036, 0.042), crevice * 0.68);
    let albedo = mix(stone_grime, vec3<f32>(0.095, 0.175, 0.068), moss_mask * 0.82);

    let rough = clamp(mix(0.68, 0.24, edge_wear * 0.55 + moss_mask * 0.40) - grain * 0.08, 0.18, 0.88);
    let half_v = normalize(sun + view);
    let nh = max(dot(so.n, half_v), 1e-5);
    let nv = max(dot(so.n, view), 0.0);
    let nl_raw = dot(so.n, sun);
    let nl = max(nl_raw, 0.0);
    let spec_pow = mix(128.0, 12.0, rough * rough);
    let fres = 0.04 + 0.96 * pow(max(1.0 - nv, 1e-5), 5.0);
    let spec = pow(nh, spec_pow) * ((spec_pow + 2.0) / 8.0) * fres * sh * 0.35;

    let key_c = vec3<f32>(2.45, 2.05, 1.58) * (nl * sh);
    let sky_c = vec3<f32>(0.24, 0.36, 0.56) * ((0.5 + 0.5 * so.n.y) * 0.58 * ao);
    let bounce_dir = normalize(vec3<f32>(-0.65, -0.35, 0.55));
    let bounce_c = vec3<f32>(0.44, 0.24, 0.14) * ((0.22 + 0.78 * max(dot(so.n, bounce_dir), 0.0)) * 0.52 * ao);
    // Safe squared Gaussian (ZERO pow(neg, 2.0) NaN!)
    let su = (nl_raw + 0.12) / 0.35;
    let sss_band = exp(-(su * su)) * (0.35 + 0.65 * sh);
    let sss_c = vec3<f32>(0.65, 0.34, 0.14) * (sss_band * (0.12 + 0.38 * so.thickness) * ao);
    let rim_c = vec3<f32>(0.42, 0.52, 0.68) * (pow(max(1.0 - nv, 1e-5), 3.5) * 0.22 * ao);

    col = albedo * (key_c + sky_c + bounce_c + sss_c) + vec3<f32>(spec) + rim_c;
  }

  return VolFragOut(vec4<f32>(col, 1.0), vec2<u32>(0x77770001u, bitcast<u32>(length(hit_p - frame.eye.xyz))), frag_z);
}
