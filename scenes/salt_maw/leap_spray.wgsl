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
    let age=(f32(address.x)-a.x)/12.;
    let origin=grid.xy+grid.z*(vec2f(f32(cell%64u),f32((cell/64u)%48u))+a.yz-vec2f(32.,24.));
    let xyz=vec3f(origin.x,height_here(origin)+.085,origin.y);
    let impulse_m=vec3f(bitcast<vec3i>(vec3u(impulse.east,impulse.lift,impulse.south)));
    let base=impulse_m/(16.*max(1.,f32(impulse.units)));
    let gust=grain3(vec3f(.29*origin,.93*age));
    let whirl=grain3(vec3f(.76*origin,2.64*age))-.5;
    let fan=vec2f(b.x-.5+whirl,b.y-.5+gust-.5);
    // Give the fastest fraction of a clod a high trajectory. The
    // broad base stays heavy and falls through the upper torn sheet.
    let gain=FlightStamp[40].y*min(1.32,(.26+.89*a.w*a.w)*(.68+.77*gust));
    let velocity=vec3f(base.x+.38*fan.x*base.y,max(.18,base.y*(.87+.28*b.z)),
                       base.z+.49*fan.y*base.y)*gain;
    let kind=select(4.,5.,b.w<separation().x);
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
