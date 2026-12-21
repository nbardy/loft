// Fewer than 1/24 s of open shutter can cross two adjacent simulation
// intervals. There is at most one timed impulse in each interval.
struct Ejection { start:vec4f, velocity:vec4f, record:vec4f }
struct Mote { p:vec4f, d:vec4f }
@group(1) @binding(0) var<storage,read_write> Turns:array<vec4f>;
@group(1) @binding(1) var<storage,read> Flights:array<Ejection>;
@group(1) @binding(2) var<storage,read> AirGrains:array<Mote>;
@group(1) @binding(3) var<storage,read> SandHistory:array<vec2f>;
@group(1) @binding(4) var<storage,read> Backwash:array<vec4u>;
@group(1) @binding(5) var<storage,read> Detour:array<vec4f>;
fn rest_valves()->vec4f{return {{VALVES}}();}
fn stage_settings()->vec4f{return {{STAGE}}();}
fn separation()->vec2f{return {{SEPARATION}}();}
{{SCORE}}
{{DETOUR}}
{{KNOTS}}
{{NOISE}}
{{SAMPLE}}
{{DEPOSIT}}
{{DISPERSE}}
{{DRAG}}
@compute @workgroup_size(128) fn expose(@builtin(global_invocation_id) id:vec3u) {
    let i=id.x;
    let t=event_time();
    Turns[i]=vec4f(0);
    Turns[i+49152u]=vec4f(0);
    Turns[i+98304u]=vec4f(0);
    if {{CLOUDS}}().w==22. && diving() && AirGrains[i+98304u].p.w>0. {
        let start=Flights[i+98304u].start.w;
        Turns[i+98304u]=vec4f(deflection(i,start,t-start),1.);
    }
    let shutter={{CURRENT}}().z;
    if {{SURGE}}().w<=0. || {{REBOUND}}().x<=0. || {{GRIT}}().x<=0. || shutter<=0. || t>=7.+shutter {return;}
    if AirGrains[i].p.w<=0. {return;}
    let f=Flights[i];
    let phase=release_phase(f.start.w);
    let close=t-f.start.w;
    let open=max(0.,close-shutter);
    if open>=close {return;}
    let wind=vec3f({{WEATHER}}().x,0,{{WEATHER}}().y);
    let split=split_age(i,f.record.z,f.velocity.y);
    let first=u32(phase.y+24.*open);
    var out=i;
    var previous=0.;
    for(var j=first;j<first+2u;j++){
        if u32(phase.x)+j>=168u {break;}
        let k=49152u*j+i;
        let state=Backwash[k];
        if all(state.zw==vec2u(0)) {continue;}
        let turn=unpack_turn(state.zw);
        let a=max(0.,(f32(j)-phase.y)/24.);
        let b=(f32(j+1u)-phase.y)/24.;
        let age=mix(a,b,turn.w);
        if age<=open || age>=close {continue;}
        let u=(age-open)/(close-open);
        // A stroke ending exactly on a common knot may also begin
        // the next interval. Emit a single vertex at that time.
        if u<=previous || u>=1. {continue;}
        var previous_shift=vec3f(0);
        if j>0u {previous_shift=unpack_shift(Backwash[k-49152u].xy);}
        let shift=shifted_path(previous_shift,unpack_shift(state.xy),turn,turn.w);
        let p=sand_flight(f.start.xyz,f.velocity.xyz,age,wind,split)+shift;
        Turns[out]=vec4f(p,u);
        out+=49152u;
        previous=u;
    }
}
