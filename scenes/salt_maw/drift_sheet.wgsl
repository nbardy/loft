//@import "../../stdlib/physics/settling_flux.wgsl" as flux
//@import "scarp.wgsl" as face
//@import "../../stdlib/noise/value3.wgsl" as noise
//@import "deposit.wgsl" as dunes
// Chambers is the existing inclusive scan of airborne volume in each
// time slice. This passive tracer follows that partition. It cannot
// withdraw a second load from the bed, even after a backward seek.
struct Push {units:u32,east:u32,south:u32,lift:u32}
@group(1) @binding(0) var<storage,read> FlightStamp:array<vec4f>;
@group(1) @binding(1) var<storage,read> Chambers:array<u32>;
@group(1) @binding(2) var<storage,read> Shove:array<Push>;
@group(1) @binding(3) var<storage,read> SandPatch:array<vec2f>;
@group(1) @binding(4) var<storage,read> ClodMass:array<u32>;
struct Carriage { taken:u32, shed:u32, east:i32, south:i32, lift:i32 }
@group(1) @binding(5) var<storage,read> OnSkin:array<Carriage>;
@group(2) @binding(0) var<storage,read_write> GroundFlow:array<vec4f>;
var<workgroup> datum:array<f32,3072>;
var<workgroup> active_sheet:u32;
fn height_at(i:u32,t:u32)->f32 {
    return datum[i]+SandPatch[t+i].x;
}
fn incoming(i:u32,k:u32,c:f32,axis:vec2f)->vec3f {
    return flux::transport(GroundFlow[k],c,axis)-flux::transport(GroundFlow[i],c,-axis);
}
@compute @workgroup_size(128) fn solve(@builtin(local_invocation_index) lane:u32) {
    if lane==0u {active_sheet=select(0u,1u,FlightStamp[9].x>.5 && FlightStamp[3].w>6.5);}
    if workgroupUniformLoad(&active_sheet)==0u {return;}
    let bed=FlightStamp[0];
    let wind=.27*FlightStamp[1].xy;
    let dt=1./12.;
    let c=dt/bed.z;
    for(var i=lane;i<3072u;i+=128u) {
        let xz=bed.xy+bed.z*(vec2f(f32(i%64u),f32(i/64u))-vec2f(31.5,23.5));
        // SandPatch stores offsets. Recover the exact datum from
        // slope_settle, including cross-slope relief on the receiver.
        datum[i]=face::face_level(xz,FlightStamp[39].x,dunes::sand_base(xz));
        GroundFlow[i]=vec4f(0.);
    }
    workgroupBarrier();
    // All 313 slices belong to one workgroup. Each reads only the
    // preceding published slice. Closed boundaries reflect no mass out.
    for(var tick=1u;tick<=312u;tick++){
        storageBarrier();
        let b=tick*3072u;
        for(var i=lane;i<3072u;i+=128u) {
            let j=b+i;
            let prev=j-3072u;
            let west=min(i%64u,1u);
            let east=min(63u-i%64u,1u);
            let north=min(i/64u,1u)*64u;
            let south=min(47u-i/64u,1u)*64u;
            var q=GroundFlow[prev].xyz;
            if west>0u {q+=incoming(prev,prev-1u,c,vec2f(1.,0.));}
            if east>0u {q+=incoming(prev,prev+1u,c,vec2f(-1.,0.));}
            if north>0u {q+=incoming(prev,prev-64u,c,vec2f(0.,1.));}
            if south>0u {q+=incoming(prev,prev+64u,c,vec2f(0.,-1.));}
            // Solid clasts carry their own optical depth until they
            // crush. Only loose grains seed the suspended tracer.
            let load=OnSkin[j];
            let units=Chambers[j]-select(Chambers[j-1u],0u,i==0u)-ClodMass[j]-load.taken;
            if units>0u {
                let p=Shove[j];
                let launch=vec2f(bitcast<vec2i>(vec2u(p.east,p.south)))/(16.*max(1.,f32(p.units)));
                q+=vec3f(1.,.76*launch)*(f32(units)/4096.);
            }
            if load.shed>0u {
                let impulse=vec2f(f32(load.east),f32(load.south))/16.;
                q+=vec3f(f32(load.shed),.76*impulse)/4096.;
            }
            let span=vec2f(f32(east+west),f32((south+north)/64u));
            let slope=vec2f(height_at(i+east,b)-height_at(i-west,b),
                            height_at(i+south,b)-height_at(i-north,b))/(span*bed.z);
            GroundFlow[j]=flux::settle(q,slope,wind,dt,bed.z,.79,1.63);
        }
    }
}
