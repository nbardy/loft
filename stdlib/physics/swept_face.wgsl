// Swept quadrilateral in world metres. Run on a pair of consistently
// wound material faces. No camera-space directions or implicit y axis.
struct FaceMotion {
    centre:vec3f,
    velocity:vec3f,
    normal:vec3f,
    volume:f32,
}
// A material point moves from a to b in one sample. Each face has
// vertices (00,10,11,01), with columns along the two surface directions.
// The area vector is quadratic in time. Simpson integrates its rotation
// exactly, so spinning a smooth cylinder does not excavate a polygon.
fn swept_face(a:mat4x3f,b:mat4x3f,hz:f32)->FaceMotion {
    let old=.25*(a[0]+a[1]+a[2]+a[3]);
    let next=.25*(b[0]+b[1]+b[2]+b[3]);
    let u=a[2]-a[0];
    let v=a[3]-a[1];
    let x=b[2]-b[0];
    let y=b[3]-b[1];
    let area=(cross(u,v)+cross(x,y)+cross(u+x,v+y))/12.;
    let n=area*inverseSqrt(max(1.e-15,dot(area,area)));
    return FaceMotion(.5*(old+next),hz*(next-old),n,max(0.,dot(next-old,area)));
}
// Velocity of mobilised grains. Fully normal transfer and Coulomb-limited
// tangential transfer cannot give the grains more speed than the tool.
fn contact_velocity(f:FaceMotion,mu:f32)->vec3f {
    let vn=max(0.,dot(f.velocity,f.normal));
    let slip=f.velocity-vn*f.normal;
    let gain=min(1.,mu*vn/max(1.e-6,length(slip)));
    return vn*f.normal+gain*slip;
}
