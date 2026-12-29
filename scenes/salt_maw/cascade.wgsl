struct Mote { p:vec4f, d:vec4f }
struct Ejection { start:vec4f, velocity:vec4f, record:vec4f }
@group(1) @binding(0) var<storage,read_write> DustDensity:array<atomic<u32>>;
@group(1) @binding(1) var<storage,read_write> Pebbles:array<atomic<u32>>;
@group(1) @binding(2) var<storage,read_write> CrumbMotes:array<Mote>;
@group(1) @binding(3) var<storage,read> Flakes:array<Ejection>;
@group(1) @binding(4) var<storage,read> SandHistory:array<vec2f>;
@group(1) @binding(5) var<storage,read> Rain:array<vec4f>;
@group(1) @binding(6) var<storage,read> Breach:array<vec4f>;
@group(1) @binding(7) var<storage,read> SandPatch:array<vec2f>;
@group(1) @binding(8) var<storage,read> Aperture:array<vec4f>;
@group(1) @binding(9) var<storage,read> IntakeIndex:array<u32>;
@group(1) @binding(10) var<storage,read> ToothPath:array<vec4f>;
@group(1) @binding(11) var<storage,read> ToothBounds:array<vec4f>;
@group(1) @binding(12) var<storage,read_write> ToothHits:array<vec4f>;
@group(1) @binding(13) var<storage,read> Roof:array<vec4f>;
@group(1) @binding(14) var<storage,read> Support:array<vec4f>;
fn plume()->vec4f {return {{PLUME}}();}
fn outer_cloud()->vec4f {return {{OUTER}}(frame.eye.w);}
{{GRID}}
{{NOISE}}
{{DEPOSIT}}
{{SAMPLE}}
{{DRAG}}
{{SCARP}}
{{PATCH}}
{{COVER_SAMPLE}}
{{SIEVE}}
{{RILLS}}
fn add_cloud(cell:u32,units:u32){
    // All of this thin layer is explicit at the camera. Keep the full
    // volume on the sun path and remove it once on the eye path.
    atomicAdd(&DustDensity[cell],units);
    atomicAdd(&Pebbles[cell],units);
}
{{MASS}}
@compute @workgroup_size(128) fn spray(@builtin(global_invocation_id) id:vec3u){
    let i=id.x;
    ToothHits[i]=vec4f(0.);
    CrumbMotes[i]=Mote(vec4f(0),vec4f(0));
    let t=min(frame.eye.w,53.);
    // The 122880 flake slots are idle until 7.25 s. The cover record
    // ends at 6 s. The last grains carried by the lip fade within 15 ticks.
    if t>0. && t<6.625 && {{DUST_CONTROLS}}().z>0. && {{ROOF}}()>0. && {{CURRENT}}().w>0. {
        intake_trail(i,t);
        ToothHits[i]=incident;
        return;
    }
    if t<=7.25 || {{LAYER}}().y<=0. || {{STAGE}}().y<=0. {return;}
    let f=Flakes[i];
    let age=t-f.start.w;
    if f.record.y<=0. || age<0. {return;}
    let duration=select(f.velocity.w,Rain[i].y,f.record.w<= -2.);
    if duration>=0. && age>=duration {return;}
    let climate={{WEATHER}}();
    let wind=vec3f(climate.x,0,climate.y);
    let relax=vec2f(0,f.record.z);
    let p=sand_flight(f.start.xyz,f.velocity.xyz,age,wind,relax);
    let q=sand_flight(f.start.xyz,f.velocity.xyz,max(0.,age-{{CURRENT}}().z),wind,relax);
    let mass=f.record.y/16777216.;
    if {{CLOUDS}}().x>0. {
        atomicStore(&DustDensity[2u*CLOUD_CELLS+1u],1u);
        deposit_cloud(p,mass,1u);
    }
    CrumbMotes[i]=Mote(vec4f(p,mass),vec4f(p-q,.48+.62*rnd(i+7285u)));
}
