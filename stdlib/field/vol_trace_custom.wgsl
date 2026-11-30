// Trilinear surface tracing with cubic B-spline shading derivatives.
{{SHADOW_PCF}}

struct VolCell {
  d: f32,
}

@group(1) @binding(0) var<storage, read> VolField: array<VolCell>;
@group(1) @binding(1) var<storage, read> VolBase: array<VolCell>;

const VOL_N: u32 = {{VOL_N}}u;
const VOL_NF: f32 = f32({{VOL_N}});

fn vc_bmin() -> vec3<f32> {
  return vec3<f32>(f32({{BMIN_X}}), f32({{BMIN_Y}}), f32({{BMIN_Z}}));
}

fn vc_bmax() -> vec3<f32> {
  return vec3<f32>(f32({{BMAX_X}}), f32({{BMAX_Y}}), f32({{BMAX_Z}}));
}

fn vc_cell(ix: i32, iy: i32, iz: i32) -> f32 {
  let cx = u32(clamp(ix, 0, i32(VOL_N) - 1));
  let cy = u32(clamp(iy, 0, i32(VOL_N) - 1));
  let cz = u32(clamp(iz, 0, i32(VOL_N) - 1));
  return VolField[cx + cy * VOL_N + cz * VOL_N * VOL_N].d;
}

fn vc_sample(p: vec3<f32>) -> f32 {
  let bmin = vc_bmin();
  let bmax = vc_bmax();
  let uvw = (p - bmin) / max(bmax - bmin, vec3<f32>(1e-5));
  let g = uvw * VOL_NF - vec3<f32>(0.5);
  let i0 = vec3<i32>(floor(g));
  let f = fract(g);

  let x00 = mix(vc_cell(i0.x, i0.y, i0.z), vc_cell(i0.x + 1, i0.y, i0.z), f.x);
  let x10 = mix(vc_cell(i0.x, i0.y + 1, i0.z), vc_cell(i0.x + 1, i0.y + 1, i0.z), f.x);
  let x01 = mix(vc_cell(i0.x, i0.y, i0.z + 1), vc_cell(i0.x + 1, i0.y, i0.z + 1), f.x);
  let x11 = mix(vc_cell(i0.x, i0.y + 1, i0.z + 1), vc_cell(i0.x + 1, i0.y + 1, i0.z + 1), f.x);
  return mix(mix(x00, x10, f.y), mix(x01, x11, f.y), f.z);
}

fn vc_base_cell(ix: i32, iy: i32, iz: i32) -> f32 {
  let cx = u32(clamp(ix, 0, i32(VOL_N) - 1));
  let cy = u32(clamp(iy, 0, i32(VOL_N) - 1));
  let cz = u32(clamp(iz, 0, i32(VOL_N) - 1));
  return VolBase[cx + cy * VOL_N + cz * VOL_N * VOL_N].d;
}

fn vc_sample_base(p: vec3<f32>) -> f32 {
  let bmin = vc_bmin();
  let bmax = vc_bmax();
  let uvw = (p - bmin) / max(bmax - bmin, vec3<f32>(1e-5));
  let g = uvw * VOL_NF - vec3<f32>(0.5);
  let i0 = vec3<i32>(floor(g));
  let f = fract(g);
  let x00 = mix(vc_base_cell(i0.x, i0.y, i0.z), vc_base_cell(i0.x + 1, i0.y, i0.z), f.x);
  let x10 = mix(vc_base_cell(i0.x, i0.y + 1, i0.z), vc_base_cell(i0.x + 1, i0.y + 1, i0.z), f.x);
  let x01 = mix(vc_base_cell(i0.x, i0.y, i0.z + 1), vc_base_cell(i0.x + 1, i0.y, i0.z + 1), f.x);
  let x11 = mix(vc_base_cell(i0.x, i0.y + 1, i0.z + 1), vc_base_cell(i0.x + 1, i0.y + 1, i0.z + 1), f.x);
  return mix(mix(x00, x10, f.y), mix(x01, x11, f.y), f.z);
}

