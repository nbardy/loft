@group(1) @binding(0) var<storage,read_write> ToothBounds:array<vec4f>;
@group(1) @binding(1) var<storage,read> FlightStamp:array<vec4f>;
@group(1) @binding(2) var<storage,read> ToothPath:array<vec4f>;

// Eighteen consecutive octets of teeth, then 144 individual bounds.
// Linear motion and linear taper attain each coordinate extreme at
// a knot. The 4 cm allowance encloses the swept grain footprint.
@compute @workgroup_size(64) fn bounds(@builtin(global_invocation_id) id:vec3u) {
    let i=id.x;
    if i>=12960u || FlightStamp[9].x<.5 || FlightStamp[43].w<=0. {return;}
    let j=i%162u;
    let start=720u*(i/162u)+5u*select(j*8u,j-18u,j>=18u);
    let n=select(40u,5u,j>=18u);
    var lo=vec3f(1.e6);
    var hi=vec3f(-1.e6);
    for(var k=0u;k<n;k++) {
        let a=ToothPath[start+k];
        let b=ToothPath[start+k+720u];
        lo=min(lo,min(a.xyz-a.w,b.xyz-b.w));
        hi=max(hi,max(a.xyz+a.w,b.xyz+b.w));
    }
    ToothBounds[2u*i]=vec4f(lo-.04,0.);
    ToothBounds[2u*i+1u]=vec4f(hi+.04,0.);
}
