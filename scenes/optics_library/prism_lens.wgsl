// SPDX-License-Identifier: Apache-2.0
// Traced dispersive SDF crystal lens (SCHOTT N-BK7 Sellmeier), 60-deg N-SF11 flint prism
// (Cauchy + stratified single-wavelength spectral transport + TIR), and chamfered emerald
// crystal block (Beer-Lambert absorption + TIR bevel) exercising `stdlib/materials/glass.wgsl`.
//@import "../../stdlib/materials/glass.wgsl" as glass

override SAMPLES: u32 = 16u;
override DISPERSION_ON: u32 = 1u;
override MAX_BOUNCES: u32 = 8u;

@group(3) @binding(0) var BeautyOut: texture_storage_2d<rgba16float, write>;
@group(3) @binding(1) var GuideOut: texture_storage_2d<rgba16float, write>;
@group(3) @binding(2) var SrcImg: texture_2d<f32>;

const PL_ID_NONE: u32 = 0u;
const PL_ID_FLOOR: u32 = 1u;
const PL_ID_LENS: u32 = 2u;
const PL_ID_PRISM: u32 = 3u;
const PL_ID_EMERALD: u32 = 4u;

fn pl_hash(u_in: u32) -> f32 {
  var x = u_in;
  x ^= x >> 16u;
  x *= 0x7feb352du;
  x ^= x >> 15u;
  x *= 0x846ca68bu;
  x ^= x >> 16u;
  return f32(x >> 8u) * (1.0 / 16777216.0);
}

fn pl_sd_biconvex_lens(p: vec3f) -> f32 {
  let q = p - vec3f(-1.25, 0.72, 0.0);
  let r_sph = 0.85;
  let off = 0.62;
  let s1 = length(q - vec3f(0.0, 0.0, off)) - r_sph;
  let s2 = length(q + vec3f(0.0, 0.0, off)) - r_sph;
  let rim = length(q.xy) - 0.56;
  return max(max(s1, s2), rim);
}

fn pl_sd_tri_prism(p: vec3f) -> f32 {
  // 60-degree equilateral prism rotated slightly to produce a strong Cauchy dispersion fan.
  let c = cos(0.045);
  let s = sin(0.045);
  let d = p - vec3f(0.0, 0.68, 0.0);
  let q = vec3f(c * d.x + s * d.z, d.y, -s * d.x + c * d.z);
  let h = vec2f(0.56, 0.60);
  let k = abs(q);
  let tri = max(k.x * 0.8660254 + q.z * 0.5, -q.z) - h.x * 0.5;
  let prism = max(tri, k.y - h.y);
  return prism - 0.015;
}

fn pl_sd_chamfer_block(p: vec3f) -> f32 {
  let c = cos(-0.42);
  let s = sin(-0.42);
  let d = p - vec3f(1.25, 0.66, 0.05);
  let q = vec3f(c * d.x + s * d.z, d.y, -s * d.x + c * d.z);
  let b = vec3f(0.42, 0.52, 0.34);
  let a = abs(q) - b;
  let box_d = length(max(a, vec3f(0.0))) + min(max(a.x, max(a.y, a.z)), 0.0);
  // 45-degree octahedral bevel cut exposing bright TIR chamfers.
  let bevel = (abs(q.x) + abs(q.y) + abs(q.z) - 1.06) * 0.57735027;
  return max(box_d, bevel);
}

fn pl_map_glass(p: vec3f) -> vec2f {
  var d = pl_sd_biconvex_lens(p);
  var id = f32(PL_ID_LENS);
  let dp = pl_sd_tri_prism(p);
  if dp < d {
    d = dp;
    id = f32(PL_ID_PRISM);
  }
  let de = pl_sd_chamfer_block(p);
  if de < d {
    d = de;
    id = f32(PL_ID_EMERALD);
  }
  return vec2f(d, id);
}

fn pl_map_all(p: vec3f) -> vec2f {
  var best = pl_map_glass(p);
  let df = p.y;
  if df < best.x {
    best = vec2f(df, f32(PL_ID_FLOOR));
  }
  return best;
}

