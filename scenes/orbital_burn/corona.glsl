// Hull coordinates. xyz = resident position, w = instantaneous glow.
uniform vec4 coals[16];

// Convex lathe in mesh.js. Trace the chord to the opposite wall or the
// end plate, whichever comes first. The radial gap is concave along a ray.
float hvGap(vec3 p) {
    float u=(-p.z-1.354)/.845;
    return .433-u*(.075+.264*u)-length(p.xy);
}
float hvChord(vec3 p,vec3 ray) {
    float cap=ray.z>0. ? -1.354 : -2.127;
    float hi=min(1.18,abs(cap-p.z)/max(abs(ray.z),1.e-6));
    float lo=0.,a=max(0.,hvGap(p)),b=hvGap(p+hi*ray);
    if(b>=0.) return hi;
    for(int i=0;i<7;i++) {
        float s=.5*(lo+hi),g=hvGap(p+s*ray);
        if(g>0.) { lo=s; a=g; }
        else { hi=s; b=g; }
    }
    return mix(lo,hi,a/max(a-b,1.e-7));
}

// Four corners of an xy cell at once. The integer lattice follows the
// gas, so the grain stays coherent as the camera orbits or time stops.
vec4 hvHash(vec4 x) {
    x=fract(x*.1031);
    x*=x+33.33;
    return fract(x*(x+x));
}
float hvNoise(vec3 p) {
    vec3 f=fract(p);
    f=f*f*(3.-2.*f);
    vec4 cell=dot(floor(p),vec3(1.,57.,113.))+vec4(0.,1.,57.,58.);
    vec4 h=mix(hvHash(cell),hvHash(cell+113.),f.z);
    vec2 r=mix(h.xz,h.yw,f.x);
    return mix(r.x,r.y,f.y);
}

vec4 hotChamber(vec3 p,vec3 view,float t) {
    vec3 ray=-view;
    float depth=hvChord(p,ray);
    float ds=depth/16.;
    vec3 radiance=vec3(0.);
    float trans=1.;
    // Rolling convection cells shear in the direction of the exhaust.
    // Soft extinction keeps dark windows between the rising sheets.
    for(int j=0;j<16;j++) {
        vec3 q=p+ray*((float(j)+.5)*ds);
        float wall=smoothstep(0.,.062,hvGap(q));
        q.z+=1.75;
        vec3 eddy=sin(q.yzx*17.+vec3(.56,-.73,.43)*t);
        q+=.043*eddy+.016*sin(39.*q.zxy+eddy.yzx+.95*t);
        q.z+=.065*t;
        float fuel=hvNoise(q*6.1);
        float folds=hvNoise(q.zxy*16.3+eddy*.28);
        float flame=smoothstep(.39,.79,.65*fuel+.35*folds);
        // The narrow luminous reaction front follows the folds. Resolve
        // the short scales only where the mixture can burn.
        float ember=0.;
        if(flame>.07){
            float ash=hvNoise(q*61.+1.3*eddy);
            float grain=hvNoise(q.yzx*147.+ash);
            float hot=.42*folds+.36*ash+.22*grain;
            ember=smoothstep(.49,.82,hot)*smoothstep(.07,.48,flame);
        }
        float density=wall*(.077+flame*flame*2.9+3.7*ember);
        float pass=exp(-ds*density);
        vec3 source=mix(vec3(.32,.048,.011),vec3(2.8,.73,.088),flame*folds)
                    +vec3(7.,2.31,.48)*ember*ember;
        radiance+=trans*(1.-pass)*source;
        trans*=pass;
    }

    // Resolve the tiny incandescent kernels analytically at closest
    // approach. Sampling these at the gas step would make them blink out.
    // Estimate foreground absorption from their fraction of the chord.
    for(int i=0;i<16;i++) {
        vec4 coal=coals[i];
        vec3 delta=coal.xyz-p;
        float s=dot(delta,ray);
        vec3 radial=ray*s-delta;
        float r=.036+.055*coal.w;
        float d2=dot(radial,radial)/(r*r);
        if(d2>5. || s<=0. || s>=depth || coal.w<=0.) continue;
        vec3 q=coal.xyz+radial;
        q.z+=1.75;
        vec3 curl=sin(28.*q.yzx+vec3(.8,.7,-1.)*t);
        q+=.018*curl;
        float cloud=hvNoise(26.*q);
        float grain=hvNoise(76.*q.zxy+.6*curl);
        float fleck=hvNoise(181.*q.yzx);
        float heat=.48*cloud+.32*grain+.2*fleck;
        float plume=exp(-1.6*d2)*smoothstep(.23,.79,heat);
        float flash=exp(-18.*d2)*(.42+heat)+plume*smoothstep(.57,.76,heat);
        float sparks=smoothstep(.76,.94,fleck)*smoothstep(.42,.68,grain)*exp(-.9*d2);
        float weight=coal.w*pow(trans,s/depth)*smoothstep(0.,.017,min(s,depth-s));
        radiance+=weight*(vec3(4.7,1.39,.23)*plume
                         +vec3(11.,6.,1.96)*(flash+1.15*sparks));
    }
    return vec4(radiance,trans);
}

