//@import "../../stdlib/physics/subgrid_flux.wgsl" as flux
//@import "../../stdlib/core/frame_uniform.wgsl" as clock
// X,Z,Y storage order matches the light volume. One workgroup owns a
// four-cell cube and fetches its positive halo. Shared edge coordinates
// are computed from integer world-grid corners, including across groups.
@group(1) @binding(0) var<storage,read> AirFrame:array<vec4f>;
@group(1) @binding(1) var<storage,read> EddyTile:array<vec2u>;
@group(1) @binding(2) var<storage,read> FieldIn:array<f32>;
@group(1) @binding(3) var<storage,read> FaceIn:array<vec4f>;
@group(1) @binding(4) var<storage,read> LimitIn:array<f32>;
@group(2) @binding(0) var<storage,read_write> FaceOut:array<vec4f>;
@group(2) @binding(1) var<storage,read_write> LimitOut:array<f32>;
@group(2) @binding(2) var<storage,read_write> FieldOut:array<f32>;
const extent=vec3u(160,160,128);
const pitch=vec3u(1,160,25600);
fn row(p:vec3u)->u32 {return dot(p,pitch);}
fn coord(j:u32)->vec3u {return vec3u(j%160u,(j/160u)%160u,j/25600u);}
fn load_edge(i:vec3u)->vec3f {return flux::edge_rgb(EddyTile[flux::edge_index(i)]);}
fn line(i:vec3u,x:f32)->vec3f {return mix(load_edge(i),load_edge(i+vec3u(1,0,0)),x);}
fn sample_tile(p:vec3f)->vec3f {
    let i=vec3u(vec3i(floor(p)));
    let a=fract(p);
    let y=vec3u(0,1,0);
    let z=vec3u(0,0,1);
    return mix(mix(line(i,a.x),line(i+y,a.x),a.y),
               mix(line(i+z,a.x),line(i+y+z,a.x),a.y),a.z);
}
fn potential(c:vec3u)->vec3f {
    let box=AirFrame[2];
    let wall=min(c,extent-c);
    let fade=smoothstep(0.,5.,f32(min(wall.x,min(wall.y,wall.z))));
    let w=box.xzy+box.w*(vec3f(c)-vec3f(80,80,0));
    let time=clock::frame.eye.w;
    let wind=AirFrame[7].zw;
    // A vent keeps moving after the jaw leaves. Use the travel time of
    // its rising sheet, never the camera or the translating box origin.
    let push=AirFrame[8];
    let dive=AirFrame[9];
    let blend=smoothstep(1.,35.,w.x);
    let ht=w.z-mix(push.y,dive.y,blend);
    let drift=wind+vec2f(mix(3.1,-1.4,blend),0.);
    let q=w-vec3f(drift,6.5)*time;
    let p=vec3f(q.xy+.72*vec2f(sin(.25*q.z+.16*q.y),cos(.21*q.z-.14*q.x)),
                q.z+.88*sin(.18*q.x+.13*q.y));
    let A=sample_tile(1.42*p);
    let B=sample_tile(2.37*p.yzx+vec3f(1.1*time,14.,29.)).zxy;
    return fade*smoothstep(-14.,-5.,ht)*(.81*A+.32*B);
}
var<workgroup> edges:array<vec3f,125>;
var<workgroup> coarse:array<f32,6>;
var<workgroup> enabled:u32;
fn local_curl(i:u32)->vec3f {
    return flux::circulation(edges[i],edges[i+1u],edges[i+5u],edges[i+25u]);
}
@compute @workgroup_size(128)
fn curl_tile(@builtin(workgroup_id) group:vec3u,@builtin(local_invocation_index) lane:u32) {
    if lane==0u {enabled=select(0u,1u,AirFrame[10].z>.5 && AirFrame[10].w>0. && AirFrame[2].w>0.);}
    if workgroupUniformLoad(&enabled)==0u {return;}
    let base=4u*vec3u(group.x%40u,(group.x/40u)%40u,group.x/1600u);
    if lane<125u {edges[lane]=potential(base+vec3u(lane%5u,(lane/5u)%5u,lane/25u));}
    workgroupBarrier();
    if lane<6u {
        let axis=lane%3u;
        let stride=vec3u(1,5,25);
        let start=(lane/3u)*4u*stride[axis];
        let a=stride[(axis+1u)%3u];
        let b=stride[(axis+2u)%3u];
        var sum=0.;
        for(var k=0u;k<4u;k++){
            let ia=start+k*a;
            let ib=start+k*b;
            sum+=(edges[ia][(axis+1u)%3u]-edges[ia+4u*b][(axis+1u)%3u])
                +(edges[ib+4u*a][(axis+2u)%3u]-edges[ib][(axis+2u)%3u]);
        }
        coarse[lane]=sum/16.;
    }
    workgroupBarrier();
    if lane<64u {
        let off=vec3u(lane%4u,(lane/4u)%4u,lane/16u);
        let u=local_curl(dot(off,vec3u(1,5,25)));
        let v=flux::residual_flux(u,vec3f(coarse[0],coarse[1],coarse[2]),
                                    vec3f(coarse[3],coarse[4],coarse[5]),.25*vec3f(off));
        FaceOut[row(base+off)]=vec4f(v*(.155*AirFrame[10].w),0.);
    }
}
fn active_flow()->bool {return AirFrame[10].z>.5 && AirFrame[10].w>0. && AirFrame[2].w>0.;}
@compute @workgroup_size(128)
fn donor_budget(@builtin(global_invocation_id) id:vec3u) {
    if !active_flow(){return;}
    let j=id.x;
    let c=coord(j);
    var total=0.;
    for(var a=0u;a<3u;a++){
        total+=max(0.,-FaceIn[j][a]);
        if c[a]+1u<extent[a] {total+=max(0.,FaceIn[j+pitch[a]][a]);}
    }
    LimitOut[j]=.63/max(.63,total);
}
// One signed flux per shared face. Both cells use the same donor budget,
// even on a fast vortex. Mirrored end slopes and zero exterior flux.
fn crossing(j:u32,x:u32,a:u32)->f32 {
    let v=FaceIn[j][a];
    let s=pitch[a];
    if v>0. {
        return v*LimitIn[j-s]*flux::face_mass(FieldIn[j-s-min(1u,x-1u)*s],FieldIn[j-s],FieldIn[j]);
    }
    return v*LimitIn[j]*flux::face_mass(FieldIn[j+min(1u,extent[a]-1u-x)*s],FieldIn[j],FieldIn[j-s]);
}
@compute @workgroup_size(128)
fn transfer(@builtin(global_invocation_id) id:vec3u) {
    if !active_flow(){return;}
    let j=id.x;
    let c=coord(j);
    var m=FieldIn[j];
    for(var a=0u;a<3u;a++){
        if c[a]>0u {m+=crossing(j,c[a],a);}
        if c[a]+1u<extent[a] {m-=crossing(j+pitch[a],c[a]+1u,a);}
    }
    FieldOut[j]=m;
}
