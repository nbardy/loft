{{PATH}}
{{NOISE}}
{{SAMPLE}}
{{DEPOSIT}}
struct Node { pos:vec4f, uv:vec4f }
struct Ejection { start:vec4f, velocity:vec4f, record:vec4f }
@group(1) @binding(0) var<storage,read_write> Flights:array<Ejection>;
@group(1) @binding(1) var<storage,read_write> LandingGrid:array<atomic<u32>>;
@group(1) @binding(2) var<storage,read> FlightStamp:array<vec4f>;
@group(1) @binding(3) var<storage,read> BurrowSpine:array<BurrowStation>;
@group(1) @binding(4) var<storage,read> SandHistory:array<vec2f>;
fn rest_valves()->vec4f {return {{VALVES}}();}
fn form_settings()->vec4f {return {{FORM}}();}
fn stage_settings()->vec4f {return {{STAGE}}();}
fn neck_wear()->f32 {return {{WEAR}}();}
fn features()->vec4f{return {{CHARACTER}}();}
fn contour()->vec4f{return {{CONTOUR}}();}
fn hood_settings()->vec4f{return {{HOOD}}();}
fn structure()->vec4f{return {{STRUCTURE}}();}
fn profiles()->vec4f{return {{PROFILES}}();}
fn generation()->vec4f{return {{REPLACEMENT}}();}
fn dentition()->vec4f{return {{DENTITION}}();}
{{SCORE}}
@group(1) @binding(5) var<storage,read> SpringLag:array<SpringSample>;
@group(1) @binding(6) var<storage,read> Runnels:array<u32>;
fn flex_settings()->vec4f{return {{FLEX}}();}
{{LAG}}
{{RUGAE}}
{{FOLLOW}}
fn body_settings()->vec4f{return {{BODY}}();}
fn ring_settings()->vec2f{return {{BANDS}}();}
{{OVALIZE}}
{{ANATOMY}}

fn forecast(xz:vec2f,t:f32)->f32 {
    return sand_base(xz)+sand_profile(0u,length(xz),t).x+sand_profile(1u,length(xz-BITE),t).x;
}
fn separation()->vec2f{return {{SEPARATION}}();}
{{DISPERSE}}
{{DRAG}}
fn gap_at(p:vec3f,v:vec3f,wind:vec3f,t:f32,age:f32,release:vec2f)->f32 {
    let x=sand_flight(p,v,age,wind,release);
    return x.y-forecast(x.xz,t+age);
}
fn impact(p:vec3f,v:vec3f,wind:vec3f,t:f32,release:vec2f)->f32 {
    var lo=0.;
    var hi=.125;
    for(var i=0;i<95;i++){
        if gap_at(p,v,wind,t,hi,release)<=0. {break;}
        lo=hi;
        hi+=.125;
    }
    for(var i=0;i<13;i++){
        let age=.5*(lo+hi);
        if gap_at(p,v,wind,t,age,release)>0. {lo=age;}else{hi=age;}
    }
    return .5*(lo+hi);
}
fn give(cell:vec2i,tick:u32,m:u32){
    // Keep exports in a separate ledger past the last tick. Clamping
    // cells to the nearest edge would build a spurious wall at the border.
    if any(cell<vec2i(0)) || any(cell>=vec2i(64,48)) {
        atomicAdd(&LandingGrid[961536u+tick],m);
    }else{
        atomicAdd(&LandingGrid[3072u*tick+u32(cell.y*64+cell.x)],m);
    }
}
fn distribute(xz:vec2f,sec:f32,units:u32){
    let domain={{DOMAIN}}();
    let q=(xz-domain.xy)/domain.z+vec2f(31.5,23.5);
    let cell=vec2i(floor(q));
    let f=vec2u(round(16.*fract(q)));
    let tick=u32(clamp(ceil(sec*24.),1.,312.));
    give(cell,tick,units*(16u-f.x)*(16u-f.y));
    give(cell+vec2i(1,0),tick,units*f.x*(16u-f.y));
    give(cell+vec2i(0,1),tick,units*(16u-f.x)*f.y);
    give(cell+1,tick,units*f.x*f.y);
}

