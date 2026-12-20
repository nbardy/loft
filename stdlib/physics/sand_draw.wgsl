// An inlet flaring to four metres ahead of its reference plane. Enter
// at full speed and continue along the signed station at constant speed.
// Elapsed time is measured from passage through the reference plane.
fn intake_station(dt:f32,speed:f32)->f32 {
    let path=-dt*speed;
    return select(path,4.*tanh(.25*path),dt<0.);
}
fn intake_radius(flow:f32,speed:f32,branches:f32)->f32 {
    return sqrt(max(0.,flow)/(3.14159265*speed*branches));
}
