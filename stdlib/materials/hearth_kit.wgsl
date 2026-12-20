fn hearthKit(id:f32,p:vec3f,n:vec3f,h:vec3f,light:vec3f,vis:f32)->vec3f{
    var c=vec3f(.035,.056,.103);
    var gloss=.026;
    switch i32(id) {
        case 7: {c=vec3f(.131,.142,.105);gloss=.21;}
        case 8: {c=vec3f(.413,.249,.111);gloss=.32;}
        case 9: {c=vec3f(.097,.048,.03);gloss=.074;}
        case 10: {
            let wave=sin(126.*p.y+2.*sin(76.*p.z)+sin(79.*p.x));
            c=mix(vec3f(.58,.57,.51),vec3f(.023,.061,.22),smoothstep(.38,.78,wave));
            gloss=.66;
        }
        case 11: {c=vec3f(.61,.421,.233);}
        default: {}
    }
    return c*light+gloss*vis*pow(saturate(dot(n,h)),select(22.,95.,id==10.));
}

// uv is a local patch in metres. relief = convex edge, cavity and surface grain.
fn weatheredKit(id:f32,uv:vec2f,n:vec3f,h:vec3f,light:vec3f,key:vec3f,relief:vec3f,pitch:f32)->vec3f{
    let edge=relief.x;
    let pit=relief.y;
    let fleck=relief.z;
    let nh=saturate(dot(n,h));
    var color=vec3f(.044,.065,.118);
    var ks=.03;
    var exponent=16.;
    switch i32(id){
        case 7,8:{
            let patina=saturate(.24+pit*1.3+fleck*.82-edge);
            let bronze=mix(vec3f(.17,.109,.061),vec3f(.47,.284,.113),select(edge,.71,id==8.));
            color=mix(bronze,vec3f(.046,.133,.115),patina);
            ks=.18+.38*edge-.115*patina;
            exponent=36.+44.*edge;
        }
        case 9:{
            color=mix(vec3f(.079,.035,.019),vec3f(.257,.129,.059),edge*.66);
            ks=.071+.12*edge;
            exponent=27.;
        }
        case 10:{
            let r=length(uv);
            let a=atan2(uv.y,uv.x);
            let tide=sin(14.*a+sin(5.*a)+134.*r);
            let curl=sin(223.*r+2.3*tide+1.7*sin(9.*a-76.*r));
            let border=1.-smoothstep(.001,.003,abs(r-.081));
            let cobalt=max(border,smoothstep(.32,.73,curl)*smoothstep(.1,.5,tide));
            let fault=abs(uv.x-.27*uv.y+.004*sin(175.*uv.y)+.0015*sin(418.*uv.y)+.018);
            let gold=(1.-smoothstep(.00045,.00085+pitch*.42,fault));
            color=mix(mix(vec3f(.6,.593,.527),vec3f(.019,.048,.168),cobalt),vec3f(.83,.421,.074),gold);
            return color*light+key*(.11*pow(nh,31.)+.78*pow(nh,182.));
        }
        case 11:{
            color=vec3f(.55,.38,.219)*(.94+.06*sin(527.*uv.y+2.*sin(9.*uv.x)));
            ks=.09;
        }
        default:{
            color*=1.+.4*edge;
        }
    }
    return color*light*(1.-.39*pit)*(1.+fleck*.45)+key*ks*pow(nh,exponent*(1.+.48*fleck));
}

// Dimensions are metres. Integrated thread coverage replaces the stitch
// pattern once the projected spacing drops below two pixels.
fn saddleStitch(along:f32,seam:f32,pitch:f32)->f32{
    let w=max(.00038,.55*pitch);
    let line=1.-smoothstep(.00046,.00046+w,abs(seam+.004));
    let dash=1.-smoothstep(.0024,.0036,abs(fract(along/.009)-.5)*.009);
    return line*mix(dash,.63,smoothstep(.002,.0045,pitch))*min(1.,.0015/w);
}

// Return splash and settled dust at the supplied height and normal Y.
fn trailDeposits(height:f32,up:f32,patchiness:f32,grit:f32)->vec2f{
    let below=1.-smoothstep(.045,.29+.24*patchiness,height);
    let specks=smoothstep(.42,.79,grit+.34*patchiness);
    let mud=below*(.27+.73*specks)*(.75-.25*up);
    let dust=(1.-smoothstep(.08,.59,height))*smoothstep(-.03,.84,up)*(.26+.74*specks);
    return vec2f(mud,dust);
}

