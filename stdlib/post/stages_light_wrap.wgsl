// SPDX-License-Identifier: Apache-2.0
// Standalone v2.1 depth-gated HDR light-wrap stages for `fuse { |> }` barriers and standalone passes.
// Zero template holes, zero Unused* stubs, strict @group(3) handle-only discipline.
// Declaration order keeps `Src` first in Naga IR so opaque `fuse` binding maps input[0] -> Src, input[1] -> depth/guide.
//@import "light_wrap.wgsl" as lw

override WRAP_GAIN: f32 = 0.0;
override WRAP_DEPTH_THRESH: f32 = 0.12;
override WRAP_INNER_PX: f32 = 2.0;
override WRAP_OUTER_PX: f32 = 6.0;
override WRAP_BETA: f32 = 0.55;
override WRAP_THRESH: f32 = 0.25;
override WRAP_CAP: f32 = 8.0;
override WRAP_CHROMA_SPREAD: f32 = 0.0;
override WRAP_TINT_R: f32 = 1.0;
override WRAP_TINT_G: f32 = 1.0;
override WRAP_TINT_B: f32 = 1.0;
override WRAP_FAR_SKY: f32 = 0.0;
override WRAP_PROJ_A: f32 = 1.001001;
override WRAP_PROJ_B: f32 = -0.1001001;
override WRAP_CLEAR_Z: f32 = 1.0;
override WRAP_DEPTH_MODE: u32 = 0u;

// Strict @group(3) handle-only bindings; per-entry naga::compact retains only live handles:
//   *_depth  -> {0: Src, 1: DepthTex, 4: Dst}
//   *_linear -> {0: Src, 2: GuideTex, 4: Dst}
//   *_vis64  -> {0: Src, 3: VisTex,   4: Dst}
@group(3) @binding(0) var Src: texture_2d<f32>;
@group(3) @binding(1) var DepthTex: texture_depth_2d;
@group(3) @binding(2) var GuideTex: texture_2d<f32>;
@group(3) @binding(3) var VisTex: texture_2d<u32>;
@group(3) @binding(4) var Dst: texture_storage_2d<rgba16float, write>;

fn lw_stage_cfg() -> LightWrapCfg {
  return LightWrapCfg(
    WRAP_GAIN,
    WRAP_DEPTH_THRESH,
    WRAP_INNER_PX,
    WRAP_OUTER_PX,
    WRAP_BETA,
    WRAP_THRESH,
    WRAP_CAP,
    WRAP_CHROMA_SPREAD,
    vec3f(WRAP_TINT_R, WRAP_TINT_G, WRAP_TINT_B),
    WRAP_FAR_SKY,
    WRAP_PROJ_A,
    WRAP_PROJ_B,
    WRAP_CLEAR_Z,
    WRAP_DEPTH_MODE,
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
  if !(WRAP_GAIN > 0.0) {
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
  if !(WRAP_GAIN > 0.0) {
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
  if !(WRAP_GAIN > 0.0) {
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
  if !(WRAP_GAIN > 0.0) {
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
  if !(WRAP_GAIN > 0.0) {
    textureStore(Dst, px, src_px);
    return;
  }
  let delta = lw::lw_eval_vis64(Src, VisTex, px, lw_stage_cfg());
  let out_rgb = min(src_px.rgb + delta, vec3f(65504.0));
  textureStore(Dst, px, vec4f(out_rgb, src_px.a));
}
