// RGB translation of PBRT-v4's diffuse transmission, ConductorBxDF, and
// TrowbridgeReitzDistribution from src/pbrt/bxdfs.h and src/pbrt/util/scattering.h
// at 20e41fd83789f12550e2c31b2047898c9e20e46c. Copyright(c) 1998-2020
// Matt Pharr, Wenzel Jakob, and Greg Humphreys, Apache-2.0 (see pbrt_v4_ref.wgsl).
// This scene supplies the mixture weights, RGB optical constants, participating
// medium, equiangular proposal and two-technique light selection. Each term
// carries its own sampling density. All radiance is scene-linear, distances in m.

fn pathHash(input:u32) -> u32 {
    let state = input*747796405u+2891336453u;
    let word = ((state >> ((state >> 28u)+4u)) ^ state)*277803737u;
    return (word >> 22u)^word;
}

fn pathPixelKey(pixel:vec2u,realization:u32) -> u32 {
    return pathHash(realization ^ pathHash(pixel.x^pathHash(pixel.y)));
}

fn pathRotation(key:u32) -> vec2f {
    // Two exactly representable [0,1) f32 offsets, constant across a prefix.
    let words=vec2u(pathHash(key^0x5cbfa9b3u),pathHash(key^0x8b21ac45u));
    return vec2f(words>>vec2u(8u))*(1.0/16777216.0);
}

fn pathRandom(state:ptr<function,u32>) -> f32 {
    *state = *state*747796405u+2891336453u;
    let word = ((*state >> ((*state >> 28u)+4u)) ^ *state)*277803737u;
    return min(f32((word >> 22u)^word) * PBRT_UINT_SCALE,PBRT_ONE_MINUS_EPSILON);
}

fn pathRand2(state:ptr<function,u32>) -> vec2f {
    let x = pathRandom(state);
    return vec2f(x,pathRandom(state));
}

// The scene's mist has compact support, so escaping rays transmit a finite sky.
// Inside the sphere sigma_t never exceeds 0.085/m. Sampling a higher majorant
// (1/m) costs a few cheap density evaluations and reduces transmittance variance.
const PATH_MIST_RADIUS = 2.5;
const PATH_MIST_G = 0.28;
const PATH_MIST_ALBEDO = 0.78;
fn pathMediumInterval(ro:vec3f,rd:vec3f,tMax:f32) -> vec2f {
    let delta = LIGHT_POS-ro;
    let center = dot(delta,rd);
    let off = delta-rd*center;
    let disc = PATH_MIST_RADIUS*PATH_MIST_RADIUS-dot(off,off);
    if disc <= 0.0 { return vec2f(0); }
    let h = sqrt(disc);
    return vec2f(max(0.0,center-h),min(tMax,center+h));
}

fn pathExtinction(p:vec3f) -> f32 {
    let delta = (p-LIGHT_POS)/PATH_MIST_RADIUS;
    return 0.085*max(0.0,1.0-dot(delta,delta));
}

fn pathTransmittance(ro:vec3f,rd:vec3f,tMax:f32,state:ptr<function,u32>) -> f32 {
    let interval = pathMediumInterval(ro,rd,tMax);
    var t = interval.x;
    var trans = 1.0;
    while t < interval.y {
        t += pbrtMajorantStep(pathRandom(state),1.0);
        if t >= interval.y { break; }
        trans *= pbrtRatioWeight(pathExtinction(ro+rd*t),1.0);
    }
    return trans;
}

// Uniform over the flame's enclosing sphere. Rays outside the flame's
// silhouette contribute zero; rejection would change this proposal's PDF.
fn pathLampSolidAngle(p:vec3f) -> f32 {
    let delta = LIGHT_POS-p;
    let s2 = LIGHT_RADIUS*LIGHT_RADIUS/max(dot(delta,delta),1e-18);
    if s2 >= 1.0 { return 4.0*PBRT_PI; }
    // Stable evaluation of 1 - sqrt(1 - s2) for distant hits.
    return 2.0*PBRT_PI*s2/(1.0+sqrt(1.0-s2));
}

fn pathCone(axis:vec3f,solidAngle:f32,u:vec2f) -> vec3f {
    let y = u.x*solidAngle/(2.0*PBRT_PI);
    let radial = sqrt(max(0.0,y*(2.0-y)));
    let phi = 2.0*PBRT_PI*u.y;
    return pbrtFrame(axis)*vec3f(radial*cos(phi),radial*sin(phi),1.0-y);
}

