// Load the same field as the beauty pass. Only the phase varies per thread.
// Query animal() directly so the saddle and marching escorts cannot register.
var<private> stridePhase:f32;
fn controls()->vec4f {return vec4f(stridePhase,0.,{{SHAPE}}().zw);}
fn strideSettings()->vec3f {return {{GAIT}}();}
fn processionSettings()->vec3f {return {{PROCESSION}}();}
fn expressionSettings()->vec3f {return {{EXPRESSION}}();}
fn wristJoin(a:f32,b:f32,m:f32)->f32 {return {{JOINT}}(a,b,m,.33,.14,.009,.51,4.);}
fn bevel(d:f32,plane:f32)->f32 {return {{PLANE}}(d,plane,.063,1.,.1);}
{{PLEATS}}
{{FACE}}
{{NOISE_SRC}}
{{DERMIS}}
{{BODY}}

struct ProbeNode { pos_w:vec4f, vel_r:vec4f }
@group(1) @binding(0) var<storage,read> RagdollNodes:array<ProbeNode>;
@group(1) @binding(1) var<storage,read_write> Clearance:array<vec4f>;

@compute @workgroup_size(64) fn measure(@builtin(global_invocation_id) i:vec3u) {
    let row=i.x;
    if row>=257u*121u {return;}
    stridePhase=f32(row%257u)/256.;
    let offset=vec3f(f32(row/257u)*.025,0.,{{RANK}}());
    var best=vec4f(100.,100.,-1.,-1.);
    // The feet touch churned ground even in a miss. Omit those nodes and
    // the sword tip. A negative field at a centre is stronger evidence
    // than a radius test on an approximate distance field. Keep both.
    for(var iNode=0u;iNode<11u;iNode++){
        if iNode==8u || iNode==10u {continue;}
        let node=RagdollNodes[iNode];
        let d=animal(localPoint(offset+node.pos_w.xyz)).x;
        let gap=d-node.vel_r.w;
        if gap<best.x {best.x=gap;best.z=f32(iNode);}
        if d<best.y {best.y=d;best.w=f32(iNode);}
    }
    Clearance[row]=best;
}
