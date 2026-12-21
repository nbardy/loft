// Each packet carries a disjoint interval of the integer air budget.
// A stratified midpoint picks its time and source from the actual moving
// face. Atomics add only integers. Scheduling cannot change the result.
struct Ejection { start:vec4f, velocity:vec4f, record:vec4f }
struct Push { units:u32,east:u32,south:u32,lift:u32 }
@group(1) @binding(0) var<storage,read_write> Flights:array<Ejection>;
@group(1) @binding(1) var<storage,read_write> Slide:array<atomic<u32>>;
@group(1) @binding(2) var<storage,read_write> Landed:array<atomic<u32>>;
@group(1) @binding(3) var<storage,read> FlightStamp:array<vec4f>;
@group(1) @binding(4) var<storage,read> Shove:array<Push>;
@group(1) @binding(5) var<storage,read> Chambers:array<u32>;
@group(1) @binding(6) var<storage,read> Issued:array<u32>;
@group(1) @binding(7) var<storage,read> SandHistory:array<vec2f>;
@group(1) @binding(8) var<storage,read> Driver:array<u32>;
@group(1) @binding(9) var<storage,read> SkinTrace:array<vec4f>;
@group(1) @binding(10) var<storage,read_write> Sling:array<vec4f>;
{{POCKET}}
{{NOISE}}
{{DEPOSIT}}
{{SCARP}}
{{SAMPLE}}
fn separation()->vec2f{return FlightStamp[18].zw;}
{{DISPERSE}}
{{DRAG}}
fn height_here(p:vec2f)->f32 {
    return face_level(p,FlightStamp[39].x,sand_base(p));
}
fn depart(slot:u32)->vec2u {
    var lo=1u;
    var hi=312u;
    for(var j=0u;j<9u;j++){
        let mid=(lo+hi)/2u;
        if Issued[mid]>slot {hi=mid;}else{lo=mid+1u;}
    }
    let t=hi;
    let target_in_slice=slot-Issued[t-1u];
    lo=t*3072u;
    hi=lo+3071u;
    for(var j=0u;j<12u;j++){
        let mid=(lo+hi)/2u;
        if Chambers[mid]>target_in_slice {hi=mid;}else{lo=mid+1u;}
    }
    return vec2u(t,hi);
}
@compute @workgroup_size(128) fn cast_spray(@builtin(global_invocation_id) id:vec3u){
    if FlightStamp[9].x<.5 || FlightStamp[3].w<4.5 {return;}
    let i=id.x;
    Sling[i]=vec4f(0.);
    let volume=Issued[312];
    let units=volume/147456u;
    let extra=volume%147456u;
    let share=units+select(0u,1u,i<extra);
    if share==0u {Flights[i]=Ejection();return;}
    let address=depart(i*units+min(i,extra)+share/2u);
    let cell=address.y;
    let impulse=Shove[cell];
    let grid=FlightStamp[0];
    let h=hash_u(i+9733u);
    let a=vec4f(rnd(h),rnd(h+1u),rnd(h+2u),rnd(h+3u));
    let b=vec4f(rnd(h+4u),rnd(h+5u),rnd(h+6u),rnd(h+7u));
    let key=Driver[cell];
    let has_face=(key&16383u)!=0u;
    // A uniform draw across an entire tick can predate the first
    // touch. A pressure pulse can eject only after its front arrives.
    let start=select(f32(key>>14u)/262143.,0.,has_face);
    var age=(f32(address.x)-a.x*(1.-start))/12.;
    let origin=grid.xy+grid.z*(vec2f(f32(cell%64u),f32((cell/64u)%48u))+a.yz-vec2f(32.,24.));
    var xyz=vec3f(origin.x,height_here(origin)+.085,origin.y);
    let impulse_m=vec3f(bitcast<vec3i>(vec3u(impulse.east,impulse.lift,impulse.south)));
    let base=impulse_m/(16.*max(1.,f32(impulse.units)));
    // Work in the local discharge plane. Neighbouring clods leave
    // in the same curved sheet. Detached fines occupy its torn edge.
    let drift=base.xz/max(.25,length(base.xz));
    let side=vec2f(-drift.y,drift.x);
    let source=origin-.14*base.xz;
    let gust=grain3(vec3f(.29*source,.93*age));
    let whirl=grain3(vec3f(.76*source,2.64*age))-.5;
    let fine=b.w<separation().x;
    let kind=select(4.,5.,fine);
    let spray=select(.12,.39,fine);
    let fan=side*(.46*whirl+spray*(b.x-.5))+drift*(.25*(gust-.5)+.13*(b.y-.5));
    let speed_band=select(.39+.27*a.w,.61+.49*a.w*a.w,fine);
    let gain=FlightStamp[40].y*speed_band*(.64+.72*gust);
    let stream=base.xz+fan*base.y;
    var velocity=vec3f(stream.x,max(.18,base.y*(1.+spray*(b.z-.5))),stream.y)*gain;
    if FlightStamp[3].w>6.5 {
        // Break the shared grid-cell impulse into individual launch cones.
        // Scatter before the landing solve so deposits follow the new paths.
        let az=6.2831853*rnd(h+17u);
        let kick=sqrt(rnd(h+18u))*length(velocity)*select(.38,.55,fine);
        velocity+=kick*vec3f(cos(az),.88*rnd(h+19u)-.29,sin(az));
        velocity.y=max(.18,velocity.y);
    }
    let pocket=FlightStamp[42];
    if has_face && pocket.x>0. && pocket.y>0. {
        let face=(key&16383u)-1u;
        let crest=SkinTrace[address.x*8720u+face].w;
        let select_clod=rnd(h+8u);
        if select_clod<pocket.x*smoothstep(.036,.61,crest) {
            let latch=vec4f(f32(face),a.yz,age);
            var prior=carried_at(latch,address.x-1u);
            for(var j=address.x;j<min(312u,address.x+17u);j++) {
                let point=carried_at(latch,j);
                let v=12.*(point-prior);
                let ground=height_here(point.xz);
                if point.y>=ground+.075 && point.y>prior.y {
                    // A pocket of this depth can retain a clod over a
                    // finite arc against gravity and centrifugal loading.
                    let acceleration=9.81+dot(v,v)/8.6;
                    let retention=clamp(.33+.59*gust+.25*whirl+.16*(rnd(h+9u)-.5),.2,1.);
                    let held=sqrt(2.*pocket.y*crest/acceleration)*retention;
                    let when=min(25.96,f32(j)/12.+held);
                    let p=along_ridge(latch,when);
                    let u=(along_ridge(latch,when+.036)-along_ridge(latch,when-.036))/.072;
                    if p.y>height_here(p.xz)+.05 && when>age && u.y>0. {
                        Sling[i]=latch;
                        xyz=p;
                        age=when;
                        let bite=clamp(.42+.24*crest+.23*FlightStamp[41].z,0.,.96);
                        velocity=bite*u+(1.-bite)*velocity;
                    }
                    break;
                }
                prior=point;
            }
        }
    }
    // Dissipate high-speed outliers from the fast moving lip in the
    // compacted sheet. The specific kinetic head approaches one shaft
    // diameter for clods, 1.3 diameters for liberated fines. Apply
    // before computing both drag release and the final landing cell.
    let head=select(17.2,22.36,fine);
    let ratio=dot(velocity,velocity)/(19.62*head);
    velocity*=inverseSqrt(sqrt(1.+ratio*ratio));
    let wind=vec3f(FlightStamp[1].x,0.,FlightStamp[1].y);
    let release=split_age(i,kind,velocity.y);
    // Find the first downward crossing, including flight over the toe.
    // Bracket from the launch, since a wind-bent path can cross a crest.
    var lo=0.;
    var hi=.08;
    for(var m=0u;m<20u;m++){
        let p=sand_flight(xyz,velocity,hi,wind,release);
        if p.y<height_here(p.xz) {break;}
        lo=hi;
        hi=min(64.,hi*1.65);
    }
    for(var m=0u;m<11u;m++){
        let mid=.5*(lo+hi);
        let p=sand_flight(xyz,velocity,mid,wind,release);
        if p.y<height_here(p.xz) {hi=mid;}else{lo=mid;}
    }
    let landing=sand_flight(xyz,velocity,hi,wind,release);
    let u=vec2i(floor((landing.xz-grid.xy)/grid.z+vec2f(32.,24.)));
    let t=max(address.x,u32(ceil(12.*(hi+age))));
    var dest=313u;
    if t>312u {dest=314u;}
    else if all(u>=vec2i(0)) && all(u<vec2i(64,48)) {
        dest=t;
        let j=t*3072u+u32(64*u.y+u.x);
        atomicAdd(&Slide[j],share);
    }
    atomicAdd(&Landed[dest],share);
    let volume_m3=f32(share)/4096.;
    let tag=vec4f(f32(address.x),volume_m3*(393216./1360.),kind,f32(dest));
    Flights[i]=Ejection(vec4f(xyz,age),vec4f(velocity,hi),tag);
}
