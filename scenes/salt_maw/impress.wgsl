{{PATH}}
{{NOISE}}
{{SAMPLE}}
{{PATCH}}
{{DEPOSIT}}
{{TERRAIN}}
struct Node { pos:vec4f, uv:vec4f }
@group(1) @binding(0) var<storage,read_write> Levers:array<f32>;
@group(1) @binding(1) var<storage,read_write> JawPrint:array<vec4f>;
@group(1) @binding(2) var<storage,read> FlightStamp:array<vec4f>;
@group(1) @binding(3) var<storage,read> BurrowSpine:array<BurrowStation>;
@group(1) @binding(4) var<storage,read> SandPatch:array<vec2f>;
@group(1) @binding(5) var<storage,read> SandHistory:array<vec2f>;
@group(1) @binding(6) var<storage,read> SpringLag:array<SpringSample>;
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
fn patch_domain()->vec4f {return {{DOMAIN}}();}
fn bed_mix()->f32 {return {{MIXING}}();}
fn climate()->vec4f {return {{WEATHER}}();}
{{SCORE}}
{{LAG}}
{{RUGAE}}
{{FOLLOW}}
{{OVALIZE}}
{{ANATOMY}}
{{FITTED}}
{{MEMBRANE}}
@compute @workgroup_size(64) fn working_rows(@builtin(global_invocation_id) id:vec3u) {
    if FlightStamp[9].x<.5 {return;}
    let i=id.x;
    let load=FlightStamp[12].w;
    if (load<=0. && FlightStamp[22].x<=0.) || diving() || FlightStamp[9].y<.5 {
        JawPrint[i]=vec4f(0.);
        Levers[i]=0.;
        return;
    }
    let rows=array(360.,373.,384.,392.,397.,400.,404.,408.,412.,416.,420.,426.);
    let tick=156u+i/2880u;
    let t=f32(tick)/24.;
    let pose=fitted_pose(tick+1u,t);
    let node=mantle(f32(i%240u)/240.,rows[(i/240u)%12u],pose);
    let p=node.pos.xyz;
    Levers[i]=lever(node.uv.y);
    let d=bed(p.xz,t)-p.y;
    JawPrint[i]=vec4f(p,d);
}
