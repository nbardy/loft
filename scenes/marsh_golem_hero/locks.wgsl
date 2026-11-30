{{LOCKS}}
{{FRONDS}}

@fragment fn fs_moss_lock(in:VhlVert) -> VhlFrag {
  let t = in.uv.x;
  let phi = in.uv.y;
  let seed = fract(0.618034*f32(in.id)+0.17);
  let uv = vec2f(0.5+0.5*cos(phi),t);
  let moisture = 0.26+0.65*fract(0.49+0.75488*f32(in.id));
  let s = frond_surface(uv,seed,moisture);
  let gn = normalize(in.n);
  let fold = sin(4.0*phi+1.3*t+seed);
  let n = normalize(gn+0.14*cross(normalize(in.tangent),gn)*fold);
  let vis = vec2u(0x77780000u|in.id,bitcast<u32>(distance(in.p,frame.eye.xyz)));
  if VHL_CONFIG.aov==1u { return VhlFrag(vec4f(n*0.5+0.5,1),vis); }
  return VhlFrag(vec4f(marsh_frond(s,in.p,n,in.clip.xy,t,seed),1),vis);
}
