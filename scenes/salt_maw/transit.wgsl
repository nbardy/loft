{{PATH}}
{{NOISE}}
fn plume()->vec4f {return {{PLUME}}();}
fn outer_cloud()->vec4f {return {{OUTER}}(frame.eye.w);}
{{GRID}}
struct Mote { p:vec4f, d:vec4f }
fn arc_settings()->vec4f{return burrow_drive(0u).curve;}
fn rest_valves()->vec4f{return {{VALVES}}();}
fn stage_settings()->vec4f{return {{STAGE}}();}
{{SCORE}}
@group(1) @binding(0) var<storage,read_write> DustDensity:array<atomic<u32>>;
@group(1) @binding(1) var<storage,read_write> AirGrains:array<Mote>;
@group(1) @binding(2) var<storage,read> SandHistory:array<vec2f>;
@group(1) @binding(3) var<storage,read> BurrowSpine:array<BurrowStation>;
@group(1) @binding(4) var<storage,read> SandPatch:array<vec2f>;
@group(1) @binding(5) var<storage,read> Flights:array<Ejection>;
@group(1) @binding(6) var<storage,read> Sources:array<vec4f>;
@group(1) @binding(7) var<storage,read> Pressure:array<u32>;
fn patch_domain()->vec4f {return {{DOMAIN}}();}
fn bed_mix()->f32 {return {{MIXING}}();}
fn climate()->vec4f {return {{WEATHER}}();}
{{SAMPLE}}
{{PATCH}}
{{DEPOSIT}}
{{TERRAIN}}
fn separation()->vec2f{return {{SEPARATION}}();}
{{DISPERSE}}
{{DRAG}}
struct Ejection { start:vec4f, velocity:vec4f, record:vec4f }
fn inward(u:f32,a:f32,r:vec4f,h:vec4f,throat:BurrowFrame,t:f32)->vec3f {
    // Let the sheet slide across the bank before detaching. The angular
    // contraction gathers neighbouring paths into six irregular channels.
    let angle=a+.14*sin(3.*a+1.2*t)+.064*sin(7.*a-.79*t);
    let tension={{FEEDING}}().z;
    let shift=.148*sin(6.*angle+.32*sin(2.*angle)-1.1*t)+.076*sin(3.*angle+.53*t);
    let phi=a+tension*smoothstep(.02,.56,u)*shift;
    let d=vec2f(cos(phi),sin(phi));
    let reach=mix(8.1+5.8*h.z,4.+1.9*h.z,smoothstep(0.,.61,u));
    let xz=BITE+d*reach;
    let crawl=vec3f(xz.x,bed(xz,t)+.053+.27*r.y,xz.y);
    let lift=saturate((u-.14-.092*h.z)/(.86-.092*h.z));
    let start=vec3f(BITE.x+6.41*d.x,1.47+1.67*h.w,BITE.y+5.96*d.y);
    let end=throat.p+(throat.front*d.x+throat.across*d.y)*(1.4+2.*h.x);
    let upper=mix(start,end,lift);
    let drawn=mix(mix(crawl,start,lift),upper,lift);
    let old_xz=BITE+vec2f(cos(a),sin(a))*(8.3+5.6*h.z);
    let src=vec3f(old_xz.x,bed(old_xz,t),old_xz.y);
    let sink=vec3f(BITE.x+3.1*d.x,1.8+2.8*h.w,BITE.y+4.8*d.y);
    let spray=mix(mix(src,sink,u),mix(sink,end,u),u);
    let p=mix(spray,drawn,tension);
    return p+vec3f(0,.5*sin(u*3.14159)*(r.z-.5),0);
}
fn throat_end(t:f32,phi:f32,r:f32)->vec3f {
    let q=clamp(t*24.,0.,312.);
    let tick=min(311u,u32(q));
    let a=burrow_pose(burrow_drive(tick+1u).curve.x-3.,tick+1u);
    let b=burrow_pose(burrow_drive(tick+2u).curve.x-3.,tick+2u);
    let d=r*vec2f(cos(phi),sin(phi));
    return mix(a.p+a.front*d.x+a.across*d.y,b.p+b.front*d.x+b.across*d.y,q-f32(tick));
}
fn rill(source:vec4f,t:f32,r:vec4f,h:vec4f)->vec3f {
    let u=saturate((t-source.z)/source.w);
    let delta=source.xy-BITE;
    let distance_m=length(delta);
    let a=atan2(delta.y,delta.x+.00001);
    // Choose the channel at release. Reclassifying a moving particle by
    // its current angle made it teleport when the guiding flow turned.
    let base=-2.76+.124*sin(source.z*3.14)+.106*cos(source.z*1.86);
    let lane=base+2.0943951*round((a-base)/2.0943951);
    let guide=lane+.13*sin(4.7*source.z+lane)+.06*sin(16.1*source.z+.31*lane);
    let body=smoothstep(.015,.54,u);
    let tension={{FEEDING}}().z;
    let spiral={{CURRENT}}().y;
    let phi=mix(a,guide,body*tension)+body*(spiral*(u+.5)+.19*(h.z-.5));
    let d=vec2f(cos(phi),sin(phi));
    let reach=min(distance_m,3.81+.62*sin(lane)+1.08*(h.y-.5));
    let rad=mix(distance_m,reach,body);
    let walk=BITE+rad*d;
    let v=saturate((u-.12-.132*r.y)/(.88-.132*r.y));
    let end=throat_end(t,phi,1.15+1.1*h.x);
    let at=bed(walk,t)+.033+.12*r.z;
    let curl=.38*sin(3.1415927*v)*(h.w-.5);
    let xz=mix(walk,end.xz,v*v*(.71+.29*v))+curl*vec2f(-d.y,d.x);
    let y=mix(at,end.y,v*(.36+.64*v))+.54*sin(v*3.14159)*(r.x-.5);
    return vec3f(xz.x,y,xz.y);
}
// This is an instantaneous optical field. It never writes into the bed.
fn add_cloud(cell:u32,units:u32){atomicAdd(&DustDensity[cell],units);}
{{MASS}}
fn suspend(p:vec3f,mass:f32,layer:u32){
    if {{CLOUDS}}().x<=0. {return;}
    let flag=2u*CLOUD_CELLS+layer;
    if atomicLoad(&DustDensity[flag])==0u {atomicStore(&DustDensity[flag],1u);}
    deposit_cloud(p,mass,layer);
}
fn jaw_pressure()->f32 {return {{CONTACT}}();}
{{NEIGHBOURS}}
{{HOPS}}
@compute @workgroup_size(128) fn transit(@builtin(global_invocation_id) id:vec3u){
    let i=id.x;
    AirGrains[i]=Mote(vec4f(0),vec4f(0));
    let st=stage_settings();
    let t=event_time();
    if st.x==0. || st.y==0. || t<1. || t>spray_end() {return;}
    if i>=147456u {saltation(i,t);return;}
    var mass=780./49152.;
    let k=hash_u(i);
    let r=vec4f(rnd(k),rnd(k+1u),rnd(k+2u),rnd(k+3u));
    let h=vec4f(rnd(k+4u),rnd(k+5u),rnd(k+6u),rnd(k+7u));
    var p=vec3f(0);
    var q=vec3f(0);
    var scale=.016+.041*h.x*h.x;
    var pale=.51+.57*h.w;
    if i<98304u || diving() {
        let f=Flights[i];
        mass=f.record.y*(1360./393216.);
        let age=t-f.start.w;
        if age<0. || age>f.velocity.w {return;}
        let wind=vec3f(climate().x,0,climate().y);
        let release=split_age(i,f.record.z,f.velocity.y);
        p=sand_flight(f.start.xyz,f.velocity.xyz,age,wind,release);
        let previous=max(0.,age-{{CURRENT}}().z);
        q=sand_flight(f.start.xyz,f.velocity.xyz,previous,wind,release);
        if p.y<bed(p.xz,t) {return;}
        scale*=select(.78,1.18,f.record.y>1.);
        pale*=.74+.42*r.y;
    }else if {{CURRENT}}().x>.5 {
        let source=Sources[i-98304u];
        let u=(t-source.z)/source.w;
        if u<0. || u>1. {return;}
        p=rill(source,t,r,h);
        q=rill(source,max(source.z,t-{{CURRENT}}().z),r,h);
        scale*=1.15-.57*u;
        pale*=.79+.56*r.y;
    }else{
        if t<7.03 || t>10.9 {return;}
        let bundle=rnd(i/83u)*6.2831853;
        let a=bundle+.087*(r.x-.5);
        let d=vec2f(cos(a),sin(a));
        // A contracting stream begins on the bank. Its endpoint moves
        // with the jaw so that it actually crosses the near rim in depth.
        let quantile=(f32((i*5999u)%49152u)+.5)/49152.;
        let start=7.03+2.68*(.5-sin(asin(1.-2.*quantile)/3.));
        let u=(t-start)/(.67+.5*r.w);
        if u<0. || u>1. {return;}
        let ar=arc_settings();
        let throat=burrow_frame(ar.x-3.);
        p=inward(u,a,r,h,throat,t);
        q=inward(max(0.,u-{{CURRENT}}().z/(.67+.5*r.w)),a,r,h,throat,t-{{CURRENT}}().z);
        scale*=1.31-.67*u;
        pale*=.91+.23*d.x;
    }
    // An extreme throw can still be falling while the other vent draws
    // in sand. Assign by origin, never by the current exposure time.
    suspend(p,mass,select(0u,1u,i>=98304u));
    AirGrains[i]=Mote(vec4f(p,scale),vec4f(p-q,pale));
}
