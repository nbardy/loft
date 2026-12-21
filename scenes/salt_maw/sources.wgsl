{{NOISE}}
{{DEPOSIT}}
@group(1) @binding(0) var<storage,read_write> Sources:array<vec4f>;
@group(1) @binding(1) var<storage,read> FlightStamp:array<vec4f>;
var<workgroup> blocks:array<f32,128>;
var<workgroup> needed:u32;

fn cell_position(i:u32)->vec2f {
    let region={{DOMAIN}}();
    return region.xy+region.z*(vec2f(f32(i%64u),f32(i/64u))-vec2f(31.5,23.5));
}
fn boundary(value:f32)->u32 {
    return min(49152u,u32(floor(49152.*value/blocks[127]+.5)));
}

@compute @workgroup_size(128) fn debit(@builtin(local_invocation_index) lane:u32) {
    if lane==0u {needed=select(0u,1u,FlightStamp[9].x>.5 && FlightStamp[9].y>.5);}
    if workgroupUniformLoad(&needed)==0u {return;}
    var partial:array<f32,24>;
    var w=0.;
    for(var j=0u;j<24u;j++){
        w+=sand_weights(cell_position(lane*24u+j),{{WEATHER}}()).w;
        partial[j]=w;
    }
    blocks[lane]=w;
    for(var span=1u;span<128u;span*=2u){
        workgroupBarrier();
        var carry=0.;
        if lane>=span {carry=blocks[lane-span];}
        workgroupBarrier();
        blocks[lane]+=carry;
    }
    workgroupBarrier();
    var prefix=0.;
    if lane>0u {prefix=blocks[lane-1u];}
    var low=boundary(prefix);
    for(var j=0u;j<24u;j++){
        // Adjacent blocks must round the same floating-point value at
        // their shared boundary. Never add the final partial twice.
        let next=select(min(blocks[lane],prefix+partial[j]),blocks[lane],j==23u);
        let high=boundary(next);
        let centre=cell_position(lane*24u+j);
        for(var i=low;i<high;i++){
            let seed=hash_u(i+7524u);
            let p=centre+.998*{{DOMAIN}}().z*(vec2f(rnd(seed),rnd(seed+1u))-.5);
            let q=(f32((i*30377u)%49152u)+.5)/49152.;
            let begin=7.03+2.68*(.5-sin(asin(1.-2.*q)/3.));
            let transit=.59+min(.32,.027*length(p-BITE))+.224*rnd(seed+2u);
            Sources[i]=vec4f(p,begin,transit);
        }
        low=high;
    }
}
