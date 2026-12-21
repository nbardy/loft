// The optical saltation stream is driven by pressure, independent
// of the ballistic carriers. Both passes accumulate the same fog.
struct Mote { p:vec4f, d:vec4f }
@group(1) @binding(0) var<storage,read_write> DustDensity:array<atomic<u32>>;
@group(1) @binding(1) var<storage,read_write> AirGrains:array<Mote>;
@group(1) @binding(2) var<storage,read> SandHistory:array<vec2f>;
@group(1) @binding(3) var<storage,read> SandPatch:array<vec2f>;
@group(1) @binding(4) var<storage,read> Pressure:array<u32>;
fn plume()->vec4f {return {{PLUME}}();}
fn outer_cloud()->vec4f {return {{OUTER}}(frame.eye.w);}
fn rest_valves()->vec4f{return {{VALVES}}();}
fn stage_settings()->vec4f{return {{STAGE}}();}
fn patch_domain()->vec4f {return {{DOMAIN}}();}
fn bed_mix()->f32 {return {{MIXING}}();}
fn jaw_pressure()->f32 {return {{CONTACT}}();}
{{NOISE}}
{{SCORE}}
{{SAMPLE}}
{{PATCH}}
{{DEPOSIT}}
{{TERRAIN}}
{{GRID}}
{{SUSPEND}}
{{NEIGHBOURS}}
{{HOPS}}
@compute @workgroup_size(128) fn scuff(@builtin(global_invocation_id) id:vec3u){
    let i=147456u+id.x;
    AirGrains[i]=Mote(vec4f(0),vec4f(0));
    let st=stage_settings();
    let t=event_time();
    if leaping() || st.x==0. || st.y==0. || t<1. || t>spray_end(0.) {return;}
    saltation(i,t);
}
