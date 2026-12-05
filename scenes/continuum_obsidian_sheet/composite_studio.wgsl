{{CORE}}
{{BANK}}
{{LATTICE_SRC}}
{{GRAD}}
{{SPECTRA}}
{{FILTER}}
{{ATOMS}}
{{DFG}}
{{PBR}}
{{SURFACE}}
{{STUDY}}
{{OBSERVATION}}
{{MATERIAL}}
{{CUT}}
{{COMPOSITE}}
{{SPECIMENS}}
{{SOFTBOXES}}

struct SpecimenSurface { albedo: vec3f, normal: vec3f, roughness: f32, f0: f32 }
fn quarry_specimen(p: vec3f,n: vec3f,gravity: vec3f,fp: MaterialFootprint,ctl: vec4f,
                   seed: u32,scale: f32,depth: f32) -> SpecimenSurface {
  let s = granite_obsidian(p,n,gravity,fp,seed,scale,depth,obsidian_phases(p,fp,seed,scale,depth));
  return SpecimenSurface(s.albedo,s.normal,s.roughness,.04);
}
{{CARVED_STUDIO}}
@vertex fn screen(@builtin(vertex_index) i:u32) -> @builtin(position) vec4f {
  return vec4f(array(vec2f(-1,-1),vec2f(3,-1),vec2f(-1,3))[i],0,1);
}
@fragment fn photograph(@builtin(position) px: vec4f) -> @location(0) vec4f {
  return carved_photo(px.xy,vec4f(480,1,0,0),{{CONTROLS}}());
}
