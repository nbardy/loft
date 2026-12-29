// Positive launch volume and signed near-bed transfers share a unit of
// 1/4096 cubic metre. Only a closed-domain edge clamps a short push.
struct Push { units:u32,east:u32,south:u32,lift:u32 }
@group(1) @binding(0) var<storage,read_write> Slide:array<atomic<u32>>;
@group(1) @binding(1) var<storage,read_write> Chambers:array<u32>;
@group(1) @binding(2) var<storage,read_write> Quota:array<u32>;
@group(1) @binding(3) var<storage,read> FlightStamp:array<vec4f>;
@group(1) @binding(4) var<storage,read> Shove:array<Push>;
@group(1) @binding(5) var<storage,read_write> Parcels:array<u32>;
fn offer(i:u32,amount:u32){if amount>0u {atomicAdd(&Slide[i],amount);}}
fn bank(i:u32,u:u32,offset:vec2f) {
    let point=vec2f(f32(i%64u),f32((i/64u)%48u));
    let p=clamp(point+offset,vec2f(0.,0.),vec2f(62.999,46.999));
    let g=fract(p);
    let a=u32(round(f32(u)*(1.-g.y)));
    let b=u-a;
    let left=u32(round(f32(a)*(1.-g.x)));
    let upper=u32(round(f32(b)*(1.-g.x)));
    let j=i/3072u*3072u+u32(p.x)+64u*u32(p.y);
    offer(j,left);
    offer(j+1u,a-left);
    offer(j+64u,upper);
    offer(j+65u,b-upper);
}
var<workgroup> sums:array<vec2u,128>;
@compute @workgroup_size(128) fn share(
    @builtin(workgroup_id) group:vec3u,@builtin(local_invocation_index) lane:u32){
    // Use workgroupUniformLoad for the persistent cache flag. No thread
    // can return while another thread is scanning that same time slice.
    if lane==0u {sums[0].x=select(0u,1u,FlightStamp[9].x>.5 && FlightStamp[3].w>4.5);}
    let changed=workgroupUniformLoad(&sums[0]).x;
    if changed==0u {return;}
    let base=3072u*group.x+24u*lane;
    let quantum=max(1u,u32(FlightStamp[45].y));
    var q=vec2u(0u);
    let d=FlightStamp[0].z;
    var local:array<vec2u,24>;
    for(var j=0u;j<24u;j++){
        let i=base+j;
        let p=Shove[i];
        if p.units!=0u {
            let magnitude=1./(16.*f32(p.units));
            let slip=vec2f(bitcast<vec2i>(vec2u(p.east,p.south)))*magnitude;
            let speed=f32(p.lift)*magnitude;
            let area=d*d;
            let cut=f32(p.units)/4096.;
            let moved=u32(round(4096.*cut/(1.+cut/(.395*area))));
            let suspended=saturate(FlightStamp[40].x*smoothstep(.4,8.5,speed));
            let air=u32(round(suspended*f32(moved)));
            let offset=slip*((.33+.017*speed)/d);
            let step_m=offset/max(1.,length(offset)/4.8);
            atomicSub(&Slide[i],moved);
            bank(i,moved-air,step_m);
            // Parallel prefixes for exact volume and the number of
            // samples needed to represent each donor independently.
            q+=vec2u(air,(air+quantum-1u)/quantum);
        }
        local[j]=q;
    }
    sums[lane]=q;
    for(var stride=1u;stride<128u;stride*=2u){
        workgroupBarrier();
        let prev=sums[lane-min(stride,lane)];
        workgroupBarrier();
        if lane>=stride {sums[lane]+=prev;}
    }
    workgroupBarrier();
    let prior=sums[lane]-q;
    for(var j=0u;j<24u;j++){
        let prefix=prior+local[j];
        Chambers[base+j]=prefix.x;
        Parcels[base+j]=prefix.y;
    }
    if lane==0u {Quota[group.x]=sums[127].x;}
}