struct ShapeOp {
  n: vec3<f32>,
  d1: vec3<f32>,
  d2: vec3<f32>,
  mean_h: f32,
  gauss_k: f32,
  cavity: f32,
  thickness: f32,
}

struct VcSplineWeights {
  w: vec4<f32>,
  dw: vec4<f32>,
  d2w: vec4<f32>,
}

fn vc_bspline_weights(t: f32) -> VcSplineWeights {
  let u = 1.0 - t;
  let t2 = t * t;
  let u2 = u * u;
  return VcSplineWeights(
    vec4<f32>(u2 * u, 4.0 + t2 * (3.0 * t - 6.0), 4.0 + u2 * (3.0 * u - 6.0), t2 * t) / 6.0,
    vec4<f32>(-u2, t * (3.0 * t - 4.0), u * (4.0 - 3.0 * u), t2) * 0.5,
    vec4<f32>(u, 3.0 * t - 2.0, 3.0 * u - 2.0, t),
  );
}

struct VcSplineSample {
  d: f32,
  grad: vec3<f32>,
  h_diag: vec3<f32>,
  h_mixed: vec3<f32>, // xy, xz, yz
}

fn vc_sample_bspline(p: vec3<f32>) -> VcSplineSample {
  let inv_dx = VOL_NF / max(vc_bmax() - vc_bmin(), vec3<f32>(1e-5));
  let g = (p - vc_bmin()) * inv_dx - vec3<f32>(0.5);
  let base = vec3<i32>(floor(g)) - vec3<i32>(1);
  let f = fract(g);
  let bx = vc_bspline_weights(f.x);
  let by = vc_bspline_weights(f.y);
  let bz = vc_bspline_weights(f.z);

  var d = 0.0;
  var grad = vec3<f32>(0.0);
  var h_diag = vec3<f32>(0.0);
  var h_mixed = vec3<f32>(0.0);
  // Each of the 64 storage taps contributes to the value and all derivatives.
  // Contract x first so the four taps in each row are reused 10 ways.
  for (var iz = 0; iz < 4; iz++) {
    for (var iy = 0; iy < 4; iy++) {
      let y = base.y + iy;
      let z = base.z + iz;
      let row = vec4<f32>(
        vc_cell(base.x, y, z), vc_cell(base.x + 1, y, z),
        vc_cell(base.x + 2, y, z), vc_cell(base.x + 3, y, z),
      );
      let fx = dot(row, bx.w);
      let dx = dot(row, bx.dw);
      let dxx = dot(row, bx.d2w);
      let wy = by.w[iy];
      let wz = bz.w[iz];
      let dy = by.dw[iy];
      let dz = bz.dw[iz];
      let wyz = wy * wz;
      d += fx * wyz;
      grad += vec3<f32>(dx * wyz, fx * dy * wz, fx * wy * dz);
      h_diag += vec3<f32>(dxx * wyz, fx * by.d2w[iy] * wz, fx * wy * bz.d2w[iz]);
      h_mixed += vec3<f32>(dx * dy * wz, dx * wy * dz, fx * dy * dz);
    }
  }
  return VcSplineSample(d, grad * inv_dx, h_diag * inv_dx * inv_dx, h_mixed * inv_dx.xxy * inv_dx.yzz);
}

