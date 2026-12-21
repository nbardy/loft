{{NOISE}}
{{DEPOSIT}}
{{SCARP}}
{{RELAX}}
@group(1) @binding(0) var<storage,read_write> SandPatch:array<vec2f>;
@group(1) @binding(1) var<storage,read> FlightStamp:array<vec4f>;
@group(1) @binding(2) var<storage,read> Slide:array<u32>;
var<workgroup> enabled:u32;
@compute @workgroup_size(128) fn settle(@builtin(local_invocation_index) lane:u32) {
    if lane==0u {enabled=select(0u,1u,FlightStamp[9].x>.5 && FlightStamp[3].w>4.5);}
    if workgroupUniformLoad(&enabled)==0u {return;}
    let region=FlightStamp[0];
    let m=1./(4096.*region.z*region.z);
    var baseline:array<f32,24>;
    var prior:array<f32,24>;
    for(var j=0u;j<24u;j++){
        let i=128u*j+lane;
        let p=region.xy+region.z*(vec2f(f32(i%64u),f32(i/64u))-vec2f(31.5,23.5));
        baseline[j]=face_level(p,FlightStamp[39].x,sand_base(p));
        level[i]=baseline[j];
    }
    // Leave the undisturbed lee face in equilibrium. Render the same
    // history when a later exposure is requested before the first.
    let threshold=max(.72,region.w)*region.z;
    for(var t=0u;t<313u;t++){
        for(var j=0u;j<24u;j++){
            let i=128u*j+lane;
            prior[j]=level[i];
            level[i]+=m*f32(bitcast<i32>(Slide[t*3072u+i]));
        }
        relax_grid(lane,t&1u,threshold);
        for(var j=0u;j<24u;j++){
            let i=128u*j+lane;
            SandPatch[t*3072u+i]=vec2f(level[i]-baseline[j],level[i]-prior[j]);
        }
    }
}
