// SPDX-License-Identifier: Apache-2.0
// Arbitrary machined metal tubes (radii 4..36 mm), 45-deg chamfered corner bracket,
// continuous sloped perspective floor, HDR strip backlight, and isolated magenta foreground
// occluder exercising `stdlib/materials/edge_optics.wgsl` + `stdlib/post/light_wrap.loft`.
//@import "../../stdlib/materials/edge_optics.wgsl" as eo

override AA_STRENGTH: f32 = 1.0;
override CAM_SHIFT_PX: f32 = 0.0;
override SHOW_OCCLUDER: u32 = 1u;

@group(3) @binding(0) var BeautyOut: texture_storage_2d<rgba16float, write>;
@group(3) @binding(1) var GuideOut: texture_storage_2d<rgba16float, write>;
@group(3) @binding(2) var SrcImg: texture_2d<f32>;

const ME_ID_SKY: u32 = 0u;
const ME_ID_FLOOR: u32 = 1u;
const ME_ID_TUBE_STEEL: u32 = 2u;
const ME_ID_TUBE_BRASS: u32 = 3u;
const ME_ID_TUBE_COPPER: u32 = 4u;
const ME_ID_TUBE_THIN: u32 = 5u;
const ME_ID_CHAMFER: u32 = 6u;
const ME_ID_OCCLUDER: u32 = 7u;

fn me_sd_capsule_y(p: vec3f, cx: f32, cz: f32, half_h: f32, r: f32) -> f32 {
  let q = p - vec3f(cx, 0.55, cz);
  let ring = abs(abs(q.y)-.235);
  let ferrule = max(abs(ring-.026)-.019,length(q.xz)-r*1.28)-.001;
  let ridge = max(abs(ring-.034)-.002,length(q.xz)-r*1.35)-.0008;
  let y_cl = clamp(q.y, -half_h, half_h);
  return min(min(ferrule,ridge),length(vec3f(q.x,q.y-y_cl,q.z))-r);
}

fn me_sd_chamfer_bracket(p: vec3f) -> f32 {
  let q = p - vec3f(0.42, 0.36, 0.05);
  let a = abs(q) - vec3f(0.24, 0.30, 0.16);
  let b_main = length(max(a, vec3f(0.0))) + min(max(a.x, max(a.y, a.z)), 0.0);
  // 45-degree chamfer bevel + recessed central slot crevice.
  let bev = (abs(q.x) + abs(q.z) - 0.365) * 0.70710678;
  let outer = max(b_main, bev) - 0.008;
  let slot_a = abs(q - vec3f(0.0, 0.0, 0.11)) - vec3f(0.045, 0.24, 0.075);
  let slot = length(max(slot_a, vec3f(0.0))) + min(max(slot_a.x, max(slot_a.y, slot_a.z)), 0.0);
  let hole = length(vec2f(abs(q.x)-.144,abs(q.y)-.207))-.028;
  let counter = max(hole-.012,.146-q.z);
  return max(max(outer,-slot),-min(counter,hole))-.002;

}

fn me_map(p: vec3f) -> vec2f {
  // Continuous tilted perspective floor plane (slope dz/dy) proving light_wrap slope rejection.
  let d_floor = (p.y + 0.06 * p.z + 0.04) * 0.9982;
  var best = vec2f(d_floor, f32(ME_ID_FLOOR));

  let d1 = me_sd_capsule_y(p, -0.58, 0.02, 0.48, 0.036); // 36 mm machined steel
  if d1 < best.x { best = vec2f(d1, f32(ME_ID_TUBE_STEEL)); }

  let d2 = me_sd_capsule_y(p, -0.36, 0.04, 0.48, 0.018); // 18 mm brushed brass
  if d2 < best.x { best = vec2f(d2, f32(ME_ID_TUBE_BRASS)); }

  let d3 = me_sd_capsule_y(p, -0.20, 0.06, 0.48, 0.009); // 9 mm copper conduit
  if d3 < best.x { best = vec2f(d3, f32(ME_ID_TUBE_COPPER)); }

  let d4 = me_sd_capsule_y(p, -0.09, 0.08, 0.48, 0.0045); // 4.5 mm sub-pixel chrome rod
  if d4 < best.x { best = vec2f(d4, f32(ME_ID_TUBE_THIN)); }

  let d5 = me_sd_chamfer_bracket(p);
  if d5 < best.x { best = vec2f(d5, f32(ME_ID_CHAMFER)); }

  if SHOW_OCCLUDER != 0u {
    // Isolated bright magenta foreground occluder rod strictly in front of tubes.
    let d6 = me_sd_capsule_y(p, -0.28, 0.55, 0.55, 0.012);
    if d6 < best.x { best = vec2f(d6, f32(ME_ID_OCCLUDER)); }
  }
  return best;
}