fn vc_shape_op(p: vec3<f32>, vox: f32) -> ShapeOp {
  let sample = vc_sample_bspline(p);
  let grad = sample.grad;
  let gl = max(length(grad), 1e-5);
  let n = select(vec3<f32>(0.0, 1.0, 0.0), grad / gl, gl > 1e-5);
  let hxx = sample.h_diag.x;
  let hyy = sample.h_diag.y;
  let hzz = sample.h_diag.z;
  let hxy = sample.h_mixed.x;
  let hxz = sample.h_mixed.y;
  let hyz = sample.h_mixed.z;

  let ref_a = select(vec3<f32>(0.0, 1.0, 0.0), vec3<f32>(1.0, 0.0, 0.0), abs(n.y) > 0.85);
  let e1 = normalize(cross(ref_a, n));
  let e2 = cross(n, e1);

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

  let mean_h = 0.5 * (s11 + s22);
  let diff = 0.5 * (s11 - s22);
  let disc = sqrt(diff * diff + s12 * s12);
  let k1 = mean_h + disc;
  let k2 = mean_h - disc;
  let gauss_k = k1 * k2;
  var theta = 0.0;
  if disc > 1e-8 {
    theta = 0.5 * atan2(s12, diff);
  }
  let ct = cos(theta);
  let st = sin(theta);
  let d1 = normalize(e1 * ct + e2 * st);
  let d2 = normalize(-e1 * st + e2 * ct);

  let r_c1 = vox * 2.5;
  let r_c2 = vox * 6.5;
  let cav1 = clamp((r_c1 - vc_sample(p + n * r_c1)) / r_c1, 0.0, 1.0);
  let cav2 = clamp((r_c2 - vc_sample(p + n * r_c2)) / r_c2, 0.0, 1.0);
  let cavity = clamp(cav1 * 0.58 + cav2 * 0.42, 0.0, 1.0);

  let r_th = vox * 6.0;
  let d_in = vc_sample(p - n * r_th);
  let thickness = clamp(1.0 + d_in / max(r_th, 1e-4), 0.0, 1.0);

  return ShapeOp(n, d1, d2, mean_h, gauss_k, cavity, thickness);
}

fn vc_ray_aabb(ro: vec3<f32>, rd: vec3<f32>, bmin: vec3<f32>, bmax: vec3<f32>) -> vec2<f32> {
  let inv = vec3<f32>(1.0) / select(rd, vec3<f32>(1e-6), abs(rd) < vec3<f32>(1e-6));
  let t0 = (bmin - ro) * inv;
  let t1 = (bmax - ro) * inv;
  let tmin = min(t0, t1);
  let tmax = max(t0, t1);
  return vec2<f32>(max(max(tmin.x, tmin.y), max(tmin.z, 0.0)), min(min(tmax.x, tmax.y), tmax.z));
}

