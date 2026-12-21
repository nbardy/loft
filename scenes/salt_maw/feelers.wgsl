{{MOUNTS}}
{{NOISE}}
{{DEPOSIT}}
{{SCARP}}
@group(1) @binding(3) var<storage,read> FlightStamp:array<vec4f>;
var<workgroup> clearances:array<vec4f,128>;

// On an undeformed sample of each section, tabulate its support in
// every potential down direction. This includes tilted ribs, wear,
// shoulder, taper and the asymmetric cross section of this individual.
fn cast_section(k:u32,lane:u32) {
    let q=f32(k)+.5;
    let pose=fitted_pose(129u,0.);
    let a=TAU*f32(lane)/128.;
    let p=tissue(a,q-64.,cleft(a,pose),1.,0.,pose);
    clearances[lane]=p.pos;
    workgroupBarrier();
    let direction= -vec2f(cos(a),sin(a));
    var radius=0.;
    for(var i=0u;i<128u;i++){
        radius=max(radius,dot(direction,clearances[i].yz));
    }
    // A separate region of the receipt survives until the drive pass.
    RimTrace[6272u+64u*lane+k]=vec4f(radius,q,direction);
}
var<workgroup> measuring:u32;
// Borrow the tip pass's scratch table until its own dispatch. An
// unloaded jaw is the collision shape. The spring is fitted afterwards.
@compute @workgroup_size(128) fn touch(
    @builtin(workgroup_id) group:vec3u,@builtin(local_invocation_index) j:u32) {
    if j==0u {measuring=select(0u,1u,leaping() && FlightStamp[9].x>.5);}
    if workgroupUniformLoad(&measuring)==0u {return;}
    if group.x>=6272u {cast_section(group.x-6272u,j);return;}
    let tick=group.x/49u;
    let k=group.x%49u;
    let y=select(240.+4.*f32(k),320.+2.*f32(k),k>40u);
    let pose=fitted_pose(1u+tick,feel_time(tick));
    var probe=vec4f(1.e5,0.,0.,0.);
    if j<120u {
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
    if j==0u {RimTrace[group.x]=clearances[0];}
}
