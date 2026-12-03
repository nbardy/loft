{{SHEETS}}
{{STUDY}}
{{FRONDS}}
{{MANTLE}}

@fragment fn fs_mantle_sheet(in:SheetVert,@builtin(front_facing) ff:bool)->SheetFrag {
  let v=normalize(frame.eye.xyz-in.p);
  let n=select(-normalize(in.n),normalize(in.n),dot(in.n,v)>0.);
  let sun=normalize(frame.sun.xyz);
  // Bias toward the incident face for a transmitting sheet.
  let sh=vol_shadow_map_pcf(in.p,select(-n,n,dot(n,sun)>0.),sun,0.,in.clip.xy,2.6);
  let vis=vec2u(0x777A0000u|in.id,bitcast<u32>(distance(in.p,frame.eye.xyz)));
  if in.id>=8u && leaf_contour(vec2f(2.*in.uv.x-1.,in.uv.y)).x<0. { discard; }
  if {{AOV_MODE}}u==1u { return SheetFrag(vec4f(.5*n+.5,1),vis); }
  if in.id>=8u {
    return SheetFrag(vec4f(marsh_leaf(in,ff,fract(.23+f32(in.id)*.618034),v,sun,sh),1),vis);
  }
  let row=MeshSheets[in.id];
  return SheetFrag(vec4f(marsh_wool(in.uv,row.color_tr.rgb,row.color_tr.w,n,in.tangent,v,sun,sh),1),vis);
}