fn vc_ao_shadow(p: vec3<f32>, n: vec3<f32>, sun: vec3<f32>, vox: f32) -> vec2<f32> {
  var occ = 0.0;
  var w = 1.0;
  var w_sum = 0.0;
  var taps = array<f32, 5>(vox * 1.4, vox * 3.0, vox * 6.0, vox * 11.0, vox * 18.0);
  for (var i = 0; i < 5; i++) {
    let h = taps[i];
    let d = vc_sample(p + n * h);
    occ += clamp((h - d) / max(h, 1e-5), 0.0, 1.0) * w;
    w_sum += w;
    w *= 0.72;
  }
  let ao = clamp(1.0 - 0.85 * (occ / max(w_sum, 1e-4)), 0.14, 1.0);

  var sh = 1.0;
  var t_s = vox * 1.8;
  var ph = 1e10;
  let bmin = vc_bmin();
  let bmax = vc_bmax();
  for (var i = 0; i < 20; i++) {
    let q = p + n * (vox * 1.35) + sun * t_s;
    if any(q < bmin) || any(q > bmax) {
      break;
    }
    let d = vc_sample(q);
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

fn vc_shadow_map_pcf(p: vec3<f32>, n: vec3<f32>, sun: vec3<f32>, vox: f32, px: vec2<f32>) -> f32 {
  return vol_shadow_map_pcf(p, n, sun, vox, px, f32({{SHADOW_SOFT}}));
}

fn vc_march(ro: vec3<f32>, rd: vec3<f32>, hit_p_out: ptr<function, vec3<f32>>) -> bool {
  let bmin = vc_bmin();
  let bmax = vc_bmax();
  let pad = (bmax - bmin) * 0.008;
  let span = vc_ray_aabb(ro, rd, bmin + pad, bmax - pad);
  if span.y <= span.x {
    return false;
  }
  let vox = max(max((bmax.x - bmin.x), (bmax.y - bmin.y)), (bmax.z - bmin.z)) / VOL_NF;
  var t = span.x;
  var t_prev = t;
  for (var i = 0; i < 128; i++) {
    let p = ro + rd * t;
    let d = vc_sample(p);
    if d < 0.0010 {
      var lo = t_prev;
      var hi = t;
      for (var b = 0; b < 4; b++) {
        let mid = 0.5 * (lo + hi);
        if vc_sample(ro + rd * mid) < 0.0 {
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

struct VolCustomVert {
  @builtin(position) clip: vec4<f32>,
  @location(0) uv: vec2<f32>,
}

struct VolCustomFragOut {
  @location(0) color: vec4<f32>,
  @location(1) vis: vec2<u32>,
  @builtin(frag_depth) depth: f32,
}

@vertex
fn vs_vol_custom(@builtin(vertex_index) vid: u32) -> VolCustomVert {
  var pos = array<vec2<f32>, 3>(
    vec2<f32>(-1.0, -1.0),
    vec2<f32>(3.0, -1.0),
    vec2<f32>(-1.0, 3.0),
  );
  let p = pos[vid];
  return VolCustomVert(vec4<f32>(p, 0.0, 1.0), vec2<f32>(p.x * 0.5 + 0.5, 0.5 - p.y * 0.5));
}

@fragment
fn fs_vol_custom(in: VolCustomVert) -> VolCustomFragOut {
  let ndc = vec2<f32>(in.uv.x * 2.0 - 1.0, 1.0 - in.uv.y * 2.0);
  let world_h = frame.inv_view_proj * vec4<f32>(ndc, 1.0, 1.0);
  let ro = frame.eye.xyz;
  let rd = normalize(world_h.xyz / max(abs(world_h.w), 1e-5) - ro);

  var hit_p = vec3<f32>(0.0);
  if !vc_march(ro, rd, &hit_p) {
    discard;
  }

  let bmin = vc_bmin();
  let bmax = vc_bmax();
  let vox = max(max((bmax.x - bmin.x), (bmax.y - bmin.y)), (bmax.z - bmin.z)) / VOL_NF;
  let so = vc_shape_op(hit_p, vox);

  let clip = frame.view_proj * vec4<f32>(hit_p, 1.0);
  let frag_z = clamp(clip.z / max(clip.w, 1e-5), 0.0, 1.0);

  let aov_mode = {{AOV_MODE}}u;
  if aov_mode == 1u {
    return VolCustomFragOut(vec4<f32>(so.n * 0.5 + 0.5, 1.0), vec2<u32>(0x77770001u, bitcast<u32>(length(hit_p - frame.eye.xyz))), frag_z);
  }

  let sun = normalize(frame.sun.xyz);
  let view_raw = -rd;
  // Horizon-clamp view vector on grazing creases so custom shaders never collapse to black
  let view = normalize(view_raw + so.n * max(0.06 - dot(so.n, view_raw), 0.0));
  let ao_sh_vol = vc_ao_shadow(hit_p, so.n, sun, vox);
  let sh_map = vc_shadow_map_pcf(hit_p, so.n, sun, vox, in.clip.xy);
  let ao = ao_sh_vol.x;
  let sh = min(ao_sh_vol.y, sh_map);

  let viz_raw = {{VIZ_MODE}}u;
  let viz = select(viz_raw, u32(max(floor(frame.eye.w), 0.0)) % 6u, viz_raw == 99u);

  var col = vec3<f32>(0.0);
  if viz == 1u {
    let key = max(dot(so.n, sun), 0.0) * sh;
    let sky = (0.5 + 0.5 * so.n.y) * ao;
    let rim = pow(max(1.0 - max(dot(so.n, view), 0.0), 1e-5), 3.0) * ao;
    col = vec3<f32>(0.42, 0.40, 0.38) * (key * 1.45 + sky * 0.45 + rim * 0.25);
  } else if viz == 2u {
    let h_s = clamp(so.mean_h * 0.14, -1.0, 1.0);
    let base = select(
      mix(vec3<f32>(0.18, 0.20, 0.24), vec3<f32>(0.08, 0.46, 0.95), -h_s),
      mix(vec3<f32>(0.18, 0.20, 0.24), vec3<f32>(0.98, 0.72, 0.14), h_s),
      h_s >= 0.0,
    );
    col = base * (0.42 + 0.58 * (max(dot(so.n, sun), 0.0) * 0.75 + 0.25 * ao));
  } else if viz == 3u {
    let k_s = clamp(so.gauss_k * 0.04, -1.0, 1.0);
    let base = select(
      mix(vec3<f32>(0.16, 0.18, 0.22), vec3<f32>(0.05, 0.85, 0.88), -k_s),
      mix(vec3<f32>(0.16, 0.18, 0.22), vec3<f32>(0.96, 0.22, 0.68), k_s),
      k_s >= 0.0,
    );
    col = base * (0.42 + 0.58 * (max(dot(so.n, sun), 0.0) * 0.75 + 0.25 * ao));
  } else if viz == 4u {
    let aniso = smoothstep(0.6, 5.5, sqrt(max(so.mean_h * so.mean_h - so.gauss_k, 0.0)) * 2.0);
    let c1 = cos(dot(hit_p, so.d1) * 52.0);
    let c2 = cos(dot(hit_p, so.d2) * 52.0);
    let stripe1 = smoothstep(0.32, 0.86, c1 * c1);
    let stripe2 = smoothstep(0.50, 0.92, c2 * c2);
    let dir_tint = mix(vec3<f32>(0.22, 0.58, 0.88), vec3<f32>(0.96, 0.74, 0.28), abs(so.d1.y));
    let slate = vec3<f32>(0.16, 0.18, 0.23);
    let base = mix(slate, mix(slate * 0.78, dir_tint, stripe1 * 0.85 + stripe2 * 0.22), 0.35 + 0.65 * aniso);
    col = base * (0.42 + 0.58 * (max(dot(so.n, sun), 0.0) * 0.75 + 0.25 * ao));
  } else if viz == 5u {
    let base = mix(vec3<f32>(0.14, 0.16, 0.20), vec3<f32>(0.10, 0.82, 0.42), smoothstep(0.08, 0.68, so.cavity))
             + vec3<f32>(0.95, 0.48, 0.10) * smoothstep(0.45, 0.95, so.thickness) * 0.75;
    col = base * (0.40 + 0.60 * (max(dot(so.n, sun), 0.0) * 0.65 + 0.35 * ao));
  } else if viz == 6u {
    // Residual Delta Heatmap: amber = added clay (d_base > 0), cyan = carved away (d_base < 0), slate = untouched!
    // Subtract the sampled hit error so identical bakes stay neutral.
    let residual = vc_sample_base(hit_p) - vc_sample(hit_p);
    let delta = clamp(residual / max(vox * 4.5, 1e-4), -1.0, 1.0);
    let neutral = vec3<f32>(0.34, 0.33, 0.32);
    let base = select(
      mix(neutral, vec3<f32>(0.10, 0.76, 0.96), smoothstep(0.06, 1.0, -delta)),
      mix(neutral, vec3<f32>(0.98, 0.58, 0.12), smoothstep(0.06, 1.0, delta)),
      delta >= 0.0,
    );
    let key = max(dot(so.n, sun), 0.0) * sh;
    let sky = (0.5 + 0.5 * so.n.y) * ao;
    col = base * (key * 1.15 + sky * 0.42 + 0.14);
  } else {
    let geom = vec4<f32>(so.mean_h, so.gauss_k, so.cavity, so.thickness);
    col = {{SHADE_FN}}(hit_p, so.n, view, sun, geom, so.d1, {{SHADE_INPUT}});
  }

  return VolCustomFragOut(vec4<f32>(max(col, vec3<f32>(0.0)), 1.0), vec2<u32>(0x77770001u, bitcast<u32>(length(hit_p - frame.eye.xyz))), frag_z);
}