fn me_normal(p: vec3f) -> vec3f {
  let e = 0.0005;
  let gx = me_map(p + vec3f(e, 0.0, 0.0)).x - me_map(p - vec3f(e, 0.0, 0.0)).x;
  let gy = me_map(p + vec3f(0.0, e, 0.0)).x - me_map(p - vec3f(0.0, e, 0.0)).x;
  let gz = me_map(p + vec3f(0.0, 0.0, e)).x - me_map(p - vec3f(0.0, 0.0, e)).x;
  return normalize(vec3f(gx, gy, gz));
}

fn me_ggx_aniso_direct(
  n: vec3f, t: vec3f, b: vec3f, v: vec3f, l: vec3f,
  alpha_xy: vec2f, nk: EdgeConductorNk, metal: f32, albedo: vec3f
) -> vec3f {
  let nv = dot(n, v);
  let nl = dot(n, l);
  if !(nv > 1e-4) || !(nl > 1e-4) {
    return vec3f(0.0);
  }
  let h = normalize(v + l);
  let nh = max(dot(n, h), 0.0);
  let vh = max(dot(v, h), 0.0);
  let ht = dot(h, t);
  let hb = dot(h, b);
  let a = max(alpha_xy, vec2f(0.002));
  let q = (ht * ht) / (a.x * a.x) + (hb * hb) / (a.y * a.y) + nh * nh;
  let d = 1.0 / max(3.14159265 * a.x * a.y * q * q, 1e-12);
  let mv = length(vec3f(a.x * dot(v, t), a.y * dot(v, b), nv));
  let ml = length(vec3f(a.x * dot(l, t), a.y * dot(l, b), nl));
  let vis = 0.5 / max(nl * mv + nv * ml, 1e-8);
  let f = eo::edge_conductor_fresnel_rgb(vh, nk.n, nk.k);
  let spec = f * (d * vis * nl);
  let diff = albedo * (1.0 - metal) * (vec3f(1.0) - f) * (nl * 0.318309886);
  return diff + spec;
}

fn me_backdrop(rd: vec3f) -> vec3f {
  let h = rd.y-.07*rd.x;
  let cold = exp(-abs(h+.018)*26.) * smoothstep(.28,.92,-rd.z);
  let hot = exp(-abs(h-.232)*32.)*smoothstep(.12,.6,-rd.z);
  let strips = exp(-abs(rd.x+.26)*24.)+exp(-abs(rd.x-.81)*12.);
  var sky = vec3f(.012,.021,.032)+vec3f(.78,2.4,5.)*cold+vec3f(3.4,1.24,.33)*hot;
  sky += vec3f(.91,1.21,1.69)*strips + vec3f(.16,.08,.04)*max(rd.y,0.);
  return sky;
}

// Pass the comparison switch as a function argument. This keeps boolean
// expressions out of the Metal pipeline override specialization step.
@compute @workgroup_size(8, 8)
fn render_metal_edges(@builtin(global_invocation_id) gid: vec3u) {
  render_metal_edges_at(gid,true);
}

@compute @workgroup_size(8, 8)
fn render_metal_edges_control(@builtin(global_invocation_id) gid: vec3u) {
  render_metal_edges_at(gid,false);
}

