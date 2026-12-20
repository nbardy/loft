{{PATH}}
{{NOISE}}
{{SAMPLE}}
{{PATCH}}
{{DEPOSIT}}
{{TERRAIN}}
struct Node { pos:vec4f, uv:vec4f }
@group(1) @binding(0) var<storage,read_write> Pressure:array<atomic<u32>>;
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
@compute @workgroup_size(64) fn press(@builtin(global_invocation_id) id:vec3u) {
    if FlightStamp[9].x<.5 {return;}
    let i=id.x;
    let load=FlightStamp[12].w;
    if load<=0. || diving() || FlightStamp[9].y<.5 {
        JawPrint[i]=vec4f(0.);
        return;
    }
    let rows=array(360.,373.,384.,392.,397.,400.,404.,408.,412.,416.,420.,426.);
    let tick=156u+i/2880u;
    let t=f32(tick)/24.;
    let pose=Pose({{ARC}}(t),valve_at(t),t,tick+1u);
    let p=mantle(f32(i%240u)/240.,rows[(i/240u)%12u],pose).pos.xyz;
    let d=bed(p.xz,t)-p.y;
    JawPrint[i]=vec4f(p,d);
    let envelope=smoothstep(6.76,7.12,t)-smoothstep(9.91,10.63,t);
    if d<=0. || envelope<=0. {return;}
    let domain=patch_domain();
    let cell=(p.xz-domain.xy)/domain.z+vec2f(31.5,23.5);
    let nearest=vec2i(round(cell));
    let depth=2.4*(1.-exp(-d/2.4));
    let fixed_volume=8192.*domain.z*domain.z*load*depth*envelope;
    for(var j=0u;j<9u;j++){
        let v=nearest+vec2i(i32(j%3u)-1,i32(j/3u)-1);
        if any(v<vec2i(0)) || any(v>=vec2i(64,48)) {continue;}
        let r=domain.z*length(vec2f(v)-cell);
        let amount=u32(round(fixed_volume*(1.-smoothstep(.43,2.21,r))));
        // The two faces of a folded lip press one bed. A sum here
        // would count the same indentation twice at the rolled seam.
        atomicMax(&Pressure[3072u*tick+u32(v.x+64*v.y)],amount);
    }
}
