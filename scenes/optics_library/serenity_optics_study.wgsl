// SPDX-License-Identifier: Apache-2.0
// Non-destructive Serenity optical showcase applying 100% upstream geometry-agnostic
// `stdlib/materials/edge_optics.wgsl`, `stdlib/materials/glass.wgsl`, and `stdlib/post/light_wrap.loft`:
//   - Left bay:  Orbital Bridge raked laminated windscreen (32 mm gasket dust via `glass_laminate_edge`,
//                incoherent slab via `glass_incoherent_slab`), Prussian-blue steel center mullion &
//                chrome grab bar (`edge_gulbrandsen_nk_rgb` + `edge_ray_cone_footprint`), backlit by
//                luminous orbital Earth limb & oxygen airglow wrapped softly across dark mullions.
//   - Right bay: Turned metallic hull collar, brushed steel/copper feed tubes (`edge_ray_cone_footprint`
//                + `edge_bevel_and_crevice`), and cylindrical fused-quartz feed tube (nd=1.458, V_d=67.8)
//                refracting glowing reactor core embers via `glass_refract_dir` + `glass_beer_lambert`.
//@import "../../stdlib/materials/edge_optics.wgsl" as eo
//@import "../../stdlib/materials/glass.wgsl" as glass


@group(3) @binding(0) var BeautyOut: texture_storage_2d<rgba16float, write>;
@group(3) @binding(1) var GuideOut: texture_storage_2d<rgba16float, write>;
@group(3) @binding(2) var SrcImg: texture_2d<f32>;

const SER_SKY: u32 = 0u;
const SER_MULLION: u32 = 1u;
const SER_GRAB_BAR: u32 = 2u;
const SER_COLLAR: u32 = 3u;
const SER_TUBE_COPPER: u32 = 4u;
const SER_QUARTZ: u32 = 5u;
const SER_SILL: u32 = 6u;

fn ser_orbital_sky(rd: vec3f) -> vec3f {
  // Orbital Earth horizon curve + green O(1S) 557.7 nm airglow ribbon + crisp starfield.
  let h = rd.y + 0.14 + 0.22 * rd.x * rd.x;
  let earth = 1.-smoothstep(-.18,.01,h);
  let limb = exp(-pow(abs(h - 0.015) / 0.015, 2.0));
  let airglow = exp(-pow(abs(h - 0.075) / 0.006, 2.0));
  var uv = vec2f(rd.x,h*2.5)*24.;
  var clouds = 0.;
  var amp = .56;
  for (var k=0;k<6;k++) {
    let cell = floor(uv);
    let f = smoothstep(vec2f(0.),vec2f(1.),fract(uv));
    let base = dot(cell,vec2f(1.,117.));
    let v = fract(sin(vec4f(base)+vec4f(0.,1.,117.,118.))*41253.);
    clouds += amp*mix(mix(v.x,v.y,f.x),mix(v.z,v.w,f.x),f.y);
    uv = mat2x2f(vec2f(1.62,1.23),vec2f(-1.23,1.62))*uv;
    amp *= .52;
  }
  var sky = vec3f(0.004, 0.007, 0.014);
  sky = sky + vec3f(0.018, 0.075, 0.18) * (earth * (0.45 + 0.55 * clouds));
  sky = sky + vec3f(.21, .68, 1.95) * limb;
  sky = sky + vec3f(0.055, 0.29, 0.12) * airglow;
  sky += vec3f(.32,.41,.49)*earth*smoothstep(.47,.87,clouds);
  sky += vec3f(.12,.26,.48)*exp(-abs(h)*23.);
  // Crisp sub-pixel stars above the horizon (must remain sharp with 0 light-wrap bleed).
  let cell = floor(rd.xy * 110.0);
  let star_h = fract(sin(dot(cell, vec2f(127.1, 311.7))) * 43758.5453);
  if star_h > 0.992 && h > 0.10 {
    let f = fract(rd.xy * 110.0) - vec2f(0.5);
    sky = sky + vec3f(3.2, 3.4, 3.8) * exp(-dot(f, f) * 42.0);
  }
  return sky;
}