fn render_metal_edges_at(gid: vec3u, exact_fresnel: bool) {
  let dims = textureDimensions(BeautyOut);
  if gid.x >= dims.x || gid.y >= dims.y {
    return;
  }
  let px = vec2i(gid.xy);
  let uv = (vec2f(gid.xy) + vec2f(0.5 + CAM_SHIFT_PX, 0.5)) / max(vec2f(dims), vec2f(1.0));
  let aspect = f32(dims.x) / max(f32(dims.y), 1.0);
  let ndc = vec2f((uv.x * 2.0 - 1.0) * aspect, 1.0 - uv.y * 2.0);

  let eye = vec3f(-0.64, 0.79, 1.65);
  let look_at = vec3f(-0.045, 0.52, 0.0);
  let fwd = normalize(look_at - eye);
  let right = normalize(cross(fwd, vec3f(0.18, 1.0, 0.0)));
  let up = cross(right, fwd);
  let focal = 3.92;
  let rd = normalize(fwd * focal + right * ndc.x + up * ndc.y);
  let pixel_angle = 2.0 / (max(f32(dims.y), 1.0) * focal);

  var t = 0.0;
  var hit_id = ME_ID_SKY;
  for (var step: u32 = 0u; step < 96u; step = step + 1u) {
    let h = me_map(eye + rd * t);
    if h.x < 0.000025 {
      hit_id = u32(h.y + 0.5);
      break;
    }
    t = t + h.x;
    if t > 18.0 {
      break;
    }
  }

  // Resolve the grazing plane analytically beyond the sphere-tracing budget.
  let slope = rd.y+.06*rd.z;
  if hit_id == ME_ID_SKY && slope < -.0001 {
    // Plane evaluated at the fixed eye. Avoid a folded vector swizzle
    // inside the branch during Metal override specialization.
    t = -.929/slope;
    hit_id = ME_ID_FLOOR;
  }
  if hit_id == ME_ID_SKY {
    let sky = me_backdrop(rd);
    textureStore(BeautyOut, px, vec4f(min(sky, vec3f(65000.0)), 1.0));
    textureStore(GuideOut, px, vec4f(0.0, 0.0, 1.0, 0.0));
    return;
  }

  let p = eye + rd * t;
  if hit_id == ME_ID_FLOOR {
    let r = reflect(rd,vec3f(0.,.99820485,.05989229));
    let tint = mix(vec3f(.014,.023,.037),me_backdrop(r)*.43, smoothstep(1.,5.,t));
    let strip = exp(-abs(p.z+2.6)*4.)+exp(-abs(p.z+2.92)*24.);
    let col = tint + vec3f(.28,.14,.055)*strip;
    textureStore(BeautyOut,px,vec4f(col,1.));
    textureStore(GuideOut,px,vec4f(0.,1.,.06,t*dot(rd,fwd)));
    return;
  }
  let n = me_normal(p);
  let v = -rd;
  let frame = eo::edge_orthonormal_frame(n, vec3f(0.0, 1.0, 0.0));
  let t0 = frame[0];
  let b0 = frame[1];
  let z_lin = dot(p - eye, fwd);

  if hit_id == ME_ID_OCCLUDER {
    // Vivid magenta isolated foreground occluder (must NEVER bleed onto tubes behind it).
    let col = vec3f(.49, .008, .075) * (0.35 + 0.65 * max(dot(n, normalize(vec3f(0.4, 0.7, 0.6))), 0.0));
    textureStore(BeautyOut, px, vec4f(col, 1.0));
    textureStore(GuideOut, px, vec4f(f32(hit_id), n.yz, z_lin));
    return;
  }

  // Material properties + exact cylinder/SDF curvature operators.
  var f0 = vec3f(0.04);
  var edge_tint = vec3f(0.0);
  var metal = 0.0;
  var alpha_in = vec2f(0.28, 0.28);
  var shape_op = EdgeShapeOp(vec4f(0.0), 0u, 0u, 0u, 0u);
  var curv = EdgeCurvature(0.0, 0.0, 0.0, 0.0, 0u, 0u, 0u, 0u);

  if hit_id == ME_ID_TUBE_STEEL {
    f0 = vec3f(0.58, 0.61, 0.65); edge_tint = vec3f(0.84, 0.88, 0.94); metal = 1.0;
    alpha_in = vec2f(0.05, 0.14);
    shape_op = EdgeShapeOp(vec4f(0.0, 0.0, 0.0, 1.0 / 0.036), 1u, 0u, 0u, 0u);
    curv = eo::edge_curvature_from_shape(shape_op);
  } else if hit_id == ME_ID_TUBE_BRASS {
    f0 = vec3f(0.88, 0.68, 0.30); edge_tint = vec3f(0.98, 0.90, 0.64); metal = 1.0;
    alpha_in = vec2f(0.04, 0.12);
    shape_op = EdgeShapeOp(vec4f(0.0, 0.0, 0.0, 1.0 / 0.018), 1u, 0u, 0u, 0u);
    curv = eo::edge_curvature_from_shape(shape_op);
  } else if hit_id == ME_ID_TUBE_COPPER {
    f0 = vec3f(0.92, 0.56, 0.42); edge_tint = vec3f(0.98, 0.80, 0.70); metal = 1.0;
    alpha_in = vec2f(0.038, 0.024);
    shape_op = EdgeShapeOp(vec4f(0.0, 0.0, 0.0, 1.0 / 0.009), 1u, 0u, 0u, 0u);
    curv = eo::edge_curvature_from_shape(shape_op);
  } else if hit_id == ME_ID_TUBE_THIN {
    f0 = vec3f(0.76, 0.80, 0.84); edge_tint = vec3f(0.94, 0.96, 0.99); metal = 1.0;
    alpha_in = vec2f(0.022, 0.014);
    shape_op = EdgeShapeOp(vec4f(0.0, 0.0, 0.0, 1.0 / 0.0045), 1u, 0u, 0u, 0u);
    curv = eo::edge_curvature_from_shape(shape_op);
  } else {
    // 45-degree chamfered steel bracket: exact 6-tap Laplacian + passive bevel broadening.
    f0 = vec3f(0.42, 0.46, 0.52); edge_tint = vec3f(0.78, 0.84, 0.92); metal = 0.92;
    alpha_in = vec2f(0.11, 0.11);
    let h_tap = 0.003;
    let d0 = me_sd_chamfer_bracket(p);
    curv = eo::edge_sdf_curvature_6tap(
      d0,
      me_sd_chamfer_bracket(p + vec3f(h_tap, 0.0, 0.0)),
      me_sd_chamfer_bracket(p - vec3f(h_tap, 0.0, 0.0)),
      me_sd_chamfer_bracket(p + vec3f(0.0, h_tap, 0.0)),
      me_sd_chamfer_bracket(p - vec3f(0.0, h_tap, 0.0)),
      me_sd_chamfer_bracket(p + vec3f(0.0, 0.0, h_tap)),
      me_sd_chamfer_bracket(p - vec3f(0.0, 0.0, h_tap)),
      h_tap,
    );
    let r_eff = max(abs(curv.mean_h), 0.0);
    shape_op = EdgeShapeOp(vec4f(r_eff, 0.0, 0.0, r_eff), curv.valid, 0u, 0u, 0u);
  }

  let cone_w = t * pixel_angle;
  let filt = eo::edge_ray_cone_footprint(
    alpha_in, n, t0, b0, rd, cone_w, shape_op, .32*AA_STRENGTH, 0.25
  );
  let bev = eo::edge_bevel_and_crevice(
    filt.alpha_xy, curv, 0.012, 0.14, 0.035, 0.035, 1.0, 0.28
  );
  let nk = eo::edge_gulbrandsen_nk_rgb(f0, edge_tint);
  let albedo = select(vec3f(0.14, 0.15, 0.17), f0, metal > 0.5);

  let key_l = normalize(vec3f(0.64, 0.155, 0.51));
  let rim_l = normalize(vec3f(-0.35, 0.28, -0.89));
  let fill_l = normalize(vec3f(-0.68, 0.44, 0.58));

  var col = vec3f(0.0);
  col = col + me_ggx_aniso_direct(n, filt.major_tangent, filt.bitangent, v, key_l, bev.alpha_eff, nk, metal, albedo) * vec3f(.135,.092,.061);
  col = col + me_ggx_aniso_direct(n, filt.major_tangent, filt.bitangent, v, rim_l, bev.alpha_eff, nk, metal, albedo) * vec3f(1.8, 2.4, 3.2);
  col = col + me_ggx_aniso_direct(n, filt.major_tangent, filt.bitangent, v, fill_l, bev.alpha_eff, nk, metal, albedo) * vec3f(0.45, 0.52, 0.65);

  // Indirect environment reflection attenuated by indirect-only crevice visibility (`bev.crevice_vis`).
  let refl = reflect(-v, n);
  let nv = max(dot(n, v), 0.0);
  let f_env = select(f0,eo::edge_conductor_fresnel_rgb(nv,nk.n,nk.k),exact_fresnel);
  let grain = .85+.15*fract(sin(floor(p.y*1350.))*319.);
  let bank = vec3f(1.3,.65,.29)*exp(-abs(refl.y-.18)*12.);
  // Environment cards are already broad. Attenuating their intensity by
  // the filtered width a second time darkens the thin rods under motion.
  let env_c = grain*(me_backdrop(refl)+bank) * (.28/(.28+max(alpha_in.x,alpha_in.y)));
  col = col + (f_env * env_c * .8 + albedo * (1.0 - metal) * vec3f(0.04, 0.05, 0.07)) * bev.crevice_vis;

  textureStore(BeautyOut, px, vec4f(min(max(col, vec3f(0.0)), vec3f(65000.0)), 1.0));
  textureStore(GuideOut, px, vec4f(f32(hit_id), n.yz, z_lin));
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
  let mapped = clamp((c * (2.51 * c + 0.03)) / max(c * (2.43 * c + 0.59) + 0.14, vec3f(1e-5)), vec3f(0.0), vec3f(1.0));
  return vec4f(mapped, 1.0);
}
