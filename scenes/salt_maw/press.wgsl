@group(1) @binding(0) var<storage,read_write> Pressure:array<atomic<u32>>;
@group(1) @binding(1) var<storage,read_write> JawPrint:array<vec4f>;
@group(1) @binding(2) var<storage,read> FlightStamp:array<vec4f>;
@group(1) @binding(3) var<storage,read> Levers:array<f32>;
@group(1) @binding(4) var<storage,read> Tension:array<f32>;
@compute @workgroup_size(64) fn press(@builtin(global_invocation_id) id:vec3u) {
    if FlightStamp[9].x<.5 {return;}
    let i=id.x;
    let load=FlightStamp[12].w;
    let tick=156u+i/2880u;
    let t=f32(tick)/24.;
    let height=Tension[(tick-156u)*240u+i%240u]*Levers[i];
    // This is a vertical adjustment. The obstacle and the recorded
    // contact pressure therefore use precisely the same ground sample.
    let point=JawPrint[i]+vec4f(0,height,0,-height);
    JawPrint[i]=point;
    let p=point.xyz;
    let d=point.w;
    let envelope=smoothstep(6.76,7.12,t)-smoothstep(9.91,10.63,t);
    if load<=0. || d<=0. || envelope<=0. {return;}
    let domain={{DOMAIN}}();
    let cell=(p.xz-domain.xy)/domain.z+vec2f(31.5,23.5);
    let nearest=vec2i(round(cell));
    let depth=2.4*(1.-exp(-d/2.4));
    let fixed_volume=8192.*domain.z*domain.z*load*depth*envelope;
    for(var j=0u;j<9u;j++){
        let v=nearest+vec2i(i32(j%3u)-1,i32(j/3u)-1);
        if any(v<vec2i(0)) || any(v>=vec2i(64,48)) {continue;}
        let r=domain.z*length(vec2f(v)-cell);
        let amount=u32(round(fixed_volume*(1.-smoothstep(.43,2.21,r))));
        // The two faces of a folded lip press one bed. A sum here
        // would count the same indentation twice at the rolled seam.
        atomicMax(&Pressure[3072u*tick+u32(v.x+64*v.y)],amount);
    }
}
