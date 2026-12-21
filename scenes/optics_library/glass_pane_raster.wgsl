// SPDX-License-Identifier: Apache-2.0
// Real hardware-rasterized dispersive laminated glass pane exercising:
//   - `stdlib/materials/edge_optics_frag.wgsl::edge_spec_aa_frag` (uniform flow BEFORE discard)
//   - `stdlib/materials/edge_optics.wgsl::edge_conductor_fresnel_rgb` (metallic mullions)
//   - `stdlib/materials/glass.wgsl`: `glass_cauchy_ior_rgb`, `glass_refract_dir`,
//     `glass_screen_project_exit`, `glass_screen_validate_tap`, `glass_incoherent_slab`,
//     `glass_laminate_edge`, `glass_screen_composite`
//   - Bright crimson foreground crossing rod strictly IN FRONT of the glass pane proving
//     zero foreground leakage into refracted background!
//@import "../../stdlib/materials/edge_optics.wgsl" as eo
//@import "../../stdlib/materials/edge_optics_frag.wgsl" as eof
//@import "../../stdlib/materials/glass.wgsl" as glass

override ROD_GAIN: f32 = 1.0;
override REFRACT_ON: u32 = 1u;
override FROST_DENSITY: f32 = 0.65;
override PANE_THICKNESS_M: f32 = 0.08;
override GLASS_ND: f32 = 1.62;
override GLASS_VD: f32 = 36.0;

@group(3) @binding(0) var OpaqueColor: texture_2d<f32>;
@group(3) @binding(1) var SceneDepth: texture_depth_2d;
@group(3) @binding(2) var SrcImg: texture_2d<f32>;

const GPR_NEAR: f32 = 0.1;
const GPR_FAR: f32 = 40.0;
const GPR_PROJ_A: f32 = 1.00250627;  // far / (far - near)
const GPR_PROJ_B: f32 = -0.10025063; // -(far * near) / (far - near)
const GPR_EYE: vec3f = vec3f(0.0, 0.28, 2.85);
const GPR_FWD: vec3f = vec3f(0.0, 0.0, -1.0);

fn gpr_view_proj(aspect: f32) -> mat4x4f {
  let f = 3.85;
  let sx = f / max(aspect, 0.25);
  let sy = f;
  // Column-major WebGPU projection for camera at GPR_EYE looking along -Z.
  let c0 = vec4f(sx, 0.0, 0.0, 0.0);
  let c1 = vec4f(0.0, sy, 0.0, 0.0);
  let c2 = vec4f(0.0, 0.0, -GPR_PROJ_A, -1.0);
  let c3 = vec4f(
    -sx * GPR_EYE.x,
    -sy * GPR_EYE.y,
    GPR_PROJ_A * GPR_EYE.z + GPR_PROJ_B,
    GPR_EYE.z,
  );
  return mat4x4f(c0, c1, c2, c3);
}

fn gpr_decode_z(d: f32) -> f32 {
  if d >= 1.0 - 1e-6 {
    return -1.0;
  }
  let denom = d - GPR_PROJ_A;
  if abs(denom) <= 1e-7 {
    return -1.0;
  }
  return max(GPR_PROJ_B / denom, 0.0);
}

fn gpr_env(rd: vec3f) -> vec3f {
  let y = clamp(rd.y * 0.5 + 0.5, 0.0, 1.0);
  var sky = mix(vec3f(0.04, 0.06, 0.09), vec3f(0.046, 0.09, 0.18), y);
  // Bright studio horizon card behind the glass pane.
  let strip = exp(-pow(abs(rd.x + 0.32) / 0.22, 2.0)) * smoothstep(0.2, 0.6, rd.z);
  sky = sky + vec3f(1.45, 1.95, 2.8) * strip;
  return sky;
}

struct QuadVert {
  @builtin(position) clip: vec4f,
  @location(0) world: vec3f,
  @location(1) normal: vec3f,
  @location(2) uv: vec2f,
  @location(3) @interpolate(flat) mat_id: u32,
}

