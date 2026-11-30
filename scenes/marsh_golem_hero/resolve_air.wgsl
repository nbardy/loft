@group(2) @binding(0) var MarshBackdrop:texture_2d<f32>;
@group(2) @binding(1) var vis_tex:texture_2d<u32>;
@group(2) @binding(2) var AirIntegral:texture_2d<f32>;
@vertex fn vs_resolve(@builtin(vertex_index) i:u32) -> @builtin(position) vec4f {
  return vec4f(vec2f(f32((i<<1u)&2u),f32(i&2u))*2.0-1.0,0,1);
}
fn environment(id:u32) -> bool {
  return id==LOFT_EMPTY||id==0u||id==0x77760009u||id==0x7776000au||id==0x77760013u;
}
fn ray_depth(v:vec2u) -> f32 {
  return select(min(bitcast<f32>(v.y),3.0),3.0,v.x==LOFT_EMPTY);
}
@fragment fn fs_resolve(@builtin(position) pos:vec4f) -> @location(0) vec4f {
  let px=vec2i(pos.xy); let hdr=textureLoad(MarshBackdrop,px,0);
  if {{AOV_MODE}}u!=0u {return hdr;}
  let vis=textureLoad(vis_tex,px,0).xy; let eye=frame.eye.xyz; let rd=loft_ray(pos.xy);
  var end=select(bitcast<f32>(vis.y),200.0,vis.x==LOFT_EMPTY);
  var base=hdr.rgb;
  if environment(vis.x) {
    if rd.y<-.0001 { end=min(end,(-.2976-eye.y)/rd.y); }
    // Circle of confusion from a lens focused on the mask. Rejected foreground
    // taps cannot bleed ivory or leaf highlights into the distant landscape.
    let radius=8.0*smoothstep(1.55,4.9,end)*f32(frame.size.x)/1024.0;
    if radius>.65 {
      var sum=base; var weights=1.0;
      let hi=vec2i(frame.size.xy)-1;
      for(var j=0u;j<8u;j++) {
        let a=f32(j)*2.39996;
        let offset=vec2i(round(radius*sqrt((f32(j)+.5)/8.0)*vec2f(cos(a),sin(a))));
        let npx=clamp(px+offset,vec2i(0),hi);
        let nv=textureLoad(vis_tex,npx,0).xy;
        if environment(nv.x) {sum+=textureLoad(MarshBackdrop,npx,0).rgb;weights+=1.0;}
      }
      base=sum/weights;
    }
  }
  // Fog varies slowly across a pixel. Use full-resolution depth to keep it
  // behind the rim of the skull, the cage posts and thin leaf margins.
  let h=pos.xy*.5-.5; let st=fract(h);
  let hi=vec2i(textureDimensions(AirIntegral))-1;
  var sum=vec4f(0); var weight=0.0; var closest=1e6; var nearest=vec4f(0,0,0,1);
  for(var i=0u;i<4u;i++) {
    let corner=vec2i(vec2u(i&1u,i>>1u));
    let uv=clamp(vec2i(floor(h))+corner,vec2i(0),hi);
    let full=min(uv*2+1,vec2i(frame.size.xy)-1);
    let dv=abs(ray_depth(textureLoad(vis_tex,full,0).xy)-ray_depth(vis));
    let pair=select(vec2f(1)-st,st,corner==vec2i(1));
    let w=pair.x*pair.y/(1.0+3160.0*dv*dv);
    let medium=textureLoad(AirIntegral,uv,0);
    if dv<closest {closest=dv;nearest=medium;}
    weight+=w; sum+=medium*w;
  }
  var fog=sum/max(weight,.00001);
  if weight<.006 {fog=select(vec4f(0,0,0,1),nearest,closest<.12);}
  return vec4f(base*fog.a+fog.rgb,1);
}
