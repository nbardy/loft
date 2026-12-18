// ---- recorder: 20 radial ring sums per tick, in a fixed order, for the strip -----------------
// History row (tick-1)&1023, 32 words: 0 tick, 1 live count, 2 alignment, 3 pilot fire, 4 glow sum, 12..31 rings.
@group(1) @binding(0) var<storage,read> RVessel:array<u32>;
@group(1) @binding(1) var<storage,read> RFlies:array<f32>;
@group(1) @binding(2) var<storage,read_write> History:array<u32>;
var<workgroup> parts:array<f32,2688>; // 128 lanes x 21
@compute @workgroup_size(128)
fn record(@builtin(local_invocation_index) lane:u32) {
    for(var k=0u;k<21u;k++) {parts[lane*21u+k]=0.;}
    for(var s=lane*24u;s<lane*24u+24u;s++) {
        let b=s*36u;
        if bitcast<u32>(RFlies[b+8u])==0u || RFlies[b+7u]>0. {continue;}
        let ring=min(19u,u32(length(vec2f(RFlies[b],RFlies[b+1u]))/.0225));
        parts[lane*21u+ring]+=RFlies[b+3u];
        parts[lane*21u+20u]+=RFlies[b+3u];
    }
    workgroupBarrier();
    if lane<21u {
        var sum=0.;
        for(var l=0u;l<128u;l++) {sum+=parts[l*21u+lane];}
        let tick=RVessel[4];
        let row=((tick-1u)&1023u)*32u;
        if lane==20u {
            History[row]=tick;
            History[row+1u]=RVessel[1];
            History[row+2u]=RVessel[6];
            History[row+3u]=RVessel[33];
            History[row+4u]=bitcast<u32>(sum);
        }else{
            History[row+12u+lane]=bitcast<u32>(sum);
        }
    }
}
