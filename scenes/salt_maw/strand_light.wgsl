{{SAND_COLUMN}}

fn far_depth(p:vec3f)->f32 {
    if frame.eye.w>=6.625 || {{COUPLING}}()<=0. {return 0.;}
    let q=sand_cell(p);
    if any(q.xy<vec2f(0.)) || any(q.xy>=vec2f(127.)) {return 0.;}
    let i=sand_index(vec3u(vec2u(q.xy),127u));
    let f=fract(q.xy);
    return mix(mix(SandDepth[i],SandDepth[i+1u],f.x),
               mix(SandDepth[i+128u],SandDepth[i+129u],f.x),f.y);
}

// The additive target carries two ochre primaries, depth and area.
// Nonnegative least squares, including the two boundary rays.
fn sand_basis(rgb:vec3f)->vec2f {
    let a=vec3f(.223,.078,.026);
    let b=vec3f(1.38,.74,.289);
    let x=dot(rgb,vec3f(12.311637,-18.99047,-10.163015));
    let y=dot(rgb,vec3f(-1.2667694,3.0853429,1.6089554));
    if x<0. {return vec2f(0.,dot(rgb,b)/dot(b,b));}
    if y<0. {return vec2f(dot(rgb,a)/dot(a,a),0.);}
    return vec2f(x,y);
}

fn strand_light(p:vec3f,mu:f32,sky:f32,beam:f32)->vec2f {
    let depth=curtain_depth(p);
    let total=max(depth,far_depth(p));
    let sun=vec3f(2.97,2.23,1.51);
    let ambient=vec3f(.181,.107,.061);
    // Sun is irradiance / pi. The phase integrates to 4*pi. The
    // jaw and the airborne dust occlude both solar contributions.
    let source=sky*ambient+.25*sun*beam*column_return(depth,total,mu);
    return sand_basis(SAND_OMEGA*source);
}
