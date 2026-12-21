// Inserts study fork of ../../orbital_burn/surface.wgsl. Changes: signShot(),
// signDark() and signRelight() for the name plate shot, bridgeLight() for the cockpit set.
// The flight pose and extra collar metal share a two-bounce bake.
// Direct lights and surface gradients are evaluated per fragment.
fn sat(x: f32) -> f32 {return clamp(x,0.,1.);}

// Match the linear depth-compare sampler, including clamp-to-edge.
// Keep offsets in light space until the final texture lookup (Y down).
fn shadowTap(depthMap: texture_depth_2d,uv: vec2f,z: f32) -> f32 {
    let dims = vec2i(textureDimensions(depthMap));
    let s = vec2f(uv.x,1.-uv.y)*vec2f(dims)-.5;
    let lo = clamp(vec2i(floor(s)),vec2i(0),dims-1);
    let hi = clamp(vec2i(floor(s))+1,vec2i(0),dims-1);
    let f = fract(s);
    let a = step(z,textureLoad(depthMap,lo,0));
    let b = step(z,textureLoad(depthMap,vec2i(hi.x,lo.y),0));
    let c = step(z,textureLoad(depthMap,vec2i(lo.x,hi.y),0));
    let d = step(z,textureLoad(depthMap,hi,0));
    return mix(mix(a,b,f.x),mix(c,d,f.x),f.y);
}
fn shadowPCF(depthMap: texture_depth_2d,q: vec3f,scale: f32) -> f32 {
    var sum: f32 = 0.;
    var dir: vec2f = vec2f(1.,0.);
    for (var i = 0; i<12; i++){
        let r = sqrt((f32(i)+.5)/12.);
        sum+=shadowTap(depthMap,q.xy+dir*r*.00118,q.z-.00015*scale);
        dir=mat2x2f(-.73737,.67549,-.67549,-.73737)*dir;
    }
    return sum/12.;
}

fn visibility(P: vec3f,n: vec3f) -> f32 {
    // Bias along the geometric normal. Only the transition band samples
    // both maps. A cropped shadow may never unshadow the far background.
    let p = sunFrame*P;
    let offset = .0022*(sunFrame*n);
    let k = shadowWindow.z;
    var fade: f32 = 1.;
    var fine = 0.;
    if(k>0.){
        let local = p+k*offset;
        let uv = (local.xy-shadowWindow.xy)/(.5*5.44*k);
        let bound = max(abs(uv.x),abs(uv.y));
        if(bound<.991){
            fine=shadowPCF(FineDepth,vec3f(.5*uv,-.125*local.z)+.5,k);
            if(bound<=.83) { return fine; }
            fade=smoothstep(.83,.991,bound);
        }
    }
    let q = (p+offset)*vec3f(.5/2.72,.5/2.72,-.125)+.5;
    return mix(fine,shadowPCF(KeyDepth,q,1.),fade);
}

// Measure short-range occlusion in scene units, accounting for perspective.
// The bake supplies the broad transfer that a screen-space pass cannot see.
fn contact(P: vec3f,pixel: vec2f,normal: vec3f) -> f32 {
    let dims = vec2f(textureDimensions(SceneDepth));
    let pitch = 2.*extent/dims;
    let q = P-eye;
    let depth = dot(q,forwardAxis);
    let ray = q/depth;
    var dir: vec2f = vec2f(.966,.259);
    var cover: f32 = 0.;
    for (var i = 0; i<16; i++){
        let scale = clamp(340.*pitch.y*depth,.10,1.);
        let radius = select(.042*sqrt(scale),.012*scale,i%2==0);
        let offset = round(dir*radius/(pitch*depth));
        let at = floor(pixel)+.5+offset*vec2f(1.,-1.);
        let z = textureLoad(SceneDepth,vec2i(clamp(at,vec2f(.5),dims-.5)),0);
        let other = depthAB.y/(depthAB.x-z);
        let shift = offset*pitch*other;
        let delta = ray*(other-depth)+rightAxis*shift.x+upAxis*shift.y;
        let d = dot(delta,delta);
        let w = 1.-smoothstep(radius*radius,9.*radius*radius,d);
        let projected = (dot(delta,normal)-.00065*scale)*inverseSqrt(d+.000001*scale*scale);
        cover+=w*max(0.,projected-.07);
        dir=mat2x2f(.83147,.55557,-.55557,.83147)*dir;
    }
    return 1.-min(.76,cover*.139);
}

// The overhead rig and the service wall are already visible in bay().
// Add only broad residual lobes so narrow bevels retain the strip shapes.
// The same object-space field is shared by both lens offsets and both
// lighting rigs. Cross-fade the *results* at clip boundaries. A sample
// that leaves the volume has no coverage and sees the far illumination.
struct Nearby { reflection:vec4f, diffuse:vec4f }
fn inspectionLight(a:Alloy,p:vec3f,v:vec3f,gn:vec3f)->vec3f {
    // Only the reflector sees the bead. The opaque socket and rim cut
    // off its direct light outside the bore. Dimensions match airframe.js.
    if p.z>2.312 && bus>0. {
        let delta=vec3f(sign(p.x)*.044,.216,2.32)-p;
        if dot(delta.xy,delta.xy)<=.0141*.0141 {
            return metalSphere(a,v,delta,.0026,workRadiance(vec3f(238.,244.,255.)/255.));
        }
    }
    let cowl=abs(abs(p.x)-1.338)<.25 && abs(p.z-.189)<.25 && p.y>.04;
    if bus<=0. || (!cowl && (p.z<-.53 || p.z>2.03 || (p.z>.01 && p.z<.96) || abs(p.x)>.55 || p.y<.11)) {
        return vec3f(0.);
    }
    // The visible interval already accounts for the neighbouring parts.
    // Ambient occlusion here would shadow the same obstruction twice.
    let source=workLight(p,gn);
    if source.energy.r<=0. {return vec3f(0.);}
    return metalRectangle(a,v,source.offset,source.u,source.v,source.energy);
}
fn nearby(p:vec3f,v:vec3f,n:vec3f,a:Alloy)->Nearby {
    var result:Nearby;
    if localMask()==3u {return result;}
    let direction=reflect(-v,a.normal);
    let across=dot(cross(a.normal,a.tangent),v);
    let ratio=1.+a.aniso;
    let spread=a.rough*a.rough*mix(1./ratio,ratio,across*across);
    let tangent=raTangent(n,vec3f(0.,0.,1.));
    var rest=1.;
    for(var j=0u;j<3u;j++){
        let grid=2u-j;
        let blend=fieldWeight(grid);
        if blend<=0. {continue;}
        let cell=fieldPoint(p,grid);
        let border=min(cell,vec3f(RG_SIZE)-cell);
        let weight=rest*blend*smoothstep(7.,24.,min(border.x,min(border.y,border.z)));
        if weight<.001 {continue;}
        let outer=max(grid,1u)-1u;
        let probe=RgProbe(grid,cell,fieldPoint(p,outer),fieldPitch(outer)/fieldPitch(grid));
        if (localMask()&1u)==0u && channel!=6 {
            result.reflection+=weight*rgGlossy(probe,n,direction,spread);
        }
        if (localMask()&2u)==0u && channel!=5 {
            result.diffuse+=weight*rgDiffuse(probe,n,tangent);
        }
        rest-=weight;
        if rest<.001 {break;}
    }
    return result;
}

