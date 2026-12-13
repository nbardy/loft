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
// The light's angular diameter controls the growing penumbra. Sample the
// offset point only once, even when its first occluder is the receiver.
fn fieldVisibility(p:vec3f,l:vec3f,source:f32,maxSteps:i32)->f32 {
    var vis=1.;
    var t=.0028;
    for(var i=0;i<maxSteps;i++){
        let probe=field(p+l*t);
        let d=probe.x;
        // A skipped object's acceleration bound can advance a ray. Treating
        // that empty space as a penumbra occluder leaves stripes on flat decks.
        if fieldSurface(probe.y) {vis=min(vis,d/(source*t));}
        t+=max(.0016,.76*d);
        if t>4.8 || vis<.006 {break;}
    }
    return smoothstep(0.,1.,vis);
}
// One actual field intersection along the reflected ray. Increase its
// footprint with travel, and let coarse surfaces converge to sky irradiance.
// RGB is the hit radiance; alpha is the weight in the environment integral.
fn fieldReflection(o:vec3f,r:vec3f,fp:f32,rough:f32,l:vec3f)->vec4f {
    var t=.003;
    for(var i=0;i<52;i++){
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
            // A reflected surface can face the planet while the first faces space.
            // Close the second hit on the world, without another recursive ray.
            let lights=fieldLight(n,reflect(r,mat.n),mat.rough);
            let energy=fieldVisibility(q+.004*n,l,lights.width+.06,14);
            let f0=mix(vec3f(.039),mat.color,mat.metal);
            let diffuse=lights.diffuse*mat.color*(1.-mat.metal)*(1.-f0);
            let specular=lights.specular*f0*(1.-.67*mat.rough);
            let sun=direct(mat,-r,l,lights.width*.54+rough*.14)*lights.key*energy;
            let secondary=mat.glow+diffuse+specular+sun;
            return vec4f(min(secondary,vec3f(12.)),1./(1.+footprint*16.));
        }
        t+=max(hit.x,.25*stepSize)*.74;
        if t>3.8 {break;}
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
    let lights=fieldLight(n,r,c.rough);
    var loss=0.;
    for(var j=0;j<5;j++){
        let dist=.007*exp2(f32(j)*1.43);
        let probe=field(p+n*dist);
        if fieldSurface(probe.y) {loss+=saturate(1.-probe.x/dist)*(.217-.013*f32(j));}
    }
    let ao=sq(1.-loss);
    let origin=p+n*clamp(fp*.53,.0021,.0054);
    let vis=fieldVisibility(origin,l,lights.width,56);
    if mode==5. {return vec3f(vis);}
    let back=normalize(lights.back);
    // The rim has a different occluder set. Show it independently of the key.
    let facesRim=dot(back,c.n)>0.;
    var backVis=0.;
    if facesRim {backVis=fieldVisibility(origin,back,.28,24);}
    if mode==7. {return vec3f(backVis);}
    var rim=vec3f(0.);
    if facesRim {rim=direct(c,v,back,.185)*lights.backColor*backVis;}
    let nv=saturate(dot(c.n,v));
    let f0=mix(vec3f(.039),c.color,c.metal);
    let f=mix(f0,max(vec3f(1.-c.rough),f0),pow(1.-nv,5.));
    let diffuselyLit=lights.diffuse*c.color*(1.-c.metal)*(1.-f);
    let mixRay=saturate(lensSettings().z)*(1.-smoothstep(.32,.67,c.rough));
    var hit=vec4f(0.);
    if mixRay>.001 && dot(n,r)>.035 && mode!=1. {
        hit=fieldReflection(origin,r,fp,c.rough,l);
    }
    if mode==6. {return hit.rgb*hit.a*mixRay;}
    let incoming=mix(lights.specular,hit.rgb,hit.a*mixRay);
    let reflected=incoming*f*(1.-.67*c.rough)*mix(ao,1.,.32*nv);
    let key=direct(c,v,l,lights.width*.54)*lights.key*vis;
    var fill=vec3f(0.);
    if mode==0. {fill=localRadiance(p,v,c,id,l,vis,ao);}
    return max(vec3f(0.),diffuselyLit*ao+reflected+(key+rim)*sqrt(ao)+c.glow+fill);
}
