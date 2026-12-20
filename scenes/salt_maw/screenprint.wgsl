// Turn the radiance of the same 3D scene into a small set of ink densities.
// The plate is cut on two fixed diagonals. Sky receives paper grain only.
fn drypoint(color:vec3f,uv:vec2f,grad:vec2f,coverage:f32,edition:f32)->vec3f {
    let lum=dot(color,vec3f(.25,.65,.10));
    let p=uv*920.;
    let paper=grain3(vec3f(p*.47,2.7))-.5;
    let brush=grain3(vec3f(p*vec2f(.018,.075),6.4))-.5;
    let h=dot(p,vec2f(.38,.92))+.93*brush+.29*paper;
    let k=dot(p,vec2f(-.69,.72))+.78*brush;
    let stroke=smoothstep(.21,.8,sin(h*1.42));
    let crosscut=smoothstep(.35,.95,sin(k*1.25));
    let amount=coverage*(1.-smoothstep(.29,.75,lum));
    let hatch=amount*(.058*(stroke-.32)+.038*crosscut*(1.-smoothstep(.18,.35,lum)));
    let pigment=clamp(lum+.035*paper+.064*brush-hatch,0.,1.);
    var ink=vec3f(.095,.069,.07);
    ink=mix(ink,vec3f(.254,.134,.096),smoothstep(.145,.18,pigment));
    ink=mix(ink,vec3f(.57,.196,.105),smoothstep(.265,.316,pigment));
    ink=mix(ink,vec3f(.822,.382,.166),smoothstep(.39,.49,pigment));
    ink=mix(ink,vec3f(.89,.617,.32),smoothstep(.565,.63,pigment));
    ink=mix(ink,vec3f(.91,.809,.589),smoothstep(.715,.776,pigment));
    ink=mix(ink,vec3f(.996,.939,.79),smoothstep(.84,.91,pigment));
    let contour=smoothstep(.09,.51,length(grad))*coverage;
    let woodcut=mix(mix(color,ink,.88),vec3f(.14,.058,.056),.43*contour);
    let charcoal=vec3f(.19,.16,.14)+vec3f(.83,.76,.63)*smoothstep(.11,.78,pigment-.26*contour);
    return mix(color,mix(woodcut,charcoal,saturate(edition-1.)),saturate(edition));
}
