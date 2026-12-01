// Follow the thickened moss lip built into rock_point, including its vertical overhangs.
fn stone_cover(p:vec3f,n:vec3f,uv:vec2f,organ:u32,lan:bool)->f32 {
    let f=.68*grain3(p*3.1)+.23*grain3(p*9.6)+.09*grain3(p*46.);
    if lan {
        let damp=smoothstep(.42,.63,grain3(p*5.3+2.1));
        return .69*damp*smoothstep(.669,.763,.30*max(0.,n.y)+.79*f+.17*(grain3(p*26.)-.5));
    }
    let a=TURN*uv.x;let k=f32(organ);
    let lip=.60+.065*sin(3.*a+k)+.043*sin(5.*a-.71*k)+.024*sin(11.*a+.7*k)
        +.044*(fb(p.xz*11.+vec2f(p.y*6.,k))-.5);
    let edge=uv.y-lip+.046*(f-.5)+.015*(grain3(p*83.)-.5);
    // Water washes hollows out of the light-facing lip, leaving islands on steep rock.
    let sluice=smoothstep(.47,.68,f+.10*(1.-n.y))*(1.-smoothstep(.13,.82,n.y));
    // Downslope tongues collect in damp joints, leaving larger exposed
    // shoulders between them. Geometry scatter and shading use this boundary.
    let joint=grain3(p*vec3f(6.8,2.1,6.8)+1.4*f);
    let margin=edge-.19*sluice+.13*(joint-.46)*(1.-smoothstep(.28,.92,n.y));
    return smoothstep(-.015,.036,margin)*(1.-.53*sluice)*smoothstep(-.06,.14,p.y);
}

// The two surviving patches of old growth sit on different joints of the shrine rock.
// Use the same chart for displaced substrate, attached rosettes and the moss boundary.
fn face_mat(uv:vec2f)->f32 {
    let left=(uv-vec2f(.385,.552))/vec2f(.019,.038);
    let shelf=(uv-vec2f(.267,.566))/vec2f(.039,.035);
    let margin=.88+.26*noise(uv*117.)+.14*(noise(uv*253.)-.5);
    return smoothstep(0.,1.,margin-min(dot(left,left),dot(shelf,shelf)));
}
fn soil_cover(p:vec3f,n:vec3f)->f32 {
    return smoothstep(.13,.47,p.y)*smoothstep(.28,.62,.53*n.y+
        1.42*(grain3(p*2.6)-.5)+.16*(grain3(p*17.)-.5));
}
