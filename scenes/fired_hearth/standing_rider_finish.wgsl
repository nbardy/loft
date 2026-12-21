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

fn rideSurface(p:vec3f,rd:vec3f,n:vec3f,l:vec3f,id:f32,pitch:f32,ao:f32,sun:f32)->vec3f {
    let heat=sandHaze();
    let cfg=lightSettings();
    let nv=saturate(dot(-rd,n));
    let fp=pitch/max(.36,nv);
    let nl=saturate(dot(n,l));
    let nh=saturate(dot(n,normalize(l-rd)));
    let key=vec3f(4.06,2.94,1.93)*cfg.x*sun;
    // The deck returns some of the grazing key to the shadowed sleeve.
    let fromDeck=smoothstep(6.05,6.53,p.y)*(1.-smoothstep(6.61,8.55,p.y));
    let reflected=vec3f(.168,.108,.063)*fromDeck*saturate(.52-.49*n.y);
    let fill=(mix(vec3f(.37,.178,.086),vec3f(.325,.425,.588),.5+.5*n.y)+reflected)*ao;
    let light=fill+key*nl;
    let edge=pow(1.-nv,2.8);
    let rim=vec3f(1.58,1.13,.664)*ao*cfg.y*saturate(.38+dot(n,l)+.32*n.y);
    let leather=id==7. || (id>=34. && id<=36.) || id==38. || id==39.;
    if id<20. || leather || id>=60. {
        var col=vec3f(0.);
        if id>=60. {
            col=drawPlume(p,n,-rd,l,pitch,id-60.,key,fill);
        } else if leather {
            col=strapped(p,n,-rd,l,pitch,id,key,fill);
        } else if id>=9. && id<=11. && p.y>2.55 {
            col=peltTrim(p,n,-rd,l,pitch,id,key,fill);
        } else {col=rhinoSurface(p,rd,n,l,id,pitch,ao,sun);}
        let deck=onDeck(p);
        if id==5. && p.y>2.65 {
            let arc=2.2*atan2(abs(deck.z),deck.y+2.42);
            let uv=vec2f(deck.x-.086*sin(arc*1.34)+.084,arc);
            let twill=fract(vec2f(uv.x+uv.y,uv.x-uv.y)*3.83);
            let welt=min(abs(twill.x-.5),abs(twill.y-.5))*.26;
            let wire=saddleStitch(uv.x,welt-.004,.43*fp);
            let ud=grain3(deck*14.)-.5;
            let age={{LEATHER_CONTROL}}().z;
            let fromStrap=abs({{GIRTH}}(deck).x);
            let sweat=1.-smoothstep(.09,.265,fromStrap+.034*ud);
            let fuzz=(grain3(deck*127.)-.5)*(1.-smoothstep(.003,.013,fp));
            let dust=smoothstep(2.11,3.15,arc+.37*ud)*(.47+ud+.43*fuzz);
            let wool=indigoWool(uv,fp,vec4f(.16,1.-ao,ud,0.),nv,light);
            col=mix(wool,vec3f(.38,.173,.071)*light,.74*wire);
            col*=1.+.35*fuzz-.45*sweat-.16*age;
            col+=vec3f(.06,.026,.011)*light*max(0.,dust)*age;
        }
        if id==4. || id==12. {
            let fiber=grain3(deck*vec3f(11,2.2,13))-.5;
            let pores=(grain3(deck*89.)-.5)*(1.-smoothstep(.005,.024,fp));
            let detail=vec4f(.14+.52*edge+.28*ao,1.-ao,fiber,pores);
            if id==4. {
                let run=deck.z+.017*sin(4.*deck.x)+.012*fiber;
                let ring=sin(112.*length(vec2f(deck.y,abs(run)-.5))+4.*fiber);
                if abs(deck.y)<.03 && abs(deck.x)<1.17 && abs(deck.z)<.927 {
                    let distanceToSeam=abs(fract(run*3.79)-.5)/3.79;
                    col*=mix(.42,1.,smoothstep(.001,.003+fp,distanceToSeam));
                }
                col*=.83+.33*fiber+.105*ring*(1.-smoothstep(.009,.032,fp));
            } else {
                let turns=sin(163.*(p.x+.24*p.y)+11.*fiber);
                col*=.79+.14*turns*(1.-smoothstep(.009,.03,fp))+.21*pores;
            }
        }
        if id==15. && p.x> -2.2 && p.y<6.5 {
            let metalChart=select(deck,p,p.x<-.08);
            let mottling=grain3(metalChart*55.)-.5;
            let copper=smoothstep(.21,.77,grain3(metalChart*17.)+.56*mottling);
            let patina=mix(vec3f(.92,.77,.62),vec3f(.245,.362,.308),copper);
            col*=mix(vec3f(.97,.92,.84),patina,{{LEATHER_CONTROL}}().z);
        }
        if id==13. {
            let dry=grain3(deck*22.)-.5;
            let scrape=(grain3(deck*122.)-.5)*(1.-smoothstep(.003,.015,fp));
            col*=.54+.147*dry+.106*scrape;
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
            vec2f(palm.z,palm.y+.029),vec3f(.42,.46,.77),key,fill);
    } else if tag==9. {
        let inv=transpose(k.spine);
        let seam=abs(b.y-.171+.087*b.x)-.046;
        col=harnessFinish(b,inv*side,inv*view,inv*sunDir,pitch/commanderScale,29u,
            vec2f(uv.x,seam),vec3f(.24,.47*smoothstep(.002,.036,seam),.32),key,fill);
    } else if tag==10. {
        let patchUV=(transpose(badgeFrame(k,1.))*(q-shoulderOn(k,1.))).xy*.843;
        col=relicGlaze(patchUV,true,fp,light,key*nl,nh);
    } else if tag==12. {
        let twist=sin(243.*q.z+100.*q.x+114.*q.y);
        col=light*vec3f(.423,.224,.077)*(.84+.16*twist*(1.-smoothstep(.007,.019,fp)));
    }
    return col+rim*edge*select(.29,.58,tag==6. || tag==2.);
}
