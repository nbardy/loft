// Linear coat pigment. The strand tangent follows gravity across the skin.
fn lionFur(coat:vec3f,id:f32,p:vec3f,n:vec3f,h:vec3f,light:vec3f,vis:f32)->vec3f{
    var c=coat;
    if id==2. {c=vec3f(.076,.034,.021);}
    if id==3. {c=vec3f(.82,.629,.399);}
    let nh=saturate(dot(n,h));
    if id==4. {return .015*light+.14*vis*pow(nh,38.);}
    if id==5. {return vec3f(1.,.39,.027)+vis*pow(nh,76.);}
    let tangent=normalize(vec3f(.12*sin(66.*p.x),-1,.09)+n*n.y);
    let t=dot(tangent,h);
    let lobes=exp(-18.*(t-.19)*(t-.19))+.43*exp(-51.*(t+.21)*(t+.21));
    return c*light+.091*vis*lobes*nh;
}

// Root-to-tip linear pigment pairs. A caller can substitute any two coat colors.
struct Pelt { root:vec3f, tip:vec3f }
const tawny=Pelt(vec3f(.19,.071,.027),vec3f(.68,.407,.186));
const russet=Pelt(vec3f(.12,.025,.01),vec3f(.46,.156,.054));
const charcoal=Pelt(vec3f(.013,.009,.009),vec3f(.089,.075,.064));
const ash=Pelt(vec3f(.073,.062,.057),vec3f(.29,.288,.27));
const silver=Pelt(vec3f(.178,.157,.136),vec3f(.72,.718,.684));
const cream=Pelt(vec3f(.37,.215,.104),vec3f(.84,.714,.535));
const yak_pelt=Pelt(vec3f(.023,.01,.007),vec3f(.127,.068,.044));

// fiber = longitudinal pigment, clump tilt, fine lateral tilt. Angles in radians.
fn groomedFur(coat:Pelt,fiber:vec3f,flow:vec3f,n:vec3f,v:vec3f,l:vec3f,
              key:vec3f,fill:vec3f,back:vec3f)->vec3f{
    let b=normalize(cross(n,flow)+vec3f(.00001,0,0));
    let tangent=cross(b,n);
    let m=normalize(n+b*fiber.z+tangent*fiber.y);
    let t=normalize(tangent-m*dot(m,tangent));
    let h=normalize(l+v);
    let th=dot(t,h);
    let nh=saturate(dot(m,h));
    let shaft=pow(max(0.,1.-pow(abs(th+.14*nh),2.)),32.);
    let scatter=pow(max(0.,1.-pow(abs(th-.26*nh),2.)),9.);
    let pigment=mix(coat.root,coat.tip,saturate(fiber.x));
    let sheen=(.048*shaft+.095*scatter*sqrt(pigment))*nh;
    let wrap=saturate(.12+.88*dot(m,l));
    let fuzz=pow(1.-saturate(dot(m,v)),2.);
    return pigment*(fill+key*wrap)+key*wrap*sheen+back*(.14+.86*fuzz)*(.27+sqrt(pigment));
}
fn amberCornea(uv:vec2f,view:vec3f,l:vec3f,pitch:f32)->vec3f{
    let r=length(uv);
    let w=max(.00055,pitch*.56);
    let iris=smoothstep(.0036-w,.0036+w,r)*(1.-smoothstep(.009-w,.010+w,r));
    let fibers=.86+.14*sin(39.*atan2(uv.y,uv.x)+r*920.);
    let gold=vec3f(.93,.342,.041)*fibers*iris*(.58-.38*clamp(uv.y/.008,-1.,1.));
    // Corneal curvature is independent of the sheared socket and the lid cut.
    let ball=normalize(vec3f(uv,.018));
    // The lower edge of the broad window is visible beneath the upper lid.
    let focus=normalize(vec3f(.58*l.x,.19,l.z)+view);
    let glint=exp(-151.*dot(ball-focus,ball-focus));
    return vec3f(.01,.006,.004)+gold+vec3f(2.3,2.17,1.93)*glint;
}