fn pl_normal_glass(p: vec3f, id: u32) -> vec3f {
  let e = 0.0006;
  var dx = 0.0;
  var dy = 0.0;
  var dz = 0.0;
  if id == PL_ID_LENS {
    dx = pl_sd_biconvex_lens(p + vec3f(e, 0.0, 0.0)) - pl_sd_biconvex_lens(p - vec3f(e, 0.0, 0.0));
    dy = pl_sd_biconvex_lens(p + vec3f(0.0, e, 0.0)) - pl_sd_biconvex_lens(p - vec3f(0.0, e, 0.0));
    dz = pl_sd_biconvex_lens(p + vec3f(0.0, 0.0, e)) - pl_sd_biconvex_lens(p - vec3f(0.0, 0.0, e));
  } else if id == PL_ID_PRISM {
    dx = pl_sd_tri_prism(p + vec3f(e, 0.0, 0.0)) - pl_sd_tri_prism(p - vec3f(e, 0.0, 0.0));
    dy = pl_sd_tri_prism(p + vec3f(0.0, e, 0.0)) - pl_sd_tri_prism(p - vec3f(0.0, e, 0.0));
    dz = pl_sd_tri_prism(p + vec3f(0.0, 0.0, e)) - pl_sd_tri_prism(p - vec3f(0.0, 0.0, e));
  } else {
    dx = pl_sd_chamfer_block(p + vec3f(e, 0.0, 0.0)) - pl_sd_chamfer_block(p - vec3f(e, 0.0, 0.0));
    dy = pl_sd_chamfer_block(p + vec3f(0.0, e, 0.0)) - pl_sd_chamfer_block(p - vec3f(0.0, e, 0.0));
    dz = pl_sd_chamfer_block(p + vec3f(0.0, 0.0, e)) - pl_sd_chamfer_block(p - vec3f(0.0, 0.0, e));
  }
  return normalize(vec3f(dx, dy, dz));
}

fn pl_ior_for(id: u32, lambda_nm: f32) -> f32 {
  let lam = select(587.5618, lambda_nm, DISPERSION_ON != 0u);
  if id == PL_ID_LENS {
    // SCHOTT N-BK7 three-term Sellmeier (C3 = 103.560653 um^2).
    let nbk7 = GlassSellmeierCoeffs(
      vec3f(1.03961212, 0.231792344, 1.01046945), 0.0,
      vec3f(0.00600069867, 0.0200179144, 103.560653), 0.0,
    );
    let r = glass::glass_sellmeier_ior(nbk7, lam);
    return select(1.5168, r.ior, r.valid != 0u);
  }
  if id == PL_ID_PRISM {
    // SCHOTT N-SF11 flint glass (high dispersion: nd = 1.7847, V_d = 25.76).
    let vd = select(0.0, 25.76, DISPERSION_ON != 0u);
    return glass::glass_cauchy_ior(1.7847, vd, lam);
  }
  // Thick emerald crystal (nd = 1.58, V_d = 52.0).
  let vd = select(0.0, 52.0, DISPERSION_ON != 0u);
  return glass::glass_cauchy_ior(1.58, vd, lam);
}

fn pl_sigma_for(id: u32) -> vec3f {
  if id == PL_ID_LENS {
    return glass::glass_sigma_from_color(vec3f(0.97, 0.99, 0.985), 0.40);
  }
  if id == PL_ID_PRISM {
    return glass::glass_sigma_from_color(vec3f(0.95, 0.97, 0.96), 0.40);
  }
  // Rich emerald volumetric absorption (clear thickness-dependent saturation).
  return glass::glass_sigma_from_color(vec3f(0.18, 0.925, 0.52), 0.32);
}

fn pl_env_radiance(rd: vec3f) -> vec3f {
  // Angular optical bench. Two off-axis white slits straddle the
  // minimum-deviation direction (about 66 degrees for the d line).
  let phi = atan2(abs(rd.x),-rd.z);
  let h = rd.y;
  let slit = exp(-abs(phi-1.165)*104.);
  let ribbon = exp(-abs(h-.12)*62.)+0.24*exp(-abs(h-.16)*145.);
  let fin = exp(-abs(phi-.363)*115.)+.32*exp(-abs(phi-.405)*174.);
  let soft = exp(-abs(phi-2.34)*5.)*smoothstep(-.65,.7,h);
  let bench = vec3f(.006,.011,.021)+vec3f(.014,.044,.085)*exp(-abs(h-.15)*5.);
  return bench + vec3f(3.8)*slit + vec3f(.43,.85,1.15)*ribbon +
    vec3f(.42,.23,.12)*fin + vec3f(2.,2.3,3.)*soft + vec3f(.48,.69,.75)*exp(-abs(phi-.72)*6.) + vec3f(2.8)*smoothstep(.68,.73,h);
}

