{{KIT}}
{{FUR}}
{{TACK}}
fn rigLight()->vec4f {return vec4f(lightSettings().xy,1.09,0.);}
{{GROOM}}

// Keep the atmosphere in scene-linear light. A broad source scatters behind
// the braced figure. The three ridges stay registered during an orbit.
fn dustHorizon(rd:vec3f,l:vec3f,density:f32)->vec3f {
    let az=vec3f(rd.x,0,rd.z)/max(.001,length(rd.xz));
    let sun=pow(saturate(dot(l,rd)),5.);
    let high=vec3f(.45,.341,.256)+vec3f(.145,.197,.22)*smoothstep(.2,.82,rd.y);
    let low=vec3f(1.68,.823,.344);
    let turn=vec3f(0,.12*controls().x,0);
    let cloud=grain3(az*3.2+rd*4.+turn)+.36*grain3(rd*9.2+turn);
    let air=mix(low,high,smoothstep(.02,.77,rd.y))*(.835+.29*cloud)
            +vec3f(3.54,2.54,1.43)*sun*(.75+.39*cloud);
    let y=rd.y;
    let a=.014+.083*grain3(az*4.5)+.023*grain3(az*17.)+.006*grain3(az*52.);
    let b=.044*grain3(az*9.+31.)+.017*grain3(az*20.)-.008;
    let c=.029*grain3(az*11.+17.)-.012;
    let distant=mix(vec3f(.42,.171,.069),air,.48+.27*cloud);
    var land=mix(distant,air,smoothstep(a-.003,a+.003,y));
    land=mix(.69*distant,land,smoothstep(b-.002,b+.002,y));
    land=mix(vec3f(.536,.236,.084),land,smoothstep(c-.0015,c+.0015,y));
    let veil=(1.-smoothstep(.0,.142,y))*(.38+.31*cloud);
    land=mix(land,low+.43*sun,veil);
    return mix(distantPlain(rd,l,density),land,sandHaze());
}

// Sample broad dust banks at the closest point on the ray. Integrate
// the smooth chord only up to the opaque hit, leaving the forearm and
// rein crisp against the luminous gap between the banks.
fn driftingDust(source:vec3f,ro:vec3f,rd:vec3f,l:vec3f,t:f32,cfg:vec4f)->vec3f {
    return sandBanks(source,ro,rd,l,t,cfg,1.);
}
fn sandBanks(source:vec3f,ro:vec3f,rd:vec3f,l:vec3f,t:f32,cfg:vec4f,rear:f32)->vec3f {
    let base=dustLight(source,ro,rd,l,t,cfg);
    let heat=sandHaze();
    if heat<.001 || min(ro.z,ro.z+t*rd.z)>-1.1 {return base;}
    let light=saturate(dot(rd,l));
    let phase=controls().x;
    var outCol=base;
    for(var i=0;i<3;i++){
        let center=array(vec3f(-6.8,4.16,-10.1),vec3f(9.7,3.77,-8.2),vec3f(3.34,.53,-5.51))[i];
        let radii=array(vec3f(6.98,6.52,5.87),vec3f(7.32,5.69,4.71),vec3f(7.2,3.41,3.54))[i];
        let a=(ro+travel()-center)/radii;
        let b=rd/radii;
        let inv=1./dot(b,b);
        let mid=-dot(a,b)*inv;
        let q=a+mid*b;
        let d2=dot(q,q);
        if d2>=1.62 || mid< -8. || mid>t+8. {continue;}
        let p=(q*radii+center)-phase*vec3f(1.15,.49,-.34);
        let x=p*.56;
        let curl=grain3(x*.54)+.42*grain3(x*1.49);
        let wind=vec3f(.54,.92,.68)*x+vec3f(.54*curl,.16*p.x,.24*curl);
        let haze=grain3(wind)+.54*grain3(wind*2.78)+.26*grain3(wind*7.21)+.125*grain3(wind*18.07);
        let depth=max(0.,.846-d2+.83*(haze-.96)+.235*(curl-.55));
        let span=sqrt(depth*inv);
        let path=max(0.,min(t,mid+span)-max(0.,mid-span));
        let tau=select(1.,rear,i==1)*.31*cfg.z*path*depth*(1.-smoothstep(1.17,1.62,d2));
        let sunward=saturate(.44+.31*q.y+.22*dot(q,l)+.36*(curl-.52));
        let glow=mix(vec3f(.353,.129,.047),vec3f(1.71,.731,.247),sunward);
        let silver=vec3f(1.68,1.13,.59)*pow(light,4.)*sunward*exp(-.97*tau);
        outCol=mix(outCol,glow+silver,1.-exp(-tau*heat));
    }
    return outCol;
}

