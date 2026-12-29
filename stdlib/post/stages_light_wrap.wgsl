// SPDX-License-Identifier: Apache-2.0
// Standalone v2.1 depth-gated HDR light-wrap stages for `fuse { |> }` barriers and standalone passes.
// Zero template holes, zero Unused* stubs, strict @group(3) handle-only discipline.
// Declaration order keeps `Src` first in Naga IR so opaque `fuse` binding maps input[0] -> Src, input[1] -> depth/guide.
//@import "light_wrap.wgsl" as lw


// Strict @group(3) handle-only bindings; per-entry naga::compact retains only live handles:
//   *_depth  -> {0: Src, 1: DepthTex, 4: Dst}
//   *_linear -> {0: Src, 2: GuideTex, 4: Dst}
//   *_vis64  -> {0: Src, 3: VisTex,   4: Dst}
// 0=wrap_gain, 1=wrap_depth_thresh, 2=wrap_inner_px, 3=wrap_outer_px, 4=wrap_beta, 5=wrap_thresh, 6=wrap_cap, 7=wrap_chroma_spread, 8=wrap_tint_r, 9=wrap_tint_g, 10=wrap_tint_b, 11=wrap_far_sky, 12=wrap_proj_a, 13=wrap_proj_b, 14=wrap_clear_z, 15=wrap_depth_mode
@group(1) @binding(5) var<storage, read> WrapControls: array<f32>;
@group(3) @binding(0) var Src: texture_2d<f32>;
@group(3) @binding(1) var DepthTex: texture_depth_2d;
@group(3) @binding(2) var GuideTex: texture_2d<f32>;
@group(3) @binding(3) var VisTex: texture_2d<u32>;
@group(3) @binding(4) var Dst: texture_storage_2d<rgba16float, write>;

fn lw_stage_cfg() -> LightWrapCfg {
  return LightWrapCfg(
    WrapControls[0],
    WrapControls[1],
    WrapControls[2],
    WrapControls[3],
    WrapControls[4],
    WrapControls[5],
    WrapControls[6],
    WrapControls[7],
    vec3f(WrapControls[8], WrapControls[9], WrapControls[10]),
    WrapControls[11],
    WrapControls[12],
    WrapControls[13],
    WrapControls[14],
    u32(WrapControls[15]),
  );
}

// --- Fuse barrier entries: emit pure additive delta `vec4f(wrap_rgb, 0.0)` ---

@compute @workgroup_size(8, 8)
fn stage_light_wrap_linear(@builtin(global_invocation_id) gid: vec3u) {
  let dims = textureDimensions(Dst);
  if gid.x >= dims.x || gid.y >= dims.y {
    return;
  }
  let px = vec2i(gid.xy);
  if !(WrapControls[0] > 0.0) {
    textureStore(Dst, px, vec4f(0.0));
    return;
  }
  let delta = lw::lw_eval_linear(Src, GuideTex, px, lw_stage_cfg());
  textureStore(Dst, px, vec4f(delta, 0.0));
}

@compute @workgroup_size(8, 8)
fn stage_light_wrap_depth(@builtin(global_invocation_id) gid: vec3u) {
  let dims = textureDimensions(Dst);
  if gid.x >= dims.x || gid.y >= dims.y {
    return;
  }
  let px = vec2i(gid.xy);
  if !(WrapControls[0] > 0.0) {
    textureStore(Dst, px, vec4f(0.0));
    return;
  }
  let delta = lw::lw_eval_depth(Src, DepthTex, px, lw_stage_cfg());
  textureStore(Dst, px, vec4f(delta, 0.0));
}

// --- Standalone compositing entries: emit `vec4f(src.rgb + wrap_rgb, src.a)` ---

@compute @workgroup_size(8, 8)
fn apply_light_wrap_linear(@builtin(global_invocation_id) gid: vec3u) {
  let dims = textureDimensions(Dst);
  if gid.x >= dims.x || gid.y >= dims.y {
    return;
  }
  let px = vec2i(gid.xy);
  let src_px = textureLoad(Src, px, 0);
  if !(WrapControls[0] > 0.0) {
    textureStore(Dst, px, src_px);
    return;
  }
  let delta = lw::lw_eval_linear(Src, GuideTex, px, lw_stage_cfg());
  let out_rgb = min(src_px.rgb + delta, vec3f(65504.0));
  textureStore(Dst, px, vec4f(out_rgb, src_px.a));
}

@compute @workgroup_size(8, 8)
fn apply_light_wrap_depth(@builtin(global_invocation_id) gid: vec3u) {
  let dims = textureDimensions(Dst);
  if gid.x >= dims.x || gid.y >= dims.y {
    return;
  }
  let px = vec2i(gid.xy);
  let src_px = textureLoad(Src, px, 0);
  if !(WrapControls[0] > 0.0) {
    textureStore(Dst, px, src_px);
    return;
  }
  let delta = lw::lw_eval_depth(Src, DepthTex, px, lw_stage_cfg());
  let out_rgb = min(src_px.rgb + delta, vec3f(65504.0));
  textureStore(Dst, px, vec4f(out_rgb, src_px.a));
}

@compute @workgroup_size(8, 8)
fn apply_light_wrap_vis64(@builtin(global_invocation_id) gid: vec3u) {
  let dims = textureDimensions(Dst);
  if gid.x >= dims.x || gid.y >= dims.y {
    return;
  }
  let px = vec2i(gid.xy);
  let src_px = textureLoad(Src, px, 0);
  if !(WrapControls[0] > 0.0) {
    textureStore(Dst, px, src_px);
    return;
  }
  let delta = lw::lw_eval_vis64(Src, VisTex, px, lw_stage_cfg());
  let out_rgb = min(src_px.rgb + delta, vec3f(65504.0));
  textureStore(Dst, px, vec4f(out_rgb, src_px.a));
}
