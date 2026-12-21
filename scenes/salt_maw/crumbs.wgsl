struct Ejection { start:vec4f, velocity:vec4f, record:vec4f }
@group(1) @binding(0) var<storage,read_write> Flakes:array<Ejection>;
@group(1) @binding(1) var<storage,read_write> CrumbGrid:array<atomic<i32>>;
@group(1) @binding(2) var<storage,read> Harvest:array<vec4f>;
@group(1) @binding(3) var<storage,read> BurrowSpine:array<BurrowStation>;
@group(1) @binding(4) var<storage,read> SpringLag:array<SpringSample>;
@group(1) @binding(5) var<storage,read> Tension:array<f32>;
@group(1) @binding(6) var<storage,read> SandPatch:array<vec2f>;
@group(1) @binding(7) var<storage,read> SandHistory:array<vec2f>;
{{TONGUE}}
fn patch_domain()->vec4f {return {{DOMAIN}}();}
fn bed_mix()->f32 {return {{MIXING}}();}
{{SAMPLE}}
{{PATCH}}
{{DEPOSIT}}
{{TERRAIN}}
{{TRANSFER}}
{{PLANT}}
{{DRAG}}
fn release_time(f:f32,r:f32,scale:f32)->f32 {
    var lo=0.;
    var hi=1.;
    for(var j=0;j<18;j++){
        let u=.5*(hi+lo);
        let survival=u*(1.+.5*f*(1.-u*u));
        if survival>r {hi=u;}else{lo=u;}
    }
    return -3.*scale*log(.5*(lo+hi));
}
fn at_skin(j:vec2u,tick:u32)->vec3f {
    let t=f32(tick)/24.;
    let pose=fitted_pose(tick+1u,t);
    let pt=mantle(f32(j.x)/240.,f32(j.y),pose);
    return plant(rest_on_bank(pt,t),t).pos.xyz;
}
fn origin_at(uv:vec2f,tick:u32)->vec3f {
    let xy=vec2u(floor(uv));
    let d=fract(uv);
    let upper=d.x+d.y>1.;
    let shift=select(vec2u(0),vec2u(1),upper);
    let u=select(d,1.-d,upper);
    let a=at_skin(xy+shift,tick);
    let b=at_skin(xy+vec2u(1u-shift.x,shift.y),tick);
    let c=at_skin(xy+vec2u(shift.x,1u-shift.y),tick);
    return a+u.x*(b-a)+u.y*(c-a);
}
fn contact_time(p:vec3f,v:vec3f,t:f32,wind:vec3f,tau:f32)->f32 {
    if p.y<=bed(p.xz,t) {return 0.;}
    let relax=vec2f(0,tau);
    let span=13.-t;
    var lo=0.;
    var hi=0.;
    for(var k=0;k<96;k++){
        hi=min(span,hi+.0625);
        let q=sand_flight(p,v,hi,wind,relax);
        if q.y<=bed(q.xz,t+hi){break;}
        if hi>=span {return -1.;}
        lo=hi;
    }
    for(var j=0;j<16;j++){
        let mid=.5*(lo+hi);
        let a=sand_flight(p,v,mid,wind,relax);
        if a.y>bed(a.xz,t+mid){lo=mid;}else{hi=mid;}
    }
    return .5*(lo+hi);
}
@compute @workgroup_size(64) fn fall(@builtin(global_invocation_id) id:vec3u) {
    if Harvest[30720].x<.5 {return;}
    let i=id.x;
    let address=i/4u;
    let receipt=Harvest[address];
    let rank=i%4u;
    let units=(u32(receipt.y)+3u-rank)/4u;
    Flakes[i]=Ejection(vec4f(0),vec4f(0),vec4f(0));
    if units==0u {return;}
    atomicSub(&CrumbGrid[u32(receipt.x)],i32(units));
    let k=hash_u(71193u+i);
    let knot=f32(u32(receipt.x)/3072u)/24.+.25;
    let r=(f32(rank)+rnd(k))/4.;
    let t=knot+release_time(receipt.z,r,{{LAYER}}().z);
    let tau=.232+.891*rnd(k+3u);
    var flight=Ejection(vec4f(0,0,0,t),vec4f(0),vec4f(receipt.x,f32(units),tau,-3));
    let origin=vec2f(f32(address%240u),320.+f32(address/240u));
    let uv=origin+.94*(vec2f(rnd(k+1u),rnd(k+2u))-.5);
    let chart=vec2f(240.*fract(uv.x/240.),uv.y);
    if t>=13. {
        // The ring has stopped. Use its final position even for grains
        // with a residence time longer than the camera performance.
        flight.start=vec4f(origin_at(chart,312u),t);
        Flakes[i]=flight;
        return;
    }
    let tick=u32(t*24.);
    let a=origin_at(chart,tick);
    let b=origin_at(chart,tick+1u);
    let p=mix(a,b,fract(t*24.));
    let v=(b-a)*24.;
    let weather={{WEATHER}}();
    let wind=vec3f(weather.x,0,weather.y);
    let age=contact_time(p,v,t,wind,tau);
    flight.start=vec4f(p,t);
    flight.velocity=vec4f(v,age);
    flight.record.w=-2.;
    if age>=0. {
        let destination=sand_flight(p,v,age,wind,vec2f(0,tau));
        let cell=return_cell(destination.xz,patch_domain());
        flight.record.w=-1.;
        if cell>=0 {
            let row=u32(cell)+3072u*min(312u,u32(ceil((t+age)*24.)));
            atomicAdd(&CrumbGrid[row],i32(units));
            flight.record.w=f32(row);
        }
    }
    Flakes[i]=flight;
}
