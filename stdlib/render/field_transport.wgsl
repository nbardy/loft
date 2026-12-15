// A single environment supplies visible radiance, diffuse irradiance and reflections.
// The broad kicker is separate so a portrait can flag its hair light.
struct FieldLight {
    key:vec3f, width:f32, back:vec3f, backColor:vec3f, diffuse:vec3f, specular:vec3f
}
fn fieldSurface(region:f32)->bool {return region!=0.;}
fn fieldRoll()->f32 {return lensSettings().y;}
fn fieldGain()->f32 {return exp2(lensSettings().x);}
fn sunRay()->vec3f {
    let a=frameRig().y;
    let h=lensSettings().w;
    return vec3f(sin(a)*cos(h),sin(h),cos(a)*cos(h));
}
// Private storage lasts one fragment invocation. Only the interactive
// tier can carry a fully clear pair of cones to a neighboring sample.
// The default zero reach makes the first hit a mandatory fresh query.
struct ClearReceiver {
    origin:vec3f, reach:f32, geometric:vec3f, id:f32, shaded:vec3f, rough:f32,
    view:vec3f, fp:f32, key:vec3f, width:f32, back:vec3f, ao:f32, motion:f32
}
var<private> receiver:ClearReceiver;
// A material may need visibility for transmission even when N.L <= 0.
// The default is conservative. Animated occluders invalidate shared cones.
var<private> opaqueKey:bool;
// Static fields leave this at zero. For animated blockers set it before
// lighting so the absolute change bounds displacement in model units.
var<private> fieldMotion:f32;
const maxLightShift=.00065;
fn nearbyDirection(a:vec3f,b:vec3f,tolerance:f32)->bool {
    return dot(a-b,a-b)<sq(tolerance);
}
// Use the camera's origin-centered sphere only when it encloses every
// blocker. Zero leaves unbounded fields on the full walk. The cone clears
// the scene after the larger root of |p+t*l|^2=(radius+spread*t)^2.
// Include the maximum reflection hit tolerance, even on the final step.
fn fieldExit(p:vec3f,l:vec3f,spread:f32,limit:f32,pad:f32)->f32 {
    if fieldRadius<=0. || spread>=1. {return limit;}
    let radius=fieldRadius+pad;
    let a=1.-spread*spread;
    let b=dot(p,l)-radius*spread;
    let c=dot(p,p)-radius*radius;
    return min(limit,(sqrt(max(0.,b*b-a*c))-b)/a);
}
// X is the original visibility integral. Y estimates spare clearance
// along a fully traversed, unoccluded path. A penumbra, contact or
// exhausted step budget always requires another visibility query.
fn fieldCone(p:vec3f,l:vec3f,source:f32,maxSteps:i32,measure:bool)->vec2f {
    var vis=1.;
    var t=.0028;
    var previous=0.;
    var reach=.0035;
    let tier=select(0,filmTier(),frameRig().x==0.);
    let limit=maxSteps+select(0,filmExtraSteps,tier==2);
    var end=4.8;
    if tier>0 {
        // A reused clear path must also enclose the neighboring receiver
        // and its light-direction uncertainty beyond the final probe.
        let spread=source+select(0.,maxLightShift,measure);
        end=fieldExit(p,l,spread,end,select(.0027,reach,measure));
    }
    for(var i=0;i<limit && t<=end;i++){
        let probe=field(p+l*t);
        let d=probe.x;
        // A skipped object's acceleration bound can advance a ray. Treating
        // that empty space as a penumbra occluder leaves stripes on flat decks.
        if fieldSurface(probe.y) {vis=min(vis,d/(source*t));}
        let stride=max(.0016,.76*d);
        if measure {
            // Reserve the worst source shift and half of each adjacent
            // interval for distance and cone growth between probe centers.
            let spread=source+maxLightShift;
            // There is no next probe beyond the trace limit, so the last
            // sample must cover the entire remaining interval on its own.
            let forward=select(.5*stride,end-t,t+stride>end);
            let gap=d-t*spread-(1.+spread)*max(.5*previous,forward);
            reach=min(reach,gap);
            previous=stride;
        }
        t+=stride;
        if vis<.006 {break;}
    }
    return vec2f(smoothstep(0.,1.,vis),select(0.,reach,measure && t>end && vis>=1.));
}
fn fieldVisibility(p:vec3f,l:vec3f,source:f32,maxSteps:i32)->f32 {
    return fieldCone(p,l,source,maxSteps,false).x;
}
fn fieldFresnel(c:Coat,v:vec3f)->vec3f {
    let f0=mix(vec3f(.039),c.color,c.metal);
    return mix(f0,max(vec3f(1.-c.rough),f0),pow(1.-saturate(dot(c.n,v)),5.));
}
// One-sided rectangular strips in field space. Supply orthogonal half
// vectors with cross(halfLength,halfWidth) pointing out of the luminous
// face. Radiance is per unit projected solid angle, not total lamp power.
struct FieldStrip {
    center:vec3f, halfLength:vec3f, halfWidth:vec3f, radiance:vec3f
}
// Set these for each shutter sample. Zero count preserves existing rigs.
var<private> fieldStrips:array<FieldStrip,4>;
var<private> fieldStripCount:i32;
var<private> fieldStripSamples:i32;
var<private> fieldStripShadows:bool;
var<private> fieldStripBounce:bool;

