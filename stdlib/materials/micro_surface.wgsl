// Linear reflectance / radiance. N and T are in the caller's frame.
// Height in metres; Burley diffusion length in millimetres.
struct MicroSurface {
    base_color: vec3f, emission: vec3f, normal: vec3f, height_m: f32,
    roughness: f32, metallic: f32, anisotropy: f32, tangent: vec3f,
    coat: f32, coat_rough: f32, ior: f32,
    sss_weight: f32, sss_color: vec3f, sss_radius_mm: f32, micro_ao: f32,
    sheen: vec3f, sheen_rough: f32
}
alias loft_type_MicroSurface = MicroSurface;

fn micro_surface_default(base_color: vec3f, normal: vec3f) -> MicroSurface {
    return MicroSurface(base_color,vec3f(0),normal,0, .4,0,0,vec3f(1,0,0),
                        0,.15,1.5, 0,base_color,1.,1.,vec3f(0),.5);
}
fn micro_to_openpbr(s: MicroSurface) -> OpenPbrParams {
    var p=openpbr_defaults();
    // Preserve the geometric mean of the two GGX alpha axes before clamping.
    let aspect=pow(1.-.9*abs(clamp(s.anisotropy,-1.,1.)),.25);
    let axes=clamp(s.roughness*vec2f(1./aspect,aspect),vec2f(.025),vec2f(1));
    let oriented=select(axes,axes.yx,s.anisotropy<0.);
    p.base_color=s.base_color;
    p.roughness_x=oriented.x; p.roughness_y=oriented.y;
    p.metallic=s.metallic; p.ior=s.ior; p.diffuse_roughness=.55*s.roughness;
    p.coat_weight=s.coat; p.coat_roughness=s.coat_rough; p.coat_ior=s.ior;
    p.subsurface_weight=s.sss_weight; p.subsurface_color=s.sss_color;
    p.subsurface_radius_m=vec3f(.001*s.sss_radius_mm);
    // RGB is the directional-albedo tint times coverage, zero on bare substrates.
    p.sheen_color=s.sheen; p.sheen_weight=select(0.,1.,any(s.sheen>vec3f(0)));
    p.sheen_roughness=s.sheen_rough; p.sheen_ltc=true;
    return p;
}
