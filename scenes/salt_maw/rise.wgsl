// Bin material by where it meets the sand, not by its meridian on
// the unbent tube. Keep the first upward crossing of each sample.
struct Crossing { p:vec4f, d:vec4f }
@group(1) @binding(0) var<storage,read_write> Outcrop:array<Crossing>;
@group(1) @binding(1) var<storage,read> FlightStamp:array<vec4f>;
@group(1) @binding(2) var<storage,read> RunoffSurface:array<vec4f>;
@group(1) @binding(3) var<storage,read> SandHistory:array<vec2f>;
//@import "../../stdlib/noise/value3.wgsl" as noise
//@import "../../stdlib/physics/sand_sample.wgsl" as history
//@import "deposit.wgsl" as dunes
fn signed_gap(p:vec3f,t:f32)->f32 {
    return p.y-dunes::sand_base(p.xz)-history::sand_profile(0u,length(p.xz),t).x-history::sand_profile(1u,length(p.xz-BITE),t).x;
}
@compute @workgroup_size(64) fn observe(@builtin(global_invocation_id) id:vec3u) {
    if FlightStamp[9].x<.5 {return;}
    let i=id.x;
    Outcrop[i]=Crossing();
    if FlightStamp[9].y<.5 || all(FlightStamp[27].xyz<=vec3f(0.)) {return;}
    let first=52u*96u+i;
    var a=RunoffSurface[first].xyz;
    var low=signed_gap(a,1.);
    for(var j=1u;j<=48u;j++){
        let b=RunoffSurface[first+6144u*j].xyz;
        let t=f32(j+24u)/24.;
        let high=signed_gap(b,t);
        if low>=0. || high>=0. {
            let start=low>=0.;
            let h=select(saturate(-low/max(high-low,.000001)),0.,start);
            let p=mix(a,b,h);
            Outcrop[i]=Crossing(vec4f(p,t+(h-1.)/24.),vec4f(24.*(b-a),select(1.,2.,start)));
            return;
        }
        a=b;
        low=high;
    }
}
