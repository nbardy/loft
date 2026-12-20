// Upgraded Cinema surface transport with:
//   - Lens[17].x: Multi-Scattering GGX energy compensation (Lazarov/Karis E + Turquin boost)
//   - Lens[17].y: Thin-Film Thermal Oxidation Iridescence (Belcour & Barla Airy phase)
//   - Lens[17].z: Dual-Lobe Dielectric Clearcoat over enamel & painted figures
//   - 64-byte CineRecord with persistent adaptive-sampling state.
const CINE_END=0u;
const CINE_ALLOY=1u;
const CINE_SHEET=2u;
struct CineRay { o:vec3f, d:vec3f, near:f32, width:f32, spread:f32 }
struct CineVertex {
    event:u32, p:vec3f, ng:vec3f, distance:f32, epsilon:f32,
    stock:Alloy, emitted:vec3f, reflected:f32, transmitted:vec3f, exitPoint:vec3f,
    coat:f32, oxideNm:f32, oxideGain:f32,
}
struct CineLight { sharp:vec3f, diffuse:vec3f, glossy:vec3f }
struct CineResult {
    direct:vec3f, diffuse:vec3f, glossy:vec3f,
    pigment:vec3f, metal:f32, geometry:vec4f, rough:f32, transmission:f32,
}
fn cineEnergy(v:vec3f)->f32 {return max(v.x,max(v.y,v.z));}
fn cineDisk(u:vec2f)->vec2f {
    let a=6.28318531*u.y;
    return sqrt(u.x)*vec2f(cos(a),sin(a));
}
fn cineFresnel(f0:vec3f,cosine:f32)->vec3f {
    return mix(f0,vec3f(1.),pow(saturate(1.-cosine),5.));
}

// Lazarov/Karis analytic directional albedo E(mu, rough) for GGX.
fn ggxEnvAlbedo(mu:f32,rough:f32)->f32 {
    let c0=vec4f(-1.,-.0275,-.572,.022);
    let c1=vec4f(1.,.0425,1.04,-.04);
    let r=clamp(rough,.02,1.)*c0+c1;
    let a004=min(r.x*r.x,exp2(-9.28*saturate(mu)))*r.x+r.y;
    let ab=vec2f(-1.04,1.04)*a004+r.zw;
    return clamp(ab.x+ab.y,.28,1.);
}
// Turquin multi-scattering GGX energy compensation factor (1 when gain==0).
fn ggxMultiScatter(f0:vec3f,mu:f32,rough:f32,gain:f32)->vec3f {
    if gain<=0. {return vec3f(1.);}
    let e=ggxEnvAlbedo(mu,rough);
    return min(vec3f(2.2),vec3f(1.)+f0*((1.-e)/e)*gain);
}
// Physical Airy thin-film interference for an n=2.15 thermal oxide layer on metal.
fn thinFilmTint(cosTheta:f32,thicknessNm:f32)->vec3f {
    let sin2t=max(0.,1.-cosTheta*cosTheta)/(2.15*2.15);
    let cosT=sqrt(max(.01,1.-sin2t));
    let opd=2.*2.15*thicknessNm*cosT;
    let phase=6.2831853*opd/vec3f(650.,530.,460.)+vec3f(3.14159265);
    return .5+.5*cos(phase);
}
fn oxideModulateF0(f0:vec3f,cosTheta:f32,oxideNm:f32,oxideGain:f32)->vec3f {
    if oxideGain<=0. || oxideNm<=0. {return f0;}
    let tint=thinFilmTint(cosTheta,oxideNm);
    // Restrained aerospace temper-film modulation (straw -> bronze -> gunmetal blue, never neon).
    return f0*mix(vec3f(1.),mix(vec3f(.86),vec3f(1.18),tint),saturate(oxideGain));
}

