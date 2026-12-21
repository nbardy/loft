fn displacement(xz:vec2f,t:f32)->vec2f {
    let control=sand_profile(0u,length(xz),t)+sand_profile(1u,length(xz-BITE),t);
    let field=sand_patch_sample(xz,t,patch_domain());
    return mix(control,field,bed_mix());
}
fn bed(xz:vec2f,t:f32)->f32 {
    return sand_base(xz)+displacement(xz,t).x;
}
