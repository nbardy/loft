// The same angular disc that occulted the stars lights the metal. Secondary
// rays already sample the BRDF and test visibility, so this low-frequency
// approximation needs neither fill cards nor a second cosine or Fresnel.
// Convolve the brighter tangent with the outgoing ray cone at constant energy.
fn earthReturn(ray:CineRay)->vec3f {
    let mu=dot(ray.d,planetAxis);
    let h=(mu-planetCos)*inverseSqrt(1.-planetCos*planetCos);
    let width=sqrt(.024*.024+ray.spread*ray.spread);
    let disk=smoothstep(-width,width,h);
    let limb=(.024/width)*exp(-h*h/(width*width));
    let dayEdge=saturate(.5+.5*dot(ray.d,sunDir));
    return disk*vec3f(.022,.047,.084)+limb*(.32+dayEdge)*vec3f(.048,.132,.26);
}

// Only the jets supplement the existing transport from the incandescent
// quartz, work lights and registry bar. The exhaust is volumetric, with no
// emitter faces in the BVH. Integrate its projected widths in two sections,
// testing each against the actual fins, ribs and nacelle. The near section
// lights the nozzle and the longer cooling tail grazes the open petal edges.
fn exhaustReturn(hit:CineVertex,a:Alloy,v:vec3f,u:vec2f,coat:f32)->vec3f {
    let p=hit.p;
    let flow=select(.78,.22+.92*Lens[10].x,flying);
    let reach=1.-smoothstep(.1,.94,p.z);
    if reach<=0. {return vec3f(0.);}
    var energy=vec3f(0.);
    for(var side=0u;side<2u;side++){
        let axis=vec2f(select(-1.214,1.214,side==1u),-.033);
        let radial=vec3f(p.xy-axis,0.);
        if dot(radial,radial)<.00001 {continue;}
        let along=vec3f(0.,0.,1.);
        energy+=bounceCard(hit,a,v,u,vec3f(axis,-.798),radial,along,
            vec2f(.35,.068),vec3f(20.,7.2,1.65),coat);
        energy+=bounceCard(hit,a,v,vec2f(1.-u.y,u.x),vec3f(axis,-1.815),radial,along,
            vec2f(.667,.107),vec3f(4.8,1.32,.21),coat);
    }
    return energy*flow*reach;
}

// The forward hemisphere of the pod reflects space. Its rolled edge can
// still see the bright near arc of the cloud deck. Integrate that arc as an
// extended strip, with one visibility ray uniformly sampled in solid angle
// (dOmega = dAzimuth dMu). Pin its azimuth to the hull, never the camera.
fn cloudReturn(hit:CineVertex,a:Alloy,v:vec3f,u:vec2f,under:f32)->vec3f {
    let across=normalize(planetAxis*planetAxis.x-vec3f(1.,0.,0.));
    let along=cross(across,planetAxis);
    let mid=planetCos+.09;
    let sine=sqrt(1.-mid*mid);
    let center=mid*planetAxis+sine*across;
    if dot(hit.ng,center)<=0. || dot(a.normal,center)<=0. {return vec3f(0.);}
    let phi=1.44*(u.x-.5);
    let mu=planetCos+.18*u.y;
    let l=mu*planetAxis+sqrt(1.-mu*mu)*(cos(phi)*across+sin(phi)*along);
    if dot(hit.ng,l)<=0. {return vec3f(0.);}
    let vis=toSky(hit.p+hit.epsilon*hit.ng,l,8.);
    let energy=vec3f(.435,.832,1.47)*(1.44*.18)*Lens[14].y;
    return vis*under*metalStrip(a,v,center,energy,along,.72*sine,.09/sine);
}
