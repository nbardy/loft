// Ballistic sector aimed at a radial seam. At strength one a source
// initially d radians from the seam reaches it after focus_s, measured
// in a frame following the common wind. All distances are in metres.
fn curtain_velocity(radius:f32,radial_speed:f32,rise_m:f32,offset:f32,focus_s:f32,strength:f32)->vec3f {
    let lateral=-(radial_speed+radius/focus_s)*tan(offset)*strength;
    return vec3f(radial_speed,sqrt(19.62*rise_m),lateral);
}