struct Launch { p:vec3f, v:vec3f, time:f32, kind:f32 }
{{BALLISTIC}}
{{FAN}}
fn from_vent(i:u32,start:f32,kind:f32)->Launch {
    let k=hash_u(i+191u);
    let group=i/79u;
    let a=TAU*rnd(group+207u)+.11*(rnd(k)-.5);
    let d=vec2f(cos(a),sin(a));
    let plume=sector(a);
    let r=5.9+3.12*rnd(k+1u);
    let speed=(2.83+7.3*(.25*rnd(k+2u)+.75*rnd(416u+group)))*{{WEATHER}}().z;
    let launch_y={{FLIGHT}}().z*(4.5+3.8*rnd(k+4u)+10.7*plume+1.8*(rnd(group+89u)-.5));
    let origin=vec3f(r*d.x,forecast(r*d,start)+.015,r*d.y);
    return Launch(origin,vec3f(d.x*speed,launch_y,d.y*speed),start,kind);
}
fn arc_at(t:f32)->vec4f {return {{ARC}}(t);}
fn coating()->vec4f {return {{COATING}}();}
{{RUNOFF}}
{{SEED}}
{{RIDE}}
fn from_skin(i:u32,start:f32)->Launch {
    let k=hash_u(i+91411u);
    let group=thread_id(i);
    let load={{FLIGHT}}();
    let split=.47+1.27*rnd(group+3497u)+.378*rnd(k+4u);
    let nominal=1.931-.034*attachment(i,start)+load.y*split+.11*rnd(k+3u);
    var tick=u32(ceil(24.*max(start,nominal)));
    var pin=ride_pin(i,start,tick);
    for(var j=0;j<12;j++){
        let t=f32(tick)/24.;
        if pin.p.y>=forecast(pin.p.xz,t)+.18 {
            let previous=ride_pin(i,start,tick-1u);
            let next=ride_pin(i,start,tick+1u);
            let speed=12.*(next.p-previous.p);
            let retained=load.w*(.68+.51*rnd(group+759u));
            let kick=(1.-retained)*max(0.,dot(speed,pin.n))+.49+1.53*rnd(group+382u);
            let v=retained*speed+kick*pin.n;
            return Launch(pin.p,vec3f(v.x,clamp(v.y,-15.,18.),v.z),t,6.);
        }
        tick+=3u;
        pin=ride_pin(i,start,tick);
    }
    // A station that never emerged returns to the loose vent class.
    return from_vent(i,start,2.);
}
fn from_mantle(i:u32,start:f32)->Launch {
    let k=hash_u(i+670u);
    let group=i/131u;
    let turn=rnd(group+516u)+.009*(rnd(k)-.5);
    let s=-19.+26.9*(.84*rnd(group+991u)+.16*rnd(k+1u));
    let y=(s+55.)*6.25;
    let ride={{FLIGHT}}();
    let nominal=1.92-.039*s+ride.y*(.37+1.48*rnd(group+81u))+.13*rnd(k+2u);
    let tick=u32(ceil(24.*max(nominal,start)));
    let pose=pose_at(tick);
    // Evaluate the same point in the uncut material chart at three
    // shutter times. Holding world height fixed would strip the surface
    // velocity from these grains as the neck lengthens.
    let pin=mantle(turn,y,pose);
    let p=pin.pos.xyz;
    if p.y<forecast(p.xz,pose.time)+.17 {return from_vent(i,start,2.);}
    let last=mantle(turn,y,pose_at(tick-1u));
    let next=mantle(turn,y,pose_at(tick+1u));
    let velocity=12.*(next.pos.xyz-last.pos.xyz);
    let axis=burrow_pose(pose.arc.x+pin.uv.y,pose.index);
    let n=normalize(p-axis.p);
    let offset=.08+.25*rnd(k+6u);
    let retained=ride.w*(.77+.32*rnd(k+4u));
    let push=(1.-retained)*max(0.,dot(velocity,n))+.77+1.83*rnd(group+73u);
    let fling=retained*velocity+push*n;
    let v=vec3f(fling.x,clamp(fling.y,-14.,17.),fling.z);
    return Launch(p+n*offset,v,pose.time,1.);
}
fn impact_skin(a:f32,s:f32,tick:u32)->vec3f {
    let pose=pose_at(tick);
    let edge=cleft(a,pose);
    return tissue(a,min(s,edge),edge,1.,0.,pose).pos.xyz;
}
fn from_impact(i:u32,t:f32)->Launch {
    let k=hash_u(i+9171u);
    let clump=i/83u;
    let a=TAU*rnd(clump+882u)+.087*(rnd(k)-.5);
    let tick=u32(round(24.*t));
    let route={{DIVE}}();
    let pose=pose_at(tick);
    let s=route.y-pose.arc.x;
    // Differentiate the same material station. Moving the sample with
    // the crossing would miss the downward speed of the passing skin.
    let p=impact_skin(a,s,tick);
    let v=12.*(impact_skin(a,s,tick+1u)-impact_skin(a,s,tick-1u));
    let contact=p.xz-BITE;
    let axis=contact*inverseSqrt(max(.001,dot(contact,contact)));
    let crosswind=vec2f(-axis.y,axis.x);
    let radius=max(length(contact),2.2)+.34+1.26*rnd(k+1u);
    let pos=BITE+axis*radius;
    let down=clamp(-v.y,3.,16.);
    let plume=.5+.5*sin(5.*a+1.1*sin(7.*a)+.66*cos(2.*a));
    let kick=route.w*(.76+.26*rnd(clump+624u)+.17*rnd(k+2u));
    let push=kick*(.65+.41*rnd(clump+148u))*(2.31+.49*down)*{{WEATHER}}().z;
    let scatter=.41*v.xz+push*(axis+crosswind*(.27*rnd(k+3u)-.135));
    let up=clamp(kick*(2.+down*(.25+.81*plume)),3.4,17.34);
    return Launch(vec3f(pos.x,forecast(pos,t)+.036,pos.y),vec3f(scatter.x,up,scatter.y),t,3.);
}
@compute @workgroup_size(64) fn eject(@builtin(global_invocation_id) id:vec3u){
    if FlightStamp[9].x<.5 {return;}
    let i=id.x;
    let impact_slot=i>=98304u;
    if FlightStamp[9].y<.5 || (impact_slot && !diving()) {Flights[i]=Ejection();return;}
    let little=i>=49152u;
    let mass=select(select(7u,1u,little),4u,impact_slot);
    // 5999 and 49152 are coprime. Stratification removes visible and
    // measurable jumps of mass when a whole angular cluster launches.
    let front={{SHEET}}();
    let rank=select((i*5999u)%49152u,sheet_rank(i),!little && front.x>0.);
    let u=(f32(rank)+.5)/49152.;
    let q=.5-sin(asin(1.-2.*u)/3.);
    let depart=select(1.+1.28*q,6.72+1.36*q,impact_slot);
    let wind={{WEATHER}}().xy;
    let drift=vec3f(wind.x,0,wind.y);
    var packet:Launch;
    if impact_slot {packet=from_impact(i,depart);}
    else if little && rnd(i+7342u)<{{FLIGHT}}().x {
        let chosen=(i*19801u+11481u)%49152u;
        if chosen<u32(round(coating().x*49152.)) {packet=from_skin(i,depart);}
        else {packet=from_mantle(i,depart);}
    }
    else if !little && rnd(i+255103u)<front.x {packet=from_sheet(i,depart,q,front);}
    else {packet=from_vent(i,depart,0.);}
    let release=split_age(i,packet.kind,packet.v.y);
    let hit=impact(packet.p,packet.v,drift,packet.time,release);
    let end=sand_flight(packet.p,packet.v,hit,drift,release);
    let error=end.y-forecast(end.xz,packet.time+hit);
    distribute(end.xz,packet.time+hit,mass);
    Flights[i]=Ejection(vec4f(packet.p,packet.time),vec4f(packet.v,hit),
        vec4f(depart,f32(mass),packet.kind,error));
}
