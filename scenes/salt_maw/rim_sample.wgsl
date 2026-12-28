// Positions on the inner roll, measured by mouth_section.wgsl. A strand
// passes freely down the middle or rides the sector which intercepted it.
struct Rim {
    tip:vec3f,
    ray:vec3f,
    axis:vec3f,
    radius:f32,
    offset:f32,
    mean_radius:f32,
}

fn rim_sector(angle:f32,t:f32)->Rim {
    let tick=u32(12.*t);
    let f=fract(12.*t);
    let k=2u*tick;
    let lip=mix(Aperture[k],Aperture[k+2u],f);
    let axis=normalize(mix(Aperture[k+1u].xyz,Aperture[k+3u].xyz,f));
    let base=626u+80u*tick;
    let a=base+u32(angle)%80u;
    let b=base+(u32(angle)+1u)%80u;
    let edge=mix(mix(Aperture[a].xy,Aperture[a+80u].xy,f),
                 mix(Aperture[b].xy,Aperture[b+80u].xy,f),fract(angle));
    // The measured section uses world Z and an XY perpendicular. Invert
    // that projection, including a lateral component of the spine axis.
    let theta=(angle-80.)*(6.28318530718/80.);
    let x=cos(theta);
    let z=sin(theta);
    let along=axis.xy/max(.00001,dot(axis.xy,axis.xy));
    let ray=vec3f(vec2f(-along.y,along.x)*x-along*(axis.z*z),z);
    let tip=lip.xyz+ray*edge.x+vec3f(along,0.)*edge.y;
    return Rim(tip,normalize(ray),axis,edge.x,edge.y,lip.w);
}

// x is signed radial miss, y is lead, z is the angular address and
// w is equivalent aperture radius. A positive lead is still in front.
fn rim_distance(p:vec3f,t:f32)->vec4f {
    let k=2u*u32(12.*t);
    let f=fract(12.*t);
    let q=p-mix(Aperture[k].xyz,Aperture[k+2u].xyz,f);
    let axis=normalize(mix(Aperture[k+1u].xyz,Aperture[k+3u].xyz,f));
    let section=vec2f(dot(q.xy,vec2f(-axis.y,axis.x)),q.z);
    let r=length(section);
    var angle=80.;
    if r>0. {angle+=atan2(section.y,section.x)*(80./6.28318530718);}
    let edge=rim_sector(angle,t);
    let lead=dot(q,axis)-edge.offset*smoothstep(0.,max(.1,edge.radius),r);
    return vec4f(r-edge.radius,lead,angle,edge.mean_radius);
}
