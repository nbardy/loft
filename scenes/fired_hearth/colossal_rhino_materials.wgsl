struct Finish { pigment:vec3f, normal:vec3f, rough:f32, }
fn hideFinish(p:vec3f,n:vec3f,fp:f32,ao:f32,rich:f32)->Finish {
    let t=skin_tangent(n,vec3f(1,0,0));
    let b=cross(n,t);
    let x=hideChart(p);
    let xt=hideChart(p+.008*t);
    let xb=hideChart(p+.008*b);
    let jt=(xt-x)*125.;
    let jb=(xb-x)*125.;
    let strain=skin_deformation_strain(x,xt,xb,.008);
    let fold=saturate(1.-strain.y);
    let keep=1.-smoothstep(.006,.049,fp);
    let resolved=1.-smoothstep(.003,.019,fp);
    let warp=transported_dermis_normal(x,n,t,b,jt,jb,strain,10.,.106*keep*rich);
    // Deformation is already in x. Rescaling absolute coordinates by
    // instantaneous strain a second time makes the cells slide at the joints.
    let chart=x*vec3f(1.13,1.48,1.19)+.032*sin(6.*x.zxy)+.009*sin(22.*x.yzx);
    let axis=vec3f(1,0,0);
    let cell=morph_dermis(chart,n,axis,1.,0.,8.6,1.,false);
    let lay=grain3(x*1.27);
    let broken=grain3(x*4.63);
    let grit=grain3(x*13.6);
    let chips=grain3(x*33.1);
    let deposit=mudBank(x);
    let crust=deposit.x;
    let dust=deposit.y*smoothstep(.26,.76,lay+.24*broken);
    // A continuous low-contrast leather substrate survives between ragged
    // fissures. Only the edges in failing crust open into dark cracks.
    let fracture=smoothstep(.42,.68,.51*broken+.34*grit+.15*chips);
    let secondary=morph_dermis(chart+vec3f(.14,.51,.33),n,axis,1.,0.,19.7,1.,false);
    let split=.135+.58*fracture+.34*crust;
    let crack=cell.x*split*(.14+.86*keep)+secondary.x*.23*resolved*(1.-fracture);
    // Tangent-plane second differences separate ridge wear from troughs.
    let e=.064;
    let bend=(animal(p+e*t).x+animal(p-e*t).x+animal(p+e*b).x+animal(p-e*b).x-4.*animal(p).x)/e;
    let hollow=saturate(-bend*.89);
    let wear=saturate(bend*.85)*(.25+.75*saturate(n.y+.45));
    let tack=harness(p,vec2f(10.,0.)).x;
    let chafe=1.-smoothstep(.008,.12,tack);
    let cool=vec3f(.178,.132,.111);
    let warm=vec3f(.379,.213,.129);
    var col=mix(cool,warm,smoothstep(.27,.73,lay+.22*(broken-.5)));
    let flush=1.-smoothstep(.18,.92,length((x-vec3f(-4.74,3.75,0)).xy));
    col=mix(col,vec3f(.265,.109,.061),.52*flush);
    col*=.88+.21*wear+.15*broken;
    col=mix(col,vec3f(.209,.089,.041),chafe*.56);
    col*=1.-.42*hollow;
    col=mix(col,vec3f(.39,.23,.125),.32*dust);
    let dried=mix(vec3f(.205,.109,.048),vec3f(.49,.341,.187),smoothstep(.25,.86,grit+.18*n.y));
    col=mix(col,dried*(.84+.21*chips+.09*cell.z),crust);
    col*=1.-.29*crust*(1.-crust);
    let crease=saturate(.84*hollow+.25*fold);
    col*=clamp(1.-rich*(crack*(.49+.25*crust)+.56*warp.w+.53*crease),.23,1.);
    col*=1.+rich*((cell.z-.5)*.13*keep+.18*(grit-.5)+.22*(chips-.5)*resolved);
    let relief=(.048+.067*crust+.077*fracture)*rich*keep;
    let plaque=morph_dermis(chart,warp.xyz,axis,1.,0.,8.6,relief,true).xyz;
    let wrinkled=fold_crease_normal(x,plaque,vec3f(.12,1,.19),fold*3.+crease,6.,.21*keep);
    return Finish(col,wrinkled,clamp(.78+.14*crust+.12*(broken-.5)-.145*wear,.53,.97));
}

fn earth(local:vec3f)->vec3f {
    let p=local+travel();
    // Exposure of iron-rich hardpan between windblown streaks of pale sand.
    let q=p*vec3f(.68,1.,1.72);
    let scour=grain3(q*.39+.63*grain3(q*1.41));
    let fleck=grain3(p*5.7);
    let crust=smoothstep(.36,.65,scour+.29*(fleck-.5));
    let soil=mix(vec3f(.172,.068,.028),vec3f(.316,.144,.051),crust);
    let grit=grain3(p*19.);
    let near=1.-smoothstep(14.,38.,length(local-localEye()));
    return soil*(.74+.5*fleck+near*(grit-.5)*.48)
        +near*smoothstep(.68,.87,grit)*crust*vec3f(.17,.092,.033);
}