fn ser_ember_core(p: vec3f) -> vec3f {
  // Glowing reactor plasma & banked ember filaments inside the quartz feed tube.
  let q = p - vec3f(0.62, 0.02, -0.15);
  let r = length(q.xz);
  let twist = q.y*18.+2.*sin(q.y*8.);
  let filament = q.x-.027*sin(twist)-.006*sin(81.*q.y);
  let stream = exp(-abs(filament)*157.) + .42*exp(-abs(q.x+.045*sin(twist+1.))*220.);
  let core = exp(-r*r*715.);
  let bands = .65+.35*sin(q.y*61.+sin(q.x*78.)+sin(q.y*137.));
  return vec3f(3.6,.86,.15)*stream*(.5+bands)+vec3f(1.3,.13,.014)*core*bands+
      vec3f(.27,.023,.004)*exp(-r*r*75.);

}

fn ser_sd_box(p: vec3f, b: vec3f) -> f32 {
  let q = abs(p) - b;
  return length(max(q, vec3f(0.0))) + min(max(q.x, max(q.y, q.z)), 0.0);
}

fn ser_sd_cap_y(p: vec3f, c: vec3f, hh: f32, r: f32) -> f32 {
  let q = p - c;
  return length(vec3f(q.x, q.y - clamp(q.y, -hh, hh), q.z)) - r;
}

fn ser_sd_cap_x(p: vec3f, c: vec3f, hh: f32, r: f32) -> f32 {
  let q = p - c;
  return length(vec3f(q.x - clamp(q.x, -hh, hh), q.y, q.z)) - r;
}

fn ser_map(p: vec3f) -> vec2f {
  // Left bay: raked bridge mullion, sill, and overhead chrome grab bar.
  let d_mull = ser_sd_box(p - vec3f(-0.46, 0.04, 0.10), vec3f(0.048, 0.56, 0.055)) - 0.008;
  var best = vec2f(d_mull, f32(SER_MULLION));

  let d_sill = ser_sd_box(p - vec3f(-0.46, -0.59, 0.14), vec3f(0.67, 0.22, 0.16)) - 0.012;
  if d_sill < best.x { best = vec2f(d_sill, f32(SER_SILL)); }

  let d_bar = ser_sd_cap_x(p, vec3f(-0.46, 0.36, 0.24), 0.42, 0.016);
  if d_bar < best.x { best = vec2f(d_bar, f32(SER_GRAB_BAR)); }

  // Right bay: turned steel collar rings, copper hydraulic tubes, and quartz feed tube.
  let d_c1 = length(vec2f(length((p - vec3f(0.62, 0.34, -0.15)).xz) - 0.21, p.y - 0.34)) - 0.036;
  let d_c2 = length(vec2f(length((p - vec3f(0.62, -0.30, -0.15)).xz) - 0.21, p.y + 0.30)) - 0.036;
  let barrel = p-vec3f(.62,.02,-.15);
  let radial = length(barrel.xz);
  let a = abs(barrel.y);
  let ribs = max(abs(fract(a*36.)-.5)*.02778-.006,radial-.191);
  let drum = max(.324-a,min(radial-.17,ribs))-.003;
  let flange = max(abs(a-.288)-.019,radial-.219)-.004;
  let d_col = min(min(d_c1,d_c2),min(drum,flange));
  if d_col < best.x { best = vec2f(d_col, f32(SER_COLLAR)); }

  let d_t1 = ser_sd_cap_y(p, vec3f(0.32, 0.02, -0.02), 0.84, 0.018);
  let d_t2 = ser_sd_cap_y(p, vec3f(0.92, 0.02, -0.02), 0.84, 0.014);
  let strutMount = ser_sd_box(vec3f(p.x-.62,abs(p.y-.02)-.38,p.z+.055),vec3f(.324,.034,.044))-.008;
  let d_tube = min(strutMount,min(d_t1,d_t2));
  if d_tube < best.x { best = vec2f(d_tube, f32(SER_TUBE_COPPER)); }

  let d_quartz = ser_sd_cap_y(p, vec3f(0.62, 0.02, -0.15), 0.34, 0.145);
  if d_quartz < best.x { best = vec2f(d_quartz, f32(SER_QUARTZ)); }

  let strut = ser_sd_box(p-vec3f(.14,.0,.02),vec3f(.067,1.,.146))-.012;
  let roof = ser_sd_box(p-vec3f(-.42,.6,.0),vec3f(.6,.119,.18))-.014;
  let seal = ser_sd_box(p-vec3f(-.46,.0,.11),vec3f(.067,.69,.018))-.005;
  let bars = min(strut,min(roof,seal));
  if bars<best.x {best=vec2f(bars,f32(SER_MULLION));}
  let stud = length(vec3f(abs(p.x+.46)-.027,fract(p.y*5.)*.2-.1,p.z-.161))-.009;
  let spine = ser_sd_cap_y(p,vec3f(-.46,.0,.17),.69,.009);
  if min(spine,stud)<best.x {best=vec2f(min(spine,stud),f32(SER_TUBE_COPPER));}
  return best;
}

