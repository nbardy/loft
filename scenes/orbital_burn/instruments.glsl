// Phosphor on the curved face of the tube. Use a footprint in screen
// coordinates so engraved divisions merge as the camera leaves the cabin.
float traceWidth(float d,float width,float pixel){
    float k=max(width,pixel);
    return (1.-smoothstep(k-.8*pixel,k+.8*pixel,abs(d)))*width/k;
}
vec3 instrument(vec2 chart,float pixel,bool attitude){
    vec2 q=chart*vec2(1.41,1.);
    q*=1.+.036*dot(chart,chart);
    float r=length(q);
    vec2 edge=abs(q)-vec2(1.255,.8);
    float mask=1.-smoothstep(.13,.16+pixel,length(max(edge,vec2(0.))));
    float pitch=max(.001,pixel);
    vec2 grid=abs(mod(q+.125,.25)-.125);
    float reticle=traceWidth(min(grid.x,grid.y),.005,pitch);
    float mark=0.,warn=0.;
    vec3 phosphor=vec3(.19,.97,.78);
    if(attitude){
        // Roll about the projected vertical. Both the horizon and the
        // ladder are fixed to the orbital pose, independent of the eye.
        vec2 up=normalize(-planetAxis.xy);
        vec2 p=vec2(dot(q,vec2(up.y,-up.x)),dot(q,up));
        float y=p.y+.10;
        float span=abs(p.x);
        float rung=mod(y+.125,.25)-.125;
        float len=abs(y)<.124?.93:abs(y)<.4?.43:.23;
        mark=traceWidth(rung,.012,pitch)*step(span,len)*step(.089,span);
        mark+=traceWidth(span-len,.009,pitch)*step(abs(rung+.031),.032);
        mark+=.075*step(0.,y);
        warn=traceWidth(q.y+.51*max(0.,.15-abs(q.x)),.021,pitch)*step(abs(q.x),.36);
        warn+=traceWidth(r-.051,.013,pitch);
        phosphor=vec3(.138,.62,1.);
    }else{
        float ring=mod(r+.125,.25)-.125;
        float angle=atan(q.y,q.x+1.e-7);
        float tooth=mod(angle+.049087,.098175)-.049087;
        mark=.36*traceWidth(ring,.011,pitch)*step(r,.77);
        mark+=traceWidth(tooth*r,.01,pitch)*step(.71,r)*step(r,.79);
        mark+=.63*traceWidth(dot(q,vec2(.48,-.877)),.009,pitch)*step(r,.76);
        float blip=min(length(q-vec2(.207,.097)),length(q+vec2(.334,.136)));
        warn=traceWidth(blip,.033,pitch)+.5*traceWidth(blip-.086,.008,pitch);
        mark+=traceWidth(max(abs(q.x),abs(q.y))-.073,.01,pitch);
    }
    float row=mod(q.y+.046,.092)-.046;
    float rail=traceWidth(row,.017,pitch)*step(abs(q.y),.732);
    float bar=step(1.078,abs(q.x))*step(abs(q.x),1.255);
    mark+=bar*rail*(.15+.85*step(q.y,q.x<0.?.36:-.17));
    warn+=bar*rail*step(.61,q.y);
    // Suppress lines below Nyquist. The phosphor still has integrated
    // radiance on the far side of the windshield.
    float scan=1.+.135*cos(218.*q.y)*(1.-smoothstep(.003,.014,pitch));
    return mask*scan*(phosphor*(.042+.132*reticle+.86*mark)+vec3(2.1,.675,.101)*warn);
}

// Project the lamp disc into the local hemisphere. The BRDF already
// broadens its lobe by the source's angular radius.
vec3 cabinDisc(Alloy a,vec3 v,vec3 offset,float radius,vec3 axis,vec3 radiance){
    float d=max(.00001,length(offset));
    vec3 l=offset/d;
    float w=min(.95,radius/d);
    float falloff=smoothstep(-w,.68,-dot(l,axis));
    return metalLight(a,v,l,radiance*(3.14159*w*w*falloff),w);
}
vec3 cabinLights(Alloy a,vec3 v,vec3 p){
    vec3 sum=vec3(0.);
    // Rigid placement of the pilot furniture in the expanded cabin.
    vec3 local=p+vec3(0.,.032,.038);
    for(int i=0;i<2;i++){
        float s=i==0?-1.:1.;
        vec3 hood=vec3(.091*s,.458,1.964);
        vec3 display=vec3(.059*s,.41,2.021);
        vec3 tint=i==0?vec3(.11,.84,.65):vec3(.09,.52,.97);
        sum+=cabinDisc(a,v,hood-local,.008,vec3(-s*.34,-.84,.42),vec3(41.,18.,6.9));
        sum+=cabinDisc(a,v,vec3(.109*s,.529,1.929)-local,.014,vec3(-s*.54,-.72,.15),vec3(13.,5.,1.95));
        sum+=cabinDisc(a,v,display-local,.021,vec3(0.,.945,-.326),tint*.96);
        sum+=cabinDisc(a,v,vec3(.106*s,.431,1.975)-local,.009,vec3(-s,0.,0.),vec3(6.1,1.57,.38));
    }
    // A lamp over the circular pressure door and a cooler source seen
    // down the short passage. The lip of the hatch masks the latter.
    vec3 brow=vec3(.05,.553,1.727);
    sum+=cabinDisc(a,v,brow-p,.019,vec3(0.,-.82,.57),vec3(12.,8.8,4.4));
    vec3 hatch=vec3(.05,.484,1.67);
    vec2 crossing=mix(hatch.xy,p.xy,clamp(.045/max(.001,p.z-hatch.z),0.,1.));
    float clear=1.-smoothstep(.067,.088,length(crossing-vec2(.05,.444)));
    sum+=clear*cabinDisc(a,v,hatch-p,.018,vec3(0.,-.3,.95),vec3(6.,5.8,4.4));
    // The outboard task lamps light the inclined banks of toggles.
    for(int i=0;i<2;i++){
        float s=i==0?-1.:1.;
        sum+=cabinDisc(a,v,vec3(.143*s,.467,1.948)-p,.013,vec3(-s*.33,-.94,-.12),vec3(19.,9.2,3.4));
    }
    // Light from the two small CRTs meets under the central rib.
    // The baffled edges shield the glazing from this diffuse return.
    sum+=vec3(.021,.029,.034)*a.base*smoothstep(.415,.458,p.y);
    return sum;
}
