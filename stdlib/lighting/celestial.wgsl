// Unit sphere centered one unit from a distant observer. Its apparent
// angular radius is asin(radius). Return the outward normal and coverage.
fn skySphere(rd:vec3f,axis:vec3f,radius:f32,softness:f32)->vec4f {
    let z=dot(rd,axis);
    let edge=sqrt(max(0.,1.-radius*radius));
    let z0=z-sqrt(max(0.,z*z-edge*edge));
    let n=rd*z0-axis;
    return vec4f(n*inverseSqrt(max(dot(n,n),1.e-12)),smoothstep(edge-softness,edge+softness,z));
}
// Each star has a direction in the world and a finite footprint. Sparsity
// keeps the tiny disk population from competing with polished surfaces.
fn nightPoints(rd:vec3f)->vec3f {
    let p=rd*254.;
    let cell=floor(p);
    let h=lattice(vec3i(cell));
    let shift=vec3f(.2)+.6*fract(vec3f(19.7,43.1,237.9)*h);
    let w=fract(p)-shift;
    let point=exp(-109.*dot(w,w))*smoothstep(.675,1.,h);
    let intensity=.44+3.9*pow(h,53.);
    let glitter=mix(vec3f(.67,.82,1.),vec3f(1.,.89,.71),shift.z);
    return glitter*point*intensity;
}
fn nightVeil(rd:vec3f)->vec3f {
    let veil=grain3(rd*6.)+.37*grain3(rd*14.)+.15*grain3(rd*52.);
    return vec3f(.00077,.00127,.00255)*(.33+veil);
}
fn nightSky(rd:vec3f)->vec3f {
    return nightVeil(rd)+nightPoints(rd);
}
// Common spherical light boundary for a rough reflected footprint.
// Use the same world directions as the visible primary disk.
fn diskLight(r:vec3f,axis:vec3f,radius:f32,rough:f32,lit:vec3f,sky:vec3f)->vec3f {
    let x=dot(r,axis)-sqrt(max(0.,1.-radius*radius));
    let spread=.008+rough*rough*.94;
    return mix(sky,lit,smoothstep(-spread,spread,x));
}

// Optical path from a unit sphere through a shell of relative thickness h,
// in vertical path lengths. Rationalizing the near root prevents cancellation
// at the zenith and caps the path at the tangent, even for a very thin shell.
fn shellAirMass(nv:f32,h:f32)->f32 {
    let v=saturate(nv);
    return (2.+h)/(sqrt(v*v+h*(2.+h))+v);
}
// A single homogeneous layer. extinction is vertical optical depth in RGB,
// source is the in-scattered radiance approached at high optical depth.
fn shellLight(surface:vec3f,source:vec3f,extinction:vec3f,airMass:f32)->vec3f {
    return mix(source,surface,exp(-extinction*airMass));
}
// Inertial stellar band. Share the same three noise octaves between the
// emissive core and an intervening dust lane. Stars are sampled separately.
fn stellarDust(r:vec3f)->vec3f {
    let wide=grain3(r*3.1)-.5;
    let cloud=grain3(r*13.8)-.5;
    let wisps=grain3(r*53.)-.5;
    let gas=wide+.52*cloud+.24*wisps;
    let d=r.x+.32*r.y-.11*gas-.053;
    let band=exp(-7.5*abs(d));
    let lane=exp(-58.*abs(d-.038-.043*cloud-.016*wisps));
    let stars=band*(1.-.62*lane)*max(.06,.84+1.24*gas);
    return vec3f(.0017,.0028,.0058)*(.92+.67*gas)
         +mix(vec3f(.008,.016,.034),vec3f(.026,.017,.013),saturate(.38+1.4*wide))*stars;
}

// Project a ray cone onto the sphere returned by skySphere. The slant
// range is (1-r²)/(z+r*nv) instead of 1, a large difference in low
// orbit. At tangency use the finite chord subtended by one footprint.
fn skyFootprint(z:f32,radius:f32,nv:f32,cone:f32)->f32 {
    let range=(1.-radius*radius)/max(1.e-7,z+radius*nv);
    let width=max(0.,cone)*range/radius;
    return width*inverseSqrt(max(1.e-12,max(nv*nv,.5*width)));
}
