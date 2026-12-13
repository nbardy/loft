// Sunlit cloud decks end in a narrow blue scattering layer.
fn ground(rd:vec3f,uv:vec2f)->vec3f {
    let horizon=uv.y+.151-.379*uv.x+.121*sq(uv.x);
    let ray=vec3f(rd.xy,rd.z)*3.3;
    let dust=grain3(ray)+.25*grain3(ray*4.);
    let star=pow(saturate((grain3(rd*473.)-.79)/.21),6.);
    let space=vec3f(.002,.005,.011)*(.13+1.4*dust)+vec3f(.135,.185,.24)*star;
    let a=vec3f(uv.x,sqrt(abs(horizon)+.005),3.8);
    let q=vec3f(a.x-.47*a.y,a.y+.27*a.x,a.z)*9.;
    let wind=q+vec3f(.28*grain3(q*1.7),.12*grain3(q*3.),.0);
    let swirl=.54*grain3(wind)+.47*grain3(wind*3.)+.32*grain3(wind*7.)+.24*grain3(wind*13.);
    let cloud=smoothstep(.71,1.26,swirl+.27*grain3(wind*37.));
    let ocean=mix(vec3f(.022,.049,.091),vec3f(.215,.287,.393),cloud);
    let planet=ocean*(.72+.28*uv.x)+vec3f(.07,.142,.296)*exp(-7.*abs(horizon));
    let air=vec3f(.09,.245,.459)*exp(-38.*abs(horizon))+vec3f(.207,.42,.663)*exp(-213.*abs(horizon));
    return mix(planet,space,smoothstep(-.006,.006,horizon))+air;
}
fn pigment(p:vec3f,n:vec3f,v:vec3f,id:f32,fp:f32)->Coat {
    let s=vec3f(abs(p.x),p.yz);
    let q=podLocal(s);
    let nacelle=s.x>.947+sculpt().y*.11;
    let rear=p.z< -.826;
    let d=frameRig().w;
    let low=grain3(p*5.);
    let med=grain3(p*37.);
    let grit=grain3(p*153.);
    let near=1.-smoothstep(.003,.013,fp);
    let bump=d*near*(vec3f(grit,grain3(p*153.+22.),grain3(p*153.-21.))-.5);
    // Cylindrical unwrap for both engine systems. Elsewhere use the dominant face.
    var uv=vec2f(p.z,p.x);
    if abs(n.x)>abs(n.y) {uv=vec2f(p.z,p.y);}
    if abs(n.z)>max(abs(n.x),abs(n.y)) {uv=p.xy;}
    if nacelle {uv=vec2f(q.z,atan2(q.y,q.x)*.248);}
    if rear {uv=vec2f(-p.z,atan2(p.y,s.x)*.444);}
    var panel=uv*vec2f(3.7,6.53);
    if nacelle {panel=uv*vec2f(4.79,10.268);}
    if rear {panel=uv*vec2f(5.,5.735);}
    panel.x+=.135*floor(panel.y);
    let u=fract(panel);
    let cell=grain3(vec3f(floor(panel),3.06));
    let edge=min(u,1.-u)*vec2f(1.65,1.);
    let width=max(.006,fp*3.2);
    let gap=min(edge.x,edge.y);
    let seam=1.-smoothstep(.008,.016+width,gap);
    let bevel=1.-smoothstep(.018,.037+width,gap);
    let bolt=1.-smoothstep(.009,.019+width,length(edge-vec2f(.071,.074)));
    let sub=1.-smoothstep(.004,.015+width,abs(u.x-.72));
    let grime=smoothstep(.36,.83,.42*low+.44*med+.19*grit+.22*bevel);
    var base=mix(vec3f(.153,.151,.137),vec3f(.33,.308,.262),cell);
    var rough=.414;
    var metal=.65;
    var glow=vec3f(0);
    if id==2. {base=mix(vec3f(.08,.099,.113),vec3f(.211,.227,.222),cell);}
    if id==3. {base=vec3f(.056,.061,.068)*(.52+cell);}
    if id==4. {base=vec3f(.211,.139,.072)*(.63+cell*.62);}
    if id==6. || id==5. {
        var panes=vec2f(s.z*13.1,p.y*18.1);
        if id==6. {panes=vec2f((p.x/(.378-.48*(p.z-1.815)))*3.14,p.z*7.1);}
        let mask=abs(fract(panes)-.5);
        let bar=smoothstep(.416,.49,max(mask.x,mask.y));
        let tint=.26+.51*grain3(vec3f(floor(panes),5.));
        let glass=mix(vec3f(.006,.021,.037),vec3f(.04,.093,.138),tint);
        let inside=vec3f(.013,.042,.069)*smoothstep(.704,.739,tint);
        return Coat(mix(glass,vec3f(.045,.037,.027),bar),normalize(n+.031*bump),.143+.32*bar,.579,(inside+glass*.21)*(1.-bar));
    }
    if id==7. {
        let ribs=smoothstep(.085,.17,abs(fract(p.z*14.)-.5));
        glow=vec3f(13.3,5.41,.621)*ribs;
        base=vec3f(.072,.034,.004);
    }
    if id==8. {
        let r=length(q.xy);
        glow=vec3f(.45,2.91,5.73)*(.64+.29*cos(r*182.)+.74*exp(-18.*r));
    }
    let band=abs(p.z+.904);
    let oxide=select(band<.062,abs(q.z+.172)<.034,nacelle);
    if oxide && id<3. {base=mix(base,vec3f(.249,.081,.053),.76);}
    if s.x<.245 && p.y>.484 && p.z< -.25 && p.z> -.55 {
        let badge=vec2f(p.x,p.z+.386);
        if abs(length(badge)-.081)<.009 || abs(badge.x+badge.y*.47)<.008 {base=vec3f(.774,.672,.391);}
    }
    let vent=step(.58,cell)*step(.315,u.x)*step(u.x,.62)*step(.2,u.y)*step(u.y,.78);
    let grille=vent*smoothstep(.34,.6,fract(u.x*22.))*near;
    let scratches=smoothstep(.66,.89,grain3(p*vec3f(339,229,13)))*near;
    let wear=saturate(.48*bevel+.63*scratches)*smoothstep(.38,.71,med);
    base=mix(base,vec3f(.55,.51,.405),wear*d);
    base*=1.-.65*d*max(seam*(.44+.56*cell),max(grille,max(.7*bolt,.65*sub*step(cell,.34))));
    base*=1.-d*(.57*grime+.25*(.5-grit)*near+.33*(.5-low));
    rough+=d*(.26*grime+.13*(grit-.5)*near-.18*wear);
    metal-=.34*d*grime;
    // Secondary splits and fasteners are confined to service panels.
    let small=abs(fract(panel*vec2f(3.,2.))-.5);
    let hatch=step(.59,cell)*step(.19,u.x)*step(.078,edge.y);
    let joint=smoothstep(.448,.492,max(small.x,small.y))*hatch;
    let marks=step(.849,med)*step(.15,edge.y)*step(.69,u.x);
    base*=1.-d*near*(.57*joint+.46*marks);
    let lamp=length(s-vec3f(.365,.279,1.808));
    glow+=vec3f(4.6,5.7,7.2)*exp(-sq(lamp/.021));
        let stripe=step(.249,q.z)*step(q.z,.319)*step(.81,s.x);
    let stencils=smoothstep(.44,.47,abs(fract(uv.x*42.)-.5));
    if stripe>.5 && abs(q.y)<.039 {base=mix(base,vec3f(.697,.65,.485),stencils);}
        if s.x<.24 && p.y>.403 && p.z>1.77 && p.z<1.819 {
        let ribs=abs(fract(p.x*58.)-.5);
        base*=mix(.16,1.,smoothstep(.21,.38,ribs));
    }
    if s.x<.226 && p.y>.458 && p.z<.026 && p.z> -.25 {
        let strip=smoothstep(.28,.41,abs(fract(p.x*45.)-.5));
        let vents=step(.054,s.x)*step(.114,abs(p.z+.097)+.071);
        base*=1.-vents*(1.-strip)*.747;
    }
    let tilt=vec3f(sign(u.y-.5),.47,sign(u.x-.5));
    let sn=normalize(n+.142*bump+d*.117*(bevel-seam)*tilt);
    if nacelle && abs(q.z-.23)<.019 && q.y>.241 && abs(q.x)<.031 {
        glow=select(vec3f(2.4,.038,.006),vec3f(.027,2.61,.581),p.x>0.);
    }
    if rear {glow+=vec3f(.211,.074,.009)*exp(-9.*abs(p.z+1.609))*(.65+.35*low);}
    return Coat(base,sn,rough,metal,glow);
}
