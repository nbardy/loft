struct DiffusePanel { position:vec4f, axis:vec4f, albedo:vec4f, source:vec4f }
struct PanelLight { once:vec4f, twice:vec4f }
@group(1) @binding(1) var<storage,read> Panels:array<DiffusePanel>;
var<workgroup> scratch:array<vec4f,64>;

fn factor(i:u32,j:u32)->f32 {
    let a=Panels[i];
    let b=Panels[j];
    let d=b.position.xyz-a.position.xyz;
    let r2=max(1.e-9,dot(d,d));
    let cosines=max(0.,dot(d,a.axis.xyz))*max(0.,-dot(d,b.axis.xyz))/r2;
    let area=max(a.position.w,b.position.w);
    return select(0.,cosines*b.position.w/(3.14159265*r2+area),a.position.w>0.);
}
fn reduce(lane:u32,x:vec4f)->vec4f {
    scratch[lane]=x;
    for(var stride=32u;stride>0u;stride/=2u){
        workgroupBarrier();
        if lane<stride {scratch[lane]+=scratch[lane+stride];}
    }
    workgroupBarrier();
    return scratch[0];
}