fn cineRandom(px:vec2u,index:u32,dim:u32)->vec2f {
    if dim<7u {return pmj_pair(px,index,dim);}
    let key=cinema_hash(px.x+65537u*px.y)^cinema_hash(index+12593u*dim);
    return (vec2f(vec2u(cinema_hash(key),cinema_hash(key^0xa917f01bu))>>vec2u(9u))+.5)/8388608.;
}
fn cineTrace(px:vec2u,index:u32,first:CineRay,depth:u32)->CineResult {
    var result:CineResult;
    var ray=first;
    var weight=vec3f(1.);
    var primary=true;
    var specular=false;
    var saved:CineRay;
    var savedWeight=vec3f(0.);
    let msGain=Lens[17].x;
    let iriGain=Lens[17].y;
    let coatGain=Lens[17].z;
    for(var branch=0u;branch<2u;branch++){
        if branch==1u {
            if cineEnergy(savedWeight)<=0. {break;}
            ray=saved;weight=savedWeight;specular=true;primary=false;
        }
        for(var bounce=branch;bounce<depth;bounce++){
            let hit=cineIntersect(ray,primary);
            let a=hit.stock;
            let v= -ray.d;
            if branch==0u && bounce==0u {
                result.geometry=vec4f(a.normal,hit.distance);
                result.pigment=a.base;
                result.metal=a.metal;
                result.rough=a.rough;
            }
            let emitted=weight*hit.emitted;
            if primary {result.direct+=emitted;}
            else if specular {result.glossy+=emitted;}
            else {result.diffuse+=emitted;}
            if hit.event==CINE_END {break;}

            let dim=2u+5u*bounce+41u*branch;
            let span=ray.width+hit.distance*ray.spread;
            let o=hit.p+hit.ng*hit.epsilon;
            let choose=cineRandom(px,index,dim+2u);
            if hit.event==CINE_SHEET {
                let reflected=CineRay(o,reflect(ray.d,a.normal),hit.epsilon*.15,span,ray.spread);
                let f=hit.reflected;
                if primary && bounce==0u {
                    saved=reflected;savedWeight=vec3f(f);
                    result.transmission=hit.transmitted.g;
                    weight*=hit.transmitted;
                }else if choose.x<f {
                    ray=reflected;
                    continue;
                }else {
                    weight*=hit.transmitted/max(.00001,1.-f);
                }
                ray=CineRay(hit.exitPoint,ray.d,hit.epsilon*.15,span,ray.spread);
                if cineEnergy(weight)<.0001 {break;}
                continue;
            }
            let lit=cineDirect(hit,v,px,index,dim,primary);
            if primary {
                result.direct+=weight*lit.sharp;
                result.diffuse+=weight*lit.diffuse;
                result.glossy+=weight*lit.glossy;
            }else{
                let energy=weight*(lit.sharp+lit.diffuse+lit.glossy);
                if specular {result.glossy+=energy;}
                else {result.diffuse+=energy;}
            }
            if bounce+1u>=depth {break;}
            let frameLocal=mat3x3f(a.tangent,cross(a.normal,a.tangent),a.normal);
            let wo=v*frameLocal;
            if wo.z<=0. {break;}
            let baseF0=mix(vec3f(.04),a.base,a.metal);
            let f0=oxideModulateF0(baseF0,wo.z,hit.oxideNm,hit.oxideGain*iriGain);
            let coatStrength=hit.coat*coatGain;
            let coatF=coatStrength*(.04+.96*pow(saturate(1.-wo.z),5.));
            let underAtten=1.-coatF;
            let fres=cineFresnel(f0,wo.z)*underAtten;
            let body=a.base*(1.-a.metal)*underAtten;
            let eCoat=coatF;
            let eGloss=cineEnergy(fres);
            let eDiff=cineEnergy(body*(1.-cineFresnel(baseF0,wo.z)));
            let eTot=max(.00001,eCoat+eGloss+eDiff);
            let pCoat=eCoat/eTot;
            let pGloss=eGloss/eTot;
            let uv=cineRandom(px,index,dim+1u);
            var wi:vec3f;
            var spread=ray.spread;
            var sampledSpec=true;
            if choose.x<pCoat {
                // Crisp dielectric clearcoat GGX lobe (rough = 0.08).
                let cAlpha=vec2f(.08*.08);
                let h=leaf_sample_axes(wo,cAlpha,uv);
                wi=reflect(-wo,h);
                if wi.z<=0. {break;}
                let lv=length(vec3f(cAlpha*wo.xy,wo.z));
                let li=length(vec3f(cAlpha*wi.xy,wi.z));
                let g=wi.z*(wo.z+lv)/max(1.e-10,wi.z*lv+wo.z*li);
                let fc=coatStrength*(.04+.96*pow(saturate(1.-dot(h,wo)),5.));
                weight*=vec3f(fc*(g/max(1.e-6,pCoat)));
                spread+=.003;
            }else if choose.x<pCoat+pGloss {
                let ratio=1.+a.aniso;
                let alpha=a.rough*a.rough*vec2f(1./ratio,ratio);
                let h=leaf_sample_axes(wo,alpha,uv);
                wi=reflect(-wo,h);
                if wi.z<=0. {break;}
                let lv=length(vec3f(alpha*wo.xy,wo.z));
                let li=length(vec3f(alpha*wi.xy,wi.z));
                let g=wi.z*(wo.z+lv)/max(1.e-10,wi.z*lv+wo.z*li);
                let fh=cineFresnel(oxideModulateF0(baseF0,dot(h,wo),hit.oxideNm,hit.oxideGain*iriGain),dot(h,wo));
                let ms=ggxMultiScatter(baseF0,wo.z,a.rough,msGain*a.metal);
                weight*=fh*ms*(underAtten*g/max(1.e-6,pGloss));
                spread+=.34*a.rough*a.rough;
            }else{
                sampledSpec=false;
                wi=vec3f(cineDisk(uv),sqrt(max(0.,1.-uv.x)));
                let h=normalize(wo+wi);
                let pDiff=max(1.e-6,1.-pCoat-pGloss);
                weight*=body*(1.-cineFresnel(baseF0,dot(h,wo)))/pDiff;
                spread+=.32;
            }
            let outDir=frameLocal*wi;
            if dot(hit.ng,outDir)<=0. {break;}
            if primary {primary=false;specular=sampledSpec;}
            ray=CineRay(o,outDir,hit.epsilon*.15,span,spread);
            if bounce>=2u {
                let survive=clamp(cineEnergy(weight),.05,.95);
                if choose.y>=survive {break;}
                weight/=survive;
            }
        }
    }
    return result;
}

struct CineRecord {
    d:vec3f, material:u32, s:vec3f, shape:u32, key:vec3f, depth:u32, state:vec4f,
}
fn cinePack(r:CineResult)->CineRecord {
    let material=pack4x8unorm(vec4f(sqrt(max(vec3f(0.),r.pigment)),r.metal));
    let shape=pack4x8unorm(vec4f(.5+.5*r.geometry.xyz,r.rough));
    let depth=(bitcast<u32>(r.geometry.w)&0xffffff00u)|u32(saturate(r.transmission)*255.+.5);
    return CineRecord(r.diffuse,material,r.glossy,shape,r.direct,depth,vec4f(0.));
}
