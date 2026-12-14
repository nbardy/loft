in vec3 P,N,paint;
in vec4 transferA,transferB;
in vec2 coat;
uniform highp sampler2DArray sheets;
uniform float polished,mirror;
out vec4 outputColor;

vec3 spot(vec3 n,vec3 v,vec3 l,float a,vec3 f0){
    vec3 h=normalize(l+v);
    float nh=sat(dot(n,h)),nl=sat(dot(n,l)),nv=sat(dot(n,v));
    float a2=a*a;
    float d=nh*nh*(a2-1.)+1.;
    float g=.5/max(.006,nv*(nl*(1.-a)+a)+nl*(nv*(1.-a)+a));
    return mix(f0,vec3(1.),pow(1.-sat(dot(v,h)),5.))*g*nl*a2/(3.14159*d*d);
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
    bool brass=code==119. || (code==115. && paint.r>paint.b*1.25);
    // Leave the gold lettering and hazard paint intact under either finish.
    bool enamel=(code==56. && paint.r<paint.b*1.18) || code==59.;
    bool metal=code==115. || code==131. || code==119.;
    float nickel=(enamel||metal)&&!brass?polished:0.;
    vec3 ax=abs(gn);
    vec3 u=ax.z>max(ax.x,ax.y)?vec3(1,0,0):vec3(0,0,1);
    vec3 b=ax.y>ax.x && ax.y>ax.z?vec3(1,0,0):vec3(0,1,0);
    vec2 uv=vec2(dot(P,u),dot(P,b))*2.19;
    vec4 tex=texture(sheets,vec3(uv,metal?1.:0.));
    float scale=glass||code<=36.?0.:1.;
    vec3 slope=(tex.x-.5)*u+(tex.y-.5)*b;
    vec3 n=normalize(gn-scale*(.38-.17*nickel)*(slope-gn*dot(gn,slope)));
    float nv=sat(dot(n,v)),grazing=pow(1.-nv,5.);
    float rough=glass?.066:mix(.44,tex.w,scale);
    rough=clamp(rough*(1.-.51*nickel),.055,.68);
    vec3 base=pow(paint,vec3(2.2))*(1.+scale*(tex.z-.5)*1.65);
    base=mix(base,vec3(.155,.182,.216),nickel*.78);
    float metalness=glass?.04:mix(metal?.74:code==34.?.24:.12,.95,nickel);
    vec3 f0=mix(vec3(.042),base,metalness);
    if(glass) f0=vec3(.058,.078,.096);
    vec3 F=mix(f0,vec3(1.),grazing);
    vec3 r=reflect(-v,n);
    vec3 reflection=bay(P,r,.006+.72*rough*rough);
    vec3 key=normalize(keyLight),edge=normalize(vec3(.39,.56,-.84));
    float shadow=visibility(P,gn,1.45);
    float a=max(.052,rough*rough);
    vec3 white=vec3(.91,1.03,1.17)*shadow;
    vec3 rim=vec3(.24,.32,.50)*ao;
    // Low red maintenance rails illuminate the underside and reflector lips.
    vec3 low=normalize(vec3(-1.,-.28,-.62));
    vec3 red=vec3(.44,.015,.003)*ao*exp(-.94*(P.z+1.05)*(P.z+1.05));
    vec3 sky=mix(vec3(.019,.016,.014),vec3(.078,.11,.164),n.y*.5+.5);
    vec3 fill=vec3(.154,.16,.165)*sat(dot(n,normalize(vec3(-.73,.44,.567))))*lit;
    vec3 diffuse=sky*ao*ao+fill+vec3(.023,.026,.033)*baked.z+
        sat(dot(n,key))*white+sat(dot(n,edge))*rim+sat(dot(n,low))*red;
    vec3 glow=vec3(1.,.19,.035)*baked.w*.26;
    vec3 rgb=base*(1.-metalness)*(diffuse+glow)+reflection*F*(.045+.955*ao*ao);
    rgb+=spot(n,v,key,a,f0)*white+spot(n,v,edge,a,f0)*rim+spot(n,v,low,.14,f0)*red;
    vec3 work=normalize(vec3(9.,.96,-.61)-P);
    rgb+=spot(n,v,work,.103,f0)*ao*vec3(.82,.663,.484);
    rgb+=base*(1.-metalness)*ao*sat(dot(n,work))*vec3(.14,.12,.091);
    if(kind==3.) rgb+=2.4*base;
    if(kind==2.) {
        float radius=length(P.xy);
        float bands=.43+.18*cos(radius*223.)+1.24*exp(-radius*39.);
        rgb+=vec3(.72,.112,.006)*bands;
    }
    if(kind==1.) rgb+=vec3(.26,.039,.008)*exp(-6.*abs(P.z+1.8));
    if(code==146.)rgb+=vec3(.001,.011,.023);
    float alpha=glass?clamp(.27+.65*grazing+dot(rgb,vec3(.33)),.24,.98):1.;
    outputColor=vec4(printLight(.89*rgb),alpha);
}
