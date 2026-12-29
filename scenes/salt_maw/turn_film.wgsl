// Read one sample of the coarse mass chart and return the dose at
// the same point of the 240-sided rendered sleeve. The four neighbours
// make the seam periodic. Exposure and lens never affect the receipt.
@group(1) @binding(0) var<storage,read_write> FilmState:array<vec4f>;
@group(1) @binding(1) var<storage,read> FlightStamp:array<vec4f>;
@group(1) @binding(2) var<storage,read> Brush:array<vec2u>;
@group(1) @binding(3) var<storage,read> SkinTrace:array<vec4f>;
@group(1) @binding(4) var<storage,read> Compression:array<vec4f>;

// Follow one material point through the measured top of the cover.
// The 12 Hz chart and 24 Hz bed share every other instant.
fn rim_trace(i:u32,k:u32)->vec3f {
    let j=i+8720u*(k/2u);
    let p=SkinTrace[j].xyz;
    if k%2u==0u {return p;}
    return .5*(p+SkinTrace[j+8720u].xyz);
}
fn contact(i:u32,k:u32)->f32 {
    let p=rim_trace(i,k);
    let q=(p.xz+vec2f(27.,0.))/.72+vec2f(31.5,23.5);
    if any(q<vec2f(0.)) || any(q>=vec2f(63,47)) {return 0.;}
    let j=3072u*k+u32(q.x)+64u*u32(q.y);
    let u=fract(q);
    let near=mix(Compression[j].z,Compression[j+1u].z,u.x);
    let far=mix(Compression[j+64u].z,Compression[j+65u].z,u.x);
    return smoothstep(-.36,.36,mix(near,far,u.y)-p.y);
}
fn retained(i:u32,t:f32)->f32 {
    // Slip distance grows with the square of time. A triangular
    // distribution of runout distances up to two cells gives a
    // quadratic survival curve, with zero residue after 14 ticks.
    let end=min(u32(t),144u);
    var next=0.;
    if end<144u {next=contact(i,end+1u);}
    var film=0.;
    for(var j=0u;j<14u && j<end;j++){
        let k=end-j;
        let wet=contact(i,k);
        let age=(t-f32(k))/24.;
        let left=max(0.,1.-4.905*age*age/1.44);
        if j==0u && end<144u {film=mix(wet,next,fract(t));}
        film=max(film,wet*left*left);
        if film>=left*left {break;}
    }
    return film;
}

fn dose(i:u32,tick:u32)->vec2f {
    let v=Brush[i];
    if all(v==vec2u(0)) {return vec2f(0);}
    let j=i%80u;
    let base=tick*8720u+i;
    let upper=base+select(0u,80u,i<8640u);
    let lower=base-select(0u,80u,i>=80u);
    let next=base+1u-select(0u,80u,j==79u);
    let last=base+select(0u,80u,j==0u)-1u;
    let u=SkinTrace[upper].xyz-SkinTrace[lower].xyz;
    let w=SkinTrace[next].xyz-SkinTrace[last].xyz;
    let area=max(.14,.25*length(cross(u,w)));
    return vec2f(v)/(65536.*area);
}
@compute @workgroup_size(128) fn stain(@builtin(global_invocation_id) id:vec3u){
    let i=id.x;
    if i>=150721u || FlightStamp[3].w<4.5 {return;}
    let strength={{POWDER}}().x;
    if i>=100497u || strength==0. {
        FilmState[i]=vec4f(0.);
        return;
    }
    let u=f32(i%241u)/3.;
    let ring=f32(i/241u);
    let v=max(.25*ring,.5*ring-100.);
    let a=u32(u)%80u;
    let b=(a+1u)%80u;
    let cell=min(107u,u32(v));
    let row=80u*cell;
    let w=v-f32(cell);
    let age=clamp(12.*frame.eye.w,0.,312.);
    let tick=min(311u,u32(age));
    let first=mix(dose(row+a,tick),dose(row+b,tick),fract(u));
    let second=mix(dose(row+80u+a,tick),dose(row+80u+b,tick),fract(u));
    let next=mix(dose(row+a,tick+1u),dose(row+b,tick+1u),fract(u));
    let after=mix(dose(row+80u+a,tick+1u),dose(row+80u+b,tick+1u),fract(u));
    var mass=mix(mix(first,second,w),mix(next,after,w),age-f32(tick));
    let time=frame.eye.w*24.;
    // A disabled bed leaves its last cover history untouched.
    // Never let that cached height stain a different take.
    if FlightStamp[45].x>0. && FlightStamp[45].w>0. && ring>380. && time>1. && time<158. {
        let lo=mix(retained(row+a,time),retained(row+b,time),fract(u));
        let hi=mix(retained(row+80u+a,time),retained(row+80u+b,time),fract(u));
        let film=mix(lo,hi,w)*smoothstep(380.,398.,ring)*(1.-smoothstep(410.,416.,ring));
        // The deposited film is an optical surface load, not a
        // second set of sand parcels. Never count the overlap twice.
        mass.y=max(mass.y,.132*film);
    }
    let density=dot(mass,vec2f(9.43));
    let stain_strength=strength*(1.-exp(-density));
    let moisture=.19*mass.x;
    FilmState[i]=vec4f(stain_strength,moisture,mass.x+mass.y-moisture,mass.x);
}
