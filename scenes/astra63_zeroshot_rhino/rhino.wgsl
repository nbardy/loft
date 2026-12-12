{{NOISE_SRC}}
@vertex fn screen(@builtin(vertex_index) i:u32) -> @builtin(position) vec4f {
    return vec4f(array(vec2f(-1,-1),vec2f(3,-1),vec2f(-1,3))[i],0,1);
}
fn join(a:f32,b:f32,k:f32)->f32 {
    let h=max(k-abs(a-b),0.)/k;
    return min(a,b)-k*h*h*h/6.;
}
fn cut(a:f32,b:f32,k:f32)->f32 {return -join(-a,b,k);}
fn egg(p:vec3f,r:vec3f)->f32 {
    let q=p/r;
    return length(q)*(length(q)-1.)/max(.0001,length(q/r));
}
fn roll(p:vec3f,a:f32)->vec3f {
    return vec3f(p.x*cos(a)+p.y*sin(a),p.y*cos(a)-p.x*sin(a),p.z);
}
fn limb(p:vec3f,a:vec3f,b:vec3f,r:f32,s:f32)->f32 {
    let v=b-a;
    let t=saturate(dot(p-a,v)/dot(v,v));
    return length(p-a-v*t)-mix(r,s,t);
}
fn groove(x:f32,w:f32)->f32 {return 1.-smoothstep(0.,w,abs(x));}
fn horn(p:vec3f,h:f32,r:f32)->f32 {
    let t=saturate(p.y/h);
    let q=p-vec3f(h*t*(.52*t-.23),h*t,0.);
    return length(q*vec3f(.92,1,1))-(r*pow(1.-t,1.48)+.013);
}
fn foot(p:vec3f)->vec2f {
    var d=egg(p-vec3f(-.018,.112,0),vec3f(.223,.172,.194));
    // cut negates the cutter. Keep the pad above the floor.
    d=cut(d,p.y,.045);
    let q=vec3f(p.x,p.y,abs(p.z));
    let toe=min(egg(q-vec3f(-.194,.042,0),vec3f(.084,.082,.078)),
        egg(q-vec3f(-.155,.041,.124),vec3f(.078,.082,.064)));
    return vec2f(min(d,max(toe,-p.y)),select(0.,3.,toe<d));
}
fn animal(pos:vec3f)->vec2f {
    let p=vec3f(pos.xy,sqrt(pos.z*pos.z+.000001));
    var d=egg(p-vec3f(.22,1.208,0),vec3f(1.375,.724,.683));
    d=join(d,egg(p-vec3f(1.025,1.29,0),vec3f(.782,.705,.63)),.37);
    d=join(d,egg(roll(p-vec3f(-.615,1.38,0),.16),vec3f(.693,.76,.608)),.32);
    d=join(d,egg(roll(p-vec3f(-1.045,1.36,0),.53),vec3f(.702,.542,.493)),.32);
    var mat=0.;
    let side=select(-1.,1.,pos.z>0.);
    if p.y<2.54 {
        let f=vec3f(-.773+.083*side,0,.401);
        let b=vec3f(1.28-.134*side,0,.397);
        let knee=vec3f(-.756+.084*side,.542,.415);
        let heel=vec3f(1.345-.123*side,.505,.396);
        var fore=egg(roll(p-vec3f(-.674,1.217,.376),-.16),vec3f(.406,.649,.309));
        fore=join(fore,limb(p,knee,vec3f(-.581,.96,.392),.165,.236),.184);
        fore=join(fore,limb(p,knee,f+vec3f(0,.169,0),.166,.161),.106);
        fore=join(fore,egg(p-knee,vec3f(.182,.165,.171)),.062);
        var hind=egg(roll(p-vec3f(1.12,1.236,.367),-.22),vec3f(.489,.64,.327));
        hind=join(hind,limb(p,heel,vec3f(.936,.885,.383),.166,.258),.19);
        hind=join(hind,limb(p,heel,b+vec3f(0,.17,0),.155,.157),.114);
        hind=join(hind,egg(p-heel,vec3f(.171,.163,.156)),.085);
        d=join(d,min(fore,hind),.226);
        if p.y<.53 {
            let paw=select(foot(p-f),foot(p-b),p.x>0.);
            d=join(d,paw.x,.082);
            mat=paw.y;
            d+=.008*groove(p.y-.254-.018*sin(p.x*19.),.026);
        }
    }
    // The collar follows the scapula, opening out into the brisket.
    let u=p.x+1.073+.32*(p.y-1.2)-.135*sin(4.6*(p.y-1.15));
    d+=smoothstep(.55,.98,p.y)*smoothstep(.22,.48,p.z)*(.038*groove(u,.084)+.016*groove(u+.116,.049)
       +.023*groove(p.x-.735+.24*sin(3.7*(p.y-.69)),.065)*groove(p.y-.91,.68));
    if p.x>1.04 {
        let q=pos-vec3f(1.697+.171*sin(clamp(1.69-pos.y,0.,.9)*2.7),0,.24*(1.68-pos.y));
        let tail=limb(q,vec3f(0,1.68,0),vec3f(0,.717,0),.061,.024);
        d=join(d,tail,.055);
        let tuft=egg(roll(q-vec3f(0,.681,0),.14),vec3f(.043,.12,.048));
        if tuft<d {mat=4.;d=tuft;}
    }
    if p.x<-.49 {
        var head=egg(roll(p-vec3f(-1.641,1.156,0),.408),vec3f(.615,.478,.408));
        head=join(head,egg(roll(p-vec3f(-1.94,1.041,0),.31),vec3f(.581,.334,.323)),.18);
        head=join(head,egg(roll(p-vec3f(-1.832,.852,0),.29),vec3f(.593,.237,.309)),.139);
        let sn=p-vec3f(-2.338,.84,0);
        let box=abs(roll(sn,.12))-vec3f(.107,.064,.169);
        head=join(head,length(max(box,vec3f(0)))+min(0.,max(box.x,max(box.y,box.z)))-.152,.11);
        head=join(head,egg(sn+vec3f(-.037,.175,0),vec3f(.239,.104,.287)),.048);
        let lip=sn.y+.122-.021*cos(10.*sn.x)-.154*sn.x;
        head=cut(head,length(vec2f(lip,max(sn.x-.288,0.)))-.006,.012);
        let nose=roll(sn-vec3f(-.098,.07,.288),.56);
        head=join(head,egg(nose,vec3f(.138,.088,.071)),.036);
        head=cut(head,egg(nose-vec3f(-.033,.006,.047),vec3f(.099,.048,.085)),.018);
        let eye=p-vec3f(-1.91,1.226,.346);
        head=cut(head,egg(eye,vec3f(.138,.077,.017)),.042);
        head=join(head,egg(roll(eye-vec3f(.018,.061,-.019),.24),vec3f(.142,.045,.053)),.048);
        head=join(head,egg(eye+vec3f(0,.016,.01),vec3f(.093,.057,.049)),.033);
        head=cut(head,egg(roll(eye,.12)-vec3f(0,0,.04),vec3f(.045,.025,.037)),.013);
        d=join(d,head,.17);
        let iris=length(eye-vec3f(0,0,-.009))-.041;
        if iris<d {mat=2.;d=iris;}
        // Hollow, flared pinnae, tilted out from the crown.
        let ear=roll((p-vec3f(-1.402,1.655,.333)).zyx,.99);
        let e=vec3f(ear.x,ear.y,ear.z-.21*ear.x);
        var shell=egg(e,vec3f(.257,.092,.089));
        shell=cut(shell,egg(e-vec3f(.043,0,-.067),vec3f(.197,.067,.071)),.017);
        d=join(d,shell,.062);
        let frontHorn=horn(p-vec3f(-2.345,1.047,0),.802,.195);
        let rearHorn=horn(p-vec3f(-2.067,1.333,0),.394,.142);
        let h=min(frontHorn,rearHorn);
        // Project fibres from the winning horn even where the bases overlap.
        if h<d {mat=select(1.,5.,rearHorn<frontHorn);}
        d=join(d,h,.103);
    }
    return vec2f(d,mat);
}
fn dist(p:vec3f)->f32 {return animal(p).x;}
fn normalAt(p:vec3f)->vec3f {
    let h=vec2f(.0014,0);
    return normalize(vec3f(dist(p+h.xyy)-dist(p-h.xyy),dist(p+h.yxy)-dist(p-h.yxy),dist(p+h.yyx)-dist(p-h.yyx)));
}
fn shadow(p:vec3f,l:vec3f)->f32 {
    var t=.016;
    var a=1.;
    for(var j=0;j<38;j++){
        let d=dist(p+t*l);
        a=min(a,5.*d/t);
        t+=clamp(d,.009,.26);
        if a<.008 || t>3.7 {break;}
    }
    return smoothstep(0.,1.,a);
}
// Millimetre relief in object space. Stretch the fine grain along horn fibres.
fn relief(p:vec3f,id:f32,pitch:f32)->f32 {
    if id==1. || id==3. || id==5. {
        let t=saturate((p.y-select(1.047,1.333,id==5.))/select(.802,.394,id==5.));
        let q=vec3f(p.x-select(.802,.394,id==5.)*t*(.52*t-.23),p.y*.117,p.z);
        return .001*grain3(q*98.)+.00038*grain3(q*211.);
    }
    let g=grain3(13.*p);
    let q=p+.018*g;
    let ridge=abs(grain3(q*44.)-.53);
    let cheek=length((p.xy-vec2f(-1.91,1.226))*vec2f(.81,1));
    let eye=groove(cheek,.244);
    let neck=groove(p.x+1.19,.34)*groove(p.y-1.15,.72);
    let lines=sin(136.*cheek+3.*g)*eye+
        sin(92.*(p.x+.28*p.y)-7.*sin(4.6*(p.y-1.15))+4.*g)*neck+
        sin(p.y*118.+5.*g)*groove(p.y-.31,.33);
    return .0038*g+.0025*ridge+.00095*lines+
        .0013*grain3(q*106.)+.00061*grain3(p*228.)*(1.-smoothstep(.003,.007,pitch));
}
fn surface(p:vec3f,n:vec3f,id:f32,pitch:f32)->vec3f {
    let a=vec2f(max(.001,pitch*.58),0);
    let b=relief(p,id,pitch);
    let grad=(vec3f(relief(p+a.xyy,id,pitch),relief(p+a.yxy,id,pitch),relief(p+a.yyx,id,pitch))-b)/a.x;
    return normalize(n-(grad-n*dot(n,grad))*.71);
}
fn pigment(p:vec3f,id:f32)->vec3f {
    let g=grain3(5.*p)*.47+grain3(22.*p)*.26+grain3(102.*p)*.27;
    switch i32(id) {
        case 1,5: {
            let base=select(1.047,1.333,id==5.);
            let t=smoothstep(.016,.418,p.y-base+.123*(g-.5));
            return mix(vec3f(.112,.084,.067),vec3f(.61,.447,.269),t)*(.67+.65*g);
        }
        case 2: {return vec3f(.021,.009,.005);}
        case 3: {return vec3f(.104,.079,.059)*(.59+.84*g);}
        case 4: {return vec3f(.056,.038,.031);}
        default: {
            let dust=saturate(.51-.68*p.y+.55*g+.24*grain3(2.6*p));
            let hide=mix(vec3f(.165,.179,.193),vec3f(.31,.182,.105),dust);
            let mask=groove(length(p.xy-vec2f(-1.91,1.226)),.144)+
                groove(length(p.xy-vec2f(-2.447,.91)),.184)+.52*groove(p.x+2.5,.19);
            return hide*(1.-.52*mask)*(.57+.85*g);
        }
    }
}
fn render(uv:vec2f)->vec3f {
    let c={{VIEW_SETTINGS}}();
    let aim={{FOCUS_SETTINGS}}();
    let side=vec3f(cos(c.x),0,-sin(c.x));
    let back=vec3f(sin(c.x)*cos(c.y),sin(c.y),cos(c.x)*cos(c.y));
    let up=cross(back,side);
    let ro=vec3f(aim.xy,0)+back*9.;
    let rd=normalize(c.z*(uv.x*side+uv.y*up)-9.*back);
    let l=normalize(vec3f(-.65,1,.52));
    var t=5.8;
    var id=0.;
    var hit=false;
    for(var i=0;i<384;i++){
        let q=ro+rd*t;
        let a=animal(q);
        // Grazing rays can spend most of their steps skimming the belly before reaching a far leg.
        if a.x<.00048 {hit=true;id=a.y;break;}
        t+=a.x*.63;
        if t>12. || q.y<0. {break;}
    }
    if !hit {
        var bg=mix(vec3f(.86,.692,.497),vec3f(.354,.276,.217),smoothstep(-.27,.58,uv.y));
        if rd.y<0. {
            let g=ro-rd*(ro.y/rd.y);
            if length(g)<5. {
                let ao=saturate((dist(g+vec3f(0,.054,0))+.009)*2.12);
                bg*=mix(.09,1.,pow(ao,.57))*(.49+.51*shadow(g,l));
            }
        }
        return bg;
    }
    let p=ro+rd*t;
    let ng=normalAt(p);
    var n=ng;
    if aim.z<.5 && id!=2. {n=surface(p,ng,id,c.z/f32(frame.size.y));}
    let ao=saturate(.12+.35*dist(p+.05*ng)/.05+.31*dist(p+.21*ng)/.21+.22*dist(p+.55*ng)/.55);
    let sh=shadow(p+ng*.005,l);
    let key=saturate(dot(n,l)*.86+.14);
    let rim=pow(saturate(dot(n,normalize(vec3f(.36,.51,-.86)))),3.);
    let light=vec3f(.31,.35,.41)*(.71+.46*n.y)*ao+vec3f(1.28,1.14,.95)*key*sh+
        vec3f(.89,1.,1.13)*rim*ao+vec3f(.22,.135,.08)*max(0.,-n.y)*ao;
    let albedo=mix(pigment(p,id),vec3f(.38,.318,.26),aim.z);
    let edge=pow(1.-saturate(dot(n,-rd)),3.);
    let soft=pow(saturate(dot(n,normalize(l-rd))),14.);
    var spec=vec3f(.052,.05,.046)*soft*sh+vec3f(.116,.144,.172)*edge*max(0.,n.y+.24);
    if id==2. {
        let glint=dot(ng,normalize(-rd+vec3f(-.48,.73,.36)));
        spec=vec3f(1.9)*smoothstep(.976,.999,glint)+vec3f(.14,.155,.178)*smoothstep(.22,.54,n.y);
    }
    return (albedo*light*ao+spec*sqrt(ao))*smoothstep(-.108,.27,p.y);
}
@fragment fn portrait(@builtin(position) px:vec4f)->@location(0) vec4f {
    let size=vec2f(frame.size.xy);
    let uv=(px.xy-.5*size)*vec2f(1,-1)/size.y;
    let offsets=array(vec2f(.375,.125),vec2f(-.125,.375),vec2f(-.375,-.125),vec2f(.125,-.375));
    var col=vec3f(0);
    let count=i32({{SAMPLES}}());
    for(var i=0;i<count;i++){col+=render(uv+offsets[i]/size.y);}
    col*= (1.-.175*dot(uv,uv))/f32(count);
    return vec4f(col,1);
}
