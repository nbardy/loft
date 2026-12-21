@group(1) @binding(0) var<storage,read_write> LateBed:array<vec2f>;
@group(1) @binding(1) var<storage,read> FlightStamp:array<vec4f>;
@group(1) @binding(2) var<storage,read> SandPatch:array<vec2f>;
@group(1) @binding(3) var<storage,read> LateGrid:array<u32>;
{{NOISE}}
{{DEPOSIT}}
{{RELAX}}
var<workgroup> enabled:u32;
@compute @workgroup_size(128) fn settle(@builtin(local_invocation_index) lane:u32) {
    let grid={{DOMAIN}}();
    if lane==0u {
        enabled=select(0u,1u,FlightStamp[9].x>.5 && FlightStamp[22].y>0. && FlightStamp[9].y>.5 && FlightStamp[3].w<2.5);
    }
    if workgroupUniformLoad(&enabled)==0u {return;}
    let area=grid.z*grid.z;
    var initial:array<f32,24>;
    var prior:array<f32,24>;
    for(var j=0u;j<24u;j++){
        let i=lane+128u*j;
        let xz=grid.xy+grid.z*(vec2f(f32(i%64u),f32(i/64u))-vec2f(31.5,23.5));
        initial[j]=sand_base(xz)+SandPatch[312u*3072u+i].x;
        level[i]=initial[j];
        LateBed[i]=vec2f(0);
    }
    for(var tick=1u;tick<=320u;tick++){
        for(var j=0u;j<24u;j++){
            let i=lane+128u*j;
            let deposit=f32(LateGrid[(tick-1u)*3072u+i])/16777216.;
            prior[j]=level[i]+deposit/area;
            level[i]=prior[j];
        }
        relax_grid(lane,tick&1u,grid.z*grid.w);
        for(var j=0u;j<24u;j++){
            let i=lane+128u*j;
            LateBed[tick*3072u+i]=vec2f(level[i]-initial[j],(level[i]-prior[j])*area);
        }
    }
}
