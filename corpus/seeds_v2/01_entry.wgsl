// SPDX-License-Identifier: Apache-2.0
// Multi-entry WGSL module exercising `//@import`, strict @group(1/2/3) discipline,
// and per-entry `naga::compact` DCE with zero template holes and zero Unused* stubs.
//@import "01_lib.wgsl" as lib

// loft-struct: CellRow
struct CellRow {
  rgba: vec4f,
}

@group(1) @binding(0) var<storage, read> InBuf: array<CellRow>;
@group(2) @binding(0) var<storage, read_write> OutBuf: array<CellRow>;
@group(3) @binding(0) var SrcImg: texture_2d<f32>;
@group(3) @binding(1) var DstImg: texture_storage_2d<rgba16float, write>;

@compute @workgroup_size(64)
fn fill_cells(@builtin(global_invocation_id) gid: vec3u) {
  let i = gid.x;
  if i >= arrayLength(&OutBuf) { return; }
  let t = (f32(i) + 0.5) / f32(max(arrayLength(&OutBuf), 1u));
  OutBuf[i] = CellRow(vec4f(lib::band_rgb(t), 1.0));
}

@compute @workgroup_size(8, 8)
fn splat_img(@builtin(global_invocation_id) gid: vec3u) {
  let dims = textureDimensions(DstImg);
  if gid.x >= dims.x || gid.y >= dims.y { return; }
  let n = max(arrayLength(&InBuf), 1u);
  let idx = min((gid.x * n) / max(dims.x, 1u), n - 1u);
  let c = lib::tone_curve(InBuf[idx].rgba.rgb);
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
