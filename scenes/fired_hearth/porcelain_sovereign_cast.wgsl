fn carving()->vec3f {return {{PROJECTION}}();}
fn bevel(d:f32,plane:f32,k:f32)->f32 {return {{CHISEL}}(d,plane,k,1.,1.);}
{{LOCKS}}{{FACE}}
{{TRAIN}}
fn drapery()->vec3f {return {{DRAPE}}();}
fn overhang(d:f32,y:f32,h:f32)->f32 {return {{FOLD}}(d,y,h,.046);}
{{BODY}}
fn offeringPose()->vec3f {return {{POSE}}();}
fn elbowFold(upper:f32,lower:f32,inside:f32)->f32 {
    return {{FLEX}}(upper,lower,inside,.059,.009,.003,.064,1.);
}
{{ROOF}}
fn roofShape()->vec3f {return {{CROWN}}();}
{{SHRINE}}
{{ENGINE}}
