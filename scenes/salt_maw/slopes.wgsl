{{PATH}}
{{NOISE}}
struct Node { pos:vec4f, uv:vec4f }
@group(1) @binding(0) var<storage,read_write> RunoffSurface:array<vec4f>;
@group(1) @binding(1) var<storage,read_write> Ends:array<vec4f>;
@group(1) @binding(2) var<storage,read> FlightStamp:array<vec4f>;
@group(1) @binding(3) var<storage,read> BurrowSpine:array<BurrowStation>;
@group(1) @binding(4) var<storage,read> SpringLag:array<SpringSample>;
fn rest_valves()->vec4f {return {{VALVES}}();}
fn form_settings()->vec4f {return {{FORM}}();}
fn stage_settings()->vec4f {return {{STAGE}}();}
fn neck_wear()->f32 {return {{WEAR}}();}
fn features()->vec4f{return {{CHARACTER}}();}
fn contour()->vec4f{return {{CONTOUR}}();}
fn hood_settings()->vec4f{return {{HOOD}}();}
fn structure()->vec4f{return {{STRUCTURE}}();}
fn profiles()->vec4f{return {{PROFILES}}();}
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
@compute @workgroup_size(64) fn survey(@builtin(global_invocation_id) id:vec3u){
    let mobility={{COATING}}();
    let contact=FlightStamp[27].w>0.;
    // A change in the film switch must refresh the full survey, even
    // when there are no slipping packets to carry over the mantle.
    let dry=mobility.x*mobility.z<=0. && !contact && FlightStamp[29].x==0.;
    if FlightStamp[9].x<.5 || FlightStamp[9].y<.5 || (dry && all(FlightStamp[27].xyz<=vec3f(0.))) {return;}
    let i=id.x;
    if i>=890880u {
        if !contact {return;}
        let k=i-890880u;
        let row=k/96u%20u;
        let y=select(f32(row)*5.,404.+4.*(f32(row)-17.),row>=17u);
        let tick=24u+k/1920u;
        let pose=fitted_pose(tick+1u,f32(tick)/24.);
        let node=mantle(f32(k%96u)/96.,y,pose);
        Ends[k]=vec4f(node.pos.xyz,node.uv.y);
        return;
    }
    // A dry hide still pushes the bank. Only the upper twelve rings
    // and the first two seconds of the survey enter that measurement.
    if dry && (i/6144u>48u || i/96u%64u<52u) {return;}
    let tick=24u+i/6144u;
    let t=f32(tick)/24.;
    let pose=fitted_pose(tick+1u,t);
    // 0.8 m is exactly five rows in the uncut chart.
    let node=mantle(f32(i%96u)/96.,85.+5.*f32(i/96u%64u),pose);
    RunoffSurface[i]=vec4f(node.pos.xyz,node.uv.y);
}
