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
@group(1) @binding(11) var<storage,read_write> ClodMass:array<atomic<u32>>;
@group(1) @binding(12) var<storage,read> Parcels:array<u32>;
@group(1) @binding(13) var<storage,read> Released:array<u32>;
struct Carriage {
    taken:atomic<u32>, shed:atomic<u32>,
    east:atomic<i32>, south:atomic<i32>, lift:atomic<i32>,
}
@group(1) @binding(14) var<storage,read_write> OnSkin:array<Carriage>;
{{POCKET}}
{{HORN}}

// Keep traction at its measured value. Capture uses the groove on the
// sheltered side of the moving crest, at the grain's own material address.
fn grip_at(latch:vec4f,tick:u32,pitch:f32)->f32 {
    let face=u32(latch.x);
    let i=8720u*tick+face;
    let k=i+1u-select(0u,80u,face%80u==79u);
    let c=mix(mix(SkinTrace[i].w,SkinTrace[k].w,latch.y),
              mix(SkinTrace[i+80u].w,SkinTrace[k+80u].w,latch.y),latch.z);
    let row=f32(face/80u)+latch.z;
    let turn=(f32(face%80u)+latch.y)/80.;
    let chart=9.+min(0.,row-100.)*(4.*201./400.)+max(0.,row-100.)*(.66*3.14159265/8.);
    let relief=mantle_layers(vec2f(49.152*turn,chart));
    let shoulder=4.*c*(1.-c);
    // Catch loose sand behind the same raised edge that darkens the hide.
    // Redirect existing donors only. Never increase their recorded mass.
    var shelter=relief.z;
    if {{SCUTES}}()>0. {
        let scute=scute_profile(vec2f(49.152*turn,chart));
        shelter=saturate(shelter+{{SCUTES}}()*(.39*scute.z-.21*scute.w));
    }
    let pocket=saturate(.62*shoulder+.19*c+shelter*pitch/max(.001,FlightStamp[42].y));
    return pocket;
}

