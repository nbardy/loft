// Data-driven closed volumetric Bishop hair/fur/plume clumps (`VolHairLocks`).
{{SHADOW_PCF}}

const VHL_TAU: f32 = 6.28318530718;

struct VolHairLockRow {
  p0_rx: vec4<f32>,
  p1_ry: vec4<f32>,
  p2_wv: vec4<f32>,
  p3_cfg: vec4<f32>,
}

@group(1) @binding(0) var<storage, read> VolHairLocks: array<VolHairLockRow>;

struct VhlConfig {
  pivot: vec3<f32>,
  tilt: f32,
  root: vec3<f32>,
  tip: vec3<f32>,
  shadow_soft: f32,
  aov: u32,
}

const VHL_CONFIG: VhlConfig = {{HAIR_CONFIG}};
const VHL_SEGS: u32 = 16u;
const VHL_SIDES: u32 = 12u;
const VHL_VERTS_PER_LOCK: u32 = VHL_SEGS * VHL_SIDES * 6u;

fn vhl_unit_or(v: vec3<f32>, fallback: vec3<f32>) -> vec3<f32> {
  let l2 = dot(v, v);
  return select(fallback, v * inverseSqrt(max(l2, 1e-16)), l2 > 1e-16);
}

fn vhl_tilt(v: vec3<f32>) -> vec3<f32> {
  let c = cos(VHL_CONFIG.tilt);
  let s = sin(VHL_CONFIG.tilt);
  return vec3<f32>(v.x * c - v.y * s, v.x * s + v.y * c, v.z);
}

fn vhl_tangent(lock: VolHairLockRow, wave: vec3<f32>, t: f32) -> vec3<f32> {
  let u = 1.0 - t;
  let bezier = 3.0 * (u * u * (lock.p1_ry.xyz - lock.p0_rx.xyz)
                    + 2.0 * u * t * (lock.p2_wv.xyz - lock.p1_ry.xyz)
                    + t * t * (lock.p3_cfg.xyz - lock.p2_wv.xyz));
  let a = t * VHL_TAU;
  let dw = 4.0 * ((u - t) * sin(a) + u * t * VHL_TAU * cos(a));
  return bezier + wave * dw;
}

struct VhlFrame {
  p: vec3<f32>,
  t: vec3<f32>,
  u: vec3<f32>,
  v: vec3<f32>,
}

fn vhl_bishop(lock: VolHairLockRow, ring: u32) -> VhlFrame {
  let p0 = lock.p0_rx.xyz;
  let p1 = lock.p1_ry.xyz;
  let p2 = lock.p2_wv.xyz;
  let p3 = lock.p3_cfg.xyz;
  var tangent = vhl_unit_or(p1 - p0, vhl_unit_or(p2 - p0, vhl_unit_or(p3 - p0, vec3<f32>(0.0, 1.0, 0.0))));
  let axis = select(vec3<f32>(1.0, 0.0, 0.0), vec3<f32>(0.0, 0.0, 1.0), abs(tangent.x) > 0.85);
  var width = vhl_unit_or(cross(tangent, p0 - VHL_CONFIG.pivot), normalize(cross(tangent, axis)));
  let wave = width * lock.p2_wv.w;
  for (var i = 1u; i <= ring; i++) {
    let t = f32(i) / f32(VHL_SEGS);
    let next = vhl_unit_or(vhl_tangent(lock, wave, t), tangent);
    let k = cross(tangent, next);
    let c = dot(tangent, next);
    if c > -0.9999 {
      // Rodrigues shortest-arc rotation. At a 180-degree cusp, keep the width as the rotation axis.
      let bend = cross(k, width);
      width += bend + cross(k, bend) / (1.0 + c);
    }
    width = vhl_unit_or(width - next * dot(width, next), width);
    tangent = next;
  }
  let t = f32(ring) / f32(VHL_SEGS);
  let p01 = mix(p0, p1, t);
  let p12 = mix(p1, p2, t);
  let p23 = mix(p2, p3, t);
  let p = mix(mix(p01, p12, t), mix(p12, p23, t), t) + wave * (4.0 * t * (1.0 - t) * sin(t * VHL_TAU));
  return VhlFrame(p, tangent, width, cross(width, tangent));
}

struct VhlVert {
  @builtin(position) clip: vec4<f32>,
  @location(0) p: vec3<f32>,
  @location(1) n: vec3<f32>,
  @location(2) tangent: vec3<f32>,
  @location(3) uv: vec2<f32>, // t, azimuth
  @location(4) @interpolate(flat) tint: f32,
  @location(5) @interpolate(flat) id: u32,
}

