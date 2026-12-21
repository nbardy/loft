// Solve the remaining returns on the actual surface at the end of the
// take. Flakes still attached at the cut start on the held triangle.
@group(1) @binding(0) var<storage,read_write> LateGrid:array<atomic<u32>>;
@group(1) @binding(1) var<storage,read_write> Rain:array<vec4f>;
@group(1) @binding(2) var<storage,read> FlightStamp:array<vec4f>;
@group(1) @binding(3) var<storage,read> Flakes:array<Ejection>;
@group(1) @binding(4) var<storage,read> SandPatch:array<vec2f>;
@group(1) @binding(5) var<storage,read> SandHistory:array<vec2f>;
struct Ejection { start:vec4f, velocity:vec4f, record:vec4f }
fn patch_domain()->vec4f {return {{DOMAIN}}();}
fn bed_mix()->f32 {return {{MIXING}}();}
{{NOISE}}
{{SAMPLE}}
{{PATCH}}
{{DEPOSIT}}
{{TERRAIN}}
{{DRAG}}
{{TRANSFER}}
fn held_point(f:Ejection,age:f32,wind:vec3f)->vec3f {
    return sand_flight(f.start.xyz,f.velocity.xyz,age,wind,vec2f(0,f.record.z));
}
fn remaining_flight(f:Ejection,wind:vec3f)->f32 {
    let remaining=53.-f.start.w;
    var lo=max(0.,13.-f.start.w);
    let start=held_point(f,lo,wind);
    if start.y<=bed(start.xz,13.) {return lo;}
    var hi=lo;
    for(var i=0;i<320;i++){
        hi=min(remaining,hi+.125);
        let p=held_point(f,hi,wind);
        if p.y<=bed(p.xz,13.) {break;}
        if hi>=remaining {return -1.;}
        lo=hi;
    }
    for(var j=0;j<17;j++){
        let mid=.5*(lo+hi);
        let p=held_point(f,mid,wind);
        if p.y>bed(p.xz,13.) {lo=mid;}else{hi=mid;}
    }
    return .5*(lo+hi);
}
@compute @workgroup_size(128) fn continue_fall(@builtin(global_invocation_id) id:vec3u) {
    let i=id.x;
    if FlightStamp[9].x<.5 {return;}
    let f=Flakes[i];
    if f.record.w> -2. || f.record.y<=0. {Rain[i]=vec4f(0,0,-4,0);return;}
    if f.start.w>=53. {Rain[i]=vec4f(53,-1,-3,0);return;}
    let climate={{WEATHER}}();
    let wind=vec3f(climate.x,0,climate.y);
    let age=remaining_flight(f,wind);
    if age<0. {Rain[i]=vec4f(53,-1,-2,0);return;}
    let t=f.start.w+age;
    let p=held_point(f,age,wind);
    let cell=return_cell(p.xz,patch_domain());
    var receipt=-1.;
    if cell>=0 {
        let tick=clamp(u32(ceil((t-13.)*8.)),1u,320u);
        let row=u32(cell)+3072u*(tick-1u);
        atomicAdd(&LateGrid[row],u32(f.record.y));
        receipt=f32(row);
    }
    Rain[i]=vec4f(t,age,receipt,p.y-bed(p.xz,13.));
}
