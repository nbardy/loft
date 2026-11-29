// Parameterized Matte Velvet / Silk / Wool Renderer + Shadow Caster for Multi-Layer VolField Cloth!
// Shares one WGSL template across Layer 1 (`VolClothNodes`) and Layer 2 (`VolClothNodes2`) via `{{NODES_BUF}}`!

struct VolClothNode {
  pos: vec4<f32>,
  prev: vec4<f32>,
  normal: vec4<f32>,
  uv: vec4<f32>,
}

@group(1) @binding(0) var<storage, read> {{NODES_BUF}}: array<VolClothNode>;

const CNU: u32 = 24u;
const CNV: u32 = 20u;
const CTOTAL: u32 = 480u;

struct VolClothCVert {
  @builtin(position) clip: vec4<f32>,
  @location(0) world_pos: vec3<f32>,
  @location(1) normal: vec3<f32>,
  @location(2) uv: vec2<f32>,
}

struct VolClothCFragOut {
  @location(0) color: vec4<f32>,
  @location(1) vis: vec2<u32>,
}

@vertex
fn vs_vol_cloth_c(@builtin(vertex_index) vid: u32) -> VolClothCVert {
  let qnu = CNU - 1u;
  let qnv = CNV - 1u;
  let quad = vid / 6u;
  if quad >= qnu * qnv || arrayLength(&{{NODES_BUF}}) < CTOTAL {
    return VolClothCVert(vec4<f32>(0.0, 0.0, 2.0, 1.0), vec3<f32>(0.0), vec3<f32>(0.0, 1.0, 0.0), vec2<f32>(0.0));
  }
  let c = vid - quad * 6u;
  let qx = quad % qnu;
  let qy = quad / qnu;
  let ox = select(0u, 1u, c == 1u || c == 2u || c == 4u);
  let oy = select(0u, 1u, c == 2u || c == 4u || c == 5u);
  let node = {{NODES_BUF}}[(qy + oy) * CNU + (qx + ox)];
  let clip = frame.view_proj * vec4<f32>(node.pos.xyz, 1.0);
  return VolClothCVert(clip, node.pos.xyz, node.normal.xyz, node.uv.xy);
}

@fragment
fn fs_vol_cloth_c_shadow(in: VolClothCVert) {
  if frame.cold.x == LOFT_NONCE {
    discard;
  }
}

@fragment
fn fs_vol_cloth_c(in: VolClothCVert, @builtin(front_facing) ff: bool) -> VolClothCFragOut {
  let nl_len = length(in.normal);
  let n_raw = select(vec3<f32>(0.0, 1.0, 0.0), in.normal / nl_len, nl_len > 1e-5);
  let n = select(-n_raw, n_raw, ff);
  let vis_id = vec2<u32>({{VIS_ID}}u, 0u);

  let aov_mode = {{AOV_MODE}}u;
  if aov_mode == 1u {
    return VolClothCFragOut(vec4<f32>(n * 0.5 + 0.5, 1.0), vis_id);
  }

  let sun = normalize(frame.sun.xyz);
  let view = normalize(frame.eye.xyz - in.world_pos);
  let nv = max(dot(n, view), 0.0);
  let nl_raw = dot(n, sun);
  let nl = max(nl_raw, 0.0);

  let base_rgb = vec3<f32>(f32({{BASE_R}}), f32({{BASE_G}}), f32({{BASE_B}}));
  let trim_rgb = vec3<f32>(f32({{TRIM_R}}), f32({{TRIM_G}}), f32({{TRIM_B}}));
  let sheen = clamp(f32({{SHEEN}}), 0.0, 1.0);
  let border_w = max(f32({{BORDER_W}}), 0.0);

  // Subtle woven warp/weft micro-texture + optional gilded selvedge hem border!
  let edge_d = min(min(in.uv.x, 1.0 - in.uv.x), min(in.uv.y, 1.0 - in.uv.y));
  let border = select(0.0, smoothstep(border_w, border_w * 0.35, edge_d), border_w > 1e-4);
  let inner_stripe = select(0.0, smoothstep(0.008, 0.002, abs(edge_d - border_w * 1.45)), border_w > 0.015);
  let knit = 0.94 + 0.06 * sin(in.uv.x * 220.0) * sin(in.uv.y * 180.0);
  let cloth_col = mix(base_rgb, trim_rgb, clamp(border + inner_stripe * 0.65, 0.0, 1.0)) * knit;

  // Velvet peach-fuzz grazing Fresnel + optional silk anisotropic highlight + warm backlit translucency (zero pow(neg, 2.0)!)
  let sheen_tint = mix(cloth_col * 1.55 + vec3<f32>(0.08), trim_rgb * 1.20, border * 0.7);
  let fuzz = pow(max(1.0 - nv, 1e-5), mix(3.4, 2.3, sheen)) * sheen_tint * ((0.30 + 0.70 * nl) * (0.20 + 0.52 * sheen));
  let half_v = normalize(sun + view);
  let nh = max(dot(n, half_v), 1e-5);
  let silk_spec = pow(nh, mix(20.0, 64.0, sheen)) * (0.03 + 0.24 * sheen * sheen) * sheen_tint * nl;

  let tu = (nl_raw + 0.16) / 0.40;
  let trans = exp(-(tu * tu)) * (cloth_col * 0.65 + vec3<f32>(0.06, 0.025, 0.015)) * 0.36;
  let key_c = vec3<f32>(1.82, 1.56, 1.24) * nl;
  let sky_c = vec3<f32>(0.20, 0.29, 0.46) * ((0.5 + 0.5 * n.y) * 0.48);
  let bnc_c = vec3<f32>(0.28, 0.17, 0.11) * 0.24;
  let col = cloth_col * (key_c + sky_c + bnc_c) + fuzz + silk_spec + trans;

  return VolClothCFragOut(vec4<f32>(max(col, vec3<f32>(0.0)), 1.0), vis_id);
}