fn tackFinish(p:vec3f,n:vec3f,id:u32,fp:f32)->Finish {
    let palette=array(vec3f(.25),vec3f(.77,.56,.31),vec3f(.056,.014,.003),
        vec3f(.121,.077,.047),vec3f(.073,.023,.011),vec3f(.016,.038,.116),
        vec3f(.613,.283,.064),vec3f(.208,.047,.016),vec3f(.403,.219,.101),
        vec3f(.271,.074,.022),vec3f(.73,.451,.18),vec3f(.103,.032,.011),
        vec3f(.483,.255,.102),vec3f(.616,.369,.172));
    var col=palette[id];
    let band=1.-smoothstep(.007,.03,fp);
    let grain=grain3(8.*p);
    let fine=grain3(33.*p);
    var rough=.68;
    var normal=n;
    switch id {
        case 1u: {
            // The same centreline as arcHorn, inverted through its monotone height.
            let front=p.x < -5.56;
            let root=select(vec3f(-5.04,4.34,0),vec3f(-5.91,3.96,0),front);
            let q=p-root;
            let h=saturate(q.y/select(1.01,2.25,front));
            let t=(sqrt(.4225+1.4*h)-.65)/.7;
            let dx=q.x+select(.56,controls().w,front)*t*(1.73-.73*t);
            let fibre=grain3(vec3f(dx*24.,q.y*2.9,q.z*24.));
            let rootWear=select(.19,1.-smoothstep(.01,.77,t),p.x < -4.3);
            let patina=smoothstep(.29,.74,.45*fibre+.37*grain+.18*fine);
            let rings=.5+.5*sin(118.*t+6.*grain+fibre);
            col=mix(col,vec3f(.126,.045,.012),rootWear*(.25+.69*patina));
            col*=.83+.27*fibre+.14*band*rings;
            rough=.47+.18*(1.-fibre);
        }
        case 2u: {
            let ring=length(p.xy-vec2f(-4.74,3.75));
            col*=.18+1.65*smoothstep(.05,.108,ring);
            rough=.17;
        }
        case 3u: {col*=.65+.72*grain3(hideChart(p)*vec3f(31,3,31)); rough=.56;}
        case 4u,7u: {
            let fibres=grain3(vec3f(p.x*19.,p.y*3.,p.z*15.));
            col*=.52+.63*fibres+.33*grain;
            rough=.51+.22*grain;
        }
        case 5u: {
            let weave=sin(242.*p.x)*sin(224.*(p.y-p.z));
            col*=.84+.34*grain+.16*weave*band;
            rough=.91;
        }
        case 8u: {col=earth(p)*.46; rough=.94;}
        case 9u,10u,11u: {
            let locks=grain3(vec3f(p.x*57.+6.*sin(p.y*3.),p.y*4.,p.z*48.));
            col*=.42+.31*grain+mix(.43,.92*locks,band);
            normal=normalize(n+vec3f((locks-.5)*.58,0,(fine-.5)*.28)*band);
            rough=.87;
        }
        default: {col*=.69+.37*grain+.23*fine; rough=.72;}
    }
    return Finish(col,normal,rough);
}

