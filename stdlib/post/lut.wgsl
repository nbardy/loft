// SPDX-License-Identifier: Apache-2.0
// Unified Look Table Primitive — Mode 0 (Measured .cube 3D LUT, 4-tap Sakamoto tetrahedral)
// and Mode 1 (Continuous OKLab GLUT, CVC-Color/glut extended to perceptual OKLab).
// Strictly 0 LOC in crates/, WGSL/Metal/WebGPU safe (zero pow(neg) or log2(<=0) NaNs).

struct Lut3dHeader {
  size: u32,         // N per cube axis (e.g. 33 or 65; < 2 bypasses)
  shaper_kind: u32,  // 0=linear, 1=ACEScct, 2=DaVinci Intermediate, 3=Cineon Log, 4=AgX Log2
  gamut_in: u32,     // 0=Rec.709/sRGB, 1=AP1(D60), 2=DaVinci Wide Gamut(D65)
  out_encoding: u32, // 0=linear in gamut_in, 1=same shaper as input, 2=display sRGB
  dom_min: vec4f,    // .xyz shaper domain min
  dom_max: vec4f,    // .xyz shaper domain max
  params: vec4f,     // (mix, exposure_ev, reserved, reserved)
}

struct Lut3dNode {
  rg: u32, // pack2x16float(r, g) — Adobe .cube red-fastest: idx = x + N*(y + N*z)
  ba: u32, // pack2x16float(b, a)
}

struct GlutMeta {
  cfg: vec4f, // (bitcast<f32>(count), bitcast<f32>(mode: 0=OKLab,1=RGB), bg_logit, global_mix)
  g0: vec4f,  // global affine row 0: (G00, G01, G02, g.x)
  g1: vec4f,  // global affine row 1: (G10, G11, G12, g.y)
  g2: vec4f,  // global affine row 2: (G20, G21, G22, g.z)
}

// 96 B/prim (6 x vec4f). Pre-folded lower-triangular R_hat = sqrt(log2(e)/2) * L^{-1}.
struct GlutPrim {
  mu_op: vec4f, // (mu.x, mu.y, mu.z, log2_opacity <= 0)
  p0: vec4f,    // (r00, r10, r11, r20)
  p1: vec4f,    // (r21, r22, reserved, bitcast<f32>(role_bits))
  m0: vec4f,    // residual affine row 0: (D00, D01, D02, b_tilde.x)
  m1: vec4f,    // residual affine row 1: (D10, D11, D12, b_tilde.y)
  m2: vec4f,    // residual affine row 2: (D20, D21, D22, b_tilde.z)
}

// Standalone pass bindings (matched by name in Loft; distinct slots avoid module collisions).
// fs_lut3d activates bindings (0, 1, 2); fs_glut activates bindings (0, 3, 4).
@group(1) @binding(0) var SrcTex: texture_2d<f32>;
@group(1) @binding(1) var<storage, read> Lut3dHeaderBuf: array<Lut3dHeader>;
@group(1) @binding(2) var<storage, read> Lut3dNodes: array<Lut3dNode>;
@group(1) @binding(3) var<storage, read> GlutMetaBuf: array<GlutMeta>;
@group(1) @binding(4) var<storage, read> GlutPrims: array<GlutPrim>;

// ---- Exact D65 OKLab (Ottosson 2020) — WGSL column-major constructors ----

const OKLAB_FROM_SRGB = mat3x3f(
  vec3f(0.4122214708, 0.2119034982, 0.0883024619),
  vec3f(0.5363325363, 0.6806995451, 0.2817188376),
  vec3f(0.0514459929, 0.1073969566, 0.6299787005),
);

const OKLAB_FROM_LMS = mat3x3f(
  vec3f(0.2104542553, 1.9779984951, 0.0259040371),
  vec3f(0.7936177850, -2.4285922050, 0.7827717662),
  vec3f(-0.0040720468, 0.4505937099, -0.8086757660),
);

const LMS_FROM_OKLAB = mat3x3f(
  vec3f(1.0, 1.0, 1.0),
  vec3f(0.3963377774, -0.1055613458, -0.0894841775),
  vec3f(0.2158037573, -0.0638541728, -1.2914855480),
);

const SRGB_FROM_OKLAB_LMS = mat3x3f(
  vec3f(4.0767416621, -1.2684380046, -0.0041960863),
  vec3f(-3.3077115913, 2.6097574011, -0.7034186147),
  vec3f(0.2309699292, -0.3413193965, 1.7076147010),
);

