// Work in ship coordinates. As the gear retracts, lower the entire
// room around the airframe without moving shadow or material coordinates.
fn hangarFloor() -> f32 {
    return -.88-.405*smoothstep(0.,.48,Lens[10].z);
}

fn box2(xy: vec2f,radius: vec2f,w: f32) -> f32 {
    let d = abs(xy)-radius;
    return 1.-smoothstep(-w,w,max(d.x,d.y));
}
fn repeatAt(x: f32,span: f32) -> f32 {return x-span*floor(x/span+.5);}
fn lightBar(p: vec2f,span: vec2f,w: f32) -> f32 {
    return box2(p,span,w)*min(1.,span.x/w)*min(1.,span.y/w);
}
fn noiseAt(p: vec2f) -> f32 {
    var v: vec3f = fract(p.xyx*vec3f(.1173,.0973,.1099));
    v+=dot(v,v.yzx+33.33);
    return fract((v.x+v.y)*v.z);
}
// Cool scattered light near the service wall. Clip the closest point
// on the ray to the deck to avoid a halo bleeding through the floor.
fn scatter(o: vec3f,d: vec3f,end: f32) -> vec3f {
    let a = o-vec3f(4.7,hangarFloor()+1.23,-.28);
    let t = clamp(-dot(d,a),0.,end);
    let r = (a+t*d)*vec3f(.43,.76,.54);
    let mist = exp(-dot(r,r))*smoothstep(0.,3.7,t);
    return vec3f(.062,.102,.155)*mist;
}
fn bay(point: vec3f,ray: vec3f,spread: f32) -> vec3f {
    // Floor and sidewall meet inside a rough reflection footprint. Give
    // both sides the same seam radiance before ramping to the next light.
    let floorY = hangarFloor();
    let seam = vec3f(.068,.082,.098);
    let wall = mix(vec3f(-9.,floorY,-12.),vec3f(9.,6.88+floorY,12.),step(vec3f(0.),ray));
    let inv = select(vec3f(-1.),vec3f(1.),ray>=vec3f(0.))/max(abs(ray),vec3f(.000001));
    let farPlane = max(vec3f(0.),(wall-point)*inv);
    let t = min(min(farPlane.x,farPlane.z),farPlane.y);
    let p = point+ray*t;
    let w = .012+spread*t;
    // The far field has a broad gradient under the narrow luminaires.
    // This gives differently tilted plates a readable horizon even when
    // neither of them catches a direct specular highlight.
    let horizon = exp(-4.6*ray.y*ray.y);
    var c: vec3f = vec3f(.005,.008,.012);
    if(t==farPlane.y){
        if(ray.y<0.){
            let track = lightBar(vec2f(abs(p.x)-1.94,p.z),vec2f(.047,7.),w);
            let spill = exp(-.68*abs(p.x+1.6)-.32*abs(p.z+.89));
            let gap = vec2f(9.,12.)-abs(p.xz);
            let blend = smoothstep(0.,.02+w/max(.065,-ray.y),min(gap.x,gap.y));
            let bounce = vec3f(.031,.038,.047)*(.78+.5*horizon)+track*vec3f(.049,.058,.064)
                +vec3f(.072,.018,.011)*spill+vec3f(.023,.038,.058)*smoothstep(.4,4.,p.x);
            return mix(seam,bounce,blend);
        }
        // Soft boxes run the length of the inspection pit.
        let x = abs(abs(p.x)-3.7);
        c+=vec3f(.126,.152,.191)*(.58+.43*ray.y);
        c+=vec3f(.31,.39,.49)*lightBar(vec2f(x,p.z),vec2f(2.15,8.),w);
        c+=vec3f(3.06,3.56,4.13)*lightBar(vec2f(x,p.z),vec2f(.71,6.85),w);
        c+=vec3f(1.74,1.63,1.5)*lightBar(vec2f(abs(p.x)-.84,p.z),vec2f(.105,5.2),w);
        return c;
    }
    let h = select(p.x,p.z,t==farPlane.x);
    let deck = p.y-floorY;
    c+=mix(vec3f(.032,.042,.057),vec3f(.093,.121,.158),smoothstep(.04,4.1,deck));
    // Broad side portal and longitudinal service lights. These break
    // the repetitive wall rhythm in reflections on the engine fairing.
    let inset = select(0.,1.,abs(p.x+9.)<.001);
    c+=inset*vec3f(.253,.281,.309)*lightBar(vec2f(h+1.23,deck-2.26),vec2f(5.8,.93),w+.42);
    c+=inset*vec3f(1.28,1.35,1.46)*lightBar(vec2f(h+1.14,deck-2.06),vec2f(6.64,.082),w+.04);
    c+=vec3f(.27,.33,.39)*lightBar(vec2f(h,deck-3.95),vec2f(8.4,.27),w+.14);
    c+=vec3f(.083,.088,.10)*horizon;
    let u = repeatAt(h,3.75);
    let stile = box2(vec2f(u,deck-2.8),vec2f(.23,3.99),w);
    let panel = box2(vec2f(u,deck-2.6),vec2f(1.62,2.),w);
    c+=(.32+.68*panel)*(1.-.72*stile)*vec3f(.036,.049,.073);
    // Clerestory and louvres behind the parked ship.
    let windowLight = select(vec3f(.78,.85,1.),vec3f(.52,.74,1.),ray.x>0.);
    c+=windowLight*(.13*lightBar(vec2f(u,deck-4.5),vec2f(1.52,1.7),w)
                  +1.35*lightBar(vec2f(u,deck-4.92),vec2f(1.32,.12),w));
    c+=windowLight*.24*lightBar(vec2f(u,deck-3.25),vec2f(1.08,.045),w);
    if(t==farPlane.x){
        let side = select(vec3f(1.,.75,.49),vec3f(.37,.65,1.),ray.x>0.);
        let lamp = .17+.83*step(.35,fract(.54+floor((h+1.875)/3.75)*.382));
        c+=side*lamp*1.76*lightBar(vec2f(u-.42,deck-2.62),vec2f(.088,.86),w);
        c+=side*lamp*.71*lightBar(vec2f(u-.15,deck-2.62),vec2f(.036,.86),w);
        c+=side*lamp*.055*exp(-.37*dot(vec2f(u,deck-2.2),vec2f(u,deck-2.2)));
    } else {
        let door = lightBar(vec2f(h,deck-2.2),vec2f(5.6,2.1),w);
        c*=1.-.64*door;
        c+=vec3f(.21,.43,.7)*door*exp(-.58*deck);
        // A broad window behind the drives gives the metal a sky line.
        // Evaluate its angular spread at the same roughness as the bay.
        if(ray.z<0.) {
            let band = deck-.98-.088*h+.009*h*h;
            let limb = lightBar(vec2f(h,band),vec2f(5.56,.085),w);
            let ocean = 1.-smoothstep(-.02-w,.02+w,band);
            c+=door*(vec3f(.078,.18,.39)+vec3f(.31,.49,.74)*ocean+
                     vec3f(.39,.83,1.87)*exp(-abs(band)/(.36+w)));
            c+=vec3f(1.3,2.23,3.24)*limb;
        }
        c+=vec3f(1.4,2.,3.2)*lightBar(vec2f(abs(h)-5.63,deck-2.1),vec2f(.054,2.06),w);
    }
    // Each bay is braced at the top and separated by a dark pier.
    let rib = abs(u+.19-.24*max(0.,deck-1.8));
    let pier = lightBar(vec2f(rib,deck-3.),vec2f(.14,2.76),w);
    let stepLight = lightBar(vec2f(rib-.158,deck-3.58),vec2f(.017,1.39),w);
    c=mix(c,vec3f(.005,.009,.014),.85*pier);
    c+=stepLight*vec3f(.074,.094,.106);
    c*=1.-.5*lightBar(vec2f(0.,deck-1.37),vec2f(4.,.089),w);
    let lampOn = step(.6,fract(floor((h+1.875)/3.75)*.618+.19));
    c+=lampOn*vec3f(.65,.29,.1)*lightBar(vec2f(u+1.23,deck-.75),vec2f(.139,.033),w);
    c+=vec3f(.082,.11,.132)*box2(vec2f(u+.89,deck-1.96),vec2f(.36,.174),w);
    let beam = lightBar(vec2f(u,deck-.38),vec2f(.45,.019),w);
    c+=vec3f(1.04,.083,.026)*beam;
    // Shaded lower service gallery. A single long fascia spans several
    // bays. Gaps between the kick plates give the reflections a scale.
    let face = box2(vec2f(h,deck-.48),vec2f(11.8,.24),w);
    let post = lightBar(vec2f(repeatAt(h,.625),deck-.72),vec2f(.023,.38),w);
    let handrail = lightBar(vec2f(h,deck-1.1),vec2f(11.8,.014),w);
    let pipe = lightBar(vec2f(h,deck-.83),vec2f(11.8,.016),w);
    c*=1.-.52*max(face,max(post,max(handrail,pipe)));
    c+=vec3f(.11,.146,.18)*lightBar(vec2f(h,deck-.71),vec2f(11.8,.008),w);
    c+=vec3f(.44,.3,.172)*lightBar(vec2f(repeatAt(h,.625),deck-.71),vec2f(.067,.014),w);
    c*=1.-.33*lightBar(vec2f(repeatAt(h,.3125),deck-.27),vec2f(.107,.084),w);
    c+=vec3f(.032,.002,.0005)*exp(-5.*abs(deck-.38));
    if(t==farPlane.x && ray.x>0.) {
        let offset = vec2f(h+.61,deck-2.15);
        // A single warm horizontal work lamp gives the wet deck a long
        // reflected highlight. The chrome sees this same patch at grazing.
        let lens = vec2f(offset.x,abs(offset.y)-.088);
        let bars = lightBar(lens,vec2f(.424,.034),w);
        c+=vec3f(8.3,6.45,4.82)*bars;
        c+=vec3f(.19,.148,.117)*exp(-.87*dot(offset,offset));
        let rail = deck-2.84-.17*h;
        c+=vec3f(.086,.121,.166)*lightBar(vec2f(h,rail),vec2f(11.,.041),w);
        c+=vec3f(.035,.058,.086)*lightBar(vec2f(h,rail-.23),vec2f(11.,.12),w);
    }
    return mix(seam,c,smoothstep(0.,w+.02,deck));
}

