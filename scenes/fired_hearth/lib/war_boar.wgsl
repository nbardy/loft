fn warBoar(p:vec3f)->vec2f {
    let k=controls().z;
    let q=vec3f(sqrt(p.x*p.x+.0001),p.yz);
    let rib=oval(p-vec3f(0,1.21,-.29),vec3f(.65,.73,1.24));
    let chest=oval(p-vec3f(0,1.34,.53),vec3f(.73,.78,.76));
    var d=meld(rib,chest,.31);
    let fore=q.z>0.;
    let foot=vec3f(.443,.163,select(-1.064,.667,fore)+.195*p.x);
    let knee=foot+vec3f(.034,.339,select(-.191,.02,fore));
    let elbow=foot+vec3f(.025,.676,select(.088,-.156,fore));
    d=meld(d,lockShape(q,elbow,foot+vec3f(-.026,1.134,.027),.213,.337),.245);
    d=meld(d,lockShape(q,knee,elbow,.151,.223),.1);
    d=meld(d,lockShape(q,foot,knee,.119,.147),.083);
    d+=ankleFold(q-knee-vec3f(0,0,.127),.178,.016*k);
    let hoof=q-foot;
    let cleft=vec3f(abs(hoof.x)-.086-.075*hoof.z,hoof.y+.057+.216*hoof.z,hoof.z-.082);
    let horn=max(oval(cleft,vec3f(.089,.139,.201)),.014-abs(hoof.x)+.06*hoof.z);
    // Jaw, zygomatic plane and a convex bridge above the tusk root.
    d=meld(d,oval(p-vec3f(0,1.236,1.107),vec3f(.545,.529,.616)),.24);
    d=meld(d,oval(q-vec3f(.294,1.035,1.325),vec3f(.259,.271,.315)),.131);
    d=meld(d,lockShape(p,vec3f(0,1.256,1.217),vec3f(0,.985,1.823),.368,.202),.16);
    d=meld(d,oval(p-vec3f(0,.793,1.564),vec3f(.314,.19,.414)),.115);
    d=max(d,-max(abs(q.y-.793-.31*q.x*q.x)-.016,1.784-q.z-.62*min(q.x,.37)));
    let ear=q-vec3f(.423,1.708,1.021);
    let blade=vec3f(ear.x-.471*ear.y,ear.y,ear.z+.409*ear.y);
    let cup=oval(blade,vec3f(.174,.348,.108));
    d=meld(d,max(cup,-oval(blade-vec3f(0,.052,.085),vec3f(.135,.25,.095))),.059);
    let lift=controls().w;
    // Sweep the crest back across the saddle of the neck in two offset rows.
    // Carry the undercoat through the crest so the parted outer row
    // can lift without exposing a slot of sky above the shoulder.
    d=meld(d,oval(p-vec3f(0,1.909,.478),vec3f(.318,.259,.696)),.152);
    if q.y>1.38 && q.z<1.68 {
        for(var j=0;j<21;j++){
            let i=f32(j);
            let outer=f32(j%2);
            let z=.152+.055*i+.018*sin(7.1*i);
            let x=.064+.154*outer+.035*cos(4.3*i);
            let y=2.055-.51*(z-.52)*(z-.52)-.063*outer-.14*smoothstep(.92,1.25,z);
            let root=vec3f(x,y,z);
            let end=root+vec3f(.036+.112*outer,.086*lift+.215*(z-.62)+.034*sin(4.*i),-.431-.098*cos(2.4*i));
            let lock=furLock(q,root,end,vec3f(.2,1,0),.103+.022*sin(i*2.6),lift*(.094+.023*sin(4.7*i)),.69*cos(2.*i));
            d=meld(d,lock,.036);
            if outer>0. {
                let strand=end+vec3f(.073,.024,-.077*cos(i));
                d=meld(d,furLock(q,root,strand,vec3f(.32,1,0),.039,.126*lift,-.55),.01);
            }
        }
    }
    if q.y>.424 && q.z>-.07 {
        for(var j=0;j<22;j++){
            let i=f32(j);
            let layer=f32(j%2);
            let u=i/21.;
            let root=vec3f(.327+.114*sin(3.14*u)+.103*layer+.021*sin(i*3.8),
                .891+.945*u,1.166+.081*sin(4.*u)-.21*layer+.041*cos(i*2.2));
            let end=root+vec3f(.309-.046*layer+.042*cos(2.8*i),
                -.335+.529*u+.064*sin(i*4.6),-.404-.137*cos(2.3*i));
            let lock=furLock(q,root,end,vec3f(1,.22,.22),.088+.032*sin(4.9*i),
                lift*(.109+.033*cos(2.*i)),.86*sin(i*1.79));
            d=meld(d,lock,.033);
            let wisp=end+vec3f(.038,.079*sin(4.2*i),-.087);
            d=meld(d,furLock(q,root,wisp,vec3f(1,.3,.4),.036,.146*lift,-.69),.012);
        }
    }
    let eye=animalOrbit(d,q-vec3f(.413,1.364,1.472),vec2f(.8,.6),.075,k);
    var a=addPart(vec2f(eye.x,1),eye.y,0.);
    a=addPart(a,horn,0.);
    let snout=q-vec3f(0,1.003,1.951);
    let disc=max(oval(snout,vec3f(.268,.218,.197)),snout.z-.121);
    let nostril=oval(snout-vec3f(.11,.027,.12),vec3f(.063,.083,.085));
    a=addPart(a,max(disc,-nostril),5.);
    a=addPart(a,max(nostril+.006,snout.z-.071),0.);
    let tusk=curvedTaper(q,vec3f(.21,.858,1.558),vec3f(.749,.514,1.873),vec3f(.66,1.331,1.918),.119,.006);
    a=addPart(a,tusk,select(5.,8.,q.y>1.128));
    let trim=abs(fract((q.z+.08)*3.)-.5);
    let panel=max(max(scute(abs(rib-.037)-.042,(.446-trim)/3.),abs(q.z+.43)-.86),1.01-q.y);
    a=addPart(a,panel,select(6.,5.,trim>.438 || q.y<1.07));
    return addPart(a,max(abs(chest-.029)-.032,abs(q.z+.45*q.y-1.29)-.104),6.);
}
