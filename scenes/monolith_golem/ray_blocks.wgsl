{{RAY_STORAGE}}

@group(1) @binding(0) var<storage,read_write> RayBlocks: array<RayBlock>;

@compute @workgroup_size(64)
fn bake_ray_blocks(@builtin(global_invocation_id) id: vec3u) {
  if id.x >= arrayLength(&RayBlocks) { return; }
  let center = {{LAYOUT}}(id.x,0u).xyz;
  let axis = {{LAYOUT}}(id.x,1u).xyz;
  let radii = {{LAYOUT}}(id.x,2u).xyz;
  let uy = normalize(axis);
  let uz = normalize(cross(vec3f(1,0,0),uy));
  let ux = cross(uy,uz);
  let a = ux/radii.x;
  let b = uy/radii.y;
  let c = uz/radii.z;
  let radius = 1.20*max(radii.x,max(radii.y,radii.z));
  let width = .13*min(radii.x,min(radii.y,radii.z));
  var planes: array<vec4f,11>;
  for (var i=0u; i<11u; i++) { planes[i] = {{SUPPORT}}(a,b,c,i); }
  RayBlocks[id.x] = RayBlock(vec4f(center,radius),vec4f(width,0,0,0),planes);
}
