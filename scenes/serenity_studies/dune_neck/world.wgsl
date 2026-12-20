// Dune Monolithic Neck study world shader.
// Extends ../cinema_upgrades/world.wgsl with isolated Dune monumental chiaroscuro:
//   Lens[18].x = dune_look (0 = stock Serenity, 1 = Dune warm-white orbital solar key)
//   Lens[18].y = custom solar disk radius (0.022 = hard grazing Dune key; 0 = stock)
//   Lens[18].z = dusty atmospheric horizon haze separating hull from planet limb
fn rayFootprint(ray:CineRay,t:f32,ng:vec3f,ab:vec3f,ac:vec3f,
                a:Fitting,b:Fitting,c:Fitting,n:vec3f,side:f32,primary:bool)->AlloyFootprint {
    let size=clamp(ray.width+t*ray.spread,1.e-7,.08);
    var x=rightAxis;
    var y= -upAxis;
    if !primary {
        x=raTangent(ray.d,vec3f(1.,0.,0.));
        y=cross(ray.d,x);
    }
    let dual=meshDual(ab,ac);
    let plane=ray.d/min(-.018,dot(ng,ray.d));
    let u=(x-plane*dot(ng,x))*dual*size;
    let v=(y-plane*dot(ng,y))*dual*size;
    let point=mat2x3f(b.p.xyz-a.p.xyz,c.p.xyz-a.p.xyz);
    let axis=mat2x3f(b.n.xyz-a.n.xyz,c.n.xyz-a.n.xyz);
    let chart=mat2x2f(b.plate.xy-a.plate.xy,c.plate.xy-a.plate.xy);
    let nx=axis*u*side;
    let ny=axis*v*side;
    return AlloyFootprint(point*u,point*v,nx-n*dot(n,nx),ny-n*dot(n,ny),chart*u,chart*v);
}

fn duneHorizonHaze(dir:vec3f,rgbIn:vec3f,hazeGain:f32)->vec3f {
    if hazeGain<=0. {return rgbIn;}
    let mu=dot(dir,planetAxis);
    let radius=sqrt(max(1.e-5,1.-planetCos*planetCos));
    let limb=(mu-planetCos)/radius;
    // Calm cold cyan limb slightly and add a warm dusty desert-world atmospheric scatter veil
    // that separates the dark monolithic hull silhouette from the planet horizon.
    let y=dot(rgbIn,vec3f(.2126,.7152,.0722));
    var rgb=mix(rgbIn,mix(rgbIn,vec3f(y)*vec3f(1.06,.98,.88),.45),hazeGain*smoothstep(-.22,.12,limb));
    let dustBand=exp2(-abs(limb)*14.)*smoothstep(-.24,.32,limb);
    let dustVeil=exp2(-max(0.,limb+.03)*5.2)*smoothstep(-.18,.04,limb);
    let forward=pow(saturate(dot(dir,sunDir)*.5+.5),3.);
    rgb+=hazeGain*(vec3f(.15,.115,.075)*dustBand*(.65+.55*forward)+vec3f(.042,.038,.033)*dustVeil);
    return rgb;
}

