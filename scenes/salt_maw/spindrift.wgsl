//@import "../../stdlib/core/frame_uniform.wgsl" as clock
//@import "shear_pair.wgsl" as warp
// Project the near-field share of the loose release into the same
// volume the sun, reflected light and camera see. The previous 36
// source intervals are enough for a 1.5 s suspension lifetime.
@group(1) @binding(0) var<storage,read_write> Spindrift:array<atomic<u32>>;
@group(1) @binding(1) var<storage,read> AirFrame:array<vec4f>;
@group(1) @binding(2) var<storage,read> Compression:array<vec4f>;
@group(1) @binding(3) var<storage,read> AirIssue:array<vec4f>;
@group(1) @binding(4) var<storage,read> Breach:array<vec4f>;

@compute @workgroup_size(128) fn clear(@builtin(global_invocation_id) id:vec3u){
    atomicStore(&Spindrift[id.x],0u);
}
fn random3(seed:u32)->vec3f {
    var j=vec3u(seed)*vec3u(1664525u,2246822519u,3266489917u)+vec3u(318101u,39173u,997u);
    j=(j^(j>>vec3u(16)))*2246822519u;
    j=(j^(j>>vec3u(13)))*3266489917u;
    return vec3f((j^(j>>vec3u(16)))>>vec3u(8))*(1./16777216.);
}
fn deposit(p:vec3f,area:f32,box:vec4f){
    // The fine volume is x,z,y. Deposit a cross section in square
    // metres. Divide by voxel volume once at gather, even as pitch varies.
    // Both optical paths pull into the folded volume. Place the source
    // in the same coordinates so a newborn spray stays on its emitter.
    let fold=AirFrame[12];
    var q=p;
    if fold.w>0. {q=warp::dust_pull(p,fold);}
    let f=(q.xzy-box.xzy)/box.w+vec3f(79.5,79.5,-.5);
    let cell=vec3i(floor(f));
    if any(cell<vec3i(0)) || any(cell>=vec3i(159,159,127)) {return;}
    let a=fract(f);
    let start=u32(cell.x+160*cell.y+25600*cell.z);
    for(var i=0u;i<8u;i++){
        let off=vec3u(i&1u,(i>>1u)&1u,i>>2u);
        let w=select(1.-a,a,off==vec3u(1));
        let units=u32(round(1048576.*area*w.x*w.y*w.z));
        if units!=0u {atomicAdd(&Spindrift[start+dot(off,vec3u(1,160,25600))],units);}
    }
}

@group(1) @binding(5) var<storage,read> Support:array<vec4f>;

