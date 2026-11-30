struct Cell { d:f32 }
@group(1) @binding(0) var<storage,read_write> VolBase:array<Cell>;
@group(1) @binding(1) var<storage,read_write> VolField:array<Cell>;
@group(1) @binding(2) var<storage,read> VolStateBuf:array<vec4u>;
@group(1) @binding(3) var<storage,read_write> GuardianSolid:array<Cell>;
@compute @workgroup_size(4,4,4) fn carve(@builtin(global_invocation_id) g:vec3u) {
  if VolStateBuf[0].x!=0u { return; }
  let lo=vec3f(f32({{X0}}),f32({{Y0}}),f32({{Z0}}));
  let hi=vec3f(f32({{X1}}),f32({{Y1}}),f32({{Z1}}));
  let p=mix(lo,hi,(vec3f(g)+0.5)/160.0);
  let slab=mix(vec3f(-.354,-.307,-.354),vec3f(.354,-.200,.354),(vec3f(g)+.5)/160.0);
  let q=(slab+vec3f(0,.21,0))/.12;
  let i=g.x+160u*(g.y+160u*g.z);
  // The high-frequency mineral cortex and facial perforations have a raster
  // surface. Keep the solid field behind them for lamp and air occlusion.
  GuardianSolid[i].d={{BODY}}(p);
  let carved=.12*{{DAIS}}(q);
  VolBase[i].d=carved;
  VolField[i].d=carved;
}
