{{NOISE}}
@group(1) @binding(0) var<storage,read_write> Meal:array<vec4f>;
@group(1) @binding(1) var<storage,read> Sources:array<vec4f>;
var<workgroup> units:array<atomic<u32>,512>;
var<workgroup> chamber:array<f32,512>;
fn primitive(x:f32)->f32 {return x*x*x*(10.+x*(6.*x-15.));}
@compute @workgroup_size(128) fn transport(@builtin(local_invocation_index) lane:u32){
    let control={{MEAL}}();
    let intake={{INTAKE}}();
    let st={{STAGE}}();
    let t=clamp(frame.eye.w,0.,13.);
    let open=st.x>.5 && st.x<=2.5 && st.y>0. && control.w>.5 && intake.x>0. && t>7.03;
    // Accumulate both sides of the split in integer shares. A parcel
    // stays in the visible inlet until it passes the last section.
    if open {
        for(var j=lane;j<49152u;j+=128u){
            let source=Sources[j];
            let age=t-source.z;
            let delay=source.w+16./intake.y;
            let i=j+98304u;
            if age<=delay || rnd(i+188479u)>=intake.x {continue;}
            let q=4.*control.y*(age-delay);
            let k=u32(q);
            let next=u32(round(256.*fract(q)));
            atomicAdd(&units[k],256u-next);
            atomicAdd(&units[k+1u],next);
        }
    }
    workgroupBarrier();
    for(var j=lane;j<512u;j+=128u){
        var value=0.;
        if open {
            for(var k=0u;k<32u && k<=j;k++){
                let w=primitive(f32(k+1u)/32.)-primitive(f32(k)/32.);
                value+=w*f32(atomicLoad(&units[j-k]));
            }
        }
        chamber[j]=value*(780./(49152.*256.));
    }
    workgroupBarrier();
    for(var j=lane;j<512u;j+=128u){
        let behind=chamber[j];
        let ahead=select(0.,chamber[max(j,18u)-18u],j>=18u);
        let volume=control.x*(ahead+control.z*(ahead-behind));
        Meal[j]=vec4f(f32(atomicLoad(&units[j])),behind,ahead,volume);
    }
}
