{{MOUNTS}}
{{NOISE}}
{{DEPOSIT}}
{{SCARP}}
@group(1) @binding(3) var<storage,read> FlightStamp:array<vec4f>;
var<workgroup> clearances:array<vec4f,128>;
// Borrow the tip pass's scratch table until its own dispatch. An
// unloaded jaw is the collision shape. The spring is fitted afterwards.
@compute @workgroup_size(128) fn touch(
    @builtin(workgroup_id) group:vec3u,@builtin(local_invocation_index) j:u32) {
    let tick=group.x/49u;
    let k=group.x%49u;
    let y=select(240.+4.*f32(k),320.+2.*f32(k),k>40u);
    let pose=fitted_pose(1u+tick,feel_time(tick));
    var probe=vec4f(1.e5,0.,0.,0.);
    if leaping() && FlightStamp[9].x>.5 && j<120u {
        let p=mantle(f32(j)/120.,y,pose).pos.xyz;
        if p.x> -2. {
            let ground=face_level(p.xz,FlightStamp[39].x,sand_base(p.xz));
            probe=vec4f(p.y-ground,y,p.x,p.z);
        }
    }
    clearances[j]=probe;
    for(var stride=64u;stride>0u;stride/=2u){
        workgroupBarrier();
        if j<stride && clearances[j+stride].x<clearances[j].x {
            clearances[j]=clearances[j+stride];
        }
    }
    if j==0u && leaping() && FlightStamp[9].x>.5 {RimTrace[group.x]=clearances[0];}
}
