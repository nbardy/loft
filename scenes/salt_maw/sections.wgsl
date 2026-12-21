{{PATH}}
struct Node { pos:vec4f, uv:vec4f }
@group(1) @binding(0) var<storage,read_write> Sections:array<vec4f>;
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
fn surface_point(a:f32,s:f32,pose:Pose,b:BurrowFrame)->vec2f {
    let end=cleft(a,pose);
    let p=tissue(a,s,end,1.,0.,pose).pos.xyz-b.p;
    return vec2f(dot(p,b.across),dot(p,b.front))*(1.-smoothstep(end-.26,end+.6,s));
}
@compute @workgroup_size(64) fn section(@builtin(global_invocation_id) id:vec3u){
    let i=id.x;
    if i>=10329u || FlightStamp[9].x<.5 {return;}
    let tick=i/33u;
    if leaping() || !diving() || tick<156u || (tick>305u && FlightStamp[33].w>=.5) {Sections[i]=vec4f(0);return;}
    let t=f32(tick)/24.;
    let pose=fitted_pose(tick+1u,t);
    let q=f32(i%33u)*{{DIVE}}().y/32.;
    let b=approach_frame(q,tick+1u);
    let s=q-pose.arc.x;
    var prev=surface_point(0.,s,pose,b);
    var twice=0.;
    for(var k=1u;k<=12u;k++){
        let p=surface_point(TAU*f32(k)/12.,s,pose,b);
        twice+=prev.x*p.y-p.x*prev.y;
        prev=p;
    }
    // 12 sin(2 pi / 12) = 6. Match the radius of a circular control.
    Sections[i]=vec4f(b.p,sqrt(max(0.,twice/6.)));
}
