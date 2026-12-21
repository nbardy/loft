// Orbital frame follows the slope of the cheek. The lids share one opening
// so a change in expression never exposes the back of the eyeball.
fn orbitSkin(e:vec3f,skin:f32,gap:f32)->f32 {
    let x=e.x;
    let y=e.y-.048*x;
    let brow=tilt(e-vec3f(.046,.193,-.079),.196);
    var d=unite(skin,egg(brow,vec3f(.478,.226,.221)),.212);
    let bag=tilt(e-vec3f(.018,-.112,-.054),.14);
    d=unite(d,egg(bag,vec3f(.378,.287,.176)),.122);
    let dome=length(e)-.192;
    d=unite(d,dome,.078);
    let upper=y-gap+2.34*x*x+.006*sin(16.*x+.7);
    let lower=-y-.88*gap+1.604*x*x;
    let aperture=-unite(-upper,-lower,.035);
    d=-unite(-d,max(aperture,e.z*(-1.)+.031),.037);
    let cheek=smoothstep(.022,.094,-y)*(1.-smoothstep(.254,.476,abs(x)));
    let trough=length(vec2f(.83*x,y-.021));
    let fan=trough+.026*sin(7.*x)-.184*x+.021*sin(14.*x+6.*y);
    d+=cheek*(rolledPleat(fan-.184,.036,.011)
        +rolledPleat(fan-.285-.139*x,.059,.014)*smoothstep(-.22,.041,x));
    let arch=y+.702*x*x-.149+.014*sin(14.*x);
    d+=rolledPleat(arch,.062,.011)*(1.-smoothstep(.2,.396,abs(x)));
    let corner=x-.194;
    let squint=y-.042-.236*corner+.19*corner*corner;
    d+=rolledPleat(squint,.054,.012)*smoothstep(.085,.224,x)*(1.-smoothstep(.244,.55,x));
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
    let twist=.419+.806*t;
    let u=x*sin(twist)+a*cos(twist);
    let z=-x*cos(twist)+a*sin(twist);
    let crimp=grain3(p*vec3f(9.7,14.61,10.77))-.5;
    let fringe=grain3(p*vec3f(34.,46.,31.))-.5;
    let span=.179+flare*(.147*t+.095*sin(t*3.14159))+.034*t*crimp;
    let hook=smoothstep(.84,1.48,h);
    let q=vec3f(u,h-.602+(.114*sin(6.*u)+.033*crimp)*hook,z-.172*hook-.071*sin(6.3*u)*t);
    let radius=length(vec2f(q.x/span,q.y/.737));
    let depth=.202+.05*sin(3.14*t);
    let wall=q.z-.237*radius*radius+.155+.018*t*crimp;
    let curl=smoothstep(.68,1.,radius);
    let cup=max((radius-1.)*.331,abs(wall)-.052-.024*curl-.017*crimp*t);
    let lip=length(vec2f((radius-.961)*.377,q.z-.067))-.042-.018*hook-.014*crimp-.012*fringe*t;
    let stalk=sweep(p,root-vec3f(0,.16,.105),root+vec3f(.013,.166,.104),depth+.055,.125);
    // The quadratic wall can approach zero again far out to the side.
    // Keep that distant extension out of the bank that supports the neck.
    return max(abs(a)-.85,unite(stalk,unite(cup,lip,.038),.165));
}

// Keep the pressure high only where there is enough skin to turn back.
// Pinching the radius alone left knife edges at the ends of the seam.
// A broad pillow shares the load past the point of the free lip.
fn drape(d:f32,u:f32,radius:f32,extent:f32,load:f32)->f32 {
    if radius<=0. || extent<=0. || d>4.*radius || d< -radius || abs(u)>4.5*radius {return d;}
    let t=saturate(extent);
    let pressure=load*smoothstep(.04,.942,t);
    let cushion=1.-smoothstep(.05,3.16,abs(u/radius-.438));
    let support=d-.391*radius*t*cushion*(.61+.39*pressure);
    let folded=overlapFold(support,u,radius*t,pressure);
    // The broad cushion outlives the lip at the end of a seam. Fade it
    // into the bed before the early return, too.
    return mix(folded,d,smoothstep(2.21*radius,4.*radius,max(d,-4.*d)));
}

// The pair of rolls shares a finite span of loose skin. Let the last
// part of the travel tighten the fold before the two roots coincide.
// The same response carries the material coordinates with the skin.
fn neckDepth(relief:f32)->f32 {
    let full=relief*expressionSettings().z;
    let extra=max(0.,full-1.15);
    return min(full,1.15)+extra/(1.+5.8*extra);
}

// The high bank carries the ear. Its lower end turns into the throat
// where a second roll crowds up under the cheek as the blade advances.
fn neckSkin(p:vec3f,close:f32,gain:f32,d:f32)->f32 {
    if p.x > -.98 || p.x < -4.54 || p.y<1.52 || p.y>6.21 || p.z<.083 {return d;}
    let y=p.y-3.93;
    let drift=grain3(p*vec3f(1.82,2.73,2.34)+5.3)-.5;
    let nub=grain3(p*7.51)-.5;
    let swell=smoothstep(.011,.651,abs(y+.02));
    let turn=.118*y-.175*y*y+.079*sin(2.92*y+.48*p.z)
        +swell*(.038*sin(5.38*y+1.87*drift)+.022*nub);
    let seam=p.x+2.824-turn-.117*close+.059*drift+.019*nub;
    let side=smoothstep(.115,1.04,p.z)*smoothstep(1.66,3.02,p.y)*(1.-smoothstep(4.54,5.89,p.y));
    let roll=(.287+.044*sin(2.25*y+1.59)+.073*drift+.022*nub
        +swell*(.055*drift-.012*sin(4.63*y-.66)))*gain;
    let pressure=.492+.394*close;
    let low=1.-smoothstep(-.329,.866,y);
    let throat=seam+.491+.115*y+.068*sin(4.27*y+.29)+.05*drift-.022*nub
        +swell*(.056*drift+.043*sin(3.724*y+2.57));
    // Let the low cheek bulge first. The rolled edge then sits on a
    // convex bank instead of coming to a point under the jaw.
    let bulge=length(vec2f(1.27*(throat-.061),y+.696-.135*drift));
    let under=d-gain*side*swell*(.065+.107*close)*(1.-smoothstep(.11,.988,bulge));
    var h=drape(under,throat,gain*(.219+.061*drift+swell*(.054*drift+.019*sin(5.54*y))),
        side*low,.522+.336*close);
    h=drape(h,seam,roll,side,pressure);
    let upper=smoothstep(-.704,.43,y)*(1.-smoothstep(.539,1.662,y));
    let fork=seam-.619+.141*y-.046*cos(4.2*y-.34)+.074*drift+.031*nub;
    let shortRoll=drape(d,fork,gain*(.184+.061*drift),side*upper,.282+.272*close);
    // Ease the junction where the smaller roll tucks behind the larger
    // one. Fade the blend with height to avoid inflating the base plane.
    let joinWidth=min(.137,max(.00001,1.38*(d-max(h,shortRoll))));
    h=unite(h,shortRoll,joinWidth);
    // Small gathering on the trailing side dies out in the open neck.
    let dx=p.x+3.42;
    let earLine=length(vec2f(.92*dx,p.y-5.116))+.15*dx+.073*sin(4.*dx);
    return h+gain*side*rolledPleat(earLine-.47,.066,.018)*(1.-smoothstep(4.64,5.08,p.y))
        *(1.-smoothstep(.24,.63,abs(dx)));
}