fn pathLampDirection(p:vec3f,u:vec2f) -> vec3f {
    let delta = LIGHT_POS-p;
    if dot(delta,delta)<=LIGHT_RADIUS*LIGHT_RADIUS {
        return pathCone(vec3f(0,1,0),4.0*PBRT_PI,u);
    }
    return pathCone(normalize(delta),pathLampSolidAngle(p),u);
}

fn pathLampPdf(p:vec3f,wi:vec3f) -> f32 {
    let delta = LIGHT_POS-p;
    if dot(delta,delta)>LIGHT_RADIUS*LIGHT_RADIUS {
        let across = cross(delta,wi);
        if dot(delta,wi)<=0.0 || dot(across,across)>LIGHT_RADIUS*LIGHT_RADIUS { return 0.0; }
    }
    return 1.0/pathLampSolidAngle(p);
}

// The Apex renderer asks for untonemapped single scattering and transmittance.
// pathRadiance integrates further orders by continuing from sampled medium vertices.
fn pathMist(ro:vec3f,rd:vec3f,tMax:f32,pixel:vec2u,sampleIndex:u32) -> vec4f {
    let interval = pathMediumInterval(ro,rd,tMax);
    if interval.y <= interval.x { return vec4f(0,0,0,1); }
    var state = pathHash(pixel.x ^ pathHash(pixel.y) ^ pathHash(sampleIndex));
    let u = pbrtPMJ(pixel,sampleIndex);
    let event = pbrtEquiangular(ro,rd,LIGHT_POS,interval.x,interval.y,u.x);
    let p = ro+rd*event.x;
    let wi = pathLampDirection(p,vec2f(u.y,pathRandom(&state)));
    let lightHit = trace(p,wi);
    var scatter = vec3f(0);
    if lightHit.id == 5u {
        let tEye = pathTransmittance(ro,rd,event.x,&state);
        let tLight = pathTransmittance(p,wi,lightHit.t,&state);
        let weighted = tEye*tLight*PATH_MIST_ALBEDO*pathExtinction(p)/event.y;
        let emission = flameLe(p+wi*lightHit.t);
        scatter = weighted*pbrtHG(dot(-rd,wi),PATH_MIST_G)*pathLampSolidAngle(p)*emission;
    }
    return vec4f(scatter,pathTransmittance(ro,rd,tMax,&state));
}

// Shared perceptual roughness is mapped to a microfacet slope BEFORE invoking
// PBRT's distribution. PBRT also permits callers to provide alpha directly.
fn pathAlpha(s:Surface) -> vec2f {
    let a = max(0.016,s.rough*s.rough);
    return a*select(vec2f(1),vec2f(1.8,1.0/1.8),s.id==6u);
}

fn pathShadingFrame(s:Surface) -> mat3x3f {
    if s.id==6u {
        let tangent = cross(vec3f(0,1,0),s.n);
        if dot(tangent,tangent)>1e-8 {
            let x = normalize(tangent);
            return mat3x3f(x,cross(s.n,x),s.n);
        }
    }
    return pbrtFrame(s.n);
}

fn pathLambda(w:vec3f,alpha:vec2f) -> f32 {
    let a = alpha*w.xy;
    return 0.5*(sqrt(1.0+dot(a,a)/(w.z*w.z))-1.0);
}

fn pathGGXD(wm:vec3f,alpha:vec2f) -> f32 {
    let m = vec3f(wm.xy/alpha,wm.z);
    let len2 = dot(m,m);
    return 1.0/(PBRT_PI*alpha.x*alpha.y*len2*len2);
}

// Real arithmetic form of PBRT FrComplex. For the scene swatch eta=1 and
// k=2*sqrt(R0/(1-R0)), preserving its normal-incidence RGB reflectance.
fn pathConductor(c:f32,r0:vec3f) -> vec3f {
    let c2 = c*c;
    let sin2 = 1.0-c2;
    let k2 = 4.0*r0/max(vec3f(1e-6),1.0-r0);
    let t = vec3f(c2)-k2;
    let a2pb2 = sqrt(t*t+4.0*k2);
    let a = sqrt(max(vec3f(0),0.5*(a2pb2+t)));
    let cp = 2.0*c*a;
    let pair = a2pb2+c2;
    let rs = (pair-cp)/max(vec3f(1e-15),pair+cp);
    let p = c2*a2pb2+sin2*sin2;
    let q = cp*sin2;
    return 0.5*rs*(1.0+(p-q)/max(vec3f(1e-15),p+q));
}

fn pathSpecWeight(s:Surface) -> f32 {
    return mix(select(0.12,0.28,s.id==1u),1.0,s.metal);
}

fn pathTransmission(s:Surface) -> f32 {
    return select(0.0,0.36,s.id==2u);
}