fn pl_make_basis(n: vec3f) -> mat3x3f {
  let up = select(vec3f(0.0, 1.0, 0.0), vec3f(1.0, 0.0, 0.0), abs(n.y) > 0.9);
  let t = normalize(cross(up, n));
  let b = normalize(cross(n, t));
  return mat3x3f(t, b, n);
}

fn pl_trace_wavelength(
  ro_in: vec3f,
  rd_in: vec3f,
  lambda_nm: f32,
  seed: u32,
  out_primary_t: ptr<function, f32>,
  out_primary_n: ptr<function, vec3f>
) -> vec3f {
  var ro = ro_in;
  var rd = rd_in;
  var throughput = vec3f(1.0);
  var inside_id = PL_ID_NONE;
  var first_recorded = false;

  for (var bounce: u32 = 0u; bounce < MAX_BOUNCES; bounce = bounce + 1u) {
    var t = 0.0;
    var hit_id = PL_ID_NONE;
    let sign_s = select(1.0, -1.0, inside_id != PL_ID_NONE);

    for (var step: u32 = 0u; step < 112u; step = step + 1u) {
      let p = ro + rd * t;
      var h = vec2f(100.0, 0.0);
      if inside_id != PL_ID_NONE {
        let dg = pl_map_glass(p);
        h = vec2f(dg.x * sign_s, dg.y);
      } else {
        h = pl_map_all(p);
      }
      if h.x < 0.00012 {
        hit_id = u32(h.y + 0.5);
        break;
      }
      t += h.x;
      if t > 24.0 {
        break;
      }
    }

    // The long table meets the horizon analytically, even on shallow rays.
    if hit_id == PL_ID_NONE && inside_id == PL_ID_NONE && rd.y < -.0001 {
      hit_id = PL_ID_FLOOR;
      t = -ro.y/rd.y;
    }
    if !first_recorded {
      first_recorded = true;
      if hit_id != PL_ID_NONE {
        *out_primary_t = t;
        if hit_id == PL_ID_FLOOR {
          *out_primary_n = vec3f(0.0, 1.0, 0.0);
        } else {
          *out_primary_n = pl_normal_glass(ro + rd * t, hit_id);
        }
      }
    }

    if inside_id != PL_ID_NONE {
      // Beer-Lambert volumetric attenuation over actual segment length inside medium.
      throughput = throughput * glass::glass_beer_lambert(pl_sigma_for(inside_id), t);
    }

    if hit_id == PL_ID_NONE {
      if inside_id != PL_ID_NONE {return vec3f(0.);}
      return throughput * pl_env_radiance(rd);
    }
    if hit_id == PL_ID_FLOOR {
      // Polished black table. Continue the reflected ray through the actual solids.
      ro = ro + rd*t + vec3f(0.,.002,0.);
      // Restore grazing reflection at the horizon instead of a black cutoff.
      throughput *= .17 + .83*pow(clamp(1.0+rd.y,0.,1.),24.);
      rd.y = -rd.y;
      continue;
    }

    let p = ro + rd * t;
    let n_out = pl_normal_glass(p, hit_id);
    let entering = inside_id == PL_ID_NONE;
    let n_face = select(-n_out, n_out, entering);
    let wo_world = -rd;
    let basis = pl_make_basis(n_face);
    let wo_local = transpose(basis) * wo_world;
    if !(wo_local.z > 1e-5) {
      return vec3f(0.0);
    }

    let ior_glass = pl_ior_for(hit_id, lambda_nm);
    let eta_o = select(ior_glass, 1.0, entering);
    let eta_i = select(1.0, ior_glass, entering);
    // Smooth crystal faces on lens/prism, subtle micro-roughness on emerald.
    let alpha_xy = select(vec2f(0.0002), vec2f(0.003), hit_id == PL_ID_EMERALD);

    let xi = vec3f(
      pl_hash(seed ^ (bounce * 1973u + 17u)),
      pl_hash(seed ^ (bounce * 3911u + 53u)),
      pl_hash(seed ^ (bounce * 7919u + 97u)),
    );
    let smp = glass::sample_glass_bsdf(
      wo_local, eta_o, eta_i, alpha_xy, GLASS_TRANSPORT_RADIANCE, xi
    );
    if smp.event == GLASS_EVENT_NULL || !(smp.weight > 0.0) {
      return vec3f(0.0);
    }

    throughput = throughput * smp.weight;
    let wi_world = normalize(basis * smp.wi);
    let transmitted = smp.event == GLASS_EVENT_DELTA_TRANSMIT || smp.event == GLASS_EVENT_ROUGH_TRANSMIT;
    if transmitted {
      inside_id = select(PL_ID_NONE, hit_id, entering);
      ro = p - n_face * 0.0007;
    } else {
      ro = p + n_face * 0.0007;
    }
    rd = wi_world;
  }
  return vec3f(0.0);
}

