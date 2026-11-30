// Keep the studio bloom, tone curve and AOV conventions. Resolve narrow fibres before the display transform.
{{STOCK_FILM}}

fn fibre_owner(id:u32)->bool {
  return id==0x77770005u || (id>>16u)==0x7778u || (id>>16u)==0x7705u;
}
fn sky_at(uv:vec2f)->vec3f {
  let h=frame.inv_view_proj*vec4f(uv*vec2f(2.,-2.)+vec2f(-1.,1.),1.,1.);
  return {{SKY}}(normalize(h.xyz/h.w-frame.eye.xyz),normalize(frame.sun.xyz));
}
@fragment fn fs_twilight(in:BloomVert)->@location(0) vec4f {
  let dims=vec2i(textureDimensions(hdr_tex));
  let px=clamp(vec2i(in.clip.xy),vec2i(0),dims-1);
  let id=textureLoad(vis_tex,px,0).x;
  var col=textureLoad(hdr_tex,px,0).rgb;
  if {{AOV_MODE}}u==1u {
    return vec4f(select(clamp(col,vec3f(0.),vec3f(1.)),vec3f(0.),id==0xffffffffu),1.);
  }
  // Only the groom and its immediate background share the tent footprint. This preserves chisel edges.
  if id==0xffffffffu || fibre_owner(id) {
    var sum=vec3f(0.);
    var empty=0.;
    var weight=0.;
    for(var y=-1;y<=1;y++){
      for(var x=-1;x<=1;x++){
        let p=clamp(px+vec2i(x,y),vec2i(0),dims-1);
        let hit=textureLoad(vis_tex,p,0).x;
        let w=select(1.,2.,x==0)*select(1.,2.,y==0);
        if hit==0xffffffffu { empty+=w; }
        else { sum+=textureLoad(hdr_tex,p,0).rgb*w; }
        weight+=w;
      }
    }
    if empty>0. {
      let sky=sky_at(in.uv);
      if id==0xffffffffu {col=sky;}
      sum+=sky*empty;
    }
    // Preserve opaque silhouettes against the sky and blend only subpixel groom coverage.
    if fibre_owner(id) { col=mix(col,sum/weight,.82); }
    else {
      let d=array<vec2i,4>(vec2i(1,0),vec2i(-1,0),vec2i(0,1),vec2i(0,-1));
      var fibre=false;
      for(var i=0u;i<4u;i++){fibre=fibre||fibre_owner(textureLoad(vis_tex,clamp(px+d[i],vec2i(0),dims-1),0).x);}
      if fibre {col=mix(col,sum/weight,.71);}
    }
  }
  var glow=vec3f(0.);
  for(var i=0u;i<12u;i++){
    let a=f32(i)*2.399963;
    let r=2.+7.5*sqrt((f32(i)+.5)/12.);
    let off=vec2i(round(vec2f(cos(a),sin(a))*r));
    glow+=bloom_knee(sample_hdr_clamped(px+off,dims),f32({{BLOOM_THRESH}}));
  }
  let aces=bloom_aces(col+glow*(f32({{BLOOM_STRENGTH}})/12.));
  let warm=f32({{WARMTH}});
  let grade=aces*mix(vec3f(1.),vec3f(1.045,1.01,.94),warm)+vec3f(.002,.005,.012)*warm;
  let uv=in.uv;
  let vig=pow(clamp(16.*uv.x*uv.y*(1.-uv.x)*(1.-uv.y),.00001,1.),f32({{VIGNETTE}}));
  return vec4f(clamp(grade*vig,vec3f(0.),vec3f(1.)),1.);
}
