//@import "round_info.wgsl" as bank
struct Reaction { nose:vec4f, back:vec4f, bore:vec4f, geometry:vec4f }
@group(1) @binding(0) var<storage,read_write> ForcedGrid:array<vec2u>;
@group(1) @binding(1) var<storage,read> FlightStamp:array<vec4f>;
@group(1) @binding(2) var<storage,read> BoreLog:array<Reaction>;
@group(1) @binding(3) var<storage,read> Shaft:array<vec4f>;
var<workgroup> cumulative:array<f32,128>;
// One workgroup per time slice. Each centre owns one cut and one landing,
// six cells out on the same side. Neither set overlaps the other. Integer
// endpoint differences make both the space and time sums telescope.
@compute @workgroup_size(128) fn throw_sides(
    @builtin(workgroup_id) id:vec3u,@builtin(local_invocation_index) lane:u32) {
    let t=id.x;
    let scene=FlightStamp[3].w;
    let region=FlightStamp[0];
    let x=11u+lane%11u;
    let z=19u+lane/11u;
    let p=region.xy+region.z*(vec2f(f32(x),f32(z))-vec2f(31.5,23.5));
    let d=(p-vec2f(-31.5,1.1))/7.5;
    let w=max(0.,1.-dot(d,d));
    // Bias the paired rim transfer to the sectors where the advancing
    // lands are clearing sand. The same prefix sum preserves volume.
    let n=abs(round(FlightStamp[36].z));
    let turn=atan2(d.y,d.x+1.e-5)-Shaft[t].x;
    let rake=1.+.84*Shaft[t].w*cos(n*turn);
    cumulative[lane]=select(0.,w*w*rake,lane<121u);
    workgroupBarrier();
    for(var k=1u;k<128u;k*=2u){
        let a=cumulative[lane-min(k,lane)];
        workgroupBarrier();
        if lane>=k {cumulative[lane]+=a;}
        workgroupBarrier();
    }
    if lane>=121u || t==0u || !bank::update_bank() || scene<=2.5 || scene>=4.5 || FlightStamp[33].w>=.5 {return;}
    let total=round(65536.*BoreLog[t].bore.z)-round(65536.*BoreLog[t-1u].bore.z);
    let lower=select(0.,cumulative[max(1u,lane)-1u],lane>0u);
    let range=vec2f(lower,cumulative[lane])/max(1.e-6,cumulative[127]);
    let quantised=vec2i(round(total*range));
    let units=bitcast<u32>(quantised.y-quantised.x);
    let source=t*3072u+64u*z+x;
    let dest=select(source-384u,source+384u,p.y>1.1);
    ForcedGrid[source].y-=units;
    ForcedGrid[dest].y+=units;
}
