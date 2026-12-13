// Project along the incoming ray onto three sloping cabin planes. Their
// offsets are measured from the window slope, so the overhead ribs move
// in front of the instruments and the two seat backs as the eye moves.
fn cabin(p:vec3f,v:vec3f,fp:f32)->vec3f {
    let height=p.y-.088*sculpt().x-canopy(p.z);
    let rate=max(.088,v.y+.729*v.z);
    let rear=p.xz-v.xz*((.193+height)/rate);
    let seat=p.xz-v.xz*((.117+height)/rate);
    let near=p.xz-v.xz*((.068+height)/rate);
    let wall=vec2f(abs(rear.x)-.097,rear.y-1.777);
    let u=fract(wall*vec2f(74.,107.));
    let leds=step(.43,grain3(vec3f(floor(wall*vec2f(61.,84.)),5.)));
    let bank=step(abs(wall.x),.194)*step(abs(wall.y),.295);
    let dots=smoothstep(.066,.19,min(min(u.x,u.y),min(1.-u.x,1.-u.y)));
    let back=vec3f(.008,.012,.017)+vec3f(.037,.082,.104)*bank*leds*dots;
    let chair=abs(vec2f(abs(seat.x)-.089,seat.y-1.935))-vec2f(.039,.049);
    let pilot=1.-smoothstep(-.002,.002+fp,length(max(chair,vec2f(0)))-.012);
    var inside=mix(back,vec3f(.007,.008,.011),pilot);
    let arch=abs(abs(near.y-1.932+.12*abs(near.x))-.087);
    if arch<.007 || abs(abs(near.x)-.162)<.009 {inside=vec3f(.042,.062,.068);}
    let dash=vec2f(abs(near.x)-.084,near.y-2.069);
    if all(abs(dash)<vec2f(.064,.029)) {
        let lit=fract(dash*vec2f(80.,108.));
        let light=select(vec3f(.072,.289,.351),vec3f(1.4,.412,.043),dash.x>.029);
        inside=vec3f(.012,.016,.019)+light*step(.35,lit.x)*step(.44,lit.y);
    }
    return inside*(1.-.67*smoothstep(.005,.013,fp));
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
fn pigment(p:vec3f,n:vec3f,v:vec3f,id:f32,fp:f32)->Coat {
    let s=vec3f(abs(p.x),p.yz);
    let q=podLocal(s);
    let nacelle=s.x>.956+sculpt().y*.11;
    let rear=p.z< -.783;
    let d=frameRig().w;
    let low=grain3(p*4.6);
    let med=grain3(p*29.);
    let grit=grain3(p*146.);
    let fine=1.-smoothstep(.001,.006,fp);
    let micro=grain3(379.*p);
    let bump=(vec3f(grit,grain3(p*146.+42.),grain3(p*146.-19.))-.5)*fine*d;
    if id==6. {
        let tint=vec3f(.004,.019,.032)*(.78+.37*low);
        return Coat(tint,normalize(n+.016*bump),.204,.815,cabin(p,v,fp));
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
    let salt=grain3(p*vec3f(177.,202.,16.));
    let abrasion=grain3(p*vec3f(55.,41.,9.));
    let grease=smoothstep(.39,.865,.38*low+.309*med+.173*grit+.158*abrasion+.21*folded);
    let worn=grit*.47+med*.344+.186*micro;
    let iron=vec3f(.102,.096,.079);
    let pearl=vec3f(.48,.415,.313);
    var base=mix(iron,pearl,.329+.619*cell);
    var rough=.382+.118*low;
    var metal=.562;
    var glow=vec3f(0);
    if id==2. {base=mix(vec3f(.152,.148,.141),vec3f(.375,.36,.31),cell);}
    if id==3. {base=vec3f(.037,.036,.031)*(.51+cell);metal=.681;rough=.457;}
    if id==4. {base=vec3f(.218,.151,.087)*(.616+.54*cell);metal=.722;}
    // The rear attachment is red oxide over flaking cream enamel.
    if rear && abs(p.z+.896)<.114 && length(p.xy)>.522 {
        let arc=fract(16.*aftAngle/3.14159265+.5);
        let thinned=.31*low+.24*med+.26*grit+.19*salt;
        let pigment=smoothstep(.349,.617,thinned);
        let wornBand=step(.042,arc)*step(arc,.961)*step(abs(p.z+.896),.077);
        base=mix(pearl,vec3f(.217,.043,.022),pigment*wornBand);
        metal=.31;
    }
    if nacelle && q.z>.247 && id==1. {
        base=mix(iron,pearl,.495+.26*cell+.162*abrasion);
        rough-=.113;
        metal=.811;
    }
    if nacelle && abs(q.z+.069)<.016 && id<3. {
        base=mix(base,vec3f(.421,.245,.074),.672);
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
    base=mix(base,vec3f(.548,.479,.366),exposed*d);
    base*=1.-.84*d*seam;
    base*=1.-fine*(tooling+d*skin*(.59*rivet+.571*bolt));
    base*=1.-d*(.57*grease+.26*(.5-grit)*fine+.31*(.5-low)+.117*(.5-salt));
    rough+=d*(.171*grease+.084*(grit-.5)*fine-.139*exposed);
    metal-=d*.186*grease;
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
    let tilt=vec3f(sign(u.y-.5),.437,sign(u.x-.5));
    let sn=normalize(n+.098*bump+.114*d*(folded-seam)*tilt);
    if rear {glow+=vec3f(.096,.032,.002)*exp(-8.*abs(p.z+1.637))*(.75+.25*low);}
    if nacelle {
        let led=exp(-36.*length(q-vec3f(0,.249,.229)));
        glow+=select(vec3f(.419,.009,.001),vec3f(.009,.45,.039),p.x>0.)*led;
    }
    return Coat(base,sn,rough,metal,glow);
}