// Test only the open segment from a normal-biased origin to this cell.
// A region-zero bound can shorten a step but never represents a blocker.
// An unresolved segment gets no light, even at grazing incidence.
fn fieldStripVisibility(origin:vec3f,endpoint:vec3f)->f32 {
    let delta=endpoint-origin;
    let distance=length(delta);
    let ray=delta/max(distance,1.e-8);
    let end=fieldExit(origin,ray,0.,distance-.0004,.00035);
    var t=.0004;
    for(var i=0;i<48 && t<end;i++){
        let probe=field(origin+t*ray);
        if fieldSurface(probe.y) && probe.x<.00035 {return 0.;}
        t+=max(.00025,.74*probe.x);
    }
    return select(0.,1.,t>=end);
}

// Differentiate normalize(v + normalize(source-p)) along both cell axes.
// Project onto the shading tangent plane. Unlike a circular cone this
// retains both orientation and foreshortening as the receiver moves.
fn fieldStripAxis(edge:vec3f,l:vec3f,h:vec3f,n:vec3f)->vec3f {
    let projected=edge-l*dot(l,edge);
    let dh=projected-h*dot(h,projected);
    return dh-n*dot(n,dh);
}
fn fieldStripLight(p:vec3f,n:vec3f,v:vec3f,c:Coat,samples:i32)->vec3f {
    let nv=dot(c.n,v);
    if nv<=0. {return vec3f(0.);}
    let taps=clamp(samples,1,8);
    let alpha2=sq(max(.002,sq(c.rough)));
    let gv=sqrt(alpha2+(1.-alpha2)*nv*nv);
    let f0=mix(vec3f(.039),c.color,c.metal);
    var total=vec3f(0.);
    for(var j=0;j<min(fieldStripCount,4);j++){
        let lamp=fieldStrips[j];
        let a=lamp.halfLength/f32(taps);
        let b=lamp.halfWidth;
        let area=4.*cross(a,b);
        let face=dot(area,p-lamp.center);
        if face<=0. || all(lamp.radiance<=vec3f(0.)) {continue;}
        for(var k=0;k<taps;k++){
            let targetPoint=lamp.center+f32(2*k+1-taps)*a;
            let d=targetPoint-p;
            let d2=dot(d,d);
            if d2<1.e-8 || dot(n,d)<=0. {continue;}
            let inv=inverseSqrt(d2);
            let l=d*inv;
            let nl=dot(c.n,l);
            if nl<=0. {continue;}
            if fieldStripShadows && fieldStripVisibility(p+.003*n,targetPoint)==0. {continue;}
            // Midpoint quadrature of cos(theta_light) dA / distance².
            let omega=face*inv*inv*inv;
            let ih=inverseSqrt(max(dot(v+l,v+l),1.e-10));
            let h=(v+l)*ih;
            let x=fieldStripAxis(a,l,h,c.n)*(inv*ih);
            let y=fieldStripAxis(b,l,h,c.n)*(inv*ih);
            // GGX as in ggx_strip_dv, with both projected half axes.
            // C = alpha² I + xxᵀ + yyᵀ. Expand det(C) and hᵀadj(C)h
            // as sums of squares to stay positive for nearly parallel axes.
            let det=alpha2*(alpha2+dot(x,x)+dot(y,y))+sq(dot(c.n,cross(x,y)));
            let z=dot(c.n,h);
            let across=cross(c.n,h);
            let q=z*z+(alpha2*dot(across,across)+sq(dot(across,x))+sq(dot(across,y)))/det;
            let gl=sqrt(alpha2+(1.-alpha2)*nl*nl);
            let dv=.5/(sqrt(det)*q*q*max(1.e-8,nl*gv+nv*gl));
            let f=mix(f0,vec3f(1.),pow(1.-saturate(dot(v,h)),5.));
            let diffuse=c.color*(1.-c.metal)*(1.-f);
            total+=lamp.radiance*(omega*nl*.318309886)*(diffuse+dv*f);
        }
    }
    return total;
}