fn parkedHull(i:Varying,a:Alloy,v:vec3f,gn:vec3f,baked:vec4f,glow:f32,
              key:f32,cabin:f32,pixel:f32,code:f32,kind:f32,glazing:bool,local:Nearby) -> vec4f {
    let p = i.P;
    let n = a.normal;
    let pane = kind==1. || code==146.;
    let grazing = pow(1.-sat(dot(n,v)),5.);
    let f0 = select(mix(vec3f(.042),a.base,a.metal),vec3f(.053,.071,.087),glazing);
    let fresnel = mix(f0,vec3f(1.),grazing);
    let ratio = 1.+a.aniso;
    let tilt = dot(v,cross(n,a.tangent));
    let spread = .009+1.04*a.rough*a.rough*mix(ratio,1./ratio,tilt*tilt);
    let reflected = bay(p,reflect(-v,n),spread)*fresnel;
    if code==148. {
        return vec4f(reflected+(1.-fresnel)*bus*instrument(i.chart,pixel,p.x>0.),1.);
    }
    let ao = a.occlusion;
    let edge = normalize(vec3f(.39,.56,-.84));
    let low = normalize(vec3f(-1.,-.28,-.62));
    let work = normalize(vec3f(9.,hangarFloor()+2.15,-.61)-p);
    let hatch = normalize(vec3f(-.92,1.32,-10.)-p);
    let white = vec3f(.86,.931,1.)*key;
    let rim = vec3f(.25,.38,.67)*ao;
    let red = vec3f(.23,.056,.029)*ao*exp(-.94*(p.z+1.05)*(p.z+1.05));
    let sky = mix(vec3f(.042,.039,.036),vec3f(.105,.133,.171),n.y*.5+.5);
    let fill = vec3f(.176,.185,.20)*sat(dot(n,normalize(vec3f(-.73,.44,.567))));
    let ambient = (sky+fill)*ao+.32*baked.yzw+vec3f(1.,.19,.035)*glow*.26;
    let diffuse = ambient+.89*sat(dot(n,sunDir))*white+.87*sat(dot(n,edge))*rim
        +.81*sat(dot(n,low))*red+sat(dot(n,work))*ao*vec3f(.065,.053,.034)
        +.21*sat(dot(n,hatch))*ao*vec3f(.19,.34,.61);
    let fillLight=local.diffuse.rgb-.75*local.diffuse.a*ambient;
    var rgb = a.base*(1.-a.metal)*(diffuse+fillLight)
        +reflected*(.062+.938*ao)*(1.-local.reflection.a)+fresnel*local.reflection.rgb;
    rgb += metalLight(a,v,sunDir,.34*white,.27);
    rgb += metalLight(a,v,edge,.41*rim,.24);
    rgb += metalLight(a,v,low,.60*red,.38);
    rgb += metalLight(a,v,work,ao*vec3f(.24,.21,.18),.238);
    rgb += metalLight(a,v,hatch,ao*vec3f(.19,.34,.61),.196);
    if !pane && kind==0. {rgb+=inspectionLight(a,p,v,gn);}
    if cabin>0. && !pane {
        rgb=mix(rgb,.16*rgb+bus*cabinLights(a,v,p),cabin);
    }
    if kind==3. {rgb+=2.4*a.base;}
    if kind==2. {rgb+=bankedBurner(p);}
    if kind==1. {
        // Banked embers behind the parked drive's coating, phase locked
        // across the cylindrical seam and displaced by the view direction.
        let uv = vec2f(atan2(p.y,p.x)*.159154943+.5,p.z)*vec2f(96.,48.);
        let q = uv+vec2f(.45*floor(uv.y)+.49*v.x,0.);
        let cell = floor(q);
        let seed = noiseAt(vec2f(cell.x-96.*floor(cell.x/96.),cell.y));
        let d = fract(q)-.5+vec2f(.36,-.23)*(seed-.5);
        let fleck = pow(seed,7.)*exp(-dot(d,d)*34.);
        rgb+=exp(-5.6*abs(p.z+1.8))*(vec3f(.121,.013,.003)+vec3f(2.41,.34,.012)*fleck);
    }
    if code==146. {rgb+=vec3f(.001,.011,.023);}
    if code==155. {
        let width = pixel*7.;
        let trace = 1.-smoothstep(.036,.097+width,abs(fract(i.chart.y*7.+.5)-.5));
        rgb+=vec3f(.032,.036,.036)*mix(trace,.117,smoothstep(.077,.231,width));
    }
    if !pane && kind==0. {rgb*=contact(p,i.clip.xy,gn);}
    let alpha = select(1.,clamp(.27+.65*grazing+dot(rgb,vec3f(.33)),.24,.98),pane);
    return vec4f(.89*rgb*alpha,alpha);
}

// Inserts: the sign shot (Lens[11].x bit 1) darkens everything but the name
// lamp by Lens[11].y. Other shots never enter these branches, so their
// pixels stay those of the original expressions.
fn signShot()->bool {return (u32(Lens[11].x)&1u)!=0u;}
fn signDark(c:vec3f)->vec3f {return select(c,c*Lens[11].y,signShot());}
// The name lamp as a spotlight: the original three discs under the shade,
// narrowed by a cone about the lamp's axis (exponent Lens[11].z), at the
// strike curve's power and colour (Lens[12].xyz).
fn signLamp(a:Alloy,v:vec3f,P:vec3f,ao:f32,reach:vec2f)->vec3f {
    var sum=vec3f(0.);
    let badge = vec3f(abs(P.x)-.358,P.y-.2065,P.z-1.049);
    if(abs(badge.z)<.208 && abs(badge.x)<.074 && abs(badge.y)<.229){
        let cutoff = (1.-smoothstep(reach.x,reach.y,length(badge)))*smoothstep(.298,.33,abs(P.x));
        for (var index = -1; index<=1; index++){
            let dz = .026*f32(index);
            let lamp = vec3f(sign(P.x)*(.358-.097*dz),.2065+.24*dz,1.049+dz);
            sum+=bus*cutoff*ao*cabinDisc(a,v,lamp-P,.009,
                normalize(vec3f(-.25*sign(P.x),-1.,.19)),vec3f(45.,23.,8.4));
        }
    }
    return sum;
}
// Two zones: the core (the original discs under a cos^Lens[11].z cone) and a
// skirt (the same discs to a wider cutoff under a cos^Lens[11].w cone, at
// Lens[17].w of the core) that reaches both ends of the word.
fn signRelight(plate:vec3f,a:Alloy,v:vec3f,P:vec3f,ao:f32)->vec3f {
    let lamp=signLamp(a,v,P,ao,vec2f(.146,.204));
    let axis=normalize(vec3f(-.25*sign(P.x),-1.,.19));
    let ray=normalize(P-vec3f(sign(P.x)*.358,.2065,1.049));
    let along=max(dot(ray,axis),1.e-6);
    let cone=select(pow(along,Lens[11].z),1.,Lens[11].z==0.);
    var lit=cone*lamp;
    if Lens[17].w>0. {
        lit+=Lens[17].w*pow(along,Lens[11].w)*signLamp(a,v,P,ao,vec2f(.15,.30));
    }
    return Lens[11].y*(plate-lamp)+Lens[12].xyz*lit;
}

// Aperture seen from the receiving point along the orbital key. Project
// back onto the raked glass, including the projected widths of the mullions.
fn watchWindow(p:vec3f,l:vec3f)->f32 {
    // Both glass planes meet above the well. Solve on the side the ray
    // exits, including for points lit across the aisle under the spine.
    let rise=2.268-p.z-.9*(p.y-.383);
    let slope=l.z+.9*l.y;
    let side=sign(p.x+rise*l.x/slope);
    let t=max(0.,(rise-.45*side*p.x)/(slope+.45*side*l.x));
    let hit=p.xy+t*l.xy;
    let x=abs(hit.x);
    let edge=.003+.115*t;
    let sill=.396-.113*x;
    let jamb=.266+.61*(hit.y-.353);
    let gap=min(min(hit.y-sill,.590-.085*x-hit.y),min(jamb-x,x-.037));
    return smoothstep(-edge,edge,gap);
}

// Project a ray through the cap plane in the desk's inclined coordinates.
// The enlarged penumbra is the image of the opal lens on the deck below.
fn switchShadow(p:vec3f,bulb:vec3f,side:f32)->f32 {
    let deck=vec3f(.085*side,-1.,.27);
    let h=dot(vec3f(.094*side,.361,1.94)-p,deck);
    if h< -.002 || h>.008 || p.z<1.915 || p.z>1.982 {return 1.;}
    let t=(.009-h)/max(.01,-dot(bulb,deck));
    let q=(vec2f(side*p.x,p.z)+t*vec2f(side*bulb.x,bulb.z)-vec2f(.115,1.934)) * 1000.;
    let ij=clamp(round(q/vec2f(11.,14.)),vec2f(0.),vec2f(6.,2.));
    let dz=select(3.,-3.,(i32(ij.x+3.*ij.y+side)%4)==0);
    let d=length(q-ij*vec2f(11.,14.)-vec2f(0.,dz));
    let blur=.4+8.*t;
    return .18+.82*smoothstep(1.65-blur,1.65+blur,d);
}

