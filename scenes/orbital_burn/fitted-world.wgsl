// The hit is evaluated on the same indexed triangle as Live. Transform
// a projected ray differential back into its rest chart, including across
// a bowed fin. Using dP as dUV would rotate scratches when a hinge moves.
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
fn environment(ray:CineRay,primary:bool)->vec3f {
    if primary {
        if channel!=0 || (flying && instant<4.) {return vec3f(0.);}
        if hangar {return hangarSky(ray.d,0.);}
        var rgb=orbitRadiance(ray.d,0.,.57*ray.spread);
        let jet=Lens[10].x;
        if jet>0. {rgb+=jet*(plume(ray.d,-1.214)+plume(ray.d,1.214));}
        return rgb;
    }
    if hangar {return bay(ray.o,ray.d,min(.12,ray.spread));}
    // The traced cone sees the luminous planetary limb behind intervening
    // panels. Only the broad, unresolved sky is prefiltered here.
    let sky=orbitRadiance(ray.d,.055,min(.04,ray.spread));
    let low=saturate(dot(ray.d,planetAxis)*.62+.38);
    return sky+mix(vec3f(.018,.03,.039),vec3f(.126,.158,.164),low*low);
}
fn filmGlass(base:CineVertex,ray:CineRay,chart:vec2f,bulb:bool,primary:bool)->CineVertex {
    var hit=base;
    let p=hit.p;
    let v= -ray.d;
    var n=hit.ng;
    var thickness=.0011;
    var color=vec3f(.956,.981,.992);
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
    // Incoherent reflections from both faces of a thin sheet. The two
    // refractions restore the direction but leave a lateral displacement.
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
    if code==146. || kind==1. {return filmGlass(hit,ray,chart,kind==1.,primary);}
    if code==164. || code==165. {
        // The luminous face is explicitly sampled at the preceding
        // scatter. Suppress its duplicate ballistic endpoint.
        if primary || code==165. {hit.emitted=workRadiance(paint);}
        return hit;
    }
    if kind==2. || kind==3. {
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
    let normal=normalize(a.n.xyz*w.x+b.n.xyz*w.y+c.n.xyz*w.z);
    let side=select(-1.,1.,dot(direction(normal,hinge,rest.z),v)>=0.);
    let n=normal*side;
    let foot=rayFootprint(ray,h.t,hit.ng,ab,ac,a,b,c,n,side,primary);
    let finish=paintFitting(rest,n,hinge,chart,paint,code,kind,1.,foot);
    var stock=finish.metal;
    // Normal mapping must not invert a grazing ray. A backfacing smooth
    // normal on a beveled silhouette is pulled toward the geometric one.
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
        hit.emitted=bus*instrument(chart,pixel,p.x>0.)*.956;
        stock.rough=.117;stock.base=vec3f(.003,.008,.01);stock.metal=0.;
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

fn serviceLight(hit:CineVertex,v:vec3f,u:vec2f)->vec3f {
    let p=hit.p;
    let bayId=select(select(0u,select(1u,2u,p.z>1.5),p.z>.5),3u,abs(p.x)>.9);
    let j=21u+3u*(2u*bayId+u32(p.x>0.));
    let a=bitcast<vec4f>(Exposure[j]);
    let delta=a.xyz-p;
    if dot(delta,delta)>.32*.32 || bus<=0. {return vec3f(0.);}
    let b=bitcast<vec4f>(Exposure[j+1u]);
    let c=bitcast<vec4f>(Exposure[j+2u]);
    let light=delta+b.xyz*(2.*u.x-1.)+c.xyz*(2.*u.y-1.);
    if dot(hit.ng,light)<=0. || dot(cross(b.xyz,c.xyz),delta)>=0. {return vec3f(0.);}
    let o=p+hit.ng*hit.epsilon;
    let d=p+light-o;
    if !unblocked(o,normalize(d),length(d)-hit.epsilon) {return vec3f(0.);}
    return metalRectangle(hit.stock,v,delta,b.xyz,c.xyz,workRadiance(vec3f(a.w,b.w,c.w)));
}
// A fixed rectangular reflector in ship space. The short shadow ray
// stops at the sampled point. The anisotropic lobe integrates the
// unobstructed strip with its actual solid angle and projected axes.
fn bounceCard(hit:CineVertex,v:vec3f,u:vec2f,center:vec3f,normal:vec3f,
              edge:vec3f,size:vec2f,source:vec3f)->vec3f {
    let delta=center-hit.p;
    let inv=inverseSqrt(dot(delta,delta));
    let l=delta*inv;
    if dot(l,hit.ng)<=0. || dot(l,hit.stock.normal)<=0. {return vec3f(0.);}
    let face=normalize(normal);
    let incidence= -dot(l,face);
    if incidence<=0. {return vec3f(0.);}
    let a=raTangent(face,edge);
    let b=cross(face,a);
    let extent=inv*size;
    let energy=(4.*extent.x*extent.y*incidence)*source;
    let projected=extent*sqrt(max(vec2f(0.),1.-pow(abs(vec2f(dot(l,a),dot(l,b))),vec2f(2.))));
    let rgb=metalStrip(hit.stock,v,l,energy,select(a,b,projected.y>projected.x),
                       max(projected.x,projected.y),min(projected.x,projected.y));
    if cineEnergy(rgb)<.00002 {return vec3f(0.);}
    let xy=(2.*u-1.)*size;
    let o=hit.p+hit.ng*hit.epsilon;
    let d=center+a*xy.x+b*xy.y-o;
    if dot(d,hit.ng)<=0. || !unblocked(o,normalize(d),length(d)) {return vec3f(0.);}
    return rgb;
}
fn cineDirect(hit:CineVertex,v:vec3f,px:vec2u,index:u32,dim:u32,primary:bool)->CineLight {
    let p=hit.p;
    let o=p+hit.ng*hit.epsilon;
    let a=hit.stock;
    var light:CineLight;
    // Broaden the GGX half vector for the finite key. Trace visibility
    // across the source disk instead of multiplying by a baked AO field.
    let u=cineRandom(px,index,dim);
    let radius=select(.045,.20,hangar);
    let l=normalize(sunDir+leaf_basis(sunDir)*vec3f(cineDisk(u)*radius,0.));
    if dot(hit.ng,l)>0. && dot(a.normal,sunDir)>0. && unblocked(o,l,8.) {
        let energy=select(vec3f(4.36,4.67,4.9),vec3f(2.24,2.41,2.69),hangar);
        light.sharp+=metalLight(a,v,sunDir,energy,radius);
    }
    let uv=cineRandom(px,index,dim+3u);
    light.sharp+=serviceLight(hit,v,uv);
    let cabin=p.z>1.662 && p.z<2.111 && p.y>.25 && p.y<.682-.729*(p.z-1.692) && abs(p.x)<.19;
    if cabin {
        light.sharp+=.58*bus*cabinLights(a,v,p);
    }
    if hangar {return light;}
    // The neck and cowl see different parts of the same reflection as
    // the camera moves. Both port and starboard illuminate the centre.
    let amber=cineRandom(px,index,dim+4u);
    for(var i=0u;i<2u;i++){
        let s=select(-1.,1.,i==1u);
        light.sharp+=bounceCard(hit,v,uv,vec3f(1.7*s,2.38,2.16),vec3f(-1.5*s,-2.,-1.),
                       vec3f(.3*s,0.,1.),vec2f(.54,.147),vec3f(4.2,6.1,7.5));
        light.sharp+=bounceCard(hit,v,vec2f(1.-uv.y,uv.x),vec3f(1.62*s,2.38,-.51),
                       vec3f(-1.42*s,-2.,1.69),vec3f(-.3*s,0.,1.),
                       vec2f(.45,.10),vec3f(3.1,4.65,6.7));
        light.sharp+=bounceCard(hit,v,amber,vec3f(1.12*s,1.61,1.07),vec3f(-.9*s,-1.25,.03),
                       vec3f(.7*s,-.43,-.57),vec2f(.23,.053),vec3f(14.,7.53,3.37));
        if power>.001 {
            light.sharp+=bounceCard(hit,v,vec2f(amber.y,1.-amber.x),vec3f(.814*s,.625,-1.89),
                         vec3f(-.364*s,-.315,.66),vec3f(-.36*s,1.,.17),
                         vec2f(.17,.038),power*vec3f(15.,8.4,3.42));
        }
    }
    return light;
}
