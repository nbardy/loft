// Resolve part of the optically active volume at the camera. Keep the
// full original column in DustDensity so its shadow never changes.
struct Ejection { start:vec4f, velocity:vec4f, record:vec4f }
struct Mote { p:vec4f, d:vec4f }
@group(1) @binding(0) var<storage,read_write> Pebbles:array<atomic<u32>>;
@group(1) @binding(1) var<storage,read> AirGrains:array<Mote>;
@group(1) @binding(2) var<storage,read> Flights:array<Ejection>;
@group(1) @binding(3) var<storage,read> Passage:array<vec4f>;
fn plume()->vec4f {return {{PLUME}}();}
fn outer_cloud()->vec4f {return {{OUTER}}(frame.eye.w);}
{{GRID}}
fn add_cloud(cell:u32,units:u32){atomicAdd(&Pebbles[cell],units);}
{{MASS}}
@compute @workgroup_size(128) fn classify(@builtin(global_invocation_id) id:vec3u){
    let i=id.x;
    let front={{SHEET}}();
    if {{CLOUDS}}().x<=0. {return;}
    let grit={{INTAKE}}().w;
    // The curtain and coating occupy 98,304 slots together. Feeding
    // occupies 49,152. A clamped out-of-range read of the last live
    // lane marked the saltation tracers as a second helping of grit.
    if i<49152u && grit>0. && Passage[i].x>0. {
        deposit_cloud(AirGrains[i+98304u].p.xyz,grit*(780./49152.),1u);
    }
    if front.w>=1. {return;}
    let p=AirGrains[i].p;
    if plume().w>4.5 && frame.eye.w<Flights[i].start.w {return;}
    let record=Flights[i].record;
    if p.w==0. || (record.z!=4. && record.z!=6. && record.z!=7. && record.z!=8.) {return;}
    deposit_cloud(p.xyz,record.y*(1360./393216.)*(1.-front.w),select(0u,1u,i>=98304u && plume().w<=4.5));
}