// Distances to the folded channel in nose() and stanchion(). A vertical
// conduit shadows its seat, the three cleats shadow the conduit, and the
// corrugation creases stay dark even at subpixel projected widths.
fn watchCrevice(x:f32,y:f32)->f32 {
    let height=y-.383;
    let t=height/.227;
    let cleat=.227*min(abs(t-.16),min(abs(t-.46),abs(t-.86)));
    let rail=1.-smoothstep(.0028,.007,abs(x-.035));
    let bracket=(1.-smoothstep(.0015,.006,cleat))*(1.-smoothstep(.004,.011,abs(x-.036)));
    let lip=1.-smoothstep(.0005,.0045,abs(x-.020));
    let pitch=abs(fract(38.*t)-.5);
    let groove=(1.-smoothstep(.04,.31,pitch))*(1.-smoothstep(.018,.021,x));
    return (1.-.53*rail)*(1.-.68*bracket)*(1.-.59*lip)*(1.-.48*groove);
}

fn watchLight(a:Alloy,v:vec3f,p:vec3f,ao:f32,code:f32,pixel:vec2f)->vec3f {
    let n=a.normal;
    // Local cabin and switch-bank origins mirror shop() in set.js.
    let cabin=p-vec3f(.172,0.,0.);
    let side=select(-1.,1.,cabin.x>0.);
    let bank=cabin-vec3f(.17*side,0.,0.);
    let key=normalize(vec3f(-.37,.31,1.));
    let window=watchWindow(cabin,key);
    let open=smoothstep(.24,.48,p.y);
    let occlusion=ao*mix(.42,1.,ao)*mix(.46,1.,a.occlusion);
    var c=a.base*vec3f(.025,.039,.062)*(.67+.33*n.y)*(1.-.86*a.metal);
    // One cold horizon ribbon. A broad, weaker sky reaches the other
    // side of each casting and the upper edge of the window frame.
    c+=metalStrip(a,v,key,vec3f(.58,2.12,3.37)*(.075+.925*window),vec3f(1.,0.,0.),.67,.115);
    c+=metalLight(a,v,normalize(vec3f(.46,.49,.82)),vec3f(.35,.78,1.47)*(.08+.62*open+.48*window),.44);
    // Reflected hatch light grazes one roll and the brow, falling to
    // near black across the backs. Keep the spill out of the desks.
    let hatch=vec3f(.398,.53,1.73)-cabin;
    let hatchGate=smoothstep(.32,.52,p.y)*(1.-smoothstep(1.82,2.02,p.z));
    c+=hatchGate*cabinDisc(a,v,hatch,.043,vec3f(-1.,0.,0.),vec3f(18.,8.2,3.1));
    c+=open*metalStrip(a,v,normalize(vec3f(-.69,.22,-.58)),vec3f(.14,.36,.58),
                       vec3f(0.,1.,0.),.72,.19);

    // Port and starboard shades angle aft over the actual switch caps.
    let lamp=vec3f(side*.125,.430,1.947)-bank;
    let axis=normalize(vec3f(-side*.18,-1.,-.20));
    let cone=-dot(lamp,axis)/max(.0001,length(lamp));
    let pool=smoothstep(.72,.968,cone);
    let tungsten=select(vec3f(224.,83.,18.),vec3f(284.,139.,43.),side>0.);
    c+=pool*switchShadow(bank,lamp,side)*cabinDisc(a,v,lamp,.009,axis,tungsten);
    let bounce=vec3f(side*.137,.369,1.946)-bank;
    c+=cabinDisc(a,v,bounce,.044,vec3f(0.,.97,-.24),vec3f(1.18,.46,.105));
    // A small tungsten downlight picks out the hand-painted figures.
    let dome=Lens[17].xyz-p;
    c+=cabinDisc(a,v,dome,.008,normalize(vec3f(.21,-1.,.45)),vec3f(1.,.55,.205)*Lens[17].w);

    // Aim practical returns away from their screens. A hood casts a
    // narrow dark shelf above each bank of incandescent gauges.
    let scope=vec3f(side*.152,.368,1.972)-cabin;
    let phosphor=select(vec3f(.08,.70,.53),vec3f(.095,.56,.92),side>0.);
    c+=cabinDisc(a,v,scope,.025,vec3f(0.,.86,-.51),phosphor);
    let gauge=vec3f(side*.18,.411,1.997)-bank;
    c+=cabinDisc(a,v,gauge,.016,normalize(vec3f(-side*.28,.16,-1.)),vec3f(3.8,1.26,.25));
    let overhead=vec3f(side*.248,.533,1.88)-cabin;
    c+=cabinDisc(a,v,overhead,.029,normalize(vec3f(-side*.16,-.18,-1.)),
        select(vec3f(1.8,.78,.22),vec3f(.15,1.05,1.82),side>0.));
    let aisle=vec3f(.049*side,.258,1.878)-cabin;
    c+=cabinDisc(a,v,aisle,.034,normalize(vec3f(-side,.24,.2)),vec3f(.72,2.15,3.3));
    c+=cabinDisc(a,v,vec3f(.058*side,.349,1.948)-cabin,.016,vec3f(0.,-1.,0.),vec3f(2.,5.8,7.8));

    // Blue spill from the lower panes rakes the inboard returns and
    // grazes the folded channel ribs. The lids stay cooler than the legs.
    let well=1.-smoothstep(.072,.186,abs(cabin.x));
    let down=smoothstep(.245,.38,p.y);
    c+=well*(.18+.82*down)*metalStrip(a,v,normalize(vec3f(-side*.83,.57,-.45)),
        vec3f(.36,1.09,1.52),vec3f(0.,0.,1.),.58,.26);
    let fascia=smoothstep(.48,.58,p.y)+well*smoothstep(.35,.41,p.y);
    c+=fascia*metalStrip(a,v,normalize(vec3f(.52,.67,-.42)),vec3f(.32,.61,.88),
        vec3f(1.,0.,0.),.43,.085);
    // The stem faces down into the cabin. The upper sky cannot light
    // its corrugations. A broad reflection off the two desks rakes them
    // from below, fading at the sill and at the outside of the flanges.
    let stem=(1.-smoothstep(.037,.065,abs(cabin.x)))*smoothstep(.339,.39,p.y)*smoothstep(1.99,2.035,p.z);
    c+=stem*metalStrip(a,v,normalize(vec3f(.42,-.74,-.52)),vec3f(1.27,1.69,2.01),
        vec3f(1.,0.,0.),.54,.12);
    c+=stem*a.base*vec3f(.31,.43,.54)*(.36+.64*sat(-n.y));
    // Limit the angular window solution to the actual raked windscreen.
    // Use the fixed aisle perspective for diffuse fill and the camera ray
    // for the narrow grazing response, so a dolly never moves the fill.
    let x=abs(cabin.x);
    let sillY=p.y-.383+.113*x;
    let rake=p.z-2.268+.899*(p.y-.383)+.451*x;
    let frame=1.-smoothstep(.034,.057,abs(rake));
    let foot=1.-smoothstep(.019,.036,abs(sillY));
    let post=1.-smoothstep(.044,.055,x);
    let mask=frame*max(post,foot)*(1.-smoothstep(.26,.29,x))*smoothstep(.348,.37,p.y);
    var veil=vec3f(0.);
    if mask>0. {
        let fill=watchHorizon(normalize(cabin-vec3f(0.,.488,1.451)));
        let rim=watchHorizon(-v);
        let corner=mix(1.,.15+.85*smoothstep(.035,.098,x),foot);
        let cavity=mix(1.,watchCrevice(x,p.y),post)*corner;
        // The sill sees the planet through the lip of the weatherstrip.
        // Its old mirror finish reflected the whole orbital strip at once.
        let sillTop=foot*smoothstep(.18,.8,n.y);
        let pane=normalize(vec3f(side*.62,-.39,.68));
        let exposed=.42+.58*sat(dot(n,pane));
        let body=.085+fill.x*(.43+.54*exposed)+.12*fill.y;
        let roll=pow(1.-sat(dot(n,v)),3.);
        let tint=vec3f(.011,.035,.069)*rim.x+vec3f(.009,.046,.029)*rim.y;
        let edge=(.08+.92*roll)*select(1.,.14,code==126.);
        let diffuse=c*body*(1.-.83*sillTop);
        c=mix(c,(diffuse+edge*tint)*cavity,mask);
        veil=mask*watchVeil(pixel);
    }
    // Treat the flash as emission from the actual rex material. A depth
    // box also lit the rubber under its feet and erased the silhouette.
    let toy=code==158. || code==159. || code==166.;
    let rex=toy && p.x>.048 && p.x<.0755;
    let spark=Lens[12].y;
    let gather=Lens[12].x;
    let ghost=vec3f(.18,.86,1.34);
    let rexOffset=vec3f(.06,.401,2.023)-p;
    let light=(.57*gather+3.55*spark)/(1.+dot(rexOffset,rexOffset)/.00062);
    c+=light*metalLight(a,v,normalize(rexOffset+1.e-6),ghost,.58);
    let palm=Lens[13].xyz-p;
    let hand=Lens[12].w;
    c+=hand*cabinDisc(a,v,palm,.020,Lens[15].xyz,ghost*4.5);
    c+=hand*metalLight(a,v,normalize(palm+1.e-6),ghost*.73,.36)/(1.+dot(palm,palm)/.0024);
    // The chase passes the brass cheeks and terminates in the red pilot.
    // Use the same frame of actuator travel that drives the mesh lamps.
    let start=Lens[16].xyz+vec3f(.01971,.013,-.0283);
    let run=dot(Lens[20].yzw,vec3f(1.))+Lens[21].x+Lens[21].y;
    let chase=start+vec3f(0.,0.,.00943*min(5.,run));
    c+=cabinDisc(a,v,chase-p,.006,vec3f(0.,1.,0.),vec3f(.48,4.7,2.4)*max(0.,run-.2));
    let flash=Lens[21].z;
    c+=flash*cabinDisc(a,v,vec3f(-.041,.409,2.003)-p,.012,vec3f(0.,0.,-1.),vec3f(6.8,2.0,.22));
    c+=flash*cabinDisc(a,v,start+vec3f(0.,0.,.0566)-p,.006,vec3f(0.,1.,0.),vec3f(30.,3.2,.55));
    let emission=select(0.,spark*(.77+1.48*pow(1.-sat(dot(n,v)),2.)),rex);
    return c*occlusion+ghost*emission+veil;
}

