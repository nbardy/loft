fn facial(p:vec3f)->vec3f {
    return vec3f(p.x,p.y-.104*smoothstep(1.24,2.51,-p.x),abs(p.z));
}
// x = height in metres, y = cavity visibility, z = remaining clay, w = fibre tint
fn finish(pos:vec3f,id:f32,pitch:f32,buckle:f32)->vec4f {
    let p=facial(pos);
    let g=grain3(pos*9.);
    let micro=mix(.5,grain3(pos*187.),1.-smoothstep(.002,.005,pitch));
    let fine=mix(.5,grain3(pos*418.),1.-smoothstep(.001,.003,pitch));
    let see=1.-smoothstep(.0015,.0045,pitch);
    if id==3. {
        // Measure across each local digit, following the same splay as feet.wgsl.
        let axis=select(vec2f(-.773+.035*sign(pos.z),.401),vec2f(1.28-.065*sign(pos.z),.397),p.x>0.);
        let pad=p.xz-axis;
        let lateral=roll(vec3f(pad.x+.119-.039*pad.y,abs(pad.y)-.138,0),-.82);
        let x=select((pad.y+.004)/.092,lateral.y/.079,abs(pad.y)>.098);
        let bands=keratinBands(p.y,x,grain3(pos*26.)-.5,pitch);
        let worn=grain3(pos*vec3f(58.,86.,55.));
        return vec4f(rigLight().z*bands.x+.00051*worn+.00024*micro,1.,0.,bands.y);
    }
    if id==1. || id==5. {
        let second=id==5.;
        let h=select(.795,.43,second);
        let base=select(1.087,1.322,second);
        let local=p-vec3f(select(-2.345,-2.067,second),base,0.);
        let shaftP=shaft(local,h);
        var q=vec3f(shaftP.x,p.y*.097,shaftP.z);
        let v=grain3(103.*q);
        let fibre=grain3(q*338.);
        let axis=atan2(shaftP.z,shaftP.x+.000001)*.16+.0025*(micro-.5)+.007*(g-.5);
        let linear=grain3(vec3f(axis*136.,p.y*3.,1.2));
        let split=smoothstep(.76,.885,linear)*smoothstep(.33,.59,grain3(q*23.));
        let stria=mix(.5,grain3(vec3f(axis*417.,p.y*16.,11.)),see);
        let wear=smoothstep(.06,.42,local.y);
        // Compress growth spacing near the polished tip. Fade unresolved bands.
        let rise=saturate(local.y/h);
        let arc=local.y*(1.+.22*rise)+.012*v+.008*g;
        let band=groove(sin(98.*arc),.52)*(1.-smoothstep(.004,.012,pitch))*(1.-.72*wear);
        let height=-.0012*band+.0014*v+.0013*stria-.0024*split+.00122*micro+.00052*see*fine+.00028*fine*see;
        return vec4f(height*(1.-.47*wear),1.-.62*split-.18*band,.0,.24*v+.12*fibre+.24*stria+.13*micro+.27*linear);
    }
    let eye=p.xy-vec2f(-1.91,1.226);
    let orbit=length(eye*vec2f(.78,1.));
    let leg=1.-smoothstep(.36,.84,p.y);
    let face=1.-smoothstep(-1.88,-1.45,p.x);
    let neck=groove(collar(p),.39);
    let cheek=groove(orbit,.302);
    let drift=vec3f(g,grain3(pos*11.+3.1),grain3(pos*13.-4.6))-.5;
    let bend=grain3(pos*47.)-.5;
    let q=pos+.024*drift+.0042*bend+.0017*micro;
    let s=cells((q+.008*drift+.0012*fine)*vec3f(66.,98.,71.));
    let c=cells((q+.002*micro)*vec3f(23.,26.,21.));
    let split=mix(.29,1.-smoothstep(.009,.157,s.x),1.-smoothstep(.002,.007,pitch));
    let clay=grain3(pos*3.8)*.38+g*.21+grain3(pos*26.)*.15+.1*micro+.16*c.z;
    // Lower legs carry rubbed-in dust. Break up the brittle crust above the wrist.
    let shelter=groove(hipSeam(p)-.076,.083)*groove(p.y-1.31,.55);
    let mud=(1.-.79*shelter)*(1.-.85*face)*(1.-.79*leg)*smoothstep(.566,.643,clay+.046*(p.y-1.1)+.097*(grain3(pos*1.91)-.5))*(1.-cheek);
    let flake=mudCoverage(mud,c.x,micro,pitch);
    // Compression lines run around the orbit, down the neck and across joints.
    let ank=p.y+.014*sin(13.*p.x+9.*p.z)+.012*drift.y;
    let wrist=p.x+.778;
    let inside=smoothstep(-.08,.11,wrist)*groove(wrist-.11,.238);
    let hinge=max(.68*groove(ank-.265,.112),groove(ank-.513,.153)*select(1.,inside,p.x<0.));
    let fold=leg*hinge*buckle*(1.-smoothstep(.004,.011,pitch));
    let lid=roll(vec3f(eye,0),.14);
    let radial=length(lid.xy*vec2f(.73,1.))+.012*drift.x+.007*bend;
    let fan=groove(radial-.093,.079)*(.38+.62*smoothstep(-.08,.05,lid.x-lid.y))
        *(1.-smoothstep(.002,.006,pitch))*(.77+.56*buckle);
    let sweep=ank-.24*wrist+.057*p.z+.011*bend;
    let lines=groove(sweep-.447,.018)+.75*groove(sweep-.501+.13*wrist,.013);
    // Keep phase in the rest chart and vary only amplitude with compression.
    let pleat=sin(368.*sweep+2.3*g+1.7*bend);
    let pleats=fold*groove(pleat,.51)*(.37+.63*micro)*(1.-smoothstep(.0016,.004,pitch));
    let wrinkle=.58*pleats+fold*mix(groove(sin(ank*121.+2.4*g),.59),lines,inside*smoothstep(.32,.42,p.y))+
        (.52+1.1*micro)*fan*groove(sin(radial*202.+3.*g),.62)+neck*groove(sin(91.*collar(q)+3.*g),.47);
    let furrow=groove(grain3(q*vec3f(11.,58.,27.))-.49,.097)*(.15+.41*fold+.34*face);
    let crack=(1.-.49*leg)*split*(.23+.68*smoothstep(.29,.69,g))*(1.-.7*cheek);
    let crease=abs(grain3(vec3f(q.x*39.,q.y*6.,q.z*21.))-.5);
    let leather=-.0017*groove(crease,.079)*(neck+.13*fold)+.0033*g+.0034*bend+.00152*micro+.0009*fine*see-.0013*crack-.0012*(1.-.6*leg+.35*fold)*s.y*(1.-smoothstep(.003,.009,pitch))-.0017*wrinkle-.0015*furrow;
    let scale=1.-smoothstep(.003,.011,pitch);
    let height=leather*(1.-.52*cheek)*(1.-.26*leg)+flake*(.0023+.0018*c.z-.0014*c.y)*(.27+.73*scale);
    return vec4f(height,clamp(1.-.46*crack-.23*wrinkle-.13*furrow-.28*mud*(1.-flake),.21,1.),flake,mix(s.z,.5,.72*leg));
}
// Material tags 6–15 share the same sun, occlusion and reflected sky as skin.
fn gear(p:vec3f,id:f32,n:vec3f,v:vec3f,l:vec3f,fp:f32,ao:f32,sh:f32)->vec3f {
    let q=drumSpace(p);
    let f=1.-smoothstep(.0016,.0048,fp);
    let pores=mix(.5,grain3(173.*p),f);
    let g=.56*grain3(24.*p)+.44*grain3(69.*p);
    let wear=smoothstep(.49,.77,g+.28*(pores-.5));
    var dye=vec3f(.083,.028,.012)*(.44+g);
    var metal=0.;
    var rough=.74;
    var bump=.08;
    switch i32(id) {
        case 6: {
            let y=p.y-.45*abs(p.z);
            let weave=sin(824.*p.x+g)*sin(761.*y+pores)*f;
            let seam=pow(quilt(p),28.);
            let edge=hem(p)+.012*(pores-.5)+.006*f*sin(758.*p.x);
            let braid=max(1.-smoothstep(.016,.026,edge),groove(edge-.042,.005+fp));
            let wool=vec3f(.016,.052,.126)*(.36+.81*g+.42*pores+.26*weave)*(1.-.34*seam);
            dye=mix(wool,vec3f(.39,.21,.055)*(.19+g+.52*pores),braid);
            dye=mix(dye,vec3f(.227,.16,.096),.53*wear*groove(edge,.14));
        }
        case 7: {
            let edge=min(abs(waist(p)),abs(throat(p)));
            let seam=abs(edge-.036);
            let grain=grain3(p*vec3f(83.,14.,56.));
            let scuff=max(smoothstep(.039,.05,edge+.009*(pores-.5)),smoothstep(.66,.88,grain+.38*(pores-.5)));
            let dash=cos(339.*(p.y-.69*abs(p.z))+grain);
            let stitch=groove(seam,.0034+fp*.46)*mix(.54,smoothstep(-.57,.03,dash),f);
            dye=mix(vec3f(.058,.018,.009),vec3f(.23,.091,.034),scuff)*(.21+grain+.53*pores);
            dye=mix(dye*(1.-.61*groove(seam,.006)),vec3f(.58,.361,.152),stitch);
            rough=.54+.14*pores;
        }
        case 8,9,10: {
            let oxide=(1.-.68*groove(brow(p),.018)*select(0.,1.,id==9.))*smoothstep(.439,.677,g+.31*(pores-.5))*select(1.,.42,id==9.);
            let steel=mix(vec3f(.096,.122,.146),vec3f(.456,.432,.361),groove(brow(p),.014));
            let brass=mix(vec3f(.287,.124,.028),vec3f(.69,.402,.114),g);
            dye=mix(select(brass,steel,id==9.),vec3f(.029,.064,.049),oxide);
            rough=.285+.372*oxide;
            metal=.94-.69*oxide;
            bump=.093+.072*oxide;
            if id==9. {
                let edge=groove(browTrim(p),.016+fp);
                let seat=groove(rivetSeat(p),.009+fp);
                let burnish=edge*(.36+.64*wear);
                let file=grain3(vec3f(p.x*21.,brow(p)*245.,p.z*32.));
                dye=mix(vec3f(.062,.081,.098)*(.64+.58*g+.22*f*(file-.5)),
                         vec3f(.39,.345,.26),burnish)*(1.-.64*seat);
                rough=.51+.11*oxide+.09*f*(file-.5)-.19*burnish;
                metal=.82-.39*seat;
                bump=.027+.041*oxide;
            }
        }
        case 11,13: {
            let a=atan2(q.y,q.z+.00001);
            let wood=.7*grain3(q*vec3f(5.,47.,57.))+.3*grain3(q*vec3f(13.,168.,183.));
            dye=mix(vec3f(.038,.012,.005),vec3f(.346,.153,.054),smoothstep(.12,.87,wood));
            if id==13. {dye*=vec3f(1.12,.64,.48)*(1.-.69*smoothstep(.937,.999,cos(a*20.)));}
        }
        case 12: {
            let twist=sin(571.*p.x+347.*p.y+329.*p.z+g);
            dye=vec3f(.495,.316,.143)*(.36+.64*g+.61*pores+.18*twist*f);
        }
        case 14: {
            let r=length(q.yz);
            let stitch=groove(r-.198,.004)*smoothstep(-.42,.04,cos(72.*atan2(q.y,q.z+.00001)));
            dye=mix(vec3f(.422,.276,.133),vec3f(.099,.044,.018),max(stitch,.64*smoothstep(.16,.231,r)))*(.24+g+.48*pores);
        }
        default: {}
    }
    let noise=vec3f(pores,grain3(p*87.),grain3(p*73.))-.5;
    let m=normalize(n+bump*noise*(.41+.59*f));
    let r=reflect(-v,m);
    let sky=vec3f(.235,.309,.465)*(.75+.52*m.y)+vec3f(.25,.147,.085)*max(0.,.37-m.y);
    let sun=vec3f(2.78,2.21,1.62)*sh*rigLight().x;
    let env=mix(vec3f(.17,.096,.047),vec3f(.85,1.07,1.35),smoothstep(-.38,.45,r.y));
    let alpha=sqrt(pow(rough,4.)+.012*(1.-f));
    let spec=pow(saturate(dot(m,normalize(v+l))),2./(alpha*alpha))/(alpha*alpha*5.);
    let fres=mix(vec3f(.04),dye,metal);
    return (dye*(1.-metal)*(sky*ao+sun*saturate(dot(m,l)))+fres*(sun*spec+env*ao*select(1.,.76,id==9.)))*sqrt(ao);
}
// Curvature of the level set from its projected Hessian, divided by
// gradient magnitude because the deformed field is not unit-speed.
fn inspectField(p:vec3f,n:vec3f,mode:i32)->vec3f {
    let center=dist(p);
    let shade=.48+.52*saturate(dot(n,normalize(vec3f(-.4,.8,.6))));
    let neutral=vec3f(.24,.26,.29);
    if mode==3 {
        let delta=center-assembly(p,false).x;
        let hue=select(vec3f(.05,.55,.96),vec3f(1.25,.35,.035),delta<0.);
        return shade*mix(neutral,hue,1.-exp(-abs(delta)/.036));
    }
    let h=.012;
    let u=normalize(cross(n,select(vec3f(0,1,0),vec3f(1,0,0),abs(n.y)>.89)));
    let v=cross(n,u);
    let a=dist(p+h*u)+dist(p-h*u)-2.*center;
    let c=dist(p+h*v)+dist(p-h*v)-2.*center;
    let e=(u+v)*(.70710678*h);
    let twiceB=2.*(dist(p+e)+dist(p-e)-2.*center)-a-c;
    if mode==1 {
        let slope=max(.05,(dist(p+.003*n)-dist(p-.003*n))/.006);
        let mean=(a+c)/(.000288*slope);
        let hue=select(vec3f(.044,.34,.86),vec3f(1.1,.39,.11),mean>0.);
        return shade*mix(neutral,hue,1.-exp(-abs(mean)*.19));
    }
    // The line field is unoriented. Fade nearly umbilic patches to gray.
    let gap=length(vec2f(a-c,twiceB));
    if gap<1.e-8 {return shade*neutral;}
    let angle=.5*atan2(twiceB,a-c);
    let d1=worldDir(u*cos(angle)+v*sin(angle));
    return shade*mix(neutral,d1*d1,smoothstep(.00004,.00047,gap));
}