// A low-frequency donor at a second hit. Only diffuse return belongs
// here. A glint reflected towards the camera cannot also light the pad.
fn returnDye(id:f32)->vec3f {
    if id==0. {return vec3f(.139,.101,.083);}
    if id==5. || id==26. {return vec3f(.027,.047,.088);}
    if id==4. || id==11. {return vec3f(.086,.037,.018);}
    if id==6. || id==12. || id==13. || id==10. {return vec3f(.345,.195,.08);}
    if id==15. || id==16. {return vec3f(.068,.039,.016);}
    if id>=60. {return vec3f(.243,.154,.082);}
    return vec3f(.142,.056,.022);
}

// Six azimuths cover the outer three quarters of the cosine-weighted
// hemisphere. The normal probe already supplied by the tracer covers
// the centre. The same cones measure lost sky and replacement radiance.
struct SaddleLight { diffuse:vec4f, reflection:vec3f }
fn saddleLight(p:vec3f,n:vec3f,l:vec3f,id:f32,ao:f32,sunlight:vec3f,rd:vec3f)->SaddleLight {
    let day=vec3f(.316,.403,.544);
    let earth=vec3f(.353,.183,.084);
    let sky=mix(earth,day,.5+.5*n.y);
    let extent=abs(p-vec3f(.32,5.44,0.))-vec3f(2.58,1.99,3.08);
    let local=1.-smoothstep(0.,.63,max(extent.x,max(extent.y,extent.z)));
    // The sun is already in the direct term. Reflect only sky and sand.
    let mirror=reflect(rd,n);
    let window=mix(earth,day,.5+.5*mirror.y);
    if local<=0. {return SaddleLight(vec4f(sky*ao,1.),window*ao);}
    let t=skin_tangent(n,vec3f(.13,1.,.17));
    let b=cross(n,t);
    var indirect=.25*sky*ao;
    var aperture=.25*ao;
    // Reuse the visibility cones. Normalizing their weights preserves a
    // constant sky as the reflected direction crosses between two probes.
    let centre=pow(saturate(dot(mirror,n)),5.);
    var total=2.*centre;
    var reflected=total*window*ao;
    for(var i=0;i<6;i++){
        let a=(f32(i)+.19)*1.04719755;
        let dir=.61*n+.7924019*(t*cos(a)+b*sin(a));
        var passThrough=1.;
        var bounce=vec3f(0.);
        var r=.034;
        for(var j=0;j<3;j++){
            let probe=p+r*dir;
            let h=scene(probe);
            // A ray travels inside its own cone at a grazing angle.
            // Discount the base plane so a flat strap never shadows itself.
            let overlap=1.-smoothstep(-.078,select(.33,.158,h.y==id),h.x/r);
            let amount=overlap*passThrough;
            if amount>.001 {
                let face=-dir;
                let hit=probe+face*max(-h.x,0.);
                let direct=saturate(dot(face,l))*mappedSun(hit,face,2.);
                bounce+=amount*returnDye(h.y)*(sunlight*direct+.67*mix(earth,day,.5+.5*face.y));
                passThrough*=1.-overlap;
            }
            if passThrough<.015 {break;}
            r*=3.14;
        }
        indirect+=.125*(passThrough*mix(earth,day,.5+.5*dir.y)+bounce);
        aperture+=.125*passThrough;
        let weight=.002+pow(saturate(dot(mirror,dir)),5.);
        total+=weight;
        reflected+=weight*(passThrough*window+bounce);
    }
    let diffuse=mix(vec4f(sky*ao,1.),vec4f(indirect*(.49+.51*ao),aperture),local);
    return SaddleLight(diffuse,mix(window*ao,reflected/total,local));
}

