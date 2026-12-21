struct Crossing { p:vec4f, d:vec4f }
@group(1) @binding(0) var<storage,read_write> FirstRise:array<vec4f>;
@group(1) @binding(1) var<storage,read> FlightStamp:array<vec4f>;
@group(1) @binding(2) var<storage,read> Outcrop:array<Crossing>;
@compute @workgroup_size(64) fn average(@builtin(global_invocation_id) id:vec3u){
    if FlightStamp[9].x<.5 {return;}
    let i=id.x;
    FirstRise[i]=vec4f(0.);
    if FlightStamp[9].y<.5 || all(FlightStamp[27].xyz<=vec3f(0.)) {return;}
    let a=6.28318530718*(f32(i)+.5)/384.;
    let axis=vec2f(cos(a),sin(a));
    var sum=vec4f(0.);
    var count=0.;
    for(var j=0u;j<1152u;j++){
        let hit=Outcrop[j];
        if hit.d.w==0. {continue;}
        let xz=hit.p.xz;
        let r=length(xz);
        let factor=exp(22.*(dot(axis,xz)/max(.1,r)-1.))*(.13+smoothstep(2.,7.,r));
        sum+=factor*vec4f(hit.d.xyz,hit.p.w);
        count+=factor;
    }
    // A zero time records a sector without any crossing in the interval.
    if count>.00001 {FirstRise[i]=sum/count;}
}
