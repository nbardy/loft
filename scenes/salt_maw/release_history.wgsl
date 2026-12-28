// A 2.4 m donor spans about three 0.84 m sectors on the lip. Scatter its
// footprint with a normalized triangular kernel. Two causal reservoirs
// keep a detached puff alive as the next cell starts to supply the vent.
@group(1) @binding(0) var<storage,read_write> AirFeed:array<vec4f>;
@group(1) @binding(1) var<storage,read> FlightStamp:array<vec4f>;
@group(1) @binding(2) var<storage,read> AirIssue:array<vec4f>;

@compute @workgroup_size(128) fn integrate(@builtin(local_invocation_index) lane:u32){
    if FlightStamp[9].x<.5 || FlightStamp[45].x<=0. {return;}
    let bank=lane&64u;
    var fast=vec3f(0.);
    var slower=0.;
    for(var t=0u;t<313u;t++){
        let start=128u*t;
        var q=vec3f(0.);
        for(var i=0u;i<11u;i++){
            let j=bank+((lane+i+59u)&63u);
            q+=AirIssue[start+j].xyz*(6.-abs(f32(i)-5.));
        }
        // 1-exp(-dt/tau), for 0.155 s and 0.46 s response times.
        fast=mix(fast,q/36.,.41587);
        slower=mix(slower,fast.x,.16570);
        AirFeed[start+lane]=vec4f(fast,slower);
    }
}
