// The flight pose and extra collar metal share a two-bounce bake.
// Direct lights and surface gradients are evaluated per fragment.
in vec2 chart;
in vec3 P,N,paint;
in vec4 transferA,transferB;
in vec2 coat;
in vec2 reactor;
uniform vec3 eye,rightAxis,upAxis,forwardAxis;
uniform vec2 extent;
uniform float polished,power,instant,detail;
uniform int channel;
uniform mat3 sunFrame;
uniform highp sampler2DShadow shadow;
uniform highp sampler2D sceneDepth;
out vec4 result;
float sat(float x){return clamp(x,0.,1.);}

float visibility(vec3 n){
    // Bias along the geometric normal, independent of the scratch slope.
    vec3 q=sunFrame*(P+.0022*n);
    q=q*vec3(.5/2.72,.5/2.72,-.125)+.5;
    float sum=0.;
    vec2 dir=vec2(1.,0.);
    for(int i=0;i<12;i++){
        float r=sqrt((float(i)+.5)/12.);
        sum+=texture(shadow,q+vec3(dir*r*.00118,-.00015));
        dir=mat2(-.73737,.67549,-.67549,-.73737)*dir;
    }
    return sum/12.;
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
        float other=.2525/(1.01-z);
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
    }else if(code==56. && paint.r<1.18*paint.b)finish=BLUED;
    else if(code==119.)finish=BRASS;
    else if(code==115. && paint.r>1.25*paint.b)finish=COPPER;
    else if(code>=90. && code<=131.)finish=MACHINED;
    else if(code==34.)finish=PRIMER;
    else if(code==146. || code==147. || kind==1.)finish=GLAZE;
    Alloy a=rolledAlloy(P,gn,color,finish,chart,polished,b.x);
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
    float scored=finish==MATTE || finish==GLAZE ? 0. : detail;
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
    if(channel!=0){
        vec3 value=channel==1?a.base:channel==2?.5+.5*a.normal:channel==3?vec3(a.rough):vec3(a.occlusion,key,glow);
        result=vec4(kind>0.||pane?vec3(0.):value,1.);
        return;
    }
    if(kind==2. || kind==3.){
        bool pod=abs(P.x)>1. && P.z<-.43;
        vec3 light=kind==2. || pod ? exhaustLight(P,v,paint,pod)*(pod?1.:power)
                                    : pow(paint,vec3(2.2))*2.6;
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
        vec4 volume=bulb?hotChamber(start,v,instant):vec4(.003,.01,.017,.74);
        vec3 radiance=bulb?power*volume.rgb:volume.rgb;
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
    result=vec4(max(plate,vec3(0.)),1.);
}