// Continue the eye ray into a recessed burner. The pod already has a
// .053-unit sleeve ahead of its emitter. The tail mesh ends at the lip.
vec3 exhaustLight(vec3 p,vec3 view,vec3 paint,bool pod) {
    vec3 center=pod ? vec3(sign(p.x)*1.214,-.033,-.444) : vec3(0.,0.,-2.252);
    vec3 q=(p-center)/(pod ? .15 : .081);
    float axial=max(.001,-view.z);
    float recess=pod ? .145 : .325;
    // Project all luminous mesh layers into the same cavity. This keeps
    // the overlapping fan inserts from printing rings across the flame.
    float back=(recess-q.z)/axial;
    vec2 d=-view.xy;
    float a=dot(d,d),b=dot(q.xy,d);
    float c=max(0.,1.-dot(q.xy,q.xy));
    float wall=(sqrt(b*b+a*c)-b)/max(a,1.e-6);
    float travel=a<1.e-6 ? back : min(wall,back);
    vec2 hit=q.xy+travel*d;
    float r=length(hit);
    vec2 n=hit/max(.001,r);
    float seed=pod ? 4.*sign(p.x) : 0.;
    float soot=hvNoise(vec3(hit*3.8,seed+1.7));
    float eddy=hvNoise(vec3(hit*9.7,soot+seed));
    float load=.66*soot+.34*eddy;
    // A hot throat falls away into a cooler, unevenly heated lining.
    // Keep the deepest reflection on the far wall as the eye moves.
    float rr=r*(1.16-.35*load);
    float hot=exp(-5.8*rr*rr)*(.46+1.12*load);
    float flare=exp(-2.25*rr*rr)*(.35+1.32*load);
    vec3 fire=vec3(11.,6.8,2.6)*hot*hot+vec3(4.1,1.12,.108)*flare;
    float lining=smoothstep(.58,.99,r);
    float glint=pow(max(0.,dot(n,d)),5.)*(.45+1.4*eddy);
    float reach=smoothstep(0.,recess,travel*axial);
    vec3 metal=vec3(.44,.10,.021)*(.36+load)+vec3(4.8,1.62,.28)*glint;
    // A thin hot gas layer remains visible over the shadowed sidewall.
    float haze=exp(-3.*dot(q.xy,q.xy))*smoothstep(0.,.25,travel);
    vec3 light=fire*(1.-.86*lining)+metal*lining*(.25+.75*reach)
              +vec3(1.32,.33,.03)*haze;
    return light*(.98+.035*paint.r)*smoothstep(-.08,.16,-view.z);
}