// Helper emitting 6 vertices (2 triangles) for an oriented quad in world space.
fn gpr_emit_quad(
  local_v: u32,
  center: vec3f,
  axis_u: vec3f,
  axis_v: vec3f,
  half_size: vec2f,
  mat_id: u32,
  vp: mat4x4f
) -> QuadVert {
  var corners = array<vec2f, 6>(
    vec2f(-1.0, -1.0), vec2f(1.0, -1.0), vec2f(1.0, 1.0),
    vec2f(-1.0, -1.0), vec2f(1.0, 1.0), vec2f(-1.0, 1.0),
  );
  let c = corners[local_v];
  let p = center + axis_u * (c.x * half_size.x) + axis_v * (c.y * half_size.y);
  let n = normalize(cross(axis_u, axis_v));
  return QuadVert(vp * vec4f(p, 1.0), p, n, c * 0.5 + vec2f(0.5), mat_id);
}

// Opaque pass geometry (8 quads = 48 vertices):
//   0: Background calibration reticle at z = -2.4
//   1: Bright cyan-gold studio light bar at z = -2.2
//   2..5: 4 metallic window frame mullions around the glass opening at z = 0.0
//   6: Vivid crimson FOREGROUND crossing rod strictly IN FRONT of the glass at z = +0.65
//   7: Sloped dark floor plane
@vertex
fn vs_opaque(@builtin(vertex_index) vid: u32) -> QuadVert {
  let quad_id = vid / 6u;
  let lv = vid % 6u;
  let vp = gpr_view_proj(16.0 / 9.0);
  let rx = vec3f(1.0, 0.0, 0.0);
  let ry = vec3f(0.0, 1.0, 0.0);
  let rz = vec3f(0.0, 0.0, 1.0);

  if quad_id == 0u {
    return gpr_emit_quad(lv, vec3f(0.0, 0.35, -2.4), rx, ry, vec2f(3.2, 1.9), 0u, vp);
  }
  if quad_id == 1u {
    return gpr_emit_quad(lv, vec3f(0.15, 0.45, -2.25), rx, ry, vec2f(0.024, 1.25), 1u, vp);
  }
  if quad_id == 2u {
    return gpr_emit_quad(lv, vec3f(-0.92, 0.30, 0.02), rx, ry, vec2f(0.065, 0.66), 2u, vp);
  }
  if quad_id == 3u {
    return gpr_emit_quad(lv, vec3f(0.92, 0.30, 0.02), rx, ry, vec2f(0.065, 0.66), 2u, vp);
  }
  if quad_id == 4u {
    return gpr_emit_quad(lv, vec3f(0.0, 0.90, 0.02), rx, ry, vec2f(0.985, 0.065), 5u, vp);
  }
  if quad_id == 5u {
    return gpr_emit_quad(lv, vec3f(0.0, -0.30, 0.02), rx, ry, vec2f(0.985, 0.065), 5u, vp);
  }
  if quad_id == 6u {
    // Crimson foreground occluder rod strictly in front of the glass pane (z = +0.65).
    let tilt_u = normalize(vec3f(0.92, 0.39, 0.0));
    let tilt_v = normalize(vec3f(-0.39, 0.92, 0.0));
    return gpr_emit_quad(lv, vec3f(-0.08, 0.26, 0.65), tilt_u, tilt_v, vec2f(0.038, 0.72), 3u, vp);
  }
  return gpr_emit_quad(lv, vec3f(0.0, -0.42, -0.4), rx, -rz, vec2f(3.5, 2.6), 4u, vp);
}

