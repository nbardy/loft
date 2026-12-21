{{DIRECTIONS}}
@group(1) @binding(0) var<storage,read_write> Enclosure:array<vec4f>;
@group(1) @binding(1) var<storage,read> FlightStamp:array<vec4f>;
@group(1) @binding(2) var<storage,read> RunoffSurface:array<vec4f>;
@group(1) @binding(3) var<storage,read> Ends:array<vec4f>;
@compute @workgroup_size(128) fn support(@builtin(global_invocation_id) id:vec3u){
    if FlightStamp[9].x<.5 || FlightStamp[9].y<.5 || FlightStamp[27].w<=0. {return;}
    let i=id.x;
    let t=i/1024u;
    let h=8.*f32(i/128u%8u);
    let n=support_normal(i%128u);
    var d=-1.e6;
    for(var j=0u;j<6144u;j++){
        let p=RunoffSurface[6144u*t+j].xyz;
        d=max(d,local_support(p,n,h,9.,.24));
    }
    for(var j=0u;j<1920u;j++){
        let p=Ends[1920u*t+j].xyz;
        d=max(d,local_support(p,n,h,9.,.24));
    }
    Enclosure[i]=vec4f(n,d);
}