// Same light-space coordinates as castDepth. A broader aperture than
// the metal pass softens the overhead rig's shadow on the apron.
fn deckShadow(p:vec3f,lift:f32) -> f32 {
    let q = sunFrame*(p+vec3f(0.,.0023,0.));
    let uv = .5+q.xy*vec2f(.5,-.5)/2.72;
    if any(abs(uv-.5)>vec2f(.495)) {return 1.;}
    let size = vec2i(textureDimensions(KeyDepth));
    let z = .5-.125*q.z-.00023;
    var light = 0.;
    var dir = vec2f(1.,0.);
    for(var j=0; j<16; j++){
        let r = sqrt((f32(j)+.5)/16.)*(5.8+6.*lift)/2048.;
        let pixel = clamp(vec2i((uv+dir*r)*vec2f(size)),vec2i(0),size-1);
        light += step(z,textureLoad(KeyDepth,pixel,0));
        dir = mat2x2f(-.73737,.67549,-.67549,-.73737)*dir;
    }
    return light/16.;
}

// The rough deck largely resolves the nacelles, belly and quartz. Use
// their anisotropic silhouettes to occlude reflected lights without
// requiring an additional mirrored draw and a mip pyramid.
fn deckSilhouette(p:vec3f,d:vec3f,center:vec3f,radii:vec3f) -> f32 {
    let v = d/radii;
    let q = (p-center)/radii;
    let t = max(0.,-dot(q,v)/dot(v,v));
    let blur = .08+.13*t;
    return 1.-smoothstep(1.-blur,1.+blur,length(q+t*v));
}

