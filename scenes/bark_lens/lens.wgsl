{{NOISE}}
{{BARK}}

@vertex fn screen(@builtin(vertex_index) i:u32)->@builtin(position) vec4f {
    return vec4f(array(vec2f(-1,-1),vec2f(3,-1),vec2f(-1,3))[i],0,1);
}

fn specimen(xy:vec2f,fp:f32,curve:f32,seed:u32,mode:u32,sun:vec3f)->vec3f {
    // Fern Bank trunk_code(.20,8.) = 0xd0cc. Keep its rest chart fixed
    // while bending the sheet. For a vertical trunk U=.25 faces +Z.
    let radius=.20;
    let s=xy.x*curve/radius;
    if abs(s)>=1. {return vec3f(.006);}
    let z=sqrt(1.-s*s);
    let n=vec3f(s,0,z);
    var arc=xy.x;
    if abs(s)>.0001 {arc*=asin(s)/s;}
    let p=vec3f(xy.x,1.5+xy.y,radius-xy.x*s/(1.+z));
    let uv=vec2f(fract(.25+arc/(6.28318530718*radius)),p.y/8.);
    // As in Fern Bank's patch_at, take the square root of projected
    // area, with a floor of half the major footprint at grazing angles.
    let pixel=fp*max(inverseSqrt(z),.5/z);
    var b:TreeBark;
    if {{FIBRES}}()>.5 {b=fibrous_bark(p,n,vec3f(0,1,0),uv,radius,8.,pixel,seed+0xd0ccu,true);}
    else {b=tree_bark(p,n,vec3f(0,1,0),uv,radius,8.,pixel,seed+0xd0ccu);}
    switch mode {
        case 1u: {return b.albedo;}
        case 2u: {return .5+.5*b.normal;}
        case 3u: {return vec3f(b.rough);}
        case 4u: {return vec3f(b.cavity);}
        case 5u: {return vec3f(b.moss);}
        default: {}
    }
    let h=normalize(sun+vec3f(0,0,1));
    let f=.034+.966*pow(1.-h.z,5.);
    let nl=saturate(dot(b.normal,sun));
    let nh=saturate(dot(b.normal,h));
    let dv={{GGX_DV}}(nh,max(.011,b.normal.z),nl,b.rough);
    let key=2.6*nl*smoothstep(-.10,.10,dot(n,sun))*sqrt(b.cavity);
    let direct=key*((1.-f)*b.albedo+vec3f(3.14159265*f*dv));
    let sky=vec3f(.195,.231,.282)*(1.+.52*b.normal.y);
    return direct+sky*b.cavity*(b.albedo+vec3f(.018));
}

@fragment fn plate(@builtin(position) pos:vec4f)->@location(0) vec4f {
    let size=vec2f(frame.size.xy);
    let lens={{LENS}}();
    let mode=u32(round({{READING}}()));
    let yaw=radians(lens.z);
    let sun=normalize(vec3f(sin(yaw),.268,cos(yaw)));
    let pitch=lens.x/size.x;
    var light=vec3f(0.);
    for(var i=0u;i<4u;i++) {
        let offset=.5*vec2f(vec2u(i%2u,i/2u))-.25;
        let xy=(pos.xy+offset-.5*size)*vec2f(pitch,-pitch);
        light+=.25*specimen(xy,.5*pitch,lens.w,u32(round(lens.y)),mode,sun);
    }
    if mode==0u {return vec4f({{DISPLAY}}(light),1.);}
    return vec4f(light,1.);
}
