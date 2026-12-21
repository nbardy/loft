// The first solve is a prediction with the real airborne returns and
// no work by the mouth. The second solve consumes no additional sand.
@group(1) @binding(2) var<storage,read> LandingGrid:array<u32>;
@group(1) @binding(3) var<storage,read> FlightStamp:array<vec4f>;
fn deposits_changed()->bool {return FlightStamp[9].x>.5;}
fn forecast_share()->f32 {return 1.-FlightStamp[9].y;}
fn deposit_volume(row:u32)->f32 {
    return FlightStamp[9].y*f32(LandingGrid[row])*(1360./100663296.);
}
