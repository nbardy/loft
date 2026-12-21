{{PATH}}
@group(1) @binding(1) var<storage,read> BurrowSpine:array<BurrowStation>;
struct Node { pos: vec4f, uv: vec4f }
@group(1) @binding(0) var<storage,read_write> Shell: array<Node>;
fn arc_settings()->vec4f {return {{ARC}}();}
fn form_settings()->vec4f {return {{FORM}}();}
fn valve_settings()->vec4f {return {{VALVES}}();}
fn stage_settings()->vec4f {return vec4f(0.);}
fn rest_valves()->vec4f {return {{VALVES}}();}
fn neck_wear()->f32 {return 1.;}
fn features()->vec4f{return vec4f(0,1,0,0);}
fn muscle_time()->f32{return -12.;}
fn contour()->vec4f{return {{CONTOUR}}();}
fn hood_settings()->vec4f{return {{HOOD}}();}
fn structure()->vec4f{return {{STRUCTURE}}();}
fn profiles()->vec4f{return {{PROFILES}}();}
fn generation()->vec4f{return {{REPLACEMENT}}();}
fn dentition()->vec4f{return {{DENTITION}}();}
fn shelf_lag(q:f32,n:vec3f,t:f32)->f32{return 0.;}
fn follow_tip(q:f32,s:f32,edge:f32,open:f32,axis:vec3f,t:f32)->vec3f{return vec3f(0);}
{{RUGAE}}
fn body_settings()->vec4f{return {{BODY}}();}
fn ring_settings()->vec2f{return {{BANDS}}();}
{{OVALIZE}}
{{ANATOMY}}
@compute @workgroup_size(64) fn sculpt(@builtin(global_invocation_id) id:vec3u) {
    let i=id.x;
    let pose=Pose(arc_settings(),valve_settings(),muscle_time(),0u);
    if i>=150721u {return;}
    Shell[i]=animal_vertex(i,pose);
}
