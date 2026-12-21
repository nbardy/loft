{{STUDIO}}
@group(2) @binding(1) var vis_tex: texture_2d<u32>;

fn boundary(a:vec2u,b:vec2u)->bool {
  if a.x!=b.x {return true;}
  if a.x==LOFT_EMPTY {return false;}
  let t=bitcast<f32>(a.y);
  let s=bitcast<f32>(b.y);
  return abs(t-s)>max(0.16,0.045*min(t,s));
}

// Follow each side of the digital edge to its next stair. Its two turns
// locate the crossing of a straight subpixel edge through this run.
fn turn(px:vec2i,d:vec2i,t:vec2i,key:vec2u,hi:vec2i)->vec2f {
  for(var j=1;j<=8;j++){
    let p=clamp(px+j*t,vec2i(0),hi);
    if boundary(key,textureLoad(vis_tex,p,0).xy) {return vec2f(f32(j)-0.5,0.5);}
    if !boundary(key,textureLoad(vis_tex,clamp(p+d,vec2i(0),hi),0).xy) {return vec2f(f32(j)-0.5,-0.5);}
  }
  return vec2f(8.5,0);
}

@fragment fn fs_highland(@builtin(position) pos:vec4f)->@location(0) vec4f {
  let px=vec2i(pos.xy);
  let raw=textureLoad(VolFogHdr,px,0);
  if {{AOV_MODE}}u!=0u {return raw;}
  let hi=vec2i(textureDimensions(vis_tex))-1;
  let hit=textureLoad(vis_tex,px,0).xy;
  let center=max(raw.rgb,vec3f(0));
  let dirs=array(vec2i(1,0),vec2i(0,1),vec2i(-1,0),vec2i(0,-1));
  var delta=vec3f(0);
  var total=0.0;
  for(var i=0u;i<4u;i++){
    let d=dirs[i];
    let q=clamp(px+d,vec2i(0),hi);
    if !boundary(hit,textureLoad(vis_tex,q,0).xy) {continue;}
    let other=sample_hdr(q,hi);
    let a=turn(px,d,d.yx,hit,hi);
    let b=turn(px,d,-d.yx,hit,hi);
    let area=max(0.0,(a.y*b.x+b.y*a.x)/(a.x+b.x));
    let w=area*smoothstep(0.002,0.025,abs(luma(center)-luma(other)));
    delta+=w*(other-center);
    total+=w;
  }
  let c=center+delta/max(1.0,2.0*total);
  // Keep cold bounced light on the flank above the toe of the film curve.
  let mapped=film(c*(1.0+0.22*(1.0-smoothstep(0.04,0.32,luma(c))))+halation(px,hi));
  let k=clamp(f32({{CONTRAST}}),0.5,1.5)-1.0;
  let graded=split_tone(mapped+4.0*k*mapped*(1.0-mapped)*(mapped-0.5));
  let ndc=2.0*pos.xy/vec2f(frame.size.xy)-1.0;
  return vec4f(graded*(1.0-saturate(f32({{VIGNETTE}}))*smoothstep(0.10,1.65,dot(ndc,ndc))),1);
}
