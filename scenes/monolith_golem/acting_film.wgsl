{{STOCK_FILM}}
@group(1) @binding(0) var<storage,read> MotionKeys: array<vec4f>;

@fragment fn fs_acting(in: BloomVert) -> @location(0) vec4f {
  let dims = vec2i(textureDimensions(hdr_tex));
  let px = clamp(vec2i(in.clip.xy), vec2i(0), dims - 1);
  if {{JOINTS}}() > 3.5 {
    let id=textureLoad(vis_tex,px,0).x;
    let actor=id>=0x77770100u && id<0x77770144u;
    return vec4f(select(vec3f(0.),textureLoad(hdr_tex,px,0).rgb,actor),1.);
  }
  if {{JOINTS}}() > 1.5 {
    let id=textureLoad(vis_tex,px,0).x;
    var covered=id>=0x77770100u && id<0x77770144u;
    if {{JOINTS}}() > 2.5 { covered=id==0x77770141u; }
    return vec4f(vec3f(select(0.,1.,covered)),1.);
  }
  if {{JOINTS}}() > 0.5 {
    // A column is one little-endian byte. Invert Swapchain sRGB so the PNG preserves all f32 bits.
    let x=u32(px.x); let y=u32(px.y);
    let word=MotionKeys[min(y,768u)*32u+min(x/16u,31u)];
    let b=f32((bitcast<u32>(word[(x/4u)%4u])>>(8u*(x%4u)))&255u)/255.;
    let linear=select(pow((b+0.055)/1.055,2.4),b/12.92,b<=0.04045);
    return vec4f(vec3f(linear),1.);
  }
  let covered = textureLoad(vis_tex, px, 0).x != 0xffffffffu;
  var hdr = sample_hdr_clamped(px, dims);
  if {{AOV_MODE}}u == 1u {
    return vec4f(select(vec3f(0.), clamp(hdr, vec3f(0.), vec3f(1.)), covered), 1.);
  }
  if !covered {
    let clip = vec4f(in.uv * vec2f(2., -2.) + vec2f(-1., 1.), 1., 1.);
    let h = frame.inv_view_proj * clip;
    hdr = {{SKY}}(normalize(h.xyz / h.w - frame.eye.xyz), normalize(frame.sun.xyz));
  }
  // Read the linear HDR surface before the film curve can hide non-finite values.
  if {{AUDIT}}() > 0.5 {
    let bad = any((bitcast<vec3u>(hdr) & vec3u(0x7f800000u)) == vec3u(0x7f800000u));
    return vec4f(select(vec3f(0.), vec3f(1., 0., 1.), bad), 1.);
  }
  var halo = vec3f(0.);
  for (var i = 0u; i < 8u; i++) {
    let angle = f32(i) * 2.399963;
    let offset = vec2i(round(vec2f(cos(angle), sin(angle)) * (2. + f32(i) * 0.95)));
    halo += bloom_knee(sample_hdr_clamped(px + offset, dims), 1.10);
  }
  let uv = in.uv;
  let vignette = pow(max(16. * uv.x * uv.y * (1. - uv.x) * (1. - uv.y), 0.00001), 0.072);
  return vec4f(bloom_aces(hdr + halo * (0.055 / 8.)) * vignette, 1.);
}
