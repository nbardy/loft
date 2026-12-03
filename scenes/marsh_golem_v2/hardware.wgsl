{{SWEEPS}}
@vertex fn vs_hardware(@builtin(vertex_index) vid:u32)->SweepVert {
  return msw_vertex(vid+MSW_VERTS_PER_ROW,false);
}
