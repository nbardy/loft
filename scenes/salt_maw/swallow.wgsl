{{PATH}}
{{NOISE}}
{{SAMPLE}}
{{PATCH}}
{{DEPOSIT}}
{{TERRAIN}}
struct Mote { p:vec4f, d:vec4f }
@group(1) @binding(0) var<storage,read_write> DustDensity:array<atomic<u32>>;
@group(1) @binding(1) var<storage,read_write> AirGrains:array<Mote>;
@group(1) @binding(2) var<storage,read_write> Passage:array<vec4f>;
@group(1) @binding(3) var<storage,read> Sources:array<vec4f>;
@group(1) @binding(4) var<storage,read> BurrowSpine:array<BurrowStation>;
@group(1) @binding(5) var<storage,read> SandHistory:array<vec2f>;
@group(1) @binding(6) var<storage,read> SandPatch:array<vec2f>;
@group(1) @binding(7) var<storage,read> Channels:array<Channel>;
fn rest_valves()->vec4f{return {{VALVES}}();}
fn stage_settings()->vec4f{return {{STAGE}}();}
fn patch_domain()->vec4f {return {{DOMAIN}}();}
fn bed_mix()->f32 {return {{MIXING}}();}
fn climate()->vec4f {return {{WEATHER}}();}
fn plume()->vec4f {return {{PLUME}}();}
fn outer_cloud()->vec4f {return {{OUTER}}(frame.eye.w);}
{{SCORE}}
{{GRID}}
fn feeding_control()->vec4f{return {{FEEDING}}();}
fn current_control()->vec4f{return {{CURRENT}}();}
{{TRANSPORT}}
{{COURSE}}
{{RILL}}
fn add_cloud(cell:u32,units:u32){atomicAdd(&DustDensity[cell],units);}
{{MASS}}
@compute @workgroup_size(128) fn feed(@builtin(global_invocation_id) id:vec3u){
    let j=id.x;
    let i=j+98304u;
    let st=stage_settings();
    let current={{CURRENT}}();
    let t=event_time();
    Passage[j]=vec4f(0);
    if st.x==0. || diving() || st.y==0. || current.x<=.5 || t<7.03 {return;}
    let source=Sources[j];
    let control={{INTAKE}}();
    let dt=t-source.z;
    let guided=rnd(i+188479u)<control.x;
    let duration=source.w+select(0.,16./control.y,guided);
    if dt<0. || dt>duration {return;}
    let k=hash_u(i);
    let r=vec4f(rnd(k),rnd(k+1u),rnd(k+2u),rnd(k+3u));
    let h=vec4f(rnd(k+4u),rnd(k+5u),rnd(k+6u),rnd(k+7u));
    let previous=max(source.z,t-current.z);
    let u=dt/source.w;
    var p=vec3f(0);
    var q=vec3f(0);
    if guided {
        let lane=nearest_gate(source);
        let now=channel_flow(source,t,lane,r,h,control);
        p=now.p;
        q=channel_flow(source,previous,lane,r,h,control).p;
        Passage[j]=vec4f(f32(lane+1u),now.station,u,now.fraction);
    }else{
        p=rill(source,t,r,h);
        q=rill(source,previous,r,h);
    }
    let scale=(.016+.041*h.x*h.x)*(1.15-.57*min(1.,u));
    let pale=(.51+.57*h.w)*(.79+.56*r.y);
    if {{CLOUDS}}().x>0. {
        let flag=2u*CLOUD_CELLS+1u;
        if atomicLoad(&DustDensity[flag])==0u {atomicStore(&DustDensity[flag],1u);}
        deposit_cloud(p,780./49152.,1u);
    }
    AirGrains[i]=Mote(vec4f(p,scale),vec4f(p-q,pale));
}
