// Read one sample of the coarse mass chart and return the dose at
// the same point of the 240-sided rendered sleeve. The four neighbours
// make the seam periodic. Exposure and lens never affect the receipt.
@group(1) @binding(0) var<storage,read_write> FilmState:array<vec4f>;
@group(1) @binding(1) var<storage,read> FlightStamp:array<vec4f>;
@group(1) @binding(2) var<storage,read> Brush:array<vec2u>;
@group(1) @binding(3) var<storage,read> SkinTrace:array<vec4f>;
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
    let mass=mix(mix(first,second,w),mix(next,after,w),age-f32(tick));
    let density=dot(mass,vec2f(9.43));
    let stain_strength=strength*(1.-exp(-density));
    let moisture=.19*mass.x;
    FilmState[i]=vec4f(stain_strength,moisture,mass.x+mass.y-moisture,mass.x);
}
