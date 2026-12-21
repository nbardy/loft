// Ridges are painted by the leeward slope. Resolve the coarse ribs on
// the face and remove the narrow marks as their projected pitch shrinks.
fn dunes(p:vec3f,n:vec3f,v:vec3f,dp:mat2x3f,shade:vec3f,sun:f32)->vec3f {
    let field=country_settings();
    let strength=wind_detail().x;
    if strength<=0. {return shade;}
    let mask=smoothstep(38.5,45.,p.z)*(1.-smoothstep(68.,79.,p.z))*saturate(field.x);
    let surface=smoothstep(.012,.74,p.y+.25);
    let shift=grain3(vec3f(p.xz*.116,2.41));
    let wind=vec2f(1.,.247);
    let s=vec2f(dot(p.xz,wind),dot(p.xz,vec2f(-wind.y,1.)));
    let furrow=grain3(vec3f(s*vec2f(.31,1.57),4.2));
    let flow=s.y+.66*shift+.143*sin(.89*s.x+3.1*shift)+.073*furrow;
    let along=normalize(vec2f(-wind.y,1.));
    let footprint=max(abs(dot(dp[0].xz,along)),abs(dot(dp[1].xz,along)));
    let grain=grain3(vec3f(.74*s.x,13.47*flow,2.7));
    let cut=grain3(vec3f(.42*s.x,6.37*flow,.61));
    let fine=(1.-smoothstep(.031,.105,footprint))*(grain-.5);
    let broken=(1.-smoothstep(.093,.277,footprint))*(cut-.5);
    let drift=sin(25.1*flow+3.2*furrow+.2*s.x);
    let weight=1.-smoothstep(.08,.167,footprint);
    let strata=(.28*furrow+.37*shift+.35*cut);
    let lee=1.-smoothstep(-.32,.23,dot(n,key()));
    let stroke=(.81*broken+fine*.61+.165*drift*weight)*(.51+.57*lee);
    let normal=normalize(n+vec3f(-.24,.11,.85)*stroke*.56);
    let sunlit=max(0.,dot(normal,key()))*sun;
    let ambient=vec3f(.183,.063,.023)*(.81+.47*strata+.12*furrow);
    let key_fill=vec3f(1.62,.712,.237)*(.54+.85*strata);
    let red=(ambient+key_fill*sunlit)*(.94+stroke+.17*furrow);
    var colour=shade*(1.+.27*strength*stroke*surface);
    if mask>0. {
        let shape=ridge_line(p.xz,field.y);
        let fall=abs(p.z-shape.x);
        let top=exp(-1.7*fall*fall);
        let edge=pow(1.-saturate(dot(n,v)),3.);
        let grit=.73+.57*furrow+.61*broken+.38*fine;
        let blade=vec3f(1.74,1.06,.387)*(.18+.71*edge)*top;
        let bounce=vec3f(.25,.119,.036)*edge;
        let lit=red+(blade+bounce)*grit*(.59+.41*sun);
        colour=mix(colour,lit,mask*saturate(strength));
    }
    return max(colour,vec3f(0));
}
