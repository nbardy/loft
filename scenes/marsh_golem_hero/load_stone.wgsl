{{DATA}}
@group(1) @binding(0) var<storage,read_write> StoneVertices:array<vec4u>;
@group(1) @binding(1) var<storage,read_write> StoneIndices:array<u32>;
@group(1) @binding(2) var<storage,read> VolStateBuf:array<vec4u>;
@compute @workgroup_size(64) fn load_stone(@builtin(global_invocation_id) g:vec3u) {
  if VolStateBuf[0].x!=0u { return; }
  if g.x<arrayLength(&StoneVertices) { StoneVertices[g.x]=sculpt_vertices[g.x]; }
  if g.x<arrayLength(&StoneIndices) { StoneIndices[g.x]=sculpt_indices[g.x]; }
}
