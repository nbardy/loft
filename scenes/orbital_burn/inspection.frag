in vec3 P,N,paint;
in vec4 transferA,transferB;
in vec2 coat;
#ifdef FITTED
in vec2 chart;
uniform vec2 depthAB;
int stockType(float code,float kind){
    if(code==59. || code==151. || code==156.)return ENAMEL;
    if(code==56.)return paint.r<1.18*paint.b?BLUED:ENAMEL;
    if(code==36. || code==124. || code==153.)return BLACKENED;
    if(code==125. || code==24. || (code==22. && paint.r>paint.b))return LEATHER;
    if(code==126. || code==12. || code==22. || code==149. || code==150.)return RUBBER;
    if(code==127.)return NICKEL;
    if(code==119.)return BRASS;
    if(code==154. || (code==115. && paint.r>1.25*paint.b))return COPPER;
    if((code>=90. && code<=131.) || code==152.)return MACHINED;
    if(code==34.)return PRIMER;
    if(code==146. || code==147. || code==148. || code==155. || kind==1.)return GLAZE;
    return MATTE;
}
#else
uniform highp sampler2DArray sheets;
#endif
uniform float polished,mirror;
out vec4 outputColor;

// Local X follows the tool. Stretch the slope distribution across its
// tracks. The projected size of the lamp limits the peak on polished lips.
vec3 spot(mat3 frame,vec3 view,vec3 lamp,vec2 axes,float size,vec3 f0){
    vec3 l=lamp*frame;
    vec3 h=normalize(view+l);
    vec2 a=sqrt(axes*axes+size*size);
    vec2 q=h.xy/a;
    float d=dot(q,q)+h.z*h.z;
    float ndf=1./(3.141593*a.x*a.y*d*d);
    float nl=sat(l.z),nv=sat(view.z);
    float lambda=nl*length(vec3(view.xy*a,nv))+nv*length(vec3(l.xy*a,nl));
    vec3 F=mix(f0,vec3(1.),pow(1.-sat(dot(view,h)),5.));
    return F*(ndf*.5*nl/max(lambda,.001));
}
uniform highp sampler2D sceneDepth;
float obstruction(vec3 normal) {
    // Two rings in world units. Reconstruct the true tap direction after
    // rounding to the nearest pixel, or a flat grazing face shadows itself.
    vec2 dims=vec2(textureSize(sceneDepth,0));
    vec2 pitch=2.*extent/dims;
    vec3 q=P-eye;
    float depth=dot(q,forwardAxis);
    vec3 ray=q/depth;
    vec2 dir=vec2(.966,.259);
    float cover=0.;
    for(int i=0;i<12;i++){
        float radius=(i%2==0?.011:.037);
        vec2 offset=round(dir*radius/(pitch*depth));
        vec2 at=gl_FragCoord.xy+offset;
        float z=texelFetch(sceneDepth,ivec2(clamp(at,vec2(.5),dims-.5)),0).r;
#ifdef FITTED
        float other=depthAB.y/(depthAB.x-z);
#else
        float other=.2525/(1.01-z);
#endif
        vec2 shift=offset*pitch*other;
        vec3 delta=ray*(other-depth)+rightAxis*shift.x+upAxis*shift.y;
        float d=dot(delta,delta);
        float weight=1.-smoothstep(radius*radius,9.*radius*radius,d);
        float projected=(dot(delta,normal)-.00043)*inversesqrt(d+.000001);
        cover+=weight*max(0.,projected-.055);
        dir=mat2(.866025,.5,-.5,.866025)*dir;
    }
    return min(.73,cover*.155);
}
void main(){
    vec3 viewer=eye;
    if(mirror>0.) viewer.y=2.*floorY-eye.y;
    vec3 v=normalize(viewer-P);
    vec3 gn=normalize(N);
    vec4 baked=transferA;
    if(dot(gn,v)<0.) {gn=-gn;baked=transferB;}
    float ao=baked.x,lit=baked.y;
    float code=floor(coat.x+.5),kind=floor(coat.y+.5);
    bool glass=code==146. || kind==1.;
    vec3 p=P-vec3(0.,lift,0.);
#ifdef FITTED
    int material=stockType(code,kind);
    bool glazing=material==GLAZE;
    bool shell=code>=152. && code<=156. && !glazing;
    bool exterior=code==36. || code==34. || code==115. || code==131.;
    vec3 color=code==59.?paint*vec3(.69,.785,.936):paint;
    // Keep dashboard pigment and raised lettering through a hull polish.
    Alloy plate=rolledAlloy(p,gn,color,material,chart,code==151.?0.:polished,ao);
    if(code==59. || code==156.){
        plate.base*=mix(code==156.?vec3(.365,.414,.451):vec3(.76,.804,.823),vec3(1.),polished);
        plate.metal=mix(plate.metal,.76,.63*(1.-polished));
    }else if(code==152.){
        plate.base*=mix(vec3(.54,.57,.59)*(.44+.86*color.g),vec3(1.),polished);
    }else if(code==150. || code==151.){
        plate.base=mix(pow(color,vec3(2.2)),plate.base,.25);
    }
    float damage=code==156.?1.:code==59.?.83:code==56.?.66:shell?.43:exterior?.36:0.;
    miniatureFinish(plate,p,gn,color,chart,code);
    wearCoat(plate,p,gn,chart,damage*(1.-.83*polished));
    float pixel=.52*length(fwidth(chart));
    ao=plate.occlusion;
    vec3 n=plate.normal,base=plate.base,t=plate.tangent,b=cross(n,t);
    float conductor=plate.metal,grazing=pow(1.-sat(dot(n,v)),5.);
    vec3 f0=glazing?vec3(.053,.071,.087):mix(vec3(.042),base,conductor);
    // The stock already folds normal and bevel variance into roughness.
    float a=plate.rough*plate.rough,ratio=1.+plate.aniso;
#else
    bool glazing=glass || code==147.;
    bool brass=code==119. || (code==115. && paint.r>paint.b*1.25);
    // Leave the gold stencil and safety markings on top of either substrate.
    bool panel=(code==56. && paint.r<paint.b*1.18) || code==59.;
    bool machined=code>=90. && code<=131.;
    bool oxide=code==34.;
    float nickel=(panel||machined)&&!brass?polished:0.;
    float relief=panel||machined?1.:oxide?.42:0.;

    // Keep the grain in hull space as the ship lifts. Blend the donor's
    // signed slopes before perturbing the normal, including on rolled edges.
    vec3 uv=p*(machined?3.34:1.76)+paint.g*vec3(.76,.43,.26);
    vec3 w=gn*gn;
    w=w*w*w;
    w/=w.x+w.y+w.z;
    float layer=machined?1.:0.;
    vec4 x=texture(sheets,vec3(uv.zy,layer));
    vec4 y=texture(sheets,vec3(uv.zx,layer));
    vec4 z=texture(sheets,vec3(uv.xy,layer));
    vec4 tex=w.x*x+w.y*y+w.z*z;
    vec3 slope=w.x*vec3(0.,x.g,x.r)+w.y*vec3(y.g,0.,y.r)+w.z*vec3(z.r,z.g,0.);
    slope-=(1.-w)*(128./255.);
    vec3 n=normalize(gn-relief*(.23-.11*nickel)*(slope-gn*dot(gn,slope)));
    float nv=sat(dot(n,v)),grazing=pow(1.-nv,5.);

    // Rolled plate keeps a satin, oxidized surface. Plating changes both
    // the tint of the reflection and its width, leaving the joints cut in.
    float grain=tex.z-128./255.;
    float joint=panel?smoothstep(.079,.29,-grain):0.;
    vec3 base=pow(paint,vec3(2.2));
    float conductor=0.;
    if(panel){
        vec3 titanium=mix(vec3(.325,.344,.361),vec3(.58,.554,.51),step(58.,code));
        vec3 smoked=mix(vec3(.207,.236,.272),vec3(.315,.345,.389),step(58.,code));
        base=mix(titanium,smoked,nickel)*clamp(paint.g*(code==59.?1.42:1.75),.46,1.12);
        conductor=mix(.75,.954,nickel);
    } else if(machined) {
        // The stock colours were painted in display space for the film.
        // A steel bearing reflects much more light than that pigment.
        base=brass?vec3(.69,.405,.19):mix(vec3(.14,.156,.174),vec3(.756,.787,.807),
            smoothstep(.16,.68,paint.g));
        conductor=brass?.87:.962;
    } else if(oxide) {
        base=mix(base,vec3(.109,.044,.031),.64);
        conductor=.18;
    }
    base*=clamp(1.+relief*grain*1.8,.32,1.2)*(1.-.44*joint);
    vec3 f0=mix(vec3(.042),base,conductor);
    if(glazing)f0=vec3(.053,.071,.087);

    float rough=glazing?.10:mix(.47,tex.w,relief);
    rough=clamp(rough*(1.-.34*nickel)+.11*joint,.094,.64);
    // Roughness in the sheets already includes lost fine slope variance.
    // Only the changing geometric normal adds angular spread at this stage.
    vec3 dx=dFdx(gn),dy=dFdy(gn);
    float variance=min(.018,(dot(dx,dx)+dot(dy,dy))*.063);
    float a=sqrt(rough*rough*rough*rough+variance);
    vec3 axis=abs(n.z)<.94?vec3(0,0,1):vec3(1,0,0);
    vec3 b=normalize(cross(n,axis)),t=cross(b,n);
    float ratio=1.+(machined?.72:panel?.46:0.)*(1.-.61*nickel);
    // End caps have no longitudinal tooling axis. Let the lobe go round
    // before changing tangent charts so the rolled lip has no bright seam.
    ratio=mix(ratio,1.,smoothstep(.78,.94,abs(n.z)));
#endif
    mat3 frame=mat3(t,b,n);
    vec3 view=v*frame;
    vec2 axes=a*vec2(1./ratio,ratio);
    vec3 F=mix(f0,vec3(1.),grazing);
    vec3 r=reflect(-v,n);
    float spread=.009+1.04*mix(axes.y,axes.x,view.y*view.y);
    vec3 reflection=bay(P,r,spread);

    vec3 key=normalize(keyLight),edge=normalize(vec3(.39,.56,-.84));
    float shadow=visibility(P,gn,1.45);
    vec3 white=vec3(.86,.931,1.)*shadow;
    vec3 rim=vec3(.25,.38,.67)*ao;
    vec3 low=normalize(vec3(-1.,-.28,-.62));
    vec3 red=vec3(.23,.056,.029)*ao*exp(-.94*(P.z+1.05)*(P.z+1.05));
    vec3 work=normalize(vec3(9.,1.27,-.61)-P);
    vec3 sky=mix(vec3(.042,.039,.036),vec3(.105,.133,.171),n.y*.5+.5);
    vec3 fill=vec3(.176,.185,.20)*sat(dot(n,normalize(vec3(-.73,.44,.567))))*lit;
    vec3 diffuse=sky*ao+fill+vec3(.043,.047,.055)*baked.z+
        sat(dot(n,key))*white+sat(dot(n,edge))*rim+sat(dot(n,low))*red+
        sat(dot(n,work))*ao*vec3(.14,.12,.091);
    vec3 glow=vec3(1.,.19,.035)*baked.w*.26;
    // The bay carries the full luminous strips. Use only a broad residual
    // direct lobe here or every small bevel turns into a white point light.
    float visible=.062+.938*ao;
    vec3 rgb=base*(1.-conductor)*(diffuse+glow)+reflection*F*visible;
    rgb+=spot(frame,view,key,axes,.135,f0)*white*.34+
         spot(frame,view,edge,axes,.12,f0)*rim*.41+
         spot(frame,view,low,axes,.19,f0)*red*.60+
         spot(frame,view,work,axes,.119,f0)*ao*vec3(.24,.21,.18);
    // The aft hatch sees the pale planet. Its narrow return on the
    // turbine lips shares the same direction as the apron light.
    vec3 hatch=normalize(vec3(-.92,1.32,-10.)-P);
    rgb+=ao*vec3(.19,.34,.61)*(spot(frame,view,hatch,axes,.098,f0)
        +.53*base*sat(dot(n,hatch))*(1.-.66*conductor));
#ifdef FITTED
    // The roof slopes down to meet the bow. Mask the interior lights
    // against its liner so a desk lamp cannot illuminate the outer skin.
    float recess=.682-.729*(p.z-1.692)-p.y;
    float side=.157-.203*(p.z-1.81)-abs(p.x);
    side+=.059*(1.-smoothstep(1.935,2.104,p.z))*smoothstep(.018,.109,recess);
    float cabin=smoothstep(1.661,1.669,p.z)*(1.-smoothstep(2.095,2.132,p.z))
               *smoothstep(.25,.31,p.y)*smoothstep(-.008,.014,side)*smoothstep(.002,.026,recess);
    if(cabin>0. && !glass)rgb=mix(rgb,.16*rgb+cabinLights(plate,v,p),cabin);
    if(code==148.)rgb=F*reflection+(1.-F)*instrument(chart,pixel,p.x>0.);
#endif
    if(kind==3.) rgb+=2.4*base;
    if(kind==2.) {
        float radius=length(p.xy);
        float bands=.43+.18*cos(radius*223.)+1.24*exp(-radius*39.);
        rgb+=vec3(.72,.112,.006)*bands;
    }
    if(kind==1.) {
        float behind=exp(-5.6*abs(p.z+1.8));
        // Ember reflections sit behind the quartz. A second, displaced
        // image falls on the inner coating at grazing angles.
        vec2 uv=vec2(atan(p.y,p.x)*.159154943+.5,p.z)*vec2(96.,48.);
        uv.x+=.45*floor(uv.y)+.49*v.x;
        vec2 cell=floor(uv);
        float seed=noiseAt(vec2(mod(cell.x,96.),cell.y));
        vec2 d=fract(uv)-.5+vec2(.36,-.23)*(seed-.5);
        float fleck=pow(seed,7.)*exp(-dot(d,d)*34.);
        rgb+=behind*(vec3(.121,.013,.003)+vec3(2.41,.34,.012)*fleck);
    }
    if(code==146.)rgb+=vec3(.001,.011,.023);
    // Fine conductor traces divide the blue collector cells. Fade out the
    // comb as its period falls below the pixel footprint.
    float row=(p.z+.087*p.y)*135.;
    float footprint=fwidth(row);
    if(code==147. && p.z<1.14){
        float trace=(1.-smoothstep(.048,.071+footprint*.4,abs(fract(row)-.5)))
                   *(1.-smoothstep(.19,.9,footprint));
        rgb=rgb*vec3(.85,.775,.72)+trace*vec3(.032,.036,.036);
    }
    if(mirror==0. && !glass && kind==0.)rgb*=1.-obstruction(gn);
    float alpha=glass?clamp(.27+.65*grazing+dot(rgb,vec3(.33)),.24,.98):1.;
    outputColor=vec4(printLight(.89*rgb),alpha);
}
