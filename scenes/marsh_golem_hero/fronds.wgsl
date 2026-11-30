{{FOLIAGE}}

// Sheets and hanging locks receive the same shadowed sun and finite lamp.
fn marsh_frond(m:BotanicalMaps,p:vec3f,n:vec3f,tangent:vec3f,front:bool,px:vec2f)->vec3f {
  let view=normalize(frame.eye.xyz-p);let sun=normalize(frame.sun.xyz);
  let axis=normalize(tangent-n*dot(tangent,n)+vec3f(1e-9));
  let detail=m.tangent_normal;let perturbed=normalize(n*detail.z+axis*detail.x+cross(n,axis)*detail.y);
  let face=select(-perturbed,perturbed,dot(perturbed,view)>0);
  let slab=botanical_slab(m,face,front,view);
  let shadow=vol_shadow_map_pcf(p,n,sun,0.0,px,2.6);
  let lamp=vec3f(f32({{LX}}),f32({{LY}}),f32({{LZ}}))-p;
  return slab_ibl(slab,vec3f(.17,.22,.24),vec3f(.15,.17,.13),m.cavity_ao)
      +lateral_slab(slab,view,sun,m.thickness)*shadow*vec3f(1.86,1.49,1.04)
      +lateral_slab(slab,view,normalize(lamp),m.thickness)*vec3f(.0044,.0017,.00032)/(.004+dot(lamp,lamp));
}
