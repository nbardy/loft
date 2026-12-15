// The flight pose and extra collar metal share a two-bounce bake.
// Direct lights and surface gradients are evaluated per fragment.
in vec2 chart;
in vec3 P,N,paint;
in vec4 transferA,transferB;
in vec2 coat;
in vec2 reactor;
uniform vec3 eye,rightAxis,upAxis,forwardAxis;
uniform vec2 extent,depthAB;
uniform float bus;
uniform float polished,power,instant,detail;
uniform int channel;
uniform mat3 sunFrame;
uniform vec3 shadowWindow;
uniform highp sampler2DShadow shadow;
uniform highp sampler2D sceneDepth;
out vec4 result;
float sat(float x){return clamp(x,0.,1.);}

uniform highp sampler2DShadow fineShadow;
float shadowPCF(highp sampler2DShadow depthMap,vec3 q,float scale){
    float sum=0.;
    vec2 dir=vec2(1.,0.);
    for(int i=0;i<12;i++){
        float r=sqrt((float(i)+.5)/12.);
        sum+=texture(depthMap,q+vec3(dir*r*.00118,-.00015*scale));
        dir=mat2(-.73737,.67549,-.67549,-.73737)*dir;
    }
    return sum/12.;
}

float visibility(vec3 n){
    // Bias along the geometric normal. Only the transition band samples
    // both maps. A cropped shadow may never unshadow the far background.
    vec3 p=sunFrame*P,offset=.0022*(sunFrame*n);
    float k=shadowWindow.z;
    float fade=1.,fine=0.;
    if(k>0.){
        vec3 local=p+k*offset;
        vec2 uv=(local.xy-shadowWindow.xy)/(.5*5.44*k);
        float bound=max(abs(uv.x),abs(uv.y));
        if(bound<.991){
            fine=shadowPCF(fineShadow,vec3(.5*uv,-.125*local.z)+.5,k);
            if(bound<=.83)return fine;
            fade=smoothstep(.83,.991,bound);
        }
    }
    vec3 q=(p+offset)*vec3(.5/2.72,.5/2.72,-.125)+.5;
    return mix(fine,shadowPCF(shadow,q,1.),fade);
}

// Measure short-range occlusion in scene units, accounting for perspective.
// The bake supplies the broad transfer that a screen-space pass cannot see.
float contact(vec3 normal) {
    vec2 dims=vec2(textureSize(sceneDepth,0));
    vec2 pitch=2.*extent/dims;
    vec3 q=P-eye;
    float depth=dot(q,forwardAxis);
    vec3 ray=q/depth;
    vec2 dir=vec2(.966,.259);
    float cover=0.;
    for(int i=0;i<16;i++){
        float scale=clamp(340.*pitch.y*depth,.10,1.);
        float radius=i%2==0?.012*scale:.042*sqrt(scale);
        vec2 offset=round(dir*radius/(pitch*depth));
        vec2 at=gl_FragCoord.xy+offset;
        float z=texelFetch(sceneDepth,ivec2(clamp(at,vec2(.5),dims-.5)),0).r;
        float other=depthAB.y/(depthAB.x-z);
        vec2 shift=offset*pitch*other;
        vec3 delta=ray*(other-depth)+rightAxis*shift.x+upAxis*shift.y;
        float d=dot(delta,delta);
        float w=1.-smoothstep(radius*radius,9.*radius*radius,d);
        float projected=(dot(delta,normal)-.00065*scale)*inversesqrt(d+.000001*scale*scale);
        cover+=w*max(0.,projected-.07);
        dir=mat2(.83147,.55557,-.55557,.83147)*dir;
    }
    return 1.-min(.76,cover*.139);
}

