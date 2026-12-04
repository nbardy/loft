// Round 1 sky and the recovered twilight film, with stone HDR and a pre-display audit.
{{STOCK_FILM}}

@group(2) @binding(2) var TransportHdr: texture_2d<f32>;

fn film_sample(px: vec2i, dims: vec2i) -> vec3f {
  return textureLoad(TransportHdr,clamp(px,vec2i(0),dims-1),0).rgb;
}

fn nonfinite_rgb(c: vec3f) -> bool {
  return any((bitcast<vec3u>(c) & vec3u(0x7f800000u)) == vec3u(0x7f800000u));
}
fn sky_at(uv:vec2f)->vec3f {
  let h=frame.inv_view_proj*vec4f(uv*vec2f(2.,-2.)+vec2f(-1.,1.),1.,1.);
  return {{SKY}}(normalize(h.xyz/h.w-frame.eye.xyz),normalize(frame.sun.xyz));
}
@fragment fn fs_twilight(in:BloomVert)->@location(0) vec4f {
  let dims=vec2i(textureDimensions(TransportHdr));
  let px=clamp(vec2i(in.clip.xy),vec2i(0),dims-1);
  let id=textureLoad(vis_tex,px,0).x;
  var col=film_sample(px,dims);
  if {{AOV_MODE}}u==1u {
    return vec4f(select(clamp(col,vec3f(0.),vec3f(1.)),vec3f(0.),id==0xffffffffu),1.);
  }
  let obsidian = round({{PRESET}}()) >= 5.;
  if !obsidian && id == 0xffffffffu { col = sky_at(in.uv); }
  // Audit the linear buffer and sky before the display conversion masks invalid values.
  if {{AUDIT}}() > .5 {
    return vec4f(select(vec3f(0),vec3f(1,0,1),nonfinite_rgb(col) || all(col == vec3f(65504.,0.,65504.))),1);
  }
  if {{VOLUME_CONTROLS}}().x>.5 && {{VOLUME_CONTROLS}}().y>.5 { return vec4f(col,1); }
  if {{LAVA_AUDIT}}() > .5 { return vec4f(clamp(col,vec3f(0),vec3f(1)),1.); }
  var glow=vec3f(0.);
  for(var i=0u;i<12u;i++){
    let a=f32(i)*2.399963;
    let r=2.+7.5*sqrt((f32(i)+.5)/12.);
    let off=vec2i(round(vec2f(cos(a),sin(a))*r));
    glow+=bloom_knee(film_sample(px+off,dims),f32({{BLOOM_THRESH}}));
  }
  let bloom = select(f32({{BLOOM_STRENGTH}}),.030,obsidian);
  let aces=bloom_aces(col+glow*(bloom/12.));
  let warm=select(f32({{WARMTH}}),0.,obsidian);
  let grade=aces*mix(vec3f(1.),vec3f(1.045,1.01,.94),warm)+vec3f(.002,.005,.012)*warm;
  let uv=in.uv;
  let vig=pow(clamp(16.*uv.x*uv.y*(1.-uv.x)*(1.-uv.y),.00001,1.),f32({{VIGNETTE}}));
  return vec4f(clamp(grade*vig,vec3f(0.),vec3f(1.)),1.);
}