fn surface(world:vec3f,rd:vec3f,ng:vec3f,l:vec3f,tag:f32,pitch:f32,ao:f32,sh:f32)->vec3f {
    if inspectMode()!=0 {return inspectField(world,ng,inspectMode());}
    if world.y<.084 && rd.y<-.012 {
        let soil=soilHit(world-rd*(world.y/rd.y),rd);
        if soil.y>world.y {return soilColor(soil,l,.5,0.,0.,vec3f(0));}
    }
    let id=floor(tag);
    let weight=4.*fract(tag);
    let p=rest(world);
    let q=facial(p);
    if id>=6. {return gear(p,id,ng,-rd,l,pitch,ao,sh);}
    let refl=reflect(rd,ng);
    if id==2. {
        let iris=length(q.xy-vec2f(-1.91,1.226));
        let gleam=smoothstep(.975,.999,dot(refl,normalize(vec3f(-.34,.29,.89))));
        let glint=vec3f(1.17)*gleam+vec3f(.139,.197,.295)*smoothstep(.24,.51,refl.y+.27*grain3(7.*refl))*(.32+.68*grain3(14.*refl));
        return vec3f(.005,.003,.002)+vec3f(.048,.019,.006)*groove(iris-.027,.009)*(grain3(256.*q)+.44)*ao+glint*sqrt(ao);
    }
    var n=ng;
    var base=vec3f(.32,.261,.21);
    var cavity=1.;
    var rough=.82;
    var film=0.;
    let light=rigLight();
    // Signed normal curvature along the vertical tangent. A return
    // beneath a lip puts both tangent probes inside the surface.
    let axis=normalize(cross(ng,select(vec3f(1,0,0),vec3f(0,0,1),abs(ng.x)>.9)));
    let bend=dist(world+.017*axis)+dist(world-.017*axis)-2.*dist(world);
    let pocket=max(1.-smoothstep(.48,.96,ao),.78*smoothstep(.001,.009,-bend));
    {
        let a=max(.00062,pitch*.62);
        let tu=normalize(cross(ng,select(vec3f(0,1,0),vec3f(1,0,0),abs(ng.y)>.86)));
        let tv=cross(ng,tu);
        let pu=rest(world+a*tu);
        let pv=rest(world+a*tv);
        let stretch=strain(p,pu,pv,a);
        let footprint=pitch/max(.5,stretch.y);
        let response=dermalResponse(stretch,pocket);
        let buckle=response.x;
        var m=finish(p,id,footprint,buckle);
        var dx=finish(pu,id,footprint,buckle).x-m.x;
        var dy=finish(pv,id,footprint,buckle).x-m.x;
        if (id==1. || id==5.) && weight<1. {
            let skinSample=finish(p,0.,footprint,buckle);
            dx=mix(finish(pu,0.,footprint,buckle).x-skinSample.x,dx,weight);
            dy=mix(finish(pv,0.,footprint,buckle).x-skinSample.x,dy,weight);
            m=mix(skinSample,m,weight);
        }
        // Hold the strain fixed across the differential to avoid shading the
        // change in filter bandwidth as though it were a physical ridge.
        let slope=(tu*dx+tv*dy)/a;
        n=normalize(ng-.65*light.z*response.y*slope*inverseSqrt(1.+dot(slope,slope)));
        rough=clamp(.798+.086*m.z+.068*(m.w-.5)+.053*buckle,.72,.94);
        cavity=m.y;
        let g=.45*grain3(4.*p)+.28*grain3(18.*p)+.16*grain3(68.*p)+.11*grain3(232.*p);
        let dust=saturate(.26-.42*world.y+.73*g+.14*ng.y);
        let skin=mix(vec3f(.115,.122,.132),dustColor(),dust)*(.349+g+.195*m.w);
        let silt=vec3f(.365,.316,.252)*(.52+g);
        let socket=groove(length(q.xy-vec2f(-1.91,1.226)),.134);
        let snout=groove(length(q.xy-vec2f(-2.478,.89)),.2);
        base=mix(skin,silt,m.z*.56)*(1.-.61*socket-.55*snout);
        if id==0. && q.x< -1.6 {
            // Evaluate the sculpted lid and alar margins in the same rest frame.
            let lid=roll(q-vec3f(-1.91,1.226,.346),.14);
            let u=clamp(lid.x/.091,-1.,1.);
            let margin=length(vec2f(lid.x/.066,(lid.y+.006*u*u-.003*u)/faceShape().x));
            let tear=groove(margin-1.09,.39+pitch*9.)*groove(lid.z-.044,.069);
            let nose=roll(q-vec3f(-2.457,.898,.294),.21)-vec3f(-.043,-.026,.053);
            let wing=nose.y+.014*sin(25.*nose.x)+.14*nose.x;
            let lip=length(vec2f(.71*nose.x,wing));
            let damp=groove(lip-.062,.032+pitch)*groove(nose.z,.092);
            film=max(tear,.75*damp)*(.65+.35*g);
            base*=mix(vec3f(1),vec3f(.55,.40,.36),film);
            rough=mix(rough,.31,film);
        }
        if id==1. || id==5. {
            let y=q.y-select(1.087,1.322,id==5.);
            let root=1.-smoothstep(.04,.185,y+.19*(g-.5)+.067*(grain3(p*57.)-.5));
            let torn=finish(p,0.,footprint,buckle);
            cavity=mix(cavity,torn.y,root);
            base=mix(base,mix(skin,silt,torn.z*.4),weight);
            let tint=mix(vec3f(.174,.145,.113),vec3f(.411,.32,.205),smoothstep(.09,.57,y));
            base=mix(base,tint*(.23+.86*m.w+.4*g+.18*grain3(p*107.)),(1.-root)*weight);
        }
        if id==3. {
            let polish=(1.-smoothstep(.023,.082,world.y+.017*(g-.5)))
                *smoothstep(.25,.89,ao)*(.6+.4*smoothstep(.0,.006,bend));
            let horn=mix(vec3f(.052,.045,.043),vec3f(.231,.18,.129),.08+.79*m.w);
            base=mix(horn,vec3f(.24,.184,.138),.49*polish)*(.56+.81*g+.18*grain3(p*108.));
            rough=.61-.22*polish+.062*(m.w-.5);
        }
        if id==4. {base=vec3f(.054,.036,.021)*(.22+1.35*grain3(p*vec3f(155.,8.,141.)));}
    }
    base*=mix(vec3f(1),vec3f(1.08,.81,.71),pocket);
    let key=max(0.,dot(n,l));
    let sky=vec3f(.207,.304,.473)*(.69+.52*n.y);
    let bounce=vec3f(.249,.159,.083)*max(0.,.43-n.y);
    let direct=vec3f(2.68,2.185,1.572)*key*sh*light.x;
    let exponent=dryLobe(rough,pitch);
    let soft=pow(saturate(dot(n,normalize(l-rd))),exponent)*(exponent+2.)/18.;
    let edge=pow(1.-saturate(dot(n,-rd)),4.);
    let wetSky=film*vec3f(.12,.165,.22)*smoothstep(.02,.7,reflect(rd,n).y)*sqrt(ao);
    let spec=.047*soft*sh*light.x+.064*edge*max(0.,n.y+.18);
    let rim=light.y*vec3f(.54,.72,1.)*pow(saturate(dot(n,normalize(vec3f(.62,.65,-.44)))),2.)*sqrt(edge);
    // The sky sees the local horizon. Ground return arrives from below,
    // even when the shield occludes the key. Keep tight contacts dark.
    let aperture=smoothstep(.10,.69,ao)*smoothstep(.025,.28,world.y);
    let lower=1.-smoothstep(.76,1.38,world.y);
    let soilReturn=vec3f(.59,.36,.204)*light.w*lower*aperture
        *(.72-.37*ng.y)*(1.-sh*key);
    let ambient=(sky+bounce)*ao+soilReturn;
    return (base*(ambient+direct*sqrt(ao))+wetSky+vec3f(spec)*ao+rim*ao)*cavity*smoothstep(-.048,.123,p.y);
}
