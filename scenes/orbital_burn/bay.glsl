uniform highp sampler2DShadow shadowMap;
float visibility(vec3 p,vec3 n,float radius) {
    // The key is directional. Look up its map in ship space so lifting
    // the ship shifts its shadow without redrawing the static hull.
    p.y-=lift;
    vec3 q=.5+.5*lightClip(p+n*.0023);
    if(any(greaterThan(abs(q.xy-.5),vec2(.495))))return 1.;
    float visible=0.;
    for(int j=-1;j<=1;j++)for(int i=-1;i<=1;i++)
        visible+=texture(shadowMap,q+vec3(vec2(i,j)*radius/2048.,-.00023));
    return visible/9.;
}
// The wall, deck and coat look up the same finite emitters. Distances
// are in hull space. Blur grows with reflection roughness and distance.
uniform vec3 eye, rightAxis, upAxis, forwardAxis;
uniform vec2 extent;
float sat(float a){return clamp(a,0.,1.);}
float box2(vec2 xy,vec2 radius,float w){
    vec2 d=abs(xy)-radius;
    return 1.-smoothstep(-w,w,max(d.x,d.y));
}
float repeatAt(float x,float span){return x-span*floor(x/span+.5);}
float lightBar(vec2 p,vec2 span,float w){
    return box2(p,span,w)*min(1.,span.x/w)*min(1.,span.y/w);
}
float noiseAt(vec2 p){
    vec3 v=fract(p.xyx*vec3(.1173,.0973,.1099));
    v+=dot(v,v.yzx+33.33);
    return fract((v.x+v.y)*v.z);
}
// Cool scattered light near the service wall. Clip the closest point
// on the ray to the deck to avoid a halo bleeding through the floor.
vec3 scatter(vec3 o,vec3 d,float end){
    vec3 a=o-vec3(4.7,.35,-.28);
    float t=clamp(-dot(d,a),0.,end);
    vec3 r=(a+t*d)*vec3(.43,.76,.54);
    float mist=exp(-dot(r,r))*smoothstep(0.,3.7,t);
    return vec3(.062,.102,.155)*mist;
}
vec3 bay(vec3 point,vec3 ray,float spread){
    // Floor and sidewall meet inside a rough reflection footprint. Give
    // both sides the same seam radiance before ramping to the next light.
    const vec3 seam=vec3(.068,.082,.098);
    vec3 wall=mix(vec3(-9.,floorY,-12.),vec3(9.,6.,12.),step(vec3(0.),ray));
    vec3 farPlane=(wall-point)/(ray+vec3(1e-7));
    float t=min(min(farPlane.x,farPlane.z),farPlane.y);
    vec3 p=point+ray*t;
    float w=.012+spread*t;
    // The far field has a broad gradient under the narrow luminaires.
    // This gives differently tilted plates a readable horizon even when
    // neither of them catches a direct specular highlight.
    float horizon=exp(-4.6*ray.y*ray.y);
    vec3 c=vec3(.005,.008,.012);
    if(t==farPlane.y){
        if(ray.y<0.){
            float track=lightBar(vec2(abs(p.x)-1.94,p.z),vec2(.047,7.),w);
            float spill=exp(-.68*abs(p.x+1.6)-.32*abs(p.z+.89));
            vec2 gap=vec2(9.,12.)-abs(p.xz);
            float blend=smoothstep(0.,.02+w/max(.065,-ray.y),min(gap.x,gap.y));
            vec3 bounce=vec3(.031,.038,.047)*(.78+.5*horizon)+track*vec3(.049,.058,.064)
                +vec3(.072,.018,.011)*spill+vec3(.023,.038,.058)*smoothstep(.4,4.,p.x);
            return mix(seam,bounce,blend);
        }
        // Soft boxes run the length of the inspection pit.
        float x=abs(abs(p.x)-3.7);
        c+=vec3(.126,.152,.191)*(.58+.43*ray.y);
        c+=vec3(.31,.39,.49)*lightBar(vec2(x,p.z),vec2(2.15,8.),w);
        c+=vec3(3.06,3.56,4.13)*lightBar(vec2(x,p.z),vec2(.71,6.85),w);
        c+=vec3(1.74,1.63,1.5)*lightBar(vec2(abs(p.x)-.84,p.z),vec2(.105,5.2),w);
        return c;
    }
    float h=t==farPlane.x?p.z:p.x;
    float deck=p.y-floorY;
    c+=mix(vec3(.032,.042,.057),vec3(.093,.121,.158),smoothstep(.04,4.1,deck));
    // Broad side portal and longitudinal service lights. These break
    // the repetitive wall rhythm in reflections on the engine fairing.
    float inset=abs(p.x+9.)<.001?1.:0.;
    c+=inset*vec3(.253,.281,.309)*lightBar(vec2(h+1.23,deck-2.26),vec2(5.8,.93),w+.42);
    c+=inset*vec3(1.28,1.35,1.46)*lightBar(vec2(h+1.14,deck-2.06),vec2(6.64,.082),w+.04);
    c+=vec3(.27,.33,.39)*lightBar(vec2(h,deck-3.95),vec2(8.4,.27),w+.14);
    c+=vec3(.083,.088,.10)*horizon;
    float u=repeatAt(h,3.75);
    float level=p.y-floorY;
    float stile=box2(vec2(u,level-2.8),vec2(.23,3.99),w);
    float panel=box2(vec2(u,level-2.6),vec2(1.62,2.),w);
    c+=(.32+.68*panel)*(1.-.72*stile)*vec3(.036,.049,.073);
    // Clerestory and louvres behind the parked ship.
    vec3 windowLight=ray.x>0.?vec3(.52,.74,1.):vec3(.78,.85,1.);
    c+=windowLight*(.13*lightBar(vec2(u,level-4.5),vec2(1.52,1.7),w)
                  +1.35*lightBar(vec2(u,level-4.92),vec2(1.32,.12),w));
    c+=windowLight*.24*lightBar(vec2(u,level-3.25),vec2(1.08,.045),w);
    if(t==farPlane.x){
        vec3 side=ray.x>0.?vec3(.37,.65,1.):vec3(1.,.75,.49);
        float lamp=.17+.83*step(.35,fract(.54+floor((h+1.875)/3.75)*.382));
        c+=side*lamp*1.76*lightBar(vec2(u-.42,level-2.62),vec2(.088,.86),w);
        c+=side*lamp*.71*lightBar(vec2(u-.15,level-2.62),vec2(.036,.86),w);
        c+=side*lamp*.055*exp(-.37*dot(vec2(u,level-2.2),vec2(u,level-2.2)));
    } else {
        float door=lightBar(vec2(h,level-2.2),vec2(5.6,2.1),w);
        c*=1.-.64*door;
        c+=vec3(.21,.43,.7)*door*exp(-.58*level);
        // A broad window behind the drives gives the metal a sky line.
        // Evaluate its angular spread at the same roughness as the bay.
        if(ray.z<0.) {
            float band=level-.98-.088*h+.009*h*h;
            float limb=lightBar(vec2(h,band),vec2(5.56,.085),w);
            float ocean=1.-smoothstep(-.02-w,.02+w,band);
            c+=door*(vec3(.078,.18,.39)+vec3(.31,.49,.74)*ocean+
                     vec3(.39,.83,1.87)*exp(-abs(band)/(.36+w)));
            c+=vec3(1.3,2.23,3.24)*limb;
        }
        c+=vec3(1.4,2.,3.2)*lightBar(vec2(abs(h)-5.63,level-2.1),vec2(.054,2.06),w);
    }
    // Each bay is braced at the top and separated by a dark pier.
    float rib=abs(u+.19-.24*max(0.,level-1.8));
    float pier=lightBar(vec2(rib,level-3.),vec2(.14,2.76),w);
    float stepLight=lightBar(vec2(rib-.158,level-3.58),vec2(.017,1.39),w);
    c=mix(c,vec3(.005,.009,.014),.85*pier);
    c+=stepLight*vec3(.074,.094,.106);
    c*=1.-.5*lightBar(vec2(0.,level-1.37),vec2(4.,.089),w);
    float power=step(.6,fract(floor((h+1.875)/3.75)*.618+.19));
    c+=power*vec3(.65,.29,.1)*lightBar(vec2(u+1.23,level-.75),vec2(.139,.033),w);
    c+=vec3(.082,.11,.132)*box2(vec2(u+.89,level-1.96),vec2(.36,.174),w);
    float beam=lightBar(vec2(u,level-.38),vec2(.45,.019),w);
    c+=vec3(1.04,.083,.026)*beam;
    // Shaded lower service gallery. A single long fascia spans several
    // bays. Gaps between the kick plates give the reflections a scale.
    float face=box2(vec2(h,deck-.48),vec2(11.8,.24),w);
    float post=lightBar(vec2(repeatAt(h,.625),deck-.72),vec2(.023,.38),w);
    float handrail=lightBar(vec2(h,deck-1.1),vec2(11.8,.014),w);
    float pipe=lightBar(vec2(h,deck-.83),vec2(11.8,.016),w);
    c*=1.-.52*max(face,max(post,max(handrail,pipe)));
    c+=vec3(.11,.146,.18)*lightBar(vec2(h,deck-.71),vec2(11.8,.008),w);
    c+=vec3(.44,.3,.172)*lightBar(vec2(repeatAt(h,.625),deck-.71),vec2(.067,.014),w);
    c*=1.-.33*lightBar(vec2(repeatAt(h,.3125),deck-.27),vec2(.107,.084),w);
    c+=vec3(.032,.002,.0005)*exp(-5.*abs(level-.38));
    if(t==farPlane.x && ray.x>0.) {
        vec2 offset=vec2(h+.61,level-2.15);
        // A single warm horizontal work lamp gives the wet deck a long
        // reflected highlight. The chrome sees this same patch at grazing.
        vec2 lens=vec2(offset.x,abs(offset.y)-.088);
        float bars=lightBar(lens,vec2(.424,.034),w);
        c+=vec3(8.3,6.45,4.82)*bars;
        c+=vec3(.19,.148,.117)*exp(-.87*dot(offset,offset));
        float rail=level-2.84-.17*h;
        c+=vec3(.086,.121,.166)*lightBar(vec2(h,rail),vec2(11.,.041),w);
        c+=vec3(.035,.058,.086)*lightBar(vec2(h,rail-.23),vec2(11.,.12),w);
    }
    return mix(seam,c,smoothstep(0.,w+.02,deck));
}
vec3 printLight(vec3 x){
    x=max(x-.0015,0.);
    vec3 a=clamp((x*(2.51*x+.03))/(x*(2.43*x+.59)+.14),0.,1.);
    return pow(a,vec3(.465));
}