// Cast bronze has a dark oxide skin which scatters light. High spots
// expose the underlying metal. The sky reflection sees the same opening
// as the wool, with only the broad horizon surviving the casting texture.
fn claspLight(q:vec3f,n:vec3f,v:vec3f,l:vec3f,fp:f32,age:f32,env:vec4f,key:vec3f)->vec3f {
    let pit=grain3(q*38.);
    let fine=continuum_band_gain(fp,59.,146.);
    let rasp=(grain3(q*vec3f(91.,177.,56.))-.5)*fine;
    let peen=grain3(q*83.)-.5;
    let face=grain3(q*11.4+.27*pit);
    let t=skin_tangent(n,vec3f(0,1,0));
    let m=normalize(n+(.172*peen+.19*rasp)*t+(.16*rasp+.14*(pit-.5))*cross(n,t));
    let oxide=saturate(.13+.35*age+.79*(1.-env.w)+.28*(.5-face)+.55*(.5-pit)-.31*rasp);
    let r=clamp(.44+.113*age+.21*oxide+.088*peen,.42,.76);
    let f0=vec3f(.609,.366,.159)*(.74+.21*face+.21*rasp);
    let basis=transpose(continuum_surface_frame(m));
    let bright=continuum_smooth_ggx_lobe(basis*v,basis*l,r,f0);
    let horizon=smoothstep(-.91,.97,reflect(-v,m).y);
    let sky=mix(vec3f(.091,.052,.027),vec3f(.51,.495,.46),horizon);
    let glint=sky*env.w*env.w*f0+3.14159265*bright*key*saturate(dot(m,l));
    let rust=mix(vec3f(.106,.049,.014),vec3f(.029,.053,.041),smoothstep(.5,.79,oxide));
    return mix(glint,rust*(env.rgb+key*saturate(dot(m,l))),oxide);
}