@fragment
fn fs_opaque(in: QuadVert) -> @location(0) vec4f {
  // Call edge_spec_aa_frag unconditionally in uniform fragment flow.
  let frame = eo::edge_orthonormal_frame(in.normal, vec3f(1.0, 0.0, 0.0));
  let aa = eof::edge_spec_aa_frag(vec2f(0.14, 0.14), frame[2], frame[0], frame[1], 1.0, 0.25);

  if in.mat_id == 0u {
    // Slit spectrometer. Fine etched ticks and concentric reticle at the back plane.
    let q = in.world.xy-vec2f(-0.68,0.38);
    let r = length(q);
    let phase = fract(atan2(q.y,q.x)*19.09859);
    let ticks = select(0.0,1.0,phase < .15 && r > .49 && r < .56);
    let circles = 1.-smoothstep(.002,.009,min(abs(r-.46),abs(r-.66)));
    let lines = abs(fract((q.x+.16*q.y)*5.)-.5);
    let comb = (1.-smoothstep(.04,.12,lines))*smoothstep(.55,.9,q.x);
    let pool = exp(-abs(r-.51)*4.);
    let c = vec3f(.008,.014,.025)+vec3f(.04,.28,.43)*(pool+.24*exp(-3.*abs(q.y)))
      + vec3f(.55,2.,2.8)*(ticks+circles)+vec3f(3.2,1.26,.31)*comb*exp(-2.*abs(q.y));
    return vec4f(c,1.);
  }
  if in.mat_id == 1u {
    // Bright HDR studio slit behind the glass pane.
    return vec4f(vec3f(7.5, 6.8, 5.6), 1.0);
  }
  if in.mat_id == 3u {
    // Vivid crimson foreground rod strictly in front of glass: must NOT leak into refracted glass!
    let v = normalize(GPR_EYE - in.world);
    let shade = .06+.85*exp(-abs(in.uv.x-.27)*6.);
    return vec4f(ROD_GAIN*(vec3f(2.1, 0.016, 0.044) * shade + vec3f(1.,.52,.4)*exp(-abs(in.uv.x-.23)*69.)), 1.0);
  }
  if in.mat_id == 4u {
    let bars = abs(fract(in.world.x*3.15-.4)-.5);
    let pool = exp(-abs(in.world.z+.37)*1.6);
    return vec4f(vec3f(.009,.016,.027)+pool*(vec3f(.016,.08,.115)+
        vec3f(.42,.175,.035)*exp(-bars*7.)*smoothstep(.08,.8,in.world.x)),1.);
  }
  // Brushed dark steel window frame mullion using conductor Fresnel + fragment AA.
  let v = normalize(GPR_EYE - in.world);
  let l = normalize(vec3f(0.45, 0.72, 0.52));
  let h = normalize(v + l);
  let nk = eo::edge_gulbrandsen_nk_rgb(vec3f(0.45, 0.49, 0.55), vec3f(0.80, 0.85, 0.92));
  let f = eo::edge_conductor_fresnel_rgb(max(dot(v, h), 0.0), nk.n, nk.k);
  let nh = max(dot(in.normal, h), 0.0);
  let a2 = aa.alpha_xy.x * aa.alpha_xy.y;
  let denom = nh * nh * (a2 - 1.0) + 1.0;
  let spec = f * (a2 / max(3.14159265 * denom * denom, 1e-5)) * max(dot(in.normal, l), 0.0) * 0.45;
  let base = vec3f(0.04, 0.055, 0.075) + spec;
  let crossbar = select(in.uv.x,in.uv.y,in.mat_id==5u);
  let d = min(crossbar,1.-crossbar);
  let brush = .8+.2*fract(sin(floor(d*170.))*231.3);
  let lip = exp(-abs(d-.08)*120.);
  let seal = smoothstep(.13,.17,d);
  return vec4f(base*brush*(.18+seal)+vec3f(.48,.65,.83)*lip,1.);

}

