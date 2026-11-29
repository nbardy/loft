// Soft Matte Velvet / Wool Renderer for VolField-Collided XPBD Cloth (read-only storage buffer for vertex pull!).
struct VolClothNode {
  pos: vec4<f32>,
  prev: vec4<f32>,
  normal: vec4<f32>,
  uv: vec4<f32>,
}

@group(1) @binding(0) var<storage, read> VolClothNodes: array<VolClothNode>;

const CNU: u32 = 24u;
const CNV: u32 = 20u;
const CTOTAL: u32 = 480u;

struct VolClothVert {
  @builtin(position) clip: vec4<f32>,
  @location(0) world_pos: vec3<f32>,
  @location(1) normal: vec3<f32>,
  @location(2) uv: vec2<f32>,
}

struct VolClothFragOut {
  @location(0) color: vec4<f32>,
  @location(1) vis: vec2<u32>,
}

@vertex
fn vs_vol_cloth(@builtin(vertex_index) vid: u32) -> VolClothVert {
  let qnu = CNU - 1u;
  let qnv = CNV - 1u;
  let quad = vid / 6u;
  if quad >= qnu * qnv || arrayLength(&VolClothNodes) < CTOTAL {
    return VolClothVert(vec4<f32>(0.0, 0.0, 2.0, 1.0), vec3<f32>(0.0), vec3<f32>(0.0, 1.0, 0.0), vec2<f32>(0.0));
  }
  let c = vid - quad * 6u;
  let qx = quad % qnu;
  let qy = quad / qnu;
  let ox = select(0u, 1u, c == 1u || c == 2u || c == 4u);
  let oy = select(0u, 1u, c == 2u || c == 4u || c == 5u);
  let node = VolClothNodes[(qy + oy) * CNU + (qx + ox)];
  let clip = frame.view_proj * vec4<f32>(node.pos.xyz, 1.0);
  return VolClothVert(clip, node.pos.xyz, node.normal.xyz, node.uv.xy);
}

@fragment
fn fs_vol_cloth(in: VolClothVert, @builtin(front_facing) ff: bool) -> VolClothFragOut {
  let n_raw = normalize(in.normal);
  let n = select(-n_raw, n_raw, ff);
  let aov_mode = {{AOV_MODE}}u;
  if aov_mode == 1u {
    return VolClothFragOut(vec4<f32>(n * 0.5 + 0.5, 1.0), vec2<u32>(0x77770002u, 0u));
  }

  let sun = normalize(frame.sun.xyz);
  let view = normalize(frame.eye.xyz - in.world_pos);
  let nv = max(dot(n, view), 0.0);
  let nl_raw = dot(n, sun);
  let nl = max(nl_raw, 0.0);

  // Soft matte oxblood-crimson velvet/wool + gilded selvedge border (NO metallic chainmail bump!)
  let border = smoothstep(0.06, 0.025, min(min(in.uv.x, 1.0 - in.uv.x), min(in.uv.y, 1.0 - in.uv.y)));
  let knit = 0.94 + 0.06 * sin(in.uv.x * 220.0) * sin(in.uv.y * 180.0);
  let wool_col = mix(vec3<f32>(0.24, 0.042, 0.048), vec3<f32>(0.58, 0.42, 0.14), border) * knit;

  // Soft velvet peach-fuzz Fresnel grazing sheen + warm backlit cloth translucency (safe squared Gaussian)!
  let fuzz = pow(max(1.0 - nv, 1e-5), 3.2) * vec3<f32>(0.36, 0.16, 0.14) * (0.45 + 0.55 * nl);
  let tu = (nl_raw + 0.15) / 0.40;
  let trans = exp(-(tu * tu)) * vec3<f32>(0.28, 0.07, 0.05);
  let key_c = vec3<f32>(2.15, 1.82, 1.44) * nl;
  let sky_c = vec3<f32>(0.22, 0.30, 0.46) * (0.5 + 0.5 * n.y) * 0.55;
  let bnc_c = vec3<f32>(0.30, 0.18, 0.12) * 0.25;
  let col = wool_col * (key_c + sky_c + bnc_c) + fuzz + trans;

  return VolClothFragOut(vec4<f32>(col, 1.0), vec2<u32>(0x77770002u, 0u));
}
