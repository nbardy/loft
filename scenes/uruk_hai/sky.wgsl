// A warm clearing above cold leaf cover. The right opening rims the hair.
fn fieldLight(n:vec3f,r:vec3f,rough:f32)->FieldLight {
    let fill=mix(vec3f(.089,.067,.054),vec3f(.246,.397,.496),smoothstep(-.91,.86,n.y));
    let up=smoothstep(-.3,.73,r.y);
    let canopy=mix(vec3f(.073,.054,.04),vec3f(.245,.383,.393),up);
    let gap=pow(saturate(dot(r,normalize(vec3f(.49,.67,.43)))),mix(34.,4.,rough));
    let card=exp(-sq((r.y-.27)/(.065+.24*rough)))*smoothstep(-.1,.41,r.z);
    let sky=canopy+vec3f(.62,.91,1.12)*(gap+.38*card);
    return FieldLight(vec3f(2.39,2.175,1.881),.23,vec3f(.85,.43,-.91),vec3f(2.27,2.079,1.594),fill,sky);
}
fn localRadiance(p:vec3f,v:vec3f,c:Coat,id:f32,l:vec3f,vis:f32,ao:f32)->vec3f {
    // Thin aerial scatter lifts the layers farther from the camera while
    // leaving the muzzle and the cavities at the front in deep shadow.
    let mist=vec3f(.0048,.0071,.0082)*saturate((.94-dot(p,v))*.685);
    let wrap=saturate((dot(c.n,l)+.66)/1.66);
    if id==1. {
        return mist+c.color*vec3f(.381,.137,.083)*wrap*(.22+.78*ao)*(1.-.58*vis);
    }
    if id==2. {return c.color*.059;}
    if id==5. {
        let flank=pow(1.-saturate(dot(c.n,v)),3.);
        return mist+vec3f(.042,.038,.031)*flank*ao*saturate(.6+.41*c.n.x);
    }
    return mist;
}
// Out-of-focus leaf gaps. The windbreak on the right is darker than the clearing.
fn ground(rd:vec3f,uv:vec2f)->vec3f {
    let p=vec3f(uv.xy,2.917);
    let nearTree=grain3(p*vec3f(15.4,1.8,3.7));
    let hedge=.69*grain3(p*vec3f(8.8,6.1,6.7))+.31*grain3(p*19.5);
    let sun=exp(-7.*sq(uv.x+.294)-4.32*sq(uv.y-.478));
    let haze=.18+.29*smoothstep(-.39,.211,uv.y);
    let gap=smoothstep(.23,.81,.48*nearTree+.32*hedge+.24*sun+.31*uv.y);
    let woods=mix(vec3f(.002,.006,.009),vec3f(.077,.138,.105),hedge);
    let air=mix(woods,vec3f(.328,.451,.386),gap)*haze;
    var leak=0.;
    for(var k=0;k<26;k++){
        let i=u32(k)*11u;
        let center=vec2f(rnd(i+13u)-.5,rnd(i+7u)*.69-.126);
        let blur=.019+.083*rnd(i+3u);
        let dd=length(uv-center)/blur;
        leak+=(1.-smoothstep(.51,1.33,dd))*(.05+.18*rnd(i+19u));
    }
    return air+vec3f(.554,.499,.293)*sun*(leak+.241*hedge)
           +vec3f(.181,.271,.322)*exp(-18.*sq(uv.y-.211)-12.*sq(uv.x-.44));
}
