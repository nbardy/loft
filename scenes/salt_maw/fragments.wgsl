// Two opposed pairs tumble about an axis fixed at release. Equal
// projected material belongs to the positive and negative offsets.
fn chip_offset(seed:u32,index:u32,t:f32,r:f32)->vec3f {
    let k=hash_u(seed+4134u);
    let az=6.2831853*rnd(k);
    let tilt=2.*rnd(k+1u)-1.;
    let x=vec3f(cos(az),0,sin(az));
    let y=vec3f(-sin(az)*tilt,sqrt(max(0.,1.-tilt*tilt)),cos(az)*tilt);
    let phase=6.2831853*rnd(k+2u)+t*(8.+13.*rnd(k+3u))+select(0.,1.57079633,index>2u);
    let shift=select(-r,r,index%2u==1u);
    return shift*(x*cos(phase)+y*sin(phase));
}
