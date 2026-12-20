{{TAUT}}
@group(1) @binding(0) var<storage,read_write> Bearings:array<vec4f>;
@group(1) @binding(1) var<storage,read> FlightStamp:array<vec4f>;
@group(1) @binding(2) var<storage,read> JawPrint:array<vec4f>;
@group(1) @binding(3) var<storage,read> Levers:array<f32>;
var<workgroup> changed:u32;
@compute @workgroup_size(240) fn fit(@builtin(local_invocation_index) i:u32,@builtin(workgroup_id) group:vec3u){
    if i==0u {changed=u32(FlightStamp[9].x);}
    if workgroupUniformLoad(&changed)==0u {return;}
    let tick=group.x;
    let index=tick*240u+i;
    let sag=FlightStamp[22].x;
    let working=FlightStamp[9].y>.5 && {{STAGE}}().x<2.5 && sag>0.;
    var limit=-3.7;
    var row=-1.;
    if working {
        for(var j=0u;j<12u;j++){
            let a=tick*2880u+j*240u+i;
            let height=(JawPrint[a].w-.86)/max(.25,Levers[a]);
            if height>limit {limit=height;row=f32(j);}
        }
    }
    let k=sag*.00068538919452;
    stops[i]=min(3.7,limit);
    workgroupBarrier();
    if i==0u {taut_ring(240u,k);}
    workgroupBarrier();
    let y=motion[i];
    let reaction=2.*k+(y-motion[(i+239u)%240u])+(y-motion[(i+1u)%240u]);
    Bearings[index]=select(vec4f(0),vec4f(stops[i],y,reaction,row),working);
}
