// Between the debit at the bed and free flight, the same particle slot
// follows the material chart. No cell is charged for a second particle.
{{PATH}}
{{NOISE}}
{{SAMPLE}}
{{DEPOSIT}}
{{PATCH}}
{{TERRAIN}}
struct Node { pos:vec4f, uv:vec4f }
struct Ejection { start:vec4f, velocity:vec4f, record:vec4f }
struct Mote { p:vec4f, d:vec4f }
@group(1) @binding(0) var<storage,read_write> DustDensity:array<atomic<u32>>;
@group(1) @binding(1) var<storage,read_write> AirGrains:array<Mote>;
@group(1) @binding(2) var<storage,read> Flights:array<Ejection>;
@group(1) @binding(3) var<storage,read> BurrowSpine:array<BurrowStation>;
@group(1) @binding(4) var<storage,read> SandHistory:array<vec2f>;
@group(1) @binding(5) var<storage,read> SandPatch:array<vec2f>;
@group(1) @binding(6) var<storage,read> SpringLag:array<SpringSample>;
@group(1) @binding(7) var<storage,read> Runnels:array<u32>;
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
fn arc_at(t:f32)->vec4f {return {{ARC}}(t);}
fn coating()->vec4f {return {{COATING}}();}
fn patch_domain()->vec4f {return {{DOMAIN}}();}
fn bed_mix()->f32 {return {{MIXING}}();}
fn climate()->vec4f {return {{WEATHER}}();}
fn plume()->vec4f {return {{PLUME}}();}
fn outer_cloud()->vec4f {return {{OUTER}}(frame.eye.w);}
{{SCORE}}
{{LAG}}
{{RUGAE}}
{{FOLLOW}}
{{OVALIZE}}
{{ANATOMY}}
{{RUNOFF}}
{{SEED}}
{{RIDE}}
{{GRID}}
fn add_cloud(cell:u32,units:u32){atomicAdd(&DustDensity[cell],units);}
{{MASS}}
fn rider_at(i:u32,depart:f32,t:f32)->vec3f {
    let k=24.*t;
    let tick=u32(k);
    let a=ride_pin(i,depart,tick);
    if k==f32(tick) {return a.p;}
    return mix(a.p,ride_pin(i,depart,tick+1u).p,fract(k));
}
@compute @workgroup_size(64) fn cling(@builtin(global_invocation_id) id:vec3u){
    let st=stage_settings();
    let t=event_time();
    if coating().x==0. || st.x==0. || st.y==0. || t<1. {return;}
    let i=id.x+49152u;
    let f=Flights[i];
    let debit=f.record.x;
    let open=max(debit,t-{{CURRENT}}().z);
    if f.record.z!=6. || t<debit || open>=f.start.w {return;}
    let previous=rider_at(i,debit,open);
    if t>=f.start.w {
        // The lens opened before release. A free flight truncated at
        // the launch point would give the first frame a shorter streak.
        let m=AirGrains[i];
        if m.p.w>0. {AirGrains[i].d=vec4f(m.p.xyz-previous,m.d.w);}
        return;
    }
    let p=rider_at(i,debit,t);
    if p.y<bed(p.xz,t) {return;}
    let k=hash_u(i);
    let size=(.016+.041*rnd(k+4u)*rnd(k+4u))*.78;
    let pale=(.51+.57*rnd(k+7u))*(.74+.42*rnd(k+1u));
    if {{CLOUDS}}().x>0. {
        if atomicLoad(&DustDensity[2u*CLOUD_CELLS])==0u {atomicStore(&DustDensity[2u*CLOUD_CELLS],1u);}
        deposit_cloud(p,f.record.y*(1360./393216.),0u);
    }
    AirGrains[i]=Mote(vec4f(p,size),vec4f(p-previous,pale));
}
