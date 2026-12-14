// Coordinates here are in unscaled rank metres, including solo portraits.
fn amberEye(f:vec3f,k:i32,v:vec3f,fp:f32)->vec3f {
    let dx=abs(f.x)-.061;
    let uv=vec2f(dx*sign(f.x),f.y-.012-select(.27,.15,k==6)*dx);
    let radius=length(uv);
    let angle=atan2(uv.y,uv.x);
    let iris=smoothstep(.004,.006,radius)*(1.-smoothstep(.009,.012,radius));
    let rays=grain3(vec3f(cos(angle)*7.,sin(angle)*7.,radius*156.));
    let gold=mix(vec3f(.19,.064,.012),vec3f(.86,.46,.09),saturate(.45-uv.y*56.+.44*(rays-.5)));
    let glint=uv-vec2f(-.0031,.0026)-.004*v.xy;
    let spot=exp(-dot(glint,glint)/(.0000032+fp*fp*.52));
    let sky=exp(-abs(uv.y-.003)*420.);
    return vec3f(.012,.008,.006)+gold*iris*.84+.053*sky*vec3f(.62,.81,1.)+
        vec3f(2.2,2.32,2.45)*spot/(1.+fp*fp*230000.);
}
fn muzzleColor(f:vec3f,k:i32,base:vec3f,tuft:f32)->vec3f {
    let x=abs(f.x);
    let q=vec3f(x,f.yz);
    let eye=q.xy-vec2f(.061,.012);
    let arch=length(vec2f(eye.x,.95*eye.y-.21*eye.x));
    let pale=1.-smoothstep(.015,.045,arch);
    let stripe=abs(x-.036+.52*(f.y+.003));
    let tear=(1.-smoothstep(.002,.01,stripe))*smoothstep(-.046,-.017,f.y)*(1.-smoothstep(-.01,.013,f.y));
    let pad=length((q-vec3f(.038,-.092,.179))/vec3f(.067,.058,.078));
    let chin=length((q-vec3f(.0,-.142,.149))/vec3f(.079,.05,.07));
    let white=1.-smoothstep(.66,1.17,min(pad,chin)+.23*tuft);
    let flax=mix(vec3f(.78,.665,.517),vec3f(.84,.808,.757),select(.0,1.,k==6));
    var c=mix(base,flax,pale*.63);
    c*=1.-.76*max(tear,1.-smoothstep(.014,.027,arch));
    c=mix(c,flax,white*select(.96,.52,k==7));
    // Follicles sit in staggered arcs on the projecting whisker pads.
    let row=(f.y+.091+3.2*(x-.044)*(x-.044))/.009;
    let cell=vec2f(x/.012+.45*round(row),row);
    let pores=1.-smoothstep(.065,.225,length(fract(cell+.5)-.5));
    let roots=smoothstep(.016,.034,x)*(1.-smoothstep(.06,.083,x))*(1.-smoothstep(1.1,1.9,abs(row)));
    return c*(1.-.71*white*pores*roots);
}
fn fireColor(p:vec3f,k:i32,v:vec3f,n:vec3f)->vec3f {
    let height=select((p.y-2.331)/.235,(p.y-1.398)/.184,p.y<2.);
    let coal=grain3(p*vec3f(54.,26.,54.));
    let fuel=select(1.-saturate(height),.54,k==2);
    let hot=saturate(.77*fuel+.56*coal-.36*(1.-saturate(dot(v,n))));
    let red=mix(vec3f(.83,.043,.006),vec3f(3.6,.41,.012),smoothstep(.05,.66,hot));
    return finishSettings().y*mix(red,vec3f(5.4,1.81,.24),smoothstep(.63,1.,hot));
}
// Project the Hessian onto the tangent plane. Dividing by gradient length
// normalizes away distance scaling in the analytical deformation fields.
fn inspectRank(p:vec3f,n:vec3f,mode:i32)->vec3f {
    let neutral=vec3f(.17,.195,.24);
    let u=normalize(cross(n,select(vec3f(0,1,0),vec3f(1,0,0),abs(n.y)>.9)));
    let v=cross(n,u);
    let zoom=rankFrame(p).zoom;
    let h=.003*zoom;
    // One field evaluation site keeps the unrolled scene within Metal limits.
    let offsets=array<vec3f,9>(vec3f(0),u,-u,v,-v,(u+v)*.70710678,-(u+v)*.70710678,n,-n);
    var d:array<f32,9>;
    for(var i=0;i<select(9,2,mode==3);i++) {
        let base=mode==3 && i==1;
        d[i]=quiltScene(p+select(h*offsets[i],vec3f(0),base),select(garment().y,0.,base)).x;
    }
    if mode==3 {
        let delta=(d[1]-d[0])/zoom;
        let tint=select(vec3f(.04,.67,.91),vec3f(1.,.43,.045),delta>=0.);
        return mix(neutral,tint,smoothstep(.0001,.009,abs(delta)));
    }
    let scale=1./(h*h*max(.001,(d[7]-d[8])/(2.*h)));
    let a=(d[1]+d[2]-2.*d[0])*scale;
    let c=(d[3]+d[4]-2.*d[0])*scale;
    let b=(d[5]+d[6]-2.*d[0])*scale-.5*(a+c);
    if mode==1 {
        let mean=.5*(a+c);
        return mix(neutral,select(vec3f(.03,.48,.93),vec3f(.99,.35,.047),mean>0.),abs(mean)/(12.+abs(mean)));
    }
    let gap=length(vec2f(a-c,2.*b));
    if gap<.001 {return neutral;}
    let angle=.5*atan2(2.*b,a-c);
    let d1=cos(angle)*u+sin(angle)*v;
    return mix(neutral,abs(d1),smoothstep(1.,15.,gap));
}
fn surface(p:vec3f,rd:vec3f,n:vec3f,l:vec3f,tag:f32,pitch:f32,ao:f32,sh:f32)->vec3f {
    let mode=i32(round({{INSPECTION}}()));
    if mode>0 {return inspectRank(p,n,mode)*(.3+.7*ao)*(.58+.42*max(0.,dot(l,n))*sh);}
    let id=i32(tag);
    let rank=rankFrame(p);
    let q=rank.p;
    let f=q-faceOrigin(rank.k,rank.h);
    let fp=pitch/rank.zoom;
    let rig=lightRig();
    let v=-rd;
    let halfLight=normalize(l+v);
    if id==29 {return fireColor(q,rank.k,v,n);}
    let weather=finishSettings().x;
    let eye=abs(abs(f.x)-.061)<.035 && abs(f.y-.012)<.024 && f.z<.16;
    if eye && (id==21 || id==22) {return amberEye(f,rank.k,v,fp);}
    let muzzle=id==20 && f.y>-.205 && f.z>.09;
    let fur=id<20 || muzzle;
    let mane=id>10 && id<20;
    let broad=grain3(q*22.)-.5;
    let grain=grain3(q*248.)-.5;
    let fleck=(grain3(q*704.)-.5)*(1.-smoothstep(.0007,.0027,fp));
    let wear=relief(p,.006*rank.zoom);
    let chips=grain3(q*81.)-.5;
    let valley=max(wear.y,1.-smoothstep(.33,.85,ao));
    let recessDirt=saturate(valley*(.86+.73*chips+.52*grain)*weather);
    let rubbed=saturate(wear.x*smoothstep(-.39,.34,grain+.61*chips+.23*broad)*weather);
    var c=dye(id);
    var normal=n;
    var spec=vec3f(0.);
    let rimDir=normalize(vec3f(.73,.54,-.47));
    let rim=saturate(dot(n,rimDir))*pow(1.-saturate(dot(n,v)),2.);
    if fur {
        var chart=vec3f(q.x,q.y,q.z);
        var flow=vec3f(.08,-1.,.12);
        var aspect=4.;
        let head=length(f)<.37;
        if mane && f.y>-.55 {
            chart=ruff(f,rank.k).yzw;
            flow=vec3f(.3*sign(f.x),-1.,.22);
            aspect=12.;
            let tip=smoothstep(.02,.26,chart.y);
            c*=mix(vec3f(.44,.364,.322),vec3f(1.26,1.18,1.09),tip);
        } else if head {
            let side=sign(f.x);
            let sweep=.34*sin(f.y*19.)+.22;
            chart=vec3f(f.x+side*f.y*sweep,f.y,f.z+.42*abs(f.x)+.24*f.y);
            flow=vec3f(side*sweep,-1.,-.33);
            aspect=3.7;
        }
        var fibers=coat_fibers(chart,fp,aspect)*rig.z;
        if mane {
            // Keep the long light-catching fibres on the clump, including at its bend.
            let streak=chart.x+.31*chart.z+.002*sin(58.*chart.y+chart.z*64.);
            let fineLock=coat_band(vec3f(streak,chart.y,chart.z*.22),fp,.00152,21.);
            fibers+=fineLock*vec2f(.79,.54)*rig.z;
        } else {
            fibers*=.69;
        }
        if !mane && head {
            c=muzzleColor(f,rank.k,dye(rank.k),fibers.x);
        }
        let tangent=normalize(flow-n*dot(flow,n)+vec3f(.0001,0,0));
        let across=cross(n,tangent);
        normal=normalize(n+across*(fibers.y*.88+fibers.x*.17));
        c*=clamp(1.+.78*fibers.x+.35*broad,.24,1.86);
        c*=1.-.27*(1.-smoothstep(.012,.19,q.y))*(1.-.36*n.y);
        spec=coat_scatter(c,tangent,v,l)*(.45*sh*max(0.,dot(l,normal)));
        spec+=vec3f(1.,.84,.66)*rim*rig.y*(.34+.45*abs(fibers.x));
    } else {
        let metal=id==25 || id==26;
        let textile=id==23 || id==27 || id==28 || id==31 || id==32;
        let glaze=id==30;
        let leather=id==24;
        let fine=(.52*grain+.82*fleck)*rig.z;
        var gloss=.028;
        var exponent=23.;
        if textile {
            let warp=q.x+.69*q.z+.033*sin(16.*q.y);
            let weave=sin(2320.*warp)*sin(2010.*q.y)*(1.-smoothstep(.0006,.0015,fp));
            let nap=grain3(vec3f(warp*321.,q.y*72.,q.z*165.))-.5;
            let fade=saturate(.34*rubbed+.38*weather*max(chips+.51*broad,0.));
            c=mix(c,c*.79+vec3f(.17,.137,.096),fade);
            c*=clamp(.89+.54*fine+.29*broad+.19*weave+.34*nap,.32,1.53);
            gloss=.012;
            // Chalk and scratches collect on the painted face at the raised rim.
            if rank.k==3 && id==28 {
                let shield=q-vec3f(.301,.874,.351);
                let x=shield.x+.038*shield.y;
                let lip=min(.211-abs(x)-.031*smoothstep(.07,.58,-shield.y),
                    .596-abs(shield.y)-.147*x*x/(.224*.224))-.026;
                let scuff=1.-smoothstep(.0,.067,lip);
                let slash=grain3(vec3f(331.*(x+.46*q.y+.009*broad),q.y*42.,q.z*103.));
                c=mix(c*.75,vec3f(.301,.173,.079),saturate(weather*scuff*smoothstep(.45,.82,slash+chips*.54+broad*.36)));
            }
        } else if metal {
            let corrosion=weather*(.21*broad+.47*chips+.21*grain+.82*valley+.19*(1.-n.y));
            let oxide=smoothstep(.27,.63,corrosion)*(1.-rubbed);
            c=mix(c*.65,vec3f(.063,.149,.121),oxide);
            c=mix(c,vec3f(.79,.483,.18),rubbed*.83);
            c*=clamp(1.+fine*.52+.21*chips,.44,1.51);
            gloss=(.32+.67*rubbed)*(1.-.69*oxide);
            exponent=clamp(37.+47.*fine+26.*rubbed,11.,94.);
        } else if leather {
            let crease=grain3(q*vec3f(90.,276.,92.))-.5;
            let oil=1.-smoothstep(.016,.104,min(distance(q,grip(rank.k,-1.)),distance(q,grip(rank.k,1.))));
            c*=clamp(.83+.42*fine+.47*broad+.32*crease-.24*oil,.28,1.42);
            c=mix(c,vec3f(.408,.218,.099),rubbed*.72);
            gloss=.042+.09*oil+.047*rubbed;
            exponent=34.+18.*crease;
        } else if glaze {
            let angle=atan2(q.x-.268,q.z-.34);
            let wave=sin(78.*(q.y-1.144)+1.84*sin(6.*angle));
            let bandY=q.y-1.144;
            let petals=sin(12.*angle+2.*sin(46.*bandY));
            let wash=smoothstep(.74,.9,wave)*.92;
            let leaves=smoothstep(.52,.86,petals)*(1.-smoothstep(.024,.091,abs(bandY)));
            c=mix(c,dye(28),max(wash,leaves)*(.89+.18*grain));
            gloss=.68;
            exponent=111.;
        } else if id==21 {
            c*=.77+.45*fine;
            gloss=.083;
            if f.z>.19 && abs(f.x)>.016 {c*=.42;}
        }
        let micro=vec3f(grain+chips*.48,fleck+.32*grain,-grain);
        normal=normalize(n+micro*select(.196,.018,glaze));
        if textile || metal || leather {
            c*=mix(vec3f(1.),vec3f(.34,.25,.184),recessDirt);
            gloss*=1.-.73*recessDirt;
        }
        spec=vec3f(gloss*pow(saturate(dot(normal,halfLight)),exponent)*sh);
    }
    // The nostril cut crosses the coat and the nose. Shade the recess
    // from the same coordinates on both sides of that tag boundary.
    let nose=f-vec3f(0,-.046,.206+anatomySettings().w+select(0.,-.012,rank.k==2));
    let pit=length((vec3f(abs(nose.x),nose.yz)-vec3f(.028,.001,.018))/vec3f(.012,.006,.014));
    let recess=1.-smoothstep(.74,1.13,pit);
    c=mix(c,vec3f(.009,.005,.004),recess);
    spec*=1.-recess;
    // Irregular tide line on feet and hems. Gravity shields downward-facing
    // undersides from dry dust while crevices retain the darker wet clay.
    let mudHeight=select(.256,.412,rank.k==1);
    let level=q.y+mudHeight*(.52*broad+.24*chips+.14*grain);
    let wet=1.-smoothstep(.021,mudHeight*.66,level);
    let dry=(1.-smoothstep(.02,mudHeight,level))*(.43+.48*saturate(n.y));
    let mud=saturate(weather*(wet*.63+dry*.39+wet*.24*valley));
    c=mix(c,mix(vec3f(.266,.174,.102),vec3f(.082,.039,.016),wet)*(.92+grain*.61),mud);
    spec*=1.-.69*mud;
    let key=rig.x*max(0.,dot(normal,l))*(.082+.918*sh);
    let sky=vec3f(.221,.282,.391)*(.88+.48*normal.y);
    let hearth=vec3f(.164,.098,.059)*(.56-.42*normal.y);
    let back=rig.y*vec3f(.68,.794,1.)*(rim+.33*saturate(dot(n,rimDir)));
    let occlusion=mix(.13,1.,ao)*(1.-.39*wear.y);
    let lit=(c*(sky+hearth+back+key*vec3f(1.25,1.081,.914))+spec)*occlusion;
    let mist=rig.w*smoothstep(.05,.68,-dot(q,v));
    let radiance=mix(lit,vec3f(.47,.422,.389),mist);
    return radiance+vec3f(.006,.0065,.008)*exp(-14.*radiance);
}
