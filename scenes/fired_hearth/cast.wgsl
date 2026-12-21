fn pose()->vec3f{return {{POSE}}();}
fn expression()->vec4f{return {{EXPRESSION}}();}
fn kit()->vec4f{return {{KIT}}();}
fn loadShift()->f32{return {{LOADING}}();}
{{SHAPES}}
fn feet()->vec3f{return {{FEET}}();}
{{LOWER}}
fn curl()->f32{return {{GRASP}}();}
fn hornOffset()->f32{return {{HORN_OFFSET}}();}
{{HANDS}}
{{HORN}}
{{BODY}}
{{LOCKS}}
{{MANE}}
{{HEAD}}
fn plateEdge(d:f32,s:f32,r:f32)->f32{return {{STEP_LAME}}(d,s,r,.0025);}
fn drapeFold(d:f32,s:f32,r:f32,w:f32)->f32{return {{DRAPE}}(d,s,r,w);}
fn lameLift()->f32{return {{LIFT}}();}
{{CLOTH}}
{{GREAVES}}
{{ARMOR}}
{{ENGINE}}
