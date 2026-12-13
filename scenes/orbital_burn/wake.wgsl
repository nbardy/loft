// The ring stays at ignition in the coasting frame. The emitter moves with
// the ship. These are two separate points as soon as acceleration starts.
fn waveGeometry(rd:vec3f)->vec4f {
    let age=drive.x-13.;
    if age<0. || age>1.82 || rd.z<.001 {return vec4f(0.);}
    let dist=(-2.23-cam.eye.z)/rd.z;
    let xy=cam.eye.xy+dist*rd.xy;
    let R=length(xy);
    let radial=xy/max(.0001,R);
    let irregularity=.042*(grain3(vec3f(radial*7.,age*3.))-.5);
    let expansion=age*(9.4+2.14*age);
    let d=R-expansion*(1.+irregularity);
    let w=.025+.19*age;
    let impulse=exp(-2.78*age)*smoothstep(0.,.043,age);
    let gradient=(d/w)*exp(-.35*sq(d/w));
    let ring=1.54*exp(-abs(d)/w)+.69*exp(-abs(d+.31)/(.21+age));
    let secondary=exp(-abs(R-.54*expansion)/(.037+.076*age));
    return vec4f(radial*(.083*gradient*impulse),ring*impulse,secondary*sqrt(impulse));
}
fn wake(uv:vec2f,rd:vec3f,depth:f32,shock:vec4f)->vec3f {
    let t=drive.x;
    let age=max(0.,t-13.);
    let nozzle=cam.position+vec3f(0,0,-2.23);
    let strength=drive.z;
    let full=drive.w;
    let tail=project(nozzle);
    let d=uv-tail;
    let occlusion=smoothstep(-.035,.035,depth+.29-distance(cam.eye,nozzle));
    let fading=1.-smoothstep(.965,1.61,age);
    // Limit the luminous tube to the segment in front of the nearest solid
    // surface. A petal crossing a plume therefore covers its inner core.
    let lengthZ=.017+.235*sq(strength)+full*(2.91+cam.position.z);
    let rayZ=select(min(rd.z,-.0001),max(rd.z,.0001),rd.z>0.);
    let tip=(nozzle.z-cam.eye.z)/rayZ;
    let end=tip-lengthZ/rayZ;
    let lo=max(0.,min(tip,end));
    let hi=min(depth,max(tip,end));
    var light=vec3f(0.);
    if hi>lo && fading>.0 && t>=6. {
        let h=clamp(-dot(cam.eye.xy,rd.xy)/max(.0001,dot(rd.xy,rd.xy)),lo,hi);
        let p=cam.eye+rd*h;
        let fromTip=max(0.,nozzle.z-p.z);
        let u=fromTip/lengthZ;
        let tube=.069+.035*strength+.082*full+min(.38,.024*fromTip);
        let fog=grain3(vec3f(p.xy*9.4,p.z*1.767+t*18.));
        let R=length(p.xy)/(tube*(.89+.22*fog));
        let fade=1.-smoothstep(.41,1.,u);
        let hot=exp(-sq(R)*2.84)*(1.+.47*cos(fromTip*15.4-48.*t));
        let shell=exp(-sq(2.67*(R-.79)))+.21*exp(-sq(R*.39));
        let jet=36.*vec3f(.716,.889,1.)*hot+vec3f(.21,.619,1.21)*shell*4.4;
        light+=jet*fading*fade*(.025*sq(strength)+full)*saturate((hi-lo)*4.)*(.66+.62*fog);
    }
    if t>=6. && fading>0. {
        let iris=exp(-dot(d,d)*267.)+.23*exp(-length(d)*6.2);
        let glint=exp(-72.*abs(d.y)-5.3*abs(d.x));
        light+=reactorHue()*(iris*.75+glint*.57)*occlusion*sq(strength)*fading;
    }
    if t<12.88 {return light;}
    let front=uv-project(vec3f(0,0,-2.23));
    let flash=smoothstep(12.976,13.004,t)*exp(-sq((t-13.044)/.088));
    let ringScreen=vec3f(.141,.453,1.232)*shock.z+vec3f(.051,.239,.495)*shock.w;
    light+=ringScreen*(1.4+1.7*grain3(vec3f(uv*32.,age*11.)));
    light+=flash*vec3f(.528,.814,1.)*(.24+5.23*exp(-3.4*length(front))+24.*exp(-98.*abs(front.y)-2.6*abs(front.x)));
    let farPoint=project(vec3f(0,0,10000.));
    let strand=uv-farPoint;
    let r=length(strand);
    let polar=atan2(strand.y,strand.x);
    let spoke=polar*134.17;
    let id=bitcast<u32>(i32(floor(spoke)));
    let bend=abs(fract(spoke)-.5);
    let thin=1.-smoothstep(.014,.034+.029/max(.08,r),bend);
    let band=exp(-sq((r-.136-1.22*rnd(id)-age*(.68+1.9*rnd(id+1u))+.94)/.192));
    let lines=thin*band*pow(rnd(id+81u),5.)*smoothstep(.16,.53,age)*(1.-smoothstep(.66,1.34,age));
    light+=vec3f(.219,.56,1.287)*lines;
    // An unresolved final point at the perspective limit survives the hull.
    let glint=uv-mix(tail,farPoint,smoothstep(1.3,1.59,age));
    let wink=exp(-sq((age-1.331)/.163));
    light+=vec3f(.43,.729,1.)*wink*(8.*exp(-5100.*dot(glint,glint))+3.*exp(-390.*abs(glint.y)-9.*abs(glint.x)));
    return light;
}