// RGB f * abs(n dot wi), w = pdf per steradian; includes both leaf hemispheres.
fn pathBSDF(s:Surface,wo:vec3f,wi:vec3f) -> vec4f {
    let frame = transpose(pathShadingFrame(s));
    let v = frame*wo;
    let l = frame*wi;
    let spec = pathSpecWeight(s);
    let trans = pathTransmission(s);
    if v.z <= 0.0 || l.z*dot(s.gn,wi)<=0.0 { return vec4f(0); }
    if l.z < 0.0 {
        let pdf = (1.0-spec)*trans*abs(l.z)*PBRT_INV_PI;
        return vec4f(s.base*pdf,pdf);
    }
    let lambert = (1.0-spec)*(1.0-trans)*l.z*PBRT_INV_PI;
    let wm = normalize(l+v);
    let alpha = pathAlpha(s);
    let d = pathGGXD(wm,alpha);
    let lv = pathLambda(v,alpha);
    let g = 1.0/(1.0+lv+pathLambda(l,alpha));
    let specPdf = d/(4.0*v.z*(1.0+lv));
    let r0 = mix(vec3f(0.04),s.base,s.metal);
    let f = pathConductor(clamp(dot(wm,v),0.0,1.0),r0);
    return vec4f(lambert*s.base+spec*(d*g/(4.0*v.z))*f,lambert+spec*specPdf);
}

// TrowbridgeReitzDistribution::Sample_wm, using SampleUniformDiskPolar.
fn pathSampleBSDF(s:Surface,wo:vec3f,choice:f32,u:vec2f) -> vec3f {
    let frame = pathShadingFrame(s);
    let radius = sqrt(u.x);
    let phi = 2.0*PBRT_PI*u.y;
    var disk = radius*vec2f(cos(phi),sin(phi));
    let spec = pathSpecWeight(s);
    if choice < spec {
        let alpha = pathAlpha(s);
        let w = transpose(frame)*wo;
        let wh = normalize(vec3f(alpha*w.xy,w.z));
        var t1 = vec3f(1,0,0);
        if wh.z < 0.99999 { t1 = normalize(cross(vec3f(0,0,1),wh)); }
        let t2 = cross(wh,t1);
        disk.y = mix(sqrt(max(0.0,1.0-disk.x*disk.x)),disk.y,(1.0+wh.z)*0.5);
        let nh = disk.x*t1+disk.y*t2+sqrt(max(0.0,1.0-dot(disk,disk)))*wh;
        let wm = normalize(vec3f(alpha*nh.xy,max(1e-6,nh.z)));
        let wi = reflect(-w,wm);
        // Rejected visible-normal reflections are null samples. A leaf's
        // diffuse transmission lobe must not accidentally accept these.
        if wi.z <= 0.0 { return vec3f(0); }
        return frame*wi;
    }
    let otherSide = choice-spec < (1.0-spec)*pathTransmission(s);
    let z = sqrt(max(0.0,1.0-u.x));
    return frame*vec3f(disk,select(z,-z,otherSide));
}

fn pathOffset(s:Surface,d:vec3f) -> vec3f {
    return s.p+s.gn*select(-0.0008,0.0008,dot(s.gn,d)>=0.0);
}

