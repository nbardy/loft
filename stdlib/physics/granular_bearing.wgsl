// Normal contact of a horizontal cylinder per unit length of bed.
// SI units. State = centre y, velocity y, plastic indentation, reaction N/m.
// Soil = density, packing [0,1], tangent of friction angle, cohesion (Pa).
// Response = elastic subgrade modulus (Pa/m), damping ratio, drag coefficient,
// rate at which an unloaded indentation refills (/s). Positive load is down.
//
// Strip bearing estimate. Local shear mobilises two thirds of the friction
// tangent in loose soil. Width is the projected chord, capped at a diameter.
fn strip_strength(soil:vec4f,g:f32)->vec3f {
    let factor=mix(2./3.,1.,saturate(soil.y));
    let mu=factor*clamp(soil.z,0.,1.2);
    let a=sqrt(1.+mu*mu)+mu;
    let q=exp(3.14159265*mu)*a*a;
    return vec3f(factor*soil.w,soil.x*g*q,soil.x*g*(q+1.)*mu);
}
fn cylinder_support(state:vec4f,radius:f32,mass:f32,surface:f32,
                    soil:vec4f,response:vec4f,load:f32,g:f32,dt:f32)->vec4f {
    if dt<=0. || mass<=0. || radius<=0. {return state;}
    let a=g+load/mass;
    let old=max(0.,state.z);
    let top=surface+radius;
    let free_v=state.y-dt*a;
    let free_y=state.x+dt*free_v;
    let end_depth=top-free_y;
    if end_depth<=old {
        let residual=mix(max(0.,end_depth),old,exp(-max(0.,response.w)*dt));
        return vec4f(free_y,free_v,residual,0.);
    }
    // Split the step at first touch. Damping an airborne link can leave
    // it floating indefinitely when its weight is small relative to K.
    let depth=top-state.x;
    let before=dt*saturate((old-depth)/max(1e-8,end_depth-depth));
    let h=dt-before;
    let hit_y=min(state.x,top-old);
    let elastic=max(0.,depth-old);
    let strength=strip_strength(soil,g);
    var guess=select(end_depth,depth,depth>old);
    var speed=state.y-a*before;
    var out=vec4f(0.);
    // Two Picard evaluations update the contact width and quadratic
    // resistance. The spring and dashpot are both backward Euler.
    for(var j=0u;j<2u;j++){
        let z=clamp(guess,0.,radius);
        let w=2.*sqrt(max(0.,z*(2.*radius-z)));
        let limit=w*dot(strength,vec3f(1.,max(0.,guess),w));
        let k=response.x*w;
        let c=2.*response.y*sqrt(k*mass)+response.z*soil.x*w*max(0.,-speed);
        let v=(mass*free_v+h*k*elastic)/(mass+h*(c+h*k));
        let f=k*max(0.,elastic-v*h);
        let yields=f>limit;
        let plastic_v=(mass*free_v+h*limit)/(mass+h*c);
        let trial=select(v,plastic_v,yields);
        let reaction=max(0.,min(f,limit)-c*trial);
        speed=select(free_v,trial,reaction>0.);
        let y=hit_y+h*speed;
        guess=top-y;
        let set_depth=max(old,guess-limit/max(k,1e-6));
        out=vec4f(y,speed,select(old,set_depth,yields && reaction>0.),reaction);
    }
    return out;
}
