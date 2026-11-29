// HDR Dual-Ring Bloom + Procedural Sky + ACES Filmic Tonemap + IQ Warm/Cool Grade + Parabolic Vignette.
@group(2) @binding(0) var hdr_tex: texture_2d<f32>;
@group(2) @binding(1) var vis_tex: texture_2d<u32>;

struct BloomVert {
  @builtin(position) clip: vec4<f32>,
  @location(0) uv: vec2<f32>,
}

@vertex
fn vs_bloom(@builtin(vertex_index) vid: u32) -> BloomVert {
  var pos = array<vec2<f32>, 3>(
    vec2<f32>(-1.0, -1.0),
    vec2<f32>(3.0, -1.0),
    vec2<f32>(-1.0, 3.0),
  );
  let p = pos[vid];
  return BloomVert(vec4<f32>(p, 0.0, 1.0), vec2<f32>(p.x * 0.5 + 0.5, 0.5 - p.y * 0.5));
}

fn bloom_aces(x: vec3<f32>) -> vec3<f32> {
  let a = 2.51;
  let b = 0.03;
  let c = 2.43;
  let d = 0.59;
  let e = 0.14;
  return clamp((x * (a * x + b)) / max(x * (c * x + d) + e, vec3<f32>(1e-5)), vec3<f32>(0.0), vec3<f32>(1.0));
}

fn bloom_knee(c: vec3<f32>, thresh: f32) -> vec3<f32> {
  let lum = max(c.r, max(c.g, c.b));
  let soft = max(lum - thresh, 0.0);
  let gain = soft / max(lum, 1e-4);
  return c * gain;
}

fn sample_hdr_clamped(px: vec2<i32>, dims: vec2<i32>) -> vec3<f32> {
  let c = clamp(px, vec2<i32>(0), dims - vec2<i32>(1));
  return textureLoad(hdr_tex, c, 0).rgb;
}

@fragment
fn fs_bloom(in: BloomVert) -> @location(0) vec4<f32> {
  let dims_u = textureDimensions(hdr_tex);
  let dims = vec2<i32>(i32(dims_u.x), i32(dims_u.y));
  let px = clamp(vec2<i32>(in.clip.xy), vec2<i32>(0), dims - vec2<i32>(1));
  let vis = textureLoad(vis_tex, px, 0).x;

  // Pure AOV pass-through (Normal / Albedo / ID / Depth): NO sky, NO bloom, NO tonemap, NO vignette!
  // Guarantees crisp white-on-black Panel 1 Silhouettes and uncorrupted Panel 2 Clay / Panel 3 Normal AOVs.
  let aov_mode = {{AOV_MODE}}u;
  if aov_mode == 1u {
    if vis == 0xffffffffu {
      return vec4<f32>(0.0, 0.0, 0.0, 1.0);
    }
    return vec4<f32>(clamp(sample_hdr_clamped(px, dims), vec3<f32>(0.0), vec3<f32>(1.0)), 1.0);
  }

  // Base linear HDR color (or procedural sky if pixel missed all geometry)
  var hdr = sample_hdr_clamped(px, dims);
  if vis == 0xffffffffu {
    let ndc = vec2<f32>(in.uv.x * 2.0 - 1.0, 1.0 - in.uv.y * 2.0);
    let ray_clip = vec4<f32>(ndc, 1.0, 1.0);
    let world_h = frame.inv_view_proj * ray_clip;
    let rd = normalize(world_h.xyz / max(abs(world_h.w), 1e-5) - frame.eye.xyz);
    let sun = normalize(frame.sun.xyz);
    hdr = {{SKY}}(rd, sun);
  }

  // Dual-ring 16-tap wide + tight HDR bloom kernel (makes glowing eyes, lanterns, and hot speculars radiate softly!)
  let b_str = f32({{BLOOM_STRENGTH}});
  let b_thr = f32({{BLOOM_THRESH}});
  if b_str > 1e-4 {
    var bloom_acc = vec3<f32>(0.0);
    var w_acc = 0.0;
    for (var ring = 0; ring < 2; ring++) {
      let rad = select(3.5, 11.5, ring == 1);
      let rw = select(1.0, 0.55, ring == 1);
      for (var k = 0; k < 8; k++) {
        let ang = (f32(k) + f32(ring) * 0.5) * 0.78539816;
        let off = vec2<i32>(i32(round(cos(ang) * rad)), i32(round(sin(ang) * rad)));
        bloom_acc += bloom_knee(sample_hdr_clamped(px + off, dims), b_thr) * rw;
        w_acc += rw;
      }
    }
    hdr += (bloom_acc / max(w_acc, 1.0)) * b_str;
  }

  // ACES Filmic tonemap + IQ warm-highlight / cool-shadow color grade + parabolic vignette!
  var col = bloom_aces(hdr);
  let warmth = clamp(f32({{WARMTH}}), 0.0, 1.0);
  col = col * mix(vec3<f32>(1.0), vec3<f32>(1.045, 1.010, 0.940), warmth)
      + mix(vec3<f32>(0.0), vec3<f32>(0.002, 0.005, 0.012), warmth);
  let v_pow = max(f32({{VIGNETTE}}), 0.0);
  if v_pow > 1e-4 {
    let v4 = clamp(16.0 * in.uv.x * in.uv.y * (1.0 - in.uv.x) * (1.0 - in.uv.y), 1e-5, 1.0);
    col *= pow(v4, v_pow);
  }
  return vec4<f32>(clamp(col, vec3<f32>(0.0), vec3<f32>(1.0)), 1.0);
}