fn deckReflection(p:vec3f,ray:vec3f,fleck:f32) -> vec3f {
    let d = vec3f(ray.x,-ray.y,ray.z);
    let room = bay(p,d,.029+.031*fleck);
    let belly = deckSilhouette(p,d,vec3f(0.,-.06,.22),vec3f(.54,.52,1.81));
    let podA = deckSilhouette(p,d,vec3f(-1.214,-.033,.066),vec3f(.275,.28,.67));
    let podB = deckSilhouette(p,d,vec3f(1.214,-.033,.066),vec3f(.275,.28,.67));
    let bulb = deckSilhouette(p,d,vec3f(0.,0.,-1.72),vec3f(.475,.475,.57));
    let silhouette = max(max(podA,podB),max(belly,bulb));
    let hull = vec3f(.076,.098,.127)+vec3f(.17,.039,.008)*bulb;
    return mix(room,hull,silhouette);
}

fn hangarSky(ray:vec3f,rough:f32) -> vec3f {
    let floorY = hangarFloor();
    let lift = -.88-floorY;
    let ndc = vec2f(dot(ray,rightAxis),dot(ray,upAxis))/(extent*max(.0001,dot(ray,forwardAxis)));
    var rgb: vec3f = vec3f(0.);
    let floorDistance = (floorY-eye.y)/min(ray.y,-.000001);
    let p = eye+ray*floorDistance;
    var reach: f32 = 24.;
    if(ray.y<0. && abs(p.x)<9. && abs(p.z)<12.) {
        reach=floorDistance;
        let dist = length(p.xz);
        var shade: f32 = 1.-.69*exp(-.94*p.x*p.x-.39*p.z*p.z-2.9*lift);
        let foot = abs(vec2f(abs(p.x)-.62,p.z+.48));
        let pad = min(length(max(foot-vec2f(.084,.115),vec2f(0.))),
            length(max(abs(p.xz-vec2f(0.,.97))-vec2f(.084,.115),vec2f(0.))));
        shade*=1.-.92*exp(-pad*24.-lift*30.);
        let key = deckShadow(p,lift);
        shade*=.38+.62*key;
        let joint = abs(fract(p.xz/vec2f(.82,1.27)+.5)-.5);
        // Differentiate the ray-plane intersection analytically. The
        // floor branch is divergent and must not use implicit derivatives.
        let scale = 2.*extent.y*floorDistance*dot(ray,forwardAxis)/dims.y;
        let dx = rightAxis.xz-ray.xz*(rightAxis.y/ray.y);
        let dy = upAxis.xz-ray.xz*(upAxis.y/ray.y);
        let footprint = (abs(dx)+abs(dy))*scale;
        let px = max(footprint/vec2f(.82,1.27),vec2f(.0001));
        let line = (1.-smoothstep(vec2f(0.),.0028+.61*px,joint))*min(vec2f(1.),.005/px);
        var groove: f32 = max(line.x,line.y);
        let rail = abs(abs(p.x)-1.94);
        groove+=.53*box2(vec2f(rail-.083,p.z),vec2f(.012,10.),.006);
        // Recessed service track with staggered drain slots.
        let track = box2(vec2f(rail,p.z),vec2f(.052,9.),.004);
        let slots = lightBar(vec2f(rail,repeatAt(p.z,.085)),vec2f(.038,.011),max(.004,.55*footprint.y));
        groove+=track*(.18+.77*slots);
        let fine = 1.-smoothstep(.5,2.,max(51.*footprint.x,310.*footprint.y));
        let fleck = mix(.5,noiseAt(floor(p.xz*vec2f(51.,310.))),fine);
        let stripe = box2(vec2f(abs(p.x)-2.13,p.z),vec2f(.036,5.9),.007);
        var base: vec3f = mix(vec3f(.019,.024,.031),vec3f(.089,.046,.012),stripe)*(.85+.24*fleck)+vec3f(.06,.075,.081)*track;
        // The apron picks up the light spilling in from the open end.
        // Interrupt its path at the gantry posts. The long patches carry
        // the eye behind the near pod without lighting under the ship.
        let door = smoothstep(-2.8,3.,-p.z+.57*p.x);
        let shaft = exp(-.16*pow(abs(p.x-.51*p.z-.4),2.));
        let penumbra = smoothstep(.084,.32,abs(repeatAt(p.x-.48*p.z,1.94)));
        base+=vec3f(.034,.084,.156)*door*shaft*(.21+.79*penumbra);
        let bounced = deckReflection(p,ray,fleck);
        let sheen = .052+.16*pow(1.+ray.y,4.);
        let deck = (base+bounced*sheen)*shade;
        rgb=mix(deck,vec3f(.045,.064,.093),.48*smoothstep(4.,12.,dist));
        rgb*=1.-.48*saturate(groove);
        let u = repeatAt(p.z+.14,.635);
        let strip = lightBar(vec2f(rail-.097,u),vec2f(.009,.203),max(.002,px.x));
        let rim = lightBar(vec2f(rail-.128,u-.203),vec2f(.019,.017),max(.003,px.x));
        rgb+=strip*vec3f(.062,.146,.298)+rim*vec3f(.72,.34,.082);
        let dock = vec2f(abs(p.x)-1.53,repeatAt(p.z+.2,1.27));
        let guide = lightBar(dock,vec2f(.057,.011),max(.002,px.x));
        rgb+=guide*vec3f(.38,.23,.12)*shade;
    } else {
        rgb = bay(eye,ray,.004+rough*rough)*.172;
        let w = ray.x+.63*ray.z-.13;
        let mist = exp(-w*w*6.)*(.12+.88*saturate(.62-ray.y));
        rgb+=vec3f(.011,.017,.021)*mist;
    }
    rgb+=scatter(eye,ray,reach);
    return rgb*(.81-.21*dot(ndc,ndc));
}