fn lut_cbrt_signed(v: vec3f) -> vec3f {
  let a = abs(v);
  let p = pow(max(a, vec3f(1e-30)), vec3f(1.0 / 3.0));
  return select(vec3f(0.0), sign(v) * p, a > vec3f(0.0));
}

fn oklab_from_linear_srgb(c: vec3f) -> vec3f {
  return OKLAB_FROM_LMS * lut_cbrt_signed(OKLAB_FROM_SRGB * c);
}

fn linear_srgb_from_oklab(lab: vec3f) -> vec3f {
  let lms_ = LMS_FROM_OKLAB * lab;
  return SRGB_FROM_OKLAB_LMS * (lms_ * lms_ * lms_);
}

// ---- Exact verified gamut matrices (column-major transpose of spec row-major) ----

const AP1_FROM_REC709 = mat3x3f(
  vec3f(0.61309740, 0.07019372, 0.02061559),
  vec3f(0.33952315, 0.91635388, 0.10956977),
  vec3f(0.04737945, 0.01345240, 0.86981463),
);

const REC709_FROM_AP1 = mat3x3f(
  vec3f(1.70505099, -0.13025642, -0.02400336),
  vec3f(-0.62179212, 1.14080474, -0.12896898),
  vec3f(-0.08325887, -0.01054832, 1.15297233),
);

const DWG_FROM_REC709 = mat3x3f(
  vec3f(0.56276746, 0.07775464, 0.06466920),
  vec3f(0.32351659, 0.74957735, 0.19199869),
  vec3f(0.11371596, 0.17266802, 0.74333211),
);

const REC709_FROM_DWG = mat3x3f(
  vec3f(1.89861490, -0.16894879, -0.12153916),
  vec3f(-0.79217618, 1.48897575, -0.31567585),
  vec3f(-0.10643872, -0.32002697, 1.43721501),
);

fn lut_gamut_to_ap1(c: vec3f) -> vec3f { return AP1_FROM_REC709 * c; }
fn lut_gamut_from_ap1(c: vec3f) -> vec3f { return REC709_FROM_AP1 * c; }
fn lut_gamut_to_dwg(c: vec3f) -> vec3f { return DWG_FROM_REC709 * c; }
fn lut_gamut_from_dwg(c: vec3f) -> vec3f { return REC709_FROM_DWG * c; }

// ---- C0/C1-continuous 1D log shapers (NaN-safe across negative/zero inputs) ----

const ACESCCT_X_BRK: f32 = 0.0078125;
const ACESCCT_Y_BRK: f32 = 0.155251141552511;
const ACESCCT_A: f32 = 10.5402377416545;
const ACESCCT_B: f32 = 0.0729055341958355;

const DI_A: f32 = 0.0075;
const DI_B: f32 = 7.0;
const DI_C: f32 = 0.07329248;
const DI_M: f32 = 10.44426855;
const DI_LIN_CUT: f32 = 0.00262409;
const DI_LOG_CUT: f32 = 0.02740668;

const CINEON_OFFSET: f32 = 0.0107977516132669;
const LOG10_OF_2: f32 = 0.3010299956639812;
const LOG2_OF_10: f32 = 3.321928094887362;

const AGX_MIN_EV: f32 = -12.47393;
const AGX_SPAN_EV: f32 = 16.499999;

fn lut_shaper_encode(c: vec3f, kind: u32) -> vec3f {
  switch kind {
    case 1u: {
      let hi = (log2(max(c, vec3f(ACESCCT_X_BRK))) + 9.72) / 17.52;
      return select(ACESCCT_A * c + ACESCCT_B, hi, c > vec3f(ACESCCT_X_BRK));
    }
    case 2u: {
      let hi = (log2(max(c + DI_A, vec3f(1e-8))) + DI_B) * DI_C;
      return select(c * DI_M, hi, c > vec3f(DI_LIN_CUT));
    }
    case 3u: {
      let lg = log2(max(c, vec3f(0.0)) + CINEON_OFFSET) * LOG10_OF_2;
      return (685.0 + 300.0 * lg) * (1.0 / 1023.0);
    }
    case 4u: {
      return (log2(max(c, vec3f(1e-10))) - AGX_MIN_EV) / AGX_SPAN_EV;
    }
    default: {
      return c;
    }
  }
}

