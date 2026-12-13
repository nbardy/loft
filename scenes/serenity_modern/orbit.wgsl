// A ring plane, its shadow, and a smaller satellite share a fixed celestial frame.
const eastAxis=vec3f(.701,0.,-.713);
const highAxis=vec3f(-.284,.917,-.28);
const lookAxis=vec3f(-.654,-.399,-.643);
const planetRadius=.341;
fn giantAxis()->vec3f {return normalize(lookAxis+.391*eastAxis+.241*highAxis);}
fn poleAxis()->vec3f {return normalize(highAxis-.403*eastAxis-.247*lookAxis);}
// The width of a pixel in the ring plane changes quickly near grazing views.
fn ringDensity(radius:f32,fp:f32)->f32 {
    let fine=(1.-smoothstep(1.4,4.6,1327.*fp))*sin(radius*1327.)
            +.46*(1.-smoothstep(1.4,4.6,831.*fp))*sin(radius*831.)
            +.72*(1.-smoothstep(1.4,4.6,472.*fp))*sin(radius*472.);
    let wide=smoothstep(1.13,1.48,radius)*(1.-smoothstep(1.57-fp,1.61+fp,radius));
    let thin=smoothstep(1.641-fp,1.65+fp,radius)*(1.-smoothstep(1.78-fp,1.81+fp,radius));
    let gap=smoothstep(.002,.006+fp,abs(radius-1.742));
    return saturate((.77+.108*fine+.122*cos(119.*radius))*(wide+.57*thin)*gap);
}
// Twist a small patch around an atmospheric vortex, elongated across the jet.
// The center and axes live on the sphere so the storm survives a change in view.
fn vortex(n:vec3f,center:vec3f,r:vec2f,twist:f32)->vec3f {
    let x=normalize(cross(center,poleAxis()));
    let y=cross(x,center);
    let st=vec2f(dot(n,x),dot(n,y));
    let q=st/r;
    let d=dot(q,q);
    if dot(n,center)<.8 || d>6. {return n;}
    let warped=rot(q,twist*exp(-d))*r;
    let change=warped-st;
    return normalize(n+x*change.x+y*change.y);
}
fn jovianClouds(n:vec3f,fp:f32)->vec3f {
    let pole=poleAxis();
    let eye=normalize(vec3f(.232,-.149,.961));
    var p=vortex(n,eye,vec2f(.121,.052),4.71);
    p=vortex(p,normalize(vec3f(.066,-.148,.987)),vec2f(.066,.043),-3.53);
    p=vortex(p,normalize(vec3f(.204,-.453,.868)),vec2f(.127,.069),3.25);
    let belt=dot(p,pole);
    let east=cross(pole,p);
    let wind=p+.083*east*sin(47.*belt+2.1*grain3(p*6.3));
    var jet=wind*21.;
    var turbulence=0.;
    var weight=.028;
    var frequency=21.;
    for(var i=0;i<6;i++){
        let fade=1.-smoothstep(.28,1.2,fp*frequency);
        if fade<=.001 {break;}
        let cloud=grain3(jet)-.5;
        turbulence+=weight*fade*cloud;
        jet=2.17*jet+cloud*vec3f(1.6,-1.8,.7);
        weight*=.56;
        frequency*=2.17;
    }
    let y=belt+turbulence;
    let bands=vec3f(y,wind.xy*.089);
    let stripes=.55*grain3(32.*bands)+.28*grain3(116.*bands+8.19)+.17*grain3(329.*bands+2.1);
    let warm=mix(vec3f(.169,.058,.026),vec3f(.915,.704,.469),smoothstep(.14,.77,stripes));
    let cool=mix(vec3f(.142,.155,.178),vec3f(.822,.783,.665),smoothstep(.16,.75,stripes));
    let fronts=smoothstep(.43,.72,grain3(12.1*bands));
    let light=exp(-1870.*sq(y+.08))*.11+.033*(grain3(wind*143.)-.5);
    return mix(warm,cool,.91*fronts)+light;
}
fn ground(rd:vec3f,uv:vec2f)->vec3f {
    let a=giantAxis();
    let pole=poleAxis();
    let body=skySphere(rd,a,planetRadius,.00082);
    let dist=dot(rd,a)-sqrt(1.-planetRadius*planetRadius);
    var light=vec3f(0.);
    if body.w<1. {light=nightSky(rd);}
    let sun=sunRay();
    let nl=dot(body.xyz,sun);
    let lit=smoothstep(-.28,.76,nl);
    if body.w>.001 {
        let n=body.xyz;
        let base=dot(pole,n);
        let fp=pixelAngle()/(planetRadius*(.09+saturate(dot(-rd,n))));
        let bands=jovianClouds(n,fp);
        let solar=dot(sun,pole);
        let shadowT=-base/select(min(solar,-.001),max(solar,.001),solar>0.);
        let shadow=select(1.,1.-.81*ringDensity(length(n+sun*shadowT),.007+fp),shadowT>0.);
        let haze=exp(-8.*saturate(dot(-rd,n)));
        let color=vec3f(.005,.009,.019)+mix(bands,vec3f(.79,.719,.668),haze)*.71*lit*shadow;
        light=mix(light,color,body.w);
    }
    light+=vec3f(.727,.465,.249)*exp(-abs(dist)*615.)*(.09+lit);
    let denom=dot(pole,rd);
    if abs(denom)>.0001 {
        let t=dot(pole,a)/denom;
        let p=(rd*t-a)/planetRadius;
        let radius=length(p);
        if t>0. && (body.w<.5 || dot(p,rd)<0.) && radius<1.82 {
            let d=dot(p,sun);
            let shadow=select(1.,smoothstep(.948,1.032,length(p-d*sun)),d<0.);
            let phase=.54+.63*pow(saturate(dot(rd,sun)),7.);
            let ice=vec3f(.424,.379,.302)*(.036+.964*shadow)*phase;
            // Differentiate radius along the projected line of sight.
            let radial=p/max(radius,.001);
            let slope=radial-pole*(dot(radial,rd)/denom);
            let fp=min(.035,pixelAngle()*t*length(slope)/planetRadius);
            light=mix(light,ice,.67*ringDensity(radius,fp));
        }
    }
    let moon=skySphere(rd,normalize(lookAxis-.222*eastAxis+.069*highAxis),.017,.000024);
    if moon.w==0. {return light;}
    let powder=.314+.212*grain3(moon.xyz*9.)+.158*grain3(moon.xyz*46.);
    return mix(light,vec3f(.013,.018,.026)+vec3f(.623,.689,.72)*powder*saturate(dot(moon.xyz,sun)),moon.w);
}
fn fieldLight(n:vec3f,r:vec3f,rough:f32)->FieldLight {
    let a=giantAxis();
    let sky=vec3f(.014,.027,.045);
    let copper=vec3f(.921,.548,.248);
    let irrad=vec3f(.051,.082,.132)+copper*.18*sq(saturate(dot(n,a)));
    let ring=exp(-sq((dot(r,poleAxis())-dot(a,poleAxis()))/(.039+.35*rough)));
    let reflected=diskLight(r,a,planetRadius,rough,copper*.65,sky);
    let bounce=reflected+vec3f(.192,.255,.398)*ring*smoothstep(.56,.98,dot(r,a));
    return FieldLight(vec3f(3.37,3.19,2.824),.076,vec3f(.68,.23,-.95),vec3f(1.86,1.17,.643),irrad,bounce);
}
fn localRadiance(p:vec3f,v:vec3f,c:Coat,id:f32,l:vec3f,vis:f32,ao:f32)->vec3f {
    return vec3f(.02,.052,.093)*ao*saturate(-c.n.y);
}