// Only local, disjoint packets can be delayed. A midpoint sample can
// straddle two donors in a saturated tick, so those grains leave freely.
fn on_release(cell:u32,units:u32,p:vec3f,t:f32,v:vec3f){
    let grid=FlightStamp[0];
    let site=floor((p.xz-grid.xy)/grid.z+vec2f(32.,24.));
    let here=vec2u(clamp(site,vec2f(0.),vec2f(63.,47.)));
    let tick=clamp(u32(ceil(t*12.)),cell/3072u,312u);
    let row=tick*3072u+64u*here.y+here.x;
    let charge=vec3i(round(v*(16.*f32(units))));
    atomicAdd(&OnSkin[cell].taken,units);
    atomicAdd(&OnSkin[row].shed,units);
    atomicAdd(&OnSkin[row].east,charge.x);
    atomicAdd(&OnSkin[row].south,charge.z);
    atomicAdd(&OnSkin[row].lift,charge.y);
}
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
// Which (tick, donor, volume) owns slot i? The two searches use the
// same lower-open, upper-closed integer intervals as the mass scan.
fn parcel(i:u32)->vec3u {
    var lo=1u;
    var hi=312u;
    for(var j=0u;j<9u;j++){
        let mid=(lo+hi)/2u;
        if Released[mid]>i {hi=mid;}else{lo=mid+1u;}
    }
    let t=hi;
    let first=Released[t-1u];
    let count=Released[t]-first;
    let rank=i-first;
    let offset=t*3072u;
    if count<Parcels[offset+3071u] {
        // Exhausted spatial budget. Resample this tick alone, keeping
        // the integer charge exact even when donors outnumber slots.
        let charge=Chambers[offset+3071u];
        let extra=charge%count;
        let n=charge/count;
        let share=n+select(0u,1u,rank<extra);
        let at=Issued[t-1u]+rank*n+min(extra,rank)+share/2u;
        return vec3u(depart(at),share);
    }
    lo=offset;
    hi=offset+3071u;
    for(var j=0u;j<12u;j++){
        let mid=(lo+hi)/2u;
        if Parcels[mid]>rank {hi=mid;}else{lo=mid+1u;}
    }
    let start=hi==offset;
    let before=select(Parcels[hi-1u],0u,start);
    let n=Parcels[hi]-before;
    let charge=Chambers[hi]-select(Chambers[hi-1u],0u,start);
    return vec3u(t,hi,charge/n+select(0u,1u,rank-before<charge%n));
}
// Count whole packets to the left. A packet whose midpoint lies in
// this cell may straddle a cell or time boundary. Keep those loose,
// so the separate optical debit can never exceed a cell's own mass.
fn whole_packets(x:u32,units:u32,extra:u32)->u32 {
    let split=extra*(units+1u);
    if x<=split {return x/(units+1u);}
    return extra+(x-split)/max(1u,units);
}
fn bed_normal(p:vec2f,r:f32)->vec3f {
    let x=vec2f(r,0);
    return normalize(vec3f(height_here(p-x)-height_here(p+x),2.*r,
                           height_here(p-x.yx)-height_here(p+x.yx)));
}
// A sphere over the local tangent plane touches at vertical gap r/n.y.
fn contact_height(p:vec2f,r:f32)->f32 {
    if r==0. {return height_here(p);}
    return height_here(p)+r/bed_normal(p,r).y;
}
fn crush(site:vec2f,t:u32,share:u32) {
    // Four cell centres receive the crumbled mass. Round each split
    // once and give the remainder to its neighbour, even at an edge.
    let p=clamp(site-.5,vec2f(0),vec2f(62.999,46.999));
    let a=fract(p);
    let lo=u32(round((1.-a.y)*f32(share)));
    let ll=u32(round((1.-a.x)*f32(lo)));
    let ul=u32(round((1.-a.x)*f32(share-lo)));
    let j=t*3072u+u32(p.x)+64u*u32(p.y);
    atomicAdd(&Slide[j],ll);
    atomicAdd(&Slide[j+1u],lo-ll);
    atomicAdd(&Slide[j+64u],ul);
    atomicAdd(&Slide[j+65u],share-lo-ul);
}
@compute @workgroup_size(128) fn cast_spray(@builtin(global_invocation_id) id:vec3u){
    if FlightStamp[9].x<.5 || FlightStamp[3].w<4.5 {return;}
    let i=id.x;
    Sling[i]=vec4f(0.);
    var units=0u;
    var extra=0u;
    var share=0u;
    var address=vec2u(0u);
    if FlightStamp[45].y>0. {
        if i>=Released[312] {Flights[i]=Ejection();return;}
        let src=parcel(i);
        address=src.xy;
        share=src.z;
    }else{
        let volume=Issued[312];
        units=volume/147456u;
        extra=volume%147456u;
        share=units+select(0u,1u,i<extra);
        if share==0u {Flights[i]=Ejection();return;}
        address=depart(i*units+min(i,extra)+share/2u);
    }
    let cell=address.y;
    var radius=0.;
    let cohesion=FlightStamp[44].y;
    if FlightStamp[3].w>6.5 && cohesion>0. {
        // Weld consecutive packets only within one cell and one tick.
        // All lanes derive the same leader without reading Flights.
        let prior=Issued[address.x-1u];
        let left=select(Chambers[cell-1u],0u,cell%3072u==0u);
        let begin=whole_packets(prior+left,units,extra);
        let first=begin+select(0u,1u,begin*units+min(begin,extra)<prior+left);
        let last=whole_packets(prior+Chambers[cell],units,extra);
        if i>=first && i<last {
            let span=6u+u32(43.*rnd(cell+82731u));
            let leader=first+((i-first)/span)*span;
            let end=min(last,leader+span);
            let bulk=(end-leader)*units+min(end,extra)-min(leader,extra);
            if bulk>=164u && rnd(leader+185739u)<cohesion {
                if i!=leader {Flights[i]=Ejection();return;}
                share=bulk;
                atomicAdd(&ClodMass[cell],share);
                radius=clod_radius(f32(share)/4096.);
            }
        }
    }
    let solid=radius>0.;
    let offset=select(.118,radius,solid);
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
    var xyz=vec3f(origin.x,contact_height(origin,radius)+.085,origin.y);
    let impulse_m=vec3f(bitcast<vec3i>(vec3u(impulse.east,impulse.lift,impulse.south)));
    let base=impulse_m/(16.*max(1.,f32(impulse.units)));
    // Work in the local discharge plane. Neighbouring clods leave
    // in the same curved sheet. Detached fines occupy its torn edge.
    let drift=base.xz/max(.25,length(base.xz));
    let side=vec2f(-drift.y,drift.x);
    let source=origin-.14*base.xz;
    let gust=grain3(vec3f(.29*source,.93*age));
    let whirl=grain3(vec3f(.76*source,2.64*age))-.5;
    let fine=!solid && b.w<separation().x;
    let kind=select(select(4.,5.,fine),9.,solid);
    let spray=select(.12,.39,fine);
    let fan=side*(.46*whirl+spray*(b.x-.5))+drift*(.25*(gust-.5)+.13*(b.y-.5));
    let speed_band=select(.39+.27*a.w,.61+.49*a.w*a.w,fine);
    let gain=FlightStamp[40].y*speed_band*(.64+.72*gust);
    let stream=base.xz+fan*base.y;
    var velocity=vec3f(stream.x,max(.18,base.y*(1.+spray*(b.z-.5))),stream.y)*gain;
    if solid {
        // Shove already carries the normal pressure and signed lateral
        // impulse. A compact plug also drags on the driving plate. Bound
        // the extra tangential impulse by friction times the normal kick.
        let n=bed_normal(origin,radius);
        var v=base;
        if has_face {
            let latch=vec4f(f32((key&16383u)-1u),a.yz,age);
            let plate=12.*(carried_at(latch,address.x,radius)-carried_at(latch,address.x-1u,radius));
            let slip=plate-v;
            let tangent=slip-dot(slip,n)*n;
            let limit=FlightStamp[41].z*max(0.,dot(v,n));
            v+=tangent*min(1.,limit/max(.001,length(tangent)));
        }
        // A pressure-only launch has no driving face. Both use the
        // measured impulse without individual fine-grain cone kicks.
        velocity=v*(FlightStamp[40].y*(.52+.29*gust+.19*a.w));
        velocity.y=max(.18,velocity.y);
    }else if FlightStamp[3].w>6.5 {
        // Break the shared grid-cell impulse into individual launch cones.
        // Scatter before the landing solve so deposits follow the new paths.
        let az=6.2831853*rnd(h+17u);
        let kick=sqrt(rnd(h+18u))*length(velocity)*select(.38,.55,fine);
        velocity+=kick*vec3f(cos(az),.88*rnd(h+19u)-.29,sin(az));
        velocity.y=max(.18,velocity.y);
    }
    let pocket=FlightStamp[42];
    let height=FlightStamp[46].x;
    let carry=height>0. && FlightStamp[3].w>6.5 && FlightStamp[45].y>0. && cohesion==0.;
    var delay=false;
    if has_face && pocket.x>0. && pocket.y>0. {
        let face=(key&16383u)-1u;
        let latch=vec4f(f32(face),a.yz,age);
        var crest=SkinTrace[address.x*8720u+face].w;
        if carry {
            let budget=Released[address.x]-Released[address.x-1u];
            let local=budget>=Parcels[3072u*address.x+3071u];
            crest=select(0.,grip_at(latch,address.x,height),local);
        }
        let select_clod=rnd(h+8u);
        let grip=select(pocket.x,sqrt(pocket.x),solid);
        if select_clod<grip*smoothstep(.036,.61,crest) {
            var prior=carried_at(latch,address.x-1u,offset);
            for(var j=address.x;j<min(312u,address.x+17u);j++) {
                let point=carried_at(latch,j,offset);
                let v=12.*(point-prior);
                let ground=contact_height(point.xz,radius);
                if point.y>=ground+.075 && point.y>prior.y {
                    // A pocket of this depth can retain a clod over a
                    // finite arc against gravity and centrifugal loading.
                    let acceleration=9.81+dot(v,v)/8.6;
                    let retention=clamp(.33+.59*gust+.25*whirl+.16*(rnd(h+9u)-.5),.2,1.);
                    let held=sqrt(2.*pocket.y*crest/acceleration)*retention;
                    let when=min(25.96,f32(j)/12.+held);
                    let p=along_ridge(latch,when,offset);
                    let u=(along_ridge(latch,when+.036,offset)-along_ridge(latch,when-.036,offset))/.072;
                    if p.y>contact_height(p.xz,radius)+.05 && when>age && u.y>0. {
                        Sling[i]=latch;
                        delay=carry;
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
    let wind=select(vec3f(FlightStamp[1].x,0.,FlightStamp[1].y),vec3f(0),solid);
    // Deposit momentum after the same speed limit as the visible grain.
    if delay {on_release(cell,share,xyz,age,velocity);}
    let release=split_age(i,kind,velocity.y);
    // Find the first downward crossing, including flight over the toe.
    // Bracket from the launch, since a wind-bent path can cross a crest.
    var lo=0.;
    var hi=.08;
    for(var m=0u;m<select(20u,96u,solid);m++){
        let p=sand_flight(xyz,velocity,hi,wind,release);
        if p.y<contact_height(p.xz,radius) {break;}
        lo=hi;
        hi=select(min(64.,hi*1.65),hi+.08,solid);
    }
    for(var m=0u;m<11u;m++){
        let mid=.5*(lo+hi);
        let p=sand_flight(xyz,velocity,mid,wind,release);
        if p.y<contact_height(p.xz,radius) {hi=mid;}else{lo=mid;}
    }
    let landing=sand_flight(xyz,velocity,hi,wind,release);
    var point=landing.xz;
    if solid {
        // Fully plastic contact. Stop the normal component and spend a
        // Coulomb impulse on slip. Crushed sand spreads along the
        // residual skid, with a footprint at most one diameter long.
        let n=bed_normal(landing.xz,radius);
        let incident=velocity-vec3f(0,9.81*hi,0);
        let normal=dot(incident,n);
        let tangent=incident-normal*n;
        let mu=max(.72,grid.w);
        let speed=length(tangent);
        let slip=max(0.,speed-mu*max(0.,-normal));
        let run=min(2.*radius,slip*slip/(19.62*mu));
        point+=.5*run*tangent.xz/max(.001,speed)-radius*n.xz;
    }
    let site=(point-grid.xy)/grid.z+vec2f(32.,24.);
    let u=vec2i(floor(site));
    let t=max(address.x,u32(ceil(12.*(hi+age))));
    var dest=313u;
    if t>312u {dest=314u;}
    else if all(u>=vec2i(0)) && all(u<vec2i(64,48)) {
        dest=t;
        if solid {crush(site,t,share);}
        else {atomicAdd(&Slide[t*3072u+u32(64*u.y+u.x)],share);}
    }
    atomicAdd(&Landed[dest],share);
    let volume_m3=f32(share)/4096.;
    let tag=vec4f(f32(address.x),volume_m3*(393216./1360.),kind,f32(dest));
    Flights[i]=Ejection(vec4f(xyz,age),vec4f(velocity,hi),tag);
}
