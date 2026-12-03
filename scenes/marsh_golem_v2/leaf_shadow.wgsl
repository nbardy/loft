{{SHEETS}}
{{BOTANICAL}}
@fragment fn fs_leaf_shadow(in:SheetVert) {
  // The stock shadow vertex only writes clip position. Use the colour vertex's
  // UV chart in vs_leaf_shadow so serrated edges cast the same silhouette.
  if in.id>=8u && leaf_contour(vec2f(2.*in.uv.x-1.,in.uv.y)).x<0. { discard; }
}
@vertex fn vs_leaf_shadow(@builtin(vertex_index) vid:u32)->SheetVert {
  var out=msh_vertex(vid,false);
  out.clip=frame.light_vp*vec4f(out.p,1);
  return out;
}
