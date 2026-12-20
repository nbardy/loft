{{PATH}}
{{NOISE}}
{{GRID}}
struct Mote { p:vec4f, d:vec4f }
fn arc_settings()->vec4f{return {{ARC}}(frame.eye.w);}
fn rest_valves()->vec4f{return {{VALVES}}();}
fn stage_settings()->vec4f{return {{STAGE}}();}
{{SCORE}}
@group(1) @binding(0) var<storage,read_write> DustDensity:array<atomic<u32>>;
@group(1) @binding(1) var<storage,read_write> AirGrains:array<Mote>;
@group(1) @binding(2) var<storage,read> SandHistory:array<vec2f>;
@group(1) @binding(3) var<storage,read> BurrowSpine:array<BurrowStation>;
@group(1) @binding(4) var<storage,read> SandPatch:array<vec2f>;
@group(1) @binding(5) var<storage,read> Flights:array<Ejection>;
fn patch_domain()->vec4f {return {{DOMAIN}}();}
fn bed_mix()->f32 {return {{MIXING}}();}
fn climate()->vec4f {return {{WEATHER}}();}
{{SAMPLE}}
{{PATCH}}
{{DEPOSIT}}
{{TERRAIN}}
struct Ejection { start:vec4f, velocity:vec4f, record:vec4f }
// This is an instantaneous optical field. It never writes into the bed.
fn deposit_cloud(p:vec3f,mass:f32){
    let pos=p-ORIGIN-.5;
    let base=vec3i(floor(pos));
    let f=fract(pos);
    for(var j=0u;j<8u;j++){
        let offset=vec3i(i32(j&1u),i32((j>>1u)&1u),i32(j>>2u));
        let cell=base+offset;
        if !voxel_in(cell) {continue;}
        let weight=select(1.-f,f,offset==vec3i(1));
        let units=u32(round(1048576.*mass*weight.x*weight.y*weight.z));
        atomicAdd(&DustDensity[voxel_id(cell)],units);
    }
}
@compute @workgroup_size(128) fn transit(@builtin(global_invocation_id) id:vec3u){
    let i=id.x;
    AirGrains[i]=Mote(vec4f(0),vec4f(0));
    let st=stage_settings();
    let t=event_time();
    if st.x==0. || st.y==0. || t<1. || t>10.91 {return;}
    var mass=780./49152.;
    let k=hash_u(i);
    let r=vec4f(rnd(k),rnd(k+1u),rnd(k+2u),rnd(k+3u));
    let h=vec4f(rnd(k+4u),rnd(k+5u),rnd(k+6u),rnd(k+7u));
    var p=vec3f(0);
    var q=vec3f(0);
    var scale=.016+.041*h.x*h.x;
    var pale=.51+.57*h.w;
    if i<98304u {
        let f=Flights[i];
        mass=f.record.y*(1360./393216.);
        let age=t-f.start.w;
        if age<0. || age>f.velocity.w {return;}
        let wind=vec3f(climate().x,0,climate().y);
        p=ballistic_grain(f.start.xyz,f.velocity.xyz,age)+wind*wind_time(age);
        q=ballistic_grain(f.start.xyz,f.velocity.xyz,age-.014)+wind*wind_time(age-.014);
        if p.y<bed(p.xz,t) {return;}
        scale*=select(.78,1.18,f.record.y>1.);
        pale*=.74+.42*r.y;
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
        let end=throat.p+(throat.front*d.x+throat.across*d.y)*(1.4+2.*h.x);
        let xz=BITE+d*(8.3+5.6*h.z);
        let src=vec3f(xz.x,bed(xz,t),xz.y);
        let sink=vec3f(BITE.x+3.1*d.x,1.8+2.8*h.w,BITE.y+4.8*d.y);
        p=mix(mix(src,sink,u),mix(sink,end,u),u);
        p.y+=.5*sin(u*3.14159)*(r.z-.5);
        q=p-.027*mix(sink-src,end-sink,u);
        scale*=1.31-.67*u;
        pale*=.91+.23*d.x;
    }
    if {{CLOUDS}}().x>0. {deposit_cloud(p,mass);}
    AirGrains[i]=Mote(vec4f(p,scale),vec4f(p-q,pale));
}
