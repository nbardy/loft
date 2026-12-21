@group(1) @binding(2) var<storage,read> ForcedGrid:array<vec2u>;
@group(1) @binding(3) var<storage,read> FlightStamp:array<vec4f>;
@group(1) @binding(4) var<storage,read> CrumbGrid:array<i32>;
fn deposits_changed()->bool {
    return FlightStamp[9].x>.5 && FlightStamp[22].y>0. && FlightStamp[9].y>.5 && FlightStamp[3].w<2.5;
}
fn forecast_share()->f32 {return 1.-FlightStamp[9].y;}
fn deposit_volume(row:u32)->f32 {
    let cell=ForcedGrid[row];
    let start=f32(cell.x)*(1360./100663296.)+f32(bitcast<i32>(cell.y))/65536.;
    return start+f32(CrumbGrid[row])/16777216.;
}
