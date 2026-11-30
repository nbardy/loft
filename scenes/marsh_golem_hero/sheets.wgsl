{{SHEETS}}
{{FRONDS}}

@fragment fn fs_mantle_sheet(in:SheetVert, @builtin(front_facing) ff:bool) -> SheetFrag {
  let seed = fract(0.23+f32(in.id)*0.618034);
  let tangent=dpdx(in.p)*dpdy(in.uv).y-dpdy(in.p)*dpdx(in.uv).y;
  let n = select(-normalize(in.n),normalize(in.n),ff);
  let vis = vec2u(0x777A0000u|in.id,bitcast<u32>(distance(in.p,frame.eye.xyz)));
  if {{AOV_MODE}}u==1u { return SheetFrag(vec4f(0.5*n+0.5,1),vis); }
  if in.id>=8u {
    let maps=leaf_analytical_maps(vec2f(2*in.uv.x-1,in.uv.y),.54*seed,ff);
    return SheetFrag(vec4f(marsh_frond(maps,in.p,n,tangent,ff,in.clip.xy),1),vis);
  }
  let row = MeshSheets[in.id];
  let sun = normalize(frame.sun.xyz);
  let v = normalize(frame.eye.xyz-in.p);
  let sh = vol_shadow_map_pcf(in.p,n,sun,0.0,in.clip.xy,2.6);
  let diffuse = 0.22+1.12*sh*max(dot(n,sun),0.0);
  let velvet = pow(1.0-clamp(abs(dot(v,n)),0.0,1.0),3.0);
  let wool = row.color_tr.rgb*(diffuse+0.26*velvet);
  let trim = vec3f(0.48,0.25,0.062)*(diffuse+sh*pow(max(dot(n,normalize(v+sun)),0.0),34.0));
  return SheetFrag(vec4f(select(wool,trim,in.uv.y>1.0-row.color_tr.w),1),vis);
}