fn rideSurface(p:vec3f,rd:vec3f,n:vec3f,l:vec3f,id:f32,pitch:f32,ao:f32,sun:f32)->vec3f {
    let heat=sandHaze();
    let cfg=lightSettings();
    let nv=saturate(dot(-rd,n));
    let fp=pitch/max(.36,nv);
    let nl=saturate(dot(n,l));
    let nh=saturate(dot(n,normalize(l-rd)));
    let daylight=vec3f(4.06,2.94,1.93)*cfg.x;
    let incoming=saddleLight(p,n,l,id,ao,daylight,rd);
    let env=incoming.diffuse;
    let key=daylight*sun;
    let fill=env.rgb;
    let light=fill+key*nl;
    let edge=pow(1.-nv,2.8);
    let rim=vec3f(1.58,1.13,.664)*ao*cfg.y*env.w*sun*saturate(.38+dot(n,l)+.32*n.y);
    let leather=id==7. || (id>=34. && id<=36.) || id==38. || id==39.;
    if id<20. || leather || id>=60. {
        var col=vec3f(0.);
        let deck=onDeck(p);
        let aged={{LEATHER_CONTROL}}().z;
        if id>=60. {
            col=drawPlume(p,n,-rd,l,pitch,id-60.,key,fill);
        } else if leather {
            col=strapped(p,n,-rd,l,pitch,id,key,fill,incoming.reflection);
        } else if id>=9. && id<=11. && p.y>2.55 {
            col=peltTrim(p,n,-rd,l,pitch,id,key,fill);
        } else if id==15. && p.x> -2.2 && p.y<6.5 {
            let metalChart=select(deck,p,p.x<-.08);
            col=claspLight(metalChart,n,-rd,l,fp,aged,env,key);
        } else if id==5. && p.y>2.65 {
            let arc=2.2*atan2(abs(deck.z),deck.y+2.42);
            // Slip is upward. Pull the moving surface back to its sewn chart.
            let pad={{FELT_CHART}}(deck,controls().x);
            let uv=vec2f(deck.x-.086*sin(arc*1.34)+.084,arc+pad.y);
            let twill=fract(vec2f(uv.x+uv.y,uv.x-uv.y)*3.83);
            let welt=min(abs(twill.x-.5),abs(twill.y-.5))*.26;
            let wire=saddleStitch(uv.x,welt-.004,.43*fp);
            let ud=grain3(deck*14.)-.5;
            let age={{LEATHER_CONTROL}}().z;
            let fromStrap=abs(pad.x);
            let sweat=1.-smoothstep(.09,.265,fromStrap+.034*ud);
            let nap=1.-.42*sweat*saturate(pad.z/.022);
            let fuzz=(grain3(deck*127.)-.5)*(1.-smoothstep(.003,.013,fp))*nap;
            let dust=smoothstep(2.11,3.15,arc+.37*ud)*(.47+ud+.43*fuzz);
            // Warp and weft are part of the cloth chart, including at
            // a fold. Their broad slubs survive after the yarn disappears.
            let lift=grain3(vec3f(uv*vec2f(83.,13.),2.73))-.5;
            let fibre=grain3(vec3f(uv*vec2f(29.,217.),5.58))-.5;
            let weave=continuum_band_gain(fp,82.,164.);
            let warp=sin((uv.x+.001*ud)*755.+.42*lift);
            let weft=cos((uv.y+.001*lift)*824.+.33*fibre);
            let flecks=weave*(.15*warp*weft+.43*fibre)+.42*fuzz+.34*lift;
            let midnight=vec3f(.011,.025,.067);
            let worn=vec3f(.042,.068,.127);
            let dye=mix(midnight,worn,saturate(.25+.24*ud+.27*age+.24*flecks));
            let lint=saturate(.16*dust+.19*age*lift+.09*(1.-env.w));
            let wool=mix(dye,vec3f(.125,.088,.05),lint)*(1.+flecks*.63);
            let stitch=vec3f(.226,.127,.063)*(.83+.26*lift);
            let fibreLightIn=fill+key*(.88*nl+.12*smoothstep(-.17,.79,dot(n,l)));
            col=mix(wool,stitch,.76*wire)*fibreLightIn*(1.-.37*sweat);
        } else if id==4. || id==6. || id==12. || id==13. {
            // Dry fibre, unfinished cedar and the stretched drum skin
            // lose the clear rim that belongs on horn and living skin.
            let broad=grain3(deck*vec3f(7.,2.1,13.))-.5;
            let keep=continuum_band_gain(fp,62.,127.);
            let pores=(grain3(deck*151.)-.5)*keep;
            let matLight=fill+key*(.87*nl+.13*smoothstep(-.09,.82,dot(n,l)));
            if id==4. {
                let run=deck.z+.017*sin(4.*deck.x)+.012*broad;
                let vein=grain3(vec3f(deck.x*6.,(deck.y+.026*broad)*92.,run*68.))-.5;
                let ring=sin(112.*length(vec2f(deck.y,abs(run)-.5))+4.*broad);
                col=vec3f(.084,.034,.015)*matLight*(.92+.49*broad+.53*vein+.35*pores+.13*ring*keep);
                if abs(deck.y)<.03 && abs(deck.x)<1.17 && abs(deck.z)<.927 {
                    let distanceToSeam=abs(fract(run*3.79)-.5)/3.79;
                    col*=mix(.42,1.,smoothstep(.001,.003+fp,distanceToSeam));
                }
            } else if id==13. {
                let drum=turn(tilt(deck-vec3f(1.09,-.26,1.32),-.32),1.376);
                let wipe=1.-smoothstep(.09,.345,length(drum.xy+vec2f(.024,-.057))+.046*broad);
                let chalk=grain3(drum*33.+.65*broad)-.5;
                col=mix(vec3f(.312,.194,.094),vec3f(.141,.069,.027),wipe)*matLight;
                col*=.9+.48*chalk+.34*broad+.38*pores;
            } else {
                let turns=sin(188.*(deck.x+.39*deck.y+deck.z)+7.*broad);
                let jute=select(vec3f(.289,.158,.07),vec3f(.291,.13,.032),id==6.);
                col=jute*matLight*(.93+.21*turns*keep+.61*pores+.31*broad);
            }
        } else {
            col=litRhino(p,rd,n,l,id,pitch,ao,sun,vec4f(fill,.86));
        }
        // Warm bounce under the belly, and a cooler shoulder above the dust bed.
        let haze=(1.-smoothstep(.12,3.5,p.y))*smoothstep(-2.,3.,-p.z);
        col=mix(col,col*vec3f(1.06,.954,.81)+vec3f(.019,.006,.002),.77*heat);
        return mix(col,vec3f(1.25,.55,.217),haze*heat*.36);
    }
    let k=ridingPose();
    let q=riderSpace(p);
    let side=normalize(riderSpace(p+n)-q);
    let view=normalize(riderSpace(p-rd)-q);
    let sunDir=normalize(riderSpace(p+l)-q);
    if id>=40. {
        let inv=transpose(k.skull);
        let face=faceChart(q,k);
        // The brow band and braid clips share the metal on the cuirass.
        if id==48. {
            let d=grain3(135.*face)-.5;
            return agedBronze(vec4f(.74,1.-ao,d,.37*d),.08,nh,light,key*nl);
        }
        let bounce=fill+ao*vec3f(.175,.119,.072)*saturate(dot(side,k.skull[2]));
        return groom(face,inv*side,inv*view,inv*sunDir,id-40.,pitch/(commanderScale*1.122),key,bounce,.77*rim)
               +edge*rim*.19;
    }
    let tag=id-20.;
    let b=transpose(k.spine)*(q-k.pelvis);
    let grain=grain3(22.*b)-.5;
    let fleck=(grain3(129.*b)-.5)*(1.-smoothstep(.006,.019,fp));
    let rub=saturate(.16+.42*edge+.32*grain);
    let detail=vec4f(rub,1.-ao,grain,fleck);
    let uv=vec2f(.191*atan2(b.x,b.z+.00001),b.y);
    var col=light*vec3f(.46,.266,.084);
    if tag<=3. || tag==13. {
        col=pawCoat(q,k,side,view,sunDir,pitch/commanderScale,tag,key,fill);
    } else if tag<=5. {
        col=lionFur(vec3f(.42,.206,.087),tag,q,side,normalize(view+sunDir),light,nl*sun);
    } else if tag==6. {
        col=indigoWool(uv,fp,detail,nv,light);
    } else if tag==7. || tag==8. {
        let oxide=select(saturate(.72+.31*grain-.31*rub),.13,tag==8.);
        let worn=select(detail,vec4f(.77,1.-ao,grain,fleck),tag==8.);
        col=agedBronze(worn,oxide,nh,light,key*nl);
    } else if tag==17. {
        let grip=closestGrip(q,k);
        let inv=transpose(grip.hand);
        let palm=inv*(q-grip.wrist);
        col=harnessFinish(palm,inv*side,inv*view,inv*sunDir,pitch/commanderScale,37u,
            vec2f(palm.z,palm.y+.029),vec3f(.42,.46,.77),key,fill,incoming.reflection);
    } else if tag==9. {
        let inv=transpose(k.spine);
        let seam=abs(b.y-.171+.087*b.x)-.046;
        col=harnessFinish(b,inv*side,inv*view,inv*sunDir,pitch/commanderScale,29u,
            vec2f(uv.x,seam),vec3f(.24,.47*smoothstep(.002,.036,seam),.32),key,fill,incoming.reflection);
    } else if tag==10. {
        let patchUV=(transpose(badgeFrame(k,1.))*(q-shoulderOn(k,1.))).xy*.843;
        col=relicGlaze(patchUV,true,fp,light,key*nl,nh);
    } else if tag==12. {
        let twist=sin(243.*q.z+100.*q.x+114.*q.y);
        col=light*vec3f(.423,.224,.077)*(.84+.16*twist*(1.-smoothstep(.007,.019,fp)));
    }
    return col+rim*edge*select(.09,.24,tag==6. || tag==2.);
}
