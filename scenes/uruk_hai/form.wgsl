// One rest-space sculpt. Front is +Z. The jaw, eye and muzzle share landmarks.
fn ell(p:vec3f,c:vec3f,r:vec3f,a:f32)->f32 {
    let q=p-c;
    return oval(vec3f(rot(q.xy,-a),q.z),r);
}
fn head(p:vec3f)->vec2f {
    let a=sculpt();
    let sag=.015*sin(p.x*6.)+.007*p.x;
    let s=vec3f(sqrt(p.x*p.x+.00012),p.y+sag,p.z);
    let w=vec3f(s.xy,s.z-a.x*.11);
    var d=oval(p-vec3f(0,.42,-.084),vec3f(.824,.927,.815));
    d=soft(d,oval(p-vec3f(0,-.096,.093),vec3f(.77,.787,.61)),.21);
    let jaw=vec3f(s.x,s.y+.462,s.z-.216+s.y*.32);
    d=soft(d,rect3(jaw,vec3f(.556+a.z*.08,.49,.477),.301),.24);
    d=soft(d,oval(s-vec3f(.56,-.344,.162),vec3f(.191,.408,.352)),.19);
    d=soft(d,oval(s-vec3f(.443,-.038,.447),vec3f(.31,.246,.238)),.122);
    d=soft(d,ell(s,vec3f(.456,-.13,.545),vec3f(.237,.115,.159),.63),.124);
    // Broad orbit first, then hanging shelf above the lid.
    d=carve(d,ell(s,vec3f(.348,.234,.703),vec3f(.294,.222,.212),.14),.098);
    let t=vec3f(s.xy,s.z+.49*sq(s.x-.18));
    d=soft(d,ell(t,vec3f(.349,.387+a.y*.085,.584),vec3f(.374,.163,.247),.375),.11);
    d=soft(d,ell(t,vec3f(.254,.552,.566),vec3f(.27,.206,.16),.53),.102);
    d=soft(d,ell(s,vec3f(.078,.414,.688),vec3f(.09,.262,.169),-.19),.072);
    // Lid contours follow the eye, slit rises toward the temple.
    let o=s-vec3f(.348,.208,.592);
    let j=rot(o.xy,-.246);
    let globe=length(o)-.152;
    let lid=min(.045-1.19*j.x*j.x-j.y,.038-1.38*j.x*j.x+j.y);
    d=soft(d,max(globe-.038,lid),.052);
    d=soft(d,ell(s,vec3f(.379,.069,.61),vec3f(.226,.085,.096),.15),.069);
    d=carve(d,max(globe-.009,-lid),.009);
    // Short, flattened projecting nose with heavy outer alae.
    d=soft(d,oval(w-vec3f(0,.154,.713),vec3f(.16,.283,.184)),.13);
    d=soft(d,oval(w-vec3f(0,.018,.839),vec3f(.191,.146,.181)),.076);
    d=soft(d,ell(w,vec3f(.188,-.036,.832),vec3f(.125,.097,.139),-.46),.045);
    let u=vec3f(w.x,w.y,w.z+sq(w.x)*.54);
    d=soft(d,oval(u-vec3f(0,-.257,.778),vec3f(.515,.282,.188)),.125);
    d=soft(d,rail(u,vec3f(.228,-.07,.839),vec3f(.451,-.336,.808),.076,.046),.07);
    d=soft(d,oval(u-vec3f(0,-.8,.733),vec3f(.426,.245,.235)),.134);
    let noz=w-vec3f(.142,-.048,.97);
    d=carve(d,oval(vec3f(rot(noz.xy,.73),noz.z),vec3f(.069,.038,.145)),.018);
    // Arched open bite. Uneven commissures, two bulges of the upper lip.
    let b=u.y+.474+.17*sq(u.x)+.019*sin(p.x*9.);
    let edge=sq(u.x)*(.84+11.2*sq(u.x));
    let lip=abs(b)-.208+edge;
    let uv=vec3f(u.x,b,u.z);
    d=soft(d,oval(vec3f(u.x,b-.206+min(edge,.202)+.017*cos(u.x*21.),u.z-.939),vec3f(.325,.077,.082)),.034);
    d=soft(d,oval(vec3f(u.x,b+.208-min(edge,.202),u.z-.934),vec3f(.32,.077,.082)),.046);
    d=carve(d,max(lip*.51,.694-u.z),.022);
    // The fold turns in under the cheek instead of outlining the mouth.
    let crease=rail(u,vec3f(.253,-.071,.965),vec3f(.44,-.386,.896),.012,.029);
    d=carve(d,crease,.071);
    let furrow=rail(s,vec3f(.064,.399,.901),vec3f(.174,.631,.798),.014,.006);
    d=carve(d,furrow,.073);
    // Cleft chin. Ear angles backward from the temporal plane.
    d=carve(d,oval(u-vec3f(0,-.855,1.019),vec3f(.058,.105,.048)),.053);
    var ear=rail(s,vec3f(.714,.022,-.009),vec3f(1.075,.423,-.345),.168,.018);
    ear=carve(ear,ell(s,vec3f(.889,.163,-.041),vec3f(.17,.147,.137),.6),.032);
    d=soft(d,ear,.052);
    var h=vec2f(d,1);
    h=nearPart(h,globe,2.);
    h=nearPart(h,oval(uv-vec3f(0,0,.657),vec3f(.416,.295,.10)),3.);
    if s.y< -.083 && s.y> -.85 && s.x<.443 && p.z>.59 {
        let cell=min(2.,round((s.x-.046)/.092));
        let x=s.x-.046-.092*cell;
        let tooth=vec3f(x,b+.677*edge,u.z-.883+.36*sq(u.x));
        let chip=.022*sin(cell*4.31+8.*p.x);
        let lean=.23*sin(cell*4.1+21.*p.x);
        let top=rect3(vec3f(rot(tooth.xy-vec2f(0,.15+chip),lean),tooth.z),vec3f(.043,.092,.049),.035);
        let bottom=rect3(vec3f(rot(vec2f(x,b-.81*edge+.173+chip),-.62*lean),u.z-.886+.34*sq(u.x)),vec3f(.043,.079,.043),.032);
        h=nearPart(h,min(top,bottom),4.);
        let fang=rail(uv,vec3f(.205,-.154,.91),vec3f(.197,.013+.118*p.x,.953),.046,.016);
        h=nearPart(h,fang,4.);
    }
    let gum=vec3f(u.x,b+.64*edge-.229,u.z-.846);
    h=nearPart(h,oval(gum,vec3f(.319,.064,.074)),3.);
    let tongue=oval(uv-vec3f(.0,-.137,.748),vec3f(.27,.072,.12));
    h=nearPart(h,tongue,3.);
    return h;
}
fn field(p:vec3f)->vec2f {
    let q=vec3f(abs(p.x),p.y,p.z);
    var hit=vec2f(oval(p-vec3f(0,-.97,-.19),vec3f(.639,.925,.631)),1.);
    if p.y> -1.125 {let h=head(p);hit=nearPart(hit,h.x,h.y);}
    // Cuirass under three lapped plates. The raised lips cast real shadows.
    let shoulder=rail(q,vec3f(.28,-1.24,-.201),vec3f(1.43,-1.79,-.094),.481,.625);
    hit=nearPart(hit,min(shoulder,oval(p-vec3f(0,-2.,-.07),vec3f(1.6,.823,.932))),6.);
    let c=vec3f(q.x,p.y+.995-.27*q.x+.29*max(p.z,-.14),p.z+.143);
    let r=length(c.xz);
    let split=.04+.023*sin(22.*p.y);
    for(var i=0;i<3;i++){
        let j=f32(i);
        let y=c.y+j*.287+.035*sin(4.*c.x+j)+.015*sin(17.*p.x);
        let rad=.922+.313*j-.143*y-.14*j*abs(q.z);
        let plate=max(max(r-rad,abs(y)-.158),split-q.x);
        let lip=length(vec2f(r-rad,y+.15))-.027;
        hit=nearPart(hit,max(min(plate,lip),split-q.x),7.);
        let boss=vec3f(q.x-.197,y+.081,p.z+.143-rad+.017);
        hit=nearPart(hit,length(boss)-.044,8.);
        let lace=vec3f(p.x,p.y+1.29+.332*j,p.z-.806-.181*j);
        hit=nearPart(hit,rail(lace,vec3f(-.211,.07,-.029),vec3f(.211,-.085,.038),.019,.022),9.);
        hit=nearPart(hit,rail(lace,vec3f(.211,.07,-.029),vec3f(-.211,-.085,.038),.019,.022),9.);
    }
    // Streaming clumps: swept crown, broken fringe, hanging side lengths.
    let flow=p.y-.24*p.z+.081*sin(7.*p.x);
    let wave=.046*sin(6.*flow+5.*p.x)+.025*sin(11.*p.y+4.*p.x);
    let crest=oval(p-vec3f(0,.53,-.251),vec3f(.873,.94,.897));
    let knot=rail(p,vec3f(-.027,1.338,-.154),vec3f(.083,1.19,-.704),.302,.313);
    let base=vec3f(q.x+wave,p.y,p.z+.065*sin(5.*flow)+.04*p.x);
    var hair=soft(crest,knot,.122);
    hair=soft(hair,rail(base,vec3f(.595,.738,-.406),vec3f(.922,-1.01,-.59),.291,.494),.12);
    hair=soft(hair,oval(base-vec3f(.0,-.402,-.708),vec3f(.948,1.25,.521)),.187);
    let sweep=base.x+.226*p.y+.13*sin(8.*p.z+3.*p.y);
    let groove=.008*sin(67.*sweep)+.005*sin(107.*sweep+3.*p.z);
    let whorl=sin(35.*(p.z-.42*p.y)+sin(14.*sweep));
    let crown=smoothstep(.68,1.28,p.y);
    hair+=mix(groove+.008*whorl,.003*whorl+.001*sin(sweep*86.),crown);
    // Ridges swept from temple to crown give the hairline a direction.
    let scalp=vec3f(q.x,p.y+.032*sin(6.*p.x),p.z-.018*sin(7.*p.x));
    for(var i=0;i<5;i++){
        let k=f32(i);
        let root=vec3f(.481+.059*k,.974-.089*k,.404-.06*k);
        let tip=vec3f(.181+.121*k,1.384-.103*k,-.081-.066*k);
        hair=soft(hair,rail(scalp,root,tip,.058,.096)+.004*sin(83.*(p.y-.79*p.z)+5.*whorl),.074);
    }
    hit=nearPart(hit,hair,5.);
    for(var i=0;i<5;i++){
        let k=f32(i);
        let x=.797+.079*k;
        let w=vec3f(q.x+.067*sin(6.*p.y+k+1.7*p.x),p.y,p.z+wave);
        let lock=rail(w,vec3f(.654,.721-.134*k,.19-.112*k),vec3f(x,-.749-.223*k,.319-.104*k),.11,.049);
        hit=nearPart(hit,lock+.006*sin(124.*(w.x-.1*w.y)),5.);
    }
    // Outer strays bridge the temple and collar in profile.
    for(var i=0;i<6;i++){
        let k=f32(i);
        let t=clamp((.73-p.y)*.48,0.,1.);
        let f=sin(8.*p.y+k*5.+1.1*p.x);
        let w=vec3f(q.x-.101*sin(t*3.14159)-.052*f,p.y,p.z-.068*sin(f+8.*t));
        let wisps=rail(w,vec3f(.687,.694,.167-.138*k),vec3f(1.23+.061*k,-1.302+.135*sin(k*4.),.12-.176*k),.042,.008);
        hit=nearPart(hit,wisps,5.);
        let fly=rail(w,vec3f(.763,.605,.142-.096*k),vec3f(1.482+.074*k,-1.247-.064*k,.182-.175*k),.007,.003);
        hit=nearPart(hit,fly,5.);
    }
    return hit;
}