// Keep the second receiver for the same strip integrator as the primary.
// Read it only for a nonzero reflection weight in this shutter sample.
struct StripReceiver { p:vec3f, n:vec3f, coat:Coat }
var<private> reflectedReceiver:StripReceiver;
// One actual field intersection along the reflected ray. Increase its
// footprint with travel, and let coarse surfaces converge to sky irradiance.
// RGB is the hit radiance; alpha is the weight in the environment integral.
fn fieldReflection(o:vec3f,r:vec3f,fp:f32,rough:f32,l:vec3f)->vec4f {
    var t=.003;
    let tier=select(0,filmTier(),frameRig().x==0.);
    let limit=52+select(0,filmExtraSteps,tier==2);
    var end=3.8;
    if tier>0 {end=fieldExit(o,r,0.,end,.0027);}
    for(var i=0;i<limit && t<=end;i++){
        let q=o+t*r;
        let hit=field(q);
        let footprint=fp+t*sq(rough)*.31;
        let stepSize=clamp(.16*footprint,.00035,.0027);
        if hit.x<stepSize && fieldSurface(hit.y) {
            let b=vec2f(stepSize,-stepSize);
            let g=b.xyy*field(q+b.xyy).x+b.yyx*field(q+b.yyx).x
                 +b.yxy*field(q+b.yxy).x+b.xxx*field(q+b.xxx).x;
            let n=g*inverseSqrt(max(dot(g,g),1.e-24));
            let mat=pigment(q,n,-r,hit.y,footprint);
            if fieldStripCount>0 && fieldStripBounce {
                reflectedReceiver=StripReceiver(q,n,mat);
            }
            // A reflected surface can face the planet while the first faces space.
            // Close the second hit on the world, without another recursive ray.
            let film=filmTier()>0 && frameRig().x==0.;
            let lights=fieldLight(select(n,mat.n,film),reflect(r,mat.n),mat.rough);
            var energy=0.;
            var sun=vec3f(0.);
            if dot(mat.n,l)>0. || (film && !opaqueKey) {
                let steps=select(14,24,film && filmTier()==2 && rough<.32);
                energy=fieldVisibility(q+.004*n,l,lights.width+.06,steps);
                if energy>0. {sun=direct(mat,-r,l,lights.width*.54+rough*.14)*lights.key*energy;}
            }
            var f=mix(vec3f(.039),mat.color,mat.metal);
            var fill=vec3f(0.);
            if film {
                // localRadiance corrects the analytic hemisphere. Use the
                // same normal and Fresnel, and unit AO on this second hit:
                // its cached diffuse integral already includes occlusion.
                f=fieldFresnel(mat,-r);
                fill=localRadiance(q,-r,mat,hit.y,l,energy,1.);
            }
            let diffuse=lights.diffuse*mat.color*(1.-mat.metal)*(1.-f);
            let specular=lights.specular*f*(1.-.67*mat.rough);
            let secondary=mat.glow+diffuse+specular+sun+fill;
            return vec4f(min(secondary,vec3f(12.)),1./(1.+footprint*16.));
        }
        t+=max(hit.x,.25*stepSize)*.74;
    }
    return vec4f(0.);
}
fn lighting(p:vec3f,n:vec3f,v:vec3f,id:f32,fp:f32)->vec3f {
    let mode=frameRig().x;
    var c=Coat(vec3f(.31,.286,.26),n,.55,0.,vec3f(0));
    if mode!=1. {c=pigment(p,n,v,id,fp);}
    if mode==2. {return c.color;}
    if mode==3. {return .5+.5*c.n;}
    if mode==4. {return vec3f(c.rough);}
    let l=sunRay();
    let r=reflect(-v,c.n);
    // Diagnostics and legacy scenes retain full, independent visibility.
    let tier=select(0,filmTier(),mode==0.);
    let lights=fieldLight(select(n,c.n,tier>0),r,c.rough);
    let origin=p+n*clamp(fp*.53,.0021,.0054);
    let back=normalize(lights.back);
    let facesRim=dot(back,c.n)>0.;
    let facesKey=tier==0 || !opaqueKey || dot(l,c.n)>0.;
    let candidate=tier==1 && c.rough>=.24 && dot(n,v)>.38 && dot(c.n,v)>.34;
    var reuse=false;
    if candidate && receiver.reach>0. && id==receiver.id {
        let delta=origin-receiver.origin;
        let clearance=min(.8*fp,receiver.reach)-abs(fieldMotion-receiver.motion);
        reuse=clearance>0. && dot(delta,delta)<sq(clearance) && abs(dot(delta,n))<.12*fp
            && abs(receiver.fp-fp)<.08*fp && abs(receiver.rough-c.rough)<.054
            && dot(receiver.geometric,n)>.99995 && dot(receiver.shaded,c.n)>.9994
            && nearbyDirection(receiver.view,v,.002)
            && nearbyDirection(receiver.key,l,maxLightShift) && lights.width<=receiver.width
            && nearbyDirection(receiver.back,back,maxLightShift)
            && (!facesKey || dot(receiver.key,receiver.shaded)>0.)
            && (!facesRim || dot(receiver.back,receiver.shaded)>0.);
    }
    var loss=0.;
    // Two antithetic rays can land on the same subpixel wire. Test the
    // interior once, sharing the AO loop's field call site. This changes
    // sampling priority only, never contact shading or the intersection.
    for(var j=select(0,-1,filmProbe);j<5;j++){
        let dist=select(.007*exp2(f32(j)*1.43),-.85*fp,j<0);
        let probe=field(p+n*dist);
        if j<0 {
            filmRefine=probe.y!=id || probe.x>-.25*fp;
            continue;
        }
        if fieldSurface(probe.y) {loss+=saturate(1.-probe.x/dist)*(.217-.013*f32(j));}
        // Recheck the nearest contact even on a matching patch. Grazing
        // seams and moving edges must be able to invalidate the anchor.
        if reuse {
            reuse=fieldSurface(probe.y) && loss<.002;
            if reuse {break;}
        }
    }
    let ao=select(sq(1.-loss),receiver.ao,reuse);
    var vis=select(0.,1.,facesKey);
    var backVis=select(0.,1.,facesRim);
    if !reuse {
        let measure=candidate && ao>.985;
        var reach=.0035;
        if facesKey {
            let cone=fieldCone(origin,l,lights.width,56,measure);
            vis=cone.x;
            reach=min(reach,cone.y);
        }
        if mode==5. {return vec3f(vis);}
        if facesRim {
            let cone=fieldCone(origin,back,.28,24,measure);
            backVis=cone.x;
            reach=min(reach,cone.y);
        }
        // Never advance the anchor on reuse. A chain of small displacements
        // could otherwise walk across the entire pixel and over a shadow.
        if tier==1 {
            receiver=ClearReceiver(origin,select(0.,reach,measure),n,id,c.n,c.rough,
                v,fp,l,lights.width,back,ao,fieldMotion);
        }
    }
    if mode==7. {return vec3f(backVis);}
    var rim=vec3f(0.);
    if facesRim && backVis>0. {rim=direct(c,v,back,.185)*lights.backColor*backVis;}
    let nv=saturate(dot(c.n,v));
    let f=fieldFresnel(c,v);
    let diffuselyLit=lights.diffuse*c.color*(1.-c.metal)*(1.-f);
    let mixRay=saturate(lensSettings().z)*(1.-smoothstep(.32,.67,c.rough));
    var hit=vec4f(0.);
    if mixRay>.001 && dot(n,r)>.035 && mode!=1. {
        hit=fieldReflection(origin,r,fp,c.rough,l);
    }
    var strips=vec3f(0.);
    if fieldStripCount>0 && (mode==0. || mode==6.) {
        // One inlined field walk for both vertices. The emitter's GGX
        // reflection is in the direct integral at each vertex, so the
        // mirror ray only traces geometry and never adds the lamp twice.
        let bounce=fieldStripBounce && hit.a>0.;
        for(var depth=select(0,1,mode==6.);depth<=select(0,1,bounce);depth++){
            var surface=StripReceiver(p,n,c);
            var eye=v;
            var taps=clamp(fieldStripSamples,1,8);
            if depth==1 {
                surface=reflectedReceiver;
                eye=-r;
                taps=(taps+1)/2;
                // Approximate convolution of the two slope distributions.
                // GGX alpha is roughness squared, so add fourth powers.
                let width=sq(sq(c.rough))+sq(sq(surface.coat.rough));
                surface.coat.rough=min(1.,sqrt(sqrt(width)));
            }
            let light=fieldStripLight(surface.p,surface.n,eye,surface.coat,taps);
            if depth==0 {strips=light;}
            else {hit=vec4f(min(hit.rgb+light,vec3f(12.)),hit.a);}
        }
    }
    if mode==6. {return hit.rgb*hit.a*mixRay;}
    let incoming=mix(lights.specular,hit.rgb,hit.a*mixRay);
    let reflected=incoming*f*(1.-.67*c.rough)*mix(ao,1.,.32*nv);
    var key=vec3f(0.);
    if vis>0. {key=direct(c,v,l,lights.width*.54)*lights.key*vis;}
    var fill=vec3f(0.);
    if mode==0. {fill=localRadiance(p,v,c,id,l,vis,ao);}
    if fieldStripCount>0 {fill+=strips;}
    return max(vec3f(0.),diffuselyLit*ao+reflected+(key+rim)*sqrt(ao)+c.glow+fill);
}
