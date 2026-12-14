// The ring stays at ignition in the coasting frame. The emitter moves with
// the ship. These are two separate points as soon as acceleration starts.
fn waveGeometry(rd:vec3f)->vec4f {
    let age=burn.x-13.;
    if age<0. || age>1.82 || rd.z<.001 {return vec4f(0.);}
    let dist=(-2.252-cam.eye.z)/rd.z;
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
    let t=burn.x;
    let age=max(0.,t-13.);
    let nozzle=cam.position+vec3f(0,0,-2.252);
    let strength=burn.z;
    let full=burn.w;
    let tail=project(nozzle);
    let d=uv-tail;
    let occlusion=smoothstep(-.035,.035,depth+.29-distance(cam.eye,nozzle));
    let fading=1.-smoothstep(.965,1.61,age);
    // Limit the luminous tube to the segment in front of the nearest solid
    // surface. A petal crossing a plume therefore covers its inner core.
    let ion=saturate((full-.14)/.5);
    let lengthZ=.025+.142*strength+full*4.08+1.38*(1.-ion)*sq(saturate(full/.14))+cam.position.z;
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
        // A hot throat opens into turbulent shear layers. Barrel shocks
        // convect toward the free end rather than stay glued to the nozzle.
        let bell=1.-exp(-fromTip*2.8);
        let cells=cos(18.7*log(1.+1.78*fromTip)-t*6.8);
        let tube=.057+.044*strength+bell*(.042+.385*full)*(.94+.135*cells)+min(.195,.017*fromTip);
        let fog=grain3(vec3f(p.xy*9.4,p.z*1.767+t*18.));
        let R=length(p.xy)/(tube*(.79+.42*fog));
        let fade=1.-smoothstep(.16,1.,u);
        let hot=exp(-sq(R)*2.84)*(1.+.47*cos(fromTip*15.4-48.*t));
        let shell=exp(-sq(2.67*(R-.79)))+.21*exp(-sq(R*.39));
        let mantle=mix(vec3f(.126,.63,1.3),vec3f(.54,.126,.836),smoothstep(.16,.96,u));
        let diamonds=pow(saturate(.5-.5*cells),4.)*exp(-sq(R)*7.);
        let blue=7.*vec3f(.39,.726,1.23)*(hot+2.2*diamonds)+mantle*shell*3.8;
        let pilot=vec3f(6.4,1.54,.17)*(hot+2.2*diamonds)+vec3f(2.2,.12,.012)*shell;
        let jet=mix(pilot,blue,ion);
        light+=jet*fading*fade*(.034*sq(strength)+sqrt(full))*saturate((hi-lo)*4.)*(.66+.62*fog);
    }
    if t>=6. && fading>0. {
        let iris=exp(-dot(d,d)*267.)+.23*exp(-length(d)*6.2);
        let glint=exp(-72.*abs(d.y)-5.3*abs(d.x));
        light+=reactorHue()*(iris*.75+glint*.57)*occlusion*sq(strength)*fading;
    }
    if t<12.88 {return light;}
    let front=uv-project(vec3f(0,0,-2.252));
    let flash=smoothstep(12.976,13.004,t)*exp(-sq((t-13.044)/.055));
    let ringScreen=vec3f(.219,.72,1.83)*shock.z+vec3f(.051,.239,.495)*shock.w;
    light+=ringScreen*(1.4+1.7*grain3(vec3f(uv*32.,age*11.)));
    light+=flash*vec3f(.528,.814,1.)*(.074+3.84*exp(-5.1*length(front))+15.*exp(-98.*abs(front.y)-2.6*abs(front.x)));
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
