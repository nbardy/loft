{{ROUND_INFO}}
// Preserve the particle ledger and collect signed work before relaxing
// the surface. The equilibrium stencil uses the same undirected edge at
// both ends. Missing directions at a free boundary transfer no volume.
@group(1) @binding(0) var<storage,read_write> ForcedGrid:array<vec2u>;
@group(1) @binding(1) var<storage,read> FlightStamp:array<vec4f>;
@group(1) @binding(2) var<storage,read> LandingGrid:array<u32>;
@group(1) @binding(3) var<storage,read> Pressure:array<u32>;
fn change(i:u32)->i32 {return i32(Pressure[i])-i32(Pressure[i-3072u]);}
{{NEIGHBOURS}}
@compute @workgroup_size(128) fn push(@builtin(global_invocation_id) id:vec3u) {
    if !update_bank() {return;}
    let i=id.x;
    let t=i/3072u;
    var net=0;
    let arch={{STAGE}}().x>2.5;
    if t>=156u && (t<=306u || (arch && FlightStamp[33].w<.5)) && (arch || FlightStamp[12].w>0.) {
        let home=change(i);
        let p=vec2i(i32(i%64u),i32((i/64u)%48u));
        for(var j=0u;j<8u;j++){
            let q=p+pressure_offset(j,arch);
            if all(q>=vec2i(0)) && all(q<vec2i(64,48)) {
                net+=change(3072u*t+u32(q.y*64+q.x))-home;
            }
        }
    }
    ForcedGrid[i]=vec2u(LandingGrid[i],bitcast<u32>(net));
}
