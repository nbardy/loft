// Snell at both faces of a parallel slab restores the original direction.
// Its ray origin, however, moves by the difference of the two chords on
// the interior plane. rd points into the glass and n points out.
fn paneShift(rd:vec3f,n:vec3f,ior:f32,thickness:f32)->vec3f {
    let inside=refract(rd,n,1./ior);
    return thickness*(inside/max(.001,-dot(n,inside))-rd/max(.001,-dot(n,rd)));
}

// Ray / box intersections in bridge space only. Both side lights and
// the windshield look into the same cabin, including reflected views.
// Keep this furniture out of the silhouette, shadow and AO marches.
fn cabin(o:vec3f,rd:vec3f,fp:f32)->vec3f {
    let inv=1./select(min(rd,vec3f(-1.e-6)),max(rd,vec3f(1.e-6)),rd>=vec3f(0));
    let bounds=select(vec3f(-.281,.266,1.77),vec3f(.281,.611,2.167),rd>=vec3f(0));
    let reach=(bounds-o)*inv;
    var t=min(reach.x,min(reach.y,reach.z));
    var local=vec3f(0.);
    var item=-1;
    // Two flight stations and one shared throttle quadrant. Both the
    // headrests and the console front edges clear the inner laminate.
    let centers=array<vec3f,4>(vec3f(.078,.419,1.878),vec3f(.078,.508,1.848),
                               vec3f(.062,.345,2.035),vec3f(0,.331,1.967));
    let sizes=array<vec3f,4>(vec3f(.048,.070,.028),vec3f(.032,.020,.018),
                             vec3f(.043,.034,.033),vec3f(.017,.051,.061));
    for(var i=0;i<7;i++) {
        let j=i/2;
        let h=sizes[j];
        let delta=centers[j]*vec3f(select(1.,-1.,(i&1)==1),1.,1.)-o;
        let start=delta*inv-h*abs(inv);
        let end=delta*inv+h*abs(inv);
        let enter=max(start.x,max(start.y,start.z));
        if enter>0. && enter<t && enter<min(end.x,min(end.y,end.z)) {
            t=enter;
            local=(rd*t-delta)/h;
            item=j;
        }
    }
    let q=o+rd*t;
    let live=1.-smoothstep(.002,.012,fp+.008*t);
    let amber=vec3f(2.31,.506,.065);
    let cyan=vec3f(.065,.887,1.27);
    if item<0 {
        let wall=vec2f(q.x+.45*q.z,q.y+.21*q.z);
        let ribs=smoothstep(.384,.48,abs(fract(wall.x*15.)-.5));
        let row=1.-smoothstep(.004,.008+fp,abs(wall.y-.835));
        let lamp=step(.49,fract(62.*wall.x))*row;
        return vec3f(.019,.031,.038)*(1.-.77*ribs)+cyan*(.017+.37*lamp*live);
    }
    let a=abs(local);
    let top=a.y>=max(a.x,a.z);
    if item<2 {
        let edge=smoothstep(.77,.97,min(a.x,max(a.y,a.z)));
        let strap=1.-smoothstep(.07,.12+fp*14.,abs(a.x-.59));
        let leather=vec3f(.152,.032,.016)*(.52+.48*max(local.z,local.y));
        let belt=select(.0,strap,item==0);
        return mix(leather,vec3f(.012,.014,.019),.87*belt)+cyan*(.015+.073*edge);
    }
    if !top {return vec3f(.013,.024,.03)+.041*cyan*a.y;}
    if item==3 {
        let keys=step(.42,fract(4.*local.z))*step(a.x,.73);
        return vec3f(.028,.018,.014)+amber*mix(.18,keys,live);
    }
    let screen=1.-smoothstep(.68,.81+fp*8.,max(a.x,a.z));
    let sweep=abs(length(local.xz)-.47);
    let dial=1.-smoothstep(.026,.08+fp*9.,min(sweep,a.z));
    let lamps=step(.82,a.x)*step(.37,fract(3.*local.z));
    return vec3f(.014,.023,.035)+cyan*screen*(.22+live*dial)+amber*lamps*.67*live;
}
// Five-bit stencil rows. A repaired name plate on the near side of the neck.
fn lettering(uv:vec2f)->f32 {
    let k=vec2u(clamp(uv,vec2f(0),vec2f(.999))*vec2f(48.,7.));
    let row=array<u32,8>(
        0x2307062eu,0x210f421fu,0x231f5251u,0x210f421fu,
        0x339ace71u,0x0842108eu,0x08421084u,0x22a21084u)[k.x/6u];
    let upper=array<u32,8>(14u,31u,30u,31u,17u,14u,31u,17u)[k.x/6u];
    let strip=select((row>>((6u-k.y)*5u))&31u,upper,k.y==0u);
    return f32(((strip<<1u)>>(5u-k.x%6u))&1u);
}
fn reactorHue()->vec3f {
    let amber=mix(vec3f(1.,.125,.014),vec3f(1.,.379,.049),smoothstep(.15,.408,burn.z));
    return mix(amber,vec3f(1.,.648,.223),smoothstep(.455,.985,burn.z+.317*burn.w));
}
fn reactorPower()->f32 {
    // Give the idle breath its own dynamic range. The hottest gas tends toward white.
    return .104+7.49*sq(smoothstep(.127,.438,burn.z))+9.4*smoothstep(.441,1.,burn.z)+11.*burn.w;
}
// The heat belongs to the fixed chamber. Sample the two adjacent vents
// in world azimuth, including across the -pi/pi seam on the port side.
fn chamberLight(xy:vec2f)->f32 {
    let sector=atan2(xy.y,xy.x)/sectorPitch;
    let j=i32(floor(sector));
    return mix(flyLight[j&7],flyLight[(j+1)&7],smoothstep(0.,1.,fract(sector)));
}
fn reflectedHeat(p:vec3f,n:vec3f,v:vec3f,base:vec3f,metal:f32)->vec3f {
    // The nearest patch of drum lights the inside of each stave. Treat the
    // jet as a second finite source that extends aft past the lower runners.
    let t=clamp(-p.z,1.389,2.081);
    let radius=lanternWidth(t)-.038;
    let fromDrum=vec3f(p.xy*radius/max(.001,length(p.xy)),-t)-p;
    let d2=dot(fromDrum,fromDrum);
    let light=fromDrum*inverseSqrt(d2+.00021);
    let lobe=reflect(-v,n);
    let diffuse=saturate(.066+.934*dot(n,light));
    let gloss=pow(saturate(dot(lobe,light)),8.)*metal;
    let flux=chamberLight(p.xy);
    let energy=.19*reactorPower()+(1.1+3.7*flyPressure)*flux;
    let drum=energy*(.29*diffuse+.22*gloss)/(1.+17.*d2);
    let jet=vec3f(0,0,-2.252-.42*burn.w)-p;
    let range2=dot(jet,jet);
    let dir=jet*inverseSqrt(range2+.001);
    let flame=burn.w*(6.5*saturate(.055+dot(n,dir))+10.*metal*pow(saturate(dot(lobe,dir)),11.))/(1.+3.5*range2);
    let reflectance=mix(base,vec3f(.144,.132,.119),.51*metal);
    let outflow=emberLight.xyz-p;
    let range=dot(outflow,outflow);
    let lamp=outflow*inverseSqrt(.001+range);
    let spill=emberLight.w*(2.4*saturate(dot(n,lamp))+5.*metal*pow(saturate(dot(lobe,lamp)),13.))/(1.+4.*range);
    return reflectance*(reactorHue()*(drum+flame)+vec3f(1.,.105,.012)*spill)*smoothstep(.978,1.32,-p.z);
}
// For a radial shear followed by rotation the normal goes through
// inverse transpose. Undo the rotation first on the way into the chart.
fn staveNormal(n:vec3f,axis:f32,slope:f32,toRest:bool)->vec3f {
    let a=rot(n.xy,-axis);
    var rt=vec2f(a.x,-n.z);
    if toRest {
        rt=rot(rt,.79*burn.y);
        rt.y+=slope*rt.x;
    } else {
        rt.y-=slope*rt.x;
        rt=rot(rt,-.79*burn.y);
    }
    return normalize(vec3f(rot(vec2f(rt.x,a.y),axis),-rt.y));
}
// Long tool strokes and the compressed shoulders of a folded sheet.
// The narrow residual becomes slope variance once it leaves the pixel.
fn planished(c:Coat,p:vec3f,fp:f32,detail:f32)->Coat {
    let axis=vec3f(.87,1.,.061);
    let tangent=axis-dot(c.n,axis)*c.n;
    let band=1.-smoothstep(.0005,.0037,fp);
    let streak=grain3(p*vec3f(268.,241.,12.))-.5;
    let strength=.123*detail;
    let rough4=sq(sq(c.rough))+.04167*strength*strength*(1.-band*band);
    let brushed=normalize(c.n+strength*streak*band*tangent);
    return Coat(c.color,brushed,sqrt(sqrt(rough4)),c.metal,c.glow);
}
fn pigment(hit:vec3f,normal:vec3f,v:vec3f,region:f32,fp:f32)->Coat {
    var p=hit;
    var n=normal;
    var id=region;
    var axis=0.;
    var slope=0.;
    if region>20. {
        axis=staveAxis(hit.xy);
        let rest=closedStave(hit,axis);
        p=vec3f(rot(rest.xy,axis),-rest.z);
        let station=rest.z-journal.y;
        if station>0. && station<.84 {slope=.1*flyPressure*bowRate*cos(bowRate*station);}
        n=staveNormal(normal,axis,slope,true);
        id=region-20.;
    }
    let flight=any(burn!=vec4f(0.));
    let s=vec3f(abs(p.x),p.yz);
    let q=podLocal(s);
    let nacelle=s.x>.956+sculpt().y*.11;
    let rear=p.z< -.783;
    let d=frameRig().w;
    let low=grain3(p*4.6);
    let med=grain3(p*29.);
    let fine=1.-smoothstep(.001,.006,fp);
    let grit=mix(.5,grain3(p*146.),fine);
    let micro=mix(.5,grain3(379.*p),1.-smoothstep(.0005,.0025,fp));
    let bump=(vec3f(grit,grain3(p*146.+42.),grain3(p*146.-19.))-.5)*fine*d;
    if id==6. || id==16. {
        let paneNormal=select(normalize(vec3f(0.,1.,.729)),normalize(vec3f(sign(p.x),.416,.4972)),id==16.);
        let cosine=saturate(dot(v,paneNormal));
        let ior=1.51;
        let f0=sq((ior-1.)/(ior+1.));
        let fresnel=f0+(1.-f0)*pow(1.-cosine,5.);
        let path=bridgeGlass*inverseSqrt(1.-(1.-cosine*cosine)/sq(ior));
        let absorb=exp(-vec3f(26.,9.,5.)*path);
        let back=p-vec3f(0,.088*sculpt().x,0)-v*(bridgeGlass/max(.001,cosine))
                 +paneShift(-v,paneNormal,ior,bridgeGlass);
        let light=cabin(back,-v,fp)*absorb*sq(1.-fresnel);
        // F0 in Coat.color with metal=1 suppresses the opaque diffuse lobe.
        // The transport pass supplies its real reflected sky or hull ray.
        return Coat(vec3f(f0),normalize(n+.009*bump),.069+.048*med,1.,light);
    }
    if id==5. {
        let collector=select(vec2f(.4*p.x+p.y,p.z),vec2f(p.y-.231*p.z,p.z),p.z>.32);
        let mosaic=abs(fract(collector*vec2f(18.,16.))-.5);
        let boundary=smoothstep(.425,.479,max(mosaic.x,mosaic.y));
        let grid=sin(dot(collector,vec2f(1150.,336.)))*fine;
        let mosaicTone=grain3(vec3f(floor(collector*vec2f(18.,16.)),6.));
        let silk=vec3f(.008,.033,.056)*(.55+.33*med+.157*grid+.51*mosaicTone);
        return Coat(mix(silk,vec3f(.019,.024,.028),boundary),normalize(n+.028*bump),.367+.147*boundary,.88,vec3f(.001,.004,.006));
    }
    if id==15. {
        let frame=smoothstep(.409,.486,abs(fract(s.x*26.)-.5));
        return Coat(vec3f(.01,.024,.03),n,.21,.75,vec3f(.038,.096,.119)*(1.-frame));
    }
    if id==12. {
        let glow=select(vec3f(14.,.22,.065),vec3f(.23,13.,1.44),p.x>0.);
        return Coat(vec3f(.02,.04,.02),n,.23,.36,glow);
    }
    if id==13. {
        let strip=smoothstep(.15,.39,fract(p.z*87.));
        return Coat(vec3f(.04,.05,.06),n,.32,.61,vec3f(3.7,3.24,2.76)*strip);
    }
    if id==7. && flight {
        if -p.z>2.23 {
            let face=length(p.xy);
            let lens=.62+.23*cos(176.*face)+1.08*exp(-57.*face);
            return Coat(vec3f(.131,.049,.012),n,.391,.444,lens*reactorPower()*reactorHue());
        }
        // As on the bridge, use the specular channel alone for quartz.
        // Keep a dark red return between the individually projected sparks.
        let flux=chamberLight(p.xy);
        let nv=saturate(dot(n,v));
        let f0=sq((1.46-1.)/(1.46+1.));
        let fresnel=f0+(1.-f0)*pow(1.-nv,5.);
        let body=vec3f(1.,.063,.011)*(.007+.053*sq(flux)+.041*burn.w);
        // Same local chord as the mesh. Widen the far hoop image with
        // the footprint and conserve its integrated flash at distance.
        let farZ=p.z-2.*length(p.xy)*nv*v.z;
        let gap=min(abs(farZ+1.564),min(abs(farZ+1.81),abs(farZ+2.005)));
        let width=sqrt(sq(.006)+sq(1.7*fp));
        let glint=flux*(.35+.65*flyPressure)*(.006/width)/(1.+sq(gap/width));
        let warm=body+vec3f(.81,.256,.032)*glint;
        // The blue limb runs across the curved wall, independent of
        // the warm pulse. Its width is in reflected direction space.
        let r=reflect(-v,n);
        let spread=sqrt(sq(.032)+sq(2.*fp/max(.12,length(p.xy))));
        let limb=(.032/spread)/(1.+sq((r.y+.352)/spread));
        let cool=vec3f(.49,.78,1.24)*limb*(.11+.65*fresnel);
        return Coat(vec3f(f0),normalize(n+.006*bump),.089+.037*med,1.,warm*(1.-fresnel)+cool);
    }
    if id==7. {
        let profile=1.-.74*smoothstep(.23,.36,abs(p.z+1.701));
        let core=vec3f(8.4,2.69,.163)*profile*(.66+.47*med);
        return Coat(vec3f(.159,.064,.013),n,.46,.38,core);
    }
    if id==8. {
        let r=length(q.xy);
        let heat=vec3f(.46,.98,1.61)*(.42+.14*cos(r*243.)+1.37*exp(-20.*r));
        return Coat(vec3f(.074,.104,.16),n,.36,.463,heat);
    }

    // Broad service panels, with angular charts for the nacelles and collar.
    // Restrict cut lines to structural surfaces. Avoid an even tile grid on
    // bolts, braces and hoses.
    var uv=vec2f(p.z,p.x);
    if abs(n.x)>abs(n.y) {uv=vec2f(p.z,p.y);}
    if abs(n.z)>max(abs(n.x),abs(n.y)) {uv=p.xy;}
    let azimuth=atan2(q.y,q.x);
    let aftAngle=atan2(p.y,s.x);
    var chart=uv*vec2f(4.04,6.141);
    if abs(p.x)<.372 && p.z>1.46 {
        chart=vec2f((p.z+.34*p.y)*4.62,p.x*8.8+.324*step(.128,s.x));
    }
    if nacelle {
        chart=vec2f((q.z-.246)*3.086,(azimuth+.19634954)*2.546479);
        if q.z<.242 && q.z> -.293 {chart=vec2f((q.z+.091)*3.061,(azimuth+.3926991)*1.2732395);}
    }
    if rear {chart=vec2f((-p.z-.79)*4.169,(aftAngle+.09817477)*5.092958);}
    if !nacelle && !rear {chart.x+=.218*floor(chart.y);}
    let u=fract(chart);
    let cell=grain3(vec3f(floor(chart),1.17));
    let dist=min(u,1.-u)*vec2f(1.48,1.);
    let gap=min(dist.x,dist.y);
    let aa=max(.002,fp*3.47);
    let skin=select(.0,1.,id==1. || id==2.);
    let seam=(1.-smoothstep(.002,.011+aa,gap))*.01/(.01+aa*.43)*skin;
    let folded=(1.-smoothstep(.009,.028+aa,gap))*skin;
    let bolt=1.-smoothstep(.008,.013+aa,length(dist-vec2f(.049,.04)));
    let row=abs(fract(u.x*23.+.5)-.5);
    let rivet=1.-smoothstep(.007,.013+aa,length(vec2f(row*.105,dist.y-.035)));
    let salt=mix(.5,grain3(p*vec3f(177.,202.,16.)),fine);
    let abrasion=grain3(p*vec3f(55.,41.,9.));
    let grease=smoothstep(.39,.865,.38*low+.309*med+.173*grit+.158*abrasion+.21*folded);
    let worn=grit*.47+med*.344+.186*micro;
    let iron=vec3f(.102,.096,.079);
    let pearl=vec3f(.48,.415,.313);
    var base=mix(iron,pearl,.329+.619*cell);
    var rough=.382+.118*low;
    var metal=.562;
    var glow=vec3f(0);
    // Enamel carries a broad white highlight over diffuse ivory. Cold
    // rolled steel, the black backing and copper piping have distinct F0.
    if id==1. && !rear {
        base=mix(base,vec3f(.511,.457,.364),.35);
        metal=.21;
        rough=.296+.114*low;
    }
    if id==2. {
        base=mix(vec3f(.173,.178,.183),vec3f(.411,.398,.362),cell);
        metal=.79;
        rough=.255+.143*abrasion;
    }
    if id==3. {base=vec3f(.032,.034,.035)*(.51+cell);metal=.44;rough=.488;}
    if id==4. {
        base=vec3f(.448,.233,.099)*(.616+.54*cell);
        metal=.882;
        rough=.211+.124*abrasion;
    }
    // The rear attachment is red oxide over flaking cream enamel.
    if rear && abs(p.z+.896)<.114 && length(p.xy)>.522 {
        let arc=fract(16.*aftAngle/3.14159265+.5);
        let thinned=.31*low+.24*med+.26*grit+.19*salt;
        let pigment=smoothstep(.349,.617,thinned);
        let wornBand=step(.042,arc)*step(arc,.961)*step(abs(p.z+.896),.077);
        base=mix(pearl,vec3f(.217,.043,.022),pigment*wornBand);
        if flight || chromeAmount>0. {
            // Bright paint survives in the center. Worn edges still expose
            // the original cream undercoat, even on the polished hull.
            let red=vec3f(.613,.039,.015)*(.85+.31*med);
            base=mix(pearl,red,(.465+.535*pigment)*wornBand);
        }
        metal=.31;
    }
    if nacelle && q.z>.247 && id==1. {
        base=mix(iron,pearl,.495+.26*cell+.162*abrasion);
        rough=.192+.081*abrasion;
        metal=.866;
    }
    if nacelle && abs(q.z+.069)<.016 && id<3. {
        base=mix(base,vec3f(.421,.245,.074),.672);
    }
    // The service band ends just inside its two metal ferrules. Scuffs
    // cut first through the red topcoat, then through the ivory primer.
    let sleeve=nacelle && id==1. && abs(q.z-.017)<.026;
    if sleeve {
        let lip=1.-smoothstep(.001,.009,.026-abs(q.z-.017));
        let chip=d*smoothstep(.59,.78,.47*worn+.31*salt+.22*med+.19*lip);
        base=mix(vec3f(.529,.048,.017)*(.87+.24*cell),pearl,chip);
        rough=.31+.083*chip;
        metal=.13;
    }
    if abs(p.z-1.697)<.059 && id==2. {
        base=mix(base,vec3f(.246,.043,.025),.83*smoothstep(.24,.57,worn));
    }
    // Small oxidized lettering over a cracked sun disc, on the side plate.
    if id==14. {
        let y=neckSection(p.z).y;
        let signUV=vec2f((1.049-p.z)*sign(p.x)/.102,(p.y-y+.078)/.071);
        let disc=length(signUV*vec2f(1.4,1.))-.046*(grit-.5);
        base=mix(iron,vec3f(.45,.131,.021),1.-smoothstep(.82,.867,disc));
        let xy=vec2f(signUV.x*.5+.5,.51-signUV.y*2.15);
        if all(xy>=vec2f(0)) && all(xy<vec2f(1)) {
            let letters=lettering(xy);
            base=mix(vec3f(.061,.043,.017),vec3f(.861,.719,.392),letters);
            glow=vec3f(.27,.161,.07)*letters;
        }
    }
    // The alternating depth of inspection lids and louvres is visible at a
    // grazing key. Preserve large uninterrupted areas on the intake skin.
    if nacelle && abs(q.z-.076)<.165 {
        let rail=abs(azimuth-.54);
        let oil=smoothstep(.63,.81,.37*med+.44*salt+.19*grit);
        base*=1.-.39*oil*d;
        let hatch=abs(vec2f(q.z-.135,rail*.23))-vec2f(.051,.046);
        let line=max(hatch.x,hatch.y);
        if line<.003 {
            base*=.612+.211*smoothstep(-.001,.002,line);
            let grill=step(.64,fract(q.z*84.))*step(line,-.009);
            base*=1.-.61*d*fine*grill;
        }
        if abs(azimuth-.788)<.052 && abs(q.z-.067)<.096 {
            let marking=step(.526,fract(q.z*29.-azimuth));
            base=mix(base,vec3f(.42,.233,.068),.76*marking);
        }
    }
    if p.y>.476 && length(vec2f(p.x-.169,p.z+.371))<.05 {
        let a=atan2(p.z+.371,p.x-.169);
        let ring=length(vec2f(p.x-.169,p.z+.371));
        let struts=smoothstep(.61,.88,cos(8.*a));
        base=mix(vec3f(.301,.092,.025),vec3f(.457,.419,.314),max(struts,step(ring,.016)));
    }
    if id==1. && s.x<.344 && p.z>1.742 && p.z<1.867 && p.y>.497 {
        let vent=step(.14,s.x)*step(.7,fract(113.*p.z));
        base*=1.-.68*vent*d*fine;
    }
    let sub=abs(fract(chart*vec2f(2.,3.))-.5);
    let hatch=step(.488,cell)*step(.247,u.x)*step(.119,dist.y);
    let joint=smoothstep(.47-aa,.498,max(sub.x,sub.y))*hatch;
    let vent=step(.65,cell)*step(.382,u.x)*step(u.x,.582)*step(.224,u.y)*step(u.y,.706);
    let grille=vent*smoothstep(.248,.611,fract(u.x*36.));
    let localDetail=select(1.,.26,nacelle || p.z>1.48);
    let tooling=d*skin*(.31*joint+.761*grille)*localDetail;
    let scrapes=smoothstep(.73,.862,salt)*fine;
    let exposed=smoothstep(.44,.674,worn)*saturate(.48*folded+.461*scrapes);
    // Polish the plate faces before etching them. Leave the identification
    // marks, copper hardware, red collars, hoses, glass and solar cells alone.
    let band=rear && abs(p.z+.896)<.114 && length(p.xy)>.522;
    let paint=band || sleeve || abs(p.z-1.697)<.059 || (nacelle && abs(q.z+.069)<.016)
        || (p.y>.476 && length(vec2f(p.x-.169,p.z+.371))<.05);
    if chromeAmount>0. && skin>0. && !paint {
        let amount=chromeAmount*(.985-.12*d*grease);
        let value=dot(base,vec3f(.2126,.7152,.0722));
        let nickel=vec3f(.685,.763,.852)*(.349+1.07*value);
        base=mix(base,nickel,amount);
        rough=mix(rough,.112+.049*low+.056*abrasion,amount);
        metal=mix(metal,.977,amount);
    }
    let polish=chromeAmount*skin*select(1.,0.,paint);
    let dirt=d*grease*(1.-.54*polish);
    let bare=exposed*d*skin;
    base=mix(base,vec3f(.548,.479,.366),bare);
    metal=mix(metal,.933,bare);
    base*=1.-.84*d*seam;
    base*=1.-fine*(tooling+d*skin*(.59*rivet+.571*bolt));
    base*=1.-.57*dirt-d*(.26*(.5-grit)+.31*(.5-low)+.117*(.5-salt));
    rough+=.171*dirt+.084*d*(grit-.5)-.093*bare;
    metal-=.186*dirt;
    // Track the orange oxide runoff below the upper hinges and smear
    // lubricant downstream from the jib bearings in object space.
    let runoff=smoothstep(.49,.804,.6*salt+.25*med+.15*low);
    let along=exp(-8.*abs(q.z+.195))*step(.29,q.z+.6);
    if nacelle {
        let trail=exp(-sq((azimuth-.58)*7.))*along;
        base*=1.-d*(.53*trail+.163*runoff);
        rough+=.078*runoff;
    }
    if id==1. && s.x<.338 && p.y>.361 && abs(p.z+.226)<.382 {
        let hatchEdge=smoothstep(.19,.61,abs(fract(p.z*7.3)-.5));
        base*=1.-d*runoff*hatchEdge*.33;
    }
    // Turned titanium exhaust petals blue from the root outwards.
    // Keep longitudinal polish streaks in the metal's own polar chart.
    var tilt=vec3f(sign(u.y-.5),.437,sign(u.x-.5));
    var toolingSlope=vec3f(0.);
    if nacelle {
        let circum=vec3f(-sign(p.x)*sin(azimuth),cos(azimuth),0.);
        tilt=select(sign(u.y-.5)*circum,vec3f(0.,0.,sign(u.x-.5)),dist.x<dist.y);
        let brushed=skin*d*(salt-.5);
        toolingSlope=.054*brushed*circum;
        rough+=.142*brushed;
        if id==2. && q.z< -.347 {
            let temper=smoothstep(.356,.536,-q.z+.035*(med-.5));
            let oxide=mix(vec3f(.363,.181,.073),vec3f(.112,.157,.239),temper);
            base=mix(base,oxide,.47+.35*temper);
            rough+=.053*temper;
        }
    }
    // A plate's slight crown bends a long reflection even after the
    // smaller scratches fall below a pixel. Resolve more on polished skins.
    let crown=.013*skin*d*(cell-.5)*vec3f(2.*u.y-1.,.37,2.*u.x-1.);
    // A countersunk screw turns toward the key on one side and away on
    // the other. Smooth out the radial derivative before it becomes a dot.
    let radial=dist-vec2f(.049,.04);
    let pin=radial*inverseSqrt(dot(radial,radial)+1.e-6)*sign(.5-u);
    let shoulder=bolt*(1.-bolt)*skin*d*fine;
    let dimple=vec3f(pin.y*.87,pin.y,pin.x)*(.93*shoulder);
    var sn=normalize(n+(.089-.063*polish)*bump+.218*d*(folded-seam)*tilt+toolingSlope+crown+dimple);
    if skin>0. && d>0. {
        let stock=rolledLayer(Coat(base,sn,clamp(rough,.085,.97),saturate(metal),glow),
                               p,n,fp,d,id==2.,paint,polish,region>20.,axis);
        sn=stock.n;
        base=stock.color;
        rough=stock.rough;
        metal=stock.metal;
    }
    if region>20. {
        // Cut the service slots and wear stripes in the unbent plate.
        let local=rot(p.xy,-axis);
        let face=length(local)-lanternWidth(-p.z);
        let edge=.38268343*local.x-.92387953*abs(local.y);
        let tangent=vec3f(-sin(axis),cos(axis),0.);
        // Segment the shoulder fins and runners along the closed plate.
        // The seam slope turns with the same shear as the rivets.
        let shoulder=rot(s.xy,-.947);
        let runner=vec2f(s.x-.218+.056*smoothstep(1.9,2.33,-s.z),s.y+.513-.235*sq(s.z+1.28));
        let shoe=id==1. && abs(runner.x)<.048 && abs(runner.y)<.036;
        let fin=id==2. && abs(shoulder.y)<.053 && abs(shoulder.x-.437+.24*sq(s.z+1.63))<.037;
        if shoe || fin {
            let run=select((-s.z-1.545)/.132,(-s.z-1.353)/.16,shoe);
            let lip=fract(run)-.5;
            let slot=smoothstep(.406,.482,abs(lip));
            let groove=1.-smoothstep(.004,.009+fp,abs(select(shoulder.x-.437+.24*sq(s.z+1.63),runner.y,shoe)));
            let mask=max(slot,groove)*(1.-smoothstep(.009,.026,fp));
            let painted=abs(floor(run)-select(3.,4.,shoe))<.5;
            base=mix(base,vec3f(.39,.061,.017),select(0.,.82,painted));
            base=mix(base,vec3f(.033,.038,.046),.87*mask);
            sn=normalize(sn+vec3f(0.,0.,.22*mask*sign(lip)));
            rough=mix(rough,.28,.42);
        }
        if id==1. && abs(face)<.013 && abs(p.z+1.533)<.151 {
            let stripe=1.-smoothstep(.005,.007+fp,abs(edge-.093));
            base=mix(base,vec3f(.52,.071,.019),stripe*(.93-.46*grease));
            metal=mix(metal,.32,stripe);
        }
        if id==2. && face>.016 && abs(local.y)<.022 && abs(p.z+1.583)<.068 {
            let ventRow=fract((-p.z-1.516)/.027)-.5;
            let cut=(1.-smoothstep(.18,.24+fp*12.,abs(ventRow)))*(1.-smoothstep(.003,.012,fp));
            base*=1.-.83*cut;
            sn=normalize(sn+vec3f(0.,0.,.28*sign(ventRow)*cut));
        }
        if id==3. && abs(face+.031)<.007 {
            let line=fract((-p.z-1.486-.4*edge)/.078);
            let tread=smoothstep(.02,.09,line)*(1.-smoothstep(.29,.36,line));
            let relief=tread*(1.-smoothstep(.008,.021,fp));
            base=mix(base,vec3f(.204,.197,.167)*(.71+.33*med),relief);
            rough-=.112*relief;
            sn=normalize(sn+.21*relief*sign(local.y)*tangent);
        }
        if id==4. {
            base=mix(base,vec3f(.52,.202,.063),.59);
            rough=.215+.12*grease;
            metal=.87;
        }
        sn=staveNormal(sn,axis,slope,false);
    }
    if rear {
        if flight {glow+=reflectedHeat(hit,sn,v,base,metal);}
        else {glow+=vec3f(.096,.032,.002)*exp(-8.*abs(p.z+1.637))*(.75+.25*low);}
    }
    if nacelle {
        let led=exp(-36.*length(q-vec3f(0,.249,.229)));
        glow+=select(vec3f(.419,.009,.001),vec3f(.009,.45,.039),p.x>0.)*led;
    }
    return Coat(base,sn,clamp(rough,.085,.97),saturate(metal),glow);
}
