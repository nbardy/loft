@group(1) @binding(0) var<storage,read_write> Issued:array<u32>;
@group(1) @binding(1) var<storage,read> FlightStamp:array<vec4f>;
@group(1) @binding(2) var<storage,read> Quota:array<u32>;
@group(1) @binding(3) var<storage,read> Parcels:array<u32>;
@group(1) @binding(4) var<storage,read_write> Released:array<u32>;
@compute @workgroup_size(1) fn sum_air(){
    if FlightStamp[9].x<.5 || FlightStamp[3].w<4.5 {return;}
    var q=0u;
    var used=0u;
    for(var t=0u;t<313u;t++){
        q+=Quota[t];
        Issued[t]=q;
        // A late impact cannot resize earlier samples. Keep a minimum
        // of 32 slots per future step, even under extreme impulses.
        let available=147456u-32u*(312u-t)-used;
        let wanted=Parcels[3072u*t+3071u];
        used+=min(available,wanted);
        Released[t]=used;
    }
}