fn lut_shaper_decode(v: vec3f, kind: u32) -> vec3f {
  switch kind {
    case 1u: {
      let hi = exp2(v * 17.52 - 9.72);
      return select((v - ACESCCT_B) / ACESCCT_A, hi, v > vec3f(ACESCCT_Y_BRK));
    }
    case 2u: {
      let hi = exp2(v / DI_C - DI_B) - DI_A;
      return select(v / DI_M, hi, v > vec3f(DI_LOG_CUT));
    }
    case 3u: {
      return exp2(((v * 1023.0 - 685.0) / 300.0) * LOG2_OF_10) - CINEON_OFFSET;
    }
    case 4u: {
      return exp2(v * AGX_SPAN_EV + AGX_MIN_EV);
    }
    default: {
      return v;
    }
  }
}

fn lut_srgb_to_linear(s: vec3f) -> vec3f {
  let c = max(s, vec3f(0.0));
  return select(c / 12.92, pow(max((c + 0.055) / 1.055, vec3f(1e-6)), vec3f(2.4)), c > vec3f(0.04045));
}

// ---- Mode 0: Measured .cube 3D LUT with 4-tap Sakamoto tetrahedral lookup ----

fn lut3d_load(p: vec3u, n: u32) -> vec3f {
  let idx = p.x + n * (p.y + n * p.z);
  let node = Lut3dNodes[idx];
  return vec3f(unpack2x16float(node.rg), unpack2x16float(node.ba).x);
}

fn lut3d_sample_tetra(uvw: vec3f, n: u32) -> vec3f {
  let max_i = n - 1u;
  let pos = clamp(uvw, vec3f(0.0), vec3f(1.0)) * f32(max_i);
  let i0 = min(vec3u(floor(pos)), vec3u(max(n, 2u) - 2u));
  let i1 = i0 + vec3u(1u);
  let f = clamp(pos - vec3f(i0), vec3f(0.0), vec3f(1.0));

  let c000 = lut3d_load(i0, n);
  let c111 = lut3d_load(i1, n);
  if f.x >= f.y {
    if f.y >= f.z {
      let c100 = lut3d_load(vec3u(i1.x, i0.y, i0.z), n);
      let c110 = lut3d_load(vec3u(i1.x, i1.y, i0.z), n);
      return (1.0 - f.x) * c000 + (f.x - f.y) * c100 + (f.y - f.z) * c110 + f.z * c111;
    } else if f.x >= f.z {
      let c100 = lut3d_load(vec3u(i1.x, i0.y, i0.z), n);
      let c101 = lut3d_load(vec3u(i1.x, i0.y, i1.z), n);
      return (1.0 - f.x) * c000 + (f.x - f.z) * c100 + (f.z - f.y) * c101 + f.y * c111;
    } else {
      let c001 = lut3d_load(vec3u(i0.x, i0.y, i1.z), n);
      let c101 = lut3d_load(vec3u(i1.x, i0.y, i1.z), n);
      return (1.0 - f.z) * c000 + (f.z - f.x) * c001 + (f.x - f.y) * c101 + f.y * c111;
    }
  } else {
    if f.x >= f.z {
      let c010 = lut3d_load(vec3u(i0.x, i1.y, i0.z), n);
      let c110 = lut3d_load(vec3u(i1.x, i1.y, i0.z), n);
      return (1.0 - f.y) * c000 + (f.y - f.x) * c010 + (f.x - f.z) * c110 + f.z * c111;
    } else if f.y >= f.z {
      let c010 = lut3d_load(vec3u(i0.x, i1.y, i0.z), n);
      let c011 = lut3d_load(vec3u(i0.x, i1.y, i1.z), n);
      return (1.0 - f.y) * c000 + (f.y - f.z) * c010 + (f.z - f.x) * c011 + f.x * c111;
    } else {
      let c001 = lut3d_load(vec3u(i0.x, i0.y, i1.z), n);
      let c011 = lut3d_load(vec3u(i0.x, i1.y, i1.z), n);
      return (1.0 - f.z) * c000 + (f.z - f.y) * c001 + (f.y - f.x) * c011 + f.x * c111;
    }
  }
}

