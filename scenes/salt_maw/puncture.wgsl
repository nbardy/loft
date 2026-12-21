{{ROUND_INFO}}
// Each address belongs to a real vertex between the roll and the first
// few rings of the mantle. Find its first passage through the settled
// bank left by the initial shower, before scoring any new excavation.
struct Ejection { start:vec4f, velocity:vec4f, record:vec4f }
@group(1) @binding(0) var<storage,read_write> Pierce:array<Ejection>;
@group(1) @binding(1) var<storage,read> FlightStamp:array<vec4f>;
@group(1) @binding(2) var<storage,read> BurrowSpine:array<BurrowStation>;
@group(1) @binding(3) var<storage,read> SandHistory:array<vec2f>;
@group(1) @binding(4) var<storage,read> SandPatch:array<vec2f>;
@group(1) @binding(5) var<storage,read> SpringLag:array<SpringSample>;
fn bed_mix()->f32 {return {{MIXING}}();}
fn patch_domain()->vec4f {return {{DOMAIN}}();}
{{TONGUE}}
{{SAMPLE}}
{{PATCH}}
{{DEPOSIT}}
{{TERRAIN}}
fn locate(a:vec3f,b:vec3f,tick:u32)->vec4f {
    var lo=0.;
    var hi=1.;
    for(var j=0;j<16;j++){
        let u=.5*(lo+hi);
        let p=mix(a,b,u);
        let t=(f32(tick)+u)/24.;
        if p.y>bed(p.xz,t) {lo=u;}else{hi=u;}
    }
    let u=.5*(lo+hi);
    return vec4f(mix(a,b,u),(f32(tick)+u)/24.);
}
@compute @workgroup_size(64) fn crossing(@builtin(global_invocation_id) id:vec3u) {
    let i=id.x;
    if !update_bank() {return;}
    Pierce[i]=Ejection();
    if FlightStamp[23].x<=0. {return;}
    let angle=f32(i%240u)/240.;
    let row=f32(408u-i/240u);
    var a=vec3f(0);
    var previous=0.;
    for(var tick=120u;tick<=247u;tick++){
        let t=f32(tick)/24.;
        let pose=fitted_pose(tick+1u,t);
        let p=mantle(angle,row,pose).pos.xyz;
        let gap=p.y-bed(p.xz,t);
        if gap<=0. {
            // Negative records distinguish an already buried point
            // from a point that never reached the provisional bank.
            if tick==120u {Pierce[i].record=vec4f(-2,row,0,gap);return;}
            let point=locate(a,p,tick-1u);
            let rate=vec4f(24.*(p-a),24.*(previous-gap));
            Pierce[i]=Ejection(point,rate,vec4f(f32(tick-1u),row,previous,gap));
            return;
        }
        a=p;
        previous=gap;
    }
    Pierce[i].record=vec4f(-1,row,previous,0);
}
