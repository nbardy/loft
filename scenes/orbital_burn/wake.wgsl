// The pressure front stays in the coasting frame. Evaluate the thin
// refractive lip and its trailing sheet in the ignition plane. A unit
// direction rather than a polar angle keeps the field continuous at ±π.
fn waveGeometry(rd:vec3f)->vec4f {
    let age=burn.x-13.;
    if age<=0. || age>=1.24 || rd.z<.001 {return vec4f(0.);}
    let dist=(-2.252-cam.eye.z)/rd.z;
    let xy=cam.eye.xy+dist*rd.xy;
    let r=length(xy);
    let expansion=age*(9.4+2.14*age);
    let w=.023+.104*age;
    if r<expansion*.61-9.*w || r>expansion*1.07+8.*w {return vec4f(0.);}
    let n=xy/max(.001,r);
    let cloud=2.*grain3(vec3f(n*4.,age*1.7))-1.;
    let fold=2.*grain3(vec3f(n*12.+vec2f(cloud),age*3.))-1.;
    let grit=2.*grain3(vec3f(n*49.,fold+4.*age))-1.;
    let d=(r-expansion*(1.+.027*cloud+.011*fold+.003*grit))/w;
    let impulse=smoothstep(0.,.064,age)*(1.-smoothstep(.68,1.24,age))*exp(-1.89*age);
    let arc=impulse*max(.08,.68+.29*n.y+.28*cloud+.24*fold+.11*grit);
    let edge=exp(-1.62*d*d);
    let haze=exp(-.041*sq(d+1.4));
    let slip=grain3(vec3f(n*22.+vec2f(.74,-.27)*d,fold-8.*age));
    let eddy=exp(-.032*sq(d+5.+3.*fold))*(.1+.9*slip);
    let plasma=arc*(.84*edge+.32*haze+.57*eddy);
    let veil=arc*(.87*exp(-.31*sq(d-.93))+.29*haze+.15*eddy);
    return vec4f(n*(.0064*impulse*d*exp(-.32*d*d)),plasma,veil);
}

