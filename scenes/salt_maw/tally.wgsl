@group(1) @binding(0) var<storage,read_write> Issued:array<u32>;
@group(1) @binding(1) var<storage,read> FlightStamp:array<vec4f>;
@group(1) @binding(2) var<storage,read> Quota:array<u32>;
@compute @workgroup_size(1) fn sum_air(){
    if FlightStamp[9].x<.5 || FlightStamp[3].w<4.5 {return;}
    var q=0u;
    for(var t=0u;t<313u;t++){
        q+=Quota[t];
        Issued[t]=q;
    }
}