fn ser_normal(p: vec3f) -> vec3f {
  let e = 0.0005;
  let gx = ser_map(p + vec3f(e, 0.0, 0.0)).x - ser_map(p - vec3f(e, 0.0, 0.0)).x;
  let gy = ser_map(p + vec3f(0.0, e, 0.0)).x - ser_map(p - vec3f(0.0, e, 0.0)).x;
  let gz = ser_map(p + vec3f(0.0, 0.0, e)).x - ser_map(p - vec3f(0.0, 0.0, e)).x;
  return normalize(vec3f(gx, gy, gz));
}

fn ser_shade_metal(
  p: vec3f, n: vec3f, v: vec3f, rd: vec3f, t_hit: f32, pixel_angle: f32,
  id: u32, optics_on: bool
) -> vec3f {
  let axis = select(vec3f(0.0, 1.0, 0.0), vec3f(1.0, 0.0, 0.0), id == SER_GRAB_BAR);
  let frame = eo::edge_orthonormal_frame(n, axis);
  let t0 = frame[0];
  let b0 = frame[1];

  var f0 = vec3f(0.35, 0.40, 0.48);
  var edge_tint = vec3f(0.76, 0.84, 0.94);
  var metal = 0.85;
  var alpha_in = vec2f(0.14, 0.22);
  var inv_r = 12.0;

  if id == SER_GRAB_BAR {
    f0 = vec3f(0.78, 0.82, 0.86); edge_tint = vec3f(0.95, 0.97, 1.0); metal = 1.0;
    alpha_in = vec2f(0.03, 0.08); inv_r = 1.0 / 0.016;
  } else if id == SER_COLLAR {
    f0 = vec3f(0.56, 0.60, 0.66); edge_tint = vec3f(0.86, 0.90, 0.96); metal = 1.0;
    alpha_in = vec2f(0.06, 0.16); inv_r = 1.0 / 0.036;
  } else if id == SER_TUBE_COPPER {
    f0 = vec3f(0.90, 0.56, 0.36); edge_tint = vec3f(0.98, 0.82, 0.66); metal = 1.0;
    alpha_in = vec2f(0.04, 0.13); inv_r = 1.0 / 0.016;
  } else if id == SER_SILL {
    f0 = vec3f(0.14, 0.20, 0.28); edge_tint = vec3f(0.45, 0.55, 0.68); metal = 0.45;
    alpha_in = vec2f(0.22, 0.22); inv_r = 18.0;
  }

  let op = EdgeShapeOp(vec4f(0.0, 0.0, 0.0, inv_r), 1u, 0u, 0u, 0u);
  let curv = eo::edge_curvature_from_shape(op);
  let aa_str = select(0.0, 1.0, optics_on);
  let filt = eo::edge_ray_cone_footprint(alpha_in, n, t0, b0, rd, t_hit * pixel_angle, op, aa_str, 0.25);
  let bev = eo::edge_bevel_and_crevice(filt.alpha_xy, curv, 0.010, 0.22, 0.40 * aa_str, 0.25 * aa_str, 1.0, 0.30);
  let nk = eo::edge_gulbrandsen_nk_rgb(f0, edge_tint);

  // Orbital earthshine key + warm tungsten bridge downlight + reactor ember bounce.
  let l_earth = normalize(vec3f(-0.22, 0.36, -0.90));
  let l_warm = normalize(vec3f(0.35, 0.78, 0.52));
  let l_core = normalize(vec3f(0.62, 0.02, -0.15) - p);
  let core_att = 1.0 / (1.0 + 18.0 * dot(vec3f(0.62, 0.02, -0.15) - p, vec3f(0.62, 0.02, -0.15) - p));

  var col = vec3f(0.0);
  let lights = array<vec3f, 3>(l_earth, l_warm, l_core);
  let colors = array<vec3f, 3>(
    vec3f(0.95, 1.95, 3.40),
    vec3f(1.85, 0.92, 0.36),
    vec3f(3.8, 1.15, 0.24) * core_att,
  );
  let a = max(bev.alpha_eff, vec2f(0.002));
  let nv = max(dot(n, v), 1e-4);

  for (var li: u32 = 0u; li < 3u; li = li + 1u) {
    let l = lights[li];
    let nl = dot(n, l);
    if nl > 1e-4 {
      let h = normalize(v + l);
      let nh = max(dot(n, h), 0.0);
      let vh = max(dot(v, h), 0.0);
      let ht = dot(h, filt.major_tangent);
      let hb = dot(h, filt.bitangent);
      let q = (ht * ht) / (a.x * a.x) + (hb * hb) / (a.y * a.y) + nh * nh;
      let d = 1.0 / max(3.14159265 * a.x * a.y * q * q, 1e-12);
      let mv = length(vec3f(a.x * dot(v, filt.major_tangent), a.y * dot(v, filt.bitangent), nv));
      let ml = length(vec3f(a.x * dot(l, filt.major_tangent), a.y * dot(l, filt.bitangent), nl));
      let vis = 0.5 / max(nl * mv + nv * ml, 1e-8);
      let f = eo::edge_conductor_fresnel_rgb(vh, nk.n, nk.k);
      let diff = f0 * (1.0 - metal) * (vec3f(1.0) - f) * (nl * 0.318309886);
      col = col + (diff + f * (d * vis * nl)) * colors[li];
    }
  }
  let refl = reflect(-v, n);
  let f_env = eo::edge_conductor_fresnel_rgb(nv, nk.n, nk.k);
  col = col + (f_env * ser_orbital_sky(refl) * (0.30 / (0.30 + max(a.x, a.y))) + f0 * (1.0 - metal) * vec3f(0.018, 0.028, 0.045)) * bev.crevice_vis;
  let machined = .85+.15*fract(sin(floor(p.y*940.))*171.);
  let source = vec3f(.38,.7,.98)*exp(-abs(refl.x+.58)*14.)+
    vec3f(1.1,.38,.095)*exp(-abs(refl.x-.36)*12.);
  let inset = exp(-abs(p.y+.402)*390.)*smoothstep(.46,.48,fract(p.x*13.));
  if id==SER_SILL {col+=vec3f(2.,.55,.075)*inset;}
  return (col+f_env*source*.62)*machined;
}

