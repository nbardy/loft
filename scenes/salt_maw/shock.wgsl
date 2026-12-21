{{IMPULSE}}
{{NOISE}}
{{PERCUSSION}}
struct LeapState { curve:vec4f,socket:vec4f,cut:vec4f,load:vec4f,beat:vec4f,bearing:vec4f,impact:vec4f,sleeve:vec4f }
@group(1) @binding(2) var<storage,read_write> Driver:array<u32>;
@group(1) @binding(3) var<storage,read> Crossing:array<LeapState>;
// A shallow compressive wave reaches ground outside the actual print.
// Budget it from the incident mass and speed, and issue it through the
// same packed cells, landing ledger and slope solve as the swept flanks.
@compute @workgroup_size(128) fn percussion(@builtin(global_invocation_id) id:vec3u) {
    if FlightStamp[9].x<.5 || FlightStamp[3].w<4.5 {return;}
    let share=FlightStamp[42].z;
    let strike=Crossing[0];
    let point=strike.impact;
    let t=f32(id.x/3072u)/12.-strike.beat.x;
    if t<=0. || t>1.86 || share<=0. || point.z<.1 {return;}
    let grid=FlightStamp[0];
    let p=grid.xy+grid.z*(vec2f(f32(id.x%64u),f32((id.x/64u)%48u))-vec2f(31.5,23.5));
    let d=p-point.xy;
    let r=length(d);
    let packing=FlightStamp[33].y;
    let lag=t-r/(28.+24.*packing);
    if lag<=0. || lag>1.18 || r>19. {return;}
    let damping=mix(5.2,9.6,packing);
    let gate=spent(lag,damping)-spent(lag-1./12.,damping);
    let speed=.56*point.z;
    let ejected=impulse_volume(point.w,point.z,mix(1500.,1950.,packing),speed,share);
    let width=2.68;
    let kernel=exp(-r/width)*grid.z*grid.z/(6.2831853*width*width);
    let weight=max(0.,ejected*kernel*gate*FlightStamp[40].z);
    let radial=d/max(.06,r);
    let side=vec2f(-radial.y,radial.x);
    let lobe=grain3(vec3f(radial*2.89,r*.11))-.5;
    let dir=radial*(.83+.32*lobe)+side*(.21*lobe)+vec2f(.14,0.);
    let v=normalize(vec3f(dir.x,.88-.52*lobe,dir.y))*speed;
    // A pressure-only cell has no face number. The high bits can
    // then carry its sub-tick arrival. The swept face pass is over.
    if Driver[id.x]==0u {
        let arrival=saturate(1.-12.*lag);
        Driver[id.x]=u32(ceil(262143.*arrival))<<14u;
    }
    paint(id.x,u32(round(4096.*weight)),v);
}
