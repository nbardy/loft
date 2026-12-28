// Compact draining columns in row-major order. One deterministic list per
// step buys more strands per active column at the same draw count.
@group(1) @binding(0) var<storage,read_write> IntakeIndex:array<u32>;
@group(1) @binding(1) var<storage,read> FlightStamp:array<vec4f>;
@group(1) @binding(2) var<storage,read> Breach:array<vec4f>;
var<workgroup> live:u32;
var<workgroup> counts:array<u32,128>;

@compute @workgroup_size(128) fn sort_donors(
    @builtin(workgroup_id) group:vec3u,@builtin(local_invocation_index) lane:u32) {
    if lane==0u {live=select(0u,1u,FlightStamp[9].x>.5 && FlightStamp[45].x>0.);}
    if workgroupUniformLoad(&live)==0u {return;}
    let base=3072u*group.x;
    let row=3073u*group.x;
    var mask=0u;
    for(var i=0u;i<24u;i++){
        let j=base+24u*lane+i;
        if Breach[j+3072u].w>Breach[j].w {mask|=1u<<i;}
    }
    counts[lane]=countOneBits(mask);
    workgroupBarrier();
    var cursor=0u;
    for(var i=0u;i<lane;i++){cursor+=counts[i];}
    if lane==127u {IntakeIndex[row]=cursor+counts[lane];}
    while mask!=0u {
        let bit=countTrailingZeros(mask);
        IntakeIndex[row+1u+cursor]=24u*lane+bit;
        mask&=mask-1u;
        cursor+=1u;
    }
}