// Pass 2: Copy OpaqueColor -> HdrColor so uncovered pixels preserve opaque radiance,
// then draw curved/raked glass pane with `blend: opaque` replacing covered glass pixels cleanly!
@vertex
fn vs_quad(@builtin(vertex_index) i: u32) -> @builtin(position) vec4f {
  let uv = vec2f(f32((i << 1u) & 2u), f32(i & 2u));
  return vec4f(uv * 2.0 - 1.0, 0.0, 1.0);
}

@fragment
fn fs_copy_opaque(@builtin(position) pos: vec4f) -> @location(0) vec4f {
  let dims = vec2i(textureDimensions(OpaqueColor));
  let px = clamp(vec2i(pos.xy), vec2i(0), max(dims - vec2i(1), vec2i(0)));
  return textureLoad(OpaqueColor, px, 0);
}

// Tessellated gently curved laminated glass pane (16x8 grid = 768 vertices) at z ~= 0.0.
@vertex
fn vs_glass_pane(@builtin(vertex_index) vid: u32) -> QuadVert {
  let nx = 16u;
  let ny = 8u;
  let cell = vid / 6u;
  let lv = vid % 6u;
  let ix = cell % nx;
  let iy = cell / nx;
  var offs = array<vec2u, 6>(
    vec2u(0u, 0u), vec2u(1u, 0u), vec2u(1u, 1u),
    vec2u(0u, 0u), vec2u(1u, 1u), vec2u(0u, 1u),
  );
  let o = offs[lv];
  let uv = vec2f(f32(ix + o.x) / f32(nx), f32(iy + o.y) / f32(ny));
  let sx = (uv.x * 2.0 - 1.0) * 0.855;
  let sy = (uv.y * 2.0 - 1.0) * 0.535;
  // Gentle cylindrical lens bow + bevel roll near the perimeter for real curved refraction!
  let bow = 0.28 * (1.0 - (sx / 0.855) * (sx / 0.855));
  let p = vec3f(sx, .28+(.02+sy)*(2.85-bow)/2.83, bow);
  let d_bow_dx = -0.56 * sx / (0.855 * 0.855);
  let n = normalize(vec3f(-d_bow_dx, 0.0, 1.0));
  let vp = gpr_view_proj(16.0 / 9.0);
  return QuadVert(vp * vec4f(p, 1.0), p, n, uv, 10u);
}

