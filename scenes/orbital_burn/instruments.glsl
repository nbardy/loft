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

// Staggered impressions of a rounded punch. The height is a compact
// quartic dome, so its gradient goes to zero before the next stamp.
// Offset each row and vary punch depth without opening a seam.
vec3 vinylStamp(vec2 q){
    q.x+=.49*mod(floor(q.y),2.);
    vec2 cell=floor(q);
    vec3 h=fract(cell.xyx*vec3(.1031,.1030,.0973));
    h+=dot(h,h.yzx+33.33);
    h=fract((h.xxy+h.yzz)*h.zyx);
    vec2 d=fract(q)-.5+.102*(h.xy-.5);
    float cap=max(0.,1.-5.*dot(d,d));
    return (.68+.52*h.z)*vec3(-1.43*d*cap,cap*cap);
}

// All three figures share the mould frame, fixed to the ledge in both
// viewers. Evaluate derivatives before the material branch. No screen
// coordinates enter the pattern and no implicit texture reads follow.
void miniatureFinish(inout Alloy a,vec3 p,vec3 n,vec3 tint,vec2 chart,float code){
    vec3 dx=dFdx(p),dy=dFdy(p),nx=dFdx(n),ny=dFdy(n);
    float span=fwidth(chart.x);
    // Keep the inspection palette in step with instruments.wgsl.
    bool enamel=code==166.;
    if(code!=158. && code!=159. && !enamel)return;
    vec3 q=(p-vec3(.052,.390,2.023))/.00055;
    float pixel=sqrt(max(dot(dx,dx),dot(dy,dy)))/.00055;
    float variance=min(.044,(dot(nx,nx)+dot(ny,ny))/12.);
    vec3 base=pow(tint,vec3(2.2));
    float rough=.213;
    if(!enamel){
        // The dry brush catches the proud tips. Keep the pressed pattern
        // across the rolled flanks, the underside and the fronts of knees.
        float pitch=code==158.?.91:.64;
        float keep=1.-smoothstep(.18,.51,pixel/pitch);
        float tip=.19;
        vec3 slope=vec3(0.);
        if(keep>0.){
            vec3 w=n*n;
            w*=w;
            w/=w.x+w.y+w.z;
            vec3 r=q/pitch;
            r+=.19*sin(r.yzx*1.27)+.31*sin(r.zxy*.84);
            vec3 x=vinylStamp(r.zy),y=vinylStamp(r.xz),z=vinylStamp(r.xy);
            tip=mix(tip,dot(w,vec3(x.z,y.z,z.z)),keep);
            slope=keep*(w.x*vec3(0.,x.y,x.x)+w.y*vec3(y.x,0.,y.y)+w.z*vec3(z.xy,0.));
        }
        // A parting ridge follows the split of the two mould halves.
        // Only the torso has this split. The limb plugs are separate.
        float rub=0.;
        if(code==158.){
            bool amber=tint.r>tint.g,blue=tint.b>tint.g;
            float side=abs(chart.x);
            float line=1.-smoothstep(.05,.19,pixel);
            float seam=q.z/.137;
            float bead=exp(-seam*seam)*line*(1.-smoothstep(.11,.20,side));
            slope.z-=.51*seam*bead;
            // The long neck bends up through the stencil. Give the rex
            // tapered pine-green bars and the other two broken saddles.
            float neck=smoothstep(-39.,-26.,q.x)*(q.y-14.);
            float along=amber?q.x+.84*neck:blue?q.x:q.x-.39*q.y;
            float phase=along*(amber?.197:.212)+.11*sin(.71*along)+.21*side;
            float fade=1.-smoothstep(.48,1.81,pixel);
            float reach=.47+.082*sin(2.81*floor(phase)+.63);
            float edge=.043+.09*pixel+.36*span;
            float bar=abs(fract(phase)-.5)+side*(amber?.22:.39);
            float stripe=(1.-smoothstep(.20-edge,.20+edge,bar))*
                         (1.-smoothstep(reach-edge,reach+edge,side))*fade;
            float crown=1.-smoothstep(.04,.42,side);
            if(amber){
                // Leave the muzzle and the cheek below the eye clean.
                float clear=smoothstep(-23.,-18.,q.x);
                stripe*=1.-clear;
                crown*=1.-clear;
            }
            vec3 wash=amber?vec3(.57,.28,.17):blue?vec3(.31,.57,.68):vec3(.29,.48,.38);
            rub=.36*crown+.64*stripe;
            base*=mix(vec3(1.),wash,rub);
            vec3 throat=amber?vec3(.84,.536,.20):blue?vec3(.33,.56,.51):vec3(.46,.49,.133);
            float margin=.633+.021*cos(along*1.7)*fade+.018*(tip-.19);
            float width=.033+.51*span;
            base=mix(base,throat,smoothstep(margin-width,margin+width,side));
            base+=bead*.043;
        }
        base*=1.+.30*(tip-.19);
        rough=.409-.112*tip-.054*rub;
        // Lost stamp slopes broaden the lobe. Smooth enamel on the pupil
        // retains the reflected lamp disc even beside the pebbled brow.
        variance+=.005*(1.-keep*keep);
        n=normalize(n-slope+n*dot(slope,n));
    }
    a.normal=n;
    vec3 axis=abs(n.z)<.92?vec3(0.,0.,1.):vec3(1.,0.,0.);
    a.tangent=normalize(axis-n*dot(axis,n));
    a.base=base;
    a.rough=sqrt(sqrt(rough*rough*rough*rough+variance));
}
