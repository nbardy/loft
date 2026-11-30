@group(2) @binding(0) var VolFogHdr: texture_2d<f32>;

@vertex
fn vs_present(@builtin(vertex_index) i: u32) -> @builtin(position) vec4f {
  let uv = vec2f(f32((i << 1u) & 2u), f32(i & 2u));
  return vec4f(uv * 2.0 - 1.0, 0, 1);
}

fn film(x: vec3f) -> vec3f {
  // ACES fitted curve. The swapchain applies the display transfer function.
  return saturate(x * (2.51*x + 0.03) / (x * (2.43*x + 0.59) + 0.14));
}

// RGB10 cube, red index fastest. Both axes and stored values are sqrt(linear)
// to keep more precision in the toe. The nodes were graded by Rec.709 luma:
// teal below 0.36, warm neutral mids, and an amber shoulder from 0.38 to 0.94.
const STUDIO_LUT = array<u32, 64>(
  0x00000000u, 0x02c08538u, 0x05510275u, 0x05910bddu,
  0x05057800u, 0x05857d39u, 0x05f57e88u, 0x035563fbu,
  0x024aac00u, 0x011aa957u, 0x000aaaaeu, 0x000a9fffu,
  0x000fb400u, 0x000fad5bu, 0x000f9ab8u, 0x000f8fffu,
  0x16704c00u, 0x16a09d38u, 0x16f10a76u, 0x165107e0u,
  0x16f57c00u, 0x16f57d3au, 0x16b57e8au, 0x15855ffdu,
  0x154aac00u, 0x153aa957u, 0x152aaaaeu, 0x14aa9bffu,
  0x135fb000u, 0x132fa95bu, 0x12bf9ab9u, 0x125f8bffu,
  0x2ce09c00u, 0x2cf0cd37u, 0x2cb11a7bu, 0x2b50ebeau,
  0x2cd57c00u, 0x2ca5813du, 0x2be57a91u, 0x2a755bffu,
  0x2a5aa800u, 0x2a5aa957u, 0x2a2aa6afu, 0x28fa97ffu,
  0x264fa800u, 0x25ffa55cu, 0x252f96b9u, 0x24af8bffu,
  0x3ff0e400u, 0x3ff10139u, 0x3ff12286u, 0x3ff0aff9u,
  0x3ff57c00u, 0x3ff57d42u, 0x3ff56e9cu, 0x3f7557ffu,
  0x3f7aa800u, 0x3f6aa957u, 0x3ecaa2afu, 0x3caa8fffu,
  0x38afa000u, 0x383f995cu, 0x374f8ebau, 0x36ff8bffu,
);

fn lut_node(i: u32) -> vec3f {
  let v = STUDIO_LUT[i];
  return vec3f(vec3u(v, v >> 10u, v >> 20u) & vec3u(1023)) / 1023.0;
}

fn split_tone(c: vec3f) -> vec3f {
  let coord = 3.0 * sqrt(saturate(c));
  let cell = min(vec3u(coord), vec3u(2));
  let f = coord - vec3f(cell); // At white the last interval takes weight 1.
  let i = dot(cell, vec3u(1, 4, 16));
  let z0 = mix(mix(lut_node(i), lut_node(i+1u), f.x),
               mix(lut_node(i+4u), lut_node(i+5u), f.x), f.y);
  let z1 = mix(mix(lut_node(i+16u), lut_node(i+17u), f.x),
               mix(lut_node(i+20u), lut_node(i+21u), f.x), f.y);
  let encoded = mix(z0, z1, f.z);
  return encoded * encoded;
}

fn sample_hdr(p: vec2i, limit: vec2i) -> vec3f {
  return max(textureLoad(VolFogHdr, clamp(p, vec2i(0), limit), 0).rgb, vec3f(0));
}

fn luma(c: vec3f) -> f32 {
  let y = dot(c, vec3f(0.2126, 0.7152, 0.0722));
  return sqrt(y / (1.0 + y));
}

// Subpixel FXAA: identify the edge normal by its second difference, then
// shift toward its steeper side by at most 0.32 pixel. Flat ramps stay sharp.
fn antialias(p: vec2i, hi: vec2i, center: vec3f) -> vec3f {
  let n = sample_hdr(p + vec2i(0,-1), hi);
  let s = sample_hdr(p + vec2i(0, 1), hi);
  let w = sample_hdr(p + vec2i(-1,0), hi);
  let e = sample_hdr(p + vec2i(1,0), hi);
  let lc = luma(center);
  let d = vec4f(luma(n), luma(s), luma(w), luma(e)) - lc;
  let peak = max(0.0, max(max(d.x,d.y), max(d.z,d.w)));
  let span = peak - min(0.0, min(min(d.x,d.y), min(d.z,d.w)));
  if span < max(0.025, 0.11*(lc + peak)) { return center; }
  let vertical = abs(d.x + d.y) >= abs(d.z + d.w);
  let near_ns = select(s, n, abs(d.x) >= abs(d.y));
  let near_we = select(e, w, abs(d.z) >= abs(d.w));
  let subpixel = smoothstep(0.0, 1.0, abs(dot(d, vec4f(0.25))) / span);
  return mix(center, select(near_we, near_ns, vertical), 0.32*subpixel);
}

fn halation(p: vec2i, hi: vec2i) -> vec3f {
  const weights = array<f32, 7>(1, 6, 15, 20, 15, 6, 1);
  var sum = vec3f(0);
  for (var y = 0; y < 7; y++) {
    for (var x = 0; x < 7; x++) {
      let c = sample_hdr(p + vec2i(x-3, y-3), hi);
      let peak = max(c.r, max(c.g, c.b));
      let excess = max(peak - 0.85, 0.0);
      sum += weights[x]*weights[y] * (c * (excess / max(peak, 0.85)));
    }
  }
  return sum * (vec3f(0.36, 0.23, 0.12) / 4096.0);
}

@fragment
fn fs_present(@builtin(position) pos: vec4f) -> @location(0) vec4f {
  let px = vec2i(pos.xy);
  let raw = textureLoad(VolFogHdr, px, 0);
  if {{AOV_MODE}}u != 0u { return raw; }
  let c = max(raw.rgb, vec3f(0));
  if !{{ENABLED}}() { return vec4f(film(c), 1); }
  let hi = vec2i(textureDimensions(VolFogHdr)) - 1;
  let mapped = film(antialias(px, hi, c) + halation(px, hi));
  let k = clamp(f32({{CONTRAST}}), 0.5, 1.5) - 1.0;
  let graded = split_tone(mapped + 4.0*k*mapped*(1.0-mapped)*(mapped-0.5));
  let ndc = 2.0*pos.xy/vec2f(frame.size.xy) - 1.0;
  let edge = smoothstep(0.10, 1.65, dot(ndc, ndc));
  return vec4f(graded * (1.0 - saturate(f32({{VIGNETTE}}))*edge), 1);
}
