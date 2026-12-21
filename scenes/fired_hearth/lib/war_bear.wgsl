fn warBear(p:vec3f)->vec2f {
    let k=controls().z;
    let q=vec3f(sqrt(p.x*p.x+.0001),p.yz);
    let shoulder=oval(p-vec3f(0,1.51,.32),vec3f(.82,.81,.77));
    var d=meld(oval(p-vec3f(0,1.27,-.36),vec3f(.705,.757,1.08)),shoulder,.31);
    let front=q.z>0.;
    let foot=vec3f(.508,.161,select(-.91,.693,front)+.24*p.x);
    let wrist=foot+vec3f(.017,.257,select(-.165,-.061,front));
    let elbow=foot+vec3f(.043,.719,select(.087,-.217,front));
    let blade=foot+vec3f(-.054,1.39,-.098);
    d=meld(d,lockShape(q,elbow,blade,.265,.396),.23);
    d=meld(d,lockShape(q,wrist,elbow,.19,.287),.141);
    let paw=q-foot;
    let digit=clamp(round(paw.x/.117),-2.,2.);
    let toe=paw-vec3f(.117*digit,-.046,.306-.024*digit*digit);
    let palm=oval(paw-vec3f(0,0,.064),vec3f(.283,.211,.313));
    d=meld(d,lockShape(q,foot,wrist,.201,.189),.114);
    d=meld(d,meld(palm,oval(toe,vec3f(.077,.129,.146)),.042),.087);
    d+=ankleFold(q-wrist-vec3f(0,0,.177),.226,.019*k);

    // Low skull carried forward below the shoulder hump.
    let skull=oval(p-vec3f(0,1.843,.94),vec3f(.511,.469,.471));
    d=meld(d,skull,.212);
    let ear=q-vec3f(.399,2.206,.95);
    let shell=oval(ear,vec3f(.161,.174,.117));
    d=meld(d,max(shell,-oval(ear-vec3f(.007,.017,.087),vec3f(.105,.12,.088))),.076);
    d=meld(d,oval(q-vec3f(.273,1.724,1.178),vec3f(.249,.23,.199)),.1);
    let jaw=oval(p-vec3f(0,1.551,1.321),vec3f(.259,.142,.264));
    d=meld(d,jaw,.072);
    d=meld(d,lockShape(p,vec3f(0,1.876,1.184),vec3f(0,1.735,1.505),.235,.164),.112);
    d=meld(d,oval(q-vec3f(.119,1.683,1.448),vec3f(.158,.124,.18)),.052);
    let mouth=q.y-1.592-.47*q.x*q.x;
    d=max(d,-max(abs(mouth)-.014,1.526-q.z-.62*min(q.x,.29)));
    // A deep collar hugs the scapula. A shorter inner row falls from
    // the cheek, turning toward the sternum underneath the jaw.
    if q.z>.19 && q.y>.47 {
        let lift=controls().w;
        for(var j=0;j<24;j++){
            let i=f32(j);
            let layer=f32(j%2);
            let t=.778+.1*i+.022*sin(3.7*i);
            let flank=sin(t);
            let root=vec3f((.561-.197*layer)*flank,1.771+(.521-.084*layer)*cos(t),
                           .877+.248*layer+.033*cos(i*4.2));
            let fall=.439+.128*cos(1.74*i)-.096*layer+.048*sin(4.*t);
            let end=root+vec3f((.296-.084*layer)*flank+.069*sin(2.1*i),
                -fall,.125-.331*flank+.173*layer+.081*sin(3.7*i));
            let guide=vec3f(flank,.06,.54+.37*layer);
            let lock=furLock(q,root,end,guide,.143-.025*layer+.041*sin(4.6*i),
                lift*(.119+.037*cos(2.2*i)),.87*cos(4.7*i));
            d=meld(d,lock,.024);
            // Break the outer contour with narrower locks following the guard hair.
            let wisp=end+vec3f(.071*cos(i*3.8),-.058,.068*sin(2.4*i));
            if j%3==0 {d=meld(d,furLock(q,root,wisp,guide,.048+.012*sin(i),lift*.163,-.64),.012);}
        }
        for(var j=0;j<7;j++){
            let i=f32(j);
            let root=vec3f(.619+.086*sin(.38*i),1.984-.129*i,.641+.051*cos(4.*i));
            let end=root+vec3f(.251+.042*sin(i*4.),-.32-.109*cos(2.3*i),.054+.123*sin(1.64*i));
            d=meld(d,furLock(q,root,end,vec3f(1,0,.38),.096+.019*cos(i),lift*.113,.72*sin(i)),.021);
        }
    }
    let eye=animalOrbit(d,q-vec3f(.246,1.943,1.342),vec2f(.48,.8773),.083,k);
    var a=addPart(vec2f(eye.x,2),eye.y,0.);
    let nose=q-vec3f(0,1.782,1.606);
    let nostril=length(nose-vec3f(.093,.017,.083))-.039;
    a=addPart(a,max(oval(nose,vec3f(.16,.099,.088))-noseGrain(nose),-nostril),0.);
    a=addPart(a,lockShape(toe,vec3f(0,.038,.094),vec3f(0,-.095,.196),.043,.006),8.);
    let shawl=max(abs(shoulder-.04)-.054,abs(q.z-.324)-.37);
    a=addPart(a,shawl,select(7.,5.,abs(q.z-.324)>.316));
    let cap=oval(q-vec3f(.59,1.578,.417),vec3f(.376,.583,.439));
    let lip=fract(q.y*5.+.28*q.z);
    return addPart(a,max(scute(cap,(abs(lip-.157)-.123)*.2),1.31-q.y),select(4.,5.,lip<.142));
}
