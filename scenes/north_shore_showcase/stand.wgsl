{{CANOPY}}
{{SITE}}
@group(1) @binding(0) var<storage,read_write> Roots:array<vec4f>;
var<workgroup> position:array<vec2f,96>;
@compute @workgroup_size(96) fn place_stems(@builtin(local_invocation_index) i:u32) {
    if Roots[0].w>0 {return;}
    let root=stand_seed(i);
    position[i]=root.xz;
    workgroupBarrier();
    // Fixed-count Strauss process conditioned on four foreground stems and a
    // stratified starting stand. A local proposal changes only incident pairs.
    // Same-colour cells are farther apart than the 1.95 m interaction radius.
    let colour=(i%12u)%2u+2u*((i/12u)%2u);
    for(var sweep=0u;sweep<8u;sweep++){for(var phase=0u;phase<4u;phase++){
        var next=position[i];
        if i>=4u && phase==colour {
            let k=137u*i+53u*sweep+761u;
            let proposal=root.xz+(vec2f(rnd(k),rnd(k+1u))-0.5)*0.66;
            var change=0;
            for(var j=0u;j<96u;j++){if j!=i {
                let old=position[i]-position[j];let trial=proposal-position[j];
                change+=i32(dot(trial,trial)<3.8025)-i32(dot(old,old)<3.8025);
            }}
            if rnd(k+2u)<pow(0.18,f32(max(0,change))){next=proposal;}
        }
        workgroupBarrier();
        position[i]=next;
        workgroupBarrier();
    }}
    let p=position[i];Roots[i]=vec4f(p.x,terrain(p)-0.10,p.y,root.w);
}