fn wake(uv:vec2f,rd:vec3f,depth:f32,shock:vec4f)->vec3f {
    let t=burn.x;
    var bypass=vec3f(0.);
    if t>8.2 && t<12.65 {bypass=orbitBypass(rd,depth,t);}
    if t<8.93 || t>14.81 {return bypass;}
    let age=t-13.;
    let nozzle=cam.position+vec3f(0,0,-2.252);
    let tail=project(nozzle);
    let d=uv-tail;
    let occlusion=smoothstep(-.035,.035,depth+.29-distance(cam.eye,nozzle));
    let fading=1.-smoothstep(.72,1.57,age);
    let fire=smoothstep(.14,1.,burn.w);
    let power=sqrt(burn.w)*fading;
    let reach=.025+.142*burn.z+1.38*(1.-fire)*sq(saturate(burn.w/.14))+4.08*fire+cam.position.z;
    // Clip a finite plume to the nearest solid, including any arm in
    // front of the glass. Keep a round cap on the near end of the gas.
    let rayZ=select(min(rd.z,-.0001),max(rd.z,.0001),rd.z>0.);
    let tip=(nozzle.z-cam.eye.z+.18)/rayZ;
    let end=tip-(reach+.18)/rayZ;
    let lo=max(0.,min(tip,end));
    let hi=min(depth,max(tip,end));
    var light=vec3f(0.);
    if hi>lo && power>.001 {
        let h=clamp(-dot(cam.eye.xy,rd.xy)/max(.0001,dot(rd.xy,rd.xy)),lo,hi);
        let p=cam.eye+rd*h;
        let z=max(0.,nozzle.z-p.z);
        let spread=1.-exp(-z*2.35);
        let tube=.049+.048*burn.z+spread*(.046+.302*fire)+min(.158,.021*z);
        let xy=p.xy/tube;
        let cap=max(0.,p.z-nozzle.z)/tube;
        let rr=dot(xy,xy)+sq(cap);
        if rr<9. {
            let stream=z-cam.position.z-3.45*age;
            let swirl=2.*grain3(vec3f(3.4*xy,2.6*stream))-1.;
            let roll=2.*grain3(vec3f(8.*xy+vec2f(1.3*swirl),5.2*stream+swirl))-1.;
            let fine=saturate(tube/(10.*pixelAngle()*h+.0001));
            let grain=(2.*grain3(vec3f(20.*xy,13.*stream+roll))-1.)*fine;
            let billow=.61*swirl+.32*roll+.19*grain;
            let cell=cos(16.2*log(1.+1.73*z)-5.3*age)*exp(-.35*z);
            let q=xy+spread*vec2f(.152*billow,.045*sin(2.*stream+3.*age));
            let radial=sqrt(dot(q,q)+sq(cap))/(.89+.12*cell+.19*spread*billow);
            let cells=sq(sq(.5-.5*cell));
            let life=power*(1.-smoothstep(.13,1.,z/reach))*(1.-smoothstep(5.8,9.,rr))*saturate((hi-lo)*7.);
            let knot=exp(-radial*radial*(9.8-4.6*cells))*(1.+.81*cells);
            let edge=exp(-38.*sq(radial-.71-.098*roll));
            let body=exp(-2.31*radial*radial);
            let thread=(2.*grain3(vec3f(24.*q+vec2f(2.4*swirl+roll),3.3*stream))-1.)*fine;
            let hot=knot*(.86+.39*billow+.21*thread)*(.86+1.34*fire);
            let flame=body*(1.2+.74*billow+.39*thread)+edge*(.42+.31*roll+.12*grain);
            let ion=fire*exp(-19.*sq(radial-.94))*max(0.,.19+.16*swirl+.11*thread);
            let core=vec3f(6.9,.92+2.57*fire,.12+1.69*fire)*hot;
            light+=life*(core+vec3f(1.94,.247,.021)*flame+vec3f(.24,.36,1.)*ion+vec3f(.19,.027,.003)*exp(-.63*rr));
        }
    }
    let iris=exp(-dot(d,d)*267.)+.23*exp(-length(d)*6.2);
    light+=reactorHue()*iris*.37*occlusion*sq(burn.z)*fading;
    if t<12.88 {return light+bypass;}
    let front=uv-project(vec3f(0,0,-2.252));
    let flash=smoothstep(-.028,.013,age)*exp(-sq((age-.047)/.069));
    light+=vec3f(1.76,.59,.09)*shock.z+vec3f(.18,.35,1.06)*shock.w;
    light+=flash*(vec3f(1.21,.58,.13)*exp(-5.1*length(front))+vec3f(3.42,2.46,1.19)*exp(-39.*dot(front,front)));
    let farPoint=project(vec3f(0,0,10000.));
    let strand=uv-farPoint;
    let r=length(strand);
    // Close the spoke pattern on an integral count at the polar seam.
    let spoke=(atan2(strand.y,strand.x)*.159154943+.5)*844.;
    let id=u32(floor(spoke))%844u;
    let bend=abs(fract(spoke)-.5);
    // Integrate the streak across the angular pixel footprint. Fade
    // unresolved spokes near the vanishing point rather than aliasing.
    let footprint=134.33*pixelAngle()/max(.08,r);
    let width=sqrt(.004+.17*sq(footprint));
    let thin=(.069/width)*exp(-sq(bend/width))*(1.-smoothstep(.75,1.8,footprint));
    let band=exp(-sq((r-.136-1.22*rnd(id)-age*(.68+1.9*rnd(id+1u))+.94)/.192));
    let lines=thin*band*pow(rnd(id+81u),5.)*smoothstep(.12,.47,age)*(1.-smoothstep(.66,1.31,age));
    light+=vec3f(.245,.35,.86)*lines;
    let glint=uv-mix(tail,farPoint,smoothstep(1.3,1.59,age));
    let wink=exp(-sq((age-1.331)/.163));
    light+=vec3f(1.,.69,.29)*wink*(6.*exp(-5100.*dot(glint,glint))+2.*exp(-390.*abs(glint.y)-9.*abs(glint.x)));
    return light;
}
