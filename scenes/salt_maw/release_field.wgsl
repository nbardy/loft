// One workgroup for each 1/12 s ledger slice. Each released volume unit
// belongs to exactly one bank and one sector, even during the crossover.
// No shutter time or camera transform enters this histogram.
struct Kick { units:u32, east:i32, south:i32, lift:u32 }
struct Passage { curve:vec4f,socket:vec4f,cut:vec4f,load:vec4f,beat:vec4f,bearing:vec4f,impact:vec4f,sleeve:vec4f }
@group(1) @binding(0) var<storage,read_write> AirIssue:array<vec4f>;
@group(1) @binding(1) var<storage,read> FlightStamp:array<vec4f>;
@group(1) @binding(2) var<storage,read> Crossing:array<Passage>;
@group(1) @binding(3) var<storage,read> Chambers:array<u32>;
@group(1) @binding(4) var<storage,read> Shove:array<Kick>;
@group(1) @binding(5) var<storage,read> ClodMass:array<u32>;
struct Carriage { taken:u32, shed:u32, east:i32, south:i32, lift:i32 }
@group(1) @binding(6) var<storage,read> OnSkin:array<Carriage>;
var<workgroup> volume:array<atomic<u32>,128>;
var<workgroup> vertical:array<atomic<u32>,128>;
var<workgroup> spread:array<atomic<u32>,128>;
var<workgroup> rebuild:u32;

@compute @workgroup_size(128) fn collect(
    @builtin(workgroup_id) group:vec3u,@builtin(local_invocation_index) lane:u32){
    if lane==0u {rebuild=select(0u,1u,FlightStamp[9].x>.5 && FlightStamp[45].x>0.);}
    if workgroupUniformLoad(&rebuild)==0u {return;}
    atomicStore(&volume[lane],0u);
    atomicStore(&vertical[lane],0u);
    atomicStore(&spread[lane],0u);
    workgroupBarrier();
    let bed=FlightStamp[0];
    let a=Crossing[0].beat.z;
    let b=Crossing[0].impact.x;
    let tick=group.x;
    for(var i=lane;i<3072u;i+=128u){
        let j=tick*3072u+i;
        let before=select(0u,Chambers[j-min(i,1u)],i>0u);
        let load=OnSkin[j];
        let loose=Chambers[j]-before-ClodMass[j]-load.taken;
        if loose+load.shed==0u {continue;}
        let p=bed.xy+bed.z*(vec2f(f32(i%64u),f32(i/64u))-vec2f(31.5,23.5));
        let far_bank=abs(p.x-b)<abs(p.x-a);
        let d=p-vec2f(select(a,b,far_bank),0.);
        let u=d/max(.001,length(d));
        let theta=atan2(d.y,d.x+1.e-6);
        // The launch centre coincides with a column of cell centres.
        // atan2 may round an exact quarter turn either way on an adapter.
        let meridian=select(48u,16u,d.y>0.);
        let sector=select(u32(64.+theta*10.18591636)&63u,meridian,abs(d.x)<1.e-5);
        let bin=sector+select(0u,64u,far_bank);
        let push=Shove[j];
        let v=vec3f(f32(push.east),f32(push.south),f32(push.lift))/(16.*max(1.,f32(push.units)));
        let motion=clamp(vec2f(v.z,dot(v.xy,u)),vec2f(0.),vec2f(64.));
        let momentum=vec2u(round(motion*(16.*f32(loose))));
        // Detached sand has its own direction. Project before adding
        // positive fluxes, so one inward stream cannot cancel a plume.
        if load.shed>0u {
            let carried=vec2f(f32(load.lift),dot(vec2f(f32(load.east),f32(load.south)),u));
            let flux=vec2u(round(clamp(carried,vec2f(0.),vec2f(1024.*f32(load.shed)))));
            atomicAdd(&vertical[bin],flux.x);
            atomicAdd(&spread[bin],flux.y);
        }
        atomicAdd(&volume[bin],loose+load.shed);
        atomicAdd(&vertical[bin],momentum.x);
        atomicAdd(&spread[bin],momentum.y);
    }
    workgroupBarrier();
    AirIssue[128u*tick+lane]=vec4f(f32(atomicLoad(&volume[lane]))/4096.,
        f32(atomicLoad(&vertical[lane]))/65536.,f32(atomicLoad(&spread[lane]))/65536.,0.);
}
