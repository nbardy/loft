// A bias-cut cowl. The two shoulders take the load at different heights.
fn cowl(p:vec3f,depth:f32)->f32{
    let x=p.x;
    let lift=smoothstep(.015,.266,abs(x));
    let u=p.y-1.51-.063*lift-.052*x;
    let radius=length(vec2f(x*.698,p.z));
    let crossFold=u-.036-.16*x+.009*sin(17.*x);
    let tuck=u-.077+.083*x+.006*cos(29.*x);
    let bulge=depth*(.94*exp(-pow(abs(crossFold-.009)*53.,2.))
                     +.69*exp(-pow(abs(tuck-.014)*46.,2.)));
    let face=radius-.203+.013*lift+.23*u-bulge;
    let fall=drapeFold(face,crossFold,depth*.34,.019);
    let fold=drapeFold(fall,tuck,depth*.29,.018);
    let top=.107-.028*lift+.011*sin(14.*x);
    // Round the folded selvage and keep the two troughs at unequal depths.
    return -blendD(-fold,-max(.117-radius,max(-u,u-top)),.016);
}

fn stormCloak(p:vec3f,k:vec4f)->f32{
    let drop=saturate((1.635-p.y)/1.23);
    let width=.263+.104*drop+.009*sin(12.*drop)-.021*smoothstep(.63,.94,drop);
    let u=p.x/width;
    let edge=abs(u);
    // A short catenary under the braid turns into a bias fold across the back.
    // Fade its lower edge into a loose fan instead of running every pleat to the hem.
    let valley=drop-.194+.132*u*u-.048*u;
    let swag=cos(41.*valley)*exp(-36.*valley*valley);
    let bias=drop-.42+.31*u+.062*u*u;
    let diagonal=exp(-208.*bias*bias)-.72*exp(-390.*(bias-.071)*(bias-.071));
    let fan=u+.31*sin(3.6*drop+.9*u)-.24*drop+.071*sin(5.*u-6.*drop);
    let ridges=.87*sin(10.*fan+1.3*u)+.41*sin(19.*fan+4.*drop)
        +.24*sin(27.*u-9.*drop+sin(6.*fan));
    let release=smoothstep(.24,.68,drop+.24*u);
    let pleat=k.w*((.34+1.08*release)*ridges
        +(1.22*swag+1.52*diagonal)*(1.-smoothstep(.64,1.,edge)));
    let bow=.241+k.x*.58*drop-.108*u*u+.011*sin(3.14*drop)-.061*(1.-smoothstep(.0,.083,drop));
    let sheet=p.z+bow+pleat;
    let bottom=.50+.66*p.x+.078*sin(13.*p.x+.4)+.072*sin(29.*p.x)+.029*sin(83.*p.x)+.014*sin(181.*p.x);
    let fray=.009*sin(276.*p.x+9.*p.y)+.004*sin(473.*p.x);
    // Leave a split below the tail root, plus two narrow tears on the long side.
    let slit=.897-p.y-4.1*abs(p.x-.026+.063*(p.y-.74)+.007*sin(54.*p.y));
    let tear=.59-p.y-4.*abs(p.x+.194+.17*(p.y-.49));
    let notch=.50-p.y-3.*abs(p.x+.285-.08*sin(p.y*3.));
    let hem=max((bottom+fray-p.y)*.27,max(slit*.19,max(tear,notch)*.24));
    // A diagonal opening follows a valley between two tension folds.
    let rip=abs(p.x+.136-.32*(p.y-.846)+.007*sin(65.*p.y))-.022+.17*abs(p.y-.846);
    let border=max(abs(p.x)-width,max(hem,p.y-1.641+.08*edge));
    let thickness=.009+.004*(1.-smoothstep(.0,.012,abs(border)));
    return max(max(abs(sheet)-thickness,border),-rip);
}
