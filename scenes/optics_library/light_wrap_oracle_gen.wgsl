// SPDX-License-Identifier: Apache-2.0
// Deterministic multi-zone synthetic HDR + Linear Guide oracle generator
// exercising every Astra Gate-1 §8.2 light-wrap invariant in one scene:
//   Row 0 (y in [0,  64)): Uniform depth & color field (left) | Uniform depth step (right)
//   Row 1 (y in [64, 128)): Steep continuous perspective plane (left) | Isolated bright magenta occluder + 2nd blocker (right)
//   Row 2 (y in [128,192)): 1-px sky hole in dark wall (left) | 1-px dark rod against bright sky (right)
// Supports odd dimensions (e.g. 193x193) and dumps linear HDR delta stats into OracleStats.

// loft-struct: OracleStatRow
struct OracleStatRow {
  zone_max_delta: vec4f,
  zone_misc: vec4f,
}

@group(2) @binding(0) var<storage, read_write> OracleStats: array<OracleStatRow>;

@group(3) @binding(0) var BeautyOut: texture_storage_2d<rgba16float, write>;
@group(3) @binding(1) var GuideOut: texture_storage_2d<rgba16float, write>;
@group(3) @binding(2) var SrcA: texture_2d<f32>;
@group(3) @binding(3) var SrcB: texture_2d<f32>;

@compute @workgroup_size(8, 8)
fn gen_oracle_plate(@builtin(global_invocation_id) gid: vec3u) {
  let dims = textureDimensions(BeautyOut);
  if gid.x >= dims.x || gid.y >= dims.y {
    return;
  }
  let x = i32(gid.x);
  let y = i32(gid.y);
  let w = i32(dims.x);
  let h = i32(dims.y);
  let half_w = w / 2;
  let band = h / 3;

  var rgb = vec3f(0.5, 0.5, 0.5);
  var z = 2.0;

  if y < band {
    if x < half_w {
      // Zone 0: Uniform field (depth step, uniform 0.5 gray everywhere).
      rgb = vec3f(0.5, 0.5, 0.5);
      z = select(2.0, 15.0, x > half_w/2);
    } else {
      // Zone 1: Uniform depth step at x == half_w + half_w/2:
      // Left half = dark foreground wall z=2.0m, Right half = bright background z=14.0m.
      let edge_x = half_w + half_w / 2;
      if x < edge_x {
        rgb = vec3f(0.06, 0.08, 0.10);
        z = 2.0;
      } else {
        rgb = vec3f(5.5, 4.2, 2.8);
        z = 14.0;
      }
    }
  } else if y < 2 * band {
    if x < half_w {
      // Zone 2: Steep continuous perspective plane (exact affine in 1/z: w from 0.85 down to 0.06).
      let u = f32(x) / max(f32(half_w - 1), 1.0);
      let inv_z = mix(0.85, 0.06, u);
      z = 1.0 / inv_z;
      // Bright luminance ramp along the plane to prove slope rejection even with excess luminance!
      let lum = mix(0.08, 5.0, u);
      rgb = vec3f(lum, lum * 0.92, lum * 0.85);
    } else {
      // Zone 3: Isolated bright magenta occluder (z=1.0m) in front of mid-wall (z=3.0m) & bright bg (z=20.0m).
      let cx = half_w + half_w / 2;
      if x < cx {
        rgb = vec3f(0.05, 0.06, 0.08);
        z = 3.0;
      } else if x == cx {
        // Bright magenta foreground occluder at z=1.0m: MUST contribute 0 magenta to z=3.0m wall AND block z=20m!
        rgb = vec3f(7.5, 0.0, 7.5);
        z = 1.0;
      } else {
        // Bright yellow-white distant background at z=20.0m behind the occluder.
        rgb = vec3f(6.0, 5.5, 4.0);
        z = 20.0;
      }
    }
  } else {
    if x < half_w {
      // Zone 4: 1-px bright sky hole at (half_w/2, 2*band + band/2) inside dark foreground wall z=2.0m.
      let hx = half_w / 2;
      let hy = 2 * band + band / 2;
      if x == hx && y == hy {
        rgb = vec3f(8.0, 7.0, 6.0);
        z = 0.0; // sky!
      } else {
        rgb = vec3f(0.05, 0.06, 0.08);
        z = 2.0;
      }
    } else {
      // Zone 5: 1-px dark vertical rod (z=2.0m) against bright sky (z=0.0).
      let rx = half_w + half_w / 2;
      if x == rx {
        rgb = vec3f(0.04, 0.05, 0.07);
        z = 2.0;
      } else {
        rgb = vec3f(4.5, 5.5, 7.0);
        z = 0.0; // sky!
      }
    }
  }

  let px = vec2i(gid.xy);
  textureStore(BeautyOut, px, vec4f(rgb, 1.0));
  textureStore(GuideOut, px, vec4f(0.0, 0.0, 1.0, z));
}

