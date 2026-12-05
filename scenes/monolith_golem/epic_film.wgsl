@group(1) @binding(0) var<storage,read> MotionKeys:array<vec4f>;
@group(2) @binding(0) var TransportHdr:texture_2d<f32>;
@vertex fn vs_film(@builtin(vertex_index)i:u32)->@builtin(position)vec4f {
  return vec4f(array(vec2f(-1,-1),vec2f(3,-1),vec2f(-1,3))[i],0,1);
}
fn sample_at(p:vec2i)->vec4f {
  return textureLoad(TransportHdr,clamp(p,vec2i(0),vec2i(textureDimensions(TransportHdr))-1),0);
}
@fragment fn fs_film(@builtin(position)px:vec4f)->@location(0) vec4f {
  let p=vec2i(px.xy);
  if {{DIAGNOSTIC}}()>.5 && {{DIAGNOSTIC}}()<1.5 {
    let x=u32(p.x);let w=MotionKeys[min(u32(p.y),768u)*32u+min(x/16u,31u)];
    let b=f32((bitcast<u32>(w[(x/4u)%4u])>>(8u*(x%4u)))&255u)/255.;
    return vec4f(vec3f(select(pow((b+.055)/1.055,2.4),b/12.92,b<=.04045)),1.);
  }
  let c=sample_at(p);if {{DIAGNOSTIC}}()>1.5 {return vec4f(c.rgb,1.);}
  let invalid=all(c.rgb==vec3f(65504.,0.,65504.)) ||
      any((bitcast<vec3u>(c.rgb)&vec3u(0x7f800000u))==vec3u(0x7f800000u));
  if invalid {return vec4f(1,0,1,1);}
  if {{AUDIT}}()>.5 {return vec4f(0,0,0,1);}
  var sum=c.rgb;var total=1.;var bloom=vec3f(0.);
  let pitch=f32(frame.size.y)/540.;
  for(var i=0u;i<12u;i++){
    let a=2.399963*f32(i);let offset=vec2f(cos(a),sin(a));
    let tap=sample_at(p+vec2i(round(offset*pitch*(2.+1.43*f32(i))))).rgb;
    bloom+=tap*(1.-1./max(1.,max(tap.x,max(tap.y,tap.z))));
    if i<4u {let near=sample_at(p+vec2i(round(offset)));
      let w=.15*exp(-80.*abs(near.a-c.a)-10.*length(near.rgb-c.rgb));sum+=w*near.rgb;total+=w;}
  }
  let x=sum/total+.072*bloom/12.;
  let film=x*(2.51*x+.03)/(x*(2.43*x+.59)+.14);
  let uv=px.xy/vec2f(frame.size.xy);let v=pow(max(.0001,16.*uv.x*uv.y*(1.-uv.x)*(1.-uv.y)),.038);
  return vec4f(clamp(film*v,vec3f(0),vec3f(.991)),1.);
}
