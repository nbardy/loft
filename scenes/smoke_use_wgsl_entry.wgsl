// SPDX-License-Identifier: Apache-2.0
// Multi-entry WGSL module exercising:
//   - `//@import "smoke_use_wgsl_lib.wgsl" as lib`
//   - Fixed gain entry points
//   - Per-entry `naga::compact` DCE stripping unused globals (`DeadUnusedBuf`, `SrcData`, `DstData`, `SrcImg`)
//   - Explicit binding aliasing in `smoke_use_wgsl.loft` (zero template holes, zero `Unused*` stubs).
//@import "smoke_use_wgsl_lib.wgsl" as lib



struct PixelRow {
  rgba: vec4f,
}

@group(1) @binding(0) var<storage, read> SrcData: array<PixelRow>;
@group(1) @binding(1) var<storage, read> DeadUnusedBuf: array<PixelRow>;
@group(1) @binding(2) var SrcImg: texture_2d<f32>;
@group(2) @binding(0) var<storage, read_write> DstData: array<PixelRow>;
@group(2) @binding(1) var DstImg: texture_storage_2d<rgba16float, write>;

@compute @workgroup_size(64)
fn fill_buf(@builtin(global_invocation_id) gid: vec3u) {
  let i = gid.x;
  if i >= arrayLength(&DstData) { return; }
  let t = (f32(i) + 0.5) / f32(max(arrayLength(&DstData), 1u));
  DstData[i] = PixelRow(vec4f(lib::palette_band(t), 1.0));
}

@compute @workgroup_size(8, 8)
fn splat_img(@builtin(global_invocation_id) gid: vec3u) { splat_gain(gid, 1.5); }

@compute @workgroup_size(8, 8)
fn splat_soft(@builtin(global_invocation_id) gid: vec3u) { splat_gain(gid, 1.25); }

fn splat_gain(gid: vec3u, gain: f32) {
  let dims = textureDimensions(DstImg);
  if gid.x >= dims.x || gid.y >= dims.y { return; }
  let n = max(arrayLength(&SrcData), 1u);
  let idx = min((gid.x * n) / max(dims.x, 1u), n - 1u);
  let c = lib::gain_curve(SrcData[idx].rgba.rgb, gain);
  let v_grad = 0.25 + 0.75 * (f32(gid.y) / f32(max(dims.y, 1u)));
  textureStore(DstImg, vec2i(gid.xy), vec4f(c * v_grad, 1.0));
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
  let c = textureLoad(SrcImg, px, 0).rgb;
  return vec4f(pow(clamp(c, vec3f(0.0), vec3f(1.0)), vec3f(1.0 / 2.2)), 1.0);
}