// Shade kit from contact masks rather than object coordinates.
// detail = rubbed ridge, sheltered pit, signed grain, fine surface slope.
fn rubbedHide(detail:vec4f,stitch:f32,nh:f32,light:vec3f,key:vec3f)->vec3f{
    let exposed=detail.x;
    let c=mix(vec3f(.068,.034,.023),vec3f(.275,.153,.077),exposed);
    let hide=c*(1.+.64*detail.z+.28*detail.w)*(1.-.54*detail.y);
    let spec=(.044+.128*exposed)*pow(nh,clamp(36.+26.*detail.z+16.*detail.w,9.,86.));
    return light*mix(hide,vec3f(.41,.266,.132),stitch*.79)+key*spec;
}
fn agedBronze(detail:vec4f,oxide:f32,nh:f32,light:vec3f,key:vec3f)->vec3f{
    let metal=mix(vec3f(.128,.091,.06),vec3f(.398,.266,.133),detail.x);
    let patina=mix(vec3f(.028,.063,.055),vec3f(.087,.214,.166),saturate(.51+detail.z));
    let pigment=mix(metal,patina,oxide)*(1.-.45*detail.y)*(1.+.31*detail.z+.19*detail.w);
    let glint=pow(nh,clamp(46.+detail.w*21.+detail.x*32.,15.,102.));
    return pigment*light+key*mix(vec3f(.31,.242,.164),vec3f(.04,.05,.048),oxide)*glint;
}
fn indigoWool(uv:vec2f,pitch:f32,detail:vec4f,nv:f32,light:vec3f)->vec3f{
    let threads=uv*vec2f(2160.,2460.);
    let twill=sin(threads.x+.6*sin(threads.y))*cos(threads.y+.47*threads.x);
    let filtered=twill*(1.-smoothstep(.00085,.00195,pitch));
    let nap=pow(1.-nv,3.)*(.47+.26*detail.z);
    let color=mix(vec3f(.031,.05,.098),vec3f(.094,.122,.181),detail.x);
    return light*(color*(1.+.36*detail.z+.24*detail.w+.18*filtered)*(1.-.38*detail.y)
           +vec3f(.105,.128,.158)*nap);
}

// Curved brush strokes in a local ceramic patch. Filter each cobalt contour
// independently so distant linework fades into the ground glaze.
fn glazeLine(d:f32,r:f32,pitch:f32)->f32{
    let w=max(.00018,pitch*.68);
    return (1.-smoothstep(max(0.,r-w),r+w,abs(d)))*min(1.,r/w);
}
fn waveCrest(p:vec2f,pitch:f32)->f32{
    let radius=length(p);
    let angle=atan2(p.y,p.x);
    let sweep=radius+.0039*angle;
    let central=glazeLine(sweep-.014,.0032,pitch);
    let hook=glazeLine(sweep-.0385,.00165,pitch)*(1.-smoothstep(.035,.051,radius));
    let bubble=1.-smoothstep(.004,.005+pitch,radius);
    return max(max(central,hook),bubble);
}
fn relicGlaze(uv:vec2f,roundBadge:bool,pitch:f32,light:vec3f,key:vec3f,nh:f32)->vec3f{
    let r=length(uv);
    let angle=atan2(uv.y,uv.x);
    let rim=select(abs(uv.x)+.036,r,roundBadge);
    let frame=max(glazeLine(rim-.081,.0027,pitch),glazeLine(rim-.074,.0012,pitch));
    let scallop=select(uv.y*372.,angle*24.,roundBadge);
    let trim=glazeLine(rim-.087+.003*sin(scallop),.0017,pitch);
    let large=waveCrest(uv-vec2f(.021,-.022),pitch);
    let small=waveCrest(vec2f(-1.,1.)*(uv-vec2f(-.034,.029))*1.38,1.38*pitch);
    let tide=glazeLine(uv.y+.049+.009*sin(78.*uv.x),.0026,pitch);
    let ink=max(max(large,small),tide)*(1.-smoothstep(.068,.073,rim));
    let cobalt=max(ink,max(frame,trim));
    let crack=uv.x+.012-.29*uv.y+.003*sin(144.*uv.y)+.001*sin(405.*uv.y);
    let split=uv.y-.018+.68*uv.x+.003*sin(216.*uv.x);
    let gold=max(glazeLine(crack,.00094,pitch),glazeLine(split,.00076,pitch)*smoothstep(-.005,.001,crack));
    let porcelain=mix(vec3f(.566,.567,.513),vec3f(.016,.041,.138),cobalt);
    return mix(porcelain,vec3f(.75,.388,.081),gold)*light+key*(.08*pow(nh,32.)+.63*pow(nh,168.));
}
