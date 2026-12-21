// A depth interval in the plane of the arch. Both distances are
// positive so integer atomics give the exact floating-point extrema.
struct SpanZ { near_z:atomic<u32>, far_z:atomic<u32> }
@group(1) @binding(0) var<storage,read_write> Flank:array<SpanZ>;
@group(1) @binding(1) var<storage,read> FlightStamp:array<vec4f>;
@group(1) @binding(2) var<storage,read> BurrowSpine:array<BurrowStation>;
@group(1) @binding(3) var<storage,read> SpringLag:array<SpringSample>;
{{TONGUE}}
{{DEPOSIT}}
{{POLAR}}
@compute @workgroup_size(128) fn measure(@builtin(global_invocation_id) id:vec3u) {
    if FlightStamp[9].x<.5 || FlightStamp[23].z<=0. {return;}
    let i=id.x;
    let j=i/32640u;
    let tick=144u+j;
    let pose=fitted_pose(tick+1u,f32(tick)/24.);
    let uv=vec2f(f32(i%160u)/160.,408.-2.*f32((i/160u)%204u));
    let p=mantle(uv.x,uv.y,pose).pos.xyz;
    let base=vec2i(floor(2.*(p.xy+vec2f(48,8))-.5));
    for(var k=0u;k<4u;k++){
        let c=base+vec2i(i32(k%2u),i32(k/2u));
        if any(c<vec2i(0)) || any(c>=vec2i(128,72)) {continue;}
        let a=9216u*j+u32(c.x+128*c.y);
        atomicMax(&Flank[a].near_z,bitcast<u32>(max(0.,32.-p.z)));
        atomicMax(&Flank[a].far_z,bitcast<u32>(max(0.,32.+p.z)));
    }
    let extent=FlightStamp[23].w;
    let r=length(p.xz-BITE);
    if extent<=0. || r>14.5 || p.y>extent+.75 {return;}
    let cell=vec2i(floor(polar(p)));
    for(var k=0u;k<4u;k++){
        let c=cell+vec2i(i32(k%2u),i32(k/2u));
        if c.y<0 || c.y>=44 {continue;}
        let a=radius_slot(c,j);
        if (c.x&1)==0 {atomicMax(&Flank[a].near_z,bitcast<u32>(r));}
        else {atomicMax(&Flank[a].far_z,bitcast<u32>(r));}
    }
}
