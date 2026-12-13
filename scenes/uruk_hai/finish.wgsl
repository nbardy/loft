// Broad handprint with broken fingers. Warp the edges in rest space.
fn chalk(p:vec3f,g:f32)->f32 {
    let x=p.x+.041*p.y+.028*sin(5.*p.y)+.054*(g-.5);
    let y=p.y+.109*(g-.5);
    let t=vec2f(x-.019,y-.837);
    let palm=1.-length(t/vec2f(.38,.487));
    let a=abs(x+.027);
    let stripe=.041-abs(a-.351-.058*y-.032*sin(7.*x));
    let outer=.036-abs(a-.525-.121*y+.052*sin(y*7.+2.*x));
    let fingers=max(min(stripe,y+.28+.164*x),min(outer,y+.131-.122*x));
    let d=max(palm*.37,min(.586-y,fingers));
    let tooth=grain3(p*vec3f(119,42,113));
    let boundary=d+.067*(tooth-.51)+.099*(g-.5);
    return smoothstep(-.022,.018,boundary)*smoothstep(.328,.636,p.z)*(.39+.58*tooth);
}
fn ground(rd:vec3f,uv:vec2f)->vec3f {
    let a=grain3(rd*12.)+.31*grain3(rd*21.)+.11*grain3(rd*37.);
    let mist=saturate(.389+uv.y*.72-uv.x*.89+.58*(a-.62));
    let embers=exp(-12.*sq(uv.x-.4)-13.*sq(uv.y-.013));
    return mix(vec3f(.006,.009,.013),vec3f(.256,.316,.279),mist)+vec3f(.114,.054,.019)*embers;
}
fn pigment(p:vec3f,n:vec3f,v:vec3f,id:f32,fp:f32)->Coat {
    let d=frameRig().w;
    let low=grain3(p*7.);
    let med=grain3(p*31.);
    let grit=grain3(p*109.);
    let fine=grain3(p*239.);
    let pore=vec3f(grit,grain3(p*109.+37.),grain3(p*109.-52.))-.5;
    let fleck=vec3f(fine,grain3(p*239.+32.),grain3(p*239.-8.))-.5;
    let bump=d*(pore*.28+fleck*.27*(1.-smoothstep(.002,.009,fp)));
    let q=vec3f(abs(p.x),p.y,p.z);
    if id==2. {
        let eye=p-vec3f(sign(p.x)*.348,.208,.592);
        let uv=eye.xy-vec2f(.018,.006-.015*sin(p.x*6.)-.007*p.x);
        let r=length(uv);
        let spokes=sin(atan2(uv.y,uv.x)*43.+grit*3.);
        let iris=vec3f(.672,.318,.083)*(.62+.31*spokes+.69*grit);
        let ring=smoothstep(.014,.019,r)*(1.-smoothstep(.03,.038,r));
        let sclera=vec3f(.128,.066,.039)*smoothstep(.038,.047,r);
        let glint=pow(saturate(dot(n,normalize(v+vec3f(-.43,.59,.67)))),537.);
        return Coat(sclera+iris*ring,n,.125,0.,iris*ring*.137+vec3f(1.9,1.87,1.61)*glint);
    }
    if id==3. {return Coat(vec3f(.081,.009,.008),normalize(n+bump*.53),.48,0.,vec3f(0));}
    if id==4. {
        let root=smoothstep(.046,.19,abs(p.y+.447+.32*sq(p.x)));
        let ivory=mix(vec3f(.42,.333,.19),vec3f(.127,.046,.011),root);
        return Coat(ivory*(.57+.64*med),normalize(n+.45*bump),.36,0.,vec3f(0));
    }
    if id==5. {
        let sweep=q.x+.15*p.y+.073*sin(6.*p.y+1.6*p.x)+.04*sin(8.*p.z);
        let crown=smoothstep(.59,1.08,p.y);
        let part=mix(sweep,q.x+.56*p.z+.026*sin(7.*p.y),crown);
        let strand=sin(389.*part+med*4.)*.5+.5;
        let soot=vec3f(.012,.008,.007)*(.49+.75*low+.46*strand);
        let sn=normalize(n+bump*.45+vec3f(.51,.074,.19)*(strand-.5)*d);
        return Coat(soot,sn,.445+.23*med,.18,vec3f(0));
    }
    if id>=6. {
        let rust=smoothstep(.47,.74,low*.52+med*.31+grit*.21);
        var iron=mix(vec3f(.049,.048,.041),vec3f(.062,.035,.019),rust);
        let y=p.y+.995-.27*q.x+.29*max(p.z,-.14);
        let lip=1.-smoothstep(.012,.039,abs(fract((y+.15+.032*sin(4.*q.x)+.015*sin(17.*p.x))/.287+.5)-.5)*.287);
        iron=mix(iron,vec3f(.334,.287,.181),lip*grit*.43);
        if id==8. {iron=vec3f(.2,.115,.036);}
        if id==9. {return Coat(vec3f(.076,.035,.017),normalize(n+bump),.68,0.,vec3f(0));}
        return Coat(iron*(.39+med*.8+grit*.37),normalize(n+bump*.7),.49+rust*.22,.77-.48*rust,vec3f(0));
    }
    let eyeMask=length((q.xy-vec2f(.346,.208))/vec2f(.316,.171));
    let bruise=1.-smoothstep(.51,1.22,eyeMask+.23*(med-.5));
    let lipMask=1.-smoothstep(.0,.092,abs(abs(p.y+.474+.17*sq(p.x)+.019*sin(p.x*9.)+.015*sin(p.x*6.)+.007*p.x)-.209+sq(p.x)*(.84+11.2*sq(p.x))));
    let lip=lipMask*smoothstep(.81,.96,p.z);
    let edgeWear=.82+.18*smoothstep(.31,.62,med);
    let paint=chalk(p,.37*low+.34*med+.29*grit)*(1.-bruise)*edgeWear;
    let folds=sin(83.*(p.y-.216*sq(p.x)+.017*med)+3.*low);
    let wrinkle=smoothstep(.44,.71,p.y)*(1.-smoothstep(1.03,1.23,p.y));
    let hide=mix(vec3f(.041,.009,.008),vec3f(.178,.04,.029),.53*low+.47*med);
    let flesh=hide*(1.-.88*bruise)*(1.-.67*lip)*(.61+.36*grit+.37*fine);
    let skin=mix(flesh,vec3f(.525,.542,.507)*(.64+.52*grit),paint);
    let cheek=length((q.xy-vec2f(.351,.17))*vec2f(.86,1.));
    let crease=cos((cheek+.019*med+.009*grit)*138.)*exp(-sq((cheek-.214)/.129));
    let jowl=sin(109.*(p.y+.391*sq(p.x)+.086*low+.028*med+.011*grit))*(1.-smoothstep(-.799,-.248,p.y));
    let sn=normalize(n+bump+vec3f(.063*crease,wrinkle*folds*.139+.126*crease+.074*jowl,.0)*d);
    return Coat(skin,sn,.36+.186*low+.145*paint-.134*lip,0.,flesh*vec3f(.083,.032,.02));
}