fn environment(ray:CineRay,primary:bool)->vec3f {
    let hazeGain=Lens[18].z;
    if primary {
        if channel!=0 || (flying && instant<4.) {return vec3f(0.);}
        if hangar {return hangarSky(ray.d,0.);}
        var rgb=orbitRadiance(ray.d,0.,.57*ray.spread);
        rgb=duneHorizonHaze(ray.d,rgb,hazeGain);
        let jet=Lens[10].x;
        if jet>0. {rgb+=jet*(plume(ray.d,-1.214)+plume(ray.d,1.214));}
        return rgb;
    }
    if hangar {return bay(ray.o,ray.d,min(.12,ray.spread));}
    let sky=duneHorizonHaze(ray.d,orbitRadiance(ray.d,.055,min(.04,ray.spread)),hazeGain*.6);
    let low=saturate(dot(ray.d,planetAxis)*.62+.38);
    let nadirCurve=select(low*low,low*low*low,Lens[14].y<.5);
    let zenithFill=vec3f(.018,.03,.039)*Lens[14].x;
    let nadirTint=mix(vec3f(.126,.158,.164),vec3f(.155,.134,.106),Lens[18].x);
    let nadirFill=nadirTint*Lens[14].y;
    return sky+mix(zenithFill,nadirFill,nadirCurve);
}
const CANOPY_TINT=vec3f(.39,.465,.532);
fn filmGlass(base:CineVertex,ray:CineRay,chart:vec2f,bulb:bool,primary:bool)->CineVertex {
    var hit=base;
    let p=hit.p;
    let v= -ray.d;
    var n=hit.stock.normal;
    if dot(n,v)<.0001 {n=hit.ng;}
    var thickness=.0011;
    var color=CANOPY_TINT;
    var inward=true;
    if bulb {
        let slope=(.075+.528*(-p.z-1.354)/.845)/.845;
        let axis=normalize(vec3f(normalize(p.xy),-slope));
        inward=dot(v,axis)>0.;
        n=select(-axis,axis,inward);
        thickness=.005;
        color=vec3f(.989,.971,.933);
    }
    if channel>0 && channel<5 {
        hit.event=select(CINE_SHEET,CINE_END,bulb);
        hit.exitPoint=p+ray.d*hit.epsilon;
        hit.transmitted=vec3f(1.);
        return hit;
    }
    let inside=refract(ray.d,n,1./1.46);
    let path=thickness/max(.5,-dot(inside,n));
    let f=.03496596+.96503404*pow(1.-saturate(dot(n,v)),5.);
    let fres=2.*f/(1.+f);
    hit.event=CINE_SHEET;
    hit.reflected=fres;
    hit.stock.normal=n;
    hit.stock.rough=.074;
    hit.stock.base=vec3f(1.);
    hit.stock.metal=1.;
    hit.exitPoint=p+inside*path;
    hit.transmitted=(1.-fres)*pow(color,vec3f(path/thickness));
    if bulb && inward {
        if primary {
            for(var i=0u;i<16u;i++){coals[i]=bitcast<vec4f>(Exposure[45u+i]);}
            let gas=hotChamber(hit.exitPoint,v,instant);
            hit.emitted=hit.transmitted*power*gas.rgb;
            hit.transmitted*=gas.a;
            if hangar {
                hit.emitted*=vec3f(.68,.3,.14);
                hit.transmitted*=.35;
            }
        }else{
            hit.emitted=hit.transmitted*bulbSample(BulbMean,p);
            hit.transmitted=vec3f(0.);
        }
    }else if !bulb {
        let rim=smoothstep(.73,1.,max(abs(chart.x),abs(chart.y)));
        let film=rim*(.03+.14*lsNoise(p*174.));
        hit.transmitted*=1.-film;
        hit.emitted=film*vec3f(.037,.044,.048);
    }
    return hit;
}
fn unblocked(o:vec3f,d:vec3f,far:f32)->bool {
    return intersectMesh(o,d,.0000004,far,true).tri==0u;
}
fn toSky(o:vec3f,d:vec3f,far:f32)->vec3f {
    if o.z<1.61 || o.z>2.19 || abs(o.x)>.295 || o.y<.21 {
        return vec3f(f32(unblocked(o,d,far)));
    }
    var throughput=vec3f(1.);
    var start=.0000004;
    for(var step=0;step<4;step++){
        let h=intersectMesh(o,d,start,far,false);
        if h.tri==0u {return throughput;}
        let vertex=corner(Tree[h.tri].w);
        if vertex.p.w!=146. {return vec3f(0.);}
        let mu=saturate(abs(dot(d,vertex.n.xyz)));
        let path=inverseSqrt(1.-(1.-mu*mu)/(1.46*1.46));
        let f=.034966+.965034*pow(1.-mu,5.);
        throughput*=((1.-f)/(1.+f))*pow(CANOPY_TINT,vec3f(path));
        start=h.t+.000004;
    }
    return vec3f(0.);
}
fn cineIntersect(ray:CineRay,primary:bool)->CineVertex {
    var hit:CineVertex;
    hit.distance=50.;
    var h:MeshHit;
    if !noHull() {h=intersectMesh(ray.o,ray.d,ray.near,50.,false);}
    if h.tri==0u {
        hit.emitted=environment(ray,primary);
        return hit;
    }
    let av=Tree[h.tri];
    let bv=Tree[h.tri+1u];
    let cv=Tree[h.tri+2u];
    let a=corner(av.w);
    let b=corner(bv.w);
    let c=corner(cv.w);
    let ab=bitcast<vec3f>(bv.xyz)-bitcast<vec3f>(av.xyz);
    let ac=bitcast<vec3f>(cv.xyz)-bitcast<vec3f>(av.xyz);
    let w=vec3f(1.-h.uv.x-h.uv.y,h.uv);
    let p=bitcast<vec3f>(av.xyz)+ab*w.y+ac*w.z;
    let v= -ray.d;
    let ng=normalize(cross(ab,ac));
    hit.ng=select(-ng,ng,dot(ng,v)>0.);
    hit.p=p;hit.distance=h.t;
    hit.epsilon=.00000145*max(1.,max(cineEnergy(abs(p)),h.t));
    let chart=a.plate.xy*w.x+b.plate.xy*w.y+c.plate.xy*w.z;
    let paint=saturate(a.rgb.xyz*w.x+b.rgb.xyz*w.y+c.rgb.xyz*w.z);
    let code=floor(dot(vec3f(a.p.w,b.p.w,c.p.w),w)+.5);
    let kind=floor(dot(vec3f(a.n.w,b.n.w,c.n.w),w)+.5);
    let normal=normalize(a.n.xyz*w.x+b.n.xyz*w.y+c.n.xyz*w.z);
    if code==146. || kind==1. {
        hit.stock.normal=select(-normal,normal,dot(normal,hit.ng)>0.);
        return filmGlass(hit,ray,chart,kind==1.,primary);
    }
    if code==164. || code==165. {
        if primary || code==165. {hit.emitted=workRadiance(paint);}
        return hit;
    }
    if kind==2. || (kind==3. && code!=148.) {
        if channel>0 && channel<5 {return hit;}
        let pod=podBurner(p);
        if kind==2. || pod {
            hit.emitted=select(exhaustLight(p,v,paint,pod),bankedBurner(p),hangar);
        }else{
            hit.emitted=markerLight(p,paint,u32(code));
        }
        return hit;
    }
    let rest=a.p.xyz*w.x+b.p.xyz*w.y+c.p.xyz*w.z;
    let hinge=vec2f(a.rgb.w,a.plate.z);
    let side=select(-1.,1.,dot(direction(normal,hinge,rest.z),v)>=0.);
    let n=normal*side;
    let foot=rayFootprint(ray,h.t,hit.ng,ab,ac,a,b,c,n,side,primary);
    let finish=paintFitting(rest,n,hinge,chart,paint,code,kind,1.,foot);
    var stock=finish.metal;
    let nv=dot(stock.normal,v);
    if nv<.025 {
        stock.normal=normalize(stock.normal+v*(.025-nv));
        stock.tangent=raTangent(stock.normal,stock.tangent);
    }
    let pixel=.52*length(abs(foot.du)+abs(foot.dv));
    if code==147. {stock.base*=.12;stock.metal=0.;stock.rough=.138;}
    if code==155. {
        let d=abs(fract(chart.y*7.+.5)-.5);
        let line=mix(1.-smoothstep(.036,.097+pixel*7.,d),.117,smoothstep(.011,.033,pixel));
        stock.base=mix(stock.base,vec3f(.115,.191,.253),line*.135);
        stock.rough=.16;
    }
    if code==148. {
        let f=.036+.964*pow(1.-saturate(dot(stock.normal,v)),5.);
        hit.emitted=bus*instrument(chart,pixel,p.x>0.)*(1.-f);
        stock.rough=.117;stock.base=vec3f(.003,.008,.01);stock.metal=0.;
    }
    let isEnamel=code==59. || code==151. || code==156. || code==157. || code==161. || code==163. || code==158. || code==159. || code==166.;
    if isEnamel && stock.metal<.55 {
        hit.coat=select(.85,.95,code==157. || code==166.)*(1.-.45*smoothstep(.35,.68,stock.rough));
    }
    if stock.metal>.45 {
        let heatProx=smoothstep(.1,-1.7,rest.z)+.75*smoothstep(.65,1.25,abs(rest.x));
        let isHotPart=code==115. || code==119. || code==154.;
        let isBlued=code==160. || code==56. || code==153.;
        let temperNoise=lsNoise(rest*5.5+vec3f(hinge,0.));
        hit.oxideNm=98.+62.*saturate(heatProx*.65+.35*temperNoise)+select(0.,16.,isBlued);
        let baseGain=select(.08,.26,isBlued)+select(0.,.24,isHotPart)+.48*saturate(heatProx);
        hit.oxideGain=saturate(baseGain)*smoothstep(.45,.82,stock.metal);
    }
    hit.stock=stock;
    if channel>0 && channel<5 {
        switch channel {
          case 1:{hit.emitted=stock.base;}
          case 2:{hit.emitted=.5+.5*stock.normal;}
          case 3:{hit.emitted=vec3f(stock.rough);}
          default:{
            let lit=dot(sunDir,hit.ng)>0. && unblocked(p+hit.epsilon*hit.ng,sunDir,8.);
            hit.emitted=vec3f(stock.occlusion,f32(lit),0.);
          }
        }
        return hit;
    }
    hit.event=CINE_ALLOY;
    return hit;
}

