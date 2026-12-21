{{PATH}}
struct Node { pos:vec4f, uv:vec4f }
struct SpringTarget { anchor:vec4f, load:vec4f }
@group(1) @binding(0) var<storage,read_write> SpringTargets:array<SpringTarget>;
@group(1) @binding(1) var<storage,read> BurrowSpine:array<BurrowStation>;
@group(1) @binding(2) var<storage,read_write> RimTrace:array<vec4f>;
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
// Measure the unloaded chart. Feeding the solved offset back into this
// point would make scrubbing differ from a continuous run.
fn shelf_lag(q:f32,n:vec3f,t:f32)->f32{return 0.;}
fn follow_tip(q:f32,s:f32,edge:f32,open:f32,axis:vec3f,t:f32)->vec3f{return vec3f(0);}
{{SCORE}}
{{RUGAE}}
fn body_settings()->vec4f{return {{BODY}}();}
fn ring_settings()->vec2f{return {{BANDS}}();}
{{OVALIZE}}
{{ANATOMY}}
{{FITTED}}
@compute @workgroup_size(64) fn tips(@builtin(global_invocation_id) id:vec3u){
    let i=id.x;
    if i>=939u {return;}
    let valve=i/313u;
    let tick=i%313u;
    let dilate=select(1.,2.,leaping());
    let t=dilate*f32(tick)/24.;
    let pose=fitted_pose(tick+1u,t);
    let jaw=pose.jaw;
    if {{MODE}}()==56. {
        for(var j=0u;j<20u;j++){
            let block=20u*valve+j;
            var values=vec4f(0.);
            for(var k=0u;k<4u;k++){values[k]=cleft(TAU*(f32(block*4u+k)/240.),pose);}
            RimTrace[tick*60u+block]=values;
        }
    }
    let a=jaw.z+vec3f(.052,1.91,-1.91)[valve];
    let edge=cleft(a,pose);
    let p=tissue(a,edge,edge,0.,0.,pose).pos.xyz;
    let setup={{FLEX}}();
    let hz=setup.y*vec3f(.78,1.37,1.06)[valve];
    SpringTargets[i]=SpringTarget(vec4f(p,hz*dilate),vec4f(0,-9.81*dilate*dilate,0,setup.z));
}