fn lut3d_apply_hdr(c_lin: vec3f) -> vec3f {
  if arrayLength(&Lut3dHeaderBuf) == 0u || arrayLength(&Lut3dNodes) == 0u { return c_lin; }
  let hdr = Lut3dHeaderBuf[0];
  let amount = clamp(hdr.params.x, 0.0, 1.0);
  if hdr.size < 2u || amount <= 0.0 || hdr.size * hdr.size * hdr.size > arrayLength(&Lut3dNodes) {
    return c_lin;
  }
  var c = c_lin * exp2(hdr.params.y);
  if hdr.gamut_in == 1u { c = lut_gamut_to_ap1(c); }
  else if hdr.gamut_in == 2u { c = lut_gamut_to_dwg(c); }

  let shaped = lut_shaper_encode(c, hdr.shaper_kind);
  let span = max(hdr.dom_max.xyz - hdr.dom_min.xyz, vec3f(1e-6));
  let uvw = (shaped - hdr.dom_min.xyz) / span;
  var out_c = lut3d_sample_tetra(uvw, hdr.size);

  if hdr.out_encoding == 2u {
    out_c = lut_srgb_to_linear(out_c);
  } else {
    if hdr.out_encoding == 1u { out_c = lut_shaper_decode(out_c, hdr.shaper_kind); }
    if hdr.gamut_in == 1u { out_c = lut_gamut_from_ap1(out_c); }
    else if hdr.gamut_in == 2u { out_c = lut_gamut_from_dwg(out_c); }
  }
  return mix(c_lin, out_c, amount);
}

// ---- Mode 1: Continuous OKLab GLUT (bounded exp2, zero overflow/NaN) ----

fn eval_glut(rgb_in: vec3f) -> vec3f {
  if arrayLength(&GlutMetaBuf) == 0u { return rgb_in; }
  let gm = GlutMetaBuf[0];
  let wet = clamp(gm.cfg.w, 0.0, 1.0);
  if wet <= 0.0 { return rgb_in; }

  let count = min(bitcast<u32>(gm.cfg.x), arrayLength(&GlutPrims));
  let is_oklab = bitcast<u32>(gm.cfg.y) == 0u;
  let x = select(rgb_in, oklab_from_linear_srgb(rgb_in), is_oklab);
  let gx = vec3f(
    dot(gm.g0.xyz, x) + gm.g0.w,
    dot(gm.g1.xyz, x) + gm.g1.w,
    dot(gm.g2.xyz, x) + gm.g2.w,
  );

  var w_sum = exp2(clamp(gm.cfg.z, -40.0, 0.0));
  var r_sum = vec3f(0.0);
  for (var i = 0u; i < count; i++) {
    let g = GlutPrims[i];
    let d = x - g.mu_op.xyz;
    let u = vec3f(
      g.p0.x * d.x,
      g.p0.y * d.x + g.p0.z * d.y,
      g.p0.w * d.x + g.p1.x * d.y + g.p1.y * d.z,
    );
    let a = exp2(clamp(g.mu_op.w - dot(u, u), -40.0, 0.0));
    let res = vec3f(
      dot(g.m0.xyz, x) + g.m0.w,
      dot(g.m1.xyz, x) + g.m1.w,
      dot(g.m2.xyz, x) + g.m2.w,
    ) * g.p1.z;
    w_sum += a;
    r_sum += a * res;
  }
  let y = gx + r_sum / max(w_sum, 1e-12);
  let rgb_out = select(y, linear_srgb_from_oklab(y), is_oklab);
  return mix(rgb_in, rgb_out, wet);
}

// ---- Standalone Fullscreen Pass Entrypoints ----

@vertex
fn vs_lut(@builtin(vertex_index) i: u32) -> @builtin(position) vec4f {
  let uv = vec2f(f32((i << 1u) & 2u), f32(i & 2u));
  return vec4f(uv * 2.0 - 1.0, 0.0, 1.0);
}

@fragment
fn fs_lut3d(@builtin(position) pos: vec4f) -> @location(0) vec4f {
  let dims = vec2i(textureDimensions(SrcTex));
  let px = clamp(vec2i(pos.xy), vec2i(0), max(dims - vec2i(1), vec2i(0)));
  let raw = textureLoad(SrcTex, px, 0);
  return vec4f(lut3d_apply_hdr(raw.rgb), raw.a);
}

@fragment
fn fs_glut(@builtin(position) pos: vec4f) -> @location(0) vec4f {
  let dims = vec2i(textureDimensions(SrcTex));
  let px = clamp(vec2i(pos.xy), vec2i(0), max(dims - vec2i(1), vec2i(0)));
  let raw = textureLoad(SrcTex, px, 0);
  return vec4f(eval_glut(raw.rgb), raw.a);
}