fn clearcoatDirect(n:vec3f,v:vec3f,l:vec3f,energy:vec3f,coatStrength:f32)->vec3f {
    return pbr_clearcoat_direct(n,v,l,energy,coatStrength,.08);
}

fn directAlloy(hit:CineVertex,v:vec3f)->Alloy {
    var a=hit.stock;
    let nv=saturate(dot(a.normal,v));
    let msGain=Lens[17].x;
    let iriGain=Lens[17].y;
    if a.metal>.05 && (msGain>0. || iriGain>0.) {
        let ms=ggxMultiScatter(a.base,nv,a.rough,msGain*a.metal);
        let iri=oxideModulateF0(vec3f(1.),nv,hit.oxideNm,hit.oxideGain*iriGain);
        a.base=min(vec3f(1.85),a.base*ms*iri);
    }
    return a;
}

fn serviceLight(hit:CineVertex,a:Alloy,v:vec3f,u:vec2f)->vec3f {
    let p=hit.p;
    let bayId=select(select(0u,select(1u,2u,p.z>1.5),p.z>.5),3u,abs(p.x)>.9);
    let j=21u+3u*(2u*bayId+u32(p.x>0.));
    let rA=bitcast<vec4f>(Exposure[j]);
    let delta=rA.xyz-p;
    if dot(delta,delta)>.32*.32 || bus<=0. {return vec3f(0.);}
    let b=bitcast<vec4f>(Exposure[j+1u]);
    let c=bitcast<vec4f>(Exposure[j+2u]);
    let light=delta+b.xyz*(2.*u.x-1.)+c.xyz*(2.*u.y-1.);
    if dot(hit.ng,light)<=0. || dot(cross(b.xyz,c.xyz),delta)>=0. {return vec3f(0.);}
    let o=p+hit.ng*hit.epsilon;
    let d=p+light-o;
    if !unblocked(o,normalize(d),length(d)-hit.epsilon) {return vec3f(0.);}
    return metalRectangle(a,v,delta,b.xyz,c.xyz,workRadiance(vec3f(rA.w,b.w,c.w)));
}
fn bounceCard(hit:CineVertex,a:Alloy,v:vec3f,u:vec2f,center:vec3f,normal:vec3f,
              edge:vec3f,size:vec2f,source:vec3f,coatStrength:f32)->vec3f {
    let delta=center-hit.p;
    let inv=inverseSqrt(dot(delta,delta));
    let l=delta*inv;
    if dot(l,hit.ng)<=0. || dot(l,a.normal)<=0. {return vec3f(0.);}
    let face=normalize(normal);
    let incidence= -dot(l,face);
    if incidence<=0. {return vec3f(0.);}
    let ta=raTangent(face,edge);
    let tb=cross(face,ta);
    let extent=inv*size;
    let energy=(4.*extent.x*extent.y*incidence)*source;
    let projected=extent*sqrt(max(vec2f(0.),1.-pow(abs(vec2f(dot(l,ta),dot(l,tb))),vec2f(2.))));
    var rgb=metalStrip(a,v,l,energy,select(ta,tb,projected.y>projected.x),
                       max(projected.x,projected.y),min(projected.x,projected.y));
    if coatStrength>0. {
        let coatF=coatStrength*(.04+.96*pow(1.-saturate(dot(a.normal,v)),5.));
        rgb=rgb*(1.-coatF)+clearcoatDirect(a.normal,v,l,energy,coatStrength);
    }
    if cineEnergy(rgb)<.00002 {return vec3f(0.);}
    let xy=(2.*u-1.)*size;
    let o=hit.p+hit.ng*hit.epsilon;
    let d=center+ta*xy.x+tb*xy.y-o;
    if dot(d,hit.ng)<=0. {return vec3f(0.);}
    return rgb*toSky(o,normalize(d),length(d));
}
fn cineDirect(hit:CineVertex,v:vec3f,px:vec2u,index:u32,dim:u32,primary:bool)->CineLight {
    let p=hit.p;
    let o=p+hit.ng*hit.epsilon;
    let a=directAlloy(hit,v);
    let coatStrength=hit.coat*Lens[17].z;
    let coatF=coatStrength*(.04+.96*pow(1.-saturate(dot(a.normal,v)),5.));
    var light:CineLight;
    let sunScale=Lens[13].x;
    let duneLook=Lens[18].x;
    let customRadius=Lens[18].y;
    let u=cineRandom(px,index,dim);
    let defaultRadius=select(select(.045,.20,hangar),.036,!hangar && sunScale>1.05);
    let radius=select(defaultRadius,customRadius,!hangar && customRadius>0.);
    let l=normalize(sunDir+leaf_basis(sunDir)*vec3f(cineDisk(u)*radius,0.));
    if dot(hit.ng,l)>0. && dot(a.normal,sunDir)>0. {
        let solarTint=mix(vec3f(4.36,4.67,4.9),vec3f(4.92,4.72,4.35),duneLook);
        let energy=select(solarTint*sunScale,vec3f(2.24,2.41,2.69),hangar);
        let vis=toSky(o,l,8.);
        let baseSun=metalLight(a,v,sunDir,energy,radius)*(1.-coatF);
        let coatSun=clearcoatDirect(a.normal,v,l,energy,coatStrength);
        light.sharp+=(baseSun+coatSun)*vis;
    }
    let uv=cineRandom(px,index,dim+3u);
    light.sharp+=serviceLight(hit,a,v,uv)*(1.-coatF);
    let cabin=p.z>1.662 && p.z<2.111 && p.y>.25 && p.y<.682-.729*(p.z-1.692) && abs(p.x)<.19;
    if cabin {
        light.sharp+=.58*bus*cabinLights(a,v,p)*(1.-coatF);
    }
    let signX=select(-1.,1.,p.x>0.);
    if bus>0. && abs(p.z-1.049)<.24 && abs(abs(p.x)-.331)<.076 && p.y<.23 {
        let signBoost=Lens[14].z;
        let barSize=mix(vec2f(.027,.0056),vec2f(.036,.0068),saturate(signBoost-1.));
        light.sharp+=bounceCard(hit,a,v,uv,vec3f(.358*signX,.2065,1.049),
                       vec3f(-.25*signX,-1.,.19),vec3f(-.097*signX,.24,1.),
                       barSize,bus*signBoost*vec3f(34.,21.,10.),coatStrength);
    }
    if hangar {return light;}
    if abs(p.x)>.48 && p.z<.9 && p.z> -1.8 {
        let radial=vec3f(p.xy-vec2f(1.214*signX,-.033),0.);
        if dot(radial,radial)>.00001 {
            let flow=select(.78,.22+.92*Lens[10].x,flying);
            light.sharp+=bounceCard(hit,a,v,uv,vec3f(1.214*signX,-.033,-.81),
                        radial,vec3f(0.,0.,1.),vec2f(.29,.082),flow*vec3f(10.8,4.6,1.44),coatStrength);
        }
    }
    var pocket=1.;
    let pocketWidth=Lens[15].w;
    if pocketWidth>0. && Lens[14].w<1. {
        let pz=1.-smoothstep(.15,pocketWidth,abs(p.z-1.049));
        let py=1.-smoothstep(.17,.28,p.y);
        let px=smoothstep(.24,.30,abs(p.x));
        pocket=mix(1.,Lens[14].w,pz*py*px);
    }
    let rimScale=Lens[13].y;
    let broadScale=Lens[13].z;
    let cardBounce=select(Lens[13].w,1.,primary)*pocket;
    let rimWidth=mix(1.,.65,saturate(1.-rimScale));
    let driveScale=mix(1.,.88,saturate(1.-rimScale));
    let amber=cineRandom(px,index,dim+4u);
    for(var i=0u;i<2u;i++){
        let s=select(-1.,1.,i==1u);
        let rimGain=rimScale*cardBounce;
        if rimGain>0. {
            light.sharp+=bounceCard(hit,a,v,uv,vec3f(1.7*s,2.38,2.16),vec3f(-1.5*s,-2.,-1.),
                           vec3f(.3*s,0.,1.),vec2f(.54,.147*rimWidth),vec3f(4.2,6.1,7.5)*rimGain,coatStrength);
            light.sharp+=bounceCard(hit,a,v,vec2f(1.-uv.y,uv.x),vec3f(1.62*s,2.38,-.51),
                           vec3f(-1.42*s,-2.,1.69),vec3f(-.3*s,0.,1.),
                           vec2f(.45,.10*rimWidth),vec3f(3.1,4.65,6.7)*rimGain,coatStrength);
            light.sharp+=bounceCard(hit,a,v,amber,vec3f(1.12*s,1.61,1.07),vec3f(-.9*s,-1.25,.03),
                           vec3f(.7*s,-.43,-.57),vec2f(.23,.053*rimWidth),vec3f(14.,7.53,3.37)*rimGain,coatStrength);
            light.sharp+=bounceCard(hit,a,v,1.-amber,vec3f(.81*s,1.76,-1.53),
                           vec3f(-.43*s,-1.12,-.18),vec3f(.21*s,0.,1.),
                           vec2f(.44,.078*rimWidth),vec3f(2.71,3.49,4.1)*rimGain,coatStrength);
        }
        let broadGain=broadScale*cardBounce;
        if broadGain>0. {
            light.sharp+=bounceCard(hit,a,v,vec2f(uv.y,1.-uv.x),vec3f(1.82*s,1.05,2.73),
                           vec3f(-1.57*s,-.66,-.86),vec3f(0.,.38,1.),
                           vec2f(.59,.117),vec3f(3.21,4.66,6.03)*broadGain,coatStrength);
            light.sharp+=bounceCard(hit,a,v,1.-uv,vec3f(1.74*s,1.42,.54),
                           vec3f(-.456*s,-1.36,-.889),vec3f(.9*s,0.,-.87),
                           vec2f(.61,.145),vec3f(3.27,4.48,5.74)*broadGain,coatStrength);
        }
        if power>.001 {
            let driveBounce=select(max(.35,Lens[13].w),1.,primary);
            light.sharp+=bounceCard(hit,a,v,vec2f(amber.y,1.-amber.x),vec3f(.814*s,.625,-1.89),
                         vec3f(-.364*s,-.315,.66),vec3f(-.36*s,1.,.17),
                         vec2f(.17,.038),power*driveScale*driveBounce*vec3f(15.,8.4,3.42),coatStrength);
        }
    }
    return light;
}
