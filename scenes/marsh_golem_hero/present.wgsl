@group(1) @binding(0) var<storage,read> StormAmber:array<u32>;
@group(2) @binding(0) var VolFogHdr:texture_2d<f32>;
@vertex fn vs_present(@builtin(vertex_index) i:u32) -> @builtin(position) vec4f {
  return vec4f(vec2f(f32((i<<1u)&2u),f32(i&2u))*2.0-1.0,0,1);
}
fn node(i:u32) -> vec3f {
  let v=StormAmber[i]; return vec3f(vec3u(v,v>>10u,v>>20u)&vec3u(1023u))/1023.0;
}
@fragment fn fs_present(@builtin(position) pos:vec4f) -> @location(0) vec4f {
  let px=vec2i(pos.xy);
  let raw=textureLoad(VolFogHdr,px,0);
  if {{AOV_MODE}}u!=0u { return raw; }
  let hi=vec2i(textureDimensions(VolFogHdr))-1;
  // Resolve isolated subpixel fibres in display-luma space before the film curve.
  // Opposing neighbours must agree, so a resolved edge retains its contrast.
  let north=textureLoad(VolFogHdr,clamp(px+vec2i(0,-1),vec2i(0),hi),0).rgb;
  let south=textureLoad(VolFogHdr,clamp(px+vec2i(0,1),vec2i(0),hi),0).rgb;
  let west=textureLoad(VolFogHdr,clamp(px+vec2i(-1,0),vec2i(0),hi),0).rgb;
  let east=textureLoad(VolFogHdr,clamp(px+vec2i(1,0),vec2i(0),hi),0).rgb;
  let y=vec3f(.2126,.7152,.0722);
  let center=sqrt(max(.00001,dot(raw.rgb,y)));
  let nb=sqrt(max(vec4f(.00001),vec4f(dot(north,y),dot(south,y),dot(west,y),dot(east,y))));
  let edge=abs(nb.x-nb.y)+abs(nb.z-nb.w);
  let curvature=abs(dot(nb,vec4f(.25))-center);
  let blend=.58*smoothstep(.022,.14,curvature)/(1.0+7.2*edge);
  var c=mix(raw.rgb,.25*(north+south+west+east),blend);
  var halo=vec3f(0);
  for(var i=0u;i<8u;i++) {
    let xy=array<vec2i,8>(vec2i(2,1),vec2i(-2,-1),vec2i(1,-2),vec2i(-1,2),vec2i(5,2),vec2i(-5,-2),vec2i(-2,5),vec2i(2,-5))[i];
    let s=textureLoad(VolFogHdr,clamp(px+xy,vec2i(0),hi),0).rgb;
    halo+=max(s-1.0,vec3f(0));
  }
  let ndc=2.0*pos.xy/vec2f(frame.size.xy)-1.0;
  c=(c+halo*vec3f(0.019,0.012,0.006))*(1.0-0.125*pow(min(0.66*dot(ndc,ndc),1.0),1.55));
  let p=clamp(32.0*log(1.0+12.0*max(c,vec3f(0)))/log(385.0),vec3f(0),vec3f(32));
  let cell=min(vec3u(p),vec3u(31)); let t=p-vec3f(cell);
  let i=dot(cell,vec3u(1,33,1089));
  let a=mix(mix(node(i),node(i+1u),t.x),mix(node(i+33u),node(i+34u),t.x),t.y);
  let b=mix(mix(node(i+1089u),node(i+1090u),t.x),mix(node(i+1122u),node(i+1123u),t.x),t.y);
  let s=mix(a,b,t.z);
  return vec4f(select(pow((s+0.055)/1.055,vec3f(2.4)),s/12.92,s<=vec3f(0.04045)),1);
}
