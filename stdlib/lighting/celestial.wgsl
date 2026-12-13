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
