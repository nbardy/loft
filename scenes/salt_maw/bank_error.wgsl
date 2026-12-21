{{ROUND_INFO}}
struct Ejection { start:vec4f, velocity:vec4f, record:vec4f }
@group(1) @binding(0) var<storage,read_write> BankError:array<vec4f>;
@group(1) @binding(1) var<storage,read> FlightStamp:array<vec4f>;
@group(1) @binding(2) var<storage,read> Pierce:array<Ejection>;
@group(1) @binding(3) var<storage,read> Flights:array<Ejection>;
@group(1) @binding(4) var<storage,read> SandHistory:array<vec2f>;
@group(1) @binding(5) var<storage,read> SandPatch:array<vec2f>;
@group(1) @binding(6) var<storage,read> Detour:array<vec4f>;
{{DETOUR}}
fn bed_mix()->f32 {return {{MIXING}}();}
fn patch_domain()->vec4f {return {{DOMAIN}}();}
{{NOISE}}
{{SAMPLE}}
{{PATCH}}
{{DEPOSIT}}
{{TERRAIN}}
@compute @workgroup_size(128) fn compare(@builtin(global_invocation_id) id:vec3u) {
    if FlightStamp[9].x<.5 {return;}
    let i=id.x;
    let j=i+49152u*step_u.iter;
    BankError[j]=vec4f(0);
    if !update_bank() || FlightStamp[23].x<=0. {return;}
    var mismatch=0.;
    var sec=0.;
    if i<23040u {
        let c=Pierce[i];
        sec=c.start.w;
        mismatch=c.start.y-bed(c.start.xz,sec);
    }
    let f=Flights[98304u+i];
    let age=f.velocity.w;
    let p=f.start;
    let w={{WEATHER}}().xy;
    var hit=ballistic_grain(p.xyz,f.velocity.xyz,age)+vec3f(w.x,0,w.y)*wind_time(age);
    if f.record.z==8. {hit+=deflection(i,p.w,age);}
    let takeoff=p.y-bed(p.xz,p.w)-.041;
    let landing=hit.y-bed(hit.xz,p.w+age);
    BankError[j]=vec4f(mismatch,takeoff,landing,sec);
}
