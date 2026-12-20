// OpenPBR visible GGX normals and a scene's existing indexed triangle
// hierarchy. reflected_hit(h,d) returns linear exit radiance, w=1 for
// ground, w=0 for the rest. The environment excludes the direct disk.
struct ReflectedLight {
    sky:vec3f, body:vec3f, ground:vec3f, fraction:vec3f, albedo:f32
}
fn reflect_mesh(p:vec3f,geom:vec3f,n:vec3f,eye:vec3f,rough:f32,f0:f32,
                count:u32,rotation:f32)->ReflectedLight {
    var sum:ReflectedLight;
    let basis=continuum_surface_frame(n);
    let wo=transpose(basis)*eye;
    if wo.z<=0. {return sum;}
    let scale=vec2f(rough*rough);
    let origin=p+.00065*geom;
    for(var k=0u;k<count;k++){
        let uv=op_qmc(k,count)+vec2f(rotation,0.);
        let h=op_vndf(wo,scale,uv);
        let wi=reflect(-wo,h);
        let d=basis*wi;
        if wi.z<=0. || dot(d,geom)<=0. {continue;}
        let f=op_schlick(vec3f(f0),dot(wo,h)).x;
        let weight=f*op_ratio(wo,wi,scale);
        sum.albedo+=weight;
        let hit=intersectMesh(origin,d,.00016,900.,false);
        if hit.tri==0u {
            sum.sky+=weight*reflected_sky(d);
            sum.fraction.x+=1.;
        }else{
            let e=reflected_hit(hit,d);
            sum.body+=weight*(1.-e.w)*e.rgb;
            sum.ground+=weight*e.w*e.rgb;
            sum.fraction.y+=1.-e.w;
            sum.fraction.z+=e.w;
        }
    }
    let norm=1./f32(count);
    return ReflectedLight(sum.sky*norm,sum.body*norm,sum.ground*norm,sum.fraction*norm,sum.albedo*norm);
}
