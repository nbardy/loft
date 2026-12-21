{{NOISE}}
{{DEPOSIT}}
@group(1) @binding(0) var<storage,read_write> Pressure:array<u32>;
@group(1) @binding(1) var<storage,read> FlightStamp:array<vec4f>;
@group(1) @binding(2) var<storage,read> Sections:array<vec4f>;
struct Reaction { nose:vec4f, back:vec4f, bore:vec4f, geometry:vec4f }
@group(1) @binding(3) var<storage,read> BoreLog:array<Reaction>;

@compute @workgroup_size(128) fn sweep(@builtin(global_invocation_id) id:vec3u){
    let i=id.x;
    if FlightStamp[9].x<.5 {return;}
    let tick=i/3072u;
    let t=f32(tick)/24.;
    var pressure={{PUSH}}()*(smoothstep(6.55,7.67,t)-smoothstep(12.01,12.67,t));
    if FlightStamp[33].w<.5 {
        let link=BoreLog[tick];
        let load=link.nose.w+link.back.w;
        pressure={{PUSH}}()*.19*min(2.,load/(136000.*9.81));
    }
    if pressure<=0. || {{STAGE}}().x<=2.5 || {{STAGE}}().x>4.5 {Pressure[i]=0u;return;}
    let grid={{DOMAIN}}();
    let xz=grid.xy+grid.z*(vec2f(f32(i%64u),f32((i/64u)%48u))-vec2f(31.5,23.5));
    if abs(xz.y-1.1)>19. || abs(xz.x+15.75)>36. {Pressure[i]=0u;return;}
    let point=vec3f(xz.x,sand_base(xz),xz.y);
    var squeeze=0.;
    var a=Sections[33u*tick];
    for(var k=1u;k<=32u;k++){
        let b=Sections[33u*tick+k];
        let d=b.xyz-a.xyz;
        let u=saturate(dot(point-a.xyz,d)/max(.0001,dot(d,d)));
        let closest=mix(a,b,u);
        let r=closest.w;
        let overlap=r-length(closest.xyz-point);
        let contact=smoothstep(-.34,.5,overlap/max(1.,r));
        squeeze=max(squeeze,contact*smoothstep(.45,2.,r));
        a=b;
    }
    Pressure[i]=u32(round(65536.*grid.z*grid.z*pressure*squeeze/8.));
}
