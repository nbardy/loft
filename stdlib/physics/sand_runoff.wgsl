// Along-track motion with constant projected acceleration, starting
// from rest on a moving support. Units are metres and seconds.
fn runoff_distance(age:f32,downslope:f32,tau:f32)->f32 {
    let x=max(0.,age)/tau;
    let height=select(x-1.+exp(-x),x*x*(.5-x*(1./6.-x/24.)),x<.01);
    return 9.81*downslope*tau*tau*height;
}
