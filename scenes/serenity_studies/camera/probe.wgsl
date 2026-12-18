// Recorder for probe.loft. Words 0..65535: 32 words per tick (row tick-1):
// 0 pressure, 1 light, 2 charge, 3 hinge, 4 hinge speed, 5 heat, 6 opening,
// 7 live count (u32), 8 alignment, 9 pilot fire (u32), 10 chamber glow sum,
// 11 births (u32), 12..31 chamber glow in 20 rings of .0225 radius.
// Words 65536..: six per fly slot at the final tick: x, y, z, escape, glow, id.
struct ChamberState {
    draw:vec4u,
    tick:u32, births:u32, alignment:f32, light:f32,
    opening:f32, heat:f32, thrust:f32, pressure:f32,
    sectors:array<f32,8>, spill:vec4f,
    charge:f32, supplied:f32, hinge:f32, hingeSpeed:f32,
    seed:u32, cursor:u32, power:f32, valve:f32,
    driver:f32, fire:u32, relayBias:vec2f, rings:vec4f,
}
struct Fly {
    pos:vec3f, glow:f32, velocity:vec3f, escape:f32,
    id:u32, phase:f32, age:f32, elapsed:f32,
    life:f32, azimuth:f32, roll:f32, spin:f32,
    circulation:f32, depth:f32, volatility:f32, spread:f32,
    speed:f32, draw:f32, station:f32, gap:f32,
    energy:f32, link:u32, ticks:u32, lastFire:u32,
    mirror:vec4f, strike:vec4f,
}
@group(1) @binding(0) var<storage,read> Dials: array<vec4f>;
@group(1) @binding(1) var<storage,read> Vessel: array<ChamberState>;
@group(1) @binding(2) var<storage,read> Flies: array<Fly>;
@group(1) @binding(3) var<storage,read_write> Probe: array<u32>;

const history = 2048u;
@compute @workgroup_size(64)
fn record(@builtin(global_invocation_id) gid:vec3u) {
    let i=gid.x;
    let f=Flies[i];
    let base=history*32u+6u*i;
    let live=f.id!=0u;
    Probe[base]=bitcast<u32>(f.pos.x);
    Probe[base+1u]=bitcast<u32>(f.pos.y);
    Probe[base+2u]=bitcast<u32>(f.pos.z);
    Probe[base+3u]=bitcast<u32>(f.escape);
    Probe[base+4u]=bitcast<u32>(select(0.,f.glow,live));
    Probe[base+5u]=f.id;
    if i!=0u {return;}
    let v=Vessel[0];
    let row=min(v.tick,history)-1u;
    var rings:array<f32,20>;
    var sum=0.;
    for(var j=0u;j<3072u;j++) {
        let a=Flies[j];
        if a.id==0u || a.escape>0. {continue;}
        rings[min(19u,u32(length(a.pos.xy)/.0225))]+=a.glow;
        sum+=a.glow;
    }
    let o=row*32u;
    Probe[o]=bitcast<u32>(v.pressure);
    Probe[o+1u]=bitcast<u32>(v.light);
    Probe[o+2u]=bitcast<u32>(v.charge);
    Probe[o+3u]=bitcast<u32>(v.hinge);
    Probe[o+4u]=bitcast<u32>(v.hingeSpeed);
    Probe[o+5u]=bitcast<u32>(v.heat);
    Probe[o+6u]=bitcast<u32>(v.opening);
    Probe[o+7u]=v.draw.y;
    Probe[o+8u]=bitcast<u32>(v.alignment);
    Probe[o+9u]=v.fire;
    Probe[o+10u]=bitcast<u32>(sum);
    Probe[o+11u]=v.births;
    for(var k=0u;k<20u;k++) {Probe[o+12u+k]=bitcast<u32>(rings[k]);}
}

