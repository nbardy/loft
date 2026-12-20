{{PATH}}
{{NOISE}}
struct Node { pos:vec4f, uv:vec4f }
@group(1) @binding(0) var<storage,read_write> RunoffSurface:array<vec4f>;
@group(1) @binding(1) var<storage,read> FlightStamp:array<vec4f>;
@group(1) @binding(2) var<storage,read> BurrowSpine:array<BurrowStation>;
@group(1) @binding(3) var<storage,read> SpringLag:array<SpringSample>;
fn rest_valves()->vec4f {return {{VALVES}}();}
fn form_settings()->vec4f {return {{FORM}}();}
fn stage_settings()->vec4f {return {{STAGE}}();}
fn neck_wear()->f32 {return {{WEAR}}();}
fn features()->vec4f{return {{CHARACTER}}();}
fn contour()->vec4f{return {{CONTOUR}}();}
fn hood_settings()->vec4f{return {{HOOD}}();}
fn structure()->vec4f{return {{STRUCTURE}}();}
fn profiles()->vec4f{return {{PROFILES}}();}
fn generation()->vec4f{return {{REPLACEMENT}}();}
fn dentition()->vec4f{return {{DENTITION}}();}
fn flex_settings()->vec4f{return {{FLEX}}();}
fn body_settings()->vec4f{return {{BODY}}();}
fn ring_settings()->vec2f{return {{BANDS}}();}
{{SCORE}}
{{LAG}}
{{RUGAE}}
{{FOLLOW}}
{{OVALIZE}}
{{ANATOMY}}
@compute @workgroup_size(64) fn survey(@builtin(global_invocation_id) id:vec3u){
    let mobility={{COATING}}();
    if FlightStamp[9].x<.5 || FlightStamp[9].y<.5 || mobility.x*mobility.z<=0. {return;}
    let i=id.x;
    let tick=24u+i/6144u;
    let t=f32(tick)/24.;
    let pose=Pose({{ARC}}(t),valve_at(t),t,tick+1u);
    // 0.8 m is exactly five rows in the uncut chart.
    let node=mantle(f32(i%96u)/96.,85.+5.*f32(i/96u%64u),pose);
    RunoffSurface[i]=vec4f(node.pos.xyz,node.uv.y);
}