// The freestanding set has no hull light bake. Lit for dramatic chiaroscuro:
// deep moody bulkhead shadows, crisp cool orbital earthshine rims from the
// forward windscreen, whisper of warm golden city-light under-bounce, focused
// tungsten gooseneck pools, CRT/gauge practical spill, and cyan ghost bounce.
fn bridgeLight(stock:Alloy,v:vec3f,p:vec3f,ao:f32,code:f32,pixel:vec2f)->vec3f {
    var a=stock;
    let n0=a.normal;
    // Material patina and specular hierarchy scoped strictly to the bridge set.
    if code==125. {
        // Worn saddle-leather chairs: richer crevice tone, rubbed shoulder crowns.
        let rub=lsNoise(p*86.)+.55*lsNoise(p*340.);
        let crown=smoothstep(.25,.85,n0.y);
        a.base*=mix(vec3f(.44,.38,.33),vec3f(.86,.80,.74),sat(rub*.55+.20*crown));
        a.rough=clamp(mix(.64,.40,sat(rub*.45+.35*crown)),.36,.72);
    } else if code==151. {
        // Painted Prussian-blue steel: oily sheen on handled flats, dusty matte seams.
        let patina=lsNoise(p*52.)+.48*lsNoise(p*210.)+.22*lsNoise(p*610.);
        let topWear=smoothstep(.35,.9,n0.y)*smoothstep(1.88,2.04,p.z);
        let grime=smoothstep(.15,.78,patina);
        a.base*=mix(vec3f(.68,.73,.80),vec3f(1.06,1.08,1.12),grime*.72+.28*topWear);
        a.rough=clamp(mix(.52,.23,grime*.58+.42*topWear),.19,.62);
        a.metal=mix(a.metal,.58,topWear*.38);
    } else if code==153. {
        // Blackened steel housings & plinths: deeper cinema blacks, subtle brushed edge glint.
        let sheen=lsNoise(p*74.)+.4*lsNoise(p*290.);
        a.base*=mix(.62,.96,sat(sheen));
        a.rough=clamp(mix(.46,.22,sat(sheen*.7)),.18,.54);
    } else if code==126. {
        // Rubber gaskets, mats, boots: rich matte-satin black anchors.
        a.base*=.72;
        a.rough=max(.46,a.rough);
    } else if code==152. || code==127. {
        // Chrome grab handles, switch stems, steel trim: crisp specular pinpoints.
        a.rough=max(.075,a.rough*.66);
    } else if code==154. || code==119. {
        // Burnished brass quadrant cheeks, LAUNCH plaque & copper wall conduits.
        a.rough=clamp(a.rough*.78,.14,.38);
    } else if code==158. || code==159. || code==166. {
        // Wash's molded vinyl dinosaurs: glossy toy specular kick so they sing.
        a.rough=clamp(a.rough*.68,.12,.32);
    }

    if (u32(Lens[11].x)&16u)!=0u {
        let x=abs(p.x-.172);
        if p.z>2.10 && abs(p.y-.383+.113*x)<.035 {
            a.rough=max(a.rough,.48+.14*lsNoise(p*158.));
        }
        return watchLight(a,v,p,ao,code,pixel);
    }
    let side=select(-1.,1.,p.x>0.);
    let n=a.normal;
    let nv=sat(dot(n,v));
    let sky=smoothstep(.29,.45,p.y);
    let forward=smoothstep(1.74,2.06,p.z);
    // Ease outer-console attenuation slightly so outboard rotary dial, side throttle
    // levers & lower fluted deck cases breathe out of deep Prussian-blue shadows.
    let gate=(.11+.86*sky)*(.46+.54*forward)*(1.-.50*smoothstep(.195,.325,abs(p.x)));

    // Filmic chiaroscuro ambient bed: rich Prussian-blue shadow toe (~8-10% lower-corner lift).
    let fill=mix(vec3f(.044,.058,.082),vec3f(.078,.102,.136),.5+.5*n.y);
    var c=a.base*fill*(1.-.80*a.metal)*(.66+.34*forward);

    // 1. Crisp cool orbital earthshine through the forward windscreen (hero rim/key).
    c+=gate*metalLight(a,v,normalize(vec3f(.20,.38,1.)),vec3f(.74,1.64,2.88),.36);
    // Long grazing cyan-blue sill strip catching console bevels, trusses & chair tops.
    c+=gate*metalStrip(a,v,normalize(vec3f(-.38,.22,.96)),vec3f(.28,.72,1.24),vec3f(1.,0.,0.),.72,.09);
    // Crisp high-rim slicing the saddle-leather headrests, brow stencils & overhead chrome grab bars.
    let seatRim=smoothstep(.36,.48,p.y)*smoothstep(1.70,1.89,p.z);
    c+=seatRim*metalLight(a,v,normalize(vec3f(-.08,.62,.78)),vec3f(.28,.56,.90),.26);
    // Focused razor earthshine glint on the overhead chrome grab bars & brow flange.
    let barRim=smoothstep(.52,.60,p.y)*smoothstep(1.90,2.04,p.z);
    c+=barRim*metalLight(a,v,normalize(vec3f(.08,.35,.93)),vec3f(.52,.86,1.26),.22);
    // Subtle earthshine graze along outer curved copper/brass wall conduits, rotary dial & side throttles.
    let archPipe=smoothstep(.205,.30,abs(p.x))*smoothstep(.28,.49,p.y);
    c+=archPipe*metalLight(a,v,normalize(vec3f(-side*.32,.52,.80)),vec3f(.42,.64,.94),.46);
    // Subtle cool lower-corner graze lifting the outboard rotary dial & side throttle levers.
    let wingLow=smoothstep(.19,.29,abs(p.x))*(1.-smoothstep(.37,.44,p.y))*smoothstep(1.76,1.98,p.z);
    c+=wingLow*metalLight(a,v,normalize(vec3f(-side*.22,.78,.58)),vec3f(.28,.44,.66),.62);
    c+=wingLow*a.base*vec3f(.042,.058,.084)*(1.-.65*a.metal)*(.45+.55*sat(n.y));

    // 2. Whisper of warm golden city-light bounce rising from the night-side continent below.
    let cityGate=forward*smoothstep(.28,.40,p.y);
    c+=cityGate*metalLight(a,v,normalize(vec3f(-.14,-.08,1.)),vec3f(.56,.36,.15),.58);

    // 3. Restrained warm aft hatch rim (reveals warm tobacco leather grain without flattening).
    let backFade=1.-smoothstep(1.72,1.98,p.z);
    c+=(.40+.60*backFade)*metalLight(a,v,normalize(vec3f(.62,.58,-.78)),vec3f(.23,.158,.108),.52);
    c+=metalLight(a,v,normalize(vec3f(-.72,.44,-.52)),vec3f(.072,.125,.202),.58);

    // 4. Intimate focused warm tungsten pools from the two gooseneck task lamps.
    let lamp=vec3f(side*.125,.430,1.948)-p;
    let pool=smoothstep(.62,.96,lamp.y/max(.001,length(lamp)));
    c+=pool*cabinDisc(a,v,lamp,.0085,vec3f(0.,-1.,0.),vec3f(114.,44.,11.5));
    // Overhead console tungsten dome (Wash's dinosaurs + toggle deck + launch plinth).
    c+=cabinDisc(a,v,Lens[17].xyz-p,.0065,vec3f(0.,-1.,0.),vec3f(1.,.63,.30)*(Lens[17].w*.94));

    // 5. Recessed cool blue aisle step lights & under-scope service strip glints.
    let below=vec3f(.049*side,.261,1.878)-p;
    c+=cabinDisc(a,v,below,.034,normalize(vec3f(-side,.24,.2)),vec3f(.58,1.62,2.92));
    // Subtle forward Prussian-blue aisle floor bounce grazing the stacked dark cases under the deck.
    let caseBounce=vec3f(0.,.285,1.912)-p;
    let underDeck=(1.-smoothstep(.08,.16,abs(p.x)))*(1.-smoothstep(.33,.39,p.y))*smoothstep(1.90,2.04,p.z);
    c+=underDeck*cabinDisc(a,v,caseBounce,.048,normalize(vec3f(0.,-.18,.98)),vec3f(.28,.54,.88));
    let footwell=vec3f(.049*side,.34,1.951)-p;
    c+=cabinDisc(a,v,footwell,.015,vec3f(0.,-1.,0.),vec3f(1.50,3.48,4.95));

    // 6. Local practical bounce from the glowing console CRTs & vertical amber gauges.
    let crtPos=vec3f(side*.059,.368,1.972)-p;
    let crtTint=select(vec3f(.10,.46,.76),vec3f(.12,.68,.50),p.x>0.);
    c+=cabinDisc(a,v,crtPos,.026,vec3f(0.,.86,-.51),crtTint*.88);
    let gaugePos=vec3f(side*.181,.411,2.005)-p;
    c+=cabinDisc(a,v,gaugePos,.016,normalize(vec3f(-side*.28,.16,-1.)),vec3f(1.42,.54,.14));

    // 7. Supernatural icy-cyan ghost bounce: hand palm, gathering toy glow & Beat 44 T-Rex flash.
    let palm=Lens[13].xyz-p;
    let handOn=Lens[12].w;
    let palmDist=max(.008,length(palm));
    let palmDir=palm/palmDist;
    let palmDist2=dot(palm,palm);
    c+=handOn*cabinDisc(a,v,palm,.014,Lens[15].xyz,vec3f(.72,1.62,2.55));
    // Soft omnidirectional icy-cyan spill radiating onto the dinosaurs, scope & launch plinth.
    let palmSpill=handOn/(1.+palmDist2/(.0042))*smoothstep(-.35,.85,dot(n,palmDir));
    c+=a.base*vec3f(.24,.64,1.02)*palmSpill*.72*(1.-.55*a.metal);
    // Glossy icy-cyan specular kiss on brass quadrant cheeks & Wash's vinyl dinosaurs.
    let handSpec=handOn/(1.+palmDist2/(.0055));
    let isHeroProp=code==154. || code==119. || code==158. || code==159. || code==166. || code==127.;
    let specGain=select(.42,1.15,isHeroProp);
    c+=handSpec*specGain*metalLight(a,v,palmDir,vec3f(.44,.88,1.38),.36);
    // Gathering presence glow kissing the dinosaur shelf and brass quadrant cheeks.
    let toyCenter=vec3f(.061,.404,2.023);
    let toToys=toyCenter-p;
    let toyDist2=dot(toToys,toToys);
    let toyDir=normalize(toToys+1.e-6);
    let toyGlow=Lens[12].x/(1.+toyDist2/(.0016));
    c+=a.base*vec3f(.24,.64,1.00)*toyGlow*(.28+.72*sat(dot(n,toyDir)))*.76;
    c+=toyGlow*select(.18,.68,isHeroProp)*metalLight(a,v,toyDir,vec3f(.42,.86,1.34),.42);
    // Beat 44 T-Rex ghost flash practical bounce onto neighbouring toys, mat & brass plinth.
    let rexFlash=Lens[12].y;
    if rexFlash>0. {
        let toRex=vec3f(.0635,.3995,2.023)-p;
        let rexDist2=dot(toRex,toRex);
        let rexDir=normalize(toRex+1.e-6);
        let rexAtt=rexFlash/(1.+rexDist2/(.0014));
        c+=a.base*vec3f(.34,.78,1.18)*rexAtt*(.30+.70*sat(dot(n,rexDir)))*1.35;
        c+=rexAtt*1.15*metalLight(a,v,rexDir,vec3f(.50,.92,1.42),.34);
    }

    // 8. Dramatic sculptural vignette with crisp saddle-leather headrest earthshine rim.
    if code==125. {
        // Warm tobacco leather grain preserved; razor-thin cool earthshine rim on headrest silhouette.
        let headCrown=smoothstep(.42,.47,p.y);
        let velvet=pow(1.-nv,3.6)*(.25+.75*smoothstep(.28,.48,p.y));
        c+=a.base*vec3f(.16,.25,.38)*velvet;
        c+=headCrown*pow(1.-nv,4.2)*vec3f(.11,.21,.36)*(.35+.65*sat(n.y));
    }
    let bounce=.68+.32*smoothstep(.245,.52,p.y);
    let wallFall=1.-.12*smoothstep(.215,.328,abs(p.x));
    let occ=ao*mix(.46,1.,ao)*mix(.48,1.,a.occlusion);
    return c*occ*bounce*wallFall;
}

