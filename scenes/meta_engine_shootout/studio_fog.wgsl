// Fit Filament's height-fog optical path to the part of the view ray inside
// the lantern's 2.5 m mist bank. The lamp direction drives the forward lobe.
fn participatingAir(ro:vec3f,rd:vec3f,t:f32,pixel:vec2u)->vec4f {
    let bounds=sphereRange(ro,rd,LIGHT_POS,vec3f(2.5));
    let start=max(bounds.x,0.0);let end=min(t,bounds.y);
    if end<=start{return vec4f(0,0,0,1);}
    let density=.045;let toLight=normalize(LIGHT_POS-ro);
    let fog=fil_fog(rd*(end-start),vec3f(density,0,density),0.0,vec3f(0,1e6,1),
                    vec3f(.095,.125,.135),toLight,vec3f(1.55,.50,.08),vec2f(0,410));
    return vec4f(fog.xyz,1.0-fog.w);
}
