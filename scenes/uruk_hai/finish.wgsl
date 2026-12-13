// Broad chalk transfer over a dirty forehead. Fingers slide past the eye
// sockets, then drag narrow and dry toward the mouth.
fn chalk(p:vec3f,clots:f32,dry:f32)->f32 {
    let x=p.x-.019+.069*p.y+.027*sin(5.*p.y)+.086*(clots-.5);
    let y=p.y+.118*(clots-.5)+.034*sin(12.*p.x+4.*p.y);
    let pad=vec2f(x-.014,y-.827);
    let palm=.329*(1.-length(pad/vec2f(.326,.421)));
    let knuckle=x+.023+.041*sin(3.*y);
    let swipe=abs(knuckle)+.081*max(y-.21,0.);
    let finger=min(mix(.028,.058,smoothstep(-.313,.426,y))-abs(swipe-.29-.063*y),y+.314+.181*x);
    let index=min(.034-abs(swipe-.433-.13*y+.029*sin(9.*y)),y+.171-.163*x);
    let thumb=min(.036-abs(x+.517+.087*y),y+.044);
    let fingers=min(.597-y,max(thumb,max(finger,index)));
    let boundary=max(palm,fingers)+.066*(dry-.48)+.055*(clots-.49);
    let flake=grain3(p*vec3f(161,63,105));
    let stamp=smoothstep(-.018,.01,boundary+.043*(flake-.51))*smoothstep(.279,.61,p.z);
    return stamp*mix(.43,.964,smoothstep(.14,.74,dry*.69+flake*.31));
}
// Two-scale height in skull space. Sample tangential derivatives to keep the
// same cracks dark on the way in and bright on the light-facing bank.
fn dermis(p:vec3f)->f32 {
    let w=grain3(43.*p);
    let pits=grain3(102.*p+vec3f(w*.31));
    return w+.39*pits-.151*smoothstep(.62,.73,pits);
}
fn dermalSlope(p:vec3f,n:vec3f,stepSize:f32)->vec3f {
    let t=normalize(cross(n,select(vec3f(0,1,0),vec3f(1,0,0),abs(n.y)>.97)));
    let b=cross(t,n);
    let dx=dermis(p+t*stepSize)-dermis(p-t*stepSize);
    let dy=dermis(p+b*stepSize)-dermis(p-b*stepSize);
    return (dx*t+dy*b)*(.00326/stepSize);
}
fn cornea(p:vec3f,n:vec3f,v:vec3f,grit:f32)->Coat {
    let eye=socket(facePoint(p));
    let ov=skullPoint(v);
    let outward=vec3f(sign(p.x)*eye.x,eye.yz);
    let inward=refract(-ov,normalize(outward),1./1.376);
    let offset=(.118-outward.z)/min(-.051,inward.z);
    let uv=outward.xy+max(offset,0.)*inward.xy-vec2f(.034-.006*sign(p.x),.002);
    let r=length(uv);
    let a=atan2(uv.y,uv.x);
    let spokes=sin(39.*a+2.1*sin(7.*a)+126.*r)+.61*sin(71.*a-221.*r+3.*grit);
    let iris=mix(vec3f(.378,.126,.031),vec3f(.824,.513,.158),smoothstep(.017,.026,r));
    let irisBand=smoothstep(.013,.017,r)*(1.-smoothstep(.031,.041,r));
    let under=smoothstep(-.014,.036,-uv.y+.45*uv.x);
    let pupil=iris*irisBand*(.641+.257*spokes+.403*grit)*(.64+.68*under);
    let caruncle=smoothstep(.037,.087,-eye.x);
    let sclera=mix(vec3f(.062,.046,.031),vec3f(.098,.033,.028),caruncle)*smoothstep(.039,.05,r);
    let shadow=mix(.23,1.,smoothstep(-.006,.051,palpebral(eye).x));
    let glint=pow(saturate(dot(n,normalize(v+vec3f(-.276,.297,.811)))),893.);
    let bounce=pow(saturate(dot(n,normalize(v+vec3f(.516,.12,.48)))),1541.);
    return Coat((sclera+pupil)*shadow,n,.154,0.,pupil*shadow*.138+vec3f(3.431,3.11,2.822)*glint+vec3f(.413,.651,.728)*bounce);
}
fn pigment(world:vec3f,n:vec3f,v:vec3f,id:f32,fp:f32)->Coat {
    let d=frameRig().w;
    let p=skullPoint(world);
    let low=grain3(p*5.);
    let med=grain3(p*21.);
    let grit=grain3(p*108.);
    let fine=grain3(p*266.);
    let pore=vec3f(grit,grain3(p*108.+37.),grain3(p*108.-52.))-.5;
    let fleck=vec3f(fine,grain3(p*266.+32.),grain3(p*266.-8.))-.5;
    let near=1.-smoothstep(.0015,.007,fp);
    let bump=d*(pore*.193+fleck*.176*near);
    let s=facePoint(p);
    let b=bite(p,muzzle(s));
    if id==2. {return cornea(p,n,v,grit);}
    if id==10. {return Coat(vec3f(.113,.059,.043),n,.114,0.,vec3f(.037,.021,.011));}
    if id==3. {return Coat(vec3f(.052,.006,.007),normalize(n+bump*.39),.41,0.,vec3f(0));}
    if id==4. {
        let root=smoothstep(.022,.112,abs(b.y));
        let stain=saturate(root*.91+.43*(med-.44)+.169*(grit-.49));
        let ivory=mix(vec3f(.355,.294,.167),vec3f(.071,.036,.012),stain);
        return Coat(ivory*(.72+.536*med),normalize(n+.72*bump),.36+.13*stain,0.,ivory*.033);
    }
    if id==5. {
        let w=lockPoint(world);
        let stream=w.x+.48*w.z+.041*w.y;
        let ridge=abs(p.x)+.158*p.z+.056*sin(6.*p.z-3.*p.y+1.4*p.x);
        let isCrown=smoothstep(.43,.939,p.y);
        let u=mix(stream,ridge,isCrown);
        let strand=sin(398.*u+3.8*med+2.*grit)+.62*sin(713.*u+2.6*med);
        let fiber=grain3(vec3f(u*177.,p.y*6.,p.z*8.));
        let path=normalize(mix(vec3f(.2*sign(p.x),-1.,.12),vec3f(.34*sign(p.x),.616,-.816),isCrown));
        let lateral=cross(path,n);
        let soot=vec3f(.011,.010,.009)*(.063+.34*low+.19*med+.956*fiber+.156*strand*near);
        let sn=normalize(n+bump*.96+lateral*(.481*strand*near+.61*(fiber-.5))*d);
        return Coat(soot,sn,.521+.171*med,.31,vec3f(0));
    }
    if id>=6. {
        let c=torsoPoint(world);
        let j=clamp(round(-plateLevel(c,0.)/.376),0.,2.);
        let edge=1.-smoothstep(.005,.042,abs(plateLevel(c,j)+.194));
        let rust=smoothstep(.611,.849,low*.63+med*.267+grit*.247);
        let scratches=grain3(c*vec3f(22,205,191));
        var iron=mix(vec3f(.021,.024,.026),vec3f(.043,.022,.013),rust);
        iron=mix(iron,vec3f(.272,.225,.158),edge*grit*.28+.113*smoothstep(.761,.922,scratches));
        if id==6. {iron*=.41;}
        if id==8. {iron=vec3f(.151,.083,.036);}
        if id==9. {return Coat(vec3f(.059,.026,.012),normalize(n+bump),.731,0.,vec3f(0));}
        let axes=mat3x3f(torsoPoint(vec3f(1,0,0)),torsoPoint(vec3f(0,1,0)),torsoPoint(vec3f(0,0,1)));
        let pits=transpose(axes)*dermalSlope(c,axes*n,max(fp,.0031));
        return Coat(iron*(.362+med*.764+grit*.52),normalize(n+bump*.81+pits*d*.58),.547+rust*.161+.083*low,.739-.44*rust,vec3f(0));
    }
    let o=socket(s);
    let eye=length(o.xy/vec2f(.227,.135));
    let bruise=1.-smoothstep(.38,1.32,eye+.36*(med-.5));
    let lips=aperture(p,b);
    let lip=(1.-smoothstep(.0,.073,abs(min(lips.x,lips.y))))*smoothstep(.757,.916,b.z);
    let nostril=1.-smoothstep(.033,.079,length(s.xy-vec2f(.133,-.098)));
    let pinch=1.-smoothstep(.571,1.142,eye);
    let wrinkle=smoothstep(.395,.61,p.y)*(1.-smoothstep(.89,1.227,p.y));
    let foldY=p.y-.318*sq(p.x)+.021*med+.014*low;
    let crease=sin(97.*foldY+2.*low);
    // Chalk lodges in horizontal furrows and cracks over the bridge.
    let drag=grain3(vec3f(p.x*14.,foldY*133.,p.z*17.));
    let wear=1.-wrinkle*saturate(.278-.392*drag-.131*crease);
    let crack=1.-smoothstep(.011,.082,abs(p.x-.021+.068*(med-.5)));
    let split=crack*(1.-smoothstep(.396,.572,p.y+.071*(grit-.5)));
    let transfer=chalk(p,.37*low+.34*med+.29*grit,grit)*(1.-.983*pinch)*(1.-lip)*wear*(1.-.842*split);
    let hide=mix(vec3f(.022,.012,.013),vec3f(.119,.036,.032),.467*low+.533*med);
    let fold=sin(99.*(length(vec2f(s.x-.038,s.y+.416))+.019*med+.044*low));
    let slack=smoothstep(.091,.351,s.x)*(1.-smoothstep(.25,.49,s.y))*(1.-smoothstep(.55,.79,s.x));
    let flesh=hide*(1.-.736*bruise)*(1.-.53*lip)*(1.-.671*nostril)*(.723+.372*grit+.153*fine);
    let skull=vec3f(.393,.417,.393)*(.512+.49*grit+.29*med);
    let wetline=smoothstep(.27,.441,s.x)*smoothstep(.24,.42,s.y);
    let lipFold=sin(191.*length(b.xy*vec2f(.651,1.01))+1.63*grit+2.431*med);
    // A cap nearly tangent to the skin gives a hard scalloped edge. In this
    // band use the cap distance again for broken stubble and contact shadow.
    let roots=1.-smoothstep(.001,.027,scalp(p)+.016*(grit-.5));
    let scalpBand=roots*smoothstep(.33,.72,p.y);
    let skin=mix(flesh,skull,transfer)*(.981+.056*wetline+.209*lip*lipFold)*(1.-.892*scalpBand);
    let axes=mat3x3f(skullPoint(vec3f(1,0,0)),skullPoint(vec3f(0,1,0)),skullPoint(vec3f(0,0,1)));
    let etched=dermalSlope(p,axes*n,max(fp,.0027));
    let furrows=vec3f(.05*fold*slack,.116*crease*wrinkle+.069*fold*slack,.016*crease);
    let sn=normalize(n+bump+d*transpose(axes)*(etched+furrows+lip*vec3f(.063,.197,.043)*lipFold));
    let rough=.461+.149*low+.141*transfer-.151*lip-.041*bruise+.07*scalpBand;
    return Coat(skin,sn,rough,0.,flesh*vec3f(.048,.027,.017));
}
