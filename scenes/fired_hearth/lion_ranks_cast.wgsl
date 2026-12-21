fn castSettings()->vec4f {return {{CASTING}}();}
fn anatomySettings()->vec4f {return {{ANATOMY}}();}
fn flexJoin(a:f32,b:f32,w:f32)->f32 {return {{FLEX}}(a,b,w,.063,.014,anatomySettings().y,.105,2.);}
fn plateFold(d:f32,seam:f32)->f32 {return {{STEP_FOLD}}(d,seam,.009,.018);}
fn garment()->vec4f {return {{COSTUME}}();}
fn cinch(d:f32,u:f32)->f32 {return {{PINCH}}(d,u,.007,.004,.023);}
fn pleat(d:f32,u:f32,h:f32)->f32 {return {{DRAPE}}(d,u,h,.041);}
{{QUILT}}
{{CURVES}}
{{BASE_SRC}}
{{KIT_SRC}}
{{ROBE_SRC}}
{{ENGINE}}
