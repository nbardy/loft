// Generic single-pass analytical 3D wireframe & storyboard shader.
// Reads a flat storage table of WirePrim shapes (spheres, bones/segments,
// contact/shockwave rings, crater/plume cones, emissive orbs) — zero
// raymarching loops, zero bespoke Python mirrors, <2 ms per frame on GPU.
//
// WirePrim layout (4 x vec4f = 64 bytes):
//   kind_r: x = kind (0=sphere, 1=segment, 2=ring, 3=cone/plume, 4=emissive_orb)
//           y = radius / thickness
//           z = rim_width / half_width / ring_count
//           w = panel_mask (-1 = all panels, >=0 = specific panel index)
//   a:      xyz = center / seg_start / cone_base, w = extra
//   b:      xyz = seg_end / (height, r_base, r_top) for cone, w = extra
//   color:  rgb = wireframe/rim color, a = opacity / fill_alpha

struct WirePrim {
  kind_r: vec4f,
  a: vec4f,
  b: vec4f,
  color: vec4f,
}

struct WireCamera {
  eye_fov: vec4f,      // xyz = eye, w = fov_rad
  target_grid: vec4f,  // xyz = target, w = grid_y
  grid_meta: vec4f,    // x = cols, y = rows, z = prim_count, w = aspect
}

@group(1) @binding(0) var<storage, read> WirePrims: array<WirePrim>;
@group(1) @binding(1) var<storage, read> WireCams: array<WireCamera>;

struct WireVert {
  @builtin(position) clip: vec4f,
  @location(0) uv: vec2f,
}

@vertex fn vs_wire(@builtin(vertex_index) vi: u32) -> WireVert {
  let p = vec2f(select(-1.0, 3.0, vi == 1u), select(-1.0, 3.0, vi == 2u));
  let uv = vec2f(0.5 * p.x + 0.5, 0.5 - 0.5 * p.y);
  return WireVert(vec4f(p, 0.0, 1.0), uv);
}

fn wire_cone_rings(ro: vec3f, rd: vec3f, base: vec3f, h: f32, r0: f32, r1: f32, n_rings: f32) -> vec2f {
  let count = clamp(u32(round(n_rings)), 2u, 10u);
  var best_t = 1e9;
  var best_a = 0.0;
  for (var i = 0u; i < count; i = i + 1u) {
    let f = f32(i) / f32(count - 1u);
    let c = vec3f(base.x, base.y + f * h, base.z);
    let r = mix(r0, r1, f);
    let hit = {{RING_HIT}}(ro, rd, c, r, max(0.03, 0.018 * r));
    if hit.x > 0.0 && hit.x < best_t && hit.y > 0.02 {
      best_t = hit.x;
      best_a = max(best_a, hit.y);
    }
  }
  if best_t > 1e8 { return vec2f(-1.0, 0.0); }
  return vec2f(best_t, best_a);
}

@fragment fn fs_wire(in: WireVert) -> @location(0) vec4f {
  let c0 = WireCams[0];
  let cols = max(1.0, c0.grid_meta.x);
  let rows = max(1.0, c0.grid_meta.y);
  let prim_n = u32(max(0.0, c0.grid_meta.z));
  let panel = {{PANEL}}(in.uv, cols, rows, 0.012);
  if panel.w < 0.5 {
    return vec4f(0.04, 0.05, 0.07, 1.0);
  }

  let pid = u32(panel.z);
  let cam = WireCams[min(pid, arrayLength(&WireCams) - 1u)];
  let aspect = select(cam.grid_meta.w, 1.5, cam.grid_meta.w <= 0.01);
  let ro = cam.eye_fov.xyz;
  let rd = {{RAY}}(panel.xy, ro, cam.target_grid.xyz, cam.eye_fov.w, aspect);

  // Clean studio dark slate background gradient.
  var col = mix(vec3f(0.045, 0.052, 0.075), vec3f(0.085, 0.095, 0.130), 1.0 - panel.y);
  var depth = 1e9;

  // Ground reference grid.
  let gh = {{GRID_HIT}}(ro, rd, cam.target_grid.w, 1.0, 0.032, 26.0);
  if gh.x > 0.0 && gh.y > 0.0 {
    col = mix(col, vec3f(0.22, 0.28, 0.38), gh.y * 0.45);
    depth = gh.x;
  }

  // Pass 1: Solid dark envelopes (spheres & emissive orbs) with z-buffer depth.
  for (var i = 0u; i < prim_n; i = i + 1u) {
    let pr = WirePrims[i];
    if pr.kind_r.w >= 0.0 && u32(round(pr.kind_r.w)) != pid { continue; }
    let kind = u32(round(pr.kind_r.x));
    if kind == 0u || kind == 4u {
      let sh = {{SPHERE_HIT}}(ro, rd, pr.a.xyz, pr.kind_r.y);
      if sh.x > 0.0 && sh.x < depth {
        depth = sh.x;
        if kind == 4u {
          let core = mix(pr.color.rgb * 1.4, vec3f(1.0, 0.92, 0.65), pow(sh.y, 2.0));
          col = core;
        } else {
          let fill_rgb = vec3f(0.025, 0.028, 0.036);
          col = {{SPHERE_SHADE}}(sh.y, pr.kind_r.z, fill_rgb, pr.color.rgb);
        }
      }
    }
  }

  // Pass 2: Wireframe skeleton bones, contact rings & volcanic crater/plume rings.
  for (var i = 0u; i < prim_n; i = i + 1u) {
    let pr = WirePrims[i];
    if pr.kind_r.w >= 0.0 && u32(round(pr.kind_r.w)) != pid { continue; }
    let kind = u32(round(pr.kind_r.x));
    if kind == 1u {
      let bh = {{SEG_HIT}}(ro, rd, pr.a.xyz, pr.b.xyz, pr.kind_r.y);
      if bh.x > 0.0 && bh.y > 0.0 {
        // Slightly occluded bones still ghost through at 30% so IK joints stay readable.
        let vis = select(0.32, 1.0, bh.x <= depth + 0.15);
        col = mix(col, pr.color.rgb, bh.y * pr.color.a * vis);
      }
    } else if kind == 2u {
      let rh = {{RING_HIT}}(ro, rd, pr.a.xyz, pr.kind_r.y, pr.kind_r.z);
      if rh.x > 0.0 && rh.y > 0.0 {
        let vis = select(0.35, 1.0, rh.x <= depth + 0.12);
        col = mix(col, pr.color.rgb, rh.y * pr.color.a * vis);
      }
    } else if kind == 3u {
      let ch = wire_cone_rings(ro, rd, pr.a.xyz, pr.b.x, pr.b.y, pr.b.z, pr.kind_r.z);
      if ch.x > 0.0 && ch.y > 0.0 {
        let vis = select(0.28, 1.0, ch.x <= depth + 0.20);
        col = mix(col, pr.color.rgb, ch.y * pr.color.a * vis);
      }
    }
  }

  // Filmic curve + sRGB.
  let mapped = col / (vec3f(1.0) + col);
  return vec4f(pow(clamp(mapped, vec3f(0.0), vec3f(1.0)), vec3f(1.0 / 2.2)), 1.0);
}
