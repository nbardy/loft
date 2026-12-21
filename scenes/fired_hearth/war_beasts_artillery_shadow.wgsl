fn controls()->vec4f {return {{SELECTION}}();}
{{TRIM}}
{{FORMS}}
{{ANATOMY}}
{{APRON}}
fn drapery()->vec3f {return {{DRAPE}}();}
fn hemFlare()->f32 {return drapery().x;}
fn ankleFold(p:vec3f,r:f32,depth:f32)->f32 {
    return {{JOINT}}(p,vec3f(0),vec3f(0,1,0),r,depth,55.);
}
fn scute(d:f32,seam:f32)->f32 {return {{STEP_FOLD}}(d,seam,.022,.04);}
fn noseGrain(p:vec3f)->f32 {return {{BUMP}}(p,1.,19.,.006);}
{{BOAR}}
{{BEAR}}
{{CART}}
{{KILN}}
{{HOWDAH}}
{{ELEPHANT}}
{{LAYOUT_SRC}}
{{ENGINE}}
