// Linear reflectance seeds, indexed by the shape fields.
fn siegePigment(id:i32)->vec3f {
    return array<vec3f,13>(
        vec3f(.024,.015,.013),vec3f(.155,.079,.046),vec3f(.074,.053,.046),
        vec3f(.109,.052,.035),vec3f(.106,.195,.165),vec3f(.57,.318,.118),
        vec3f(.264,.075,.035),vec3f(.034,.068,.161),vec3f(.894,.706,.46),
        vec3f(.92,.223,.032),vec3f(.462,.276,.128),vec3f(.331,.222,.166),vec3f(.066,.063,.061))[id];
}

// Local metres throughout. Filter the narrowest bands before they alias.
fn craftBand(fp:f32,hz:f32)->f32 {return 1.-smoothstep(.57,1.43,fp*hz);}
fn combGrain(p:vec3f,t:vec3f,hz:f32,fp:f32)->f32 {
    let fade=craftBand(fp,hz);
    if fade<=0. {return 0.;}
    var f=0.;
    for(var j=-4;j<=4;j++){
        f+=grain3(p*hz+t*(.81*f32(j)))-.5;
    }
    return f*.36*fade;
}

struct CraftFinish {
    color:vec3f,
    rough:f32,
    metal:f32,
    slope:vec3f,
    fiber:vec3f,

}

fn coatFinish(p:vec3f,n:vec3f,flow:vec3f,base:vec3f,coarse:bool,fp:f32,gain:f32)->CraftFinish {
    let warp=vec3f(grain3(p*6.),grain3(p*6.+11.),grain3(p*6.-8.))-.5;
    let t=normalize(flow+.245*warp);
    let s=normalize(cross(n,t)+vec3f(.00001));
    let broad=combGrain(p,t,17.,fp);
    let bundle=combGrain(p+.016*warp,t,select(61.,46.,coarse),fp);
    let fine=combGrain(p+.007*warp,t,select(151.,112.,coarse),fp);
    let fibers=clamp(.21*broad+.76*bundle+1.07*fine,-.73,.98);
    let pale=smoothstep(.19,.71,fibers);
    let color=base*exp2(gain*(1.43*fibers+.35*warp.x))+
        gain*pale*select(vec3f(.029,.025,.022),vec3f(.087,.055,.033),coarse);
    let slope=s*gain*(.29*bundle+.42*fine+.079*broad);
    return CraftFinish(color,clamp(.52-.18*fibers+.1*(1.-craftBand(fp,112.)),.29,.74),0.,slope,t);
}

// An orthonormal frame keeps the long pores parallel to the stock.
// Fade the pore bands separately so the broader grain survives distance.
fn cedarFinish(p:vec3f,n:vec3f,axis:vec3f,fp:f32,gain:f32,bend:f32,lacquer:bool)->CraftFinish {
    let t=normalize(axis);
    let side=normalize(cross(t,select(vec3f(0,1,0),vec3f(1,0,0),abs(t.y)>.87)));
    let across=cross(t,side);
    let local=vec3f(dot(p,side),dot(p,across),dot(p,t));
    let drift=grain3(local*vec3f(5.,5.,1.39))-.5;
    let grain=local+vec3f(.019,-.013,0)*drift;
    let stripe=(grain3(grain*vec3f(27.,21.,1.8))-.5)*craftBand(fp,27.);
    let split=(grain3(grain*vec3f(83.,91.,5.2))-.5)*craftBand(fp,91.);
    let pore=(grain3(grain*vec3f(207.,189.,13.))-.5)*craftBand(fp,207.);
    let end=smoothstep(.65,.95,abs(dot(n,t)));
    let wear=smoothstep(.035,.28,bend);
    let cavity=smoothstep(.015,.24,-bend);
    // Long dark earlywood fissures stay aligned even on the raking faces.
    let checkLine=smoothstep(.11,.39,-stripe-.41*split);
    let fibers=1.19*stripe+1.41*split+.77*pore-.57*checkLine;
    let pigment=select(vec3f(.083,.034,.019),vec3f(.231,.058,.024),lacquer);
    let wood=pigment*exp2(gain*(fibers+.48*drift-.36*end+.48*wear-.57*cavity));
    let slope=(side*split+across*(.46*stripe+pore))*gain*select(.22,.09,lacquer);
    let rough=select(.694,.46,lacquer)-.143*wear+.119*split+.09*end;
    return CraftFinish(wood,rough,0.,slope,t);
}