@fragment
fn fs_glass_pane(in: QuadVert) -> @location(0) vec4f {
  // MUST compute fragment derivatives in uniform control flow BEFORE manual depth discard!
  let n_raw = normalize(in.normal);
  let frame = eo::edge_orthonormal_frame(n_raw, vec3f(1.0, 0.0, 0.0));
  let aa = eof::edge_spec_aa_frag(vec2f(0.02, 0.02), frame[2], frame[0], frame[1], 1.0, 0.18);

  let dims_u = textureDimensions(OpaqueColor);
  let dims = vec2i(dims_u);
  let px = clamp(vec2i(in.clip.xy), vec2i(0), max(dims - vec2i(1), vec2i(0)));
  let scene_d = textureLoad(SceneDepth, px, 0);
  // Reject glass behind opaque foreground geometry (including the crimson foreground rod!).
  if in.clip.z >= scene_d {
    discard;
  }

  let v = normalize(GPR_EYE - in.world);
  let mu = max(dot(n_raw, v), 1e-4);
  let vp = gpr_view_proj(f32(dims_u.x) / max(f32(dims_u.y), 1.0));

  // Cauchy RGB IOR split at 650/532/450 nm.
  let vd = select(0.0, GLASS_VD, REFRACT_ON != 0u);
  let ior_rgb = glass::glass_cauchy_ior_rgb(GLASS_ND, vd);
  let sigma = glass::glass_sigma_from_color(vec3f(0.84, 0.96, 0.91), 0.35);
  var slab: GlassSlabRt;

  var refr_rgb = vec3f(0.0);


  let refl_dir = reflect(-v, n_raw);
  let env_refl = gpr_env(refl_dir) * (0.45 / (0.45 + max(aa.alpha_xy.x, aa.alpha_xy.y)));
  let env_thru = gpr_env(-v);

  for (var ch: u32 = 0u; ch < 3u; ch = ch + 1u) {
    let eta_g = ior_rgb[ch];
    let sn = glass::glass_refract_dir(v, n_raw, 1.0, eta_g);
    let atten = glass::glass_beer_lambert(sigma, PANE_THICKNESS_M / max(sn.cos_t, .25));
    let rt = glass::glass_incoherent_slab(vec3f(sn.fresnel), atten);
    slab.reflectance[ch] = rt.reflectance[ch];
    slab.transmittance[ch] = rt.transmittance[ch];

    let proj = glass::glass_screen_project_exit(in.world,n_raw,sn.wt,PANE_THICKNESS_M,vp,GPR_EYE,GPR_FWD);
    let center = (vec2f(px)+.5)/vec2f(dims);
    // Validate the fallback against the exit too. Preserve missing bilinear
    // mass per wavelength instead of mixing a rod into its neighbours.
    let wc = glass::glass_screen_validate_tap(center,proj.z,gpr_decode_z(scene_d),0.,.001,.04);
    let fallback = mix(env_thru[ch],textureLoad(OpaqueColor,px,0)[ch],wc);
    var value = fallback;
    if REFRACT_ON != 0u && sn.valid_refract != 0u && proj.w > .5 {
      let q = proj.xy*vec2f(dims)-.5;
      for (var j=0; j<4; j++) {
        let corner = vec2i(j%2,j/2);
        let tap = vec2i(floor(q))+corner;
        if any(tap<vec2i(0)) || any(tap>=dims) { continue; }
        let w = 1.-abs(fract(q)-vec2f(corner));
        let z = gpr_decode_z(textureLoad(SceneDepth,tap,0));
        let ok = glass::glass_screen_validate_tap((vec2f(tap)+.5)/vec2f(dims),proj.z,z,0.,.001,.04);
        if ok > 0. { value += w.x*w.y*ok*(textureLoad(OpaqueColor,tap,0)[ch]-fallback); }
      }
    }
    refr_rgb[ch] = value;
  }
  let comp = glass::glass_screen_composite(refr_rgb,1.,env_thru,env_refl,slab);

  // Generic 32 mm perimeter gasket frost & dust (distance inward from pane border in metres).
  let d_edge_x = min(in.uv.x, 1.0 - in.uv.x) * 1.71;
  let d_edge_y = min(in.uv.y, 1.0 - in.uv.y) * 1.07;
  let d_edge = min(d_edge_x, d_edge_y);
  let grit = 0.55 + 0.45 * fract(sin(dot(floor(in.world.xy * 180.0), vec2f(12.9898, 78.233))) * 43758.5453);
  let dust = glass::glass_laminate_edge(
    d_edge, 0.032, 0.012, grit, FROST_DENSITY, vec3f(0.42, 0.52, 0.64), 0.35, mu
  );
  let dust_irrad = vec3f(0.95, 1.15, 1.45);
  let final_rgb = comp.color * dust.transmittance + dust.scatter_weight * dust_irrad;
  return vec4f(min(max(final_rgb, vec3f(0.0)), vec3f(65000.0)), 1.0);
}

@fragment
fn fs_present(@builtin(position) pos: vec4f) -> @location(0) vec4f {
  let dims = vec2i(textureDimensions(SrcImg));
  let px = clamp(vec2i(pos.xy), vec2i(0), max(dims - vec2i(1), vec2i(0)));
  let c = max(textureLoad(SrcImg, px, 0).rgb, vec3f(0.0));
  let mapped = clamp((c * (2.51 * c + 0.03)) / max(c * (2.43 * c + 0.59) + 0.14, vec3f(1e-5)), vec3f(0.0), vec3f(1.0));
  return vec4f(mapped, 1.0);
}