@compute @workgroup_size(8, 8)
fn render_prism_lens(@builtin(global_invocation_id) gid: vec3u) {
  let dims = textureDimensions(BeautyOut);
  if gid.x >= dims.x || gid.y >= dims.y {
    return;
  }
  let px = vec2i(gid.xy);
  let uv = (vec2f(gid.xy) + vec2f(0.5)) / max(vec2f(dims), vec2f(1.0));
  let aspect = f32(dims.x) / max(f32(dims.y), 1.0);
  let ndc = vec2f((uv.x * 2.0 - 1.0) * aspect, 1.0 - uv.y * 2.0);

  let eye = vec3f(0.0, 1.31, 4.15);
  let look_at = vec3f(0.0, 0.66, 0.0);
  let fwd = normalize(look_at - eye);
  let right = normalize(cross(fwd, vec3f(0.0, 1.0, 0.0)));
  let up = cross(right, fwd);
  let rd = normalize(fwd * 3.58 + right * ndc.x + up * ndc.y);

  let n_samp = max(SAMPLES, 1u);
  var accum = vec3f(0.0);
  var primary_t = 0.0;
  var primary_n = vec3f(0.0, 0.0, 1.0);

  for (var s: u32 = 0u; s < n_samp; s = s + 1u) {
    let seed = s * 83492791u + 13u;
    let u_lam = (f32(s) + 0.5) / f32(n_samp);
    let lam = glass::glass_hero_wavelength_nm(u_lam);
    var pt = 0.0;
    var pn = vec3f(0.0, 0.0, 1.0);
    let rad = pl_trace_wavelength(eye, rd, lam, seed, &pt, &pn);
    if s == 0u {
      primary_t = pt;
      primary_n = pn;
    }
    // RGB illumination and absorption are three spectral anchors.
    // Interpolate at the persistent path wavelength, then reconstruct once.
    let power = mix(mix(rad.b,rad.g,smoothstep(450.,532.,lam)),rad.r,smoothstep(532.,650.,lam));
    accum += glass::glass_spectral_weight_ee(lam)*power;
  }

  let linear_rgb = max(accum / f32(n_samp), vec3f(0.0));
  textureStore(BeautyOut, px, vec4f(min(linear_rgb, vec3f(65000.0)), 1.0));
  textureStore(GuideOut, px, vec4f(primary_n, primary_t*dot(rd,fwd)));
}

@vertex
fn vs_quad(@builtin(vertex_index) i: u32) -> @builtin(position) vec4f {
  let uv = vec2f(f32((i << 1u) & 2u), f32(i & 2u));
  return vec4f(uv * 2.0 - 1.0, 0.0, 1.0);
}

@fragment
fn fs_present(@builtin(position) pos: vec4f) -> @location(0) vec4f {
  let dims = vec2i(textureDimensions(SrcImg));
  let px = clamp(vec2i(pos.xy), vec2i(0), max(dims - vec2i(1), vec2i(0)));
  let c = max(textureLoad(SrcImg, px, 0).rgb, vec3f(0.0));
  // Filmic ACES-like shoulder + sRGB display encoding for lossless visual inspection.
  let mapped = clamp((c * (2.51 * c + 0.03)) / max(c * (2.43 * c + 0.59) + 0.14, vec3f(1e-5)), vec3f(0.0), vec3f(1.0));
  return vec4f(mapped, 1.0);
}