// Single-thread deterministic diagnostic scan of linear HDR `SrcB - SrcA` across all 6 zones.
// Writes exact zone maxima/minima into `OracleStats[0..1]` for CPU/Python readback verification.
@compute @workgroup_size(1)
fn measure_oracle(@builtin(global_invocation_id) gid: vec3u) {
  if gid.x != 0u {
    return;
  }
  let dims = vec2i(textureDimensions(SrcA));
  let w = dims.x;
  let h = dims.y;
  let half_w = w / 2;
  let band = h / 3;
  let margin = 8;

  var uniform_max = 0.0;
  var step_fg_max = 0.0;
  var step_bg_max = 0.0;
  var slope_max = 0.0;
  var occluder_leak_max = 0.0;
  var sky_recv_max = 0.0;
  var hole_adj_max = 0.0;
  var rod_wrap_max = 0.0;

  let edge_x = half_w + half_w / 2;
  let occ_cx = half_w + half_w / 2;
  let hx = half_w / 2;
  let hy = 2 * band + band / 2;
  let rx = half_w + half_w / 2;

  for (var y: i32 = 0; y < h; y = y + 1) {
    for (var x: i32 = 0; x < w; x = x + 1) {
      let a = textureLoad(SrcA, vec2i(x, y), 0).rgb;
      let b = textureLoad(SrcB, vec2i(x, y), 0).rgb;
      let d = abs(b - a);
      let dm = max(d.r, max(d.g, d.b));

      if y >= margin && y < band - margin {
        if x >= margin && x < half_w - margin {
          uniform_max = max(uniform_max, dm);
        } else if x >= half_w + margin && x < edge_x {
          step_fg_max = max(step_fg_max, dm);
        } else if x >= edge_x && x < w - margin {
          step_bg_max = max(step_bg_max, dm);
        }
      } else if y >= band + margin && y < 2 * band - margin {
        if x >= margin && x < half_w - margin {
          slope_max = max(slope_max, dm);
        } else if x >= half_w + margin && x < occ_cx {
          // Wall to the left of the magenta foreground occluder: MUST receive 0 magenta & 0 jump!
          occluder_leak_max = max(occluder_leak_max, dm);
        }
      } else if y >= 2 * band + margin && y < h - margin {
        if x == hx && y == hy {
          sky_recv_max = max(sky_recv_max, dm);
        } else if abs(x - hx) <= 2 && abs(y - hy) <= 2 && !(x == hx && y == hy) {
          hole_adj_max = max(hole_adj_max, dm);
        } else if x >= half_w + margin && x < w - margin {
          if x == rx {
            rod_wrap_max = max(rod_wrap_max, dm);
          } else {
            sky_recv_max = max(sky_recv_max, dm);
          }
        }
      }
    }
  }

  OracleStats[0] = OracleStatRow(
    vec4f(uniform_max, step_fg_max, step_bg_max, slope_max),
    vec4f(occluder_leak_max, sky_recv_max, hole_adj_max, rod_wrap_max),
  );
}
