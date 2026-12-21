fn shieldCentre(walk:f32)->vec3f {
    return vec3f(-.229+.067*walk,1.014+.06*walk,.397);
}
fn shieldYaw(i:u32)->f32 {
    return array(.74,.25,.76,.43)[i]+processionSettings().y;
}
// Quarter the shield towards the march. The face is convex and the
// perimeter is measured in the same chart as the hide and centre boss.
fn legionShield(p:vec3f,i:u32,walk:f32,h:vec2f)->vec2f {
    let q=turn(p-shieldCentre(walk),shieldYaw(i));
    let v=tilt(q,.08+.105*walk);
    let y=v.y;
    let x=abs(v.x);
    let arch=sqrt(x*x+.00032);
    let shape=array(
        max(y-.457+.58*arch,arch-.274+.49*max(.018-y,0.)),
        length(v.xy*vec2f(1.,.82))-.312,
        max(abs(y)-.426,arch-.259+.135*smoothstep(.13,.48,abs(y))),
        max(y-.45+.31*arch,arch-.286+.64*max(-.057-y,0.))
    )[i];
    let z=v.z+.44*x*x+.11*y*y;
    let pigment=array(7.,5.,4.,7.)[i];
    var hit=addPart(h,max(shape,abs(z)-.037),pigment);
    hit=addPart(hit,length(vec2f(shape+.014,z-.035))-.018,6.);
    hit=addPart(hit,egg(v-vec3f(0,0,.048),vec3f(.079,.079,.044)),6.);
    let band=select(abs(y-.063),abs(x-.105),i==2u);
    return addPart(hit,max(shape+.023,max(band-.01,abs(z-.04)-.009)),6.);
}

fn legionary(p:vec3f,i:u32,h:vec2f)->vec2f {
    let walk=sin(6.2831853*controls().x+array(1.12,3.93,2.71,5.16)[i]);
    let lean=.123+.046*walk;
    let q=tilt(p-vec3f(0,.94,0),lean)+vec3f(0,.94,0);
    let chest=egg(q-vec3f(0,1.197,0),vec3f(.158,.313,.245));
    let tunic=block(q-vec3f(.021,.888,0),vec3f(.176,.225,.224),.096);
    var hit=addPart(h,min(chest,tunic),5.);
    hit=addPart(hit,block(q-vec3f(.005,1.011,0),vec3f(.18,.051,.227),.045),7.);
    let cloak=tilt(q-vec3f(.24,1.049,0),.431+.116*walk);
    hit=addPart(hit,egg(cloak,vec3f(.092,.491,.223)),select(5.,7.,i==1u));
    let head=tilt(q-vec3f(-.058,1.623,0),-.082+.096*walk);
    let sash=tilt(q-vec3f(.008,1.252,0),-.49);
    hit=addPart(hit,block(sash,vec3f(.058,.278,.229),.044),7.);
    let r=vec3f(head.xy,abs(head.z));
    let mane=egg(head-vec3f(.069,-.014,0),vec3f(.184,.232,.182));
    for(var k=0;k<4;k++){
        let u=f32(k);
        let lock=sweep(r,vec3f(-.031+.062*u,.095-.022*u,.125),
            vec3f(.062+.079*u,-.193+.033*u,.181-.023*u),.081,.011);
        hit=addPart(hit,lock,select(11.,9.,k==2));
    }
    let beard=sweep(r,vec3f(-.022,.016,.108),vec3f(.055,-.223,.162),.092,.021);
    hit=addPart(hit,min(mane,beard),select(11.,9.,i==2u));
    hit=addPart(hit,egg(head-vec3f(-.076,.013,0),vec3f(.137,.147,.141)),9.);
    hit=addPart(hit,egg(head-vec3f(-.194,-.028,0),vec3f(.089,.065,.102)),10.);
    hit=addPart(hit,length(head-vec3f(-.268,.006,0))-.037,4.);
    hit=addPart(hit,length(r-vec3f(-.045,.153,.124))-.057,9.);
    hit=addPart(hit,length(r-vec3f(-.181,.05,.082))-.022,4.);
    for(var side=-1;side<=1;side+=2){
        let s=f32(side);
        let step=s*walk;
        let hip=vec3f(0,.821,.113*s);
        let knee=vec3f(-.102+.178*step,.452+.047*step,.14*s);
        let ankle=vec3f(.346*step,.114+.084*max(0.,step),.149*s);
        hit=addPart(hit,sweep(p,hip,knee,.132,.095),5.);
        hit=addPart(hit,sweep(p,knee,ankle,.091,.065),4.);
        let boot=tilt(p-ankle,.47*max(0.,step));
        hit=addPart(hit,block(boot+vec3f(.06,.052,0),vec3f(.151,.076,.077),.058),4.);
        let shoulder=vec3f(-.048,1.368,.212*s);
        let elbow=vec3f(-.095*step,1.139,.271*s);
        // The near hand follows the back of the boss regardless of stride.
        let grip=shieldCentre(walk)+turn(vec3f(0,0,-.128),-shieldYaw(i));
        let hand=select(vec3f(-.204-.164*step,.957+.09*step,.295*s),grip,side>0);
        hit=addPart(hit,sweep(p,shoulder,elbow,.105,.076),5.);
        hit=addPart(hit,egg(p-shoulder,vec3f(.168,.114,.121)),7.);
        hit=addPart(hit,sweep(p,elbow,hand,.081,.057),4.);
        hit=addPart(hit,length(p-hand)-.076,9.);
    }
    let tip=vec3f(.61,.63+.149*walk,.061);
    let tail=bow(p,vec3f(.11,.856,0),vec3f(.48,.36,.025),tip,.032,.018);
    hit=addPart(hit,tail,9.);
    hit=addPart(hit,egg(p-tip,vec3f(.044,.074,.038)),11.);
    return legionShield(p,i,walk,hit);
}

fn rankOrigin(i:u32)->vec3f {
    let x=array(-5.79,-5.29,-3.93,-3.07)[i];
    let z=-3.12+processionSettings().x*array(-1.11,.231,-.707,.397)[i];
    return vec3f(x,0,z);
}
fn marcher(p:vec3f,h:vec2f)->vec2f {
    var hit=h;
    for(var i=0u;i<4u;i++){
        let q=p-rankOrigin(i);
        let bound=block(q-vec3f(0,.932,0),vec3f(.74,.969,.736),.036);
        if bound<.075 { hit=legionary(q,i,hit); }
        else {hit.x=min(hit.x,bound);}
    }
    return hit;
}