fn vhl_vertex(vid: u32, for_shadow: bool) -> VhlVert {
  let id = vid / VHL_VERTS_PER_LOCK;
  let lock = VolHairLocks[id];
  if lock.p0_rx.w <= 0.0 || (for_shadow && lock.p3_cfg.w < 0.0) {
    return VhlVert(vec4<f32>(0.0, 0.0, 2.0, 1.0), vec3<f32>(0.0), vec3<f32>(0.0), vec3<f32>(0.0), vec2<f32>(0.0), 0.0, id);
  }

  let local = vid % VHL_VERTS_PER_LOCK;
  let quad = local / 6u;
  let corner = local % 6u;
  let ring = quad / VHL_SIDES + select(0u, 1u, corner == 2u || corner >= 4u);
  let side = quad % VHL_SIDES + select(0u, 1u, corner == 1u || corner == 2u || corner == 4u);
  let t = f32(ring) / f32(VHL_SEGS);
  let phi = f32(side) * (VHL_TAU / f32(VHL_SIDES));
  let b = vhl_bishop(lock, ring);
  let rx = lock.p0_rx.w;
  let ry = max(lock.p1_ry.w, 1e-5);
  let cs = cos(phi);
  let sn = sin(phi);
  let taper = mix(0.55, 1.0, smoothstep(0.0, 0.15, t)) * (1.0 - smoothstep(0.64, 1.0, t));
  let scallop = 1.0 + 0.10 * cos(phi * 4.0 + f32(id) * 0.7);
  let local_p = b.p + (b.u * (rx * cs) + b.v * (ry * sn)) * (taper * scallop);
  let p = VHL_CONFIG.pivot + vhl_tilt(local_p - VHL_CONFIG.pivot);
  let n = vhl_tilt(normalize(b.u * (cs * ry) + b.v * (sn * rx)));
  let clip = frame.view_proj * vec4<f32>(p, 1.0);
  let tint = select(abs(lock.p3_cfg.w), 1.0, abs(lock.p3_cfg.w) < 1e-4);
  return VhlVert(clip, p, n, vhl_tilt(b.t), vec2<f32>(t, phi), tint, id);
}

@vertex
fn vs_vol_hair_locks(@builtin(vertex_index) vid: u32) -> VhlVert {
  return vhl_vertex(vid, false);
}

@vertex
fn vs_vol_hair_locks_shadow(@builtin(vertex_index) vid: u32) -> VhlVert {
  return vhl_vertex(vid, true);
}

@fragment
fn fs_vol_hair_locks_shadow() {}

struct VhlFrag {
  @location(0) color: vec4<f32>,
  @location(1) vis: vec2<u32>,
}

fn vhl_lobe(t: vec3<f32>, n: vec3<f32>, h: vec3<f32>, shift: f32, exponent: f32) -> f32 {
  let th = dot(normalize(t + n * shift), h);
  return pow(max(1.0 - th * th, 1e-5), exponent * 0.5);
}

@fragment
fn fs_vol_hair_locks(in: VhlVert) -> VhlFrag {
  let vis = vec2<u32>(0x77780000u | in.id, bitcast<u32>(length(in.p - frame.eye.xyz)));
  let t = in.uv.x;
  let phi = in.uv.y;
  let tangent = normalize(in.tangent);
  let geom_n = normalize(in.n);
  let groove = sin(14.0 * phi + 0.4 * sin(9.0 * t + f32(in.id)));
  let n = normalize(geom_n + cross(tangent, geom_n) * (0.18 * groove));
  if VHL_CONFIG.aov == 1u {
    return VhlFrag(vec4<f32>(n * 0.5 + 0.5, 1.0), vis);
  }

  let sun = normalize(frame.sun.xyz);
  let view = normalize(frame.eye.xyz - in.p);
  let half_vec = vhl_unit_or(sun + view, geom_n);
  let sh = vol_shadow_map_pcf(in.p, geom_n, sun, 0.0, in.clip.xy, VHL_CONFIG.shadow_soft);
  let wrap = clamp((dot(n, sun) + 0.25) / 1.25, 0.0, 1.0);
  let root_ao = mix(0.50, 1.0, smoothstep(0.0, 0.30, t));
  let albedo = mix(VHL_CONFIG.root, VHL_CONFIG.tip, smoothstep(0.10, 0.95, t)) * in.tint * (1.0 + 0.10 * groove);
  let sky = vec3<f32>(0.28, 0.38, 0.58) * (0.5 + 0.5 * n.y);
  let diffuse = albedo * (sky + vec3<f32>(1.55, 1.28, 1.06) * wrap * sh);
  let r = vhl_lobe(tangent, n, half_vec, -0.09 + 0.04 * groove, 52.0);
  let trt = vhl_lobe(tangent, n, half_vec, 0.13, 18.0);
  let spec = (vec3<f32>(1.0, 0.88, 0.74) * (0.22 * r) + albedo * (0.7 * trt)) * wrap * sh;
  let color = (diffuse + spec) * root_ao;
  return VhlFrag(vec4<f32>(max(color, vec3<f32>(0.0)), 1.0), vis);
}