// Pass the comparison switch as a function argument. This keeps boolean
// expressions out of the Metal pipeline parameter specialization step.
@compute @workgroup_size(8, 8)
fn render_serenity_optics(@builtin(global_invocation_id) gid: vec3u) {
  render_serenity_optics_at(gid,true);
}

@compute @workgroup_size(8, 8)
fn render_serenity_optics_control(@builtin(global_invocation_id) gid: vec3u) {
  render_serenity_optics_at(gid,false);
}

fn render_serenity_optics_at(gid: vec3u, optics_on: bool) {
  let dims = textureDimensions(BeautyOut);
  if gid.x >= dims.x || gid.y >= dims.y {
    return;
  }
  let px = vec2i(gid.xy);
  let uv = (vec2f(gid.xy) + vec2f(0.5)) / max(vec2f(dims), vec2f(1.0));
  let aspect = f32(dims.x) / max(f32(dims.y), 1.0);
  let ndc = vec2f((uv.x * 2.0 - 1.0) * aspect, 1.0 - uv.y * 2.0);

  let eye = vec3f(-0.04, 0.105, 2.25);
  let fwd = vec3f(.0747418,-.03587606,-.99655736);
  let right = vec3f(.99439956,.07756317,.07178769);
  let up = vec3f(-.07472068,.99634174,-.04147235);
  let focal = 3.82;
  let rd = normalize(fwd * focal + right * ndc.x + up * ndc.y);
  let pixel_angle = 2.0 / (max(f32(dims.y), 1.0) * focal);

  var t = 0.0;
  var hit_id = SER_SKY;
  for (var step: u32 = 0u; step < 96u; step = step + 1u) {
    let h = ser_map(eye + rd * t);
    if h.x < 0.0004 {
      hit_id = u32(h.y + 0.5);
      break;
    }
    t = t + max(h.x, 0.0003);
    if t > 14.0 {
      break;
    }
  }

  var col = vec3f(0.0);
  var out_n = vec3f(0.0, 0.0, 1.0);
  var out_z = 0.0;

  if hit_id == SER_SKY {
    col = ser_orbital_sky(rd);
    // Left bay raked laminated windscreen plane at z = -0.10 (x in [-1.05, 0.08], y in [-0.36, 0.56]).
    if optics_on && rd.z < -0.1 {
      let tw = (-.10-eye.z+.225*eye.y)/(rd.z-.225*rd.y);
      let pw = eye + rd * tw;
      if pw.x > -1.05 && pw.x < 0.08 && pw.y > -0.36 && pw.y < 0.56 {
        let nw = normalize(vec3f(0.0, -0.22, 0.975));
        let mu = max(dot(nw, -rd), 1e-4);
        let sn = glass::glass_snell_fresnel(mu, 1.0, 1.52);
        let sigma = glass::glass_sigma_from_color(vec3f(0.92, 0.97, 0.95), 0.10);
        let slab = glass::glass_incoherent_slab(vec3f(sn.fresnel), glass::glass_beer_lambert(sigma, 0.018 / max(sn.cos_t, 0.25)));
        // Generic 32 mm perimeter gasket frost/dust measured inward from mullion/sill border.
        let d_mull = abs(pw.x + 0.46) - 0.056;
        let d_sill = pw.y + 0.36;
        let d_edge = max(min(d_mull, d_sill), 0.0);
        let grit = 0.45 + 0.55 * fract(sin(dot(floor(pw.xy * 190.0), vec2f(12.9898, 78.233))) * 43758.5453);
        let dust = glass::glass_laminate_edge(d_edge, 0.032, 0.008, grit, 0.42, vec3f(0.45, 0.62, 0.85), 0.45, mu);
        let inner_refl = vec3f(0.18, 0.11, 0.05) * (1.-smoothstep(-.36,.15,pw.y)) + vec3f(0.06, 0.16, 0.28);
        col = (col * slab.transmittance + slab.reflectance * inner_refl * 0.35) * dust.transmittance
          + dust.scatter_weight * vec3f(0.85, 1.35, 2.20);
      }
    }
  } else if hit_id == SER_QUARTZ {
    // Cylindrical fused-quartz feed tube (nd=1.458, V_d=67.8) with double-wall Cauchy refraction & embers.
    let p = eye + rd * t;
    let n = ser_normal(p);
    let v = -rd;
    out_n = n;
    out_z = dot(p - eye, fwd);
    let ior_rgb = glass::glass_cauchy_ior_rgb(1.458, select(0.0, 67.8, optics_on));
    let sigma = glass::glass_sigma_from_color(vec3f(0.95, 0.98, 0.96), 0.12);
    let refl = ser_orbital_sky(reflect(-v, n)) * 0.38 + vec3f(0.9, 1.2, 1.6) * pow(max(dot(reflect(-v, n), normalize(vec3f(0.4, 0.7, 0.5))), 0.0), 48.0);
    for (var ch: u32 = 0u; ch < 3u; ch = ch + 1u) {
      let sn = glass::glass_refract_dir(v, n, 1.0, ior_rgb[ch]);
      // Intersect the 133 mm inner cylinder. TIR at the inner wall
      // contributes reflection only in this two-interface preview.
      let u = p.xz-vec2f(.62,-.15);
      let d = sn.wt.xz;
      let b = dot(u,d);
      let det = b*b-dot(d,d)*(dot(u,u)-.133*.133);
      let wall = (-b-sqrt(max(det,0.)))/max(dot(d,d),1e-5);
      let inner = p+sn.wt*wall;
      let ni = normalize(vec3f(inner.x-.62,0.,inner.z+.15));
      let exit = glass::glass_refract_dir(-sn.wt,ni,ior_rgb[ch],1.);
      let a = glass::glass_beer_lambert(sigma,wall);
      let trans = select(0.,(1.-sn.fresnel)*(1.-exit.fresnel)*a[ch],det>0. && exit.valid_refract!=0u);
      let thru = ser_ember_core(inner + exit.wt*.115) + ser_orbital_sky(exit.wt)*.12;
      let stripe = exp(-abs(dot(reflect(-v,n),vec3f(1.,0.,0.))+.74)*28.);
      col[ch] = mix(refl[ch]+vec3f(.8,1.8,3.)[ch]*stripe,thru[ch],trans);
      if !optics_on {col[ch]=ser_ember_core(p+rd*.14)[ch];}
    }
  } else {
    let p = eye + rd * t;
    let n = ser_normal(p);
    out_n = n;
    out_z = dot(p - eye, fwd);
    col = ser_shade_metal(p, n, -rd, rd, t, pixel_angle, hit_id, optics_on);
  }

  textureStore(BeautyOut, px, vec4f(min(max(col, vec3f(0.0)), vec3f(65000.0)), 1.0));
  textureStore(GuideOut, px, vec4f(out_n, out_z));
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
