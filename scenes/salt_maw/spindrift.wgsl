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
// Transfer the angular release to the Cartesian contact patch. Use
// identical B-spline weights both ways. Eight bins cover 45 degrees,
// so a dry side cannot send its unused charge to the opposite flank.
var<workgroup> occupancy:array<atomic<u32>,64>;
var<workgroup> bearing:array<atomic<u32>,64>;
var<workgroup> dose:array<vec3f,64>;
fn location(i:u32)->vec2f {
    return vec2f(-27.,0.)+.72*(vec2f(f32(i%64u),f32(i/64u))-vec2f(31.5,23.5));
}
fn azimuth(p:vec2f)->f32 {
    return 63.5+10.18591636*atan2(p.y,p.x-AirFrame[8].x+1.e-6);
}
fn footprint(angle:f32,j:u32,w:f32)->f32 {
    let s=.5*abs(angle-f32(j));
    let t=2.-s;
    let basis=select(t*t*t/12.,1./3.+s*s*(.25*s-.5),s<1.);
    return 8192.*w*basis;
}
@group(1) @binding(6) var<storage,read> SkinTrace:array<vec4f>;
// The 80 advancing contact points each cover at most 4x4 sites.
// Scatter that small disk once per crown sample rather than searching
// all eighty spokes at every site. Positive float bits sort as u32.
var<workgroup> impact:array<atomic<u32>,3072>;
struct Crown { point:vec3f, v:vec3f }
fn rim_motion(lane:u32,k:u32)->Crown {
    let j=104u*80u+lane;
    let a=SkinTrace[((k-1u)/2u)*8720u+j].xyz;
    let b=SkinTrace[((k+1u)/2u)*8720u+j].xyz;
    let tip=mix(a,b,select(1.,.5,k%2u!=0u));
    return Crown(tip,12.*(b-a));
}
fn press_lip(lane:u32,k:u32){
    let pose=rim_motion(lane,k);
    let tip=pose.point;
    let velocity=pose.v;
    let q=(tip.xz+vec2f(27.,0.))/.72+vec2f(31.5,23.5);
    let cell=vec2i(floor(q))-1;
    for(var s=0;s<16;s++){
        let ij=cell+vec2i(s%4,s/4);
        if any(ij<vec2i(0)) || any(ij>=vec2i(64,48)) {continue;}
        let i=u32(ij.x+64*ij.y);
        let site=location(i);
        let d=vec3f(site.x,Compression[3072u*k+i].z,site.y)-tip;
        let r2=dot(d,d);
        if r2>=1.44*1.44 {continue;}
        let closing=dot(velocity,d)*inverseSqrt(max(.36*.36,r2));
        let v=closing*(1.-r2/(1.44*1.44));
        // Retain the winning spoke in the low seven mantissa bits.
        // This resolves ties independently of workgroup scheduling.
        if v>0. {atomicMax(&impact[i],(bitcast<u32>(v)&0xffffff80u)|lane);}
    }
}
fn vent(index:u32,i:u32,available:f32)->vec3f {
    // Direct ram and the broad pressure field can describe the
    // same contact. Use the stronger estimate, never add both.
    let speed=bitcast<f32>(atomicLoad(&impact[i])&0xffffff80u);
    let pressure=max(Support[index].z,.5*speed*speed);
    // Mobilise the fraction of 2.35 m of loose surface held up
    // by this pressure. Higher loads then compete for each sector.
    let weight=available*saturate(pressure/(9.81*2.35));
    let gain=clamp(pressure/(9.81*AirFrame[17].z),1.,64.);
    return vec3f(weight,gain,speed);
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
    let angular=AirFrame[17].z>0.;
    // Row 408, the crown of the roll. All sites refer to the
    // same completed 24 Hz record as the overburden below.
    if angular {
        for(var i=lane;i<3072u;i+=128u){atomicStore(&impact[i],0u);}
    }
    workgroupBarrier();
    if angular && t>1u && lane<80u {press_lip(lane,t-1u);}
    if lane<64u {
        atomicStore(&occupancy[lane],0u);
        atomicStore(&bearing[lane],0u);
    }
    workgroupBarrier();
    var pressure=0.;
    for(var i=lane;i<3072u;i+=128u){
        let w=Compression[base+i].w;
        pressure+=w;
        if angular && w>0. {
            let source=vent(base+i,i,w);
            if source.x<=0. {continue;}
            let angle=azimuth(location(i));
            // Bounded by 3072 * 8192 * 64 / 3 plus rounding.
            for(var j=u32(angle)-3u;j<=u32(angle)+4u;j++){
                let b=footprint(angle,j,source.x);
                atomicAdd(&occupancy[j&63u],u32(round(b)));
                atomicAdd(&bearing[j&63u],u32(round(b*source.y)));
            }
        }
    }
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
    if angular && lane<64u {
        // Smooth saturation retains the small-load slope of the
        // original 60-cell response. 7680 = (60/64) * 8192.
        let x=min(2.,f32(atomicLoad(&occupancy[lane]))/7680.);
        let mobilized=x*(1.-.25*x);
        dose[lane]=amount*mobilized/max(1.,f32(atomicLoad(&bearing[lane])));
    }
    workgroupBarrier();
    let total=sums[0];
    if total.x<=0. || (!angular && total.w<.01) {return;}
    let normalizer=1./max(60.,total.w);
    let cross_section=select(.34,AirFrame[17].x,active_silt)*total.x*normalizer;
    let velocity=total.yz/total.x;
    let wind=AirFrame[7].zw;
    for(var i=lane;i<3072u;i+=128u){
        let contact=Compression[base+i];
        if contact.w<=0. || (!angular && contact.w<.001) {continue;}
        let p=location(i);
        var slide=Breach[base+i].yz;
        var a=contact.w*cross_section/16.;
        var mean=velocity;
        let heave=Support[base+i].y;
        var radial=contact.xy;
        var edge=vec3f(0.);
        var fraction=0.;
        if angular {
            // Surface change is an exposure signal, not the ballistic
            // speed of a particle. Never extrapolate a moving cut.
            var rise=0.;
            if base>=6144u {rise=max(0.,contact.z-Compression[base+i-3072u].z);}
            // A moving edge also clears grains on a falling bank.
            // Integrate the closing speed over one cell crossing.
            let source=vent(base+i,i,contact.w);
            if source.x<=0. {continue;}
            let hit=source.z;
            let escape=1.-exp(-24.*(rise+Support[base+i].w)/.198-hit/(24.*.72));
            if escape<=0. {continue;}
            let angle=azimuth(p);
            var moments=vec3f(0.);
            for(var j=u32(angle)-3u;j<=u32(angle)+4u;j++){
                moments+=round(footprint(angle,j,source.x)*source.y)*dose[j&63u];
            }
            if moments.x<=0. {continue;}
            a=AirFrame[17].x*moments.x*escape/16.;
            mean=moments.yz/moments.x;
            // The stored flux velocities live on positive cell faces.
            var back=vec2f(0.);
            if i%64u!=0u {back.x=Breach[base+i-1u].y;}
            if i>=64u {back.y=Breach[base+i-64u].z;}
            slide=.5*(slide+back);
            if dot(radial,radial)<1.e-8 {radial=p-vec2f(AirFrame[8].x,0.);}
            radial=normalize(radial);
            if hit>0. {
                let pose=rim_motion(atomicLoad(&impact[i])&127u,t-1u);
                // Inelastic transfer at the local contact. Match the
                // closing normal speed and limit tangential entrainment
                // by dry friction. Additional wind acts after separation.
                let delta=vec3f(p.x,contact.z,p.y)-pose.point;
                let normal=normalize(delta);
                let closing=max(0.,dot(normal,pose.v));
                let slip=pose.v-closing*normal;
                let transfer=closing*normal+slip*min(1.,.62*closing/max(.001,length(slip)));
                edge=vec3f(transfer.xz,max(0.,transfer.y));
                let ram=.5*hit*hit;
                fraction=ram/max(1.e-6,ram+Support[base+i].z);
            }
        }
        let tangent=vec2f(-radial.y,radial.x);
        let jitter=random3(257u*i+29u);
        // A patch shares the same large curl for many births. Follow
        // pressure and shear, leaving jitter only at the grain scale.
        let wave=vec2f(dot(p,vec2f(.46,.73)),dot(p,vec2f(-.94,.52)));
        let twist=sin(wave+f32(t)*vec2f(.047,-.069));
        let span_m=3.66+1.18*twist.x+.54*twist.y;
        let speed=length(mean);
        let jet=vec2f(.62*max(0.,mean.y),max(0.,.78*mean.x+.30*heave));
        let carrier=jet*min(1.,speed/max(.05,length(jet)));
        let turn=length(carrier)/span_m;
        let scale=clamp(1.61*span_m/max(.1,speed),.26,.92);
        // Under a rising loose layer some gas escapes along the steep
        // pressure drop across the nearest shear band. Keep the nozzle
        // tied to this completed interval, never to the current pose.
        var nozzle=vec3f(0.);
        if angular && AirFrame[17].w>0. && fraction<1. {
            let k=base+i;
            let left=k-select(0u,1u,i%64u>0u);
            let right=k+select(0u,1u,i%64u<63u);
            let north=k-select(0u,64u,i>=64u);
            let south=k+select(0u,64u,i<3008u);
            let drop=.5*vec2f(Support[left].z-Support[right].z,Support[north].z-Support[south].z);
            let head=length(drop);
            let outflow=slide+drop*sqrt(2./max(.001,head));
            let opening=smoothstep(.18,2.8,head+.5*dot(slide,slide));
            nozzle=vec3f(outflow/max(.42,length(outflow)),AirFrame[17].w*opening*(1.-fraction));
        }
        // A stratified emission time and a fixed donor key keep each
        // parcel continuous across a shutter and an out-of-order seek.
        for(var m=0u;m<16u;m++){
            let seed=(base+i)*16u+m;
            let d=random3(seed);
            let time=(age-f32(t)+(f32(m)+d.z)/16.)/24.;
            if time<=0. || time>=1.5 {continue;}
            let n=random3(13u*seed+13579u);
            let live=smoothstep(0.,select(.036,.008,angular),time)*(1.-smoothstep(.62,1.5,time));
            if angular {
                // Slide bends the jet but cannot create launch energy.
                // Only the excess over the prevailing wind rolls up.
                let spread=.91+.18*n.x;
                let lateral=radial*(max(0.,mean.y)*spread)+.67*slide
                    +.18*speed*(tangent*twist.y+n.yz-.5);
                let raw=vec3f(lateral,max(0.,mean.x)*spread);
                let launch=raw*min(1.,speed/max(1.e-6,length(raw)));
                var v=mix(launch,edge,fraction);
                var offset=.72*(d.xy-.5);
                var lifetime=scale;
                // Redirect alternate time strata into a short, narrow
                // jet. Keep each stratum's area and emission time, and
                // cap its speed at that of the original carrier.
                if nozzle.z>0. && (m&1u)==1u {
                    let direction=normalize(vec3f(.54*nozzle.xy+.14*(n.yz-.5),1.));
                    let plume=direction*(length(v)*(.79+.18*n.x));
                    v=mix(v,plume,nozzle.z);
                    offset=mix(offset,.27*nozzle.xy+.14*(d.xy-.5),nozzle.z);
                    lifetime=mix(scale,min(scale,.17+.11*jitter.x),nozzle.z);
                }
                let u=v.xy-wind;
                // A strong headwind must not turn a shallow jet
                // back into the bed. Bound the half angle of its
                // chord by .805 sin(elevation) <= elevation.
                let roll=vec2f(dot(u,radial),v.z);
                let rate=min(1./span_m,1.61/(max(1.e-6,length(roll))*lifetime));
                let arc=rolling_plume(roll,v.z*rate,lifetime,time);
                let disp=radial*arc.x+tangent*(dot(u,tangent)*arc.z)+time*wind;
                // Motion from the last contact to the stratified release
                // is part of the trajectory. Omitting it places a fast
                // impulse inside the jaw by up to a whole tick of travel.
                let lead=(1.-(f32(m)+d.z)/16.)/24.;
                let carried=edge*(fraction*lead);
                let xz=p+offset+disp+carried.xy;
                let y=contact.z+.23+arc.y-.198*time+carried.z;
                deposit(vec3f(xz.x,y,xz.y),a*live,box);
                continue;
            }
            if active_silt {
                let spread=.91+.18*n.x;
                let ring=rolling_plume(spread*carrier,turn,scale,time);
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
