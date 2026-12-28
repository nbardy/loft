{{PATH}}
struct Node { pos:vec4f, uv:vec4f }
@group(1) @binding(1) var<storage,read> FlightStamp:array<vec4f>;
@group(1) @binding(2) var<storage,read> BurrowSpine:array<BurrowStation>;
fn rest_valves()->vec4f {return {{VALVES}}();}
fn form_settings()->vec4f {return {{FORM}}();}
fn stage_settings()->vec4f {return {{STAGE}}();}
fn neck_wear()->f32 {return {{WEAR}}();}
fn features()->vec4f{return {{CHARACTER}}();}
fn profiles()->vec4f{return {{PROFILES}}();}
fn contour()->vec4f{return {{CONTOUR}}();}
fn hood_settings()->vec4f{return {{HOOD}}();}
fn structure()->vec4f{return {{STRUCTURE}}();}
fn generation()->vec4f{return {{REPLACEMENT}}();}
fn dentition()->vec4f{return {{DENTITION}}();}
{{SCORE}}
@group(1) @binding(3) var<storage,read> SpringLag:array<SpringSample>;
fn flex_settings()->vec4f{return {{FLEX}}();}
{{LAG}}
{{RUGAE}}
{{FOLLOW}}
fn body_settings()->vec4f{return {{BODY}}();}
fn ring_settings()->vec2f{return {{BANDS}}();}
{{OVALIZE}}
{{ANATOMY}}
{{FITTED}}
