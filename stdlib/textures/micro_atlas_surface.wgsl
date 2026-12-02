{{NOISE}}
{{GRAD}}
{{SPECTRA}}
{{FILTER}}
{{ATOMS}}
{{DFG}}
{{PBR}}
{{SURFACE}}
{{LIBRARY}}
fn atlas_patch(row:u32,uv:vec2f,texel:vec2u)->Specimen {
    let s={{EVALUATE}}(vec3f(uv,0),vec3f(0,0,1),f32(row),ATLAS_PITCH_M);
    return atlas_pack(s.base_color,s.height_m,s.normal,s.roughness,s.micro_ao);
}
