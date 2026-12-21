{{PATH}}
struct Node { pos:vec4f, uv:vec4f }
struct Channel { centre:vec4f, direction:vec4f, side:vec4f }
@group(1) @binding(0) var<storage,read_write> Channels:array<Channel>;
@group(1) @binding(1) var<storage,read> FlightStamp:array<vec4f>;
@group(1) @binding(2) var<storage,read> BurrowSpine:array<BurrowStation>;
@group(1) @binding(3) var<storage,read> SpringLag:array<SpringSample>;
fn rest_valves()->vec4f {return {{VALVES}}();}
fn form_settings()->vec4f {return {{FORM}}();}
fn stage_settings()->vec4f {return {{STAGE}}();}
fn neck_wear()->f32 {return {{WEAR}}();}
fn features()->vec4f{return {{CHARACTER}}();}
fn profiles()->vec4f{return {{PROFILES}}();}
fn contour()->vec4f{return {{CONTOUR}}();}
fn hood_settings()->vec4f{return {{HOOD}}();}
fn structure()->vec4f{return {{STRUCTURE}}();}
fn generation()->vec4f{return {{REPLACEMENT}}();}
fn dentition()->vec4f{return {{DENTITION}}();}
fn flex_settings()->vec4f{return {{FLEX}}();}
fn body_settings()->vec4f{return {{BODY}}();}
fn ring_settings()->vec2f{return {{BANDS}}();}
{{SCORE}}
{{LAG}}
{{RUGAE}}
{{FOLLOW}}
{{OVALIZE}}
{{ANATOMY}}
{{FITTED}}
@group(1) @binding(4) var<storage,read> Tension:array<f32>;
{{MEMBRANE}}
{{SETTLE}}
var<workgroup> radius:array<f32,96>;
var<workgroup> valley:array<vec3f,96>;
var<workgroup> needed:u32;
@compute @workgroup_size(96) fn section(@builtin(workgroup_id) group:vec3u,
                                         @builtin(local_invocation_index) i:u32){
    if i==0u {
        needed=select(0u,1u,FlightStamp[9].x>.5 && FlightStamp[19].w>.5 && FlightStamp[9].y>.5 && !diving());
    }
    if workgroupUniformLoad(&needed)==0u {return;}
    let tick=168u+group.x/41u;
    let station=6.-.5*f32(group.x%41u);
    let pose=fitted_pose(tick+1u,f32(tick)/24.);
    let a=pose.jaw.z+TAU*(f32(i)+.5)/96.;
    let edge=cleft(a,pose);
    let s=min(station,edge);
    let tissue_point=rest_on_bank(tissue(a,s,edge,-1.,0.,pose),pose.time);
    let b=approach_frame(pose.arc.x+station,pose.index);
    let delta=tissue_point.pos.xyz-b.p;
    let spoke=vec2f(dot(delta,b.across),dot(delta,b.front));
    let r=length(spoke);
    let weight=exp(-.42*edge);
    // Above a shallow cleft the surface ends. Continue the measured
    // radius of the rolled return rather than opening a gap to infinity.
    radius[i]=r;
    valley[i]=vec3f(spoke/max(.01,r),edge)*weight;
    workgroupBarrier();
    for(var step=16u;step>0u;step>>=1u){
        if i%32u<step {
            radius[i]=min(radius[i],radius[i+step]);
            valley[i]+=valley[i+step];
        }
        workgroupBarrier();
    }
    if i%32u==0u {
        let dir=normalize(valley[i].xy);
        let gap=radius[i];
        let available=max(.04,.94*gap-.42);
        let normal=b.across*dir.x+b.front*dir.y;
        let side=b.front*dir.x-b.across*dir.y;
        Channels[3u*group.x+i/32u]=Channel(vec4f(b.p,gap),vec4f(normal,available),vec4f(side,station));
    }
}
