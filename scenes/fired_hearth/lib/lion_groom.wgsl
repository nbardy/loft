// Pull shading back through the same chin tilt as the skull.
fn groom(p:vec3f,n:vec3f,v:vec3f,l:vec3f,id:f32,pitch:f32,key:vec3f,fill:vec3f,back:vec3f)->vec3f{
    let ctrl=expression();
    let x=abs(p.x);
    let y=p.y-1.793-ctrl.y*p.z;
    let side=sign(p.x);
    let eye=vec2f(x-.052,y-.013-.31*(x-.052));
    if id==5. {
        return amberCornea(vec2f(p.x-side*.052,eye.y+.001),v,l,pitch);
    }
    let muzzle=vec2f(x-.031,y+.078);
    let lip=y+.099+.16*x-.003*cos(73.*x);
    let mask=smoothstep(.125,.186,p.z)*smoothstep(1.58,1.67,p.y);
    let mane=id==2.;
    let longCoat=mane || (x>.094 && p.y>1.62 && y<.07);
    let crown=smoothstep(.093,.15,y);
    // Unbend the lock before sampling elongated clumps. The crown combs back.
    let sweep=.042*sin(15.*(.063-y));
    let comb=vec3f(x-sweep,y,p.z+.019*sin(21.*y+7.*x));
    let face=vec3f(x+.27*y+.009*sin(y*34.+x*29.),y,p.z+.31*x);
    let chart=mix(select(face,comb,longCoat),vec3f(x+.25*p.z,p.z,y),crown);
    let flow=mix(select(vec3f(.36*side,-1,.26),vec3f(.63*side*cos(15.*(.063-y)),-1,.33*cos(21.*y)),longCoat),
        vec3f(.25*side,.23,-1),crown);
    let band=select(1.,.67,longCoat);
    let warp=grain3(chart*vec3f(115,61,100))-.5;
    let uvw=chart+vec3f(.003,0,.002)*warp;
    let clump=grain3(uvw*vec3f(292,47,278)*band)-.5;
    let strands=(grain3(uvw*vec3f(835,115,825)*band)-.5)*(1.-smoothstep(.0012,.004,pitch*band));
    let amount=rigLight().z*select(.68,1.06,longCoat);
    let detail=amount*(clump*.69+strands*1.44);
    let filaments=vec3f(.57+detail-.19*smoothstep(-.12,.11,y),warp*.37*amount,detail*.61);
    var coat=tawny;
    if mane {coat=Pelt(yak_pelt.root*.69,yak_pelt.tip*.86);}
    if id==3. {coat=cream;}
    if !mane && mask>0. {
        let orbit=length(eye*vec2f(.67,1));
        let tear=length(vec2f(x-.027+.32*(y-.004),y+.009)*vec2f(1,.43));
        let liner=.72*exp(-orbit*orbit*2400.)+.46*exp(-tear*tear*5500.);
        let bib=(1.-smoothstep(.022,.056,length(muzzle)+.012*warp))*(1.-smoothstep(-.08,-.05,y));
        let underEye=.44*exp(-pow(abs(orbit-.024)*125.,2.))*(1.-smoothstep(-.012,.003,eye.y));
        let pale=max(bib*.78,underEye)*mask;
        let sockets=1.-saturate(liner)*mask;
        coat=Pelt(mix(coat.root,cream.root,pale)*sockets,mix(coat.tip,cream.tip,pale)*sockets);
        let follicles=fract(vec2f(x*92.+.32*floor(y*120.),y*120.+x*29.)+warp*.24)-.5;
        let spots=1.-.68*bib*(1.-smoothstep(.07,.23,length(follicles)))*smoothstep(.01,.026,x);
        coat.tip*=spots;
        coat.root*=spots;
    }
    if id==4. {
        if abs(lip)<.01 && mask>.5 {
            let fade=.27+.66*smoothstep(.016,.056,x)+smoothstep(.001,.0045,abs(lip));
            return mix(vec3f(.066,.031,.024),coat.tip*.87,saturate(fade))*(fill+key*saturate(dot(n,l)));
        }
        let nh=saturate(dot(n,normalize(l+v)));
        return vec3f(.035,.021,.018)*(fill+key*saturate(dot(n,l)))*(.92+detail*.4)+key*.18*pow(nh,52.);
    }
    return finishGroom(coat,filaments,flow,uvw,pitch,n,v,l,key,fill,back);
}
