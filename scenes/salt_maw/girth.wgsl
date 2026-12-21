{{PATH}}
{{ENTRY}}
{{BAND}}
struct Node { pos:vec4f, uv:vec4f }
struct RingLoad { centre:vec4f, slice:vec4f }
@group(1) @binding(0) var<storage,read_write> Girth:array<RingLoad>;
@group(1) @binding(1) var<storage,read> Shell:array<Node>;
@group(1) @binding(2) var<storage,read> BurrowSpine:array<BurrowStation>;
@group(1) @binding(3) var<storage,read> Meal:array<vec4f>;
var<workgroup> area:array<f32,128>;
fn contained(lower:f32,upper:f32)->f32 {
    let a=max(0.,lower)*4.;
    let b=max(0.,upper)*4.;
    var sum=0.;
    // The tail can extend beyond the 128 m feeding chart.
    for(var j=u32(a);j<min(arrayLength(&Meal),u32(ceil(b)));j++){
        let x=f32(j);
        sum+=Meal[j].w*(min(b,x+1.)-max(a,x));
    }
    return sum;
}
@compute @workgroup_size(128) fn gauge(@builtin(local_invocation_index) lane:u32,@builtin(workgroup_id) id:vec3u){
    let row=id.x;
    let k=241u*row;
    let t=select(-12.,clamp(frame.eye.w,0.,13.),{{STAGE}}().x>.5);
    let s=band_station(Shell[k].uv.y,t).x;
    let b=approach_frame(burrow_drive(0u).curve.x+s,0u);
    var value=0.;
    for(var i=lane;i<240u;i+=128u){
        let a=Shell[k+i].pos.xyz-b.p;
        let c=Shell[k+i+1u].pos.xyz-b.p;
        value+=dot(b.axis,cross(c,a))*.5;
    }
    area[lane]=value;
    workgroupBarrier();
    for(var d=64u;d>0u;d>>=1u){
        if lane<d {area[lane]+=area[lane+d];}
        workgroupBarrier();
    }
    if lane==0u {
        // The tail grid stretches during the deep bend. Measure the
        // material boundaries after remeshing rather than assuming a pitch.
        let lower=-14.-.5*(s+band_station(Shell[k+241u].uv.y,t).x);
        let upper=-14.-.5*(s+band_station(Shell[241u*(max(1u,row)-1u)].uv.y,t).x);
        let volume=contained(lower,upper);
        let shape=volume/((upper-lower)*max(.001,area[0]));
        let scale=sqrt(max(.25,1.+shape))-1.;
        Girth[row]=RingLoad(vec4f(b.p,scale),vec4f(lower,upper,area[0],volume));
    }
}
