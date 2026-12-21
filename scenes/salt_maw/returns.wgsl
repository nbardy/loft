{{ROUND_INFO}}
@group(1) @binding(2) var<storage,read> ForcedGrid:array<vec2u>;
@group(1) @binding(3) var<storage,read> FlightStamp:array<vec4f>;
@group(1) @binding(4) var<storage,read> Scour:array<vec2u>;
// The prior solve already published the key. Replace that forecast
// only when this performance can do pressure work on the bank.
fn deposits_changed()->bool {
    return update_bank() && (FlightStamp[3].w>2.5 || FlightStamp[12].w>0.);
}
fn forecast_share()->f32 {return 1.-FlightStamp[9].y;}
fn deposit_volume(row:u32)->f32 {
    let cell=ForcedGrid[row];
    return FlightStamp[9].y*((f32(cell.x)-f32(Scour[row].y))*(1360./100663296.)+f32(bitcast<i32>(cell.y))/65536.);
}
