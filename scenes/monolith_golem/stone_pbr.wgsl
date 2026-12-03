// Photographed Poly Haven rock_pitted_mossy (CC0). World-space sample coordinates
// stay in millimetres until divided by the pack's measured tile size.
{{LATTICE_SRC}}
{{DFG}}
{{OPENPBR}}
{{MICRO_SURFACE}}
{{PACK}}

struct StoneSurface {
  albedo: vec3f,
  normal: vec3f,
  roughness: f32,
  micro_ao: f32,
}

fn stone_luma(c: vec3f) -> f32 {
  return dot(c,vec3f(.2126,.7152,.0722));
}

fn stone_surface(p: vec3f, n: vec3f, v: vec3f, base: vec3f, frequency: f32,
                 roughness_range: vec2f, bump: f32, moss_seat: f32) -> StoneSurface {
  let header = PbrPackHeaderTable[0];
  if header.mip_count == 0u || header.tile_size_mm <= 0. {
    return StoneSurface(base,n,mix(roughness_range.x,roughness_range.y,.5),1.);
  }

  let scale = 1000. * frequency / header.tile_size_mm;
  let tile = p * scale;
  let distance_m = length(frame.eye.xyz-p);
  let px_m = 2.*distance_m / (f32(frame.size.y)*abs(frame.view_proj[1][1]));
  let footprint = px_m * scale * inverseSqrt(max(abs(dot(n,v)),.22));

  // Right-handed signed X/Y/Z projections. Flat tangent normals map to
  // the geometric normal after blending, including on diagonally cut planes.
  let sign_n = select(vec3f(-1),vec3f(1),n >= vec3f(0));
  let tangents = array(vec3f(0,0,-sign_n.x),vec3f(1,0,0),vec3f(sign_n.z,0,0));
  let bitangents = array(vec3f(0,1,0),vec3f(0,0,-sign_n.y),vec3f(0,1,0));
  let axes2 = n*n;
  let axes4 = axes2*axes2;
  let axes8 = axes4*axes4;
  let weights = axes8/dot(axes8,vec3f(1));
  var color = vec3f(0);
  var slope = vec3f(0);
  var mean_cosine = 0.;
  var roughness4 = 0.;
  var height = 0.;
  var ao = 0.;
  var sum_w = 0.;
  for (var axis = 0u; axis < 3u; axis++) {
    let w = weights[axis];
    if w <= .00025 { continue; }
    let t = tangents[axis];
    let b = bitangents[axis];
    let uv = vec2f(dot(tile,t),dot(tile,b));
    let texel = pbr_pack_sample_untiled(uv,footprint);
    color += w*texel.a.rgb;
    slope += w*(t*texel.normal.x+b*texel.normal.y)/max(texel.normal.z,.55);
    mean_cosine += w*length(texel.normal);
    roughness4 += w*texel.roughness4;
    height += w*texel.height;
    ao += w*texel.c.g;
    sum_w += w;
  }
  color /= sum_w;
  slope /= sum_w;
  height /= sum_w;
  ao /= sum_w;
  let mean_len = clamp(mean_cosine/sum_w,.001,1.);
  // Toksvig preserves the filtered-away normal variance in the GGX lobe.
  let variance = 2.*(1.-mean_len)/mean_len;
  let filtered_roughness = sqrt(sqrt(.16 + .62*roughness4/sum_w + variance));
  let roughness = mix(roughness_range.x,roughness_range.y,saturate((filtered_roughness-.72)/.20));
  let normal = normalize(n+bump*(slope-n*dot(slope,n)));

  // White-balance the warm scan into slate. Bring back green chroma solely
  // where the photo contains it and the sculpt supplies a sheltered seat.
  let balanced = color*vec3f(.58,.96,1.72);
  let luminance = stone_luma(balanced);
  // Concentrate the relief contrast in the photographed lows. The upper
  // stone planes keep the scan's albedo as the pits lose incident light.
  let relief = 1.-.26*(1.-smoothstep(.32,.64,height));
  let mineral = base*mix(vec3f(luminance),balanced,.23)*(relief/.32);
  // The scan is warm even in its greenest patches. Recover its green excess
  // relative to bare rock, then keep it in the low points of the photograph.
  let green = smoothstep(.64,.81,color.g/max(color.r,.10));
  let moss = moss_seat*green*(1.-smoothstep(.44,.66,height));
  let albedo = mix(mineral,mineral*vec3f(.82,1.05,.67),moss);
  return StoneSurface(clamp(albedo,vec3f(.006),vec3f(.68)),normal,roughness,mix(.48,1.,ao));
}

fn stone_light(s: StoneSurface, n: vec3f, v: vec3f, sun: vec3f, direct: f32, ao: f32) -> vec3f {
  let frame_n = transpose(openpbr_frame(s.normal,vec3f(1,0,0)));
  let local_v = frame_n*normalize(v+s.normal*max(.08-dot(v,s.normal),0.));
  let local_l = frame_n*sun;
  let diffuse = eval_eon_diffuse(local_v,local_l,s.albedo,.85);
  let specular = eval_multiscatter_ggx(
    local_v,local_l,vec2f(s.roughness*s.roughness),vec3f(.029),vec3f(1));
  let horizon = smoothstep(-.035,.095,dot(n,sun));
  let key = (diffuse + .48*specular) * vec3f(4.65,3.78,2.96)
          * (max(local_l.z,0.)*direct*horizon);
  // Keep the warm key on exposed planes while sheltering both fill and bounce in joints.
  let sky = mix(.25,1.,smoothstep(-.65,.85,n.y));
  let ambient = .70*mix(vec3f(.065,.054,.043),vec3f(.33,.49,.64),sky);
  let bounce = vec3f(.13,.107,.074)*smoothstep(-.42,.89,dot(n,vec3f(.23,-.45,.86)));
  return key*mix(.75,1.,s.micro_ao)*mix(.60,1.,ao)+s.albedo*(ambient+bounce)*ao*s.micro_ao;
}
