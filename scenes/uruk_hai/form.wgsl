// Frame of the skull, shared by the shell, cornea, mouth, paint and hair roots.
fn skullPoint(world:vec3f)->vec3f {
    let p=vec3f(rot(world.xy,.061),world.z);
    return vec3f(p.x,rot(p.yz,-.108));
}
fn facePoint(p:vec3f)->vec3f {
    return vec3f(sqrt(p.x*p.x+.00012),p.y+.009*sin(6.*p.x)+.007*p.x,p.z);
}
fn ell(p:vec3f,c:vec3f,r:vec3f,a:f32)->f32 {
    let q=p-c;
    return oval(vec3f(rot(q.xy,-a),q.z),r);
}
fn socket(s:vec3f)->vec3f {return s-vec3f(.304,.199,.605);}
fn palpebral(o:vec3f)->vec2f {
    let j=rot(o.xy,-.136);
    return vec2f(.041-j.y-2.55*sq(j.x-.005),.032+j.y-2.14*sq(j.x+.001));
}
fn muzzle(s:vec3f)->vec3f {
    return vec3f(s.xy,s.z+.81*sq(s.x)-.024*sculpt().x);
}
// The lift is stronger on the side near camera. The lower lip stays near the teeth.
fn bite(p:vec3f,u:vec3f)->vec3f {
    let curl=.032*sin(p.x*7.2)+.013*cos(p.x*34.);
    let rise=1.17*sq(u.x)+2.31*sq(sq(u.x));
    return vec3f(u.x,u.y+.432+.58*rise-.33*curl,u.z);
}
fn aperture(p:vec3f,b:vec3f)->vec2f {
    let curl=.032*sin(p.x*7.2)+.013*cos(p.x*34.);
    let corner=.754*sq(b.x)+11.7*sq(sq(b.x));
    return vec2f(.15+.87*curl-corner-b.y,.112-.07*curl-corner+b.y);
}
fn head(p:vec3f)->vec2f {
    let a=sculpt();
    let s=facePoint(p);
    let w=vec3f(s.xy,s.z-a.x*.065);
    let u=muzzle(s);
    var d=oval(p-vec3f(0,.415,-.098),vec3f(.787,.936,.841));
    d=soft(d,oval(p-vec3f(0,-.075,.087),vec3f(.729,.656,.589)),.201);
    let jaw=vec3f(s.x+.143*sq(s.y+.28),s.y+.471,s.z-.216+s.y*.21);
    d=soft(d,rect3(jaw,vec3f(.566+a.z*.055,.454,.446),.297),.184);
    d=soft(d,ell(s,vec3f(.513,-.36,.219),vec3f(.169,.351,.361),-.185),.139);
    // Arches, the hollow below them and the riser from mouth to cheekbone.
    d=soft(d,ell(s,vec3f(.445,-.041,.437),vec3f(.264,.22,.234),.321),.213);
    d=soft(d,ell(s,vec3f(.384,-.109,.521),vec3f(.299,.179,.184),.656),.138);
    d=carve(d,ell(s,vec3f(.601,-.311,.719),vec3f(.154,.238,.115),-.411),.113);
    d=soft(d,ell(u,vec3f(.353,-.271,.666),vec3f(.187,.307,.152),.39),.129);
    // The corrugator bunches at the inner eye. Blend into the forehead before
    // bringing out the rim above the outer eye, so no two spheres meet at the root.
    d=carve(d,ell(s,vec3f(.315,.212,.715),vec3f(.261,.207,.181),.116),.092);
    let t=vec3f(s.xy,s.z+.64*sq(s.x-.157));
    let load=.062*a.y+.013*sin(6.*p.x);
    d=soft(d,ell(t,vec3f(.312,.346+load,.596),vec3f(.351,.14,.205),.254),.138);
    d=soft(d,ell(t,vec3f(.224,.47+load,.593),vec3f(.207,.204,.158),.56),.11);
    d=soft(d,ell(t,vec3f(.109,.395+load,.683),vec3f(.109,.195,.122),-.248),.087);
    let pinch=rail(t,vec3f(.038,.319,.819),vec3f(.112,.522,.789),.011,.014);
    d=carve(d,pinch,.035);
    let groove=rail(t,vec3f(.158,.314,.822),vec3f(.22,.51,.775),.012,.005);
    d=carve(d,groove,.038);
    let o=socket(s);
    let globe=length(o)-.135;
    let lids=palpebral(o);
    let lid=min(lids.x,lids.y);
    d=soft(d,max(globe-.019,lid),.048);
    d=soft(d,ell(s,vec3f(.335,.097,.599),vec3f(.206,.084,.12),.102),.073);
    d=soft(d,ell(s,vec3f(.398,.075,.578),vec3f(.216,.064,.071),.209),.066);
    d=carve(d,max(globe-.004,-lid),.011);
    // The inferior lid crease follows the globe as it recedes into the socket.
    let contour=length(vec2f(globe-.018,.71*lids.y+.009))-.009;
    d=soft(d,max(contour,abs(o.x)-.104),.009);
    let shadow=length(vec2f(globe-.019,.71*lids.y+.026))-.004;
    d=carve(d,max(shadow,abs(o.x)-.122),.013);
    // Rugged flattened ridge, depressed saddles and near-vertical nostrils.
    let bridge=vec3f(w.x,w.y-.136,w.z-.714+.193*w.y-.315*sq(w.y));
    d=soft(d,oval(bridge,vec3f(.143,.297,.173)),.097);
    d=soft(d,oval(w-vec3f(0,.024,.825),vec3f(.144,.154,.148)),.084);
    d=soft(d,ell(w,vec3f(.141,-.053,.802),vec3f(.112,.099,.122),-.396),.079);
    d=soft(d,oval(w-vec3f(0,-.087,.865),vec3f(.065,.084,.08)),.032);
    d=soft(d,oval(u-vec3f(0,-.274,.718),vec3f(.422,.248,.179)),.111);
    d=soft(d,ell(u,vec3f(.268,-.253,.777),vec3f(.092,.228,.081),.397),.067);
    d=soft(d,ell(u,vec3f(.08,-.238,.854),vec3f(.056,.13,.061),.164),.047);
    d=carve(d,oval(w-vec3f(0,-.212,.935),vec3f(.032,.075,.036)),.024);
    let nozzle=w-vec3f(.138,-.096,.956);
    let nostril=vec3f(rot(nozzle.xy,-.41),nozzle.z+.62*nozzle.x+.7*nozzle.y);
    d=carve(d,oval(nostril,vec3f(.035,.058,.124)),.024);
    // Broad, forward-projecting chin with a distinct labiomental fold.
    d=soft(d,oval(u-vec3f(0,-.752,.702),vec3f(.379,.201,.202)),.119);
    d=soft(d,ell(u,vec3f(.257,-.635,.681),vec3f(.216,.157,.154),.191),.091);
    d=soft(d,oval(u-vec3f(0,-.461,.732),vec3f(.369,.242,.157)),.111);
    let b=bite(p,u);
    let lips=aperture(p,b);
    let gap=min(lips.x,lips.y);
    d=soft(d,oval(vec3f(b.x,lips.x+.03,b.z-.88),vec3f(.29,.061,.074)),.044);
    d=soft(d,oval(vec3f(b.x,lips.y+.035,b.z-.889),vec3f(.29,.073,.076)),.069);
    // The aperture is positive inside. Negate once to cut the void.
    d=soft(d,ell(u,vec3f(.281,-.491,.796),vec3f(.073,.126,.074),.19),.074);
    d=carve(d,max(-gap*.56,.671-b.z),.019);
    d=carve(d,ell(u,vec3f(.086,-.662,.969),vec3f(.241,.051,.056),-.109),.043);
    d=carve(d,rail(u,vec3f(.216,-.113,.936),vec3f(.385,-.461,.884),.028,.031),.045);
    d=carve(d,rail(u,vec3f(.301,-.46,.899),vec3f(.349,-.633,.895),.016,.019),.031);
    // Folded helix, outer tip tilted back into the hair.
    var ear=rail(s,vec3f(.668,.008,-.019),vec3f(.986,.297,-.327),.164,.021);
    ear=carve(ear,ell(s,vec3f(.807,.132,-.068),vec3f(.136,.111,.138),.59),.026);
    d=soft(d,ear,.038);
    // Two broken tracks radiate from the clenched mouth. They bend with
    // the tissue and stay shallow at the edges of the fold.
    let cheek=length(vec2f(s.x-.022,s.y+.411)*vec2f(.97,.83));
    let arch=length((s.xy-vec2f(.304,.17))*vec2f(.71,1.));
    let hinge=sin(p.x*32.+sin(p.y*16.));
    let pouch=exp(-sq((arch-.132)/.045))*smoothstep(.0,.15,.177-s.y);
    let weight=exp(-sq((cheek-.297)/.124))*smoothstep(.031,.199,s.x);
    let ridges=sin(103.*arch+.668*hinge)+.411*sin(183.*arch+hinge);
    let folds=sin(82.*cheek+hinge)+.54*sin(121.*cheek-.29*hinge);
    let snarl=exp(-sq((cheek-.254)/.086))*(1.-smoothstep(-.211,-.066,s.y));
    let ridge=sin(137.*cheek+1.7*hinge+.34*sin(101.*p.y));
    let wrinkles=snarl*(ridge+.71*sin(104.*u.x-4.*u.y))*smoothstep(.719,.857,u.z);
    let front=smoothstep(.551,.754,p.z);
    let furrow=sin(75.*(p.y-.134*sq(p.x))+.69*hinge)*exp(-sq((p.y-.742)/.216));
    d+=front*(.0053*pouch*ridges+.0025*weight*folds+.0035*furrow)+.0027*wrinkles;
    var h=vec2f(d,1);
    h=nearPart(h,globe,2.);
    let wet=length(vec2f(globe-.011,lids.y-.0003))-.0042;
    h=nearPart(h,max(wet,max(abs(o.x)-.094,.035-o.z)),10.);
    h=nearPart(h,oval(b-vec3f(0,0,.635),vec3f(.311,.174,.11)),3.);
    if s.y< -.209 && s.y> -.739 && s.x<.355 && p.z>.62 {
        // Rotate each irregular crown around its own center. Two close but
        // offset rows keep the open center dark even with the jaw clenched.
        let cell=min(2.,round((s.x-.038)/.076));
        let x=s.x-.038-.076*cell;
        let lean=sin(cell*3.65+11.*p.x);
        let chip=.012*sin(cell*3.214+9.*p.x)+.013*lean;
        let top=vec3f(rot(vec2f(x,b.y-.116+.67*sq(s.x)-chip),.36*lean),b.z-.844+.63*sq(u.x));
        let bottom=vec3f(rot(vec2f(x,b.y+.147-.21*sq(s.x)+.77*chip),-.136*lean),b.z-.847+.58*sq(u.x));
        // Separate the two central crowns at the worn edge. The rounded
        // bilateral fold would otherwise bridge the gap at the center.
        let taper=.009*smoothstep(.016,.084,-top.y);
        let t1=rect3(top,vec3f(.032-taper,.088-.006*lean,.042),.018);
        let t2=rect3(bottom,vec3f(.031,.081,.036),.021);
        h=nearPart(h,max(min(t1,t2),-.166-b.y),4.);
        let fang=rail(b,vec3f(.158,-.145,.866),vec3f(.141,.031+.152*p.x,.909),.034,.011);
        h=nearPart(h,fang,4.);
    }
    return h;
}
// The cuirass turns away from the head. Each plate widens independently,
// and each tie dips toward the two sides of the central split.
fn torsoPoint(p:vec3f)->vec3f {
    let q=vec3f(rot(p.xy,-.076),p.z);
    return vec3f(rot(q.xz,-.175),q.y).xzy;
}
fn plateLevel(c:vec3f,j:f32)->f32 {
    let up=.063*sin(3.1*c.x+1.7*j)+.027*cos(5.7*c.z-j);
    let roll=.019*sin(18.*c.x+4.*c.z+j)+.008*cos(37.*c.x-6.*c.z+j);
    return c.y+.97+.376*j-.241*abs(c.x)+.318*max(c.z,-.15)+up+roll;
}
fn breast(p:vec3f)->vec2f {
    let c=torsoPoint(p);
    let q=vec3f(abs(c.x),c.yz);
    let shoulder=rail(q,vec3f(.268,-1.278,-.191),vec3f(1.51,-1.774,-.136),.471,.64);
    var h=vec2f(min(shoulder,oval(c-vec3f(0,-2.,-.07),vec3f(1.68,.86,.943))),6.);
    h=nearPart(h,oval(c-vec3f(0,-1.456,.044),vec3f(.937,.569,.778)),6.);
    let open=.046+.022*sin(15.*c.y)+.075*max(.0,-c.y-1.32);
    let r=length(c.xz+vec2f(0,.151));
    for(var i=0;i<3;i++){
        let j=f32(i);
        let y=plateLevel(c,j);
        let rad=.894+.24*j-.28*y-.117*j*abs(q.z)+.026*sin(9.*c.x+.6*j);
        let fieldPlate=max(max(r-rad,abs(y)-.209),open-q.x);
        let rolled=length(vec2f(r-rad,y+.194))-.021;
        let seam=length(vec2f(r-rad,y+.152))-.012;
        h=nearPart(h,max(min(fieldPlate,min(rolled,seam)),open-q.x),7.);
        // Bend the ties with the plate so both ends meet their eyelets
        // despite each shell's different radius, slope and dents.
        let h0=.162+.049*j;
        let tie=vec3f(c.x,y+.059,c.z+.17-rad);
        let eyelet=vec3f(q.x-h0,tie.yz);
        h=nearPart(h,oval(eyelet,vec3f(.034,.062,.041)),8.);
        let slack=1.-smoothstep(.0,h0,q.x);
        let cord=tie-vec3f(0.,.017*sin(c.x*15.-j),.034*slack);
        h=nearPart(h,rail(cord,vec3f(-h0,.043,.018),vec3f(h0,-.041,.023),.016,.013),9.);
        let over=cord-vec3f(0.,.007*cos(16.*c.x),.031*slack);
        h=nearPart(h,rail(over,vec3f(h0,.039,.022),vec3f(-h0,-.037,.026),.014,.016),9.);
    }
    // Outer laps taper over the shoulder. Their oblique cuts catch the backlight.
    let arm=vec3f(q.x-1.36,q.y+1.616+.173*(q.x-1.36),q.z+.13);
    for(var i=0;i<2;i++){
        let j=f32(i);
        let hammered=.009*sin(14.*arm.x+3.*arm.z)*sin(18.*arm.y+5.*arm.z);
        let dome=oval(arm-vec3f(.078*j,-.19*j,.016*j),vec3f(.69,.611,.721))+hammered;
        let hem=arm.y-.184*j+.209*arm.x+.18*arm.z+.039*sin(13.*c.x+1.4*j);
        let ridge=length(vec2f(dome,hem))-.022;
        let lip=length(vec2f(dome,hem-.042))-.009;
        h=nearPart(h,min(min(max(dome,-hem),ridge),lip),7.);
        h=nearPart(h,length(vec3f(dome,hem-.071,arm.x-.119+.036*j))-.036,8.);
    }
    return h;
}
// A warped shell keeps long hair dense from every angle. Feathered arcs at
// its margins give a filament silhouette without tracing every hair separately.
fn lockPoint(p:vec3f)->vec3f {
    let drop=smoothstep(.0,2.4,.814-p.y);
    let bow=sin(9.7*p.y+2.9*p.z+1.67*p.x);
    let drag=sin(5.4*p.y+7.4*p.x+.48*p.z);
    let x=abs(p.x)-.415*drop-.13*drop*drop+.029*bow+.033*drag;
    let z=p.z+.343-.247*drop+.044*sin(7.3*p.y-2.1*p.x)+.039*drag+.023*bow;
    return vec3f(x,p.y,z);
}
fn scalp(c:vec3f)->f32 {return oval(c-vec3f(.0,.548,-.333),vec3f(.855,.927,.966));}
fn hairBoundary(p:vec3f)->f32 {
    let w=lockPoint(p);
    let c=skullPoint(p);
    let knotted=rail(c,vec3f(-.033,1.271,-.347),vec3f(.076,1.234,-.652),.301,.327);
    let cap=scalp(c);
    let root=soft(cap,knotted,.158);
    let hanging=rail(w,vec3f(.586,.638,-.117),vec3f(.727,-1.296,-.207),.301,.559);
    let nape=oval(vec3f(p.x,p.y,p.z+.061*sin(7.*p.y+2.*p.x))-vec3f(.0,-.301,-.677),vec3f(1.08,1.298,.547));
    let stream=w.x+.48*w.z+.041*w.y;
    let folds=sin(25.*stream+2.*sin(18.*w.z))+.7*sin(39.*stream-.8*sin(13.*w.y));
    let hangingD=soft(hanging,nape,.122)+.011*folds+.005*sin(84.*stream+.56*folds);
    let line=abs(c.x)+.158*c.z+.056*sin(6.*c.z-3.*c.y+1.4*c.x);
    let swept=.0016*sin(137.*line+.71*folds)+.0034*sin(41.*line+.74*sin(c.y*8.));
    var hair=soft(root+swept,hangingD,.132);
    let side=vec3f(abs(c.x),c.y+.046*sin(6.*c.x),c.z-.023*sin(7.*c.x));
    for(var i=0;i<5;i++){
        let k=f32(i);
        let a=vec3f(.494+.057*k,.892-.123*k,.391-.053*k);
        let b=vec3f(.246+.136*k,1.274-.111*k,-.171-.097*k);
        let t=clamp(dot(side-a,b-a)/dot(b-a,b-a),0.,1.);
        let curved=side-vec3f(.061,.001,.028)*sin(3.14159*t);
        let hairline=rail(curved,a,b,.071,.124);
        let part=curved.y+.53*curved.z+.076*sin(7.*curved.x-1.33*c.z);
        hair=soft(hair,hairline+.005*sin(76.*part+.46*folds),.056);
    }
    if p.y<1.04 && abs(p.x)>.473 {
        // Fine hairs share the arch of the lock but have differing terminal
        // lengths and phase. A flyaway can separate, return and overlap.
        for(var i=0;i<7;i++){
            let k=f32(i);
            let t=clamp((.779-p.y)/2.277,0.,1.);
            let wiggle=sin(6.71*p.y+3.91*k+2.3*p.x);
            let x=.467+.077*k+.117*sin(k*3.811);
            let a=vec3f(.632,.67-.082*k,.396-.131*k);
            let b=vec3f(x,-1.364-.212*cos(17.*k+2.4*p.x),.459-.145*k);
            let v=w-vec3f(.052*wiggle+.047*cos(11.*t+k),0.,.091*sin(14.*t+k));
            let lock=rail(v,a,b,.083,.017);
            let clump=v.x+.062*v.y+.326*v.z;
            let wisps=sin(113.*clump+.43*sin(v.y*25.+3.*k));
            hair=min(hair,lock+.004*wisps);
            let tail=b+vec3f(.247+.122*sin(k*2.2),-.201,.073*cos(k));
            let outside=v-vec3f(.041*sin(14.*t+2.7*k),0.,.018*wiggle);
            hair=min(hair,rail(outside,a,tail,.008,.003));
            let near=vec3f(.579,.618-.055*k,.361-.062*k);
            let fall=vec3f(.507+.047*k,-1.183-.34*cos(k*5.4),.494-.048*k);
            let straggle=outside+vec3f(.078*sin(10.*t+2.*k),0.,-.073*wiggle);
            hair=min(hair,rail(straggle,near,fall,.013,.003));
        }
    }
    // The last few hairs grow out between coarse lock edges. Sample the
    // adjacent arcs in depth, keeping the number of distance tests bounded.
    if abs(p.x)>.556 && p.y<.893 && p.y> -1.594 {
        let t=saturate((.74-p.y)*.428);
        let z=p.z-.089*sin(p.y*5.1+.72*p.x)+.276*(1.-smoothstep(.0,.3,t));
        let cell=round(z*19.);
        for(var i=-1;i<=1;i++){
            let k=clamp(cell+f32(i),-9.,9.);
            let phase=3.9*k+2.3*p.x;
            let x=.533+t*(.894+.141*sin(phase))+.047*sin(14.*t+phase);
            let twist=.026*sin(27.*t+2.*phase)+.013*sin(38.*t+6.9*k);
            let halo=length(vec2f(abs(p.x)-x+twist,z-k/19.-.015*sin(15.*t+phase)))-.0021;
            let ends=max(p.y-.757,-1.212+.314*sin(1.6*k)-p.y);
            hair=min(hair,max(halo,ends));
        }
    }
    return hair*.64;
}
fn field(p:vec3f)->vec2f {
    var h=vec2f(oval(p-vec3f(0,-.945,-.176),vec3f(.593,.971,.649)),1.);
    if p.y> -1.146 {
        let face=head(skullPoint(p));
        h=nearPart(h,face.x,face.y);
    }
    if p.y< -.27 {
        let armor=breast(p);
        h=nearPart(h,armor.x,armor.y);
    }
    return nearPart(h,hairBoundary(p),5.);
}
