// Ridges are painted by the leeward slope. Resolve the coarse ribs on
// the face and remove the narrow marks as their projected pitch shrinks.
fn dunes(p:vec3f,n:vec3f,v:vec3f,dp:mat2x3f,shade:vec3f,sun:f32,change:vec2f)->vec3f {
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
    if leaping() && wind_detail().z>.5 {
        // Project the warped phase through the pixel footprint. Keep
        // only a single set of marks and erase them on mobilized sand.
        let drift_axis=vec3f(.86,-.27,.34);
        let bend=.93*shift+.67*grain3(vec3f(.14*p.z,.06*p.x,.19*p.y))+.21*furrow;
        let phase=7.51*(dot(p,drift_axis)+bend);
        let width=7.51*max(abs(dot(dp[0],drift_axis)),abs(dot(dp[1],drift_axis)))
                 +3.2*max(length(dp[0]),length(dp[1]));
        let dry=1.-smoothstep(.016,.33,abs(change.x)+2.*abs(change.y));
        let crests=.069*sin(phase)*(1.-smoothstep(.81,2.82,width))
                  +.021*sin(2.*phase-.6)*(1.-smoothstep(.41,1.39,width));
        let streak=grain3(vec3f(.06*s.x,.28*flow+.32*furrow,.11*p.y));
        let edge=pow(1.-saturate(dot(n,v)),4.);
        colour=shade*(1.+strength*dry*(crests+.15*(streak-.5)+.18*stroke))
            +strength*vec3f(.46,.204,.083)*edge*(.24+.76*sun)*(.55+.68*streak);
    }else if leaping() {
        // A transversely buckled ripple train. Filter each harmonic in
        // the projected travel direction, even at a grazing camera.
        let axis=vec3f(.88,-.39,.37);
        let width=max(abs(dot(dp[0],axis)),abs(dot(dp[1],axis)));
        let field_m=dot(p,axis)+1.18*shift+.38*sin(.48*p.z+.22*p.x+.69*shift);
        let phase=9.28*field_m+.72*furrow;
        let coarse=(1.-smoothstep(.14,.33,width))*sin(phase);
        let sharp=(1.-smoothstep(.072,.165,width))*sin(2.*phase-.65);
        let ridges=(1.-smoothstep(.039,.095,width))*sin(32.*field_m+1.9*shift+2.6*furrow);
        let dry=1.-smoothstep(.016,.31,abs(change.x)+2.*abs(change.y));
        let slip=smoothstep(.22,.53,n.x);
        let pattern=dry*(.176*coarse+.079*sharp+.108*ridges)*(1.-.51*slip);
        // On the lee face gravity combs the wind marks downhill. The
        // banding disappears from the freshly disturbed footprint.
        let channel=p.z+.21*p.x+1.49*shift;
        let rake=grain3(vec3f(.067*p.x,.71*channel,.137*p.y));
        let wash=grain3(vec3f(.174*p.x,2.69*channel,.076*p.y));
        let cross_m=max(abs(dp[0].z),abs(dp[1].z));
        let streak=slip*dry*((.5-rake)*.43*(1.-smoothstep(.39,.81,cross_m))
                          +(.5-wash)*.21*(1.-smoothstep(.086,.24,cross_m)));
        let rim=pow(1.-saturate(dot(n,v)),5.);
        let skyward=smoothstep(.11,.79,n.y);
        let scatter=skyward*(.26+.74*sun)*(.52+.77*rake)*rim;
        let ridge_glow=vec3f(.84,.46,.17)*scatter;
        let daylight=max(0.,dot(normalize(n+pattern*axis),key()));
        let lift=max(0.,daylight-max(0.,dot(n,key())))*sun;
        colour=colour*(1.+strength*(pattern+streak))
            +strength*(ridge_glow+.88*vec3f(1.,.51,.236)*lift);
    }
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
