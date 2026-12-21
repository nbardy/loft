fn lionHead(p:vec3f,ctrl:vec4f)->vec2f{
    let x=sqrt(p.x*p.x+.000003);
    let q=vec3f(x,p.y-1.793-ctrl.y*p.z,p.z-.055);
    let m=vec3f(x/ctrl.x,q.yz);
    var a=lionMane(m,p.x/sqrt(p.x*p.x+.0001),ctrl.w);
    let ear=q-vec3f(.117,.106,.023);
    let cup=vec3f(ear.x-.41*ear.y,ear.y,ear.z+.31*ear.x);
    let hollow=oval(cup-vec3f(0,.003,.018),vec3f(.026,.033,.023));
    a=pickNear(a,-blendD(-oval(cup,vec3f(.034,.043,.024)),hollow,.009),1);
    a=pickNear(a,oval(cup-vec3f(0,0,-.007),vec3f(.025,.033,.01)),2);

    // Local stretch fades out at the orbits. The nose, jaw and lip move together.
    let face=q-vec3f(0,0,ctrl.z*(1.-smoothstep(-.053,.02,q.y)));
    var skull=oval(q-vec3f(0,.014,.022),vec3f(.111,.124,.118));
    let cheek=face-vec3f(.073,-.018,.083);
    skull=blendD(skull,oval(vec3f(cheek.x-.38*cheek.y,cheek.y,cheek.z+.38*cheek.x),
        vec3f(.038,.071,.043)),.027);
    skull=blendD(skull,tube(face,vec3f(.067,-.025,.073),vec3f(.027,-.095,.145),.043,.044),.04);
    let bridge=face-vec3f(0,-.013,.15);
    let nasal=vec3f(bridge.xy,bridge.z+.67*bridge.y);
    skull=blendD(skull,oval(nasal,vec3f(.037,.076,.032)),.038);
    // Carve a socket behind a slanted brow, then roll the lids over the globe.
    let e=q-vec3f(.052,.013,.128);
    let lid=vec3f(e.x,e.y-.31*e.x,e.z+.65*e.x);
    skull=-blendD(-skull,oval(lid,vec3f(.034,.021,.025)),.013);
    skull=blendD(skull,tube(q,vec3f(.019,.03,.134),vec3f(.084,.054,.103),.019,.017),.025);
    skull=blendD(skull,tube(q,vec3f(.029,-.003,.137),vec3f(.081,.006,.103),.009,.013),.014);
    let jaw=oval(face-vec3f(0,-.113,.155),vec3f(.055,.037,.046));
    skull=blendD(skull,jaw,.031);
    let pad=face-vec3f(.029,-.076,.16);
    let pads=oval(vec3f(pad.x+.16*pad.y,pad.y+.17*pad.x,pad.z+.39*pad.x),vec3f(.04,.033,.041));
    skull=blendD(skull,pads,.029);
    // Cut into the joined pads. A separate ribbon here floats in profile.
    let lip=face.y+.099+.16*x-.003*cos(73.*x);
    let groove=max(abs(lip)-.0016,max(.17-face.z-.32*x,x-.058));
    skull=-blendD(-skull,groove,.006);
    let muzzleTone=select(1.,3.,jaw<.003 || (pads<.002 && face.y<-.089+.005*cos(63.*x)));
    a=pickNear(a,skull,select(muzzleTone,4.,groove<.0018));
    let u=clamp(lid.x,-.025,.025);
    let arch=1.-u*u/.000625;
    let globe=length(lid-vec3f(0,0,-.018))-.029;
    let opening=max(lid.y-.006*arch,-lid.y-.011*arch);
    let rim=length(vec3f(lid.x-u,opening,lid.z-.011*arch))-.0029;
    a=pickNear(a,rim,4);
    a=pickNear(a,max(globe,opening),5.);
    // Flared upper corners, low central point and recessed nostrils.
    let nose=face-vec3f(0,-.053,.2);
    let wedge=vec3f(nose.x,nose.y-.31*nose.x,nose.z+.29*nose.x);
    let nostril=oval(wedge-vec3f(.023,.001,.014),vec3f(.009,.006,.009));
    let leather=oval(wedge,vec3f(.036,.017,.018));
    a=pickNear(a,-blendD(-leather,nostril,.004),4);
    a=pickNear(a,tube(face,vec3f(0,-.063,.201),vec3f(0,-.097,.189),.003,.002),4);
    for(var i=0;i<5;i++){
        let f=f32(i);
        a=pickNear(a,taperedLock(face,vec3f(.009*f,-.13,.17-.003*f),
            vec3f(.011*f,-.16+.004*f+.004*sin(f*4.),.164-.004*f),vec3f(.003,0,.008),.013),3);
    }
    let band=vec3f(x,q.y-.071-.06*x,q.z-.128+5.6*x*x);
    a=pickNear(a,max(length(band.yz)-.006,x-.112),8);
    a=pickNear(a,length(q-vec3f(0,.073,.129))-.011,8);
    for(var j=0;j<3;j++){
        let t=saturate((1.748-p.y)/.264);
        let phase=t*19.+2.094*f32(j);
        // Bow out over the cowl before dropping onto the chest.
        let braid=vec3f(.163-.045*t+.014*sin(phase),1.748-.264*t,
            .062+.158*smoothstep(0.,.61,t)+.006*sin(2.*phase));
        a=pickNear(a,length(vec3f(x,p.yz)-braid)-.014,2);
        let b=saturate((1.845-p.y)/.394);
        let turn=b*23.+2.094*f32(j);
        let rear=vec3f(.022*sin(turn),1.845-.394*b,
            -.152-.071*smoothstep(.0,.52,b)-.045*smoothstep(.56,.98,b)+.009*sin(2.*turn));
        a=pickNear(a,length(p-rear)-.019,2);
    }
    a=pickNear(a,tube(p,vec3f(0,1.46,-.267),vec3f(0,1.437,-.267),.022,.018),8);
    a=pickNear(a,tube(q,vec3f(.121,-.281,.165),vec3f(.117,-.298,.165),.024,.024),8);
    a=pickNear(a,tube(q,vec3f(.117,-.311,.165),vec3f(.097,-.363,.172),.022,.004),2);
    return a;
}
