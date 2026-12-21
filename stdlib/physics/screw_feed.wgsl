// Screw raising an axial load. Positive angles turn the cross-section
// towards its second basis vector. lead_m is signed travel per revolution.
// The caller supplies measured or estimated slip as an advance fraction.
struct ScrewFeed {
    metres_per_rad:f32,
    grip:f32,
    efficiency:f32,
    omega:f32,
    power:f32,
    loss_nm:f32,
}
fn transmission(lead_m:f32,radius_m:f32,mu:f32,advance:f32,rpm:f32,watts:f32,loss_nm:f32)->ScrewFeed {
    let lead=lead_m/6.283185307;
    let slope=abs(lead)/max(.0001,radius_m);
    let friction=max(0.,mu);
    let eta=clamp(slope*(1.-friction*slope)/max(.00001,slope+friction),0.,1.);
    let grip=clamp(advance,0.,1.);
    let drag=max(0.,loss_nm);
    let power=max(0.,watts);
    // Reserve the seal torque before paying for the axial work. Under
    // weak drive reduce speed first, keeping some power for the load.
    let omega=select(0.,min(.104719755*max(0.,rpm),.8*power/max(1.e-6,drag)),power>0.);
    let delivered=max(0.,power-omega*drag)*eta*grip;
    return ScrewFeed(lead,grip,eta,omega,delivered,drag);
}
fn speed(gear:ScrewFeed)->f32 {
    return abs(gear.metres_per_rad)*gear.omega*gear.grip;
}
// Signed rotation, ideal travel, input joules. With no engagement
// the unloaded shaft can turn but produces no swept volume.
fn stroke(gear:ScrewFeed,dt:f32,dx:f32,work_j:f32)->vec3f {
    let rise=abs(gear.metres_per_rad);
    let ratio=rise*gear.grip;
    var angle=gear.omega*dt;
    if ratio>1.e-7 {angle=clamp(dx/ratio,0.,angle);}
    let work=work_j/max(1.e-9,gear.efficiency*gear.grip)+gear.loss_nm*angle;
    return vec3f(select(angle,-angle,gear.metres_per_rad<0.),rise*angle,work);
}
