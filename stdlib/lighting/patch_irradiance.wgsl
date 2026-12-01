// The caller supplies trace_radiance, intersect, sample_emitter, the Sobol stream
// and the VertexLight layout. Visibility, irradiance/pi and both first moments
// are static incident data. The receiver closure is evaluated at frame time.
// Both integrators use the same surface transport. The cache integrates this
// incident radiance over a sphere once, retaining both diffuse hemispheres.
fn vertex_irradiance(p:vec3f,n:vec3f,wet:bool,near_light:bool,triangle_count:u32)->VertexLight {
    var up=vec3f(0);var down=vec3f(0);var visibility=0.0;var first_moment=vec3f(0);
    let basis=leaf_basis(n);let key=419721u;
    for(var i=0u;i<128u;i++){
        let z=2*sobol(i,0u,key)-1;let az=TURN*sobol(i,1u,key);let r=sqrt(1-z*z);
        let w=basis*vec3f(r*cos(az),r*sin(az),z);
        var rho=vec3f(0);var geometry=vec4f(0);
        let origin=p+select(-n,n,z>=0)*.004;
        let L=trace_radiance(origin,w,i,key,false,wet,.005,&rho,&geometry);
        first_moment+=dot(L,vec3f(.2126,.7152,.0722))*w;up+=L*max(z,0);down+=L*max(-z,0);
        if z>0 && intersect(origin,w,55,true).id==0xffffffffu {visibility+=.015625;}
    }
    var flux=vec3f(0);var beam=vec3f(0);
    if near_light {
        // Integrate visible source solid angle once. Interpolation preserves
        // chromatic occlusion and leaves the receiver BSDF view-dependent.
        for(var j=0u;j<48u;j++){
            let it=min(triangle_count-1u,u32(sobol(j,0u,39881u)*f32(triangle_count)));
            let lamp=sample_emitter(p,it,vec2f(sobol(j,1u,39881u),sobol(j,2u,39881u)));
            let wi=normalize(lamp.delta);let origin=p+select(-n,n,dot(n,wi)>0)*.00075;
            if intersect(origin,wi,length(lamp.delta)-.0015,true).id==0xffffffffu {
                let power=lamp.radiance/max(lamp.pdf,1e-8);flux+=power;beam+=wi*dot(power,vec3f(.2126,.7152,.0722));
            }
        }
    }
    return VertexLight(vec4f(up*.03125,visibility),vec4f(down*.03125,1),vec4f(flux/48.,0),vec4f(first_moment*.03125,0),
        vec4f(beam/max(.0001,dot(flux,vec3f(.2126,.7152,.0722))),0));
}