// Marching bounds are conservative step limits, not distances to matter.
// Sampling them as ground occlusion draws a second ring beyond the berm.
fn earthLight(p:vec3f,sun:f32,key:f32)->vec3f {
    let fore=p.x<1.4;
    let j=legPose(fore,legPhase(p,fore));
    let d=vec2f(p.x+.101,abs(p.z))-j.heel.xz;
    let foot=length(d*vec2f(.873,1.))-.545;
    var occ=mix(.42,1.,smoothstep(0.,.79,foot+.78*j.lift));
    // The shared shadow map already sees the boots. The rank query
    // also returns culling boxes, so it cannot supply ambient occlusion.
    return earth(vec3f(p.x,0,p.z))*(vec3f(.21,.265,.39)+vec3f(1.63,1.34,1.04)*sun*key)*occ;
}
fn rhinoSurface(p:vec3f,rd:vec3f,baseNormal:vec3f,l:vec3f,id:f32,pitch:f32,ao:f32,sun:f32)->vec3f {
    let mode=inspectionMode();
    if mode>.5 {return inspectRelief(p,baseNormal,l,mode);}
    let cfg=lightSettings();
    let fp=pitch/max(.37,abs(dot(baseNormal,rd)));
    var m:Finish;
    if id==0. {m=hideFinish(p,baseNormal,fp,ao,cfg.w);}
    else {m=tackFinish(p,baseNormal,u32(id),fp);}
    let n=m.normal;
    let v=-rd;
    let h=normalize(v+l);
    let nl=saturate(dot(n,l));
    let nv=saturate(dot(n,v));
    let nh=saturate(dot(n,h));
    let fibreAxis=skin_tangent(baseNormal,vec3f(.18,1.,.07));
    let anisotropy=select(.045,.19,id==4. || (id>=9. && id<=12.));
    let r2=m.rough*m.rough*(1.+anisotropy*(2.*abs(dot(fibreAxis,h))-1.));
    let a2=r2*r2;
    let denom=nh*nh*(a2-1.)+1.;
    let d=a2/(denom*denom+.00001);
    let k=.5*r2;
    let visibility=.25/max(.002,mix(nv,1.,k)*mix(nl,1.,k));
    let fresnel=.035+.965*pow(1.-saturate(dot(v,h)),5.);
    let spec=min(2.8,d*visibility*fresnel);
    let key=vec3f(3.94,2.82,1.88)*cfg.x*nl*sun;
    let ambient=mix(vec3f(.32,.142,.089),vec3f(.212,.412,.818),.5+.5*n.y)*ao;
    let rim=pow(1.-nv,3.)*saturate(dot(n,vec3f(.45,.73,-.31))+.26);
    let sheen=select(.19,.65,id>=9. && id<=11.);
    var color=m.pigment*(ambient+.965*key)+spec*key;
    color+=cfg.y*rim*ao*(vec3f(1.32,.99,.61)*sheen+1.13*m.pigment);
    if id==2. {
        // A compact high window in the corneal reflection leaves the pupil dark.
        let skyRay=reflect(rd,n);
        let high=normalize(vec3f(-.46,.57,sign(p.z)*.74));
        let shine=pow(saturate(dot(skyRay,high)),115.);
        color+=vec3f(.69,.83,1.)*(.009+1.84*shine+.13*pow(saturate(skyRay.y),5.));
    }
    // Blend the thin runout into the same lit soil as the surrounding plain.
    if id==8. {
        let ground=earthLight(p,mappedSun(vec3f(p.x,0,p.z),vec3f(0,1,0),9.),cfg.x);
        color=mix(ground,color,smoothstep(.0,.075,p.y));
    }
    return {{AIR_FN}}(color,localEye(),rd,l,length(localEye()-p),cfg);
}
fn background(ro:vec3f,rd:vec3f,l:vec3f,uv:vec2f)->vec3f {
    let cfg=lightSettings();
    if inspectionMode()>.5 {return vec3f(.018,.025,.041);}
    let air={{SKY_FN}}(rd,l,cfg.z);
    let t=select(80.,min(80.,ro.y/max(.00001,-rd.y)),rd.y<0.);
    var col=air;
    if t<80. {
        let p=ro+rd*t;
        let sun=mappedSun(p,vec3f(0,1,0),9.);
        col=mix(earthLight(p,sun,cfg.x),air,smoothstep(28.,80.,t));
    }
    return {{AIR_FN}}(col,ro,rd,l,t,cfg);
}

// Sample the same posed field twice so the hit tolerance cancels. Keep
// tack and infantry in both fields so their edges do not register as relief.
fn inspectRelief(p:vec3f,n:vec3f,l:vec3f,mode:f32)->vec3f {
    let light=.45+.55*saturate(dot(n,l));
    let slate=vec3f(.18,.20,.24);
    let center=dist(p);
    if mode>2.5 {
        var base=harness(p,bodyField(p,0.));
        if controls().y>.5 {base=marcher(p,base);}
        let delta=(base.x-center)/.045;
        return light*mix(slate,select(vec3f(.024,.64,1.),vec3f(1.4,.49,.036),delta>0.),saturate(abs(delta)));
    }
    // Tangent Hessian of the implicit field divided by its gradient length.
    let a=skin_tangent(n,vec3f(0,1,0));
    let b=cross(n,a);
    let e=.034;
    let grad=max(.001,(dist(p+e*n)-dist(p-e*n))/(2.*e));
    let scale=1./(e*e*grad);
    let aa=(dist(p+e*a)+dist(p-e*a)-2.*center)*scale;
    let bb=(dist(p+e*b)+dist(p-e*b)-2.*center)*scale;
    let ab=(dist(p+e*(a+b))+dist(p-e*(a+b))-2.*center)*.5*scale-.5*(aa+bb);
    let mean=.5*(aa+bb);
    if mode<1.5 {
        return light*mix(slate,select(vec3f(.024,.56,.89),vec3f(1.35,.46,.071),mean>0.),abs(tanh(mean*.26)));
    }
    let diff=.5*(aa-bb);
    let disc=length(vec2f(diff,ab));
    if disc<.0001 {return slate*light;}
    let theta=.5*atan2(ab,diff);
    let d1=worldDir(a*cos(theta)+b*sin(theta));
    return light*mix(slate,.038+abs(d1),smoothstep(.03,.52,disc));
}

{{COAT}}
fn surface(p:vec3f,rd:vec3f,n:vec3f,l:vec3f,id:f32,pitch:f32,ao:f32,sun:f32)->vec3f {
    return {{FINISH_FN}}(p,rd,n,l,id,pitch,ao,sun);
}