// A packet of moving gas carries the fine grains. Its excess speed
// decays exponentially. Turn the velocity by a fixed angle per metre
// travelled, and integrate the resulting arc, even within one shutter.
// Response time is that of the *carrier*. The silt settles relative
// to this flow, instead of falling like a pebble with the same drag.
fn rolling_plume(velocity:vec2f,turn:f32,tau:f32,time:f32)->vec3f {
    let b=tau*(1.-exp(-time/tau));
    let a=.5*turn*b;
    let c=cos(a);
    let s=sin(a);
    let chord=b*select(s/max(a,1.e-5),1.-a*a/6.,a<.001);
    return vec3f(chord*vec2f(c*velocity.x+s*velocity.y,c*velocity.y-s*velocity.x),b);
}
var<workgroup> sums:array<vec4f,128>;
var<workgroup> current:u32;
@compute @workgroup_size(128) fn entrain(
    @builtin(workgroup_id) group:vec3u,@builtin(local_invocation_index) lane:u32){
    let age=24.*clock::frame.eye.w;
    let box=AirFrame[2];
    if lane==0u {
        let slice=i32(ceil(age))-i32(group.x);
        current=select(0u,u32(max(slice,0)),slice>0 && slice<=144 && box.w>0. && AirFrame[13].z>0.);
    }
    let t=workgroupUniformLoad(&current);
    if t==0u {return;}
    let active_silt=AirFrame[17].y>.5;
    // An unresolved launch can't drive a second process yet. Use the
    // latest completed charge over two fine intervals, including on a seek.
    let base=select(t,t-1u,active_silt)*3072u;
    let step=128u*select((t+1u)/2u,(t-1u)/2u,active_silt);
    var pressure=0.;
    for(var i=lane;i<3072u;i+=128u){pressure+=Compression[base+i].w;}
    // A 12 Hz issue feeds two 24 Hz contact intervals. Split only
    // the projected area, leaving the original debit in Chambers.
    var amount=vec3f(0.);
    if lane<64u {amount=.5*AirIssue[step+lane].xyz;}
    sums[lane]=vec4f(amount,pressure);
    workgroupBarrier();
    for(var stride=64u;stride>0u;stride>>=1u){
        if lane<stride {sums[lane]+=sums[lane+stride];}
        workgroupBarrier();
    }
    let total=sums[0];
    if total.x<=0. || total.w<.01 {return;}
    let normalizer=1./max(60.,total.w);
    let cross_section=select(.34,AirFrame[17].x,active_silt)*total.x*normalizer;
    let mean=total.yz/total.x;
    let wind=AirFrame[7].zw;
    for(var i=lane;i<3072u;i+=128u){
        let contact=Compression[base+i];
        if contact.w<.001 {continue;}
        let p=vec2f(-27.,0.)+.72*(vec2f(f32(i%64u),f32(i/64u))-vec2f(31.5,23.5));
        let slide=Breach[base+i].yz;
        let a=contact.w*cross_section/16.;
        let jitter=random3(257u*i+29u);
        // A patch shares the same large curl for many births. Follow
        // pressure and shear, leaving jitter only at the grain scale.
        let wave=vec2f(dot(p,vec2f(.46,.73)),dot(p,vec2f(-.94,.52)));
        let twist=sin(wave+f32(t)*vec2f(.047,-.069));
        let span_m=3.66+1.18*twist.x+.54*twist.y;
        let heave=Support[base+i].y;
        let speed=length(mean);
        let jet=vec2f(.62*max(0.,mean.y),max(0.,.78*mean.x+.30*heave));
        let carrier=jet*min(1.,speed/max(.05,length(jet)));
        let turn=length(carrier)/span_m;
        let scale=clamp(1.61*span_m/max(.1,speed),.26,.92);
        // A stratified emission time and a fixed donor key keep each
        // parcel continuous across a shutter and an out-of-order seek.
        for(var m=0u;m<16u;m++){
            let seed=(base+i)*16u+m;
            let d=random3(seed);
            let time=(age-f32(t)+(f32(m)+d.z)/16.)/24.;
            if time<=0. || time>=1.5 {continue;}
            let n=random3(13u*seed+13579u);
            let live=smoothstep(0.,.036,time)*(1.-smoothstep(.62,1.5,time));
            if active_silt {
                let spread=.91+.18*n.x;
                let ring=rolling_plume(spread*carrier,turn,scale,time);
                let radial=contact.xy;
                let shear=.67*slide+vec2f(-radial.y,radial.x)*twist.y;
                let blend=ring.z;
                let disp=radial*ring.x+blend*shear+(time-blend)*wind;
                let xz=p+.72*(d.xy-.5)+disp+.83*blend*(n.yz-.5);
                // The same donor landed at the end of the preceding
                // interval. Predict to the actual birth, never from a
                // future pose. Stokes drift of 50 um silica ~0.2 m/s.
                let lead=(1.-(f32(m)+d.z)/16.)/24.;
                let y=contact.z+.23+lead*heave+ring.y-.198*time;
                deposit(vec3f(xz.x,y,xz.y),a*live,box);
                continue;
            }
            let tau=.46+.46*n.z;
            let b=tau*(1.-exp(-time/tau));
            let span=.69+.41*jitter.x+.44*(n.y-.5);
            let up=(.77*max(0.,mean.x)+3.25)*span;
            let outward=(.55*mean.y+3.4)*(.68+.63*n.x);
            let launch=contact.xy*outward+vec2f(1.8,0.)+.81*slide+2.26*(n.yz-.5);
            let xz=p+.72*(d.xy-.5)+b*launch+(time-b)*wind;
            let y=contact.z+.08+.27*(jitter.z-.5)+b*up-9.81*tau*(time-b);
            deposit(vec3f(xz.x,y,xz.y),a*live,box);
        }
    }
}
