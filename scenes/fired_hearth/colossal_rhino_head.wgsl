// Orbital frame follows the slope of the cheek. The lids share one opening
// so a change in expression never exposes the back of the eyeball.
fn orbitSkin(e:vec3f,skin:f32,gap:f32)->f32 {
    let x=e.x;
    let y=e.y-.109*x;
    let brow=tilt(e-vec3f(.068,.209,-.067),.235);
    var d=unite(skin,egg(brow,vec3f(.497,.232,.211)),.169);
    let bag=tilt(e-vec3f(.018,-.112,-.054),.14);
    d=unite(d,egg(bag,vec3f(.382,.29,.178)),.098);
    let dome=length(e)-.192;
    d=unite(d,dome,.078);
    let upper=y-gap+2.79*x*x+.011*sin(18.*x);
    let lower=-y-.82*gap+1.85*x*x;
    let aperture=-unite(-upper,-lower,.035);
    d=-unite(-d,max(aperture,e.z*(-1.)+.031),.037);
    let cheek=smoothstep(.022,.094,-y)*(1.-smoothstep(.254,.476,abs(x)));
    let trough=length(vec2f(.83*x,y-.021));
    let fan=trough+.026*sin(7.*x)-.152*x+.014*sin(14.*x+6.*y);
    d+=cheek*(rolledPleat(fan-.181,.023,.012)
        +rolledPleat(fan-.249+.089*x,.028,.016)
        +rolledPleat(fan-.339-.072*x,.046,.018));
    let arch=y+.66*x*x-.166+.018*sin(14.*x);
    d+=rolledPleat(arch,.046,.014)*(1.-smoothstep(.2,.396,abs(x)));
    let corner=x-.194;
    let squint=y-.042-.38*corner+.15*corner*corner;
    d+=rolledPleat(squint,.034,.017)*smoothstep(.085,.224,x)*(1.-smoothstep(.244,.55,x));
    return d;
}

// A flared cup leaning outwards. The opening twists towards the viewer
// as the stalk expands. Keep the base solid where it enters the temple.
fn pinna(p:vec3f,flare:f32)->f32 {
    let root=vec3f(-3.435,4.945,1.007);
    let v=p-root;
    let h=.82*v.y+.57236*v.z;
    let a=.82*v.z-.57236*v.y;
    let t=smoothstep(.08,1.36,h);
    let x=v.x-.27*t+.086*sin(3.47*h);
    let twist=.39+.666*t;
    let u=x*sin(twist)+a*cos(twist);
    let z=-x*cos(twist)+a*sin(twist);
    let span=.195+flare*(.235*t+.105*sin(t*3.14159));
    let hook=smoothstep(.84,1.48,h);
    let q=vec3f(u,h-.65+.095*sin(6.*u)*hook,z-.213*hook-.059*sin(5.*u)*t);
    let radius=length(vec2f(q.x/span,q.y/.804));
    let depth=.202+.05*sin(3.14*t);
    let wall=q.z-.254*radius*radius+.168;
    let curl=smoothstep(.68,1.,radius);
    let cup=max((radius-1.)*.331,abs(wall)-.052-.025*curl);
    let lip=length(vec2f((radius-.961)*.377,q.z-.067))-.046-.026*hook;
    let stalk=sweep(p,root-vec3f(0,.16,.105),root+vec3f(.013,.166,.104),depth+.055,.125);
    return unite(stalk,unite(cup,lip,.038),.165);
}

fn neckSkin(p:vec3f,phase:f32)->f32 {
    let y=p.y-4.;
    let side=smoothstep(.81,1.29,p.z)*smoothstep(2.38,3.26,p.y)*(1.-smoothstep(5.13,6.18,p.y));
    let seam=p.x+2.694-.29*y-.174*y*y+.082*sin(2.62*y+.3);
    let squeeze=expressionSettings().z*(1.+.29*phase);
    let crest=rolledPleat(seam,.118,.102);
    let trail=rolledPleat(seam-.162+.039*sin(6.*y),.053,.028)
        *(1.-smoothstep(.38,1.32,abs(y-.23)));
    let rear=rolledPleat(seam-.357-.166*y+.091*sin(3.6*y),.092,.062)
        *smoothstep(-.83,.44,y);
    let front=rolledPleat(seam+.304-.094*y+.052*cos(3.7*y),.072,.068)
        *(1.-smoothstep(.22,1.33,y));
    let fork=rolledPleat(seam+.57-.193*y*y+.072*sin(4.*y),.065,.038)
        *(1.-smoothstep(.4,1.31,abs(y)));
    let dx=p.x+3.42;
    let earLine=length(vec2f(.92*dx,p.y-5.116))+.15*dx+.073*sin(4.*dx);
    let root=(rolledPleat(earLine-.471,.045,.019)+rolledPleat(earLine-.593+.107*dx,.056,.013))
        *(1.-smoothstep(4.64,5.08,p.y))*(1.-smoothstep(.24,.63,abs(dx)));
    return side*(squeeze*(crest+front+rear+fork+trail)+root);
}
