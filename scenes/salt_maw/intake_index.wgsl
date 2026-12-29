// One deterministic list of draining columns per step, in row-major
// order. On a swept cut the high bits hold the exclusive sample limit.
// 128 weight units x 3072 columns x 7680 slots < 2^32, even for a
// fully active bed. Quantization is for quotas only, never volume.
@group(1) @binding(0) var<storage,read_write> IntakeIndex:array<u32>;
@group(1) @binding(1) var<storage,read> FlightStamp:array<vec4f>;
@group(1) @binding(2) var<storage,read> Breach:array<vec4f>;
var<workgroup> live:u32;
var<workgroup> counts:array<vec2u,128>;

fn share_of_cut(j:u32)->u32 {
    let debit=Breach[j+3072u].w-Breach[j].w;
    return select(0u,clamp(u32(32.*max(0.,debit)+.5),1u,128u),debit>0.);
}

@compute @workgroup_size(128) fn sort_donors(
    @builtin(workgroup_id) group:vec3u,@builtin(local_invocation_index) lane:u32) {
    if lane==0u {live=select(0u,1u,FlightStamp[9].x>.5 && FlightStamp[45].x>0.);}
    if workgroupUniformLoad(&live)==0u {return;}
    let base=3072u*group.x;
    let row=3073u*group.x;
    var mask=0u;
    var weight=0u;
    for(var i=0u;i<24u;i++){
        let amount=share_of_cut(base+24u*lane+i);
        if amount>0u {mask|=1u<<i;}
        weight+=amount;
    }
    counts[lane]=vec2u(countOneBits(mask),weight);
    workgroupBarrier();
    var prefix=vec2u(0);
    var total=vec2u(0);
    for(var i=0u;i<128u;i++){
        if i==lane {prefix=total;}
        total+=counts[i];
    }
    if lane==0u {IntakeIndex[row]=total.x;}
    if total.x==0u {return;}
    // Keep spatial coverage even on the thin margins. Spend remaining
    // slots on the deepest cuts, leaving the sensor mass unchanged.
    let core=min(24u,7680u/total.x);
    let budget=7680u-core*total.x;
    while mask!=0u {
        let cell=24u*lane+countTrailingZeros(mask);
        prefix+=vec2u(1u,share_of_cut(base+cell));
        let end=prefix.x*core+budget*prefix.y/total.y;
        IntakeIndex[row+prefix.x]=cell|select(0u,end<<12u,FlightStamp[45].z>.5);
        mask&=mask-1u;
    }
}
