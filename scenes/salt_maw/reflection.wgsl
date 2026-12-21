fn reflected_hit(h:MeshHit,d:vec3f)->vec4f {
    let a=bvhRow(h.tri);
    let b=bvhRow(h.tri+1u);
    let c=bvhRow(h.tri+2u);
    let p=bitcast<vec3f>(a.xyz);
    let ab=bitcast<vec3f>(b.xyz)-p;
    let ac=bitcast<vec3f>(c.xyz)-p;
    let land=select(0.,1.,a.w>=150721u && a.w<200322u);
    if dot(cross(ac,ab),d)>=0. {return vec4f(0.,0.,0.,land);}
    let w=vec3f(1.-h.uv.x-h.uv.y,h.uv);
    let e=w.x*SurfaceMap[a.w].outgoing.rgb+w.y*SurfaceMap[b.w].outgoing.rgb+w.z*SurfaceMap[c.w].outgoing.rgb;
    return vec4f(e,land);
}
fn finite_sun(local:mat3x3f,v:vec3f,axis:vec3f,radius:f32,rough:f32,f0:f32)->vec3f {
    let disc_area=1.-cos(radius);
    let basis=continuum_surface_frame(axis);
    let eye=local*v;
    var energy=vec3f(0.);
    let count=select(12u,1u,disc_area<1.e-7);
    for(var i=0u;i<count;i++){
        let k=op_qmc(i,count);
        let z=1.-disc_area*k.y;
        let a=k.x*6.2831853;
        let l=local*basis*vec3f(sqrt(max(0.,1.-z*z))*vec2f(cos(a),sin(a)),z);
        energy+=max(0.,l.z)*continuum_smooth_ggx_lobe(eye,l,rough,vec3f(f0));
    }
    // In this stage matte white facing the disk is exposed at three.
    // Scale the matching specular irradiance by pi before the BRDF.
    return vec3f(2.97,2.23,1.51)*3.14159265*energy/f32(count);
}
fn exit_layer(base:vec3f,substrate:vec3f,absorb:f32,amount:f32)->vec3f {
    // The transported field is already coloured by the bulk tissue.
    // Apply only the local fluctuation in optical depth on its way out.
    let ratio=clamp((base+.034)/(substrate+.034),vec3f(.16),vec3f(1.7));
    return pow(ratio,vec3f(1.43,1.29,1.15)*amount)*exp(-amount*absorb*vec3f(.49,.38,.31));
}