void main(){
    vec3 v=normalize(eye-P),gn=normalize(N);
    bool rear=dot(gn,v)<0.;
    vec4 b=rear?transferB:transferA;
    float glow=rear?reactor.y:reactor.x;
    if(rear)gn=-gn;
    float code=floor(coat.x+.5),kind=floor(coat.y+.5);
    // The mesh palette belongs here. Other meshes can use the stock
    // without adopting the ship's paint IDs or transfer layout.
    int finish=MATTE;
    vec3 color=paint;
    if(code==59.){
        finish=ENAMEL;
        color*=vec3(.69,.785,.936);
    }else if(code==56.)finish=paint.r<1.18*paint.b?BLUED:ENAMEL;
    else if(code==36. || code==124.)finish=BLACKENED;
    else if(code==125. || code==24. || (code==22. && paint.r>paint.b))finish=LEATHER;
    else if(code==126. || code==12. || code==22.)finish=RUBBER;
    else if(code==127.)finish=NICKEL;
    else if(code==119.)finish=BRASS;
    else if(code==115. && paint.r>1.25*paint.b)finish=COPPER;
    else if(code>=90. && code<=131.)finish=MACHINED;
    else if(code==34.)finish=PRIMER;
    else if(code==149. || code==150.)finish=RUBBER;
    else if(code==151. || code==156.)finish=ENAMEL;
    else if(code==152.)finish=MACHINED;
    else if(code==153.)finish=BLACKENED;
    else if(code==154.)finish=COPPER;
    else if(code==155.)finish=GLAZE;
    else if(code==146. || code==147. || code==148. || kind==1.)finish=GLAZE;
    Alloy a=rolledAlloy(P,gn,color,finish,chart,polished,b.x);
    // The airframe is cool rolled steel, with a thinner film on the
    // renewed fairings. A tinted substrate survives along a worn bend.
    if(code==157.){
        // Thin raised cream lettering is enamel, not a light source.
        a.normal=gn;
        a.tangent=normalize(vec3(0.,0.,1.)-gn*gn.z);
        a.rough=.38;
        a.occlusion=b.x;
    }
    bool shell=code>=152. && code<=156. && code!=155.;
    bool exterior=code==56. || code==59. || code==34. || code==36. || code==115. || code==131.;
    if(shell || exterior){
        float dull=1.-polished;
        if(code==156. || code==59.){
            a.base*=mix(vec3(1.),code==156.?vec3(.365,.414,.451):vec3(.76,.804,.823),dull);
            a.metal=mix(a.metal,.76,.63*dull);
            a.rough=max(.137,a.rough-.049*dull);
        }else if(code==152.){
            a.base*=mix(vec3(1.),vec3(.54,.57,.59)*(.44+.86*color.g),dull);
            a.aniso=.32;
        }else if(code==154.){
            a.base*=vec3(.66,.68,.61);
        }else if(code==153.){
            a.rough=max(.145,a.rough-.047);
        }
        if(shell){
            a.normal=normalize(mix(gn,a.normal,.54));
            a.tangent=normalize(a.tangent-dot(a.normal,a.tangent)*a.normal);
        }
    }
    // At this scale the full gasket relief would corrugate a moulded
    // jaw. Keep the filtered pores, reduce the relief and preserve the
    // painted eye and belly pigments through the polished hull treatment.
    if(code==150.){
        a.normal=normalize(mix(gn,a.normal,.13));
        a.tangent=normalize(a.tangent-dot(a.tangent,a.normal)*a.normal);
        a.base=mix(pow(color,vec3(2.2)),a.base,.19);
        a.rough=.32+.19*a.rough;
    }else if(code==151.){
        // Baked enamel on the desks stays blue on the broad faces.
        // Only the edges that have actually worn through carry nickel.
        a.base=mix(pow(color,vec3(2.2)),a.base,.35);
        a.metal*=.64;
        a.rough=.19+.57*a.rough;
    }
    // The cheek and nozzle leaves carry their actual rolled profiles.
    // Preserve those slopes underneath the shallow hammer marks.
    if(code==123.){
        a.normal=normalize(mix(gn,a.normal,.32));
        a.tangent=normalize(a.tangent-dot(a.tangent,a.normal)*a.normal);
        a.base*=mix(vec3(.428,.442,.434),vec3(.94),polished);
        a.rough=mix(.245,.15,polished)+.42*(a.rough-.25);
        a.aniso=.22;
    }
    // Apply scoring to metal and painted stock. A rubber seat or the
    // glass facing the core should never inherit the blade scratches.
    bool soft=finish==RUBBER || finish==LEATHER;
    float scored=finish==MATTE || finish==GLAZE || soft ? 0. : detail;
    if(finish==BLACKENED || finish==NICKEL)scored*=.56;
    float chartPixel=length(fwidth(chart))*.52;
    float damage=code==156.?1.:code==59.?.83:code==56.?.66:shell?.43:exterior?.36:0.;
    miniatureFinish(a,P,gn,color,chart,code);
    // Invoke the triplanar sampler before any fragment exits. The coating
    // is independent of the higher frequency knife marks and their mips.
    wearCoat(a,P,gn,chart,damage*(1.-.83*polished));
    if(detail>0.)scoreAlloy(a,P,gn,color,chart,scored,polished);
    bool bulb=kind==1.;
    bool pane=bulb||code==146.;
    if(bulb){
        float u=clamp((-P.z-1.354)/.845,0.,1.);
        vec3 outer=normalize(vec3(normalize(P.xy),-(.075+.528*u)/.845));
        if(dot(outer,v)<=0.)discard;
        a.normal=outer;
    }
    float key=visibility(gn);
    float recess=.682-.729*(P.z-1.692)-P.y;
    // Flared side liners below the glazing, and the recessed aft hatch.
    float side=.157-.203*(P.z-1.81)-abs(P.x);
    side+=.059*(1.-smoothstep(1.935,2.104,P.z))*smoothstep(.018,.109,recess);
    float cabin=smoothstep(1.661,1.669,P.z)*(1.-smoothstep(2.095,2.132,P.z))
                *smoothstep(.25,.31,P.y)*smoothstep(-.008,.014,side)*smoothstep(.002,.026,recess);
    if(channel!=0){
        // Look through the clear pane on diagnostic passes too.
        if(code==146.)discard;
        vec3 value=channel==1?a.base:channel==2?.5+.5*a.normal:channel==3?vec3(a.rough):vec3(a.occlusion,key,glow);
        result=vec4(kind>0.||pane?vec3(0.):value,1.);
        return;
    }
    if(code==148.){
        vec3 r=reflect(-v,gn);
        float fresnel=.036+.964*pow(1.-sat(dot(gn,v)),5.);
        vec3 surface=vec3(.003,.008,.01)+fresnel*(.27*orbitSky(r,.17)
            +key*vec3(3.8,4.1,4.2)*pow(sat(dot(r,sunDir)),134.));
        result=vec4(surface+(1.-fresnel)*bus*instrument(chart,chartPixel,P.x>0.),1.);
        return;
    }
    if(kind==2. || kind==3.){
        bool pod=abs(P.x)>1. && P.z<-.43;
        vec3 light=kind==2. || pod ? exhaustLight(P,v,paint,pod)*(pod?1.:power)
                                    : pow(paint,vec3(2.2))*2.6;
        if(kind==3. && code==0. && abs(P.z-1.049)<.052 && abs(P.x)<.41)light*=bus;
        if(kind==3. && P.z>1.661 && P.z<2.11 && abs(P.x)<.20 && P.y>.25 && recess>0.)light*=bus;
        result=vec4(light,1.);return;
    }

    float ao=contact(gn), access=a.occlusion*ao;
    vec3 n=a.normal;
    float nv=sat(dot(n,v));
    vec3 r=reflect(-v,n);
    vec3 cold=vec3(.67,.858,1.);
    // A finite solar source, broader skylight above the plates, and
    // reflection of the actual limb. These directions stay fixed on orbit.
    vec3 skylight=normalize(vec3(.18,.86,.41));
    vec3 keyColor=vec3(3.9,4.4,4.75);
    if(code==155.){
        // The collector strips lie below the cover glass. Band-limit
        // them in the sheet chart and leave the specular surface intact.
        float phase=chart.y*7.;
        float traces=1.-smoothstep(.036,.097+chartPixel*7.,abs(fract(phase+.5)-.5));
        traces=mix(traces,.117,smoothstep(.011,.033,chartPixel));
        vec3 substrate=mix(a.base,vec3(.115,.191,.253),traces*.095);
        vec3 reflected=orbitSky(r,.115)+cold*.82*pow(sat(dot(r,skylight)),16.);
        float f=.042+.958*pow(1.-nv,5.);
        vec3 land=substrate*(.24+.74*key*sat(dot(n,sunDir)))*access;
        result=vec4((1.-f)*land+f*(reflected+key*keyColor*10.*pow(sat(dot(r,sunDir)),220.)),1.);
        return;
    }
    if(code==147.){
        // Smoked quarter lights have a dark back, unlike the clear roof.
        vec3 sky=orbitSky(r,.14)+cold*1.2*pow(sat(dot(r,skylight)),18.);
        float f=.041+.959*pow(1.-nv,5.);
        result=vec4(.18*a.base*access+f*(sky+key*keyColor*11.*pow(sat(dot(r,sunDir)),225.)),1.);
        return;
    }
    if(pane){
        vec3 glass=orbitSky(r,.105);
        float f0=pow((1.46-1.)/(1.46+1.),2.);
        float F=f0+(1.-f0)*pow(1.-nv,5.);
        glass+=key*keyColor*19.*pow(sat(dot(r,sunDir)),296.);
        glass+=cold*4.8*pow(sat(dot(r,skylight)),13.);
        // A thin quartz wall bends the ray twice. With parallel faces
        // it enters the gas offset, travelling in the original direction.
        vec3 inside=refract(-v,n,1./1.46);
        vec3 start=P+inside*(.005/max(.5,-dot(n,inside)));
        vec4 volume=bulb?hotChamber(start,v,instant):vec4(.001,.004,.006,.91);
        vec3 radiance=bulb?power*volume.rgb:volume.rgb;
        if(!bulb){
            // Road film is heaviest along the gasket. Keep the center
            // optically quiet even when the local lamps are on.
            float rim=smoothstep(.7,1.,max(abs(chart.x),abs(chart.y)));
            float film=rim*(.03+.17*lsNoise(P*174.));
            volume.a*=1.-film;
            radiance+=film*vec3(.044,.049,.05);
        }
        float transmit=(1.-F)*volume.a;
        result=vec4(F*glass+(1.-F)*radiance,1.-transmit);return;
    }

    vec3 f0=mix(vec3(.04),a.base,a.metal);
    vec3 F=mix(f0,vec3(1.),pow(1.-nv,5.));
    vec3 diffuse=(1.-F)*(1.-a.metal)*a.base;
    vec3 reflection=orbitSky(r,max(.12,a.rough));
    // Diffuse up-light returned by the planet, attenuated in recesses.
    vec3 bounce=vec3(.115,.162,.175)*sat(.5+.5*dot(n,planetAxis));
    vec3 sky=vec3(.036,.051,.062)+cold*.092*sat(n.y*.5+.5);
    vec3 plate=F*reflection*access+diffuse*((sky+bounce)*access+.54*b.yzw*ao);
    plate+=metalLight(a,v,sunDir,keyColor,.085)*key;
    plate+=metalLight(a,v,skylight,cold*1.13,.68)*access;
    vec3 fill=normalize(vec3(.89,.19,.75));
    plate+=metalLight(a,v,fill,cold*.71,.6)*access;

    // Work lamp above the raised name. Integrate the three adjacent
    // discs of the bar only within reach of its shade. The fairing blocks
    // the back, so the light cannot bleed through the hull.
    vec3 badge=vec3(abs(P.x)-.358,P.y-.2065,P.z-1.049);
    if(abs(badge.z)<.208 && abs(badge.x)<.074 && abs(badge.y)<.229){
        float cutoff=(1.-smoothstep(.146,.204,length(badge)))*smoothstep(.298,.33,abs(P.x));
        for(int i=-1;i<=1;i++){
            float dz=.026*float(i);
            vec3 lamp=vec3(sign(P.x)*(.358-.097*dz),.2065+.24*dz,1.049+dz);
            plate+=bus*cutoff*ao*cabinDisc(a,v,lamp-P,.009,
                normalize(vec3(-.25*sign(P.x),-1.,.19)),vec3(45.,23.,8.4));
        }
    }
    // Long highlights run down the pressed housings. The broad cold
    // source follows the horizon. The warm strip faces the drive and
    // fades with reactor power. Both are light rig approximations.
    float outer=smoothstep(-1.06,-.69,P.z)*(1.-smoothstep(.92,1.63,P.z));
    if(outer>0. && (shell || exterior)){
        float sideSign=P.x<0.?-1.:1.;
        vec3 blue=normalize(vec3(.61*sideSign,.81,-.63));
        vec3 gold=normalize(vec3(.83*sideSign,.02,-.89));
        vec3 strip=metalStrip(a,v,blue,vec3(.41,.655,.91),vec3(.1,0.,1.),.71,.056);
        strip+=power*metalStrip(a,v,gold,vec3(.62,.32,.133),vec3(.12,1.,.07),.58,.043);
        plate+=outer*access*strip;
    }

    // The hot glass spans a finite solid angle. Its baked transfer includes
    // a second bounce from the ribs. Use the local centroid for the lobe.
    vec3 d=vec3(0.,0.,clamp(P.z,-1.98,-1.53))-P;
    float dist=max(.28,length(d)),angle=min(.96,.287/dist);
    float emitter=3.141593*angle*angle;
    vec3 warm=power*vec3(4.1,1.025,.166);
    float visible=sat(5.*glow+.16*access);
    plate+=metalLight(a,v,d/dist,warm*emitter,angle)*visible*ao;
    plate+=warm*glow*(.39*diffuse+.115*f0)*ao;
    // The outboard arms see the flame even where the central housing
    // blocks it. Approximate their diffuse return by two extended patches
    // at the outer hinge radii. Unlike the direct term this reaches the
    // aft-facing cargo bulkhead under the reactor collar.
    float back=smoothstep(-1.46,-1.12,P.z);
    if(back>0.){
        for(int j=0;j<2;j++){
            vec3 arm=vec3(j==0?-.39:.39,-.73,-1.81)-P;
            float width=.33/length(arm);
            plate+=metalLight(a,v,normalize(arm),warm*3.14*width*width,width)*ao*back;
        }
    }
    // Two warm returns above the glass face the outer cheek. The right
    // pod is also visible in the forging at grazing incidence. These
    // sources remain in world space when the lens is turned or stopped down.
    if(P.z<-.65 && P.z>-1.55){
        float shoulder=smoothstep(-1.55,-1.36,P.z)*(1.-smoothstep(-.94,-.65,P.z));
        vec3 vane=vec3(.767,.555,-1.91)-P;
        float width=.082/max(.18,length(vane));
        plate+=metalLight(a,v,normalize(vane),power*vec3(68.,36.,13.5)*width*width,width)*ao*shoulder;
        vec3 upper=vec3(.34,.81,-1.89)-P;
        width=.133/max(.18,length(upper));
        plate+=metalLight(a,v,normalize(upper),power*vec3(10.,3.1,.85)*width*width,width)*ao*shoulder;
        vec3 pod=vec3(1.214,-.033,-.463)-P;
        width=.14/length(pod);
        plate+=metalLight(a,v,normalize(pod),vec3(29.,15.,5.8)*width*width,width)*ao*shoulder;
    }
    // The two smaller drive mouths also illuminate their own exhaust sleeves.
    vec3 mouth=vec3(sign(P.x)*1.214,-.033,-.521)-P;
    float m=length(mouth);
    if(m<.52) {
        float w=min(.91,.095/max(.01,m));
        plate+=metalLight(a,v,mouth/max(m,.001),vec3(7.1,2.08,.39)*w*w,w)*ao;
        // The sleeve shields the outside of the leaves. The hot rim
        // reaches the curved return, with a cooler falloff up the blade.
        vec2 axis=normalize(-mouth.xy+vec2(1.e-6));
        vec3 edge=mouth+vec3(.202*axis,.012);
        float arc=.026/max(.042,length(edge));
        plate+=metalLight(a,v,normalize(edge),vec3(12.,5.1,1.27)*arc*arc,arc)*ao;
    }
    // Planet light wraps under the loading deck. The wing pivots also
    // see the nearer hot nacelle along the inboard edge of the bell.
    if(P.z>-.64 && P.z<.66){
        float bay=smoothstep(-.64,-.38,P.z)*(1.-smoothstep(.26,.66,P.z));
        float under=bay*smoothstep(.27,.56,-P.y);
        plate+=metalLight(a,v,normalize(vec3(-.48,-.78,.19)),vec3(.62,.83,.97),.49)*under*ao;
        vec3 bell=vec3(sign(P.x)*1.005,.14,-.41)-P;
        float w=.11/max(.16,length(bell));
        plate+=metalLight(a,v,normalize(bell),vec3(8.4,3.2,1.06)*w*w,w)*bay*ao;
    }
    if(cabin>0.){
        // The cowl blocks most of the sky hemisphere. The direct sun
        // still uses the same depth map as the rest of the ship.
        plate*=1.-.84*cabin;
        // Sky admitted through the two forward panes stays independent
        // of the instrument bus. The sill occludes the low footwell.
        vec3 paneCenter=vec3(P.x<0.?-.052:.052,.44,2.03);
        float skyAccess=smoothstep(.343,.396,P.y);
        vec3 windowLight=cabinDisc(a,v,paneCenter-P,.037,vec3(0.,-.81,-.59),
                                   vec3(.27,.37,.44));
        plate+=cabin*ao*(bus*cabinLights(a,v,P)+skyAccess*windowLight);
    }
    if(code==149.){
        // A shallow crystal above the printed dial. The radial derivative
        // of the cap turns the reflected canopy across its dark face.
        float x=abs(P.x)-.059;
        vec2 q=vec2(x-sign(x)*.011,(P.z-1.950)*1.0284)/.0068;
        vec3 lens=normalize(vec3(q.x*.32,1.+.077*q.y,-.24+.32*q.y));
        vec3 refl=reflect(-v,lens);
        float f=.036+.964*pow(1.-sat(dot(lens,v)),5.);
        float glint=pow(sat(dot(refl,normalize(vec3(.24,.76,.61)))),54.);
        plate+=f*(orbitSky(refl,.09)*.17+cold*.6*glint);
    }
    result=vec4(max(plate,vec3(0.)),1.);
}