fn pathRadiance(rayOrigin:vec3f,rayDirection:vec3f,key:u32,sampleIndex:u32) -> vec3f {
    // The variable-length random walk has a separate per-sample stream.
    var state = pathHash(pathHash(key^0xf1de3419u)^pathHash(sampleIndex));
    var ro = rayOrigin;
    var rd = rayDirection;
    var beta = vec3f(1);
    var result = vec3f(0);
    var previousPdf = 0.0;
    var previousVertex = rayOrigin;
    var bounce = 0u;
    loop {
        let hit = trace(ro,rd);
        let segmentEnd = select(hit.t,1e20,hit.id==0u);
        let interval = pathMediumInterval(ro,rd,segmentEnd);
        let mediumLength = max(0.0,interval.y-interval.x);
        let q = 1.0-exp(-0.045*mediumLength);
        let scatter = pathRandom(&state)<q;
        let wo = -rd;
        var p:vec3f;
        var s:Surface;
        if scatter {
            let event = pbrtEquiangular(ro,rd,LIGHT_POS,interval.x,interval.y,pathRandom(&state));
            p = ro+rd*event.x;
            beta *= pathTransmittance(ro,rd,event.x,&state)*PATH_MIST_ALBEDO*pathExtinction(p)/(q*event.y);
        } else {
            beta *= pathTransmittance(ro,rd,segmentEnd,&state)/(1.0-q);
            if hit.id==0u {
                var w = 1.0;
                if bounce!=0u { w = pbrtPowerHeuristic(1.0,previousPdf,1.0,pathEnvironmentPdf(rd)*0.5); }
                result += beta*sky(rd)*w;
                break;
            }
            if hit.id==5u {
                var w = 1.0;
                // The NEE cone was constructed at the previous vertex. ro may
                // be epsilon-offset from it to suppress self-intersection.
                if bounce!=0u { w = pbrtPowerHeuristic(1.0,previousPdf,1.0,0.5*pathLampPdf(previousVertex,rd)); }
                result += beta*flameLe(ro+rd*hit.t)*w;
                break;
            }
            p = ro+rd*hit.t;
            s = surface(p,rd,hit);
        }

        // Sample one light, with matching selection probabilities on emitter hits.
        // Pad each vertex with a separately scrambled AND rotated Sobol pair.
        // Rotations must be shared by a sample prefix, but independent of the
        // camera translation and the walk that decided whether this vertex exists.
        let vertexKey=pathHash(pathHash(key^0x8f1d36a7u)+bounce);
        let sobol=vec2f(pbrtSobol(sampleIndex,0u,pathHash(vertexKey^0x1107a47du)),
                        pbrtSobol(sampleIndex,1u,pathHash(vertexKey^0xfd62be51u)));
        let u=fract(sobol+pathRotation(vertexKey^0x2b4eca9fu));
        let lamp = pathRandom(&state)<0.5;
        var wi:vec3f;
        var lightPdf:f32;
        if lamp {
            wi = pathLampDirection(p,u);
            lightPdf = 0.5/pathLampSolidAngle(p);
        } else {
            wi = pathEnvironmentDirection(u);
            lightPdf = 0.5*pathEnvironmentPdf(wi);
        }
        var shadowOrigin = p;
        var bs:vec4f;
        if scatter {
            bs = vec4f(pbrtHG(dot(wo,wi),PATH_MIST_G));
        } else {
            bs = pathBSDF(s,wo,wi);
            shadowOrigin = pathOffset(s,wi);
        }
        if bs.w > 0.0 {
            let shadow = trace(shadowOrigin,wi);
            if (lamp && shadow.id==5u) || (!lamp && shadow.id==0u) {
                var incident:vec3f;
                if lamp { incident = flameLe(shadowOrigin+wi*shadow.t); }
                else { incident = sky(wi); }
                let end = select(shadow.t,1e20,shadow.id==0u);
                let tr = pathTransmittance(shadowOrigin,wi,end,&state);
                let mis = pbrtPowerHeuristic(1.0,lightPdf,1.0,bs.w);
                result += beta*bs.rgb*incident*(tr*mis/lightPdf);
            }
        }

        previousVertex = p;
        if scatter {
            let phase = pbrtSampleHG(wo,PATH_MIST_G,pathRand2(&state));
            rd = phase.xyz;
            previousPdf = phase.w;
            ro = p;
        } else {
            let choose = pathRandom(&state);
            let sample = pathRand2(&state);
            rd = pathSampleBSDF(s,wo,choose,sample);
            if dot(rd,rd)==0.0 { break; }
            let step = pathBSDF(s,wo,rd);
            if step.w<=0.0 { break; }
            previousPdf = step.w;
            beta *= step.rgb/step.w;
            ro = pathOffset(s,rd);
        }
        let energy = max(beta.r,max(beta.g,beta.b));
        if energy<=0.0 { break; }
        bounce++;
        // No hard bounce cutoff. Roulette and reciprocal reweighting retain
        // every scattering order, including repeated surface and medium events.
        if bounce>=3u {
            let survival = min(0.95,energy);
            if pathRandom(&state)>=survival { break; }
            beta /= survival;
        }
    }
    return result;
}

// Half of the sky proposal follows the gallery's broad northern opening.
fn pathEnvironmentDirection(u:vec2f) -> vec3f {
    let key = normalize(vec3f(-0.68,0.86,0.49));
    if u.x<0.5 {
        return pathCone(key,2.0*PBRT_PI*(1.0-0.74),vec2f(2.0*u.x,u.y));
    }
    return pathCone(vec3f(0,1,0),4.0*PBRT_PI,vec2f(2.0*u.x-1.0,u.y));
}

fn pathEnvironmentPdf(wi:vec3f) -> f32 {
    let inCone = dot(wi,normalize(vec3f(-0.68,0.86,0.49)))>=0.74;
    return 0.125*PBRT_INV_PI + select(0.0,0.5/(2.0*PBRT_PI*(1.0-0.74)),inCone);
}
