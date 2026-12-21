// Keep the first rows of Probes binary-compatible with fdtd3d.wgsl.
// Append observations there to remain within eight storage bindings.
@group(1) @binding(0) var<storage,read> Grid:array<vec4f>;
@group(2) @binding(0) var<storage,read_write> Pressure:array<f32>;
@group(2) @binding(1) var<storage,read_write> Flow:array<vec4f>;
@group(2) @binding(2) var<storage,read_write> Material:array<vec4f>;
@group(2) @binding(3) var<storage,read_write> PortState:array<vec4f>;
@group(2) @binding(4) var<storage,read_write> Probes:array<vec4f>;

@compute @workgroup_size(1) fn source(){
    PortState[0].y=select(0.,Grid[2].w,PortState[0].x==0.);
}

var<workgroup> totals:array<vec4f,128>;
@compute @workgroup_size(128)
fn observe(@builtin(local_invocation_index) lane:u32,
           @builtin(workgroup_id) tile:vec3u,
           @builtin(global_invocation_id) id:vec3u) {
    let tick=u32(PortState[0].x);
    let n=vec3u(Grid[0].xyz);
    let steps=u32(Grid[6].x);
    let area=n.x*n.z;
    // No return before the barrier. In particular, a storage read of
    // PortState is not statically uniform to a WGSL validator.
    if tick==1u || (tick>0u && tick%24u==0u) {
        let shot=tick/24u;
        if shot>0u && shot<=16u {
            for(var k=id.x;k<area;k+=16384u){
                let x=k%n.x;
                let base=(k/n.x)*n.x*n.y;
                let a=base+x+n.x*(n.y/2u);
                let b=base+n.x/2u+n.x*x;
                Probes[steps+(shot-1u)*area+k]=vec4f(Pressure[a],Pressure[b],Material[a].x,Material[b].x);
            }
        }
        let h=Grid[1].y;
        let dx=Grid[1].x;
        let c=Grid[1].z;
        let rho=Grid[1].w;
        let cap=dx*dx*dx/(rho*c*c);
        let inert=rho/dx;
        let offset=vec3u(1u,n.x,n.x*n.y);
        var sum=vec4f(0);
        for(var i=id.x;i<n.x*n.y*n.z;i+=16384u){
            let g=vec3u(i%n.x,(i/n.x)%n.y,i/(n.x*n.y));
            let j=vec3u(i)+(min(g+vec3u(1),n-vec3u(1))-g)*offset;
            let p=Pressure[i];
            let dp=vec3f(Pressure[j.x],Pressure[j.y],Pressure[j.z])-p;
            let u=Flow[i].xyz;
            let part=vec3f(cap*p*p,inert*dot(u,u),-h*dot(u,dp));
            sum=vec4f(sum.xyz+.5*part,max(sum.w,abs(p)));
        }
        totals[lane]=sum;
    }
    workgroupBarrier();
    for(var step=64u;step>0u;step>>=1u){
        if lane<step {
            let a=totals[lane];
            let b=totals[lane+step];
            totals[lane]=vec4f(a.xyz+b.xyz,max(a.w,b.w));
        }
        workgroupBarrier();
    }
    if lane==0u && (tick==1u || (tick>0u && tick%24u==0u)) {
        Probes[steps+16u*area+128u*(tick/24u)+tile.x]=totals[0];
    }
}