fn castFinish(p:vec3f,n:vec3f,bright:bool,fp:f32,gain:f32,bend:f32,occlusion:f32)->CraftFinish {
    let crown=smoothstep(.026,.24,bend);
    let pocket=smoothstep(.009,.19,-bend);
    let shelter=saturate(1.43*(1.-occlusion)+.71*pocket);
    let mottled=grain3(8.4*p)-.5;
    let grit=(grain3(57.*p)-.5)*craftBand(fp,57.);
    let pits=(grain3(163.*p)-.5)*craftBand(fp,163.);
    let runoff=grain3(p*vec3f(31.,4.,31.))-.5;
    let oxide=smoothstep(.18,.85,.172+.94*shelter-.58*crown+.31*mottled+.35*grit+.17*runoff);
    let clean=select(vec3f(.249,.112,.044),vec3f(.536,.287,.091),bright);
    let green=select(vec3f(.041,.162,.143),vec3f(.096,.112,.068),bright);
    let film=oxide*select(1.,.65,bright);
    let metal=mix(clean,green,film)*exp2(gain*(.36*mottled+.61*grit+.36*pits+.53*crown-.56*pocket));
    let etch=vec3f(grit,pits,runoff*craftBand(fp,31.))*(.078+.25*oxide)*gain;
    let rough=clamp(.316+.395*film-.122*crown+.121*grit+.068*pits,.204,.867);
    return CraftFinish(metal,rough,.93-.81*film,etch-n*dot(n,etch),vec3f(0));
}

fn craftFinish(p:vec3f,n:vec3f,id:i32,fp:f32,gain:f32,bend:f32)->CraftFinish {
    let m=grain3(5.3*p);
    let grit=(grain3(p*48.)-.5)*craftBand(fp,48.);
    let fine=(grain3(p*136.)-.5)*craftBand(fp,136.);
    let edge=smoothstep(.035,.3,bend);
    let pit=smoothstep(.02,.24,-bend);
    var c=siegePigment(id);
    var rough=.72;
    var metal=0.;
    var relief=.14;
    switch id {
        case 0: {
            rough=.31;
            relief=.07;
        }
        case 12: {
            c*=1.+gain*(.45*grit+.87*edge-.22*pit);
            rough=.54-.21*edge;
            metal=.74;
        }
        case 3: {return cedarFinish(p,n,vec3f(0,1,0),fp,gain,bend,false);}
        case 4,5: {return castFinish(p,n,id==5,fp,gain,bend,1.);}
        case 6,7: {
            let uv=vec2f(p.y+p.z,p.y-p.z+.12*p.x);
            let seam=min(abs(fract(uv.x*5.)-.5),abs(fract(uv.y*5.)-.5));
            let quilt=(1.-smoothstep(.016,.05+fp*4.,seam))*craftBand(fp,18.);
            c*=1.+gain*(.39*grit+.24*fine+.51*edge-.29*quilt);
            rough=.84-.28*edge;
            relief=.29;
        }
        case 8: {
            let rings=sin(141.*p.y+37.*p.z+3.*m)*craftBand(fp,35.);
            c*=vec3f(.91,.85,.73)*(1.+gain*(.094*rings+.28*grit-.31*pit));
            rough=.43+.18*grit;
        }
        case 9: {
            // Iron-rich glaze pools near the foot and pinches to a dark
            // slip beneath the lip. Follow the vessel normal around its sides.
            let slip=smoothstep(.49,.78,abs(n.y)+.15*grit);
            let pool=smoothstep(.38,.79,m+.33*grit+.21*pit);
            c=mix(vec3f(.602,.112,.018),vec3f(.199,.018,.005),pool);
            c=mix(c,vec3f(.084,.026,.018),slip);
            rough=.182+.074*grit+.059*pool+.066*slip;
            relief=.048;
        }
        case 10: {
            c*=1.+gain*.26*sin(162.*p.y+31.*p.x)*craftBand(fp,32.);
            relief=.36;
        }
        case 11: {
            let fold=abs(grain3(p*vec3f(16.,32.,16.)+m)-.51);
            let wrinkle=(1.-smoothstep(.016,.105,fold))*craftBand(fp,36.);
            c*=1.+gain*(.23*(m-.5)+.28*grit+.18*fine-.19*wrinkle);
            relief=.23;
        }
        default: {}
    }
    let slope=vec3f(grit,fine,grain3(p*39.+2.)-.5)*gain*relief;
    return CraftFinish(c*(1.-.27*pit),rough,metal,slope,vec3f(0));
}
