fn environmentLobe(s:Surface,v:vec3f,dfg:vec2f,ao:vec4f)->vec3f {
    let f0=mix(vec3f(.04),s.base,s.metal);let e=fil_ibl_dfg(f0,dfg);
    let glossy=e*fil_energy(f0,dfg.y)*reflectedLight(s,v);
    var irradiance=ambientAt(ao.xyz);
    if s.id==2u {irradiance+=fil_subsurface_ibl(irradiance,sky(-v),s.base,.25);}
    return (skyOcclusion(s,ao.w)*glossy+(1.0-e)*s.base*(1.0-s.metal)*ao.w*irradiance);
}
fn skyOcclusion(s:Surface,ao:f32)->f32 {return mix(1.0,ao,s.rough);}