fn shade(i: Varying) -> vec4f {
    let P = i.P;
    let N = i.N;
    let paint = saturate(i.paint);
    let chart = i.chart;
    let coat = i.coat;
    let v = normalize(eye-P);
    var gn = normalize(N);
    let rear = dot(gn,v)<0.;
    let b = select(i.transferA,i.transferB,rear);
    let glow = select(i.reactor.x,i.reactor.y,rear);
    if(rear) { gn=-gn; }
    let code = floor(coat.x+.5);
    let kind = floor(coat.y+.5);
    let restNormal = normalize(select(i.restN,-i.restN,rear));
    let foot=alloyFootprint(i.rest,restNormal,chart);
    let paintJob=paintFitting(i.rest,restNormal,i.hinge,chart,paint,code,kind,b.x,foot);
    let chartPixel=length(abs(foot.du)+abs(foot.dv))*.52;
    var a=paintJob.metal;
    let bulb = kind==1.;
    let pane = bulb||code==146.;
    if(bulb){
        let u = clamp((-P.z-1.354)/.845,0.,1.);
        let outer = normalize(vec3f(normalize(P.xy),-(.075+.528*u)/.845));
        if(dot(outer,v)<=0.) { discard; }
        a.normal=outer;
    }
    let key = visibility(P,gn);
    let recess = .682-.729*(P.z-1.692)-P.y;
    // Flared side liners below the glazing, and the recessed aft hatch.
    var side: f32 = .157-.203*(P.z-1.81)-abs(P.x);
    side+=.059*(1.-smoothstep(1.935,2.104,P.z))*smoothstep(.018,.109,recess);
    let cabin = smoothstep(1.661,1.669,P.z)*(1.-smoothstep(2.095,2.132,P.z))
                *smoothstep(.25,.31,P.y)*smoothstep(-.008,.014,side)*smoothstep(.002,.026,recess);
    var local:Nearby;
    if !pane && kind==0. && (channel==0 || channel>=5) {
        local=nearby(P,v,gn,a);
    }
    if(channel!=0){
        // Look through the clear pane on diagnostic passes too.
        if(code==146.) { discard; }
        var value = vec3f(a.occlusion,key,glow);
        if(channel==1) { value=a.base; }
        if(channel==2) { value=.5+.5*a.normal; }
        if(channel==3) { value=vec3f(a.rough); }
        // The inspection resolve is display-referred. Compress incident
        // HDR radiance here, before Fresnel and the receiving paint tint.
        if channel>=5 {
            let energy=select(local.diffuse.rgb,local.reflection.rgb,channel==5);
            value=sqrt(energy/(.18+energy));
        }
        return vec4f(select(value,vec3f(0.),kind>0.||pane),1.);
    }
    if code==164. || code==165. {return vec4f(signDark(workRadiance(paint)),1.);}
    if hangar {
        return parkedHull(i,a,v,gn,b,glow,key,cabin,chartPixel,code,kind,paintJob.glaze,local);
    }
    let bridge=(u32(Lens[11].x)&2u)!=0u && localMask()==3u;
    let watch=(u32(Lens[11].x)&16u)!=0u;
    if bridge && code==148. {
        let overhead=P.y>.5;
        // One attitude tube and one ranging scope at each paired station.
        let pair=select(P.x>.26 && P.x<.333,P.x< -.076,overhead);
        let attitude=(P.x>0.)!=(watch && pair);
        let crt=instrument(chart,chartPixel,attitude);
        let q=chart*vec2f(1.1,1.);
        let vig=1.-.42*sat(dot(q,q));
        let fresnel=.035+.24*pow(1.-sat(dot(gn,v)),4.);
        let glassTint=vec3f(.025,.055,.085)+.12*vec3f(.12,.22,.32)*sat(dot(reflect(-v,gn),normalize(vec3f(.2,.3,1.))));
        let phosphor=select(crt,select(vec3f(1.,.50,.13)*dot(crt,vec3f(.42,.84,.12)),crt,attitude),overhead);
        let gain=select(.82,.60,overhead);
        if watch {
            // Sweep over the green and amber scopes. A short phosphor decay
            // leaves the grid sharp. The reflection moves with the dolly.
            let xy=chart*vec2f(1.41,1.);
            let r=length(xy);
            let age=fract(.41*Lens[12].z+.159155*atan2(xy.y,xy.x+1.e-6));
            let beam=select(0.,exp(-13.*age)*(1.-smoothstep(.65,.79,r)),!attitude);
            let sweep=beam*select(vec3f(.016,.41,.27),vec3f(.6,.26,.045),overhead);
            let mirror=reflect(-v,gn);
            let line=dot(mirror,normalize(vec3f(.12,1.,.02)));
            let streak=exp(-170.*(line+.17)*(line+.17));
            let spec=(.12+.88*streak)*vec3f(.041,.081,.105);
            let screen=select(.73,.52,overhead)*gain*bus*(phosphor+sweep)*(1.+.24*beam);
            return vec4f(vig*(screen+spec*(1.+2.*fresnel)),1.);
        }
        return vec4f(vec3f(.003,.007,.010)+fresnel*glassTint+gain*vig*bus*phosphor,1.);
    }
    if(code==148.){
        let r = reflect(-v,gn);
        let fresnel = .036+.964*pow(1.-sat(dot(gn,v)),5.);
        let surface = vec3f(.003,.008,.01)+fresnel*(.27*orbitRadiance(r,.17,0.)
            +key*vec3f(3.8,4.1,4.2)*pow(sat(dot(r,sunDir)),134.));
        return vec4f(surface+(1.-fresnel)*bus*instrument(chart,chartPixel,P.x>0.),1.);
    }
    if(kind==2. || kind==3.){
        let pod=podBurner(P);
        if kind==2. || pod {return vec4f(signDark(exhaustLight(P,v,paint,pod)),1.);}
        // The name lamp's own tube follows the strike in markerLight.
        let badge=code==0. && abs(P.z-1.049)<.052 && abs(P.x)<.41;
        var m=markerLight(P,paint,u32(code));
        if bridge {
            let hood=mix(.45,1.,pow(sat(dot(gn,v)),.72));
            let isLaunch=P.x>-.062 && P.x<-.020 && P.y>.398 && P.y<.423 && P.z>1.988 && P.z<2.018;
            let stationX=select(abs(P.x),abs(P.x-.172)-.17,watch);
            let isBulb=stationX>.105 && stationX<.145 && P.y>.42 && P.y<.437 && P.z>1.93 && P.z<1.97;
            let isAnnunc=code==0. && stationX>.115 && P.y>.385 && P.y<.436 && P.z>1.965 && !isBulb;
            let isChase=code>=200.;
            if isLaunch {
                // Hero LAUNCH plinth lettering: rich warm incandescent amber glow.
                m*=vec3f(1.22,1.02,.84);
            } else if isBulb {
                // Exposed filament underside of gooseneck shades.
                m*=vec3f(1.18,.92,.64);
            } else if isAnnunc {
                // Lived-in recessed analog annunciators: rich incandescent amber/sage/ruby, hooded obliquely.
                let lum=dot(m,vec3f(.2126,.7152,.0722));
                m=mix(vec3f(lum),m,.88)*vec3f(1.06,.90,.66)*.38*hood;
            } else if isChase {
                // Throttle chase lamps: vivid amber/emerald/crimson without flat white clipping.
                let lum=dot(m,vec3f(.2126,.7152,.0722));
                let compress=1./(1.+.34*lum);
                m=mix(vec3f(lum),m,.92)*compress*1.05;
            } else {
                // Subtle bezel & aisle strips.
                m*=.76*mix(.7,1.,hood);
            }
            if watch {
                if isBulb {m*=vec3f(1.55,1.43,1.34);}
                if isLaunch {m*=.68+.92*Lens[21].z;}
                if isAnnunc {m*=1.24*(.86+.38*sat(dot(gn,v)));}
                if isChase {m*=1.+.8*Lens[21].z;}
            }
            // C1-smooth practical shoulder above 0.9: keeps warm amber glow rich with 0% red clipping.
            let peak=max(m.r,max(m.g,m.b));
            if peak>.9 {
                let over=peak-.9;
                m*=(.9+over/(1.+over*.85))/peak;
            }
        }
        return vec4f(select(signDark(m),m,badge),1.);
    }

    let ao = contact(P,i.clip.xy,gn);
    if bridge && !pane {return vec4f(bridgeLight(a,v,P,ao,code,i.clip.xy),1.);}
    let ambientAccess = a.occlusion*ao;
    let n = a.normal;
    let nv = sat(dot(n,v));
    let r = reflect(-v,n);
    let cold = vec3f(.67,.858,1.);
    // A finite solar source, broader skylight above the plates, and
    // reflection of the actual limb. These directions stay fixed on orbit.
    let skylight = normalize(vec3f(.18,.86,.41));
    let keyColor = vec3f(3.9,4.4,4.75);
    if(code==155.){
        // The collector strips lie below the cover glass. Band-limit
        // them in the sheet chart and leave the specular surface intact.
        let phase = chart.y*7.;
        var traces: f32 = 1.-smoothstep(.036,.097+chartPixel*7.,abs(fract(phase+.5)-.5));
        traces=mix(traces,.117,smoothstep(.011,.033,chartPixel));
        let substrate = mix(a.base,vec3f(.115,.191,.253),traces*.095);
        let sky=orbitRadiance(r,.115,0.)+cold*.82*pow(sat(dot(r,skylight)),16.);
        let reflected=sky*(1.-local.reflection.a)+local.reflection.rgb;
        let f = .042+.958*pow(1.-nv,5.);
        let land=substrate*((.24*(1.-local.diffuse.a)+.74*key*sat(dot(n,sunDir)))*ambientAccess+local.diffuse.rgb);
        return vec4f(signDark((1.-f)*land+f*(reflected+key*keyColor*10.*pow(sat(dot(r,sunDir)),220.))),1.);
    }
    if(code==147.){
        // Smoked quarter lights have a dark back, unlike the clear roof.
        let sky = orbitRadiance(r,.14,0.)+cold*1.2*pow(sat(dot(r,skylight)),18.);
        let f = .041+.959*pow(1.-nv,5.);
        let reflected=sky*(1.-local.reflection.a)+local.reflection.rgb;
        let tint=a.base*(.18*ambientAccess*(1.-local.diffuse.a)+.32*local.diffuse.rgb);
        let window=Alloy(.07*a.base,n,a.tangent,0.,.146,0.,a.occlusion);
        return vec4f(signDark(tint+f*(reflected+key*keyColor*11.*pow(sat(dot(r,sunDir)),225.))
            +inspectionLight(window,P,v,gn)),1.);
    }
    if(pane){
        var glass: vec3f = orbitRadiance(r,.105,0.);
        let f0 = pow((1.46-1.)/(1.46+1.),2.);
        let F = f0+(1.-f0)*pow(1.-nv,5.);
        glass+=key*keyColor*19.*pow(sat(dot(r,sunDir)),296.);
        glass+=cold*4.8*pow(sat(dot(r,skylight)),13.);
        // A thin quartz wall bends the ray twice. With parallel faces
        // it enters the gas offset, travelling in the original direction.
        let inside = refract(-v,n,1./1.46);
        let start = P+inside*(.005/max(.5,-dot(n,inside)));
        var volume = vec4f(.001,.004,.006,.91);
        var radiance = volume.rgb;
        if(bulb){
            volume=hotChamber(start,v,instant);
            radiance=power*volume.rgb;
        }else{
            // Road film is heaviest along the gasket. Keep the center
            // optically quiet even when the local lamps are on.
            let rim = smoothstep(.7,1.,max(abs(chart.x),abs(chart.y)));
            let film = rim*(.03+.17*lsNoise(P*174.));
            volume.a*=1.-film;
            radiance+=film*vec3f(.044,.049,.05);
        }
        var transmit = (1.-F)*volume.a;
        var seen=F*glass+(1.-F)*radiance;
        // Inserts, cockpit (Lens[11].x bit 8): a clean canopy, so the end
        // scene's stars come through crisp. On the freestanding bridge set,
        // add a continuous, whisper-subtle inner grazing reflection near the
        // lower sill (world-space only — zero pane-seam discontinuities).
        if (u32(Lens[11].x)&8u)!=0u && !bulb {
            seen=.25*F*glass;
            transmit=(1.-.25*F);
            if bridge {
                let sill=pow(1.-smoothstep(.385,.49,P.y),2.4);
                let warmRefl=vec3f(.24,.11,.035)*sill*smoothstep(.10,.26,abs(P.x));
                let crtRefl=mix(vec3f(.04,.16,.24),vec3f(.04,.22,.16),smoothstep(-.05,.05,P.x))*sill;
                let graze=pow(1.-nv,3.6);
                let inner=(warmRefl+crtRefl)*(.14+.86*graze)*.26;
                if watch {
                    // Distance in pane units, not normalized UVs. Dust
                    // blooms over 32 mm from the gasket into clear glass.
                    let x=abs(P.x-.172);
                    let sillGap=P.y-.405+.113*x;
                    let topGap=.591-.085*x-P.y;
                    let outer=.251+.61*(P.y-.353)-x;
                    let gap=min(min(sillGap,topGap),min(x-.048,outer));
                    let band=(1.-smoothstep(.001,.033,gap))*smoothstep(-.025,.004,outer);
                    let grit=.38+.39*lsNoise(P*183.)+.23*lsNoise(P*865.);
                    let dust=band*grit;
                    let limb=watchHorizon(-v);
                    let earth=vec3f(.016,.044,.079)*limb.x+vec3f(.013,.049,.028)*limb.y;
                    let lamp=Lens[17].xyz-P;
                    let warm=vec3f(.016,.007,.002)/(1.+dot(lamp,lamp)/.039);
                    // Longer paths through the ground laminate at grazing incidence.
                    let scatter=dust*(.45+.55*(1.-nv));
                    seen+=scatter*(earth+warm)+vec3f(.002,.003,.004)*grit;
                    transmit*=1.-.135*scatter;
                }
                seen+=inner;
                transmit=max(.90,transmit-dot(inner,vec3f(.33))*.22);
            }
        }
        return vec4f(signDark(seen),1.-transmit);
    }

    let f0 = mix(vec3f(.04),a.base,a.metal);
    let F = mix(f0,vec3f(1.),pow(1.-nv,5.));
    let diffuse = (1.-F)*(1.-a.metal)*a.base;
    let reflection = orbitRadiance(r,max(.12,a.rough),0.);
    // Diffuse up-light returned by the planet, attenuated in recesses.
    let bounce = vec3f(.115,.162,.175)*sat(.5+.5*dot(n,planetAxis));
    let sky = vec3f(.036,.051,.062)+cold*.092*sat(n.y*.5+.5);
    let clear=1.-local.reflection.a;
    let indirect=(sky+bounce)*ambientAccess+.54*b.yzw*ao;
    // The near field replaces the corresponding part of the bake. Adding
    // both full terms would count the same diffuse light twice at a joint.
    let fillLight=indirect*(1.-local.diffuse.a)+local.diffuse.rgb;
    let reflected=reflection*(ambientAccess*clear)+local.reflection.rgb;
    var plate: vec3f = F*reflected+diffuse*fillLight+inspectionLight(a,P,v,gn);
    // The broad fill was bleaching the upper fairings. Reserve the hard
    // return for the sun, and cool the indirect light on exposed metal.
    let body=smoothstep(-1.23,-.93,P.z)*(1.-polished);
    plate+=metalLight(a,v,sunDir,keyColor*(1.-.23*body),.085)*key;
    plate+=metalLight(a,v,skylight,cold*(1.13-.36*body),.68)*ambientAccess;
    let fill = normalize(vec3f(.89,.19,.75));
    plate+=metalLight(a,v,fill,cold*(.71-.24*body),.6)*ambientAccess;

    // Work lamp above the raised name. Integrate the three adjacent
    // discs of the bar only within reach of its shade. The fairing blocks
    // the back, so the light cannot bleed through the hull.
    let badge = vec3f(abs(P.x)-.358,P.y-.2065,P.z-1.049);
    if(abs(badge.z)<.208 && abs(badge.x)<.074 && abs(badge.y)<.229){
        let cutoff = (1.-smoothstep(.146,.204,length(badge)))*smoothstep(.298,.33,abs(P.x));
        for (var index = -1; index<=1; index++){
            let dz = .026*f32(index);
            let lamp = vec3f(sign(P.x)*(.358-.097*dz),.2065+.24*dz,1.049+dz);
            plate+=bus*cutoff*ao*cabinDisc(a,v,lamp-P,.009,
                normalize(vec3f(-.25*sign(P.x),-1.,.19)),vec3f(45.,23.,8.4));
        }
    }
    // Long highlights run down the pressed housings. The broad cold
    // source follows the horizon. The warm strip faces the drive and
    // fades with reactor power. Both are light rig approximations.
    let outer = smoothstep(-1.06,-.69,P.z)*(1.-smoothstep(1.73,2.33,P.z));
    if(outer>0. && paintJob.strip){
        let sideSign = select(1.,-1.,P.x<0.);
        let blue = normalize(vec3f(.61*sideSign,.81,-.63));
        let gold = normalize(vec3f(.83*sideSign,.02,-.89));
        var strip: vec3f = metalStrip(a,v,blue,vec3f(.41,.655,.91),vec3f(.1,0.,1.),.71,.056);
        strip+=power*metalStrip(a,v,gold,vec3f(.62,.32,.133),vec3f(.12,1.,.07),.58,.043);
        plate+=outer*ambientAccess*strip*(.28+.72*clear);
        // The long hot part of each exhaust plume reflects in the
        // neighbouring wing and radiator. Broaden with its projected
        // length and attenuate by its approximate solid angle.
        let sleeve=vec3f(1.214*sideSign,-.033,-.995)-P;
        let reach=max(.25,length(sleeve));
        let axis=vec3f(0.,0.,1.);
        let skyEdge=normalize(vec3f(.42*sideSign,.73,-.66));
        let limb=metalStrip(a,v,skyEdge,vec3f(.37,.58,.74),axis,.58,.138);
        let taper=smoothstep(-.81,-.37,P.z)*(1.-smoothstep(.24,.81,P.z));
        let jet=metalStrip(a,v,sleeve/reach,vec3f(1.36,.52,.106)/(reach*reach),
            axis,.42/reach,.081/reach);
        plate+=outer*ambientAccess*(smoothstep(.81,1.16,abs(P.x))*limb+power*taper*jet);
    }

    // The visible portion of the tapered bulb is approximated by a
    // spherical source near this section. Its radiance follows the gas,
    // including the coals. Keep the cheap angular fit for distant parts.
    let d = vec3f(0.,0.,clamp(P.z,-1.98,-1.53))-P;
    let dist = max(.28,length(d));
    let angle = min(.96,.287/dist);
    let emitter = 3.141593*angle*angle;
    let warm = bulbSample(BulbMean,vec3f(P.xy,P.z+d.z));
    let visible = sat(5.*glow+.16*ambientAccess);
    if visible>.001 && dot(n,d)>-.287 {
        let fit=metalLight(a,v,d/dist,warm*emitter,angle);
        let weight=smoothstep(.292,.364,dist)*(1.-smoothstep(.93,1.17,dist));
        var direct=fit;
        if weight>.001 {direct=mix(fit,metalSphere(a,v,d,.287,warm),weight);}
        // A local hit already contributes the radiance of the glass,
        // or the intervening rib. Let the analytic source fill gaps.
        let through=1.-mix(local.diffuse.a,local.reflection.a,a.metal);
        // The transfer rays have already tested the path to the bulb.
        // Multiplying by ambient visibility here darkens the gap twice.
        plate+=direct*visible*through;
    }
    plate+=warm*glow*(.39*diffuse+.115*f0);
    // The outboard arms see the flame even where the central housing
    // blocks it. Approximate their diffuse return by two extended patches
    // at the outer hinge radii. Unlike the direct term this reaches the
    // aft-facing cargo bulkhead under the reactor collar.
    let back = smoothstep(-1.46,-1.12,P.z);
    if(back>0.){
        for (var j = 0; j<2; j++){
            let arm = vec3f(select(.39,-.39,j==0),-.73,-1.81)-P;
            let width = .33/length(arm);
            plate+=metalLight(a,v,normalize(arm),warm*3.14*width*width,width)*ao*back;
        }
    }
    // Two warm returns above the glass face the outer cheek. The right
    // pod is also visible in the forging at grazing incidence. These
    // sources remain in world space when the lens is turned or stopped down.
    if(P.z< -.65 && P.z>-1.55){
        let shoulder = smoothstep(-1.55,-1.36,P.z)*(1.-smoothstep(-.94,-.65,P.z));
        let vane = vec3f(.767,.555,-1.91)-P;
        var width: f32 = .082/max(.18,length(vane));
        plate+=metalLight(a,v,normalize(vane),power*vec3f(68.,36.,13.5)*width*width,width)*ao*shoulder;
        let upper = vec3f(.34,.81,-1.89)-P;
        width=.133/max(.18,length(upper));
        plate+=metalLight(a,v,normalize(upper),power*vec3f(10.,3.1,.85)*width*width,width)*ao*shoulder;
        let pod = vec3f(1.214,-.033,-.463)-P;
        width=.14/length(pod);
        plate+=metalLight(a,v,normalize(pod),vec3f(29.,15.,5.8)*width*width,width)*ao*shoulder;
    }
    // The two smaller drive mouths also illuminate their own exhaust sleeves.
    let mouth = vec3f(sign(P.x)*1.214,-.033,-.521)-P;
    let m = length(mouth);
    if(m<.52) {
        let w = min(.91,.095/max(.01,m));
        plate+=metalLight(a,v,mouth/max(m,.001),vec3f(7.1,2.08,.39)*w*w,w)*ao;
        // The sleeve shields the outside of the leaves. The hot rim
        // reaches the curved return, with a cooler falloff up the blade.
        let axis = normalize(-mouth.xy+vec2f(1.e-6));
        let edge = mouth+vec3f(.202*axis,.012);
        let arc = .026/max(.042,length(edge));
        plate+=metalLight(a,v,normalize(edge),vec3f(12.,5.1,1.27)*arc*arc,arc)*ao;
    }
    // Planet light wraps under the loading deck. The wing pivots also
    // see the nearer hot nacelle along the inboard edge of the bell.
    if(P.z>-.64 && P.z<.66){
        let bay = smoothstep(-.64,-.38,P.z)*(1.-smoothstep(.26,.66,P.z));
        let under = bay*smoothstep(.27,.56,-P.y);
        plate+=metalLight(a,v,normalize(vec3f(-.48,-.78,.19)),vec3f(.62,.83,.97),.49)*under*ao;
        let bell = vec3f(sign(P.x)*1.005,.14,-.41)-P;
        let w = .11/max(.16,length(bell));
        plate+=metalLight(a,v,normalize(bell),vec3f(8.4,3.2,1.06)*w*w,w)*bay*ao;
    }
    if(cabin>0.){
        // The cowl blocks most of the sky hemisphere. The direct sun
        // still uses the same depth map as the rest of the ship.
        plate*=1.-.84*cabin;
        // Sky admitted through the two forward panes stays independent
        // of the instrument bus. The sill occludes the low footwell.
        let paneCenter = vec3f(select(.052,-.052,P.x<0.),.44,2.03);
        let skyAccess = smoothstep(.343,.396,P.y);
        let windowLight = cabinDisc(a,v,paneCenter-P,.037,vec3f(0.,-.81,-.59),
                                   vec3f(.27,.37,.44));
        plate+=cabin*ao*(bus*cabinLights(a,v,P)+skyAccess*windowLight);
    }
    if(code==149.){
        // A shallow crystal above the printed dial. The radial derivative
        // of the cap turns the reflected canopy across its dark face.
        let x = abs(P.x)-.059;
        let q = vec2f(x-sign(x)*.011,(P.z-1.950)*1.0284)/.0068;
        let lens = normalize(vec3f(q.x*.32,1.+.077*q.y,-.24+.32*q.y));
        let refl = reflect(-v,lens);
        let f = .036+.964*pow(1.-sat(dot(lens,v)),5.);
        let glint = pow(sat(dot(refl,normalize(vec3f(.24,.76,.61)))),54.);
        plate+=f*(orbitRadiance(refl,.09,0.)*.17+cold*.6*glint);
    }
    if signShot() {plate=signRelight(plate,a,v,P,ao);}
    // Inserts, cockpit (Lens[11].x bit 2): a small warm console lamp at
    // Lens[17].xyz, power Lens[17].w, so the toys and the throttle read.
    if (u32(Lens[11].x)&2u)!=0u && Lens[17].w>0. {
        plate+=ao*cabinDisc(a,v,Lens[17].xyz-P,.006,vec3f(0.,-1.,0.),vec3f(1.,.8,.58)*Lens[17].w);
    }
    return vec4f(max(plate,vec3f(0.)),1.);
}
